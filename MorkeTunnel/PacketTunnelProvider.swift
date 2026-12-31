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
#if os(iOS)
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
    #if os(iOS)
    private var surfaces = TunnelSurfaces()
    #endif
    #if os(macOS)
    private var startKillSwitch = false
    private var tunnel: Int?
    #if MORKE_MAC_LIVE_CHANGE
    private var live: LiveTunnel?
    #endif
    #endif

    override init() {
        #if os(macOS)
        TunnelControl.providerStarts.noteStart()
        #endif
        log.notice("PacketTunnelProvider: init")
        super.init()
    }

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        #if MORKE_DEVICE_LOG && os(iOS)
        let answer = completionHandler
        let completionHandler: (Error?) -> Void = { error in
            answer(error)
            if error == nil {
                DeviceLogFile.shared.start(every: DeviceLogFile.extensionInterval)
            } else {
                DeviceLogFile.shared.writeOnce()
            }
        }
        #endif
        #if os(macOS)
        let tunnel = TunnelControl.providerStarts.tunnelBegins()
        self.tunnel = tunnel
        #endif
        log.notice("startTunnel: requested")
        #if os(iOS)
        let surfaces = TunnelSurfaces()
        self.surfaces = surfaces
        #endif
        Self.journal(.startRequested)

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
            #if os(iOS)
            configData = Self.keepingTheChosenRouting(stored)
            #else
            configData = stored
            #endif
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
        #if MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
        let (decision, analyticsDirectory, configID) = TunnelControl.queue.sync {
            (TunnelConfigCache.startConfig(options: options), TunnelControl.recordedAnalyticsDirectory(), TunnelControl.storedConfigID())
        }
        #else
        let (decision, analyticsDirectory) = TunnelControl.queue.sync {
            (TunnelConfigCache.startConfig(options: options), TunnelControl.recordedAnalyticsDirectory())
        }
        #endif
        if decision.optionsIgnored {
            log.notice("startTunnel: start options ignored, the config comes only from the cache (T-MAC-26h)")
        }
        startKillSwitch = decision.killSwitch
        func refuseConfig() {
            refuseStart(.missingConfig, completionHandler)
            TunnelControl.providerStarts.tunnelEnds(tunnel)
        }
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
            refuseConfig()
            return
        }
        guard
            let configJSON = String(data: configData, encoding: .utf8),
            !configJSON.isEmpty
        else {
            log.error("startTunnel: failed — sing-box config is empty or not UTF-8")
            refuseConfig()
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
        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        let live = LiveTunnel(box: box, provider: self, tunnel: tunnel, killSwitch: decision.killSwitch,
                              directory: analyticsDirectory, recorder: recorder)
        self.live = live
        #if MORKE_MAC_ARMED_CHANGE
        let beganProtected = decision.killSwitch && protocolConfiguration.includeAllNetworks && !protocolConfiguration.excludeLocalNetworks
        let session = TunnelControl.LiveChange.Session(
            engine: live, killSwitch: beganProtected, numbers: analyticsDirectory?.url, running: configID
        )
        #else
        let session = TunnelControl.LiveChange.Session(
            engine: live, killSwitch: decision.killSwitch, numbers: analyticsDirectory?.url
        )
        #endif
        #endif
        nonisolated(unsafe) let provider = self
        nonisolated(unsafe) let completion = completionHandler
        DispatchQueue.global(qos: .userInitiated).async {
            func overtaken() {
                log.notice("startTunnel: a stop overtook the start, it does not count as a success")
                #if os(iOS)
                surfaces.ended()
                #endif
                completion(NEVPNError(.connectionFailed))
            }
            func cameUp(startedBytes: Int, stands: Bool) {
                guard stands, !box.isStopped else {
                    overtaken()
                    return
                }
                log.notice("startTunnel: tunnel started successfully")
                Self.journal(.startSucceeded, detail: startedBytes)
                #if os(iOS)
                if AppGroup.isStartAbandoned() {
                    log.notice("startTunnel: the app has already asked for a stop, the start is counted only if it stands (T-CFG-86)")
                    completion(nil)
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + AppGroup.abandonedStartAge) {
                        guard !box.isStopped else { return }
                        recorder.begin()
                        surfaces.cameUp(configData: configData)
                    }
                    return
                }
                #endif
                recorder.begin()
                #if os(macOS) && MORKE_MAC_LIVE_CHANGE && MORKE_MAC_ARMED_CHANGE
                TunnelControl.liveChange.tunnelIsUp(session)
                #endif
                completion(nil)
                #if os(macOS) && MORKE_MAC_LIVE_CHANGE && !MORKE_MAC_ARMED_CHANGE
                TunnelControl.liveChange.tunnelIsUp(session)
                #endif
                #if os(iOS)
                surfaces.cameUp(configData: configData)
                #endif
            }
            do {
                let stands = try box.start(configJSON: configJSON, provider: provider)
                if stands {
                    TunnelDiagnostics.clearStartError()
                }
                cameUp(startedBytes: configData.count, stands: stands)
            } catch {
                guard !box.wasRefusedItsSettings else {
                    overtaken()
                    return
                }
                log.error("startTunnel: libbox start failed — \(FailedEngineStart.summary(of: error), privacy: .public)")
                Self.journal(.startFailed)
                TunnelDiagnostics.recordStartError(error)
                #if os(iOS)
                let failure = FailedEngineStart(engineMessage: error.localizedDescription)
                if let retry = Self.fullTunnelRetry(for: configData, after: failure), box.discardFailedStart() {
                    log.notice("startTunnel: libbox refused the start with a local rule-set — retrying once without it (T-ROUTE-8)")
                    let started: Bool
                    do {
                        started = try box.start(configJSON: retry.configJSON, provider: provider)
                    } catch {
                        guard !box.wasRefusedItsSettings else {
                            overtaken()
                            return
                        }
                        log.error("startTunnel: libbox start failed — \(FailedEngineStart.summary(of: error), privacy: .public)")
                        Self.journal(.startFailed)
                        recorder.countFailedStart()
                        box.stop()
                        surfaces.ended()
                        completion(error)
                        return
                    }
                    if failure.refusesList(secondStartStood: started) {
                        if AppGroup.setRefusedRuleSets(retry.refusedDigests) {
                            log.notice("startTunnel: the refused rule-set is recorded for the app (T-ROUTE-8)")
                        } else {
                            log.error("startTunnel: the refused rule-set could not be recorded — the next start retries again (T-ROUTE-8)")
                        }
                    }
                    cameUp(startedBytes: retry.configBytes, stands: started)
                    return
                }
                recorder.countFailedStart()
                #endif
                box.stop()
                #if os(iOS)
                surfaces.ended()
                #endif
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
    private static func keepingTheChosenRouting(_ stored: Data) -> Data {
        do {
            guard let fullTunnel = try AppGroup.fullTunnelConfig(insteadOf: stored) else { return stored }
            log.notice("startTunnel: Full tunnel is chosen and the stored config still sends part of the traffic past the tunnel; that rule is taken out for this start (P604)")
            return fullTunnel
        } catch {
            log.error("startTunnel: Full tunnel is chosen and the stored config could not be read as JSON; it goes to the engine as it is stored (P604)")
            return stored
        }
    }

    private static func fullTunnelRetry(
        for configData: Data,
        after failure: FailedEngineStart
    ) -> (configJSON: String, configBytes: Int, refusedDigests: [String])? {
        let stripped: SingBoxConfigStrip.Stripped?
        do {
            stripped = try SingBoxConfigStrip.strip(
                SingBoxConfig(raw: configData),
                removingCacheFile: failure.namesCacheFile
            )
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

    private static func journal(_ event: TunnelDiagnostics.Event, detail: Int? = nil) {
        #if !os(macOS)
        TunnelDiagnostics.record(event, detail: detail)
        #endif
    }

    private func refuseStart(_ error: TunnelStartError, _ completionHandler: @escaping (Error?) -> Void) {
        switch error {
        case .notAuthorized: Self.journal(.startRefusedNotAuthorized)
        case .missingConfig: Self.journal(.startRefusedMissingConfig)
        }
        #if os(iOS)
        TunnelAnalyticsRecorder().countFailedStart(onlyForCurrentAccount: true)
        surfaces.ended()
        #endif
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
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        #if os(macOS)
        let tunnelAtStop = tunnel
        let startsAtStop = TunnelControl.providerStarts.stopBegins(tunnelAtStop)
        #endif
        log.notice("stopTunnel: reason \(reason.rawValue, privacy: .public)")
        #if os(macOS) && MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
        live?.willStop(reason)
        #endif
        singBox?.stopArrived()
        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        if let live {
            TunnelControl.liveChange.tunnelStops(live)
            analytics = live.recorder
        }
        live = nil
        #endif
        Self.journal(.stopped, detail: reason.rawValue)
        #if os(iOS)
        analytics?.stop(reason: reason.rawValue, includeAllNetworks: protocolConfiguration.includeAllNetworks)
        #elseif os(tvOS)
        analytics?.stop(reason: reason.rawValue, includeAllNetworks: false)
        #else
        analytics?.stop(reason: reason.rawValue, includeAllNetworks: recordedKillSwitchAtStop())
        #endif
        analytics = nil
        let box = singBox
        singBox = nil
        nonisolated(unsafe) let completion = completionHandler
        #if os(iOS)
        let surfaces = surfaces
        #endif
        DispatchQueue.global(qos: .userInitiated).async {
            box?.stop()
            #if os(iOS)
            surfaces.ended()
            #endif
            #if os(macOS)
            SingBoxTunnel.scrubWorkspace(phase: "stopTunnel")
            #endif
            #if MORKE_DEVICE_LOG && os(iOS)
            DeviceLogFile.shared.finish(within: DeviceLogFile.longestStopDelay)
            #endif
            completion()
            #if os(macOS)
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
    }

    #if os(macOS)
    private func recordedKillSwitchAtStop() -> Bool {
        TunnelControl.queue.sync { TunnelControl.recordedKillSwitch() } ?? startKillSwitch
    }
    #endif

    override func sleep(completionHandler: @escaping () -> Void) {
        log.notice("sleep: pausing tunnel")
        Self.journal(.slept)
        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        analytics = live?.recorder ?? analytics
        #endif
        analytics?.checkpointBeforeSleep()
        singBox?.pause()
        completionHandler()
    }

    override func wake() {
        log.notice("wake: resuming tunnel")
        Self.journal(.woke)
        singBox?.wake()
        #if os(iOS)
        singBox?.wakeNow()
        log.notice("wake: ended the engine's device pause")
        surfaces.look()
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
        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        configBytes = live?.configBytes ?? configBytes
        #endif
        let state = TunnelDiagnostics.State(
            running: singBox?.isStopped == false,
            startedAt: startedAt,
            configBytes: configBytes
        )
        completionHandler?(try? JSONEncoder().encode(state))
    }
}

#if os(macOS) && MORKE_MAC_LIVE_CHANGE
private final class LiveTunnel: LiveChangeEngine, @unchecked Sendable {
    private let box: SingBoxTunnel
    private weak var provider: PacketTunnelProvider?
    private let tunnel: Int
    private let killSwitch: Bool
    private let directory: AppGroup.TunnelAnalyticsDirectory?
    private let lock = NSLock()
    private var currentRecorder: TunnelAnalyticsRecorder
    private var changedConfigBytes: Int?
    #if MORKE_MAC_ARMED_CHANGE
    private var failed = false
    var stoppedForFailure: Bool { lock.withLock { failed } }

    func willStop(_ reason: NEProviderStopReason) {
        var failure = reason == .providerFailed || reason == .configurationFailed || reason == .connectionFailed
        if #available(macOS 15.1, *), reason == .internalError { failure = true }
        lock.withLock { failed = failure }
    }
    #endif

    init(box: SingBoxTunnel, provider: PacketTunnelProvider, tunnel: Int, killSwitch: Bool,
         directory: AppGroup.TunnelAnalyticsDirectory?, recorder: TunnelAnalyticsRecorder) {
        self.box = box
        self.provider = provider
        self.tunnel = tunnel
        self.killSwitch = killSwitch
        self.directory = directory
        currentRecorder = recorder
    }

    var isStopped: Bool { box.isStopped }
    var recorder: TunnelAnalyticsRecorder { lock.withLock { currentRecorder } }
    var configBytes: Int? { lock.withLock { changedConfigBytes } }

    func check(_ configJSON: String) throws { try SingBoxTunnel.check(configJSON) }

    func close() -> Bool {
        guard !box.isStopped, let provider else { return false }
        let next = TunnelAnalyticsRecorder(directory: directory)
        let former = lock.withLock {
            defer { currentRecorder = next }
            return currentRecorder
        }
        former.stop(reason: NEProviderStopReason.none.rawValue, includeAllNetworks: killSwitch)
        #if MORKE_MAC_ARMED_CHANGE
        guard !box.isStopped else { return false }
        #endif
        provider.reasserting = true
        return box.closeForAChange()
    }

    func start(_ configJSON: String) throws -> Bool {
        guard let provider, try box.start(configJSON: configJSON, provider: provider) else { return false }
        #if MORKE_MAC_ARMED_CHANGE
        lock.withLock { changedConfigBytes = configJSON.utf8.count }
        return !box.isStopped
        #else
        let next = lock.withLock {
            changedConfigBytes = configJSON.utf8.count
            return currentRecorder
        }
        next.begin()
        provider.reasserting = false
        return !box.isStopped
        #endif
    }

    #if MORKE_MAC_ARMED_CHANGE
    func confirm() -> Bool {
        guard let provider, !box.isStopped else { return false }
        recorder.begin()
        provider.reasserting = false
        return !box.isStopped
    }
    #endif

    func end(_ error: any Error) {
        #if MORKE_MAC_ARMED_CHANGE
        guard box.closeForAChange() else { return }
        #endif
        guard !box.isStopped else { return }
        box.stop()
        provider?.cancelTunnelWithError(error)
        TunnelControl.providerStarts.tunnelEnds(tunnel)
    }
}
#endif

#if os(iOS)
private final class TunnelSurfaces: @unchecked Sendable {
    private enum Stage {
        case starting
        case up(since: Date)
        case ended
    }

    private struct RunningConfig: Decodable {
        struct Outbound: Decodable {
            let type: String?
            let server: String?
        }

        let outbounds: [Outbound]
    }

    private static let firstLook = DispatchTimeInterval.seconds(5)
    private static let secondLook = DispatchTimeInterval.seconds(65)
    private static let lookInterval = DispatchTimeInterval.seconds(900)
    private static let lookLeeway = DispatchTimeInterval.seconds(60)
    private static let freshWrite: TimeInterval = 300
    private static let longGap: TimeInterval = 60 * 60
    private static let sameStart: TimeInterval = 5
    private static let longestStop: TimeInterval = 60

    private let queue = DispatchQueue(label: "tech.twodice.morke.tunnel.surfaces")
    private var stage = Stage.starting
    private var server: String?
    private var timer: DispatchSourceTimer?

    func cameUp(configData: Data) {
        queue.sync {
            guard case .starting = stage else { return }
            let since = Date()
            stage = .up(since: since)
            server = Self.server(in: configData)
            tellUp(since: since)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(wallDeadline: .now() + Self.lookInterval, repeating: Self.lookInterval, leeway: Self.lookLeeway)
            timer.setEventHandler { [weak self] in self?.checkUp() }
            timer.resume()
            self.timer = timer
            queue.asyncAfter(deadline: .now() + Self.firstLook) { [weak self] in self?.checkUp() }
            queue.asyncAfter(deadline: .now() + Self.secondLook) { [weak self] in self?.checkUp(reloadsAnyway: true) }
        }
    }

    func look() {
        queue.async { [self] in checkUp() }
    }

    func ended() {
        queue.sync {
            if case .ended = stage { return }
            stage = .ended
            timer?.cancel()
            timer = nil
            guard AppGroup.readVPNSurfaceState() != nil else { return }
            var isNews = false
            AppGroup.updateVPNSurfaceState { state in
                isNews = state.status != .disconnected
                state.status = .disconnected
                state.connectedSince = nil
                state.capturedAt = Date()
            }
            if isNews { Self.reload() }
            log.notice("surfaces told — the tunnel is down (P503)")
        }
    }

    private func checkUp(reloadsAnyway: Bool = false) {
        guard case .up(let since) = stage, let state = AppGroup.readVPNSurfaceState() else { return }
        let age = Date().timeIntervalSince(state.capturedAt)
        switch state.status {
        case .connected where age >= 0 && age < Self.freshWrite && !reloadsAnyway: return
        case .disconnecting where age >= 0 && age < Self.longestStop: return
        default: tellUp(since: since, reloadsAnyway: reloadsAnyway)
        }
    }

    private func tellUp(since: Date, reloadsAnyway: Bool = false) {
        var isNews = false
        AppGroup.updateVPNSurfaceState { state in
            let isSameStart = state.status == .connected
                && state.connectedSince.map { abs($0.timeIntervalSince(since)) < Self.sameStart } == true
            let isOtherServer = server != nil && state.ipAddress != server
            isNews = !isSameStart || isOtherServer || Date().timeIntervalSince(state.capturedAt) >= Self.longGap
            state.status = .connected
            if !isSameStart { state.connectedSince = since }
            if isOtherServer {
                state.nodeId = nil
                state.nodeName = nil
                state.country = nil
                state.countryCode = nil
                state.pingMilliseconds = nil
                state.ipAddress = server
            }
            state.capturedAt = Date()
        }
        guard isNews || reloadsAnyway else { return }
        Self.reload()
        log.notice("surfaces told — the tunnel is up (P503)")
    }

    private static func server(in configData: Data) -> String? {
        let config = try? JSONDecoder().decode(RunningConfig.self, from: configData)
        guard let server = config?.outbounds.first(where: { $0.type == "vless" })?.server else { return nil }
        var address = in_addr()
        return inet_pton(AF_INET, server, &address) == 1 ? server : nil
    }

    private static func reload() {
        WidgetCenter.shared.reloadTimelines(ofKind: VPNSurfaceWidget.kind)
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadControls(ofKind: VPNSurfaceWidget.controlKind)
        }
    }
}
#endif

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
