import Foundation

/// Pure retention state. Audio is discarded once it is transcribed, the transcript is
/// volatile until the person saves, and one phrase starts a two-step delete. Core never writes
/// a file. The app writes only what `persistable` returns, and only in response to a save.
struct MeetingRetention: Equatable, Sendable {
    enum DeleteOutcome: Equatable, Sendable {
        case ignored   // nothing to do with deleting
        case pending   // the phrase was heard; an exact confirmation is now needed
        case deleted
        case cleared   // anything else ended the pending delete
    }

    /// How long a pending delete waits for its confirmation.
    static let deleteWindow: TimeInterval = 15

    private(set) var record: MeetingRecord?
    /// A fixed copy taken at save time. Later lines never join it until the person saves again.
    private(set) var savedCopy: MeetingRecord?
    private(set) var pendingAudio = 0
    /// Who was told about the recording, in the person's own words. Nil if nobody was recorded as told.
    private(set) var informed: String?
    /// True once a line was refused because the record is full. Everything already held is kept.
    private(set) var limitReached = false
    private(set) var deleteRequestedAt: TimeInterval?

    /// There is no option to keep audio. It is dropped after transcription.
    static let retainsAudio = false

    var saved: Bool { savedCopy != nil }
    var deletePending: Bool { deleteRequestedAt != nil }

    mutating func begin(informed: String?) {
        self = MeetingRetention()
        let clean = informed?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.informed = (clean?.isEmpty == false) ? String(clean!.prefix(200)) : nil
    }

    mutating func audioArrived() { pendingAudio += 1 }
    /// The audio for one chunk has been transcribed and its buffer dropped.
    mutating func transcribed() { pendingAudio = max(0, pendingAudio - 1) }

    mutating func append(channel: MeetingChannel, speaker: String?, text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if record == nil {
            record = MeetingRecord(lines: [(channel: channel, speaker: speaker, text: text)])
            return
        }
        if record?.append(channel: channel, speaker: speaker, text: text) == false { limitReached = true }
    }

    /// Replace the summary, keeping the same transcript.
    mutating func adopt(_ extraction: MeetingExtraction) { record?.adopt(extraction) }

    mutating func edit(_ change: (inout MeetingRecord) -> Void) {
        guard var current = record else { return }
        change(&current)
        record = current
    }

    /// Only an explicit save from the person makes the transcript storable. It stores what is held now.
    mutating func save() { if let record { savedCopy = record } }

    /// What the app may write to disk. Nil unless the person saved, and never lines added since.
    var persistable: MeetingRecord? { savedCopy }

    mutating func delete() { self = MeetingRetention() }

    /// One wake-addressed phrase from the microphone asks to delete. App audio never can.
    static func isDeletePhrase(_ text: String, channel: MeetingChannel) -> Bool {
        MeetingIsolation.route(text, meetingLive: false, channel: channel) == .delete
    }

    /// Two steps. The delete phrase starts a request. Only the exact spoken confirmation from the
    /// microphone, within 15 seconds, deletes. Anything else, or waiting too long, clears the request.
    @discardableResult
    mutating func handle(_ text: String, channel: MeetingChannel, meetingLive: Bool = false,
                         at time: TimeInterval) -> DeleteOutcome {
        let route = MeetingIsolation.route(text, meetingLive: meetingLive, channel: channel)
        if let asked = deleteRequestedAt {
            deleteRequestedAt = nil
            let inTime = time >= asked && time - asked <= Self.deleteWindow
            if inTime, route == .confirmation, MeetingIsolation.confirmsDelete(text) {
                delete()
                return .deleted
            }
            if inTime { return .cleared }
            // Too late: treat this line as a fresh one.
        }
        guard route == .delete, record != nil || savedCopy != nil else { return .ignored }
        deleteRequestedAt = time
        return .pending
    }

    /// Markdown for the explicit Export action: summary and transcript as separate sections.
    func markdown() -> String? { record.map { MeetingExport.markdown($0, informed: informed) } }
}

enum MeetingExport {
    /// One line, with every Markdown and HTML control character escaped so spoken text stays inert text.
    static func flat(_ text: String) -> String {
        let one = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var out = ""
        for character in one {
            if "\\`*_[]()<>!#|&".contains(character) { out.append("\\") }
            out.append(character)
        }
        return out
    }

    private static func line(_ item: MeetingItem, supported: Bool, said: [String] = []) -> String {
        var text = "- " + flat(item.text)
        var details: [String] = []
        if let owner = item.owner { details.append("owner: " + flat(owner) + (item.ownerConfirmed ? "" : " (unconfirmed)")) }
        if let deadline = item.deadline { details.append("deadline: " + flat(deadline)) }
        if !said.isEmpty { details.append("said by: " + said.map(flat).joined(separator: " and ")) }
        if !details.isEmpty { text += " (" + details.joined(separator: "; ") + ")" }
        if !item.citations.isEmpty { text += " " + item.citations.map { "[\($0)]" }.joined() }
        if !supported { text += " (unsupported: check against the transcript)" }
        return text
    }

