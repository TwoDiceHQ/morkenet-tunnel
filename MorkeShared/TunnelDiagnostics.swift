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

public nonisolated enum TunnelDiagnostics {
    public static let stateRequest = "morke.diagnostics.state"

    public struct State: Codable, Sendable, Equatable {
        public var running: Bool
        public var startedAt: Date?
        public var configBytes: Int?

        public init(running: Bool, startedAt: Date?, configBytes: Int?) {
            self.running = running
            self.startedAt = startedAt
            self.configBytes = configBytes
        }
    }

    public enum Event: String, Sendable {
        case startRequested             = "start-requested"
        case startRefusedNotAuthorized  = "start-refused-not-authorized"
        case startRefusedMissingConfig  = "start-refused-missing-config"
        case startSucceeded             = "start-succeeded"
        case startFailed                = "start-failed"
        case stopped                    = "stopped"
        case slept                      = "slept"
        case woke                       = "woke"
    }

    public struct EventRecord: Sendable, Equatable {
        public var date: Date
        public var event: String
        public var detail: Int?

        public init(date: Date, event: String, detail: Int?) {
            self.date = date
            self.event = event
            self.detail = detail
        }
    }

    public static let ringCapacity = 40

    private static let ringName = "diagnostic-events"

    private static func defaultContainer() -> URL? {
        AppGroup.containerOverride ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.appGroupID)
    }

    public static func record(_ event: Event, detail: Int? = nil, container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        let url = AppGroup.preparedFileURL(ringName, in: container)
        var lines = (try? String(contentsOf: url, encoding: .utf8))?
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init) ?? []
        if let detail {
            lines.append("\(Date().timeIntervalSince1970) \(event.rawValue) \(detail)")
        } else {
            lines.append("\(Date().timeIntervalSince1970) \(event.rawValue)")
        }
        if lines.count > ringCapacity {
            lines.removeFirst(lines.count - ringCapacity)
        }
        guard (try? Data(lines.joined(separator: "\n").utf8).write(to: url, options: .atomic)) != nil
        else { return }
        excludeFromBackup(url)
    }

    private static func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private static let startErrorName = "last-start-error"

    public static func recordStartError(_ error: Error, at date: Date = Date(), container: URL? = nil) {
        #if os(tvOS)
        writeErrorFile(startErrorName, startErrorText(error, at: date), container: container)
        #endif
    }

    public static func clearStartError(container: URL? = nil) {
        #if os(tvOS)
        removeErrorFile(startErrorName, container: container)
        #endif
    }

    private static let commandServerErrorName = "command-server-error"

    public static func startCommandListener(
        at date: Date = Date(),
        container: URL? = nil,
        _ start: () throws -> Void
    ) rethrows -> Bool {
        #if os(tvOS)
        do {
            try start()
        } catch {
            writeErrorFile(commandServerErrorName, listenerErrorText(error, at: date), container: container)
            return false
        }
        removeErrorFile(commandServerErrorName, container: container)
        return true
        #else
        try start()
        return true
        #endif
    }

    #if os(tvOS)
    private static func writeErrorFile(_ name: String, _ text: String, container: URL?) {
        guard let container = container ?? defaultContainer() else { return }
        let url = AppGroup.preparedFileURL(name, in: container)
        guard (try? Data(text.utf8).write(to: url, options: .atomic)) != nil
        else { return }
        excludeFromBackup(url)
    }

    private static func removeErrorFile(_ name: String, container: URL?) {
        guard let container = container ?? defaultContainer() else { return }
        try? FileManager.default.removeItem(at: AppGroup.fileURL(name, in: container))
    }
    #endif

    static func startErrorText(_ error: Error, at date: Date) -> String {
        errorText(error, at: date, describing: FailedEngineStart.summary)
    }

    static func listenerErrorText(_ error: Error, at date: Date) -> String {
        errorText(error, at: date) { error in
            let error = error as NSError
            return "domain \(error.domain) code \(error.code) description \(error.localizedDescription)"
        }
    }

    private static func errorText(_ error: Error, at date: Date, describing describe: (Error) -> String) -> String {
        var lines = ["time \(date.timeIntervalSince1970) \(date.formatted(.iso8601))"]
        appendErrorLines(error as NSError, depth: 0, describing: describe, to: &lines)
        return lines.joined(separator: "\n") + "\n"
    }

    private static func appendErrorLines(
        _ error: NSError,
        depth: Int,
        describing describe: (Error) -> String,
        to lines: inout [String]
    ) {
        let label = depth == 0 ? "error" : "underlying \(depth)"
        lines.append("\(label) \(describe(error))")
        guard depth < 8 else { return }
        var underlying: [NSError] = []
        if let single = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            underlying.append(single)
        }
        if let multiple = error.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError] {
            underlying.append(contentsOf: multiple)
        }
        for next in underlying {
            appendErrorLines(next, depth: depth + 1, describing: describe, to: &lines)
        }
    }

    public static func clearEvents(container: URL? = nil) {
        guard let container = container ?? defaultContainer() else { return }
        try? FileManager.default.removeItem(at: AppGroup.fileURL(ringName, in: container))
    }

    public static func readEvents(container: URL? = nil) -> [EventRecord] {
        guard let container = container ?? defaultContainer() else { return [] }
        let url = AppGroup.fileURL(ringName, in: container)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count >= 2, let seconds = Double(parts[0]) else { return nil }
            return EventRecord(
                date: Date(timeIntervalSince1970: seconds),
                event: String(parts[1]),
                detail: parts.count >= 3 ? Int(parts[2]) : nil
            )
        }
    }
}
