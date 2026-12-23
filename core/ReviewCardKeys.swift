import Foundation

/// How a review card (apps/macos/AgentReview.swift) is answered from the keyboard, a click or an Accessibility press,
/// and how long it waits. Pure values: the app feeds it key events with their own timestamps and the clock, and does
/// what it says. The switch-scanned card keeps its own rules (core/CardSwitch.swift).
///
/// - The card waits `window` seconds counted from when it is shown, not from when the screen was read. The executor's
///   pre-dispatch recheck is unchanged and still refuses a step whose screen reading is too old or has changed.
/// - Cancel is selected first. Tab, Shift Tab and the arrow keys move the selection between Cancel and Continue.
/// - Return or Space presses the selected button. Only a fresh bare key down (not a repeat, no modifier) whose
///   timestamp is after the selection moved there answers, the same rule as `CardSwitch`. A key queued before the
///   card showed or before the selection moved answers nothing.
/// - Continue is never the default button. It is only accepted once the card has been showing for `settle` seconds,
///   so a Return or Space typed for another reason a moment after the card appears approves nothing.
/// - Cancel can be pressed at any time. Escape is the Stop key and is handled by Stop (core/EscapeRoute.swift).
/// - Nothing on the card can be answered after the deadline, and at the deadline the card says it timed out.
struct ReviewCardKeys: Equatable, Sendable {
    enum Key: Equatable, Sendable { case returnKey, space, tab, backTab, left, right, escape, other }
    typealias Stop = CardSwitch.Stop
    enum Outcome: Equatable, Sendable {
        /// Proxa keeps the key event and nothing happens.
        case consume
        /// The selection moved. The app shows it and announces the button's name.
        case moved(Stop)
        /// Continue was pressed before it was ready (the card's first second, or the selection had not rested on
        /// Continue long enough). Nothing is answered.
        case tooSoon
        /// A key that is not one of the card's keys: the selection went back to Cancel and the wait restarted.
        /// `first` is true only for the first such key on this card, when the app says typing was paused.
        case typing(first: Bool)
        /// Return or Space too soon after another key: nothing is answered and the wait restarts. `say` is true when
        /// the app should say `waitLine`, at most once every `waitRepeat` seconds, so a slow press is never silent.
        case notYet(say: Bool)
        /// The card is answered: true is Continue, false is Cancel.
        case answer(Bool)
    }

    /// The modifier flags of a key event, with the same raw values as AppKit's `NSEvent.ModifierFlags`, so the app
    /// passes the event's flags through unchanged and the tests use the flags AppKit really sends.
    struct Mods: OptionSet, Equatable, Sendable {
        let rawValue: UInt
        init(rawValue: UInt) { self.rawValue = rawValue }
        static let capsLock = Mods(rawValue: 1 << 16)
        static let shift = Mods(rawValue: 1 << 17)
        static let control = Mods(rawValue: 1 << 18)
        static let option = Mods(rawValue: 1 << 19)
        static let command = Mods(rawValue: 1 << 20)
        static let numericPad = Mods(rawValue: 1 << 21)
        static let help = Mods(rawValue: 1 << 22)
        static let function = Mods(rawValue: 1 << 23)
        /// What AppKit sets on an arrow key with nothing held: arrows are function keys on the numeric pad.
        static let arrow: Mods = [.function, .numericPad]
    }

    /// Seconds a card waits for an answer, counted from when it is shown.
    static let window: TimeInterval = 30
    /// Seconds the card must have been showing before Return or Space does anything, and before Continue is accepted.
    static let settle: TimeInterval = 1
    /// Seconds after any key that is not a deliberate move during which Return and Space do nothing.
    static let quiet: TimeInterval = 1
    /// Seconds the selection must rest on Continue before Return or Space presses it, so Tab then Space in typing
    /// rhythm can never approve.
    static let rest: TimeInterval = 0.7
    /// The shortest card worth showing when a task's own end limits it.
    static let shortest: TimeInterval = 5

    static let timedOut = "The card timed out. Nothing was done."
    static let cancelledLine = "Cancelled. Nothing was done."
    /// `cancelledLine` for Proxa's own voice. It has no word that Drive's open microphone could take for a Stop.
    static let closedAloud = "The card is closed. Nothing was done."
    static let tooSoonLine = "Continue is not ready yet. Press it again in a moment."
    static let typingLine = "Your typing was paused. A review card has the keyboard."
    static let waitLine = "Not yet. Wait a moment, then press Return once."
    /// Seconds between two spoken `waitLine`s.
    static let waitRepeat: TimeInterval = 3
    static let keysLine = "Cancel is selected. Press Tab to move to Continue, wait a moment, then Return or Space to press it. Escape is Stop: it closes the card and does nothing."

