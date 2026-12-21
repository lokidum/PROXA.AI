import Foundation

/// What a piece of speech is, once any wake name is removed.
enum MeetingUtterance: CaseIterable, Sendable { case goal, confirmation, delete, stop, liveHelp, plain }

/// How the sentence opens. Only the exact word "Proxa" is a wake name for anything but Stop.
/// The looser spellings the recogniser produces ("Proxy", "Proxes", "Peroxa") can only stop capture.
enum MeetingWake: CaseIterable, Sendable { case none, exact, alias }

/// Where speech heard during a meeting may go.
enum MeetingRoute: Equatable, Sendable {
    case captionsOnly                // shown as text, nothing else
    case liveHelp                    // a text-only answer from the transcript
    case agentGoal                   // the person's request to the agent loop (no meeting is live)
    case needsOnScreenConfirmation   // a microphone goal during a live meeting: the person must confirm on screen
    case confirmation                // approves something the person was already shown
    case delete                      // asks to delete the meeting (two steps)
    case stop                        // ends capture
}

/// While a meeting is live, no speech starts an action by itself. App audio can never issue, confirm, delete
/// or stop anything, even if it says "Proxa confirm" or "Proxa stop". Without headphones another caller's voice
/// also reaches the microphone channel, so a microphone goal during a live meeting is only ever a request that
/// needs the person's on-screen confirmation.
enum MeetingIsolation {
    static func route(meetingLive: Bool, channel: MeetingChannel, wake: MeetingWake,
                      kind: MeetingUtterance) -> MeetingRoute {
        guard channel == .microphone else { return .captionsOnly }
        // Stop never needs a wake name and is checked before anything else.
        if kind == .stop { return .stop }
        guard wake == .exact else { return .captionsOnly }
        switch kind {
        case .goal: return meetingLive ? .needsOnScreenConfirmation : .agentGoal
        case .confirmation: return .confirmation
        case .delete: return .delete
        case .liveHelp: return meetingLive ? .liveHelp : .captionsOnly
        case .stop, .plain: return .captionsOnly
        }
    }

    private static let helpPhrases: [String: Help] = [
        "what did they just ask": .lastQuestion, "what did they ask": .lastQuestion,
        "what was the question": .lastQuestion,
        "summarise so far": .summary, "summarize so far": .summary, "summary so far": .summary,
        "suggest a reply": .reply, "suggest reply": .reply
    ]

    enum Help: Sendable { case lastQuestion, summary, reply }

    static let deletePhrases: Set<String> = [
        "delete this meeting", "delete the meeting", "delete meeting", "forget this meeting"
    ]

    /// The only words that confirm a delete. Not the navigation confirmations.
    static func confirmsDelete(_ text: String) -> Bool {
        text.lowercased().split { $0.isWhitespace || ",.!?".contains($0) }.map(String.init) == ["proxa", "confirm", "delete"]
    }

    /// Stop rules for the meeting microphone: a wake name followed by stop, or a last sentence of just "Stop".
    static func requestsStop(_ text: String) -> Bool {
        let words = text.lowercased().split { $0.isPunctuation || $0.isWhitespace }
        let last = text.split { ".!?".contains($0) || $0.isNewline }.last(where: { $0.contains(where: \.isLetter) })
        let standalone = last?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "stop"
        return VoiceSession.containsWakeStop(words) || standalone || words == ["stop"]
    }

    private static func normalised(_ text: String) -> String {
        Command.normal(text).replacingOccurrences(of: ",", with: "")
    }

    /// Classify text on its own. Stop is decided first, so no stop phrase can become a goal,
    /// a confirmation or a delete. A wake name must open the sentence, so words that merely
    /// contain "Proxa confirm" later in a sentence are never wake-addressed.
    static func classify(_ text: String) -> (wake: MeetingWake, kind: MeetingUtterance) {
        let rest = Drive.addressed(text)
        let wake: MeetingWake = rest == nil ? .none : (AgentPlan.startsGoal(text) ? .exact : .alias)
        if requestsStop(text) { return (wake, .stop) }
        if let rest, Command.isStop(normalised: Command.normal(rest)) { return (wake, .stop) }
        // The second Drive confirmation form has no wake name, so it can never be wake-addressed.
        if ["Open", "Search"].contains(where: { Drive.confirms(text, action: $0) }) || confirmsDelete(text) {
            return (wake, .confirmation)
        }
        guard let rest else { return (wake, .plain) }
        let body = normalised(rest)
        if body.isEmpty { return (wake, .plain) }
        if deletePhrases.contains(body) { return (wake, .delete) }
        if helpPhrases[body] != nil { return (wake, .liveHelp) }
        return (wake, .goal)
    }

    static func help(for text: String) -> Help? {
        guard AgentPlan.startsGoal(text), let rest = Drive.addressed(text) else { return nil }
        return helpPhrases[normalised(rest)]
    }

