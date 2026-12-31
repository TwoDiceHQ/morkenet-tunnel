// SPDX-License-Identifier: GPL-3.0-or-later
//
// Copyright (C) 2026 Two Dice Ltd
//
// DUAL-LICENSED — this is our own code and it ships inside two different works.
// Both paragraphs are true at once; neither alone is the position.
//
//   • In MorkeTunnel.appex, which statically links sing-box
//     (https://github.com/SagerNet/sing-box, GPL-3.0-or-later), GPLv3 § 5(c)
//     licenses that entire work as a whole under the GPL. Everyone who receives
//     this file — from the shipped extension, or from the published tunnel-source
//     repository — receives it under the GNU General Public License v3 or later,
//     on the terms below. That grant is unconditional and nothing in this header
//     narrows it.
//
//   • In Morke.app, the closed-source client, which links no GPL-licensed code.
//     As the copyright holder we additionally license this same file under our own
//     proprietary terms for that use. Nothing here places Morke.app, or any other
//     MorkeKit module, under the GPL.
//
// Dual-licensing our own code is ordinary and deliberate, and it does not take back
// the grant above: a recipient may use this file under the GPL for anything the GPL
// allows. A blanket "this file is GPLv3" would be inaccurate in the other direction,
// and a blanket "this file is proprietary" would be inaccurate in this one.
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

#if os(macOS)
import Foundation
#if MORKE_MAC_LIVE_CHANGE
import OSLog
#endif

@objc(MorkeTunnelControl)
public protocol TunnelControlXPC {
    func put(config: Data, killSwitch: Bool, account: Data, reply: @escaping (Int) -> Void)
    func setKillSwitch(on: Bool, reply: @escaping (Int) -> Void)
    func revoke(reply: @escaping (Int) -> Void)
    func state(reply: @escaping (Bool, Data?, Bool) -> Void)
    @objc optional func analytics(account: Data, reply: @escaping (Data?) -> Void)
    @objc optional func eraseAnalytics(account: Data, kind: Int, reply: @escaping (Int) -> Void)
    #if MORKE_PROFILE_CONFIRM
    @objc optional func copies(reply: @escaping (Data?, Bool) -> Void)
    #endif
    #if MORKE_MAC_LIVE_CHANGE
    #if MORKE_MAC_ARMED_CHANGE
    @objc optional func changeLive(configID: Data, checking: Bool, reply: @escaping (Int) -> Void)
    #else
    @objc optional func changeLive(reply: @escaping (Int) -> Void)
    #endif
    #endif
}

