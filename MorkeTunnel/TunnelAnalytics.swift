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

import Foundation
import Libbox
import OSLog
import os
import MorkeShared

private let log = Logger(subsystem: MorkeLog.subsystem, category: "tunnel")

final class TunnelAnalyticsRecorder: @unchecked Sendable {
    static let checkpointInterval = DispatchTimeInterval.seconds(300)
    static let checkpointLeeway = DispatchTimeInterval.seconds(60)

    private enum Moment: String {
        case begin, checkpoint, sleep, stop, failedStart
    }

    private let queue = DispatchQueue(label: "tech.twodice.morke.tunnel.analytics")
    private let status = EngineStatusSubscription()
    private var began = false
    private var stopped = false
    private var mark: ContinuousClock.Instant?
    private var trafficBaseline: (up: UInt64, down: UInt64) = (0, 0)
    private var delta: AnalyticsDocument?
    private var documentExpected = false
    private var directory: AppGroup.TunnelAnalyticsDirectory?
    private var timer: DispatchSourceTimer?

    #if os(macOS)
    private let recordedDirectory: AppGroup.TunnelAnalyticsDirectory?

    init(directory: AppGroup.TunnelAnalyticsDirectory?) {
        recordedDirectory = directory
    }
    #endif

    func begin() {
        queue.async { [self] in
            guard !stopped, !began else { return }
            began = true
            let wall = Date()
            mark = ContinuousClock.now
            #if os(macOS)
            directory = recordedDirectory
            if let directory,
               !TunnelControl.queue.sync(execute: { TunnelControl.createRecordedAnalyticsDirectory(directory.url) }) {
                log.notice("analytics: no directory made — the account was deleted for this user, or it could not be made (P174)")
            }
            #else
            directory = AppGroup.tunnelAnalyticsDirectory()
            #endif
            status.open()
            var pending = delta ?? AnalyticsDocument(since: wall.timeIntervalSince1970)
            pending.add(1, to: AnalyticsLedger.Key.tunnelStarts, at: wall, calendar: AnalyticsLedger.calendar())
            delta = pending
            #if os(macOS)
            let target = directory.map { _ in "account" } ?? "none (no record of the user and account)"
            #else
            let target = directory.map { $0.isPending ? "pending" : "account" } ?? "none (no App-Group container)"
            #endif
            log.notice("analytics: session began — tunnelStarts +1, container \(target, privacy: .public) (P9h)")
            write(.begin)
            startTimer()
        }
    }

    #if os(iOS)
    func countFailedStart(onlyForCurrentAccount: Bool = false) {
        queue.sync {
            guard !stopped, !began else { return }
            stopped = true
            directory = AppGroup.tunnelAnalyticsDirectory()
            if onlyForCurrentAccount, directory?.isPending ?? true {
                log.notice("analytics: failed start not counted, no current account to count it for")
                return
            }
            let wall = Date()
            var pending = AnalyticsDocument(since: wall.timeIntervalSince1970)
            pending.add(
                1,
                to: AnalyticsLedger.Key.connectFailureTunnelStart,
                bucket: AnalyticsLedger.Key.failures,
                at: wall,
                calendar: AnalyticsLedger.calendar()
            )
            delta = pending
            write(.failedStart)
        }
    }
    #endif

    func checkpointBeforeSleep() {
        queue.sync { fold(.sleep) }
    }

