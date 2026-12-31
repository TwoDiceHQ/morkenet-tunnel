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
#if MORKE_DEVICE_LOG
@preconcurrency import Darwin
import Foundation
import OSLog
#if os(iOS)
import UIKit
#endif

public final class DeviceLogFile: @unchecked Sendable {
    public static let shared = DeviceLogFile(container: AppGroup.defaultContainer())

    public static let appInterval: TimeInterval = 5
    public static let extensionInterval: TimeInterval = 60
    public static let longestStopDelay: TimeInterval = 5

    private static let folderPath = "Library/Caches/device-log"
    private static let filesPerProcess = 10
    private static let bytesInAll = 20_000_000
    private static let bytesKeptFree = 2_000_000
    private static let bytesPerFile = 6_000_000
    private static let entriesPerPart = 64
    private static let overlap: TimeInterval = 0.1

    private struct Mark {
        var date: Date
        var count: Int
    }

    private struct Stored {
        var url: URL
        var process: String
        var changed: Date
        var size: Int
    }

    private let queue = DispatchQueue(label: "tech.twodice.morke.device-log-file", qos: .utility)
    private let folder: URL?
    private let fileName: String
    private let source: String
    private let clock: DateFormatter
    private var mark: Mark?
    private var room = 0
    private var timer: DispatchSourceTimer?
    private var battery: String?

    init(container: URL?) {
        let process = ProcessInfo.processInfo
        folder = container?.appendingPathComponent(Self.folderPath, isDirectory: true)
        fileName = "\(process.processName)-\(Self.formatter("yyyyMMdd-HHmmss").string(from: Date())).log"
        source = "\(process.processName)[\(process.processIdentifier)]"
        clock = Self.formatter("yyyy-MM-dd HH:mm:ss.SSSZ")
    }