public nonisolated enum TunnelControl {
    public static let machServiceName = AppGroup.appGroupID + ".tunnel"

    public static let teamIdentifier = "VM3XX8889Q"

    #if DEBUG
    public static let appBundleIdentifier = "tech.twodice.morke.dev"
    #else
    public static let appBundleIdentifier = "tech.twodice.morke"
    #endif

    public static let clientRequirement = requirement(identifier: appBundleIdentifier)

    public static let serviceRequirement = requirement(identifier: TunnelExtensionConstants.bundleID)

    static func requirement(identifier: String, isRelease: Bool = isReleaseBuild) -> String {
        let signed = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(teamIdentifier)\""
        return isRelease ? signed + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists" : signed
    }

    #if DEBUG
    private static let isReleaseBuild = false
    #else
    private static let isReleaseBuild = true
    #endif

    public static func interface() -> NSXPCInterface {
        NSXPCInterface(with: TunnelControlXPC.self)
    }

    public static let queue = DispatchQueue(label: "tech.twodice.morke.tunnel-control")

    public static func accountHash(_ accountID: String?) -> Data {
        TunnelConfigCache.sha256(Data(("morke.macos.tunnel-account\u{0}" + (accountID ?? "")).utf8))
    }

    public struct State: Sendable, Equatable {
        public let held: Bool
        public let account: Data?
        public let putByCaller: Bool

        public init(held: Bool, account: Data?, putByCaller: Bool) {
            self.held = held
            self.account = account
            self.putByCaller = putByCaller
        }
    }

    #if MORKE_PROFILE_CONFIRM
    public struct Copies: Sendable, Equatable {
        public let held: Data?
        public let isRestGone: Bool

        public init(held: Data?, isRestGone: Bool) {
            self.held = held
            self.isRestGone = isRestGone
        }
    }
    #endif

    public enum PutReply: Int, Sendable, Equatable {
        case cached        = 0
        case malformed     = 1
        case invalidConfig = 2
        case writeFailed   = 3

        public init(_ outcome: TunnelConfigCache.PutOutcome) {
            switch outcome {
            case .cached:                    self = .cached
            case .refused(.malformed, _):     self = .malformed
            case .refused(.invalidConfig, _): self = .invalidConfig
            case .refused(.writeFailed, _):   self = .writeFailed
            }
        }
    }

    public enum RevokeReply: Int, Sendable, Equatable {
        case removed          = 0
        case nothingToRemove  = 1
        case keptAnotherUsers = 2
        case failed           = 3

        public init(_ outcome: TunnelConfigCache.RevokeOutcome) {
            switch outcome {
            case .removed:          self = .removed
            case .nothingToRemove:  self = .nothingToRemove
            case .keptAnotherUsers: self = .keptAnotherUsers
            case .failed:           self = .failed
            }
        }

        public var leavesNothingOfTheCallers: Bool { self != .failed }
    }

    public enum KillSwitchReply: Int, Sendable, Equatable {
        case set         = 0
        case nothingHeld = 1
        case failed      = 2

        public init(_ outcome: TunnelConfigCache.KillSwitchOutcome) {
            switch outcome {
            case .set:         self = .set
            case .nothingHeld: self = .nothingHeld
            case .failed:      self = .failed
            }
        }

        public var recordAgrees: Bool { self != .failed }
    }

    public enum AnalyticsErase: Int, Sendable, Equatable, Comparable {
        case reset           = 0
        case accountDeletion = 1

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum EraseAnalyticsReply: Int, Sendable, Equatable {
        case removed         = 0
        case nothingToRemove = 1
        case failed          = 2

        public var confirmsTheErase: Bool { self != .failed }
    }

    static func analyticsDirectory(user: uid_t, account: Data, container: URL? = nil) -> URL? {
        guard account.count == TunnelConfigCache.accountLength,
              let root = container ?? AppGroup.defaultContainer() else { return nil }
        return AnalyticsLedger.analyticsDirectory(in: root)
            .appendingPathComponent(String(user), isDirectory: true)
            .appendingPathComponent(hex(account), isDirectory: true)
    }

    public static func recordedAnalyticsDirectory(container: URL? = nil) -> AppGroup.TunnelAnalyticsDirectory? {
        guard let root = container ?? AppGroup.defaultContainer(),
              let bytes = try? Data(contentsOf: TunnelConfigCache.url(in: root)),
              let record = TunnelConfigCache.decode(bytes),
              let url = analyticsDirectory(user: record.putter, account: record.account, container: root) else { return nil }
        return AppGroup.TunnelAnalyticsDirectory(url: url, isPending: false)
    }

    @discardableResult
    public static func createRecordedAnalyticsDirectory(_ directory: URL) -> Bool {
        guard !isMarkedDeleted(directory) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return true
        } catch {
            return false
        }
    }

    static func deletionMark(of directory: URL) -> URL {
        directory.deletingLastPathComponent().appendingPathComponent(directory.lastPathComponent + ".deleted")
    }

    private static func isMarkedDeleted(_ directory: URL) -> Bool {
        var info = stat()
        return deletionMark(of: directory).withUnsafeFileSystemRepresentation { path in
            guard let path else { return true }
            return lstat(path, &info) == 0 || errno != ENOENT
        }
    }

    static func clearDeletionMark(user: uid_t, account: Data, container: URL?) {
        guard let directory = analyticsDirectory(user: user, account: account, container: container) else { return }
        try? FileManager.default.removeItem(at: deletionMark(of: directory))
    }

    public static func recordedKillSwitch(container: URL? = nil) -> Bool? {
        guard let root = container ?? AppGroup.defaultContainer(),
              let bytes = try? Data(contentsOf: TunnelConfigCache.url(in: root)),
              let record = TunnelConfigCache.decode(bytes) else { return nil }
        return record.killSwitch
    }

    static func analyticsDocument(user: uid_t, account: Data, container: URL?) -> Data? {
        guard let directory = analyticsDirectory(user: user, account: account, container: container) else { return nil }
        return try? Data(contentsOf: AnalyticsLedger.url(named: AnalyticsLedger.tunnelDocumentName, in: directory))
    }

    static func eraseAnalytics(user: uid_t, account: Data, kind: AnalyticsErase, container: URL?,
                               removeItem: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) })
        -> EraseAnalyticsReply {
        guard account.count == TunnelConfigCache.accountLength else { return .failed }
        guard let root = container ?? AppGroup.defaultContainer(),
              let directory = analyticsDirectory(user: user, account: account, container: root) else {
            return .nothingToRemove
        }
        if kind == .accountDeletion {
            var marked = true
            do {
                try FileManager.default.createDirectory(at: directory.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try Data().write(to: deletionMark(of: directory))
            } catch {
                marked = false
            }
            do {
                try removeItem(directory)
                return marked ? .removed : .failed
            } catch {
                return !marked || FileManager.default.fileExists(atPath: directory.path) ? .failed : .nothingToRemove
            }
        }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return .nothingToRemove
        } catch {
            return .failed
        }
        var reply: EraseAnalyticsReply = names.isEmpty ? .nothingToRemove : .removed
        for name in names {
            do {
                try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            } catch CocoaError.fileNoSuchFile {
            } catch {
                reply = .failed
            }
        }
        return reply
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    public enum Event: Sendable, Equatable {
        case accepted
        case put(TunnelConfigCache.PutOutcome)
        case revoke(TunnelConfigCache.RevokeOutcome)
        case killSwitch(on: Bool, TunnelConfigCache.KillSwitchOutcome)
        case state(held: Bool)
        case analytics(answered: Bool)
        case eraseAnalytics(TunnelControl.AnalyticsErase?, TunnelControl.EraseAnalyticsReply)
        #if MORKE_PROFILE_CONFIRM
        case copies(isHeld: Bool, isRestGone: Bool)
        #endif
    }

    public static let exitDelayAfterStop: DispatchTimeInterval = .milliseconds(500)
    public static let idleExitInterval: Duration = .seconds(30)
    public static let providerStarts = StartCounter(exitOnFailure: { exit(EXIT_SUCCESS) })

    public static func idleExitDue(tunnelRunning: Bool, requestsInFlight: Int, sinceLastRequest: Duration,
                                   startPending: Bool) -> Bool {
        !tunnelRunning && requestsInFlight == 0 && !startPending && sinceLastRequest >= idleExitInterval
    }

    public static func watchIdleExit(_ starts: StartCounter = providerStarts, exit: @escaping @Sendable () -> Void) {
        let mark = starts.mark()
        queue.asyncAfter(deadline: .now() + idleExitInterval / .seconds(1)) {
            if !starts.exitIfIdle(since: mark, exit: exit) {
                watchIdleExit(starts, exit: exit)
            }
        }
    }

    public final class StartCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var generation = 0
        private var latestTunnel: Int?
        private var runningTunnel: Int?
        private let exitOnFailure: (@Sendable () -> Void)?
        private var pendingFailure: Int?
        private var requestsInFlight = 0
        private var lastRequest: SuspendingClock.Instant

        public init(now: SuspendingClock.Instant = .now, exitOnFailure: (@Sendable () -> Void)? = nil) {
            lastRequest = now
            self.exitOnFailure = exitOnFailure
        }

        public func noteStart() {
            lock.withLock {
                generation += 1
                latestTunnel = nil
            }
        }

        fileprivate func notePut() {
            lock.withLock {
                generation += 1
                if runningTunnel == nil { latestTunnel = nil }
            }
        }

        public func tunnelBegins() -> Int {
            lock.lock(); defer { lock.unlock() }
            generation += 1
            latestTunnel = generation
            runningTunnel = generation
            return generation
        }

        public func tunnelEnds(_ tunnel: Int?) {
            lock.lock(); defer { lock.unlock() }
            guard let tunnel, runningTunnel == tunnel else { return }
            runningTunnel = nil
            scheduleFailureExit(since: tunnel)
        }

        public func stopBegins(_ tunnel: Int?) -> Int? {
            lock.withLock {
                guard tunnel == latestTunnel else { return nil }
                latestTunnel = nil
                generation += 1
                return generation
            }
        }

        private func scheduleFailureExit(since mark: Int) {
            guard let exitOnFailure, generation == mark, latestTunnel != nil, runningTunnel == nil,
                  pendingFailure != mark else { return }
            pendingFailure = mark
            TunnelControl.queue.asyncAfter(deadline: .now() + TunnelControl.exitDelayAfterStop) { [self] in
                exitUnlessStarted(since: mark) {
                    pendingFailure = nil
                    if requestsInFlight == 0 {
                        exitOnFailure()
                    } else {
                        scheduleFailureExit(since: mark)
                    }
                }
            }
        }

        #if MORKE_MAC_LIVE_CHANGE
        fileprivate func liveChangeFailed(since mark: Int) {
            lock.withLock { scheduleFailureExit(since: mark) }
        }
        #endif

        public func requestBegins() {
            lock.lock(); requestsInFlight += 1; lock.unlock()
        }

        public func requestEnds(now: SuspendingClock.Instant = .now) {
            lock.lock(); defer { lock.unlock() }
            requestsInFlight -= 1
            lastRequest = now
        }

        @discardableResult
        public func exitIfIdle(since mark: Int, now: SuspendingClock.Instant = .now, exit: () -> Void) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard pendingFailure != generation,
                  TunnelControl.idleExitDue(tunnelRunning: runningTunnel != nil, requestsInFlight: requestsInFlight,
                                            sinceLastRequest: now - lastRequest, startPending: generation != mark)
            else { return false }
            exit()
            return true
        }

        public func mark() -> Int {
            lock.lock(); defer { lock.unlock() }
            return generation
        }

        @discardableResult
        public func exitUnlessStarted(since mark: Int?, exit: () -> Void) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard generation == mark else { return false }
            exit()
            return true
        }
    }
}