    /// How long the person has, said when it is under the full `window`. Nil at the full window.
    static func timeLine(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds < window else { return nil }
        let whole = max(1, Int(seconds.rounded(.down)))
        return "You have \(whole) seconds to answer."
    }

    private(set) var selected: Stop = .cancel
    /// When the selection last moved, on the clock key events are stamped with (system uptime).
    private(set) var selectedSince: TimeInterval
    /// When the last key that was not a deliberate move arrived (typing, or a Return or Space that did nothing).
    private(set) var noiseAt: TimeInterval?
    private(set) var typed = false
    private var waitSaidAt: TimeInterval?
    let opened: TimeInterval
    private(set) var deadline: TimeInterval
    /// Seconds to answer, and the task's own end when it has one. A spoken description never moves that end.
    private let window: TimeInterval
    private let limit: TimeInterval?
    private(set) var answered = false
    /// False while Proxa is reading the card aloud and has not yet said the action and the target.
    private(set) var heard = true
    /// When a card that could not be read aloud was left to be read on screen.
    private(set) var unsaidAt: TimeInterval?
    /// Seconds to answer once the card has been read, when that is less than `window`.
    private let answerTime: TimeInterval?

    /// Nil for a time that cannot run a card. `opened` is when the card showed. `cap` is the time a task has left
    /// (a routine or plan ends at its own limit): the card then waits the lesser of `window` and `cap`, and no card
    /// is shown when that is under `shortest` seconds.
    /// `lease` is the time left of a screen reading that cannot be taken again: the card then closes with it, however
    /// short, so the time it says is the time it has. `answerTime` is for a card read aloud whose answer counts only
    /// while the look taken after it is fresh.
    init?(opened: TimeInterval, window: TimeInterval = ReviewCardKeys.window, cap: TimeInterval? = nil, lease: TimeInterval? = nil,
          answerTime: TimeInterval? = nil) {
        guard opened.isFinite, window.isFinite, window >= Self.window else { return nil }
        var wait = window
        if let cap {
            guard cap.isFinite, cap >= Self.shortest else { return nil }
            wait = min(window, cap)
        }
        if let lease {
            guard lease.isFinite, lease > Self.settle else { return nil }
            wait = min(wait, lease)
        }
        self.opened = opened
        selectedSince = opened
        deadline = opened + wait
        self.window = window
        self.answerTime = answerTime.flatMap { $0.isFinite && $0 > Self.settle ? $0 : nil }
        var least = cap
        if let lease { least = min(least ?? lease, lease) }
        if let least { limit = opened + least } else { limit = nil }
    }

    /// Proxa is reading the card aloud, for `longest` seconds at most. The time to answer starts after that.
    mutating func describing(longest: TimeInterval) {
        guard longest.isFinite, longest > 0 else { return }
        let end = opened + window + longest
        deadline = limit.map { min($0, end) } ?? end
        heard = false
    }

    /// Proxa has said the action and the target.
    mutating func essentialSaid() { heard = true }

    /// The description ended at `time`. Only ever brings the end nearer. `said` is false when it could not be heard
    /// (the sound is off, or speech failed): the card is then not taken as heard.
    mutating func described(at time: TimeInterval, said: Bool = true) {
        deadline = min(deadline, max(opened, time) + min(window, answerTime ?? window))
        if said { heard = true } else if !heard { unsaidAt = max(opened, time) }
    }

    /// Whether a Continue that is not known to be the person's own hand may count. After the action and target were
    /// said, or, on a card that could not be read aloud, once it has been on screen for `settle` since that was
    /// known, which is the guard every such press has.
    func assisted(now: TimeInterval) -> Bool {
        if heard { return true }
        guard let unsaidAt else { return false }
        return now - unsaidAt >= Self.settle
    }

    func expired(now: TimeInterval) -> Bool { now >= deadline }

    /// True once Continue may be accepted at `time`.
    func settled(_ time: TimeInterval) -> Bool { time - opened >= Self.settle }

    /// The modifiers that make a key not bare. Caps Lock never counts. For an arrow, the function and numeric pad
    /// flags AppKit always sets do not count either.
    static func bare(_ key: Key, _ mods: Mods) -> Bool {
        var ignored: Mods = [.capsLock]
        if key == .left || key == .right { ignored.formUnion(.arrow) }
        if key == .backTab { ignored.insert(.shift) }
        // Keypad Enter is Return with the numeric pad flag.
        if key == .returnKey { ignored.insert(.numericPad) }
        return mods.subtracting(ignored).isEmpty
    }

