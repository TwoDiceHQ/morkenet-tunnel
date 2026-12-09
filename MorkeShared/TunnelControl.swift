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

@objc(MorkeTunnelControl)
public protocol TunnelControlXPC {
    func put(config: Data, killSwitch: Bool, account: Data, reply: @escaping (Int) -> Void)
    func setKillSwitch(on: Bool, reply: @escaping (Int) -> Void)
    func revoke(reply: @escaping (Int) -> Void)
    func state(reply: @escaping (Bool, Data?, Bool) -> Void)
    @objc optional func analytics(account: Data, reply: @escaping (Data?) -> Void)
    @objc optional func eraseAnalytics(account: Data, kind: Int, reply: @escaping (Int) -> Void)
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
    }

    public static let exitDelayAfterStop: DispatchTimeInterval = .milliseconds(500)
    public static let idleExitInterval: Duration = .seconds(30)
    public static let providerStarts = StartCounter()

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
        private var starts = 0
        private var tunnels = 0
        private var runningTunnel: Int?
        private var requestsInFlight = 0
        private var lastRequest: SuspendingClock.Instant

        public init(now: SuspendingClock.Instant = .now) {
            lastRequest = now
        }

        public func noteStart() {
            lock.lock(); starts += 1; lock.unlock()
        }

        public func tunnelBegins() -> Int {
            lock.lock(); defer { lock.unlock() }
            tunnels += 1
            runningTunnel = tunnels
            return tunnels
        }

        public func tunnelEnds(_ tunnel: Int?) {
            lock.lock(); defer { lock.unlock() }
            if let tunnel, runningTunnel == tunnel { runningTunnel = nil }
        }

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
            guard TunnelControl.idleExitDue(tunnelRunning: runningTunnel != nil, requestsInFlight: requestsInFlight,
                                            sinceLastRequest: now - lastRequest, startPending: starts != mark)
            else { return false }
            exit()
            return true
        }

        public func mark() -> Int {
            lock.lock(); defer { lock.unlock() }
            return starts
        }

        public func noStart(since mark: Int) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return starts == mark
        }

        @discardableResult
        public func exitUnlessStarted(since mark: Int, exit: () -> Void) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard starts == mark else { return false }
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
        starts.requestBegins()
        defer { starts.requestEnds() }
        let outcome = TunnelControl.queue.sync {
            let outcome = TunnelConfigCache.acceptPut(config: config, killSwitch: killSwitch, account: account,
                                                      putter: caller, container: container)
            if outcome == .cached {
                starts.noteStart()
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
        let outcome = TunnelControl.queue.sync {
            TunnelConfigCache.acceptKillSwitch(on, container: container)
        }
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
}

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