public final class TunnelControlService: NSObject, TunnelControlXPC, Sendable {
    private let caller: uid_t
    private let container: URL?
    private let starts: TunnelControl.StartCounter
    private let report: @Sendable (TunnelControl.Event) -> Void

    public init(caller: uid_t, container: URL? = nil, starts: TunnelControl.StartCounter = TunnelControl.providerStarts,
                report: @escaping @Sendable (TunnelControl.Event) -> Void) {
        self.caller = caller
        self.container = container
        self.starts = starts
        self.report = report
    }

    public func put(config: Data, killSwitch: Bool, account: Data, reply: @escaping (Int) -> Void) {
        #if MORKE_MAC_LIVE_CHANGE
        put(config: config, killSwitch: killSwitch, account: account, during: TunnelControl.liveChange, reply: reply)
        #else
        store(config, killSwitch: killSwitch, account: account, reply: reply)
        #endif
    }

    private func store(_ config: Data, killSwitch: Bool, account: Data, reply: (Int) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        let outcome = TunnelControl.queue.sync {
            let outcome = TunnelConfigCache.acceptPut(config: config, killSwitch: killSwitch, account: account,
                                                      putter: caller, container: container)
            if outcome == .cached {
                starts.notePut()
                TunnelControl.clearDeletionMark(user: caller, account: account, container: container)
            }
            return outcome
        }
        report(.put(outcome))
        reply(TunnelControl.PutReply(outcome).rawValue)
    }

