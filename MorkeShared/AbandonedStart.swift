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

public nonisolated extension AppGroup {
    static let abandonedStartAge: TimeInterval = 6

    private static var abandonedStartName: String { "tunnel-start-abandoned" }

    static func markStartAbandoned(at date: Date = Date(), container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        let text = String(date.timeIntervalSince1970)
        try? Data(text.utf8).write(to: preparedFileURL(abandonedStartName, in: container), options: .atomic)
    }

    static func clearAbandonedStart(container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        try? FileManager.default.removeItem(at: fileURL(abandonedStartName, in: container))
    }

    static func isStartAbandoned(at date: Date = Date(), container: URL? = nil) -> Bool {
        guard let container = container ?? defaultContainer(),
              let data = try? Data(contentsOf: fileURL(abandonedStartName, in: container)),
              let markedAt = TimeInterval(String(decoding: data, as: UTF8.self))
        else { return false }
        let age = date.timeIntervalSince1970 - markedAt
        return age >= 0 && age < abandonedStartAge
    }
}
