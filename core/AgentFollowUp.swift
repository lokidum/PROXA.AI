import Foundation

/// Remembers one question the plan loop asked, for a short time, so the
/// person's next wake-addressed utterance can answer it. In memory only, never
/// logged. The question is model text and is kept for display only: it is never
/// put into a goal. The answer is the person's own speech, so it is as trusted
/// as any goal. Whatever the next utterance is, taking the pending question
/// removes it: it is used once, by that utterance, or not at all.
struct AgentFollowUp: Sendable {
    static let window: Duration = .seconds(30)
    static let marker = "Answer to your question: "
    /// Bounds keep the prompt goal inside AgentPrompt.goalLimit.
    static let goalPart = 300
    static let answerPart = 150

    /// What the question was asked against. An answer must find all of it unchanged.
    struct Binding: Equatable, Sendable {
        let bundle: String
        let pid: Int32
        let window: UInt32
        let mode: String
    }

    /// A goal and the person's answer, kept apart. Only the person's own words
    /// can ground free text: the marker and the question never can.
    struct Joined: Equatable, Sendable {
        let goal: String
        let answer: String
        /// What the model is shown as the goal.
        var prompt: String { goal + " " + AgentFollowUp.marker + answer }
        /// What the person said, for grounding and for choosing between twins.
        var spoken: String { goal + " " + answer }
    }

    struct Pending: Equatable, Sendable {
        let goal: String
        let question: String
        let binding: Binding
        /// The web host of the screen the question was asked about, if any.
        let host: String?
        let asked: ContinuousClock.Instant

        /// The joined goal when this question is still fresh, bound to the same
        /// app, process, window and mode, and the utterance is not empty.
        func answer(_ utterance: String, binding now: Binding, at time: ContinuousClock.Instant) -> Joined? {
            guard time >= asked, time - asked <= AgentFollowUp.window, binding == now else { return nil }
            let spoken = AgentPlan.flatten(utterance).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !spoken.isEmpty else { return nil }
            return Joined(goal: goal, answer: String(spoken.prefix(AgentFollowUp.answerPart)))
        }

        /// A browser page must be on the same host as when the question was asked.
        func hostMatches(_ other: String?) -> Bool {
            (host.map(PackText.host) ?? "") == (other.map(PackText.host) ?? "")
        }
    }

    private(set) var pending: Pending?

    /// Remember a goal and the question it ended with. An empty goal or a
    /// question that cannot be shown safely leaves nothing pending.
    mutating func ask(goal: String, question: String, binding: Binding, host: String?,
                      now: ContinuousClock.Instant = .now) {
        let cleanGoal = AgentPlan.flatten(goal).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanGoal.isEmpty, !binding.bundle.isEmpty, let shown = AgentPlan.clean(question) else { pending = nil; return }
        pending = Pending(goal: String(cleanGoal.prefix(Self.goalPart)), question: shown, binding: binding, host: host, asked: now)
    }

    /// Takes the pending question out. Call this first for every heard
    /// utterance, hand the result only to the one path that may use it, and
    /// drop it on every other path.
    mutating func take() -> Pending? {
        defer { pending = nil }
        return pending
    }

    mutating func clear() { pending = nil }
}