    public func revoke(reply: @escaping (Int) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        let outcome = TunnelControl.queue.sync {
            TunnelConfigCache.acceptRevoke(caller: caller, container: container)
        }
        report(.revoke(outcome))
        reply(TunnelControl.RevokeReply(outcome).rawValue)
    }

    public func setKillSwitch(on: Bool, reply: @escaping (Int) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        #if MORKE_MAC_ARMED_CHANGE && MORKE_MAC_LIVE_CHANGE
        let outcome = TunnelControl.queue.sync { () -> TunnelConfigCache.KillSwitchOutcome in
            let state = TunnelConfigCache.state(caller: caller, container: container)
            guard !state.held || state.putByCaller else { return .failed(errno: nil) }
            return TunnelConfigCache.acceptKillSwitch(on, container: container)
        }
        #else
        let outcome = TunnelControl.queue.sync {
            TunnelConfigCache.acceptKillSwitch(on, container: container)
        }
        #endif
        report(.killSwitch(on: on, outcome))
        reply(TunnelControl.KillSwitchReply(outcome).rawValue)
    }

    public func state(reply: @escaping (Bool, Data?, Bool) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        let state = TunnelControl.queue.sync {
            TunnelConfigCache.state(caller: caller, container: container)
        }
        report(.state(held: state.held))
        reply(state.held, state.account, state.putByCaller)
    }

