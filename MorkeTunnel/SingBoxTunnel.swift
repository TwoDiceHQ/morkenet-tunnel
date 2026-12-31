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
import Libbox
import os
import MorkeShared

private let singBoxErrorDomain = "SingBoxTunnel"

private let log = Logger(subsystem: MorkeLog.subsystem, category: "tunnel")

final class SingBoxTunnel: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var commandServer: LibboxCommandServer?
    private var platformInterface: ExtensionPlatformInterface?
    private var stopped = false
    private var refusedSettings = false
    #if os(macOS) && MORKE_MAC_LIVE_CHANGE
    private let closing = DispatchGroup()
    private var interfaceName: String?
    #if MORKE_MAC_ARMED_CHANGE
    private let settings = TunnelControl.AppliedSettings()
    #endif
    #endif

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    var wasRefusedItsSettings: Bool {
        lock.lock()
        defer { lock.unlock() }
        return refusedSettings
    }

    @discardableResult
    func start(configJSON: String, provider: NEPacketTunnelProvider) throws -> Bool {
        #if os(macOS) && MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
        let iface = SessionPlatformInterface(provider: provider, settings: settings, box: self)
        #else
        let iface = ExtensionPlatformInterface(
            provider: provider,
            admitsSettings: { [weak self] in self?.admitsSettings() ?? false }
        )
        #endif
        lock.lock()
        if stopped {
            lock.unlock()
            iface.reset()
            return false
        }
        platformInterface = iface
        #if os(macOS) && MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
        closing.enter()
        defer { closing.leave() }
        #endif
        lock.unlock()

        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.appGroupID
        ) else {
            throw NSError(domain: singBoxErrorDomain, code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "App Group container not found — check entitlements"])
        }

        let root = AppGroup.writableRoot(of: container)
        removeStaleConfigSnapshot(in: root)
#if os(macOS)
        Self.scrubWorkspace(in: container, phase: "start")
#else
        removeEngineReports(in: root)
#endif

        let socket = AppGroup.engineSocketPlacement(of: container)
        let setupOpts = LibboxSetupOptions()
        setupOpts.basePath    = socket.basePath
        setupOpts.workingPath = root.appendingPathComponent("Working").path
        setupOpts.tempPath    = root.appendingPathComponent("Library/Caches").path
#if os(tvOS)
        try? FileManager.default.createDirectory(atPath: setupOpts.tempPath, withIntermediateDirectories: true)
#endif
#if DEBUG
        setupOpts.logMaxLines = 3000
#else
        setupOpts.logMaxLines = 512
#endif
#if !os(macOS)
        setupOpts.oomKillerEnabled = true
#endif
#if os(iOS)
        let availableBytes = os_proc_available_memory()
        if availableBytes > (8 << 20) {
            setupOpts.oomMemoryLimit = Int64(availableBytes) * 3 / 4
        }
