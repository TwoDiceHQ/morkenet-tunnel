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

import Foundation
#if os(iOS) || os(tvOS)
import CryptoKit
#endif

public nonisolated enum AppGroup {
    #if os(macOS) && DEBUG
    public static let appGroupID = "group.tech.twodice.morke.dev"
    #else
    public static let appGroupID = "group.tech.twodice.morke"
    #endif
    public static let singBoxConfigKey = "singBoxConfigJSON"

    public static let macOSAuthenticatedKey = "macOSAuthenticated"

    public static let configGenerationKey = "configGeneration"

    static func defaultContainer() -> URL? {
        containerOverride ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    @TaskLocal public static var containerOverride: URL?

    public static func writableRoot(of container: URL) -> URL {
        #if os(tvOS)
        container.appendingPathComponent("Library/Caches", isDirectory: true)
        #else
        container
        #endif
    }

    public struct EngineSocketPlacement: Equatable, Sendable {
        public var basePath: String
        public var workingDirectory: URL?
    }

    public static func engineSocketPlacement(
        of container: URL,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) -> EngineSocketPlacement {
        #if os(tvOS)
        EngineSocketPlacement(basePath: ".", workingDirectory: temporaryDirectory)
        #else
        EngineSocketPlacement(basePath: writableRoot(of: container).path, workingDirectory: nil)
        #endif
    }

    static func fileURL(_ name: String, in container: URL) -> URL {
        writableRoot(of: container).appendingPathComponent(name)
    }

    static func preparedFileURL(_ name: String, in container: URL) -> URL {
        #if os(tvOS)
        if FileManager.default.fileExists(atPath: container.path) {
            try? FileManager.default.createDirectory(at: writableRoot(of: container), withIntermediateDirectories: true)
        }
        #endif
        return fileURL(name, in: container)
    }

    private static let onDemandRearmPendingName = "on-demand-rearm-pending"

    public static func setOnDemandRearmPending(_ pending: Bool, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        if pending {
            try? Data().write(to: preparedFileURL(onDemandRearmPendingName, in: container))
        } else {
            try? FileManager.default.removeItem(at: fileURL(onDemandRearmPendingName, in: container))
        }
    }

    public static func isOnDemandRearmPending(container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        return FileManager.default.fileExists(
            atPath: fileURL(onDemandRearmPendingName, in: container).path
        )
    }

    public struct StoredConfigOrigin: Codable, Equatable, Sendable {
        public var nodeId: Int
        public var dnsPreset: String

        public init(nodeId: Int, dnsPreset: String) {
            self.nodeId = nodeId
            self.dnsPreset = dnsPreset
        }
    }

    private static let storedConfigOriginName = "stored-config-origin.json"

    public static func setStoredConfigOrigin(_ origin: StoredConfigOrigin?, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        guard let origin, let data = try? JSONEncoder().encode(origin) else {
            #if os(tvOS)
            removeStartGateValue(named: storedConfigOriginName, in: container)
            #else
            try? FileManager.default.removeItem(at: fileURL(storedConfigOriginName, in: container))
            #endif
            return
        }
        #if os(tvOS)
        writeStartGateValue(data, named: storedConfigOriginName, in: container)
        #else
        try? data.write(to: fileURL(storedConfigOriginName, in: container), options: .atomic)
        #endif
    }

    public static func storedConfigOrigin(container: URL? = nil) -> StoredConfigOrigin? {
        guard let container = container ?? defaultContainer() else { return nil }
        #if os(tvOS)
        let stored = storedStartGateValue(named: storedConfigOriginName, in: container)
        #else
        let stored = try? Data(contentsOf: fileURL(storedConfigOriginName, in: container))
        #endif
        return stored.flatMap { try? JSONDecoder().decode(StoredConfigOrigin.self, from: $0) }
    }

    private static let pendingSurfaceConnectName = "surface-connect-pending"

    public static func setPendingSurfaceConnect(_ pending: Bool, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        if pending {
            try? Data().write(to: preparedFileURL(pendingSurfaceConnectName, in: container))
        } else {
            try? FileManager.default.removeItem(at: fileURL(pendingSurfaceConnectName, in: container))
        }
    }

    public static func isPendingSurfaceConnect(container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        return FileManager.default.fileExists(
            atPath: fileURL(pendingSurfaceConnectName, in: container).path
        )
    }

    private static let fullTunnelChosenName = "full-tunnel-chosen"

    @discardableResult
    public static func setFullTunnelChosen(_ chosen: Bool, container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        guard isFullTunnelChosen(container: container) != chosen else { return true }
        do {
            if chosen {
                try Data().write(to: preparedFileURL(fullTunnelChosenName, in: container), options: AnalyticsLedger.writeOptions)
            } else {
                try FileManager.default.removeItem(at: fileURL(fullTunnelChosenName, in: container))
            }
            return true
        } catch {
            return isFullTunnelChosen(container: container) == chosen
        }
    }

    public static func isFullTunnelChosen(container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        return FileManager.default.fileExists(atPath: fileURL(fullTunnelChosenName, in: container).path)
    }

    public static func fullTunnelConfig(insteadOf stored: Data, container: URL? = nil) throws -> Data? {
        guard isFullTunnelChosen(container: container),
              let stripped = try SingBoxConfigStrip.strip(SingBoxConfig(raw: stored)),
              !stripped.ruleSetPaths.isEmpty else { return nil }
        return stripped.config.raw
    }

    @discardableResult
    public static func removeEngineWorkspace(in container: URL) -> [(item: String, errno: Int?)] {
        var failures: [(item: String, errno: Int?)] = []
        for item in ["Working", "Library/Caches", "cache.db", "configuration.json", fullTunnelChosenName] {
            do {
                try FileManager.default.removeItem(at: fileURL(item, in: container))
            } catch CocoaError.fileNoSuchFile {
            } catch {
                let code = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)
                    .flatMap { $0.domain == NSPOSIXErrorDomain ? $0.code : nil }
                failures.append((item, code))
            }
        }
        return failures
    }


    public struct ProtectedTimeTotals: Codable, Sendable, Equatable {
        public var sessions: Int
        public var seconds: Int

        public init(sessions: Int = 0, seconds: Int = 0) {
            self.sessions = sessions
            self.seconds = seconds
        }
    }

    public static let protectedTimeTotalsName = "protected-time-totals.json"

    public struct TunnelAnalyticsDirectory: Equatable, Sendable {
        public var url: URL
        public var isPending: Bool
    }

    public static func tunnelAnalyticsDirectory(container: URL? = nil) -> TunnelAnalyticsDirectory? {
        guard let appGroup = container ?? defaultContainer() else { return nil }
        if case .current(let name) = AnalyticsLedger.readPointer(in: appGroup) {
            return TunnelAnalyticsDirectory(url: AnalyticsLedger.containerDirectory(named: name, in: appGroup), isPending: false)
        }
        let pending = AnalyticsLedger.containerDirectory(named: AnalyticsLedger.pendingName, in: appGroup)
        do {
            try FileManager.default.createDirectory(at: pending, withIntermediateDirectories: true)
        } catch {
        }
        return TunnelAnalyticsDirectory(url: pending, isPending: true)
    }

    public enum TunnelAnalyticsFold: Equatable, Sendable {
        case written(AnalyticsDocument)
        case deferred
        case resetDetected
    }

    public static func foldTunnelAnalytics(
        _ delta: AnalyticsDocument,
        documentExpected: Bool,
        in directory: URL,
        now: Date,
        calendar: Calendar
    ) -> TunnelAnalyticsFold {
        let name = AnalyticsLedger.tunnelDocumentName
        switch AnalyticsLedger.read(named: name, in: directory) {
        case .unavailable:
            return .deferred
        case .document(let onDisk):
            guard onDisk.isWritable else { return .deferred }
            return outcome(replaceTunnelDocument(onDisk.merging(delta), existing: true, in: directory, now: now, calendar: calendar))
        case .unreadable:
            guard AnalyticsLedger.moveAside(named: name, in: directory) else { return .deferred }
            return createTunnelDocument(delta, in: directory, now: now, calendar: calendar)
        case .absent:
            if documentExpected { return .resetDetected }
            return createTunnelDocument(delta, in: directory, now: now, calendar: calendar)
        }
    }

    private static func createTunnelDocument(
        _ delta: AnalyticsDocument, in directory: URL, now: Date, calendar: Calendar
    ) -> TunnelAnalyticsFold {
        outcome(replaceTunnelDocument(
            AnalyticsDocument(since: delta.since).merging(delta), existing: false, in: directory, now: now, calendar: calendar
        ))
    }

    private static func outcome(_ replacement: TunnelDocumentReplacement) -> TunnelAnalyticsFold {
        switch replacement {
        case .written(let written): return .written(written)
        case .vanished: return .resetDetected
        case .failed: return .deferred
        }
    }

    enum TunnelDocumentReplacement: Equatable {
        case written(AnalyticsDocument)
        case vanished
        case failed
    }

    static func replaceTunnelDocument(
        _ document: AnalyticsDocument, existing: Bool, in container: URL, now: Date, calendar: Calendar
    ) -> TunnelDocumentReplacement {
        guard document.isWritable else { return .failed }
        var written = document
        written.revision = AnalyticsDocument.saturatingSum(written.revision, 1)
        written.pruneDays(now: now, calendar: calendar)
        let target = AnalyticsLedger.url(named: AnalyticsLedger.tunnelDocumentName, in: container)
        let staging = AnalyticsLedger.url(named: AnalyticsLedger.tunnelStagingName, in: container)
        try? FileManager.default.removeItem(at: staging)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            try encoder.encode(written).write(to: staging, options: AnalyticsLedger.writeOptions)
        } catch {
            return .failed
        }
        let flags = UInt32(existing ? RENAME_SWAP : RENAME_EXCL)
        let failure: Int32 = staging.withUnsafeFileSystemRepresentation { from in
            target.withUnsafeFileSystemRepresentation { to in renamex_np(from, to, flags) == 0 ? 0 : errno }
        }
        try? FileManager.default.removeItem(at: staging)
        guard failure == 0 else { return existing && failure == ENOENT ? .vanished : .failed }
        return .written(written)
    }

    #if os(macOS)

    public static let tunnelConfigCacheName = "tunnel-config-cache"

    private static let revokeOwedName = "tunnel-config-revoke-owed"

    @discardableResult
    public static func setMacOSRevokeOwed(_ owed: Bool, container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return !owed }
        let url = container.appendingPathComponent(revokeOwedName)
        do {
            if owed {
                try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
                try Data().write(to: url, options: .atomic)
            } else {
                try FileManager.default.removeItem(at: url)
            }
            return true
        } catch CocoaError.fileNoSuchFile where !owed {
            return true
        } catch {
            return false
        }
    }

    public static func isMacOSRevokeOwed(container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        return FileManager.default.fileExists(atPath: container.appendingPathComponent(revokeOwedName).path)
    }

    private static let analyticsEraseOwedPrefix = "tunnel-analytics-erase-owed-"
    static let analyticsEraseOwedLockName = "tunnel-analytics-erase-owed.lock"
    private static let analyticsEraseTokenLength = 16

    private static func analyticsEraseOwedURL(account: Data, container: URL) -> URL {
        container.appendingPathComponent(analyticsEraseOwedPrefix + TunnelControl.hex(account))
    }

    public struct MacOSAnalyticsEraseDebt: Sendable, Equatable {
        public let kind: TunnelControl.AnalyticsErase
        public let token: Data
    }

    @discardableResult
    public static func recordMacOSAnalyticsEraseOwed(
        _ kind: TunnelControl.AnalyticsErase, account: Data, container: URL? = nil
    ) -> MacOSAnalyticsEraseDebt? {
        guard let container = container ?? defaultContainer() else { return nil }
        let url = analyticsEraseOwedURL(account: account, container: container)
        return withAnalyticsEraseOwedLock(container: container) {
            let previous: TunnelControl.AnalyticsErase?
            do {
                previous = try analyticsEraseOwed(at: url)?.kind
            } catch {
                previous = .accountDeletion
            }
            let owed = max(kind, previous ?? kind)
            let token = withUnsafeBytes(of: UUID().uuid) { Data($0) }
            try (Data([UInt8(owed.rawValue)]) + token).write(to: url, options: .atomic)
            return MacOSAnalyticsEraseDebt(kind: owed, token: token)
        }
    }

    @discardableResult
    public static func settleMacOSAnalyticsEraseOwed(_ debt: MacOSAnalyticsEraseDebt, account: Data,
                                                     container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return true }
        let url = analyticsEraseOwedURL(account: account, container: container)
        return withAnalyticsEraseOwedLock(container: container) {
            guard try analyticsEraseOwed(at: url)?.token == debt.token else { return }
            do {
                try FileManager.default.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {
            }
        } != nil
    }

    public static func macOSAnalyticsEraseOwed(account: Data, container: URL? = nil) -> TunnelControl.AnalyticsErase? {
        switch readMacOSAnalyticsEraseOwed(account: account, container: container) {
        case .nothing:         return nil
        case .owed(let kind):  return kind
        case .unreadable:      return .accountDeletion
        }
    }

    public enum MacOSAnalyticsEraseOwedRead: Sendable, Equatable {
        case nothing
        case owed(TunnelControl.AnalyticsErase)
        case unreadable
    }

    public static func readMacOSAnalyticsEraseOwed(account: Data, container: URL? = nil) -> MacOSAnalyticsEraseOwedRead {
        guard let container = container ?? defaultContainer() else { return .unreadable }
        do {
            return try analyticsEraseOwed(at: analyticsEraseOwedURL(account: account, container: container))
                .map { .owed($0.kind) } ?? .nothing
        } catch {
            return .unreadable
        }
    }

    private static func analyticsEraseOwed(at url: URL) throws -> (kind: TunnelControl.AnalyticsErase, token: Data?)? {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
        let kind = bytes.first.flatMap { TunnelControl.AnalyticsErase(rawValue: Int($0)) } ?? .accountDeletion
        let token = bytes.count == 1 + analyticsEraseTokenLength ? Data(bytes.dropFirst()) : nil
        return (kind, token)
    }

    private static func withAnalyticsEraseOwedLock<T>(container: URL, _ body: () throws -> T) -> T? {
        try? FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        let fd = container.appendingPathComponent(analyticsEraseOwedLockName).withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDWR | O_CREAT | O_CLOEXEC, 0o600) } ?? -1
        }
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            guard errno == EINTR else { return nil }
        }
        return try? body()
    }

    public static func macOSAnalyticsErasesOwed(container: URL? = nil) -> [Data: TunnelControl.AnalyticsErase] {
        guard let container = container ?? defaultContainer(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: container.path) else { return [:] }
        var owed: [Data: TunnelControl.AnalyticsErase] = [:]
        for name in names where name.hasPrefix(analyticsEraseOwedPrefix) {
            guard let account = accountHash(hex: name.dropFirst(analyticsEraseOwedPrefix.count)),
                  let kind = macOSAnalyticsEraseOwed(account: account, container: container) else { continue }
            owed[account] = kind
        }
        return owed
    }

    private static func accountHash(hex: Substring) -> Data? {
        guard hex.count == TunnelConfigCache.accountLength * 2 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard hex[index..<next].allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                  let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }
    #endif

    #if os(iOS) || os(tvOS)
    public static let iOSConfigInKeychainKey = "configInKeychain"

    public static func expectsKeychainConfig(_ providerConfiguration: [String: Any]?) -> Bool {
        providerConfiguration?[iOSConfigInKeychainKey] as? Bool == true
    }

    private static let iOSKeyFingerprintName = "ios-key-fingerprint"

    private static func fingerprint(of activationKey: String) -> Data {
        Data(SHA256.hash(data: Data(activationKey.utf8)))
    }

    public static func writeIOSKeyFingerprint(for activationKey: String, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        #if os(tvOS)
        writeStartGateValue(fingerprint(of: activationKey), named: iOSKeyFingerprintName, in: container)
        #else
        try? fingerprint(of: activationKey).write(to: preparedFileURL(iOSKeyFingerprintName, in: container), options: .atomic)
        #endif
    }

    public static func iOSKeyFingerprintMatches(_ activationKey: String, container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        #if os(tvOS)
        let stored = storedStartGateValue(named: iOSKeyFingerprintName, in: container)
        #else
        let stored = try? Data(contentsOf: fileURL(iOSKeyFingerprintName, in: container))
        #endif
        guard let stored else {
            return false
        }
        return stored == fingerprint(of: activationKey)
    }

    public static func clearIOSKeyFingerprint(container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        #if os(tvOS)
        removeStartGateValue(named: iOSKeyFingerprintName, in: container)
        #else
        try? FileManager.default.removeItem(at: fileURL(iOSKeyFingerprintName, in: container))
        #endif
    }

    public enum ActivationKeyGate: Equatable, Sendable {
        case admits
        case keyAbsent
        case keyMismatch
        case keyReadFailed(OSStatus?)
    }

    public static func activationKeyGate(
        loadKey: () throws -> String? = SharedKeychain.loadActivationKey,
        fingerprintMatches: (String) -> Bool = { iOSKeyFingerprintMatches($0) }
    ) -> ActivationKeyGate {
        let key: String?
        do {
            key = try loadKey()
        } catch SharedKeychainError.unexpectedStatus(let status) {
            return .keyReadFailed(status)
        } catch {
            return .keyReadFailed(nil)
        }
        guard let key, !key.isEmpty else { return .keyAbsent }
        return fingerprintMatches(key) ? .admits : .keyMismatch
    }
    #endif
    #if os(tvOS)

    private static let tvCredentialBindingName = "tv-credential-binding"

    private static let tvCredentialBindingTag = Data("morke.tv.credential-binding.v1".utf8)

    private static func credentialBinding(of credential: String) -> Data {
        var hashed = tvCredentialBindingTag
        hashed.append(Data(credential.utf8))
        return tvCredentialBindingTag + Data(SHA256.hash(data: hashed))
    }

    @discardableResult
    public static func writeTVCredentialBinding(for credential: String, container: URL? = nil) -> Bool {
        guard !credential.isEmpty, let container = container ?? defaultContainer() else { return false }
        return writeStartGateValue(credentialBinding(of: credential), named: tvCredentialBindingName, in: container)
    }

    public static func tvCredentialBindingMatches(_ credential: String, container: URL? = nil) -> Bool {
        guard !credential.isEmpty, let container = container ?? defaultContainer() else { return false }
        guard let stored = storedStartGateValue(named: tvCredentialBindingName, in: container) else {
            return false
        }
        return stored == credentialBinding(of: credential)
    }

    public static func clearTVCredentialBinding(container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        removeStartGateValue(named: tvCredentialBindingName, in: container)
    }

    public static func groupPreferences(of container: URL) -> UserDefaults? {
        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
        if container.standardizedFileURL.path == group?.standardizedFileURL.path {
            return UserDefaults(suiteName: appGroupID)
        }
        return UserDefaults(suiteName: container.appendingPathComponent("Library/Preferences/\(appGroupID)").path)
    }

    @discardableResult
    private static func writeStartGateValue(_ value: Data, named name: String, in container: URL) -> Bool {
        guard let preferences = groupPreferences(of: container) else { return false }
        preferences.set(value, forKey: name)
        try? FileManager.default.removeItem(at: fileURL(name, in: container))
        return preferences.data(forKey: name) == value
    }

    private static func storedStartGateValue(named name: String, in container: URL) -> Data? {
        groupPreferences(of: container)?.data(forKey: name)
            ?? (try? Data(contentsOf: fileURL(name, in: container)))
    }

    private static func removeStartGateValue(named name: String, in container: URL) {
        groupPreferences(of: container)?.removeObject(forKey: name)
        try? FileManager.default.removeItem(at: fileURL(name, in: container))
    }

    public enum TVStartGate: Equatable, Sendable {
        case keyAdmits
        case keyMismatch
        case keyReadFailed(OSStatus?)
        case credentialAdmits
        case credentialAbsent
        case credentialMismatch
        case credentialReadFailed(OSStatus?)

        public var admits: Bool {
            self == .keyAdmits || self == .credentialAdmits
        }
    }

    public static func tvStartGate(
        loadKey: () throws -> String? = SharedKeychain.loadActivationKey,
        keyMatches: (String) -> Bool = { iOSKeyFingerprintMatches($0) },
        loadCredential: () throws -> String? = SharedKeychain.loadDeviceCredential,
        credentialMatches: (String) -> Bool = { tvCredentialBindingMatches($0) }
    ) -> TVStartGate {
        switch activationKeyGate(loadKey: loadKey, fingerprintMatches: keyMatches) {
        case .admits:
            return .keyAdmits
        case .keyMismatch:
            return .keyMismatch
        case .keyReadFailed(let status):
            return .keyReadFailed(status)
        case .keyAbsent:
            break
        }
        let credential: String?
        do {
            credential = try loadCredential()
        } catch SharedKeychainError.unexpectedStatus(let status) {
            return .credentialReadFailed(status)
        } catch {
            return .credentialReadFailed(nil)
        }
        guard let credential, !credential.isEmpty else { return .credentialAbsent }
        return credentialMatches(credential) ? .credentialAdmits : .credentialMismatch
    }
    #endif
    #if os(iOS)

    private static let widgetGlassOffName = "widget-glass-off"

    public static func setWidgetGlassOff(_ off: Bool, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        let url = container.appendingPathComponent(widgetGlassOffName)
        if off {
            try? Data().write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public static func isWidgetGlassOff(container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer() else { return false }
        return FileManager.default.fileExists(atPath: container.appendingPathComponent(widgetGlassOffName).path)
    }

    private static let refusedRuleSetsName = "ruleset-refused.json"

    public static func ruleSetDigests(atPaths paths: [String]) -> [String] {
        paths.compactMap { path in
            guard let bytes = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else {
                return nil
            }
            return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }
    }

    @discardableResult
    public static func setRefusedRuleSets(_ digests: [String], container: URL? = nil) -> Bool {
        guard !digests.isEmpty, let container = container ?? defaultContainer() else { return false }
        do {
            try JSONEncoder().encode(digests)
                .write(to: container.appendingPathComponent(refusedRuleSetsName), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public static func takeRefusedRuleSets(container: URL? = nil) -> [String]? {
        guard let container = container ?? defaultContainer() else { return nil }
        let url = container.appendingPathComponent(refusedRuleSetsName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
    #endif
}
