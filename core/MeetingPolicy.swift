import Foundation

/// What a piece of speech is, once any wake name is removed.
enum MeetingUtterance: CaseIterable, Sendable { case goal, confirmation, stop, liveHelp, plain }

/// Where speech heard during a meeting may go.
enum MeetingRoute: Equatable, Sendable {
    case captionsOnly   // shown as text, nothing else
    case liveHelp       // a text-only answer from the transcript
    case agentGoal      // the person's request to the agent loop
    case confirmation   // approves something the person was already shown
    case stop           // ends capture
}

/// While a meeting is live, only wake-addressed speech from the microphone can reach the agent.
/// App audio is other people. It can never issue or confirm a command, even if it says
/// "Proxa confirm" or "Proxa stop".
enum MeetingIsolation {
    static func route(meetingLive: Bool, channel: MeetingChannel, wakeAddressed: Bool,
                      kind: MeetingUtterance) -> MeetingRoute {
        guard channel == .microphone else { return .captionsOnly }
        // A spoken Stop only ever ends capture. It never needs the wake name from the microphone.
        if kind == .stop { return .stop }
        guard wakeAddressed else { return .captionsOnly }
        switch kind {
        case .goal: return .agentGoal
        case .confirmation: return .confirmation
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

    /// Classify text on its own. A wake name must open the sentence. Words that merely
    /// contain "Proxa confirm" later in a sentence are never wake-addressed.
    static func classify(_ text: String) -> (wakeAddressed: Bool, kind: MeetingUtterance) {
        let rest = Drive.addressed(text)
        let body = Command.normal(rest ?? text).replacingOccurrences(of: ",", with: "")
        let kind: MeetingUtterance
        if body == "stop" { kind = .stop }
        else if rest == nil { kind = .plain }
        else if body == "confirm" || body.hasPrefix("confirm ") { kind = .confirmation }
        else if helpPhrases[body] != nil { kind = .liveHelp }
        else if body.isEmpty { kind = .plain }
        else { kind = .goal }
        return (rest != nil, kind)
    }

    static func help(for text: String) -> Help? {
        guard let rest = Drive.addressed(text) else { return nil }
        return helpPhrases[Command.normal(rest).replacingOccurrences(of: ",", with: "")]
    }

    /// Route text heard on one channel.
    static func route(_ text: String, meetingLive: Bool, channel: MeetingChannel) -> MeetingRoute {
        let heard = classify(text)
        return route(meetingLive: meetingLive, channel: channel, wakeAddressed: heard.wakeAddressed, kind: heard.kind)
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

    /// Someone else: app audio, or a labelled speaker who is not the person. Without labels or
    /// app audio every line comes from the microphone and cannot be attributed.
    static func isOther(_ excerpt: MeetingExcerpt, selfSpeaker: String?) -> Bool {
        if excerpt.channel == .appAudio { return true }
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
