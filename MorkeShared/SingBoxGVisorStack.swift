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

public nonisolated enum SingBoxGVisorStack {
    public static let stack = "gvisor"

    public enum Failure: Error, Sendable {
        case malformedConfig
        case serializationFailed
    }

    public static func applying(to config: SingBoxConfig) throws -> SingBoxConfig {
        guard var root = (try? JSONSerialization.jsonObject(with: config.raw)) as? [String: Any] else {
            throw Failure.malformedConfig
        }

        var inbounds = root["inbounds"] as? [[String: Any]] ?? []
        var changed = false
        for index in inbounds.indices {
            guard (inbounds[index]["type"] as? String) == "tun" else { continue }
            if (inbounds[index]["stack"] as? String) != stack {
                inbounds[index]["stack"] = stack
                changed = true
            }
        }

        guard changed else { return config }

        root["inbounds"] = inbounds
        guard let data = try? JSONSerialization.data(withJSONObject: root) else {
            throw Failure.serializationFailed
        }
        return SingBoxConfig(raw: data)
    }

    public static func forStart(_ config: SingBoxConfig, includeAllNetworks: Bool) throws -> SingBoxConfig {
        includeAllNetworks ? try applying(to: config) : config
    }
}
