import Foundation

/// The pure rules for opt-in, content-free crash and hang reports kept on this Mac only.
/// No file, MetricKit or UI code lives here, so the retention cap, the names and the scrubbing
/// can be tested without a crash. `apps/macos/Diagnostics.swift` does the writing.
enum DiagnosticsReports {
    /// The one plain setting. Off unless a person turns it on. Not an experimental flag.
    static let defaultsKey = "proxa.diagnostics.enabled"
    /// Folder name inside Proxa's Application Support folder. Created only when a report is saved.
    static let folderName = "Diagnostics"
    /// Most reports kept. The oldest are removed first when a new one would pass this.
    static let cap = 10
    /// A report larger than this is dropped, not truncated, so a file is always whole JSON.
    static let maxBytes = 2_000_000

    enum Kind: String, CaseIterable {
        case crash
        case hang
    }

    /// A parsed report file name. `stamp` is whole seconds since 1970 in UTC.
    struct Name: Equatable {
        let kind: Kind
        let stamp: Int
        let sequence: Int
    }

    /// `crash-20261221T031500Z.json`, or `crash-20261221T031500Z-2.json` for a second report in the
    /// same second. Only the kind and the time are in the name.
    static func fileName(kind: Kind, stamp: Int, sequence: Int = 1) -> String {
        let parts = utcParts(stamp)
        var text = kind.rawValue + "-" + pad(parts.year, 4) + pad(parts.month, 2) + pad(parts.day, 2)
        text += "T" + pad(parts.hour, 2) + pad(parts.minute, 2) + pad(parts.second, 2) + "Z"
        if sequence > 1 { text += "-" + String(sequence) }
        return text + ".json"
    }

    /// Reads a name this type wrote. Anything else, including a file a person put in the folder,
    /// returns nil, so it is never counted and never deleted.
    static func parse(_ fileName: String) -> Name? {
        guard fileName.hasSuffix(".json") else { return nil }
        let stem = String(fileName.dropLast(5))
        let pieces = stem.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count == 2 || pieces.count == 3, let kind = Kind(rawValue: pieces[0]) else { return nil }
        guard let stamp = stampFrom(pieces[1]) else { return nil }
        var sequence = 1
        if pieces.count == 3 {
            guard let number = Int(pieces[2]), number >= 2, String(number) == pieces[2] else { return nil }
            sequence = number
        }
        return Name(kind: kind, stamp: stamp, sequence: sequence)
    }

    /// The first free name for a report at this time. `existing` is every name in the folder.
    static func freshName(kind: Kind, stamp: Int, existing: [String]) -> String {
        let taken = Set(existing)
        var sequence = 1
        while taken.contains(fileName(kind: kind, stamp: stamp, sequence: sequence)) { sequence += 1 }
        return fileName(kind: kind, stamp: stamp, sequence: sequence)
    }

    /// Names to delete so that at most `limit` of ours remain, oldest first. Files that are not ours
    /// are ignored. Order is by the time in the name, then the sequence, never by file dates.
    static func excess(names: [String], limit: Int = cap) -> [String] {
        let ours = names.compactMap { name -> (String, Name)? in
            guard let parsed = parse(name) else { return nil }
            return (name, parsed)
        }
        let ordered = ours.sorted { left, right in
            if left.1.stamp != right.1.stamp { return left.1.stamp < right.1.stamp }
            if left.1.sequence != right.1.sequence { return left.1.sequence < right.1.sequence }
            return left.0 < right.0
        }
        let keep = max(limit, 0)
        guard ordered.count > keep else { return [] }
        return ordered.prefix(ordered.count - keep).map { $0.0 }
    }

    /// Every name of ours, for "Delete reports". Nothing else in the folder is touched.
    static func ours(names: [String]) -> [String] { names.filter { parse($0) != nil } }

    static func fits(byteCount: Int) -> Bool { byteCount > 0 && byteCount <= maxBytes }

    // MARK: Content-free scrubbing

    /// Top-level keys kept from one MetricKit crash or hang diagnostic. Everything else is dropped.
    static let keptKeys: Set<String> = ["callStackTree", "diagnosticMetaData"]

    /// Keeps only the call stack and the device and app metadata, and removes any key that names an
    /// exception reason, because an Objective-C exception message can quote text a person typed.
    static func scrub(_ diagnostic: [String: Any]) -> [String: Any] {
        var kept: [String: Any] = [:]
        for (key, value) in diagnostic where keptKeys.contains(key) {
            kept[key] = removeReasons(value)
        }
        return kept
    }

    private static func removeReasons(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            var next: [String: Any] = [:]
            for (key, inner) in object where !key.lowercased().contains("exceptionreason") {
                next[key] = removeReasons(inner)
            }
            return next
        }
        if let list = value as? [Any] { return list.map { removeReasons($0) } }
        return value
    }

    // MARK: Helpers

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(width - text.count, 0)) + text
    }

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private static func utcParts(_ stamp: Int) -> (year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
        let date = Date(timeIntervalSince1970: TimeInterval(stamp))
        let parts = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return (parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// `20261221T031500Z` to whole seconds, or nil when it is not exactly that shape.
    private static func stampFrom(_ text: String) -> Int? {
        let chars = Array(text)
        guard chars.count == 16, chars[8] == "T", chars[15] == "Z" else { return nil }
        func number(_ from: Int, _ count: Int) -> Int? {
            let slice = String(chars[from..<(from + count)])
            guard slice.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(slice)
        }
        guard let year = number(0, 4), let month = number(4, 2), let day = number(6, 2),
              let hour = number(9, 2), let minute = number(11, 2), let second = number(13, 2) else { return nil }
        var parts = DateComponents()
        parts.year = year; parts.month = month; parts.day = day
        parts.hour = hour; parts.minute = minute; parts.second = second
        guard let date = utc.date(from: parts) else { return nil }
        let stamp = Int(date.timeIntervalSince1970)
        // Reject a date that only parsed because the calendar rolled it over (month 13, day 40).
        guard fileNameStem(stamp) == text else { return nil }
        return stamp
    }

    private static func fileNameStem(_ stamp: Int) -> String {
        let parts = utcParts(stamp)
        var text = pad(parts.year, 4) + pad(parts.month, 2) + pad(parts.day, 2)
        text += "T" + pad(parts.hour, 2) + pad(parts.minute, 2) + pad(parts.second, 2) + "Z"
        return text
    }
}
