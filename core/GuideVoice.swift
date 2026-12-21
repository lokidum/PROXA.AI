import Foundation

/// Spoken controls for guide mode. Existing recognisers decide first so one
/// phrase never means two things: Stop, "what is this", and the lesson
/// follow-ups ("simpler", "why", "resume lesson"). The table below adds only
/// what those do not cover, using the same wording as the lesson coach.
enum GuideVoice {
    static let table: [(GuideCommand, [String])] = [
        (.next, ["next", "next step", "continue", "go on", "done", "i did it", "i m done"]),
        (.back, ["back", "previous", "previous step", "go back"]),
        (.repeatStep, ["repeat", "repeat step", "repeat that", "say that again", "read aloud", "read that aloud"]),
        (.showMe, ["show me", "show me where", "where do i click", "circle it", "circle that", "point to it", "point it out"]),
        (.doItForMe, ["do it for me", "do this for me", "do that for me", "you do it", "can you do it for me"]),
        (.resume, ["resume", "resume lesson", "carry on", "keep going"])
    ]

    static func parse(_ text: String) -> GuideCommand? {
        guard text.utf8.count <= 256 else { return nil }
        var words = PackText.normalised(text).split(separator: " ").map(String.init)
        if let first = words.first, ["proxa", "proxy", "proxes", "peroxa"].contains(first), words.count > 1 { words.removeFirst() }
        let key = words.joined(separator: " ")
        guard !key.isEmpty else { return nil }
        if Command.isStop(normalised: key) { return .stop }
        if PointQuestion.matches(key) { return .whatIsThis }
        switch LessonContinuity.turn(key) {
        case .simpler?: return .simpler
        case .explain?: return .why
        case .recap?: return ["resume lesson", "back to the lesson", "back to the step"].contains(key) ? .resume : .repeatStep
        case .diagram?: return nil
        case nil: break
        }
        return table.first { $0.1.contains(key) }?.0
    }
}

/// The optional proactive hint. Off unless `proxa.guide.hints` is true.
/// Only inside an active lesson, only after the learner has done something and
/// then paused for three seconds, at most once per pause. Any input cancels it.
struct GuideHint: Sendable {
    static let key = "proxa.guide.hints"
    static let idle: Duration = .seconds(3)

    static func enabled(_ defaults: UserDefaults = .standard) -> Bool { ExperimentalFlags.effective(key, defaults) }

    private var lastInput: ContinuousClock.Instant?
    private var hinted = false
    private(set) var visible = false

    init() {}

    /// Any keystroke, click, spoken word or screen change by the learner.
    /// Returns true when a hint was showing and should be taken away.
    mutating func noteInput(at now: ContinuousClock.Instant) -> Bool {
        lastInput = now
        hinted = false
        defer { visible = false }
        return visible
    }

    /// True once per pause when a hint should be shown now.
    mutating func due(now: ContinuousClock.Instant, enabled: Bool, lessonActive: Bool) -> Bool {
        guard enabled, lessonActive else {
            lastInput = nil
            hinted = false
            return false
        }
        guard let lastInput, !hinted, now - lastInput >= Self.idle else { return false }
        hinted = true
        visible = true
        return true
    }
}

/// Decides what a heard utterance means for a running (or parked) lesson. Pure, so it is table-tested.
/// Speech starting never ends a lesson; only Stop, a guard, a new goal or a timeout does.
enum GuideRoute {
    enum Decision: Equatable, Sendable {
        /// Not for the guide. Normal Drive handles it and the lesson carries on.
        case pass
        case command(GuideCommand)
        /// Stop: end the lesson, then let the normal Stop path run too.
        case end
        /// "Proxa resume" for a parked lesson.
        case resume
    }

    /// The same wake addressing the plan loop requires.
    static func addressed(_ raw: String) -> Bool {
        Drive.addressed(raw) != nil && Drive.validWake(raw) && raw.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func decide(_ raw: String, requireWake: Bool, active: Bool, parked: Bool) -> Decision {
        guard active || parked, let command = GuideVoice.parse(raw) else { return .pass }
        if command == .stop { return active ? .end : .pass }
        let wake = addressed(raw)
        if !active { return command == .resume && wake ? .resume : .pass }
        // Acting for the learner always needs the exact wake word, whatever the wake setting.
        if command == .doItForMe && !wake { return .pass }
        if requireWake && !wake { return .pass }
        return .command(command)
    }

    /// A lesson paused or given up is kept briefly for the same app and window.
    struct Parked {
        static let window: Duration = .seconds(120)
        let session: GuideSession
        let bundle: String
        let window_: UInt32
        let at: ContinuousClock.Instant

        init(_ session: GuideSession, bundle: String, window: UInt32, at: ContinuousClock.Instant = .now) {
            self.session = session
            self.bundle = bundle
            self.window_ = window
            self.at = at
        }

        func claim(bundle: String, window: UInt32, now: ContinuousClock.Instant = .now) -> GuideSession? {
            guard session.status != .stopped, session.status != .finished, self.bundle == bundle,
                  window_ == window, now - at <= Self.window else { return nil }
            return session
        }
    }
}
