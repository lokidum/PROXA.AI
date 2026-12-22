import Foundation

/// One pending wait for a burst of notifications to go quiet. Pure: the caller supplies the clock. Every
/// notification moves the quiet point; only the first of a burst asks the caller to start a waiter, and that one
/// waiter sleeps `remaining` until nothing is left to wait for. A hundred notifications make one waiter, not a hundred.
struct QuietDebounce {
    let quiet: TimeInterval
    private var last: TimeInterval?
    private var waiting = false

    init(quiet: TimeInterval) { self.quiet = quiet }

    /// Records a notification. True when the caller must start the waiter, false when one already waits.
    mutating func note(at now: TimeInterval) -> Bool {
        last = now
        if waiting { return false }
        waiting = true
        return true
    }

    /// How much longer the waiter must sleep, or nil when the burst has gone quiet (and the wait is over).
    mutating func remaining(at now: TimeInterval) -> TimeInterval? {
        guard waiting, let last else { return nil }
        let left = quiet - (now - last)
        if left > 0 { return left }
        waiting = false
        self.last = nil
        return nil
    }

    /// Forgets everything, for example when the watch stops.
    mutating func cancel() {
        waiting = false
        last = nil
    }
}