    public func analytics(account: Data, reply: @escaping (Data?) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        let document = TunnelControl.queue.sync {
            TunnelControl.analyticsDocument(user: caller, account: account, container: container)
        }
        report(.analytics(answered: document != nil))
        reply(document)
    }

    public func eraseAnalytics(account: Data, kind: Int, reply: @escaping (Int) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        guard let kind = TunnelControl.AnalyticsErase(rawValue: kind) else {
            report(.eraseAnalytics(nil, .failed))
            reply(TunnelControl.EraseAnalyticsReply.failed.rawValue)
            return
        }
        let outcome = TunnelControl.queue.sync {
            TunnelControl.eraseAnalytics(user: caller, account: account, kind: kind, container: container)
        }
        report(.eraseAnalytics(kind, outcome))
        reply(outcome.rawValue)
    }

    #if MORKE_PROFILE_CONFIRM
    public func copies(reply: @escaping (Data?, Bool) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        let copies = TunnelControl.queue.sync {
            TunnelConfigCache.copies(caller: caller, container: container)
        }
        report(.copies(isHeld: copies.held != nil, isRestGone: copies.isRestGone))
        reply(copies.held, copies.isRestGone)
    }
    #endif

    #if MORKE_MAC_LIVE_CHANGE
    func put(config: Data, killSwitch: Bool, account: Data, during change: TunnelControl.LiveChange,
             reply: (Int) -> Void) {
        starts.requestBegins()
        defer { starts.requestEnds() }
        #if MORKE_MAC_ARMED_CHANGE
        let result = TunnelControl.queue.sync { () -> TunnelConfigCache.PutOutcome in
            guard change.allowsPut(caller: caller, account: account, killSwitch: killSwitch, container: container) else {
                return .refused(.writeFailed, errno: nil)
            }
            guard change.admits(config, killSwitch: killSwitch) else { return .refused(.invalidConfig, errno: nil) }
            let outcome = TunnelConfigCache.acceptPut(config: config, killSwitch: killSwitch, account: account,
                                                      putter: caller, container: container)
            if outcome == .cached {
                starts.notePut()
                TunnelControl.clearDeletionMark(user: caller, account: account, container: container)
            }
            return outcome
        }
        report(.put(result))
        reply(TunnelControl.PutReply(result).rawValue)
        #else
        guard change.admits(config, killSwitch: killSwitch) else {
            reply(TunnelControl.PutReply.invalidConfig.rawValue)
            return
        }
        store(config, killSwitch: killSwitch, account: account, reply: reply)
        #endif
    }

    #if MORKE_MAC_ARMED_CHANGE
    public func changeLive(configID: Data, checking: Bool, reply: @escaping (Int) -> Void) {
        changeLive(over: TunnelControl.liveChange, configID: configID, checking: checking, reply: reply)
    }
    #else
    public func changeLive(reply: @escaping (Int) -> Void) {
        changeLive(over: TunnelControl.liveChange, reply: reply)
    }
    #endif

    func changeLive(over change: TunnelControl.LiveChange, configID: Data? = nil, checking: Bool = false,
                    reply: @escaping (Int) -> Void) {
        starts.requestBegins()
        let mark = starts.mark()
        nonisolated(unsafe) let reply = reply
        change.ask(caller: caller, container: container, configID: configID, checking: checking) { [starts] outcome in
            if outcome == .failed {
                reply(outcome.rawValue)
                starts.liveChangeFailed(since: mark)
                starts.requestEnds()
            } else {
                starts.requestEnds()
                reply(outcome.rawValue)
            }
        }
    }
    #endif
}