#endif

        var setupErr: NSError?
        LibboxSetup(setupOpts, &setupErr)
        if let e = setupErr { throw e }

        var createErr: NSError?
        let server = LibboxNewCommandServer(iface, iface, &createErr)
        if let e = createErr { throw e }
        guard let server else {
            throw NSError(domain: singBoxErrorDomain, code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "LibboxNewCommandServer returned nil"])
        }
        lock.lock()
        if stopped {
            lock.unlock()
            server.close()
            return false
        }
        commandServer = server
        lock.unlock()

        lock.lock()
        if stopped { lock.unlock(); return false }
        lock.unlock()
        let listening = try TunnelDiagnostics.startCommandListener(container: container) {
            if let directory = socket.workingDirectory {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                guard FileManager.default.changeCurrentDirectoryPath(directory.path) else {
                    throw NSError(domain: singBoxErrorDomain, code: 3,
                                  userInfo: [NSLocalizedDescriptionKey: "Engine socket directory could not be entered"])
                }
            }
            try server.start()
        }
        EngineStatusSubscription.commandServerListening.withLock { $0 = listening }
        if !listening {
            log.error("start: command server not listening, engine status off this session")
        }

        lock.lock()
        if stopped { lock.unlock(); return false }
        lock.unlock()
        try server.startOrReloadService(configJSON, options: LibboxOverrideOptions())
        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        noteInterface(of: iface)
        #endif
        lock.lock()
        defer { lock.unlock() }
        return !stopped
    }

    func stopArrived() {
        lock.lock()
        stopped = true
        lock.unlock()
    }

    #if os(macOS) && MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
    fileprivate func admitsSettings() -> Bool {
        lock.withLock {
            if stopped { refusedSettings = true }
            return !stopped
        }
    }
    #else
    private func admitsSettings() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if stopped { refusedSettings = true }
        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        if !stopped { log.notice("start: the tunnel settings are asked for (T-CFG-92)") }
        #endif
        return !stopped
    }
    #endif

    func stop() {
        lock.lock()
        stopped = true
        let server = commandServer
        let iface  = platformInterface
        commandServer = nil
        platformInterface = nil
        lock.unlock()

        #if os(macOS) && MORKE_MAC_LIVE_CHANGE
        closing.wait()
        #endif
        tearDown(server, iface)
    }

    #if os(macOS) && MORKE_MAC_LIVE_CHANGE
    static func check(_ configJSON: String) throws {
        var refusal: NSError?
        guard !LibboxCheckConfig(configJSON, &refusal) else { return }
        throw refusal ?? NSError(domain: singBoxErrorDomain, code: 4,
                                 userInfo: [NSLocalizedDescriptionKey: "The engine refused the config and gave no reason"])
    }

    func closeForAChange() -> Bool {
        lock.lock()
        if stopped {
            lock.unlock()
            return false
        }
        let server = commandServer
        let iface  = platformInterface
        commandServer = nil
        platformInterface = nil
        closing.enter()
        lock.unlock()

        tearDown(server, iface)
        closing.leave()
        return !isStopped
    }

    private func noteInterface(of iface: ExtensionPlatformInterface) {
        guard let name = iface.value(forKey: "myInterfaceName") as? String else {
            log.error("start: the engine named no interface (T-CFG-92)")
            return
        }
        let former = lock.withLock {
            defer { interfaceName = name }
            return interfaceName
        }
        guard let former else { return }
        if former == name {
            log.notice("start: the new engine has the interface the former one had (T-CFG-92)")
        } else {
            log.error("start: the new engine has another interface than the former one had (T-CFG-92)")
        }
    }
    #endif

    func discardFailedStart() -> Bool {
        lock.lock()
        if stopped {
            lock.unlock()
            return false
        }
        let server = commandServer
        let iface  = platformInterface
        commandServer = nil
        platformInterface = nil
        lock.unlock()

        tearDown(server, iface)
        return true
    }

    private func tearDown(_ server: LibboxCommandServer?, _ iface: ExtensionPlatformInterface?) {
        try? server?.closeService()
        iface?.reset()
        server?.close()
    }

    private func removeStaleConfigSnapshot(in container: URL) {
        do {
            try FileManager.default.removeItem(at: container.appendingPathComponent("configuration.json"))
            log.notice("start: stale configuration snapshot removed")
        } catch CocoaError.fileNoSuchFile {
        } catch {
            if let code = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)
                .flatMap({ $0.domain == NSPOSIXErrorDomain ? $0.code : nil }) {
                log.error("start: stale configuration snapshot delete failed, errno=\(code, privacy: .public)")
            } else {
                log.error("start: stale configuration snapshot delete failed, errno unavailable")
            }
        }
    }

#if !os(macOS)
    private func removeEngineReports(in root: URL) {
        for name in ["crash_reports", "oom_reports"] {
            do {
                try FileManager.default.removeItem(at: root.appendingPathComponent("Working/" + name))
                log.notice("start: earlier engine reports removed")
            } catch CocoaError.fileNoSuchFile {
            } catch {
                log.error("start: earlier engine reports delete failed")
            }
        }
    }
