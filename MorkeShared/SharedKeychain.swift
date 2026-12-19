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
import Security

public enum SharedKeychainError: Error, Sendable {
    case unexpectedStatus(OSStatus)
}

public enum SharedKeychain {
    public nonisolated static let service = "tech.morke"

    public nonisolated static let activationKeyAccount = "activation_key"

    public nonisolated static let activationKeyAckAccount = "activation_key_ack"

    public nonisolated static let attestKeyIdAccount = "attest_key_id"

    public nonisolated static let tunnelConfigAccount = "tunnel_config"

    public nonisolated static let deviceCredentialAccount = "device_credential"

    public nonisolated static let deviceCredentialAnonymousAccount = "device_credential_anonymous"

    public nonisolated static let accessibility: String = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

    #if os(macOS) && DEBUG
    private nonisolated static let accessGroupSuffix = "tech.morke.dev.shared"
    #else
    private nonisolated static let accessGroupSuffix = "tech.morke.shared"
    #endif

    private nonisolated static let fallbackAccessGroup = "VM3XX8889Q.\(accessGroupSuffix)"

    public nonisolated static let accessGroup: String = resolveAccessGroup() ?? fallbackAccessGroup

    public nonisolated static func dataProtected(_ query: [String: Any]) -> [String: Any] {
        #if os(macOS)
        var q = query
        q[kSecUseDataProtectionKeychain as String] = true
        return q
        #else
        return query
        #endif
    }

    private nonisolated static func resolveAccessGroup() -> String? {
        let identity: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrAccount as String: "access-group-probe",
            kSecAttrService as String: "tech.morke.access-group-probe"
        ]

        SecItemDelete(dataProtected(identity) as CFDictionary)

        var addAttributes = identity
        addAttributes[kSecReturnAttributes as String] = true
        addAttributes[kSecAttrAccessible as String]   = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

        var result: AnyObject?
        let status = SecItemAdd(dataProtected(addAttributes) as CFDictionary, &result)

        SecItemDelete(dataProtected(identity) as CFDictionary)

        guard
            status == errSecSuccess,
            let attributes = result as? [String: Any],
            let defaultGroup = attributes[kSecAttrAccessGroup as String] as? String
        else { return nil }

        let components = defaultGroup.split(separator: ".", maxSplits: 1)
        guard components.count == 2, let teamPrefix = components.first, !teamPrefix.isEmpty else {
            return nil
        }
        return "\(teamPrefix).\(accessGroupSuffix)"
    }

    public nonisolated static func loadString(
        service: String,
        account: String,
        accessGroup: String
    ) throws -> String? {
        guard let data = try loadData(service: service, account: account, accessGroup: accessGroup) else {
            return nil
        }
        guard let value = String(data: data, encoding: .utf8) else {
            throw SharedKeychainError.unexpectedStatus(errSecInternalError)
        }
        return value
    }

    public nonisolated static func loadData(
        service: String,
        account: String,
        accessGroup: String
    ) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String:           kSecClassGenericPassword,
            kSecAttrService as String:     service,
            kSecAttrAccount as String:     account,
            kSecAttrAccessGroup as String: accessGroup,
            kSecReturnData as String:      true,
            kSecMatchLimit as String:      kSecMatchLimitOne
        ]
        var item: AnyObject?
        let status = SecItemCopyMatching(dataProtected(query) as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw SharedKeychainError.unexpectedStatus(errSecInternalError)
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw SharedKeychainError.unexpectedStatus(status)
        }
    }

    public nonisolated static func loadActivationKey() throws -> String? {
        try loadString(service: service, account: activationKeyAccount, accessGroup: accessGroup)
    }
    #if os(tvOS)

    public nonisolated static func loadDeviceCredential() throws -> String? {
        try loadString(service: service, account: deviceCredentialAccount, accessGroup: accessGroup)
    }
    #endif

    #if os(iOS) || os(tvOS)

    public nonisolated static func loadTunnelConfig() throws -> Data? {
        try loadData(service: service, account: tunnelConfigAccount, accessGroup: accessGroup)
    }

    public nonisolated static func saveTunnelConfig(_ config: Data) throws {
        let write = tunnelConfigWrite(config, service: service, account: tunnelConfigAccount, accessGroup: accessGroup)
        var status = SecItemAdd(write.add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(write.updateQuery as CFDictionary, write.update as CFDictionary)
        }
        guard status == errSecSuccess else {
            throw SharedKeychainError.unexpectedStatus(status)
        }
    }

    nonisolated static func tunnelConfigWrite(
        _ config: Data, service: String, account: String, accessGroup: String
    ) -> (add: [String: Any], updateQuery: [String: Any], update: [String: Any]) {
        let attributes: [String: Any] = [
            kSecClass as String:           kSecClassGenericPassword,
            kSecAttrService as String:     service,
            kSecAttrAccount as String:     account,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrAccessible as String:  accessibility,
            kSecValueData as String:       config
        ]
        let query: [String: Any] = [
            kSecClass as String:           kSecClassGenericPassword,
            kSecAttrService as String:     service,
            kSecAttrAccount as String:     account,
            kSecAttrAccessGroup as String: accessGroup
        ]
        return (
            add: dataProtected(attributes),
            updateQuery: dataProtected(query),
            update: [kSecValueData as String: config]
        )
    }

    public nonisolated static func deleteTunnelConfig() throws {
        let query: [String: Any] = [
            kSecClass as String:           kSecClassGenericPassword,
            kSecAttrService as String:     service,
            kSecAttrAccount as String:     tunnelConfigAccount,
            kSecAttrAccessGroup as String: accessGroup
        ]
        let status = SecItemDelete(dataProtected(query) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SharedKeychainError.unexpectedStatus(status)
        }
    }
    #endif
}