    /// One key event while the card is key. Every key down is kept by the card, so nothing typed reaches another app.
    mutating func key(_ key: Key, down: Bool, repeating: Bool, mods: Mods, timestamp: TimeInterval,
                      now: TimeInterval) -> Outcome {
        guard down, !answered, !expired(now: now), timestamp < deadline, timestamp <= now,
              timestamp >= opened else { return .consume }
        let bare = Self.bare(key, mods)
        switch key {
        case .tab, .backTab, .left, .right:
            // A deliberate move. A held Tab only moves the selection back and forth.
            guard bare else { return noise(timestamp) }
            // A move inside the quiet second after typing or an early Return is part of that typing: back to
            // Cancel, and the wait restarts. Only a move made after a pause is deliberate.
            if quiet(timestamp) {
                selected = .cancel
                selectedSince = timestamp
                noiseAt = timestamp
                return .moved(.cancel)
            }
            selected = selected == .cancel ? .proceed : .cancel
            selectedSince = timestamp
            return .moved(selected)
        case .returnKey, .space:
            // In the first second, while typing, as a repeat or with a modifier: nothing at all, not even Cancel.
            guard bare, !repeating, settled(timestamp), timestamp > selectedSince else {
                noiseAt = timestamp
                return .consume
            }
            if quiet(timestamp) {
                // Too soon after another key. The wait restarts, and the person is told to wait and press once.
                noiseAt = timestamp
                let say = waitSaidAt.map { timestamp - $0 >= Self.waitRepeat } ?? true
                if say { waitSaidAt = timestamp }
                return .notYet(say: say)
            }
            if selected == .proceed && timestamp - selectedSince < Self.rest {
                noiseAt = timestamp
                return .tooSoon
            }
            return answer(selected == .proceed, at: timestamp)
        case .escape:
            return .consume
        case .other:
            return noise(timestamp)
        }
    }

    /// True inside the quiet second after typing or a Return or Space that did nothing.
    private func quiet(_ timestamp: TimeInterval) -> Bool {
        noiseAt.map { timestamp - $0 < Self.quiet } ?? false
    }

    /// Typing: back to Cancel, the wait for Return and Space restarts, and the first time the app says so.
    private mutating func noise(_ timestamp: TimeInterval) -> Outcome {
        selected = .cancel
        selectedSince = timestamp
        noiseAt = timestamp
        let first = !typed
        typed = true
        return .typing(first: first)
    }

    /// A click or an Accessibility press on one of the card's buttons. Cancel always answers; Continue only once
    /// the card has settled and before the deadline. `byHand` is false for a press that is not known to be the
    /// person's own hand on the mouse (a dwell, a voice command, another assistive press). While Proxa reads the card
    /// aloud, such a Continue counts only once the action and target have been said.
    mutating func press(proceed: Bool, now: TimeInterval, byHand: Bool = true) -> Outcome {
        guard !answered, !expired(now: now), now >= opened else { return .consume }
        if proceed, !byHand, !assisted(now: now) { return .tooSoon }
        return answer(proceed, at: now)
    }

    private mutating func answer(_ proceed: Bool, at time: TimeInterval) -> Outcome {
        if proceed && !settled(time) { return .tooSoon }
        answered = true
        return .answer(proceed)
    }

    /// What VoiceOver hears when the card shows: its title, what will happen and how to answer. The detail is the
    /// card's own checked text (`AgentPlan.reviewDetail` and the like), bounded here.
    static func announcement(title: String, detail: String) -> String {
        summary(title: title, detail: detail) + " " + keysLine
    }

    /// The first thing said on a switch-scanned card, before the name of the first stop.
    static func scanAnnouncement(title: String, detail: String) -> String {
        summary(title: title, detail: detail) + " The switch scans Cancel, then Continue. "
    }

    private static func summary(title: String, detail: String) -> String {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let short = trimmed.count > 240 ? String(trimmed.prefix(240)) + "…" : trimmed
        var text = "Review card. " + title
        if short.isEmpty { return text }
        let ended = [".", "…", "?", "!"].contains { short.hasSuffix($0) }
        text += " " + short + (ended ? "" : ".")
        return text
    }
}

/// How a review card ended. Only `.approved` lets the step go on to the executor's recheck.
enum ReviewAnswer: Equatable, Sendable {
    case approved
    /// Cancel was pressed.
    case declined
    /// Nobody answered before the deadline.
    case timedOut
    /// Stop, a changed screen, a cancelled task or another card closed it.
    case closed
}