    func stop(reason: Int, includeAllNetworks: Bool) {
        queue.sync {
            guard !stopped else { return }
            stopped = true
            timer?.cancel()
            timer = nil
            guard began else { return }
            let block = morke_stop_is_kill_switch_block(includeAllNetworks, reason)
            log.notice("analytics: stop reason \(reason, privacy: .public) includeAllNetworks=\(includeAllNetworks, privacy: .public) → killSwitchBlock=\(block ? 1 : 0, privacy: .public)")
            fold(.stop, killSwitchBlock: block)
            mark = nil
            status.close()
        }
    }

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + Self.checkpointInterval,
            repeating: Self.checkpointInterval,
            leeway: Self.checkpointLeeway
        )
        timer.setEventHandler { [weak self] in self?.fold(.checkpoint) }
        timer.resume()
        self.timer = timer
    }

    private func fold(_ moment: Moment, killSwitchBlock: Bool = false) {
        guard let mark else { return }
        let elapsed = ContinuousClock.now - mark
        let wall = Date()
        let seconds = max(elapsed.components.seconds, 0)
        self.mark = mark.advanced(by: .seconds(seconds))
        let bytes = takeTrafficDelta()
        let calendar = AnalyticsLedger.calendar()
        var pending = delta ?? AnalyticsDocument(since: wall.timeIntervalSince1970 - TimeInterval(seconds))
        pending.addProtectedInterval(
            seconds: seconds,
            trafficBytes: bytes.map { AnalyticsDocument.saturatingSum(Int64(clamping: $0.up), Int64(clamping: $0.down)) },
            endingAt: wall,
            calendar: calendar
        )
        if killSwitchBlock {
            let key = AnalyticsLedger.Key.killSwitchBlocks
            pending.add(1, to: key, bucket: key, at: wall, calendar: calendar)
        }
        delta = pending
        if let bytes {
            #if DEBUG
            log.notice("analytics: \(moment.rawValue, privacy: .public) — seconds=\(seconds, privacy: .public) trafficUp=\(bytes.up, privacy: .public) trafficDown=\(bytes.down, privacy: .public)")
            #else
            _ = bytes
            log.notice("analytics: \(moment.rawValue, privacy: .public) — seconds=\(seconds, privacy: .public) traffic measured")
            #endif
        } else {
            log.notice("analytics: \(moment.rawValue, privacy: .public) — seconds=\(seconds, privacy: .public) traffic unmeasured")
        }
        write(moment)
    }

    private func write(_ moment: Moment) {
        guard let pending = delta, let directory else { return }
        var fold = AppGroup.foldTunnelAnalytics(
            pending, documentExpected: documentExpected && !directory.isPending,
            in: directory.url, now: Date(), calendar: AnalyticsLedger.calendar()
        )
        if fold == .resetDetected, directory.isPending {
            fold = AppGroup.foldTunnelAnalytics(
                pending, documentExpected: false, in: directory.url, now: Date(), calendar: AnalyticsLedger.calendar()
            )
        }
        switch fold {
        case .written(let document):
            delta = nil
            documentExpected = true
            log.notice("analytics: \(moment.rawValue, privacy: .public) written")
            #if DEBUG
            logReadBack(document)
            #endif
        case .deferred:
            log.error("analytics: \(moment.rawValue, privacy: .public) deferred — kept in memory, offered again at the next write")
        case .resetDetected:
            delta = nil
            documentExpected = false
            log.notice("analytics: \(moment.rawValue, privacy: .public) — the document was reset, what accrued since the last write is dropped")
        }
    }

    private func takeTrafficDelta() -> (up: UInt64, down: UInt64)? {
        guard let totals = status.totals else { return nil }
        let current = (up: UInt64(clamping: totals.up), down: UInt64(clamping: totals.down))
        defer { trafficBaseline = current }
        return (morke_counter_delta(trafficBaseline.up, current.up),
                morke_counter_delta(trafficBaseline.down, current.down))
    }

    #if DEBUG
    private func logReadBack(_ document: AnalyticsDocument) {
        typealias Key = AnalyticsLedger.Key
        func bucketed(_ key: String) -> Int64 {
            document.buckets.values.reduce(0) { AnalyticsDocument.saturatingSum($0, $1[key] ?? 0) }
        }
        let today = AnalyticsLedger.dayKey(for: Date(), calendar: AnalyticsLedger.calendar())
        let protectedToday = document.days[today]?[Key.protectedSeconds] ?? 0
        let traffic = document.counters[Key.trafficBytes].map { String($0) } ?? "absent"
        log.notice("analytics: read-back — protectedSeconds=\(document.counters[Key.protectedSeconds] ?? 0, privacy: .public) bucketed=\(bucketed(Key.protectedSeconds), privacy: .public) today=\(protectedToday, privacy: .public) trafficBytes=\(traffic, privacy: .public) bucketedTraffic=\(bucketed(Key.trafficBytes), privacy: .public) killSwitchBlocks=\(document.counters[Key.killSwitchBlocks] ?? 0, privacy: .public) bucketedBlocks=\(bucketed(Key.killSwitchBlocks), privacy: .public) tunnelStarts=\(document.counters[Key.tunnelStarts] ?? 0, privacy: .public)")
    }
    #endif
}

