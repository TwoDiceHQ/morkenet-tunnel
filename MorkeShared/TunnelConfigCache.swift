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
import CommonCrypto

public nonisolated enum TunnelConfigCache {

    public static let formatVersion: UInt8 = 4
    static let magic = Data("MKTC".utf8)
    static let digestLength = Int(CC_SHA256_DIGEST_LENGTH)
    public static let accountLength = digestLength
    static let headerLength = 4 + 1 + 1 + 4 + accountLength + 4 + digestLength
    static let stagingName = AppGroup.tunnelConfigCacheName + ".staging"
    static let retiredNames = [
        AppGroup.tunnelConfigCacheName + ".previous",
        AppGroup.tunnelConfigCacheName + ".used-token",
    ]

    public struct Record: Sendable, Equatable {
        public let config: Data
        public let killSwitch: Bool
        public let account: Data
        public let putter: uid_t
    }

    public enum Refusal: String, Sendable, Equatable {
        case noContainer       = "no App Group container"
        case absent            = "no cached config"
        case unreadable        = "cached config unreadable"
        case unsupportedFormat = "cached config in an unknown format or corrupt"
        case notRunnable       = "cached config is not a JSON object, the TUN stack cannot be set"
    }

    public enum Discard: Sendable, Equatable {
        case notNeeded
        case removed
        case failed(errno: Int32?)
    }

    public enum ReadOutcome: Sendable, Equatable {
        case config(Data)
        case refused(Refusal, Discard)
    }

    public enum WriteFailure: Error, Sendable, Equatable {
        case noContainer
        case emptyConfig
        case malformedAccount
        case posix(errno: Int32)
    }

    public static func url(in container: URL) -> URL {
        container.appendingPathComponent(AppGroup.tunnelConfigCacheName)
    }

    public struct StartDecision: Sendable, Equatable {
        public let outcome: ReadOutcome
        public let optionsIgnored: Bool
        public let killSwitch: Bool
    }

    public static func startConfig(options: [String: Any]?, container: URL? = nil) -> StartDecision {
        let ignored = !(options ?? [:]).isEmpty
        guard let container = container ?? AppGroup.defaultContainer() else {
            return StartDecision(outcome: .refused(.noContainer, .notNeeded), optionsIgnored: ignored, killSwitch: false)
        }
        switch load(url(in: container)) {
        case .absent:
            return StartDecision(outcome: .refused(.absent, .notNeeded), optionsIgnored: ignored, killSwitch: false)
        case .unreadable:
            return StartDecision(outcome: .refused(.unreadable, .notNeeded), optionsIgnored: ignored, killSwitch: false)
        case .corrupt:
            return StartDecision(outcome: .refused(.unsupportedFormat, discard(container: container)),
                                 optionsIgnored: ignored, killSwitch: false)
        case .record(let record):
            guard let runnable = try? SingBoxGVisorStack.forStart(SingBoxConfig(raw: record.config),
                                                                  includeAllNetworks: record.killSwitch) else {
                return StartDecision(outcome: .refused(.notRunnable, discard(container: container)),
                                     optionsIgnored: ignored, killSwitch: false)
            }
            return StartDecision(outcome: .config(runnable.raw), optionsIgnored: ignored,
                                 killSwitch: record.killSwitch)
        }
    }

    public enum PutRefusal: String, Sendable, Equatable {
        case malformed     = "put malformed (an empty config, or an account that is not a hash)"
        case invalidConfig = "put config is not a JSON object"
        case writeFailed   = "config cache write failed"
    }

    public enum PutOutcome: Sendable, Equatable {
        case cached
        case refused(PutRefusal, errno: Int32?)
    }

    public static func acceptPut(
        config: Data,
        killSwitch: Bool,
        account: Data,
        putter: uid_t,
        container: URL? = nil
    ) -> PutOutcome {
        guard !config.isEmpty, account.count == accountLength else { return .refused(.malformed, errno: nil) }
        do {
            _ = try SingBoxGVisorStack.applying(to: SingBoxConfig(raw: config))
        } catch {
            return .refused(.invalidConfig, errno: nil)
        }
        do {
            try write(config, killSwitch: killSwitch, account: account, putter: putter, container: container)
        } catch WriteFailure.posix(let code) {
            return .refused(.writeFailed, errno: code)
        } catch {
            return .refused(.writeFailed, errno: nil)
        }
        return .cached
    }

    public enum RevokeOutcome: Sendable, Equatable {
        case removed
        case nothingToRemove
        case keptAnotherUsers
        case failed(errno: Int32?)
    }

    public static func acceptRevoke(caller: uid_t, container: URL? = nil) -> RevokeOutcome {
        guard let container = container ?? AppGroup.defaultContainer() else { return .nothingToRemove }
        switch load(url(in: container)) {
        case .absent:
            return .nothingToRemove
        case .record(let record) where record.putter != caller:
            return .keptAnotherUsers
        case .record, .unreadable, .corrupt:
            switch discard(container: container) {
            case .removed, .notNeeded: return .removed
            case .failed(let code):    return .failed(errno: code)
            }
        }
    }

    public enum KillSwitchOutcome: Sendable, Equatable {
        case set
        case nothingHeld
        case failed(errno: Int32?)
    }

    public static func acceptKillSwitch(_ on: Bool, container: URL? = nil) -> KillSwitchOutcome {
        guard let container = container ?? AppGroup.defaultContainer() else { return .nothingHeld }
        switch load(url(in: container)) {
        case .absent, .corrupt:
            return .nothingHeld
        case .unreadable:
            switch discard(container: container) {
            case .removed, .notNeeded: return .nothingHeld
            case .failed(let code):    return .failed(errno: code)
            }
        case .record(let record) where record.killSwitch == on:
            return .set
        case .record(let record):
            do {
                try write(record.config, killSwitch: on, account: record.account, putter: record.putter,
                          container: container)
            } catch WriteFailure.posix(let code) {
                return .failed(errno: code)
            } catch {
                return .failed(errno: nil)
            }
            return .set
        }
    }

    public static func state(caller: uid_t, container: URL? = nil) -> TunnelControl.State {
        guard let container = container ?? AppGroup.defaultContainer(),
              case .record(let record) = load(url(in: container)) else {
            return TunnelControl.State(held: false, account: nil, putByCaller: false)
        }
        let mine = record.putter == caller
        return TunnelControl.State(held: true, account: mine ? record.account : nil, putByCaller: mine)
    }

    #if MORKE_PROFILE_CONFIRM
    static let copyNames = Set(retiredNames + [stagingName, "configuration.json"])

    public static func copies(caller: uid_t, container: URL? = nil) -> TunnelControl.Copies {
        guard let container = container ?? AppGroup.defaultContainer() else {
            return TunnelControl.Copies(held: nil, isRestGone: false)
        }
        for copy in lookForCopies(in: container).found {
            _ = copy.withUnsafeFileSystemRepresentation { unlink($0!) }
        }
        let left = lookForCopies(in: container)
        var held: Data?
        if case .record(let record) = load(url(in: container)), record.putter == caller {
            held = sha256(record.config)
        }
        return TunnelControl.Copies(held: held, isRestGone: left.found.isEmpty && left.isWhole)
    }

    private static func lookForCopies(in container: URL) -> (found: [URL], isWhole: Bool) {
        var isWhole = true
        let files = FileManager.default.enumerator(at: container, includingPropertiesForKeys: nil) { _, error in
            if posixCode(of: error) != ENOENT { isWhole = false }
            return true
        }
        guard let files else { return ([], false) }
        let found = files.compactMap { $0 as? URL }.filter { copyNames.contains($0.lastPathComponent) }
        return (found, isWhole)
    }
    #endif

    public static func write(
        _ config: Data,
        killSwitch: Bool = false,
        account: Data,
        putter: uid_t,
        container: URL? = nil
    ) throws {
        guard !config.isEmpty else { throw WriteFailure.emptyConfig }
        guard account.count == accountLength else { throw WriteFailure.malformedAccount }
        guard let container = container ?? AppGroup.defaultContainer() else { throw WriteFailure.noContainer }
        do {
            try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        } catch {
            throw WriteFailure.posix(errno: posixCode(of: error) ?? EIO)
        }
        let staging = container.appendingPathComponent(stagingName)
        let target = url(in: container)
        let bytes = encode(config, killSwitch: killSwitch, account: account, putter: putter)

        _ = staging.withUnsafeFileSystemRepresentation { unlink($0!) }
        let fd: Int32 = staging.withUnsafeFileSystemRepresentation {
            open($0!, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        }
        guard fd >= 0 else { throw WriteFailure.posix(errno: errno) }

        var failure: Int32 = 0
        if fchmod(fd, mode_t(0o600)) != 0 { failure = errno }
        if failure == 0 {
            failure = bytes.withUnsafeBytes { buffer -> Int32 in
                var offset = 0
                while offset < buffer.count {
                    let written = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        return errno
                    }
                    offset += written
                }
                return 0
            }
        }
        if failure == 0 { failure = fullSync(fd) }
        if close(fd) != 0, failure == 0 { failure = errno }
        if failure == 0 {
            let renamed: Int32 = staging.withUnsafeFileSystemRepresentation { from in
                target.withUnsafeFileSystemRepresentation { to in rename(from!, to!) == 0 ? 0 : errno }
            }
            failure = renamed
        }
        if failure != 0 {
            _ = staging.withUnsafeFileSystemRepresentation { unlink($0!) }
            throw WriteFailure.posix(errno: failure)
        }
        for name in retiredNames {
            _ = container.appendingPathComponent(name).withUnsafeFileSystemRepresentation { unlink($0!) }
        }
        let dirFD: Int32 = container.withUnsafeFileSystemRepresentation { open($0!, O_RDONLY | O_CLOEXEC) }
        guard dirFD >= 0 else { throw WriteFailure.posix(errno: errno) }
        let synced = fullSync(dirFD)
        close(dirFD)
        if synced != 0 { throw WriteFailure.posix(errno: synced) }
    }

    private static func fullSync(_ fd: Int32) -> Int32 {
        if fcntl(fd, F_FULLFSYNC) == 0 { return 0 }
        let code = errno
        guard code == ENOTSUP || code == EINVAL else { return code }
        return fsync(fd) == 0 ? 0 : errno
    }

    private enum Slot {
        case absent
        case unreadable
        case corrupt
        case record(Record)
    }

    private static func load(_ file: URL) -> Slot {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return .absent
        } catch {
            return .unreadable
        }
        guard let record = decode(data) else { return .corrupt }
        return .record(record)
    }

    @discardableResult
    public static func discard(container: URL? = nil) -> Discard {
        guard let container = container ?? AppGroup.defaultContainer() else { return .notNeeded }
        var outcome = Discard.removed
        for file in [url(in: container)] + retiredNames.map({ container.appendingPathComponent($0) }) {
            do {
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileNoSuchFile {
            } catch {
                if outcome == .removed { outcome = .failed(errno: posixCode(of: error)) }
            }
        }
        return outcome
    }

    static func encode(_ config: Data, killSwitch: Bool, account: Data, putter: uid_t) -> Data {
        var data = Data(capacity: headerLength + config.count)
        data.append(magic)
        data.append(formatVersion)
        data.append(killSwitch ? 1 : 0)
        var uid = UInt32(putter).bigEndian
        withUnsafeBytes(of: &uid) { data.append(contentsOf: $0) }
        data.append(account)
        var length = UInt32(clamping: config.count).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(sha256(config))
        data.append(config)
        return data
    }

    static func decode(_ data: Data) -> Record? {
        let bytes = Data(data)
        guard bytes.count > headerLength,
              bytes.prefix(4) == magic,
              bytes[4] == formatVersion,
              bytes[5] <= 1 else { return nil }
        let putter = bytes[6..<10].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let accountEnd = 10 + accountLength
        let account = Data(bytes[10..<accountEnd])
        let length = bytes[accountEnd..<(accountEnd + 4)].reduce(0) { ($0 << 8) | Int($1) }
        let digest = bytes[(accountEnd + 4)..<headerLength]
        let config = Data(bytes[headerLength...])
        guard config.count == length, sha256(config) == digest else { return nil }
        return Record(config: config, killSwitch: bytes[5] == 1, account: account, putter: uid_t(putter))
    }

    static func sha256(_ data: Data) -> Data {
        var digest = [UInt8](repeating: 0, count: digestLength)
        data.withUnsafeBytes { buffer in
            _ = CC_SHA256(buffer.baseAddress, CC_LONG(buffer.count), &digest)
        }
        return Data(digest)
    }

    private static func posixCode(of error: Error) -> Int32? {
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain { return Int32(nsError.code) }
        return (nsError.userInfo[NSUnderlyingErrorKey] as? NSError)
            .flatMap { $0.domain == NSPOSIXErrorDomain ? Int32($0.code) : nil }
    }
}
#endif
