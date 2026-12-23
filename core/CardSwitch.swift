import Foundation

/// A switch answering the review card that follows a number chosen in a switch scan (apps/macos/AgentReview.swift).
/// The card is scanned like any switch scan: two stops, Cancel first and Continue second, highlighted in turn at the
/// scan speed. Pure values: the app feeds it key events with their own timestamps and the clock, and does what it says.
///
/// - While the card is up every edge of the switch key is Proxa's, so a press never reaches another app.
/// - Only a fresh bare key down (not a repeat, no modifier) whose timestamp is after the highlighted stop appeared answers the card. A
///   held key, a repeat, the press that chose the number and a press queued before the highlight moved all answer
///   nothing.
/// - Cancel is highlighted first, so a press as soon as the card shows declines.
/// - At the deadline nothing is answered. The card then expires as every card does, with nothing pressed.
struct CardSwitch: Equatable, Sendable {
    enum Stop: Equatable, Sendable { case cancel, proceed }
    enum Outcome: Equatable, Sendable {
        /// Proxa keeps the key event and nothing happens.
        case consume
        /// The card is answered: true is Continue, false is Cancel.
        case answer(Bool)
    }

    static let order: [Stop] = [.cancel, .proceed]

    private(set) var index = 0
    /// When the highlighted stop appeared, on the clock key events are stamped with (system uptime).
    private(set) var highlightedSince: TimeInterval
    private(set) var deadline: TimeInterval
    let speed: TimeInterval
    private(set) var answered = false

    var stop: Stop { Self.order[index] }

    /// Nil for a speed or deadline that cannot run a scan. `opened` is when the card showed.
    init?(opened: TimeInterval, deadline: TimeInterval, speed: TimeInterval) {
        guard speed.isFinite, speed > 0, opened.isFinite, deadline.isFinite, opened < deadline else { return nil }
        highlightedSince = opened
        self.deadline = deadline
        self.speed = speed
    }

    /// The card's description ended, so its time to answer runs from then. Only ever brings the end nearer.
    mutating func close(at time: TimeInterval) { deadline = min(deadline, time) }

    /// Moves the highlight on. False, and nothing moves, once the card is answered or past its deadline.
    @discardableResult
    mutating func advance(now: TimeInterval) -> Bool {
        guard !answered, now < deadline, now >= highlightedSince else { return false }
        index = (index + 1) % Self.order.count
        highlightedSince = now
        return true
    }

    /// One edge of the switch key. Every edge is consumed; only a fresh bare press (no Command, Option, Control, Shift
    /// or Fn, the same test as the scan itself) after the highlight answers.
    mutating func key(down: Bool, repeating: Bool, bare: Bool, timestamp: TimeInterval, now: TimeInterval) -> Outcome {
        guard down, bare, !repeating, !answered, now < deadline, timestamp < deadline,
              timestamp > highlightedSince, timestamp <= now else { return .consume }
        answered = true
        return .answer(stop == .proceed)
    }
}