#else
    static func scrubWorkspace(in container: URL? = nil, phase: String) {
        guard let container = container ?? FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.appGroupID
        ) else {
            log.error("\(phase, privacy: .public): engine workspace scrub skipped, App Group container not found")
            return
        }
        TunnelDiagnostics.clearEvents(container: container)
        let failures = AppGroup.removeEngineWorkspace(in: container)
        guard !failures.isEmpty else {
            log.notice("\(phase, privacy: .public): engine workspace scrubbed")
            return
        }
        for failure in failures {
            if let code = failure.errno {
                log.error("\(phase, privacy: .public): engine workspace \(failure.item, privacy: .public) delete failed, errno=\(code, privacy: .public)")
            } else {
                log.error("\(phase, privacy: .public): engine workspace \(failure.item, privacy: .public) delete failed, errno unavailable")
            }
        }
    }

#endif
    func pause() {
        lock.lock(); let server = commandServer; lock.unlock()
        server?.pause()
    }
    func wake() {
        lock.lock(); let server = commandServer; lock.unlock()
        server?.wake()
    }
    func wakeNow() {
        lock.lock(); let server = commandServer; lock.unlock()
        server?.wakeNow()
    }
}

#if os(macOS) && MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
private final class SessionPlatformInterface: ExtensionPlatformInterface {
    private weak var session: NEPacketTunnelProvider?
    private weak var box: SingBoxTunnel?
    private let settings: TunnelControl.AppliedSettings

    init(provider: NEPacketTunnelProvider, settings: TunnelControl.AppliedSettings, box: SingBoxTunnel) {
        session = provider
        self.settings = settings
        self.box = box
        super.init(provider: provider, admitsSettings: { [weak box] in
            guard box?.admitsSettings() == true else { return false }
            log.notice("start: the tunnel settings are asked for (T-CFG-92)")
            return true
        })
    }

    override func openTun(_ options: (any LibboxTunOptionsProtocol)?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        guard let session, let box, let options, let ret0_, box.admitsSettings() else {
            throw NEVPNError(.connectionFailed)
        }
        let profile = session.protocolConfiguration
        let requested = profile.includeAllNetworks && !profile.enforceRoutes ? Self.requested(options) : nil
        if let descriptor = settings.reuse(requested, interface: Self.interface) {
            guard box.admitsSettings() else { throw NEVPNError(.connectionFailed) }
            ret0_.pointee = descriptor
            log.notice("start: the tunnel settings are unchanged, the session keeps them (T-CFG-92)")
            return
        }
        try super.openTun(options, ret0_: ret0_)
        guard box.admitsSettings() else { throw NEVPNError(.connectionFailed) }
        settings.applied(requested, descriptor: ret0_.pointee, interface: Self.interface(ret0_.pointee))
    }

    private static func interface(_ descriptor: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        var length = socklen_t(buffer.count)
        guard getsockopt(descriptor, SYSPROTO_CONTROL, UTUN_OPT_IFNAME, &buffer, &length) == 0,
              buffer.first != 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func requested(_ options: any LibboxTunOptionsProtocol) -> TunnelControl.AppliedSettings.Request? {
        func addresses(_ iterator: (any LibboxRoutePrefixIteratorProtocol)?) -> [String]? {
            guard let iterator else { return nil }
            var addresses: [String] = []
            while iterator.hasNext() {
                guard let prefix = iterator.next() else { return nil }
                addresses.append(prefix.string())
            }
            return addresses
        }
        guard let v4 = addresses(options.getInet4Address()), let v6 = addresses(options.getInet6Address()),
              !v4.isEmpty || !v6.isEmpty, let servers = try? options.getDNSServerAddress() else { return nil }
        var dns: [String] = []
        while servers.hasNext() { dns.append(servers.next()) }
        guard !dns.isEmpty else { return nil }
        return .init(mtu: options.getMTU(), autoRoute: options.getAutoRoute(), ipv4: v4, ipv6: v6, dns: dns)
    }
}
#endif
