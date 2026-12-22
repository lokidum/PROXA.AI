import Foundation

/// The slack a repeating timer may have so the system can batch its wake-ups. Pure.
enum TimerPolicy {
    /// A fifth of the interval, never under 5 ms and never over a quarter of a second. A timer that guards a
    /// deadline keeps its own, tighter rule instead of this one.
    static func tolerance(forInterval interval: TimeInterval) -> TimeInterval {
        guard interval.isFinite, interval > 0 else { return 0 }
        return min(0.25, max(0.005, interval * 0.2))
    }
}
