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

public nonisolated enum AnalyticsLedger {

    public static let appDocumentName = "analytics-app.json"
    public static let tunnelDocumentName = "analytics-tunnel.json"
    public static let tunnelStagingName = tunnelDocumentName + ".writing"
    public static let unreadableSuffix = ".unreadable"

    public static let baseBucketWidth: Int64 = 300
    public static let maxBuckets: Int64 = 64
    public static let dayCount = 90
    public static let clockTrustDays = 7

    public static let chartSlots = 26
    public static let minuteWidth: Int64 = 300
    public static let minuteSlots: Int64 = 12
    public static let hourSlots = chartSlots + 1

    static let bucketRange: ClosedRange<Int64> = -(1 << 40)...(1 << 40)

    public enum Key {
        public static let setupPrefix = "setup."
        public static let setupUnder1s = setupPrefix + "under1s"
        public static let setupOneToTwo = setupPrefix + "oneToTwo"
        public static let setupTwoToFive = setupPrefix + "twoToFive"
        public static let setupFiveToTen = setupPrefix + "fiveToTen"
        public static let setupTenPlus = setupPrefix + "tenPlus"
        public static let connectFailurePrefix = "connectFailure."
        public static let connectFailureConfigFetch = connectFailurePrefix + "configFetch"
        public static let connectFailureTunnelStart = connectFailurePrefix + "tunnelStart"
        public static let connectFailureOther = connectFailurePrefix + "other"
        public static let connectSuccesses = "connectSuccesses"
        public static let configFetchSuccesses = "configFetchSuccesses"
        public static let configFetchFailures = "configFetchFailures"
        public static let reconnects = "reconnects"
        public static let failures = "failures"

        public static let protectedSeconds = "protectedSeconds"
        public static let trafficBytes = "trafficBytes"
        public static let tunnelStarts = "tunnelStarts"
        public static let killSwitchBlocks = "killSwitchBlocks"
    }

    public enum FileRead: Sendable, Equatable {
        case absent
        case data(Data)
        case unavailable
    }

    public enum ReadResult: Sendable, Equatable {
        case absent
        case document(AnalyticsDocument)
        case unreadable
        case unavailable
    }

    public static func url(named name: String, in container: URL) -> URL {
        container.appendingPathComponent(name)
    }

    public static let pointerName = "current"
    public static let pendingName = "pending"

    public static func analyticsDirectory(in appGroup: URL) -> URL {
        AppGroup.writableRoot(of: appGroup)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Analytics", isDirectory: true)
    }

    public static func containerDirectory(named name: String, in appGroup: URL) -> URL {
        analyticsDirectory(in: appGroup).appendingPathComponent(name, isDirectory: true)
    }

    public static func isContainerName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        return bytes.count == 64 && bytes.allSatisfy {
            ($0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9")) || ($0 >= UInt8(ascii: "a") && $0 <= UInt8(ascii: "f"))
        }
    }

    public enum Pointer: Sendable, Equatable {
        case absent
        case current(String)
        case malformed
        case unavailable
    }

    public static func readPointer(in appGroup: URL) -> Pointer {
        switch readFile(named: pointerName, in: analyticsDirectory(in: appGroup)) {
        case .absent:
            return .absent
        case .unavailable:
            return .unavailable
        case .data(let data):
            guard let name = String(data: data, encoding: .utf8), isContainerName(name) else { return .malformed }
            return .current(name)
        }
    }

    public static func writePointer(_ name: String, in appGroup: URL) throws {
        try Data(name.utf8).write(to: url(named: pointerName, in: analyticsDirectory(in: appGroup)), options: writeOptions)
    }

    public static func clearPointer(in appGroup: URL) throws {
        do {
            try FileManager.default.removeItem(at: url(named: pointerName, in: analyticsDirectory(in: appGroup)))
        } catch CocoaError.fileNoSuchFile {
        }
    }

    public static func readFile(named name: String, in container: URL) -> FileRead {
        let url = url(named: name, in: container)
        do {
            return .data(try Data(contentsOf: url))
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .unavailable : .absent
        }
    }

    public static func read(named name: String, in container: URL, calendar: Calendar = calendar()) -> ReadResult {
        switch readFile(named: name, in: container) {
        case .absent:
            return .absent
        case .unavailable:
            return .unavailable
        case .data(let data):
            do {
                return .document(try decoder(calendar: calendar).decode(AnalyticsDocument.self, from: data))
            } catch {
                return .unreadable
            }
        }
    }

    public static func decoder(calendar: Calendar) -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.userInfo[calendarInfoKey] = calendar
        return decoder
    }

    static let calendarInfoKey = CodingUserInfoKey(rawValue: "tech.twodice.morke.analytics.calendar")!

    @discardableResult
    public static func write(
        _ document: AnalyticsDocument,
        named name: String,
        in container: URL,
        now: Date,
        calendar: Calendar
    ) -> AnalyticsDocument? {
        guard document.isWritable else { return nil }
        var written = document
        written.revision = AnalyticsDocument.saturatingSum(written.revision, 1)
        written.pruneDays(now: now, calendar: calendar)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            let data = try encoder.encode(written)
            try data.write(to: url(named: name, in: container), options: writeOptions)
            return written
        } catch {
            return nil
        }
    }

    #if os(iOS)
    static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    #else
    static let writeOptions: Data.WritingOptions = [.atomic]
    #endif

    public static func moveAside(named name: String, in container: URL) -> Bool {
        let slot = url(named: name + unreadableSuffix, in: container)
        guard !FileManager.default.fileExists(atPath: slot.path) else { return false }
        do {
            try FileManager.default.moveItem(at: url(named: name, in: container), to: slot)
            return true
        } catch {
            return false
        }
    }

    public static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    public static func dayKey(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return pad(parts.year ?? 0, 4) + "-" + pad(parts.month ?? 0, 2) + "-" + pad(parts.day ?? 0, 2)
    }

    static func day(for key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func isDayKey(_ key: String) -> Bool {
        let chars = Array(key.utf8)
        guard chars.count == 10 else { return false }
        for (index, char) in chars.enumerated() {
            if index == 4 || index == 7 {
                guard char == UInt8(ascii: "-") else { return false }
            } else {
                guard char >= UInt8(ascii: "0"), char <= UInt8(ascii: "9") else { return false }
            }
        }
        return true
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let digits = String(value)
        return digits.count >= width ? digits : String(repeating: "0", count: width - digits.count) + digits
    }

    public struct Share: Equatable, Sendable {
        public var start: Date
        public var seconds: Int64

        public init(start: Date, seconds: Int64) {
            self.start = start
            self.seconds = seconds
        }
    }

    public static func split(seconds: Int64, endingAt end: Date, bucketWidth: Int64, calendar: Calendar) -> [Share] {
        guard seconds > 0, seconds <= (1 << 41), let endSecond = AnalyticsDocument.bucketSeconds(end) else {
            return [Share(start: end, seconds: max(seconds, 0))]
        }
        let startSecond = endSecond - seconds
        var width = AnalyticsLedger.baseBucketWidth
        while width < bucketWidth, width < (1 << 42) { width *= 2 }
        while width < (1 << 42),
              (AnalyticsDocument.align(endSecond - 1, to: width) - AnalyticsDocument.align(startSecond, to: width)) / width + 1 > maxBuckets {
            width *= 2
        }
        let ringStart = calendar.date(byAdding: .day, value: -(dayCount - 1), to: calendar.startOfDay(for: end))
            .map { Int64($0.timeIntervalSince1970.rounded(.up)) } ?? .min

        var shares: [Share] = []
        var cursor = startSecond
        var midnight = cursor < ringStart ? ringStart : nextMidnight(after: cursor, calendar: calendar)
        while cursor < endSecond {
            if midnight <= cursor { midnight = nextMidnight(after: cursor, calendar: calendar) }
            let next = min(endSecond, AnalyticsDocument.align(cursor, to: width) + width, midnight)
            shares.append(Share(start: Date(timeIntervalSince1970: TimeInterval(cursor)), seconds: next - cursor))
            cursor = next
        }
        return shares
    }

    public static func apportion(_ amount: Int64, over shares: [Share]) -> [Int64] {
        guard !shares.isEmpty else { return [] }
        let total = shares.reduce(Int64(0)) { $0 + max($1.seconds, 0) }
        guard total > 0 else {
            var parts = [Int64](repeating: 0, count: shares.count)
            parts[parts.count - 1] = amount
            return parts
        }
        var parts: [Int64] = []
        var elapsed: Int64 = 0
        var before: Int64 = 0
        for share in shares {
            elapsed += max(share.seconds, 0)
            let upTo = total.dividingFullWidth(amount.multipliedFullWidth(by: elapsed)).quotient
            parts.append(upTo - before)
            before = upTo
        }
        return parts
    }

    public static func slotShares(seconds: Int64, endingAt end: Date, calendar: Calendar) -> [Share] {
        guard seconds > 0, seconds <= (1 << 41), let endSecond = AnalyticsDocument.bucketSeconds(end) else {
            return [Share(start: end, seconds: max(seconds, 0))]
        }
        let startSecond = endSecond - seconds
        let lastSecond = endSecond - 1
        let ringStart = calendar.date(byAdding: .day, value: -(dayCount - 1), to: calendar.startOfDay(for: end))
            .map { Int64($0.timeIntervalSince1970.rounded(.up)) } ?? .min
        let hourFrom = hourStart(hourStart(lastSecond, calendar: calendar) - Int64(hourSlots - 1) * 3_600, calendar: calendar)
        let minuteFrom = minuteStart(lastSecond, calendar: calendar) - (minuteSlots - 1) * minuteWidth

        var shares: [Share] = []
        var cursor = startSecond
        while cursor < endSecond {
            var next = endSecond
            next = min(next, cursor < ringStart ? ringStart : nextMidnight(after: cursor, calendar: calendar))
            next = min(next, cursor < hourFrom ? hourFrom : nextHour(after: cursor, calendar: calendar))
            if cursor >= minuteFrom {
                next = min(next, minuteStart(cursor, calendar: calendar) + minuteWidth)
            } else {
                next = min(next, minuteFrom)
            }
            shares.append(Share(start: Date(timeIntervalSince1970: TimeInterval(cursor)), seconds: next - cursor))
            cursor = next
        }
        return shares
    }

    public static func hourStart(_ second: Int64, calendar: Calendar) -> Int64 {
        let date = Date(timeIntervalSince1970: TimeInterval(second))
        guard let start = calendar.dateInterval(of: .hour, for: date)?.start else {
            return AnalyticsDocument.align(second, to: 3_600)
        }
        return Int64(start.timeIntervalSince1970.rounded(.down))
    }

    public static func minuteStart(_ second: Int64, calendar: Calendar) -> Int64 {
        let hour = hourStart(second, calendar: calendar)
        return hour + (second - hour) / minuteWidth * minuteWidth
    }

    private static func nextHour(after second: Int64, calendar: Calendar) -> Int64 {
        let date = Date(timeIntervalSince1970: TimeInterval(second))
        let end = calendar.dateInterval(of: .hour, for: date).map { Int64($0.end.timeIntervalSince1970.rounded(.up)) }
        return max(end ?? AnalyticsDocument.align(second, to: 3_600) + 3_600, second + 1)
    }

    private static func nextMidnight(after second: Int64, calendar: Calendar) -> Int64 {
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(second)))
        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return .max }
        return max(Int64(next.timeIntervalSince1970.rounded(.up)), second + 1)
    }
}