#if MORKE_MAC_LIVE_CHANGE
public protocol LiveChangeEngine: AnyObject, Sendable {
    var isStopped: Bool { get }
    #if MORKE_MAC_ARMED_CHANGE
    var stoppedForFailure: Bool { get }
    func confirm() -> Bool
    #endif
    func check(_ configJSON: String) throws
    func close() -> Bool
    func start(_ configJSON: String) throws -> Bool
    func end(_ error: any Error)
}

extension TunnelControl {
    public static let liveChange = LiveChange()

    public static func configID(_ config: Data) -> Data { TunnelConfigCache.sha256(config) }

    public static func storedConfigID(container: URL? = nil) -> Data? {
        guard let root = container ?? AppGroup.defaultContainer(),
              let bytes = try? Data(contentsOf: TunnelConfigCache.url(in: root)),
              let record = TunnelConfigCache.decode(bytes) else { return nil }
        return configID(record.config)
    }

    #if MORKE_MAC_ARMED_CHANGE
    public final class AppliedSettings: @unchecked Sendable {
        public struct Request: Equatable, Sendable {
            let mtu: Int32
            let autoRoute: Bool
            let ipv4: [String]
            let ipv6: [String]
            let dns: [String]

            public init(mtu: Int32, autoRoute: Bool, ipv4: [String], ipv6: [String], dns: [String]) {
                self.mtu = mtu
                self.autoRoute = autoRoute
                self.ipv4 = ipv4
                self.ipv6 = ipv6
                self.dns = dns
            }
        }

        private let lock = NSLock()
        private var current: (request: Request, descriptor: Int32, name: String)?

        public init() {}

        public func reuse(_ request: Request?, interface: (Int32) -> String?) -> Int32? {
            lock.withLock {
                guard let current, current.request == request, interface(current.descriptor) == current.name else {
                    self.current = nil
                    return nil
                }
                return current.descriptor
            }
        }

        public func applied(_ request: Request?, descriptor: Int32, interface: String?) {
            lock.withLock {
                if let request, descriptor >= 0, let interface {
                    current = (request, descriptor, interface)
                } else {
                    current = nil
                }
            }
        }
    }
    #endif

    public enum LiveChangeReply: Int, Sendable, Equatable {
        case changed         = 0
        case noTunnel        = 1
        case busy            = 2
        case nothingHeld     = 3
        case notTheCallers   = 4
        case needsNewSession = 5
        case stopped         = 6
        case failed          = 7
    }

    public final class LiveChange: @unchecked Sendable {
        public struct Session: Sendable {
            let engine: any LiveChangeEngine
            let killSwitch: Bool
            let numbers: URL?

            var running: Data?

            public init(engine: any LiveChangeEngine, killSwitch: Bool, numbers: URL?, running: Data? = nil) {
                self.engine = engine
                self.killSwitch = killSwitch
                self.numbers = numbers
                self.running = running
            }
        }

        private enum Stage {
            case noTunnel
            case up(Session)
            case changing(Session)

            var session: Session? {
                switch self {
                case .noTunnel: nil
                case .up(let session), .changing(let session): session
                }
            }
        }

        private enum Terms {
            case config(TunnelConfigCache.Record, Data)
            case refused(LiveChangeReply)
        }

        private static let log = Logger(subsystem: MorkeLog.subsystem, category: "tunnel")

        private let lock = NSLock()
        private var stage = Stage.noTunnel

        public init() {}

        public func tunnelIsUp(_ session: Session) {
            lock.withLock {
                if !session.engine.isStopped { stage = .up(session) }
            }
        }

        public func tunnelStops(_ engine: any LiveChangeEngine) {
            lock.withLock {
                if stage.session?.engine === engine { stage = .noTunnel }
            }
        }

        #if MORKE_MAC_ARMED_CHANGE
        func allowsPut(caller: uid_t, account: Data, killSwitch: Bool, container: URL?) -> Bool {
            let state = TunnelConfigCache.state(caller: caller, container: container)
            switch lock.withLock({ stage }) {
            case .noTunnel:
                guard state.held, !state.putByCaller else { return true }
                return !killSwitch && recordedKillSwitch(container: container) == false
            case .changing: return false
            case .up(let session):
                guard !state.held || state.putByCaller && state.account == account else { return false }
                guard let numbers = session.numbers else { return false }
                return numbers == analyticsDirectory(user: caller, account: account, container: container)
            }
        }
        #endif

