// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Two Dice Ltd
//
// This file is part of the Morke VPN Network Extension, which statically links
// sing-box (https://github.com/SagerNet/sing-box), licensed GPL-3.0-or-later.
// GPLv3 § 5(c) requires the entire work, as a whole, to be licensed under the same
// terms to anyone who comes into possession of a copy — so this file is GNU General
// Public License v3 or later.
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version.
//
// This program is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
// PARTICULAR PURPOSE. See the GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License along with
// this program. If not, see <https://www.gnu.org/licenses/>.
//
// Corresponding Source (GPLv3 § 6) and the build recipe that produced the object
// code: README.md and BUILD.md in the repository this file is published from.

import NetworkExtension
import OSLog
#if !os(tvOS)
import WidgetKit
#endif
import MorkeShared

private let log = Logger(subsystem: MorkeLog.subsystem, category: "tunnel")

@objc(PacketTunnelProvider)
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var singBox: SingBoxTunnel?

    private var startedAt: Date?
    private var configBytes: Int?
    private var analytics: TunnelAnalyticsRecorder?
    #if os(macOS)
    private var startKillSwitch = false
    private var tunnel: Int?
    #endif

    override init() {
        log.notice("PacketTunnelProvider: init")
        #if os(macOS)
        TunnelControl.providerStarts.noteStart()
        #endif
        super.init()
    }

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        log.notice("startTunnel: requested")
        #if os(macOS)
        TunnelControl.providerStarts.noteStart()
        let tunnel = TunnelControl.providerStarts.tunnelBegins()
        self.tunnel = tunnel
        #endif
        TunnelDiagnostics.record(.startRequested)

        #if os(iOS)
        switch AppGroup.activationKeyGate() {
        case .admits:
            break
        case .keyAbsent:
            log.error("startTunnel: failed — activation key absent from Keychain")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .keyMismatch:
            log.error("startTunnel: failed — activation key does not match the installed configuration")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .keyReadFailed(let status?):
            log.error("startTunnel: failed — keychain read error (OSStatus \(status, privacy: .public))")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .keyReadFailed(nil):
            log.error("startTunnel: failed — keychain read error")
            refuseStart(.notAuthorized, completionHandler)
            return
        }
        #elseif os(tvOS)
        switch AppGroup.tvStartGate() {
        case .keyAdmits:
            break
        case .credentialAdmits:
            log.notice("startTunnel: admitted — no activation key, the device credential matches the installed configuration (T-TV-2)")
        case .keyMismatch:
            log.error("startTunnel: failed — activation key does not match the installed configuration")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .keyReadFailed:
            log.error("startTunnel: failed — activation key keychain read error")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .credentialAbsent:
            log.error("startTunnel: failed — no activation key and no device credential in Keychain (T-TV-2)")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .credentialMismatch:
            log.error("startTunnel: failed — device credential does not match the installed configuration (T-TV-2)")
            refuseStart(.notAuthorized, completionHandler)
            return
        case .credentialReadFailed:
            log.error("startTunnel: failed — device credential keychain read error (T-TV-2)")
            refuseStart(.notAuthorized, completionHandler)
            return
        }
        #endif

        #if os(iOS) || os(tvOS)
        guard AppGroup.expectsKeychainConfig(
            (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        ) else {
            log.error("startTunnel: failed — profile does not expect a stored config (connect from the app once)")
            refuseStart(.missingConfig, completionHandler)
            return
        }
        let configData: Data
        do {
            guard let stored = try SharedKeychain.loadTunnelConfig() else {
                log.error("startTunnel: failed — no stored sing-box config (connect from the app to restore it)")
                refuseStart(.missingConfig, completionHandler)
                return
            }
            configData = stored
        } catch SharedKeychainError.unexpectedStatus(let status) {
            log.error("startTunnel: failed — sing-box config keychain read error (OSStatus \(status, privacy: .public))")
            refuseStart(.missingConfig, completionHandler)
            return
        } catch {
            log.error("startTunnel: failed — sing-box config keychain read error")
            refuseStart(.missingConfig, completionHandler)
            return
        }
        guard
            let configJSON = String(data: configData, encoding: .utf8),
            !configJSON.isEmpty
        else {
            log.error("startTunnel: failed — stored sing-box config is empty or not UTF-8")
            refuseStart(.missingConfig, completionHandler)
            return
        }
        #else
        let (decision, analyticsDirectory) = TunnelControl.queue.sync {
            (TunnelConfigCache.startConfig(options: options), TunnelControl.recordedAnalyticsDirectory())
        }
        if decision.optionsIgnored {
            log.notice("startTunnel: start options ignored, the config comes only from the cache (T-MAC-26h)")
        }
        startKillSwitch = decision.killSwitch
        let configData: Data
        switch decision.outcome {
        case .config(let runnable):
            log.notice("startTunnel: config read from the cache (T-MAC-26)")
            if decision.killSwitch {
                log.notice("startTunnel: the Kill Switch the app set is on, the gVisor stack is used (T-MAC-26h)")
            }
            configData = runnable
        case .refused(let reason, let discard):
            log.error("startTunnel: failed — \(reason.rawValue, privacy: .public) (connect from the app once)")
            logCacheDiscard(discard)
            refuseStart(.missingConfig, completionHandler)
            return
        }
        guard
            let configJSON = String(data: configData, encoding: .utf8),
            !configJSON.isEmpty
        else {
            log.error("startTunnel: failed — sing-box config is empty or not UTF-8")
            refuseStart(.missingConfig, completionHandler)
            return
        }
        #endif

        log.notice("startTunnel: config received (\(configData.count, privacy: .public) bytes)")

        let box = SingBoxTunnel()
        singBox = box
        startedAt = Date()
        configBytes = configData.count
        #if os(iOS) || os(tvOS)
        let recorder = TunnelAnalyticsRecorder()
        #else
        let recorder = TunnelAnalyticsRecorder(directory: analyticsDirectory)
        #endif
        analytics = recorder
        nonisolated(unsafe) let provider = self
        nonisolated(unsafe) let completion = completionHandler
        DispatchQueue.global(qos: .userInitiated).async {
            func cameUp(startedBytes: Int) {
                log.notice("startTunnel: tunnel started successfully")
                TunnelDiagnostics.record(.startSucceeded, detail: startedBytes)
                recorder.begin()
                completion(nil)
            }
            do {
                if try box.start(configJSON: configJSON, provider: provider) {
                    TunnelDiagnostics.clearStartError()
                }
                cameUp(startedBytes: configData.count)
            } catch {
                log.error("startTunnel: libbox start failed — \(error.localizedDescription, privacy: .public)")
                TunnelDiagnostics.record(.startFailed)
                TunnelDiagnostics.recordStartError(error)
                #if os(iOS)
                if let retry = Self.fullTunnelRetry(for: configData), box.discardFailedStart() {
                    log.notice("startTunnel: libbox refused the start with a local rule-set — retrying once without it (T-ROUTE-8)")
                    let started: Bool
                    do {
                        started = try box.start(configJSON: retry.configJSON, provider: provider)
                    } catch {
                        log.error("startTunnel: libbox start failed — \(error.localizedDescription, privacy: .public)")
                        TunnelDiagnostics.record(.startFailed)
                        box.stop()
                        completion(error)
                        return
                    }
                    if started {
                        if AppGroup.setRefusedRuleSets(retry.refusedDigests) {
                            log.notice("startTunnel: the refused rule-set is recorded for the app (T-ROUTE-8)")
                        } else {
                            log.error("startTunnel: the refused rule-set could not be recorded — the next start retries again (T-ROUTE-8)")
                        }
                    }
                    cameUp(startedBytes: retry.configBytes)
                    return
                }
                #endif
                box.stop()
                completion(error)
                #if os(macOS)
                TunnelControl.providerStarts.tunnelEnds(tunnel)
                #endif
            }
        }
    }

    #if os(macOS)
    private func logCacheDiscard(_ discard: TunnelConfigCache.Discard) {
        switch discard {
        case .notNeeded:
            break
        case .removed:
            log.notice("startTunnel: config cache discarded (T-MAC-26)")
        case .failed(let code?):
            log.error("startTunnel: config cache discard failed, errno=\(code, privacy: .public) (T-MAC-26)")
        case .failed(nil):
            log.error("startTunnel: config cache discard failed, errno unavailable (T-MAC-26)")
        }
    }
    #endif

    #if os(iOS)
    private static func fullTunnelRetry(
        for configData: Data
    ) -> (configJSON: String, configBytes: Int, refusedDigests: [String])? {
        let stripped: SingBoxConfigStrip.Stripped?
        do {
            stripped = try SingBoxConfigStrip.strip(SingBoxConfig(raw: configData))
        } catch {
            log.error("startTunnel: the refused config could not be stripped — no retry (T-ROUTE-8)")
            return nil
        }
        guard let stripped, !stripped.ruleSetPaths.isEmpty,
              let configJSON = String(data: stripped.config.raw, encoding: .utf8)
        else { return nil }
        return (configJSON, stripped.config.raw.count, AppGroup.ruleSetDigests(atPaths: stripped.ruleSetPaths))
    }
    #endif

    private func refuseStart(_ error: TunnelStartError, _ completionHandler: @escaping (Error?) -> Void) {
        switch error {
        case .notAuthorized: TunnelDiagnostics.record(.startRefusedNotAuthorized)
        case .missingConfig: TunnelDiagnostics.record(.startRefusedMissingConfig)
        }
        #if MORKE_REFUSE_STYLE_CANCEL
        log.notice("refusal style: cancelTunnelWithError(nil), completion handler NEVER called (measurement 2)")
        cancelTunnelWithError(nil)
        #elseif MORKE_REFUSE_STYLE_COMPLETE_THEN_STOP
        log.notice("refusal style: completionHandler(nil) then cancelTunnelWithError(nil) — reports a tunnel that is NOT up (measurement 2)")
        completionHandler(nil)
        cancelTunnelWithError(nil)
        #else
        completionHandler(error)
        #endif
        #if os(macOS)
        TunnelControl.providerStarts.tunnelEnds(tunnel)
        #endif
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        log.notice("stopTunnel: reason \(reason.rawValue, privacy: .public)")
        TunnelDiagnostics.record(.stopped, detail: reason.rawValue)
        #if os(iOS)
        analytics?.stop(reason: reason.rawValue, includeAllNetworks: protocolConfiguration.includeAllNetworks)
        #elseif os(tvOS)
        analytics?.stop(reason: reason.rawValue, includeAllNetworks: false)
        #else
        analytics?.stop(reason: reason.rawValue, includeAllNetworks: recordedKillSwitchAtStop())
        #endif
        analytics = nil
        singBox?.stop()
        singBox = nil
        publishStoppedToSurfaces()
        #if os(macOS)
        SingBoxTunnel.scrubWorkspace(phase: "stopTunnel")
        #endif
        completionHandler()
        #if os(macOS)
        let startsAtStop = TunnelControl.providerStarts.mark()
        let tunnelAtStop = tunnel
        TunnelControl.queue.asyncAfter(deadline: .now() + TunnelControl.exitDelayAfterStop) {
            let exited = TunnelControl.providerStarts.exitUnlessStarted(since: startsAtStop) {
                log.notice("stopTunnel: the provider process exits after the stop (T-MAC-26h, P84 point 0)")
                exit(EXIT_SUCCESS)
            }
            if !exited {
                TunnelControl.providerStarts.tunnelEnds(tunnelAtStop)
                log.notice("stopTunnel: a start arrived after the stop; the process stays for it (T-MAC-26h)")
            }
        }
        #endif
    }

    private func publishStoppedToSurfaces() {
        AppGroup.updateVPNSurfaceState { state in
            state.status = .disconnected
            state.connectedSince = nil
            state.capturedAt = Date()
        }
        #if !os(tvOS)
        WidgetCenter.shared.reloadTimelines(ofKind: VPNSurfaceWidget.kind)
        #endif
        #if os(iOS)
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadControls(ofKind: VPNSurfaceWidget.controlKind)
        }
        #endif
        log.notice("stopTunnel: surfaces told — status=1 since=none (T-EXT-1)")
    }

    #if os(macOS)
    private func recordedKillSwitchAtStop() -> Bool {
        TunnelControl.queue.sync { TunnelControl.recordedKillSwitch() } ?? startKillSwitch
    }
    #endif

    override func sleep(completionHandler: @escaping () -> Void) {
        log.notice("sleep: pausing tunnel")
        TunnelDiagnostics.record(.slept)
        analytics?.checkpointBeforeSleep()
        singBox?.pause()
        completionHandler()
    }

    override func wake() {
        log.notice("wake: resuming tunnel")
        TunnelDiagnostics.record(.woke)
        singBox?.wake()
        #if os(iOS)
        singBox?.wakeNow()
        log.notice("wake: ended the engine's device pause")
        #endif
    }

    override func handleAppMessage(
        _ messageData: Data,
        completionHandler: ((Data?) -> Void)?
    ) {
        guard String(data: messageData, encoding: .utf8) == TunnelDiagnostics.stateRequest else {
            completionHandler?(nil)
            return
        }
        let state = TunnelDiagnostics.State(
            running: singBox != nil,
            startedAt: startedAt,
            configBytes: configBytes
        )
        completionHandler?(try? JSONEncoder().encode(state))
    }
}

private enum TunnelStartError: LocalizedError {
    case notAuthorized
    case missingConfig

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "No matching activation key in Keychain — connect from the app to authenticate first."
        case .missingConfig:
            return "No sing-box config available — connect from the app to set it up first."
        }
    }
}
