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

    @discardableResult
    func start(configJSON: String, provider: NEPacketTunnelProvider) throws -> Bool {
        let iface = ExtensionPlatformInterface(provider: provider)
        lock.lock()
        if stopped {
            lock.unlock()
            iface.reset()
            return false
        }
        platformInterface = iface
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
        setupOpts.oomKillerEnabled = true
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
        return true
    }

    func stop() {
        lock.lock()
        stopped = true
        let server = commandServer
        let iface  = platformInterface
        commandServer = nil
        platformInterface = nil
        lock.unlock()

        tearDown(server, iface)
    }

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

#if os(macOS)
    static func scrubWorkspace(in container: URL? = nil, phase: String) {
        guard let container = container ?? FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppGroup.appGroupID
        ) else {
            log.error("\(phase, privacy: .public): engine workspace scrub skipped, App Group container not found")
            return
        }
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