        func admits(_ config: Data, killSwitch: Bool) -> Bool {
            guard let session = lock.withLock({ stage.session }),
                  let runnable = try? SingBoxGVisorStack.forStart(SingBoxConfig(raw: config), includeAllNetworks: killSwitch),
                  let configJSON = String(data: runnable.raw, encoding: .utf8) else { return true }
            do {
                try session.engine.check(configJSON)
                return true
            } catch {
                Self.log.error("live change: the engine refuses the new config before anything is stored or stopped; the tunnel is untouched (T-CFG-92)")
                return false
            }
        }

        public func ask(caller: uid_t, container: URL? = nil, configID: Data? = nil, checking: Bool = false,
                        reply: @escaping @Sendable (LiveChangeReply) -> Void) {
            if checking {
                let result = TunnelControl.queue.sync { () -> LiveChangeReply in
                    switch lock.withLock({ stage }) {
                    case .noTunnel: return .noTunnel
                    case .changing: return .busy
                    case .up(let session):
                        switch Self.terms(of: session, caller: caller, container: container, expected: configID) {
                        case .refused(let code): return code
                        case .config(_, let id): return session.running == id ? .changed : .needsNewSession
                        }
                    }
                }
                reply(result)
                return
            }
            let answer: @Sendable (LiveChangeReply) -> Void = { outcome in
                Self.note(outcome)
                reply(outcome)
            }
            let claim: Result<Session, Refused> = lock.withLock {
                switch stage {
                case .noTunnel:
                    return .failure(Refused(reply: .noTunnel))
                case .changing:
                    return .failure(Refused(reply: .busy))
                case .up(let session):
                    stage = .changing(session)
                    return .success(session)
                }
            }
            switch claim {
            case .failure(let refused):
                answer(refused.reply)
            case .success(let session):
                Self.log.notice("live change: asked for, the session is to stay (T-CFG-92)")
                DispatchQueue.global(qos: .userInitiated).async {
                    answer(self.run(session, caller: caller, container: container, expected: configID))
                }
            }
        }

        private struct Refused: Error {
            let reply: LiveChangeReply
        }

        private func run(_ session: Session, caller: uid_t, container: URL?, expected: Data?) -> LiveChangeReply {
            let configJSON: String
            var changed = session
            switch TunnelControl.queue.sync(execute: { Self.terms(of: session, caller: caller, container: container, expected: expected) }) {
            case .refused(let reply):
                return move(session, to: .up(session)) ? reply : stopCame(to: session)
            case .config(let stored, let id):
                guard let runnable = try? SingBoxGVisorStack.forStart(SingBoxConfig(raw: stored.config), includeAllNetworks: stored.killSwitch),
                      let json = String(data: runnable.raw, encoding: .utf8), !json.isEmpty else {
                    return move(session, to: .up(session)) ? .nothingHeld : stopCame(to: session)
                }
                configJSON = json
                changed.running = id
            }
            guard isOurs(session) else { return stopCame(to: session) }
            Self.log.notice("live change: the former engine is told to end (T-CFG-92)")
            guard session.engine.close(), isOurs(session) else { return stopCame(to: session) }
            #if MORKE_MAC_ARMED_CHANGE
            func invalidated() -> LiveChangeReply? {
                let valid = TunnelControl.queue.sync {
                    Self.terms(of: session, caller: caller, container: container, expected: changed.running)
                }
                guard case .refused(let reason) = valid else { return nil }
                guard move(session, to: .noTunnel) else { return stopCame(to: session) }
                session.engine.end(CancellationError())
                return reason
            }
            if let refused = invalidated() { return refused }
            guard isOurs(session) else { return stopCame(to: session) }
            #endif
            Self.log.notice("live change: the former engine is down, the new one starts on the stored config (T-CFG-92)")
            do {
                guard try session.engine.start(configJSON) else { return stopCame(to: session) }
                #if MORKE_MAC_ARMED_CHANGE
                if let refused = invalidated() { return refused }
                guard isOurs(session), session.engine.confirm() else { return stopCame(to: session) }
                #endif
                guard move(session, to: .up(changed)) else { return stopCame(to: session) }
                return .changed
            } catch {
                guard move(session, to: .noTunnel) else { return stopCame(to: session) }
                Self.log.error("live change: the new engine did not start — \(FailedEngineStart.summary(of: error), privacy: .public) (T-CFG-92)")
                session.engine.end(error)
                return .failed
            }
        }

