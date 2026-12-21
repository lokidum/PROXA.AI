import Foundation

/// Turns the caption text the panel already holds into the lines of a record, and shapes a record for display.
/// Pure Foundation. Nothing here writes a file, speaks or logs text.
enum MeetingTranscript {
    /// True when there is one tag for every line, so each line's input is known.
    static func fits(_ text: String, tags: [MeetingChannel]?) -> Bool {
        guard let tags else { return false }
        return tags.count == MeetingEvidence.lines(text).count
    }

    /// One line per sentence, the same split the Source view uses, so the numbers match. `tags` says which
    /// input heard each line, and `unsure` marks lines heard on both inputs at nearly the same moment, which get
    /// the speaker "Unsure". If the tags are missing or do not fit the lines, the inputs are not known: every line
    /// is one stream on the microphone channel and the caller must leave the record unlabelled (see `fits`), so no
    /// line is ever called You by default and none is guessed to be someone else.
    static func lines(_ text: String, tags: [MeetingChannel]?, unsure: [Bool]? = nil) -> [(channel: MeetingChannel, speaker: String?, text: String)] {
        let sentences = MeetingEvidence.lines(text)
        let fit = tags.map { $0.count == sentences.count } ?? false
        let marked = fit && unsure?.count == sentences.count
        var built: [(channel: MeetingChannel, speaker: String?, text: String)] = []
        for (index, sentence) in sentences.enumerated() {
            let channel: MeetingChannel = fit ? (tags?[index] ?? .microphone) : .microphone
            let doubt = marked && (unsure?[index] ?? false)
            built.append((channel: channel, speaker: doubt ? SpeakerLabels.unsure : nil, text: sentence))
        }
        return built
    }

    /// The names for the record of this text. When the tags do not fit the lines, the inputs are not known, so the
    /// record is unlabelled: no line is called You and none is called Others.
    static func labels(_ labels: SpeakerLabels, text: String, tags: [MeetingChannel]?) -> SpeakerLabels {
        guard labels.labelled, !fits(text, tags: tags) else { return labels }
        var plain = labels
        plain.labelled = false
        return plain
    }

    /// The numbered excerpts for live help. Empty when there is no text or it is over the record limit.
    static func excerpts(_ text: String, tags: [MeetingChannel]?, unsure: [Bool]? = nil) -> [MeetingExcerpt] {
        MeetingRecord(lines: lines(text, tags: tags, unsure: unsure))?.excerpts ?? []
    }
}

/// One line of the record as shown to the person.
struct MeetingRecordRow: Equatable {
    let text: String
    /// Owner and deadline wording, or empty.
    let detail: String
    /// For example "Lines 1, 3". Never empty: an item with no citation says so.
    let numbers: String
    /// Set when the item is unsupported or cites a line that does not exist. Shown, never hidden.
    let flag: String?
    /// Who said the cited lines, for example "You" or "Others". Nil when the meeting is one unlabelled stream.
    var speaker: String? = nil

    /// What VoiceOver reads for this row: the speaker first, then the words, owner and lines.
    var spoken: String {
        var parts: [String] = []
        if let speaker { parts.append(speaker + ":") }
        parts.append(text)
        if !detail.isEmpty { parts.append(detail) }
        parts.append(numbers)
        return parts.joined(separator: " ")
    }
}

struct MeetingRecordBlock: Equatable {
    let title: String
    let rows: [MeetingRecordRow]
    let emptyNote: String
}

enum MeetingRecordPresentation {
    static let unsupportedFlag = "Unsupported: no numbered line backs this. Check the transcript."

    static func numbers(_ citations: [Int]) -> String {
        if citations.isEmpty { return "No line cited" }
        return (citations.count == 1 ? "Line " : "Lines ") + citations.map(String.init).joined(separator: ", ")
    }

    static func blocks(_ record: MeetingRecord, extraction: MeetingExtraction) -> [MeetingRecordBlock] {
        let titles: [(MeetingSection, String, String)] = [
            (.decisions, "Decisions", "No decisions found."),
            (.actions, "Actions", "No actions found."),
            (.openQuestions, "Open questions", "No open questions."),
            (.needsReview, "Needs review", "Nothing hedged or second-hand.")
        ]
        var result: [MeetingRecordBlock] = []
        for (section, title, empty) in titles {
            var rows: [MeetingRecordRow] = []
            for (index, item) in record.summary[section].enumerated() {
                var detail: [String] = []
                if let owner = item.owner { detail.append("Owner: " + owner + (item.ownerConfirmed ? "" : " (unconfirmed)")) }
                if let deadline = item.deadline { detail.append("Deadline: " + deadline) }
                var flag: String?
                if item.citations.isEmpty {
                    flag = unsupportedFlag
                } else if let missing = item.citations.first(where: { record.excerpt($0) == nil }) {
                    flag = "Unsupported: cites line \(missing), which does not exist. Check the transcript."
                } else if !record.isSupported(section, index: index) {
                    flag = unsupportedFlag
                }
                let who = record.labels(forCitations: item.citations)
                rows.append(MeetingRecordRow(text: item.text, detail: detail.joined(separator: ". "),
                                             numbers: numbers(item.citations), flag: flag,
                                             speaker: who.isEmpty ? nil : who.joined(separator: " and ")))
            }
            result.append(MeetingRecordBlock(title: title, rows: rows, emptyNote: empty))
        }
        var withdrawn: [MeetingRecordRow] = []
        for entry in extraction.withdrawn {
            withdrawn.append(MeetingRecordRow(text: record.excerpt(entry.line)?.text ?? "",
                                              detail: "Withdrawn or replaced by line \(entry.by)",
                                              numbers: numbers([entry.line]), flag: nil,
                                              speaker: record.label(forLine: entry.line)))
        }
        result.append(MeetingRecordBlock(title: "Withdrawn", rows: withdrawn, emptyNote: "Nothing was withdrawn."))
        return result
    }

    /// One plain sentence for the top of the record, or nil when nothing needs the person's judgement.
    static func note(_ extraction: MeetingExtraction) -> String? {
        var parts: [String] = []
        if !extraction.disputed.isEmpty {
            parts.append("These lines disagree: " + extraction.disputed.map(String.init).joined(separator: ", ") + ".")
        }
        if extraction.needsReview {
            parts.append("Some lines are hedged, disputed or withdrawn. Check each against its number.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// Microphone speech heard while a meeting is live, routed for display and Stop only.
/// Goals, confirmations and deletes are never connected to the agent or to Delete from here.
enum MeetingMicRouting {
    /// The latest sentence of the cumulative microphone text.
    static func latest(_ text: String) -> String? { MeetingEvidence.lines(text).last }

    /// Only the three routes the app displays or acts on by stopping. Everything else is captions only.
    static func route(_ text: String) -> (route: MeetingRoute, sentence: String)? {
        guard let sentence = latest(text) else { return nil }
        let route = MeetingIsolation.route(sentence, meetingLive: true, channel: .microphone)
        switch route {
        case .stop, .liveHelp, .needsOnScreenConfirmation: return (route, sentence)
        case .captionsOnly, .agentGoal, .confirmation, .delete: return nil
        }
    }

    /// What the person sees when a request was heard during a live meeting. Nothing runs.
    static let confirmationNotice = "Heard a request. Nothing runs during a meeting. Stop the meeting first."
}
