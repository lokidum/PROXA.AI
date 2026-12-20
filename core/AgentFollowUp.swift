import Foundation

/// Remembers one question the plan loop asked, for a short time, so the
/// person's next wake-addressed utterance can answer it. In memory only, never
/// logged. The question is model text and is kept for display only: it is never
/// put into a goal. The answer is the person's own speech, so it is as trusted
/// as any goal. The pending state is used once and then gone.
struct AgentFollowUp: Sendable {
    static let window: Duration = .seconds(30)
    static let marker = "Answer to your question: "
    /// Bounds keep the joined goal inside AgentPrompt.goalLimit.
    static let goalPart = 300
    static let answerPart = 150

    struct Pending: Equatable, Sendable {
        let goal: String
        let question: String
        let bundle: String
        let asked: ContinuousClock.Instant
    }

    private(set) var pending: Pending?

    /// Remember a goal and the question it ended with. An empty goal or a
    /// question that cannot be shown safely leaves nothing pending.
    mutating func ask(goal: String, question: String, bundle: String, now: ContinuousClock.Instant = .now) {
        let cleanGoal = AgentPlan.flatten(goal).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanGoal.isEmpty, !bundle.isEmpty, let shown = AgentPlan.clean(question) else { pending = nil; return }
        pending = Pending(goal: String(cleanGoal.prefix(Self.goalPart)), question: shown, bundle: bundle, asked: now)
    }

    /// The goal for a new loop if this utterance arrives in time, in the same
    /// app, and is not empty. Taking it spends it. Anything else returns nil
    /// and leaves a fresh start, and an expired question is forgotten.
    mutating func answer(_ utterance: String, bundle: String, now: ContinuousClock.Instant = .now) -> String? {
        guard let held = pending else { return nil }
        pending = nil
        guard now >= held.asked, now - held.asked <= Self.window, held.bundle == bundle else { return nil }
        let spoken = AgentPlan.flatten(utterance).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !spoken.isEmpty else { return nil }
        return held.goal + " " + Self.marker + String(spoken.prefix(Self.answerPart))
    }

    mutating func clear() { pending = nil }
}