    static func markdown(_ record: MeetingRecord, informed: String?, title: String? = nil) -> String {
        var out = ["# " + (title.map(flat) ?? "Meeting record"), ""]
        if record.labels.labelled {
            let you = flat(record.labels.you), others = flat(record.labels.others)
            out += ["Speakers: " + you + " is the microphone. " + others + " is everyone on the app audio together. People inside " + others + " are not told apart.", ""]
            if record.excerpts.contains(where: { $0.speaker == SpeakerLabels.unsure }) {
                out += ["Unsure marks words heard on both inputs at nearly the same moment, so who said them is not known.", ""]
            }
        }
        if let informed, !flat(informed).isEmpty {
            out.append("Who was told about the recording: " + flat(informed))
        } else {
            out.append("Who was told about the recording: not recorded here")
        }
        out += ["", "## Summary", "", "Editable. Each item cites numbered transcript lines. The transcript below is unchanged by edits.", ""]
        let titles: [(MeetingSection, String)] = [(.decisions, "Decisions"), (.actions, "Actions"), (.openQuestions, "Open questions"), (.needsReview, "Needs review")]
        for (section, title) in titles {
            out += ["### " + title, ""]
            let items = record.summary[section]
            if items.isEmpty { out.append("None.") }
            for (index, item) in items.enumerated() {
                out.append(line(item, supported: record.isSupported(section, index: index), said: record.labels(forCitations: item.citations)))
            }
            out.append("")
        }
        out += ["## Transcript", "", "Verbatim, as recognised on this Mac.", ""]
        for excerpt in record.excerpts {
            let doubt = excerpt.speaker == SpeakerLabels.unsure
            let who = doubt ? "Both inputs" : (excerpt.channel == .microphone ? "Microphone" : "App audio")
            let name = doubt ? "" : (excerpt.speaker.map { ", " + flat($0) } ?? "")
            let label = record.label(forLine: excerpt.number).map { flat($0) + ": " } ?? ""
            out.append("\(excerpt.number). [\(who)\(name)] " + label + flat(excerpt.text))
        }
        return out.joined(separator: "\n") + "\n"
    }
}

/// Show corrected spellings in captions. The stored excerpt is never changed.
enum MeetingVocabulary {
    private static func numbers(_ text: String) -> [String] {
        var runs: [String] = []
        var current = ""
        for character in text {
            if character.isNumber { current.append(character) }
            else if !current.isEmpty { runs.append(current); current = "" }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    /// The numbers must be exactly those of the raw words: none changed, none added, none lost.
    static func display(_ raw: String, with vocabulary: Vocabulary) -> String {
        guard let shown = vocabulary.applying(to: raw, limit: 10_000), shown != raw else { return raw }
        return numbers(shown) == numbers(raw) ? shown : raw
    }

    static func display(_ excerpt: MeetingExcerpt, with vocabulary: Vocabulary) -> String {
        display(excerpt.text, with: vocabulary)
    }
}

/// A follow-up request, kept in two parts that are never joined into one string.
/// `task` is the person's own request, from their speech or a button they clicked. It is the only
/// text a plan may be grounded against. `content` is meeting material, which is other people's words.
/// See docs/Meetings.md for what the future executor hook must do with it.
struct MeetingFollowUp: Equatable, Sendable {
    enum Kind: Sendable { case email, reminders }

    let task: String
    let content: [String]
    /// Always true. A follow-up only ever produces a draft or a review.
    let draftOnly: Bool
    /// Indexes of chosen actions that were left out because they were unsupported, out of range or unsafe.
    let rejected: [Int]

    static let maxItems = 10
    static let maxItemLength = 300

    static func task(_ kind: Kind) -> String {
        switch kind {
        case .email: return "draft a follow-up email"
        case .reminders: return "add these actions to Reminders"
        }
    }

    private static let angles: Set<Character> = [
        "<", ">", "\u{FF1C}", "\u{FF1E}", "\u{2039}", "\u{203A}", "\u{27E8}", "\u{27E9}", "\u{3008}", "\u{3009}",
        "\u{276E}", "\u{276F}", "\u{00AB}", "\u{00BB}", "\u{2329}", "\u{232A}", "\u{29FC}", "\u{29FD}",
        "\u{FE64}", "\u{FE65}", "\u{1438}", "\u{1433}", "\u{2770}", "\u{2771}"
    ]

    /// Reject, never strip, an item that could pose as a marker or tag.
    static func isSafe(_ text: String) -> Bool {
        let lower = text.lowercased()
        guard !text.contains(where: { angles.contains($0) }), !lower.contains("meeting content"),
              !lower.contains("end meeting"), !lower.contains("review only") else { return false }
        return text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil &&
            !text.unicodeScalars.contains { $0.properties.isBidiControl || $0.properties.isDefaultIgnorableCodePoint }
    }

    /// Chosen actions only, by index into the summary. Unsupported, unsafe or out of range items
    /// are left out and listed in `rejected`, never repaired. Nil if nothing is left.
    static func request(_ kind: Kind, record: MeetingRecord, actionIndexes: [Int]) -> MeetingFollowUp? {
        var seen = Set<Int>()
        var content: [String] = []
        var rejected: [Int] = []
        for index in actionIndexes where seen.insert(index).inserted {
            guard record.isSupported(.actions, index: index) else { rejected.append(index); continue }
            let item = record.summary.actions[index]
            var parts = [item.text]
            if let owner = item.owner { parts.append("owner: " + owner + (item.ownerConfirmed ? "" : " (unconfirmed)")) }
            if let deadline = item.deadline { parts.append("deadline: " + deadline) }
            let line = parts.joined(separator: " | ")
            guard isSafe(line), line.count <= maxItemLength, content.count < maxItems else { rejected.append(index); continue }
            content.append(line)
        }
        guard !content.isEmpty else { return nil }
        return MeetingFollowUp(task: task(kind), content: content, draftOnly: true, rejected: rejected)
    }
}