    /// Route text heard on one channel.
    static func route(_ text: String, meetingLive: Bool, channel: MeetingChannel) -> MeetingRoute {
        let heard = classify(text)
        return route(meetingLive: meetingLive, channel: channel, wake: heard.wake, kind: heard.kind)
    }
}

/// A text-only answer built from the numbered excerpts. It is never spoken into the call.
struct MeetingHelpAnswer: Equatable, Sendable {
    let title: String
    let lines: [String]
    let citations: [Int]
    /// Always false. Help is shown as text and never read aloud or sent to the call.
    let speakAloud = false
    var text: String { ([title] + lines).joined(separator: "\n") }
}

enum MeetingHelp {
    /// How many recent excerpts help looks at.
    static let window = 30

    private static func recent(_ excerpts: [MeetingExcerpt]) -> [MeetingExcerpt] { Array(excerpts.suffix(window)) }

    /// Someone else: app audio, an unsure line (it may well be someone else), or a labelled speaker who is not
    /// the person. Without labels or app audio every line comes from the microphone and cannot be attributed.
    static func isOther(_ excerpt: MeetingExcerpt, selfSpeaker: String?) -> Bool {
        if excerpt.speaker == SpeakerLabels.unsure || excerpt.channel == .appAudio { return true }
        guard let speaker = excerpt.speaker, let selfSpeaker else { return false }
        return speaker != selfSpeaker
    }

    /// "What did they just ask": the latest question from someone else.
    static func lastQuestion(_ excerpts: [MeetingExcerpt], selfSpeaker: String? = nil) -> MeetingHelpAnswer {
        let pool = recent(excerpts)
        if let found = pool.last(where: { isOther($0, selfSpeaker: selfSpeaker) && MeetingExtractor.isQuestion($0.text) }) {
            return MeetingHelpAnswer(title: "Last question from someone else", lines: ["“" + found.text + "” [\(found.number)]"],
                                     citations: [found.number])
        }
        // With no way to tell speakers apart, offer the latest question and say so.
        let attributable = pool.contains { isOther($0, selfSpeaker: selfSpeaker) }
        if !attributable, let found = pool.last(where: { MeetingExtractor.isQuestion($0.text) }) {
            return MeetingHelpAnswer(title: "Last question heard (the speaker is not known)",
                                     lines: ["“" + found.text + "” [\(found.number)]"], citations: [found.number])
        }
        return MeetingHelpAnswer(title: "No question from someone else yet", lines: [], citations: [])
    }

    /// "Summarise so far": extractive only, with a number against every line.
    static func summaryNow(_ excerpts: [MeetingExcerpt]) -> MeetingHelpAnswer {
        let found = MeetingExtractor.extract(excerpts).summary
        var lines: [String] = []
        var cited: [Int] = []
        for (label, items) in [("Decision", found.decisions), ("Action", found.actions), ("Open question", found.openQuestions)] {
            for item in items {
                var line = label + ": " + item.text
                if let owner = item.owner { line += " (owner " + owner + ")" }
                if let deadline = item.deadline { line += " (due " + deadline + ")" }
                lines.append(line + " " + item.citations.map { "[\($0)]" }.joined())
                cited += item.citations
            }
        }
        if lines.isEmpty {
            // Nothing matched a pattern. Quote the latest lines rather than paraphrase them.
            for excerpt in excerpts.suffix(3) {
                lines.append("“" + excerpt.text + "” [\(excerpt.number)]")
                cited.append(excerpt.number)
            }
        }
        guard !lines.isEmpty else { return MeetingHelpAnswer(title: "Nothing to summarise yet", lines: [], citations: []) }
        return MeetingHelpAnswer(title: "Summary so far (extracted, check each line against its number)",
                                 lines: lines, citations: Array(Set(cited)).sorted())
    }

    /// "Suggest a reply": a labelled scaffold from the last question. It never claims a fact
    /// unless a numbered excerpt states it outright.
    static func suggestedReply(_ excerpts: [MeetingExcerpt], selfSpeaker: String? = nil) -> MeetingHelpAnswer {
        let asked = lastQuestion(excerpts, selfSpeaker: selfSpeaker)
        guard let number = asked.citations.first, let question = excerpts.first(where: { $0.number == number }) else {
            return MeetingHelpAnswer(title: "No question to reply to yet", lines: [], citations: [])
        }
        var lines = ["Suggestion only, not said to the call: " + MeetingBrief.suggestedReply(to: question.text)]
        var cited = [number]
        let facts = excerpts.filter { !MeetingExtractor.isQuestion($0.text) && $0.number < number }
        if MeetingAnswer.isDirect(question.text),
           let quote = MeetingAnswer.resolve(question.text, facts: facts.map(\.text)),
           let source = facts.last(where: { $0.text == quote }) {
            lines.append("From the transcript: “" + quote + "” [\(source.number)]")
            cited.append(source.number)
        }
        return MeetingHelpAnswer(title: "Suggested reply to [\(number)]", lines: lines, citations: cited.sorted())
    }
}