final class EngineStatusSubscription: NSObject, LibboxCommandClientHandlerProtocol, @unchecked Sendable {

    struct Totals: Sendable {
        var up: Int64
        var down: Int64
    }

    static let statusInterval: Int64 = 10 * 1_000_000_000

    static let commandServerListening = OSAllocatedUnfairLock(initialState: true)

    private enum Connection { case idle, dialing, connected, closeRequested, closed }

    private let latest = OSAllocatedUnfairLock<Totals?>(initialState: nil)
    private let connection = OSAllocatedUnfairLock(initialState: Connection.idle)
    private let dialQueue = DispatchQueue(label: "tech.twodice.morke.tunnel.analytics.status")
    private var client: LibboxCommandClient?

    var totals: Totals? { latest.withLock { $0 } }

    func open() {
        guard Self.commandServerListening.withLock({ $0 }) else {
            log.notice("analytics: no command server this session, traffic unmeasured")
            return
        }
        let options = LibboxCommandClientOptions()
        options.addCommand(LibboxCommandStatus)
        options.statusInterval = Self.statusInterval
        guard let client = LibboxNewCommandClient(self, options) else {
            log.error("analytics: status client not created — traffic unmeasured this session")
            return
        }
        self.client = client
        connection.withLock { $0 = .dialing }
        nonisolated(unsafe) let dialing = client
        dialQueue.async { [self] in
            let dialed: Bool
            do {
                try dialing.connect()
                dialed = true
            } catch {
                dialed = false
            }
            let closeNow = connection.withLock { (state: inout Connection) -> Bool in
                let requested = state == .closeRequested
                state = dialed && !requested ? .connected : .closed
                return dialed && requested
            }
            if !dialed {
                log.error("analytics: status client could not connect — traffic unmeasured this session")
            }
            if closeNow { disconnect(dialing) }
        }
    }

    func close() {
        guard let client else { return }
        self.client = nil
        let connected = connection.withLock { (state: inout Connection) -> Bool in
            switch state {
            case .connected:
                state = .closed
                return true
            case .dialing:
                state = .closeRequested
                return false
            case .idle, .closeRequested, .closed:
                state = .closed
                return false
            }
        }
        if connected { disconnect(client) }
    }

    private func disconnect(_ client: LibboxCommandClient) {
        do {
            try client.disconnect()
        } catch {
            log.error("analytics: status client disconnect failed")
        }
    }

    func writeStatus(_ message: LibboxStatusMessage?) {
        guard let message else { return }
        let totals = message.trafficAvailable ? Totals(up: message.uplinkTotal, down: message.downlinkTotal) : nil
        latest.withLock { $0 = totals }
    }

    func connected() {
        log.notice("analytics: status subscription connected (interval 10 s)")
    }

    func disconnected(_ message: String?) {
        latest.withLock { $0 = nil }
        log.notice("analytics: status subscription ended")
    }

    func clearLogs() {}
    func setDefaultLogLevel(_ level: Int32) {}
    func writeLogs(_ messageList: (any LibboxLogIteratorProtocol)?) {}
    func writeGroups(_ message: (any LibboxOutboundGroupIteratorProtocol)?) {}
    func writeOutbounds(_ message: (any LibboxOutboundGroupItemIteratorProtocol)?) {}
    func initializeClashMode(_ modeList: (any LibboxStringIteratorProtocol)?, currentMode: String?) {}
    func updateClashMode(_ newMode: String?) {}
    func write(_ events: LibboxConnectionEvents?) {}
}