public nonisolated struct AnalyticsDocument: Sendable, Equatable {
    public static let currentSchema = 2

    public var schema: Int
    public var id: UUID
    public var revision: Int64
    public var since: TimeInterval
    public var counters: [String: Int64]
    public var bucketWidth: Int64
    public var buckets: [Int64: [String: Int64]]
    public var days: [String: [String: Int64]]
    public var minutes: [Int64: [String: Int64]]
    public var hours: [Int64: [String: Int64]]

    public init(since: TimeInterval, id: UUID = UUID()) {
        self.schema = Self.currentSchema
        self.id = id
        self.revision = 0
        self.since = since
        self.counters = [:]
        self.bucketWidth = AnalyticsLedger.baseBucketWidth
        self.buckets = [:]
        self.days = [:]
        self.minutes = [:]
        self.hours = [:]
    }

    public var isWritable: Bool { schema <= Self.currentSchema }

    public mutating func add(
        _ value: Int64,
        to counter: String,
        bucket bucketKey: String? = nil,
        day dayKey: String? = nil,
        at date: Date,
        calendar: Calendar
    ) {
        counters[counter] = Self.saturatingSum(counters[counter] ?? 0, value)
        if let bucketKey {
            if let seconds = Self.bucketSeconds(date) {
                addToBucket(value, key: bucketKey, second: seconds)
                addToSlots(value, key: bucketKey, second: seconds, calendar: calendar)
            }
            addToDay(value, key: bucketKey, at: date, calendar: calendar)
        }
        if let dayKey, dayKey != bucketKey {
            addToDay(value, key: dayKey, at: date, calendar: calendar)
        }
        boundSlots()
    }

    public mutating func addProtectedInterval(seconds: Int64, trafficBytes: Int64?, endingAt end: Date, calendar: Calendar) {
        typealias Key = AnalyticsLedger.Key
        let shares = AnalyticsLedger.split(seconds: seconds, endingAt: end, bucketWidth: bucketWidth, calendar: calendar)
        let slotShares = AnalyticsLedger.slotShares(seconds: seconds, endingAt: end, calendar: calendar)
        for share in shares {
            counters[Key.protectedSeconds] = Self.saturatingSum(counters[Key.protectedSeconds] ?? 0, share.seconds)
            if let second = Self.bucketSeconds(share.start) {
                addToBucket(share.seconds, key: Key.protectedSeconds, second: second)
            }
        }
        for share in slotShares {
            addToRings(share.seconds, key: Key.protectedSeconds, at: share.start, calendar: calendar)
        }
        if let trafficBytes {
            counters[Key.trafficBytes] = Self.saturatingSum(counters[Key.trafficBytes] ?? 0, trafficBytes)
            for (share, part) in zip(shares, AnalyticsLedger.apportion(trafficBytes, over: shares)) {
                if let second = Self.bucketSeconds(share.start) {
                    addToBucket(part, key: Key.trafficBytes, second: second)
                }
            }
            for (share, part) in zip(slotShares, AnalyticsLedger.apportion(trafficBytes, over: slotShares)) {
                addToRings(part, key: Key.trafficBytes, at: share.start, calendar: calendar)
            }
        }
        boundSlots()
    }

    private mutating func addToBucket(_ value: Int64, key: String, second: Int64) {
        let start = Self.align(second, to: bucketWidth)
        var sums = buckets[start] ?? [:]
        sums[key] = Self.saturatingSum(sums[key] ?? 0, value)
        buckets[start] = sums
        coarsen()
    }

    private mutating func addToDay(_ value: Int64, key: String, at date: Date, calendar: Calendar) {
        let day = AnalyticsLedger.dayKey(for: date, calendar: calendar)
        var sums = days[day] ?? [:]
        sums[key] = Self.saturatingSum(sums[key] ?? 0, value)
        days[day] = sums
    }

    private mutating func addToSlots(_ value: Int64, key: String, second: Int64, calendar: Calendar) {
        Self.add(value, key: key, to: &minutes, at: AnalyticsLedger.minuteStart(second, calendar: calendar))
        Self.add(value, key: key, to: &hours, at: AnalyticsLedger.hourStart(second, calendar: calendar))
    }

    private mutating func addToRings(_ value: Int64, key: String, at date: Date, calendar: Calendar) {
        if let second = Self.bucketSeconds(date) {
            addToSlots(value, key: key, second: second, calendar: calendar)
        }
        addToDay(value, key: key, at: date, calendar: calendar)
    }

    private static func add(_ value: Int64, key: String, to slots: inout [Int64: [String: Int64]], at start: Int64) {
        var sums = slots[start] ?? [:]
        sums[key] = saturatingSum(sums[key] ?? 0, value)
        slots[start] = sums
    }

    public func merging(_ other: AnalyticsDocument) -> AnalyticsDocument {
        var result = self
        result.schema = max(schema, other.schema)
        result.since = min(since, other.since)
        Self.sum(&result.counters, other.counters)
        var theirs = other
        let width = max(result.bucketWidth, theirs.bucketWidth)
        result.rebucket(to: width)
        theirs.rebucket(to: width)
        for (start, sums) in theirs.buckets {
            var merged = result.buckets[start] ?? [:]
            Self.sum(&merged, sums)
            result.buckets[start] = merged
        }
        result.coarsen()
        for (key, sums) in other.days {
            var merged = result.days[key] ?? [:]
            Self.sum(&merged, sums)
            result.days[key] = merged
        }
        for (start, sums) in other.minutes {
            var merged = result.minutes[start] ?? [:]
            Self.sum(&merged, sums)
            result.minutes[start] = merged
        }
        for (start, sums) in other.hours {
            var merged = result.hours[start] ?? [:]
            Self.sum(&merged, sums)
            result.hours[start] = merged
        }
        result.boundSlots()
        return result
    }

    public var bucketSpan: Int64 {
        guard let low = buckets.keys.min(), let high = buckets.keys.max() else { return 0 }
        return (high - low) / bucketWidth + 1
    }

    mutating func normalize() {
        var width = AnalyticsLedger.baseBucketWidth
        while width < bucketWidth, width < (1 << 42) { width *= 2 }
        rebucket(to: width)
        coarsen()
    }

    mutating func coarsen() {
        while bucketSpan > AnalyticsLedger.maxBuckets {
            rebucket(to: bucketWidth * 2)
        }
    }

    mutating func rebucket(to width: Int64) {
        var rebucketed: [Int64: [String: Int64]] = [:]
        for (start, sums) in buckets {
            let aligned = Self.align(start, to: width)
            var merged = rebucketed[aligned] ?? [:]
            Self.sum(&merged, sums)
            rebucketed[aligned] = merged
        }
        buckets = rebucketed
        bucketWidth = width
    }

    mutating func pruneDays(now: Date, calendar: Calendar) {
        days = days.filter { AnalyticsLedger.isDayKey($0.key) }
        let today = lastBelievedDay(today: calendar.startOfDay(for: now), calendar: calendar)
        guard let first = calendar.date(byAdding: .day, value: -(AnalyticsLedger.dayCount - 1), to: today) else {
            return
        }
        let cutoff = AnalyticsLedger.dayKey(for: first, calendar: calendar)
        days = days.filter { $0.key >= cutoff }
        let firstSecond = Int64(first.timeIntervalSince1970.rounded(.up))
        minutes = minutes.filter { $0.key >= firstSecond }
        hours = hours.filter { $0.key >= firstSecond }
    }

    private func lastBelievedDay(today: Date, calendar: Calendar) -> Date {
        let todayKey = AnalyticsLedger.dayKey(for: today, calendar: calendar)
        var later = today
        var believed = today
        for key in days.keys.filter({ $0 <= todayKey }).sorted(by: >).prefix(AnalyticsLedger.clockTrustDays) {
            guard let day = AnalyticsLedger.day(for: key, calendar: calendar),
                  let reach = calendar.date(byAdding: .day, value: -AnalyticsLedger.clockTrustDays, to: later) else {
                break
            }
            if key < AnalyticsLedger.dayKey(for: reach, calendar: calendar) { believed = day }
            later = day
        }
        return believed
    }

    mutating func boundSlots() {
        minutes = minutes.filter { Self.isActive($0.value) }
        if let latest = minutes.keys.max() {
            let first = latest - (AnalyticsLedger.minuteSlots - 1) * AnalyticsLedger.minuteWidth
            minutes = minutes.filter { $0.key >= first }
        }
        hours = hours.filter { Self.isActive($0.value) }
        if hours.count > AnalyticsLedger.hourSlots {
            let kept = Set(hours.keys.sorted().suffix(AnalyticsLedger.hourSlots))
            hours = hours.filter { kept.contains($0.key) }
        }
    }

    static func isActive(_ sums: [String: Int64]) -> Bool {
        sums.values.contains { $0 != 0 }
    }

    mutating func migrateLegacyBuckets(calendar: Calendar) {
        typealias Key = AnalyticsLedger.Key
        let dayKeys = [Key.trafficBytes, Key.killSwitchBlocks, Key.failures]
        let present = Set(days.flatMap { day, sums in sums.keys.map { day + " " + $0 } })
        func addToDay(_ value: Int64, _ key: String, _ day: String) {
            guard !present.contains(day + " " + key), days[day] != nil || value != 0 else { return }
            var sums = days[day] ?? [:]
            sums[key] = Self.saturatingSum(sums[key] ?? 0, value)
            days[day] = sums
        }
        var remaining = days.mapValues { $0[Key.protectedSeconds] ?? 0 }
        var crossing: [(sums: [String: Int64], days: [String])] = []
        for start in buckets.keys.sorted() {
            guard let sums = buckets[start] else { continue }
            let last = start + bucketWidth - 1
            if AnalyticsLedger.hourStart(start, calendar: calendar) == AnalyticsLedger.hourStart(last, calendar: calendar) {
                Self.sum(&hours[AnalyticsLedger.hourStart(start, calendar: calendar), default: [:]], sums)
                if AnalyticsLedger.minuteStart(start, calendar: calendar) == AnalyticsLedger.minuteStart(last, calendar: calendar) {
                    Self.sum(&minutes[AnalyticsLedger.minuteStart(start, calendar: calendar), default: [:]], sums)
                }
            }
            let firstDay = AnalyticsLedger.dayKey(for: Date(timeIntervalSince1970: TimeInterval(start)), calendar: calendar)
            let lastDay = AnalyticsLedger.dayKey(for: Date(timeIntervalSince1970: TimeInterval(last)), calendar: calendar)
            if firstDay == lastDay {
                for key in dayKeys { if let value = sums[key] { addToDay(value, key, firstDay) } }
                remaining[firstDay, default: 0] -= sums[Key.protectedSeconds] ?? 0
            } else {
                crossing.append((sums, days.keys.filter { $0 >= firstDay && $0 <= lastDay }.sorted()))
            }
        }
        for (sums, overlapped) in crossing {
            var left = max(0, sums[Key.protectedSeconds] ?? 0)
            var weights: [AnalyticsLedger.Share] = []
            for day in overlapped {
                let take = min(max(0, remaining[day] ?? 0), left)
                remaining[day, default: 0] -= take
                left -= take
                weights.append(AnalyticsLedger.Share(start: .distantPast, seconds: take))
            }
            guard let traffic = sums[Key.trafficBytes], weights.contains(where: { $0.seconds > 0 }) else { continue }
            for (day, part) in zip(overlapped, AnalyticsLedger.apportion(traffic, over: weights)) where part != 0 {
                addToDay(part, Key.trafficBytes, day)
            }
        }
        boundSlots()
    }

    static func align(_ seconds: Int64, to width: Int64) -> Int64 {
        let quotient = seconds / width
        let floored = (seconds % width != 0 && seconds < 0) ? quotient - 1 : quotient
        return floored * width
    }

    static func bucketSeconds(_ date: Date) -> Int64? {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        guard seconds.isFinite,
              seconds >= Double(AnalyticsLedger.bucketRange.lowerBound),
              seconds <= Double(AnalyticsLedger.bucketRange.upperBound) else { return nil }
        return Int64(seconds)
    }

    public static func saturatingSum(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        guard overflow else { return sum }
        return rhs > 0 ? .max : .min
    }

    static func sum(_ into: inout [String: Int64], _ other: [String: Int64]) {
        for (key, value) in other {
            into[key] = saturatingSum(into[key] ?? 0, value)
        }
    }
}

