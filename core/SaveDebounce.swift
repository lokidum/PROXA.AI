import Foundation

/// When a burst of small changes is written to storage. Pure: the caller supplies the time, so the rule can be
/// checked without a clock. A change waits `delay` seconds for a quieter moment, but never longer than `maxWait`
/// from the first unsaved change, so a steady stream still reaches disk. Quitting and the hourly timer save
/// at once whatever this says.
struct SaveDebounce: Equatable {
    var delay: TimeInterval = 1
    var maxWait: TimeInterval = 10
    private(set) var first: TimeInterval?
    private(set) var last: TimeInterval?

    var dirty: Bool { first != nil }

    mutating func changed(at now: TimeInterval) {
        if first == nil { first = now }
        last = now
    }

    /// Seconds from `now` until a save is due, or nil when nothing is waiting. Zero or less means now.
    func wait(at now: TimeInterval) -> TimeInterval? {
        guard let first, let last else { return nil }
        let quiet = last + delay - now
        let limit = first + maxWait - now
        return min(quiet, limit)
    }

    func due(at now: TimeInterval) -> Bool { (wait(at: now) ?? 1) <= 0 }

    mutating func saved() {
        first = nil
        last = nil
    }
}

/// The most activity records ever held in memory or on disk.
enum ActivityLimit {
    static let records = 2000

    /// How many of the oldest records to drop so a list of `count` fits, newest first.
    static func excess(_ count: Int) -> Int { max(0, count - records) }
}