        private func stopCame(to session: Session) -> LiveChangeReply {
            tunnelStops(session.engine)
            #if MORKE_MAC_ARMED_CHANGE
            if session.engine.stoppedForFailure { return .failed }
            #endif
            return .stopped
        }

        private func isOurs(_ session: Session) -> Bool {
            guard !session.engine.isStopped else { return false }
            return lock.withLock { stage.session?.engine === session.engine }
        }

        private func move(_ session: Session, to next: Stage) -> Bool {
            guard !session.engine.isStopped else { return false }
            return lock.withLock {
                guard case .changing(let running) = stage, running.engine === session.engine else { return false }
                stage = next
                return true
            }
        }

        private static func terms(of session: Session, caller: uid_t, container: URL?, expected: Data?) -> Terms {
            guard let root = container ?? AppGroup.defaultContainer(),
                  let bytes = try? Data(contentsOf: TunnelConfigCache.url(in: root)),
                  let record = TunnelConfigCache.decode(bytes) else { return .refused(.nothingHeld) }
            guard record.putter == caller, let numbers = session.numbers,
                  analyticsDirectory(user: caller, account: record.account, container: root) == numbers else { return .refused(.notTheCallers) }
            let id = configID(record.config)
            guard expected == nil || expected == id else { return .refused(.nothingHeld) }
            guard record.killSwitch == session.killSwitch else { return .refused(.needsNewSession) }
            return .config(record, id)
        }

        private static func note(_ outcome: LiveChangeReply) {
            switch outcome {
            case .changed:
                log.notice("live change: the new engine runs in the session that was up (T-CFG-92)")
            case .noTunnel:
                log.notice("live change: refused, no tunnel is up (T-CFG-92)")
            case .busy:
                log.notice("live change: refused, another change is running (T-CFG-92)")
            case .nothingHeld:
                log.error("live change: the requested config is absent or was replaced (T-CFG-92)")
            case .notTheCallers:
                log.error("live change: the stored config or the session is another macOS user's or account's (T-CFG-92)")
            case .needsNewSession:
                log.notice("live change: refused, the Kill Switch is not the one this session began with; the tunnel is untouched (T-CFG-92)")
            case .stopped:
                log.notice("live change: a stop came first, nothing more is started (T-CFG-92)")
            case .failed:
                log.error("live change: the session ends as a failed one, the former config is not started again (T-CFG-92)")
            }
        }
    }
}
#endif

public final class TunnelControlListenerDelegate: NSObject, NSXPCListenerDelegate, Sendable {
    private let container: URL?
    private let report: @Sendable (TunnelControl.Event) -> Void

    public init(container: URL? = nil, report: @escaping @Sendable (TunnelControl.Event) -> Void) {
        self.container = container
        self.report = report
    }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = TunnelControl.interface()
        connection.exportedObject = TunnelControlService(
            caller: connection.effectiveUserIdentifier, container: container, report: report
        )
        connection.resume()
        report(.accepted)
        return true
    }
}

public final class TunnelControlListener {
    public let listener: NSXPCListener
    private let delegate: TunnelControlListenerDelegate

    public init(
        listener: NSXPCListener,
        clientRequirement: String,
        container: URL? = nil,
        report: @escaping @Sendable (TunnelControl.Event) -> Void = { _ in }
    ) {
        self.listener = listener
        self.delegate = TunnelControlListenerDelegate(container: container, report: report)
        listener.setConnectionCodeSigningRequirement(clientRequirement)
        listener.delegate = delegate
    }

    public static func machService(report: @escaping @Sendable (TunnelControl.Event) -> Void) -> TunnelControlListener {
        TunnelControlListener(
            listener: NSXPCListener(machServiceName: TunnelControl.machServiceName),
            clientRequirement: TunnelControl.clientRequirement,
            report: report
        )
    }

    public func resume() { listener.resume() }
    public func invalidate() { listener.invalidate() }
}
#endif