extension AnalyticsDocument: Codable {

    private enum CodingKeys: String, CodingKey {
        case schema, id, revision, since, counters, bucketWidth, buckets, days, minutes, hours
    }

    private static func slots(_ raw: [String: [String: Int64]]) -> [Int64: [String: Int64]] {
        var decoded: [Int64: [String: Int64]] = [:]
        for (key, sums) in raw {
            guard let start = Int64(key), AnalyticsLedger.bucketRange.contains(start) else { continue }
            var merged = decoded[start] ?? [:]
            sum(&merged, sums)
            decoded[start] = merged
        }
        return decoded
    }

    private static func encoded(_ slots: [Int64: [String: Int64]]) -> [String: [String: Int64]] {
        Dictionary(uniqueKeysWithValues: slots.map { (String($0.key), $0.value) })
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schema = try container.decodeIfPresent(Int.self, forKey: .schema) ?? Self.currentSchema
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        revision = try container.decodeIfPresent(Int64.self, forKey: .revision) ?? 0
        counters = try container.decodeIfPresent([String: Int64].self, forKey: .counters) ?? [:]
        bucketWidth = try container.decodeIfPresent(Int64.self, forKey: .bucketWidth)
            ?? AnalyticsLedger.baseBucketWidth
        let decoded = Self.slots(try container.decodeIfPresent([String: [String: Int64]].self, forKey: .buckets) ?? [:])
        buckets = decoded
        days = try container.decodeIfPresent([String: [String: Int64]].self, forKey: .days) ?? [:]
        minutes = Self.slots(try container.decodeIfPresent([String: [String: Int64]].self, forKey: .minutes) ?? [:])
        hours = Self.slots(try container.decodeIfPresent([String: [String: Int64]].self, forKey: .hours) ?? [:])
        since = try container.decodeIfPresent(Double.self, forKey: .since)
            ?? decoded.keys.min().map(Double.init)
            ?? Date().timeIntervalSince1970
        normalize()
        if !container.contains(.hours) {
            let calendar = decoder.userInfo[AnalyticsLedger.calendarInfoKey] as? Calendar ?? AnalyticsLedger.calendar()
            migrateLegacyBuckets(calendar: calendar)
        }
        boundSlots()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schema, forKey: .schema)
        try container.encode(id, forKey: .id)
        try container.encode(revision, forKey: .revision)
        try container.encode(since, forKey: .since)
        try container.encode(counters, forKey: .counters)
        try container.encode(bucketWidth, forKey: .bucketWidth)
        try container.encode(Self.encoded(buckets), forKey: .buckets)
        try container.encode(days, forKey: .days)
        try container.encode(Self.encoded(minutes), forKey: .minutes)
        try container.encode(Self.encoded(hours), forKey: .hours)
    }
}
