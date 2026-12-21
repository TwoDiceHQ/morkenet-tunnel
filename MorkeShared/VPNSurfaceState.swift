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

public enum VPNSurfaceStatus: Int, Codable, Sendable, Equatable {
    case invalid       = 0
    case disconnected  = 1
    case connecting    = 2
    case connected     = 3
    case reasserting   = 4
    case disconnecting = 5
}

public enum VPNSurfaceWidget {
    public static let kind = "MorkeProtectionWidget"
    public static let controlKind = "MorkeProtectionToggle"
}

public struct VPNSurfaceState: Codable, Sendable, Equatable {
    public var status: VPNSurfaceStatus
    public var connectedSince: Date?
    public var nodeId: Int?
    public var nodeName: String?
    public var country: String?
    public var countryCode: String?
    public var pingMilliseconds: Int?
    public var ipAddress: String?
    public var capturedAt: Date

    public init(
        status: VPNSurfaceStatus,
        connectedSince: Date? = nil,
        nodeId: Int? = nil,
        nodeName: String? = nil,
        country: String? = nil,
        countryCode: String? = nil,
        pingMilliseconds: Int? = nil,
        ipAddress: String? = nil,
        capturedAt: Date
    ) {
        self.status = status
        self.connectedSince = connectedSince
        self.nodeId = nodeId
        self.nodeName = nodeName
        self.country = country
        self.countryCode = countryCode
        self.pingMilliseconds = pingMilliseconds
        self.ipAddress = ipAddress
        self.capturedAt = capturedAt
    }
}

extension AppGroup {

    private static let vpnSurfaceStateName = "vpn-surface-state.json"

    private static func vpnSurfaceStateURL(_ container: URL) -> URL {
        fileURL(vpnSurfaceStateName, in: container)
    }

    public static func writeVPNSurfaceState(_ state: VPNSurfaceState, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: preparedFileURL(vpnSurfaceStateName, in: container), options: .atomic)
    }

    public static func readVPNSurfaceState(container: URL? = nil) -> VPNSurfaceState? {
        guard let container = container ?? defaultContainer() else { return nil }
        guard let data = try? Data(contentsOf: vpnSurfaceStateURL(container)) else { return nil }
        return try? JSONDecoder().decode(VPNSurfaceState.self, from: data)
    }

    public static func updateVPNSurfaceState(
        container: URL? = nil,
        _ mutate: (inout VPNSurfaceState) -> Void
    ) {
        var state = readVPNSurfaceState(container: container)
            ?? VPNSurfaceState(status: .invalid, capturedAt: .distantPast)
        mutate(&state)
        writeVPNSurfaceState(state, container: container)
    }

    public static func clearVPNSurfaceState(container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        try? FileManager.default.removeItem(at: vpnSurfaceStateURL(container))
    }
}
