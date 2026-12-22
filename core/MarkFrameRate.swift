import Foundation

/// How often the Proxa mark (apps/macos/DesignSystem/ProxaMarkView.swift) redraws, as a pure decision.
///
/// Before this, the idle mark redrew at 60 frames a second for as long as Proxa ran: the timeline paused only for
/// Reduce Motion or a state that settles, and idle does not settle. Now:
/// - Reduce Motion, Proxa's own "reduce" setting or a caller's still mark: a still mark, as before.
/// - A state that has settled: a still mark, as before.
/// - The window is not on screen or is covered, the screen is locked, or the displays are asleep: a still mark,
///   whatever the state, because nobody can see it move.
/// - Low Power Mode at idle: a still mark. A working state keeps moving at half rate, so listening still shows.
/// - Idle otherwise: about 15 frames a second, enough for its slow breathing.
/// - Any other state: 60 frames a second, as before.
enum MarkFrameRate {
    enum Activity: Equatable, Sendable {
        /// Ready and waiting: the slow resting motion.
        case idle
        /// A state that moves for as long as it lasts (listening, thinking, working and the rest).
        case moving
        /// A state that settles (paused, offline, needs help, done) and has finished settling.
        case settled
    }

    struct Facts: Equatable, Sendable {
        var activity: Activity = .idle
        /// Reduce Motion, Proxa's "reduce" setting, or a caller that asked for a still mark.
        var still = false
        /// The window holding the mark is on screen and not fully covered.
        var visible = true
        var screenLocked = false
        var displaysAsleep = false
        var lowPower = false
    }

    enum Schedule: Equatable, Sendable {
        /// No timeline ticks: the mark is drawn once and stays.
        case still
        /// At most one frame every this many seconds.
        case every(Double)

        var paused: Bool { self == .still }
        /// The minimum interval to give the timeline. A still schedule is paused, so its value is not used.
        var interval: Double {
            if case .every(let seconds) = self { return seconds }
            return MarkFrameRate.idleInterval
        }
    }

    static let movingInterval = 1.0 / 60
    static let lowPowerMovingInterval = 1.0 / 30
    static let idleInterval = 1.0 / 15

    static func schedule(_ f: Facts) -> Schedule {
        if f.still || f.activity == .settled { return .still }
        if !f.visible || f.screenLocked || f.displaysAsleep { return .still }
        switch f.activity {
        case .idle: return f.lowPower ? .still : .every(idleInterval)
        case .moving: return .every(f.lowPower ? lowPowerMovingInterval : movingInterval)
        case .settled: return .still
        }
    }
}