    public func start(every interval: TimeInterval) {
        queue.async { [self] in
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(Int(interval * 100)))
            timer.setEventHandler { [weak self] in
                self?.write()
                self?.readBattery()
            }
            timer.resume()
            self.timer = timer
        }
    }

    public func writeOnce() {
        queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in write() }
    }

    public func finish(within bound: TimeInterval) {
        let done = DispatchSemaphore(value: 0)
        queue.async(qos: .userInitiated, flags: .enforceQoS) { [self] in
            stopTimer()
            write()
            done.signal()
        }
        _ = done.wait(timeout: .now() + bound)
    }

    #if os(iOS)
    public func followApp() {
        readBattery()
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { [self] _ in
            start(every: Self.appInterval)
        }
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [self] _ in
            queue.async { [self] in stopTimer() }
            writeBeforeSuspension()
        }
    }

    public func writeBeforeSuspension() {
        ProcessInfo.processInfo.performExpiringActivity(withReason: "device log") { [self] expired in
            guard !expired else { return }
            queue.sync { write() }
        }
        readBattery()
    }
    #endif

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func readBattery() {
        #if os(iOS)
        DispatchQueue.main.async { [self] in
            let device = UIDevice.current
            device.isBatteryMonitoringEnabled = true
            let level = device.batteryLevel
            let state = device.batteryState
            guard level >= 0, state != .unknown else { return }
            let text = String(format: "battery=%.2f charging=%d", level, state == .unplugged ? 0 : 1)
            queue.async { [self] in battery = text }
        }
        #endif
    }

    func write() {
        guard let folder, let file = openFile(in: folder) else { return }
        defer { close(file) }
        room = min(Self.bytesInAll - prunedSize(of: folder), Self.bytesPerFile - Int(lseek(file, 0, SEEK_END)))
        guard append(line(at: Date(), level: "info", category: "counters", message: counters()), to: file) else { return }
        appendNewEntries(to: file)
    }

    private func openFile(in folder: URL) -> Int32? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.appendingPathComponent(fileName).path
        if access(path, F_OK) != 0 { mark = nil }
        let file = open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        return file >= 0 ? file : nil
    }

    private func append(_ text: String, to file: Int32) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            guard bytes.count <= room else { return false }
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(file, bytes.baseAddress! + written, bytes.count - written)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                written += count
                room -= count
            }
            return true
        }
    }

    private func appendNewEntries(to file: Int32) {
        autoreleasepool {
            if let last = mark?.date, last > Date() { mark = Mark(date: Date(), count: 0) }
            let since = mark
            let predicate = since.map {
                NSPredicate(
                    format: "subsystem == %@ AND date >= %@",
                    MorkeLog.subsystem,
                    $0.date.addingTimeInterval(-Self.overlap) as NSDate
                )
            } ?? NSPredicate(format: "subsystem == %@", MorkeLog.subsystem)
            guard
                let store = try? OSLogStore(scope: .currentProcessIdentifier),
                let entries = try? store.getEntries(matching: predicate)
            else { return }

            let iterator = entries.makeIterator()
            var seenAtMark = 0
            var hasMore = true
            while hasMore {
                autoreleasepool {
                    var part = ""
                    var reached = mark
                    for _ in 0..<Self.entriesPerPart {
                        guard let next = iterator.next() else {
                            hasMore = false
                            break
                        }
                        guard let entry = next as? OSLogEntryLog, entry.subsystem == MorkeLog.subsystem else { continue }
                        if let since {
                            if entry.date < since.date { continue }
                            if entry.date == since.date {
                                seenAtMark += 1
                                if seenAtMark <= since.count { continue }
                            }
                        }
                        part += line(
                            at: entry.date,
                            level: Self.name(of: entry.level),
                            category: entry.category,
                            message: entry.composedMessage
                        )
                        if let last = reached, entry.date <= last.date {
                            if entry.date == last.date { reached = Mark(date: last.date, count: last.count + 1) }
                        } else {
                            reached = Mark(date: entry.date, count: 1)
                        }
                    }
                    if append(part, to: file) {
                        mark = reached
                    } else {
                        hasMore = false
                    }
                }
            }
        }
    }

    private func line(at date: Date, level: String, category: String, message: String) -> String {
        let fields = [clock.string(from: date), source, level, category, message]
        return fields.map(Self.onOneLine).joined(separator: "\t") + "\n"
    }

    private static func onOneLine(_ field: String) -> String {
        field.split(omittingEmptySubsequences: true) { $0.isNewline || $0 == "\t" }.joined(separator: " ")
    }

    private static func name(of level: OSLogEntryLog.Level) -> String {
        switch level {
        case .debug: "debug"
        case .info: "info"
        case .error: "error"
        case .fault: "fault"
        default: "notice"
        }
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    private func counters() -> String {
        var fields: [String] = []
        var usage = rusage()
        if getrusage(RUSAGE_SELF, &usage) == 0 {
            let seconds = usage.ru_utime.tv_sec + usage.ru_stime.tv_sec
            let microseconds = Int(usage.ru_utime.tv_usec) + Int(usage.ru_stime.tv_usec)
            fields.append("cpu_ms=\(seconds * 1000 + microseconds / 1000)")
        }
        var memory = task_vm_info_data_t()
        if Self.read(TASK_VM_INFO, into: &memory) { fields.append("footprint=\(memory.phys_footprint)") }
        var power = task_power_info_data_t()
        if Self.read(TASK_POWER_INFO, into: &power) { fields.append("wakeups=\(power.task_interrupt_wakeups)") }
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: fields.append("thermal=nominal")
        case .fair: fields.append("thermal=fair")
        case .serious: fields.append("thermal=serious")
        case .critical: fields.append("thermal=critical")
        @unknown default: break
        }
        if let battery { fields.append(battery) }
        return fields.joined(separator: " ")
    }

    private static func read<Info>(_ flavor: Int32, into info: inout Info) -> Bool {
        let words = MemoryLayout<Info>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        return withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: words) {
                task_info(mach_task_self_, task_flavor_t(flavor), $0, &count)
            }
        } == KERN_SUCCESS
    }

    private func prunedSize(of folder: URL) -> Int {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        let newestFirst = urls.compactMap(Self.stored).sorted { $0.changed > $1.changed }
        var total = newestFirst.reduce(0) { $0 + $1.size }
        var kept: [String: Int] = [:]
        var older: [Stored] = []
        for file in newestFirst {
            kept[file.process, default: 0] += 1
            let place = kept[file.process, default: 0]
            guard place > 1, file.url.lastPathComponent != fileName else { continue }
            if place > Self.filesPerProcess {
                total -= Self.remove(file)
            } else {
                older.append(file)
            }
        }
        while total > Self.bytesInAll - Self.bytesKeptFree, let oldest = older.popLast() {
            total -= Self.remove(oldest)
        }
        return total
    }

    private static func remove(_ file: Stored) -> Int {
        (try? FileManager.default.removeItem(at: file.url)) == nil ? 0 : file.size
    }

    private static func stored(_ url: URL) -> Stored? {
        guard url.pathExtension == "log" else { return nil }
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
        guard parts.count >= 3 else { return nil }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return Stored(
            url: url,
            process: parts.dropLast(2).joined(separator: "-"),
            changed: values?.contentModificationDate ?? .distantPast,
            size: values?.fileSize ?? 0
        )
    }
}
#endif
