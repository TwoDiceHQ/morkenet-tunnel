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

public nonisolated enum SingBoxConfigStrip {
    public static let directTag = "direct"

    public static var defaultCachePath: String {
        (AppGroup.containerOverride ?? FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppGroup.appGroupID))
            .map { AppGroup.fileURL("cache.db", in: $0) }?
            .path ?? ""
    }

    public struct Stripped: Sendable, Equatable {
        public let config: SingBoxConfig
        public let ruleSetPaths: [String]
    }

    public enum Failure: Error, Sendable {
        case malformedConfig
        case serializationFailed
    }

    public static func strip(
        _ config: SingBoxConfig,
        cachePath: String = defaultCachePath,
        removingCacheFile: Bool = true
    ) throws -> Stripped? {
        guard var root = (try? JSONSerialization.jsonObject(with: config.raw)) as? [String: Any] else {
            throw Failure.malformedConfig
        }
        var changed = false
        var ruleSetPaths: [String] = []

        if var route = root["route"] as? [String: Any] {
            var ruleSetEntries = route["rule_set"] as? [[String: Any]] ?? []
            let localTags = Set(ruleSetEntries.filter(isLocalRuleSet).compactMap { $0["tag"] as? String })
            var rules = route["rules"] as? [[String: Any]] ?? []
            var removedTags = Set<String>()
            rules.removeAll { rule in
                guard Set(rule.keys) == ["rule_set", "action", "outbound"],
                      (rule["action"] as? String) == "route",
                      (rule["outbound"] as? String) == directTag,
                      let tags = rule["rule_set"] as? [String], !tags.isEmpty,
                      localTags.isSuperset(of: tags) else { return false }
                removedTags.formUnion(tags)
                return true
            }
            if !removedTags.isEmpty {
                let isRemoved = { [removedTags] (entry: [String: Any]) in
                    isLocalRuleSet(entry) && removedTags.contains(entry["tag"] as? String ?? "")
                }
                ruleSetPaths = ruleSetEntries.filter(isRemoved).compactMap { $0["path"] as? String }
                ruleSetEntries.removeAll(where: isRemoved)
                route["rules"] = rules.isEmpty ? nil : rules
                route["rule_set"] = ruleSetEntries.isEmpty ? nil : ruleSetEntries
                root["route"] = route.isEmpty ? nil : route
                changed = true
            }
        }

        if removingCacheFile,
           var experimental = root["experimental"] as? [String: Any],
           let cacheFile = experimental["cache_file"] as? [String: Any],
           Set(cacheFile.keys) == ["enabled", "path"],
           (cacheFile["enabled"] as? Bool) == true,
           (cacheFile["path"] as? String) == cachePath {
            experimental["cache_file"] = nil
            root["experimental"] = experimental.isEmpty ? nil : experimental
            changed = true
        }

        guard changed else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: root) else {
            throw Failure.serializationFailed
        }
        return Stripped(config: SingBoxConfig(raw: data), ruleSetPaths: ruleSetPaths)
    }

    private static func isLocalRuleSet(_ entry: [String: Any]) -> Bool {
        Set(entry.keys) == ["type", "tag", "format", "path"]
            && (entry["type"] as? String) == "local"
            && (entry["format"] as? String) == "binary"
    }
}

public nonisolated struct FailedEngineStart: Sendable, Equatable {
    public let namesList: Bool
    public let namesCacheFile: Bool

    public init(engineMessage: String) {
        namesCacheFile = engineMessage.contains("initialize cache-file: ")
        guard let list = engineMessage.range(of: "initialize router: parse rule-set["),
              let index = engineMessage.range(of: "]: ", range: list.upperBound..<engineMessage.endIndex) else {
            namesList = false
            return
        }
        let cause = engineMessage[index.upperBound...]
        namesList = !cause.contains("open /") && !cause.contains("read /")
    }

    public func refusesList(secondStartStood: Bool) -> Bool {
        namesList && secondStartStood
    }

    public enum Stage: String, Sendable, CaseIterable {
        case commandServer = "command-server"
        case decodeConfig = "decode-config"
        case ruleSet = "rule-set"
        case router
        case dns
        case network
        case inbound
        case outbound
        case cacheFile = "cache-file"
        case routerStart = "router-start"
        case dnsStart = "dns-start"
        case networkStart = "network-start"
        case inboundStart = "inbound-start"
        case outboundStart = "outbound-start"
        case other

        private static let servicePrefix = "start or reload service: "

        private static let phrases: [(prefix: String, stage: Stage)] = [
            ("decode config: ", .decodeConfig),
            ("initialize router: parse rule-set[", .ruleSet),
            ("initialize router: ", .router),
            ("initialize DNS router: ", .dns),
            ("initialize dns router: ", .dns),
            ("initialize DNS server[", .dns),
            ("default DNS server not found: ", .dns),
            ("initialize network manager: ", .network),
            ("initialize inbound[", .inbound),
            ("initialize outbound[", .outbound),
            ("default outbound not found: ", .outbound),
            ("initialize cache-file: ", .cacheFile),
        ]

        private static let phases = ["initialize ", "start ", "post-start ", "finish-start "]

        private static let components: [(name: String, stage: Stage)] = [
            ("router: ", .routerStart),
            ("dns-router: ", .dnsStart),
            ("dns-transport: ", .dnsStart),
            ("network: ", .networkStart),
            ("inbound: ", .inboundStart),
            ("outbound: ", .outboundStart),
        ]

        public init(engineMessage: String) {
            guard engineMessage.hasPrefix(Self.servicePrefix) else {
                self = engineMessage.hasPrefix("listen command server: ") ? .commandServer : .other
                return
            }
            let cause = engineMessage.dropFirst(Self.servicePrefix.count)
            if let known = Self.phrases.first(where: { cause.hasPrefix($0.prefix) }) {
                self = known.stage
                return
            }
            guard let phase = Self.phases.first(where: { cause.hasPrefix($0) }) else {
                self = .other
                return
            }
            let component = cause.dropFirst(phase.count)
            self = Self.components.first { component.hasPrefix($0.name) }?.stage ?? .other
        }
    }

    public static func summary(of error: Error) -> String {
        let error = error as NSError
        let stage = Stage(engineMessage: error.localizedDescription)
        return "domain \(error.domain) code \(error.code) stage \(stage.rawValue)"
    }
}
