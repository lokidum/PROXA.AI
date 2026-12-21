import Foundation

/// Which input heard the words. App audio is other people. It is never the person at the Mac.
enum MeetingChannel: String, CaseIterable, Sendable, Codable { case microphone, appAudio }

/// One numbered line of the transcript. The text is exactly what the recogniser produced.
struct MeetingExcerpt: Equatable, Sendable, Codable {
    let number: Int
    let channel: MeetingChannel
    let speaker: String?
    let text: String
}

/// A summary line. Every item must cite the numbered excerpts that support it.
struct MeetingItem: Equatable, Sendable, Codable {
    var text: String
    var owner: String?
    /// False when the name is a single word that is not a known speaker or attendee.
    /// It might be a place or a topic, so the person should confirm it.
    var ownerConfirmed: Bool
    var deadline: String?
    var citations: [Int]
    init(text: String, owner: String? = nil, ownerConfirmed: Bool = true, deadline: String? = nil, citations: [Int]) {
        self.text = text
        self.owner = owner
        self.ownerConfirmed = ownerConfirmed
        self.deadline = deadline
        self.citations = citations
    }
}

enum MeetingSection: String, CaseIterable, Sendable, Codable { case decisions, actions, openQuestions, needsReview }

struct MeetingSummary: Equatable, Sendable, Codable {
    var decisions: [MeetingItem] = []
    var actions: [MeetingItem] = []
    var openQuestions: [MeetingItem] = []
    /// Hypothetical, hedged or second-hand lines. Never listed as decisions or actions.
    var needsReview: [MeetingItem] = []

    subscript(section: MeetingSection) -> [MeetingItem] {
        get {
            switch section {
            case .decisions: return decisions
            case .actions: return actions
            case .openQuestions: return openQuestions
            case .needsReview: return needsReview
            }
        }
        set {
            switch section {
            case .decisions: decisions = newValue
            case .actions: actions = newValue
            case .openQuestions: openQuestions = newValue
            case .needsReview: needsReview = newValue
            }
        }
    }

    var isEmpty: Bool { decisions.isEmpty && actions.isEmpty && openQuestions.isEmpty && needsReview.isEmpty }
}

/// The transcript is fixed once built. Only the summary can change, and it
/// never alters the transcript. Held in memory only. Core never writes a file.
struct MeetingRecord: Equatable, Sendable {
    enum Issue: Equatable, Sendable {
        /// The item cites nothing, so nothing supports it.
        case unsupported(MeetingSection, index: Int)
        /// The item cites an excerpt number that does not exist.
        case missingExcerpt(MeetingSection, index: Int, number: Int)
    }

    static let maxExcerpts = 2_000

    private(set) var excerpts: [MeetingExcerpt]
    private(set) var summary = MeetingSummary()
    /// Names for the two sides. Held with this meeting only. Unlabelled unless app audio was captured too.
    var labels = SpeakerLabels()
    /// Turns from the capture timings. Empty when none were kept, and then the display groups by side.
    private(set) var turns: [SpeakerTurn] = []

    /// Numbers run from 1 in the order given. Empty or oversize input gives nil.
    init?(lines: [(channel: MeetingChannel, speaker: String?, text: String)]) {
        guard lines.count <= Self.maxExcerpts else { return nil }
        var built: [MeetingExcerpt] = []
        for (offset, line) in lines.enumerated() {
            guard !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            built.append(MeetingExcerpt(number: offset + 1, channel: line.channel,
                                        speaker: line.speaker, text: line.text))
        }
        excerpts = built
    }

    /// Add one line to the end. Existing excerpts, numbers and the summary are untouched.
    /// Returns false at the limit, and nothing is lost.
    @discardableResult
    mutating func append(channel: MeetingChannel, speaker: String?, text: String) -> Bool {
        guard excerpts.count < Self.maxExcerpts,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        excerpts.append(MeetingExcerpt(number: excerpts.count + 1, channel: channel, speaker: speaker, text: text))
        return true
    }

    /// Keep turns only when every line they name is a real excerpt, each line is used once and sits on the
    /// turn's own channel. Anything else is refused and the display falls back to grouping by side.
    @discardableResult
    mutating func setTurns(_ found: [SpeakerTurn]) -> Bool {
        var seen = Set<Int>()
        for turn in found {
            guard !turn.lineIDs.isEmpty else { return false }
            for number in turn.lineIDs {
                guard let line = excerpt(number), line.channel == turn.speaker, seen.insert(number).inserted else { return false }
            }
        }
        turns = found
        return true
    }

    /// The label of one numbered line, or nil when the meeting is one unlabelled stream. A line heard on both
    /// inputs at nearly the same moment is "Unsure", never You.
    func label(forLine number: Int) -> String? {
        guard let line = excerpt(number), labels.labelled else { return nil }
        return line.speaker == SpeakerLabels.unsure ? SpeakerLabels.unsure : labels.name(for: line.channel)
    }

    /// The labels behind a list of citations, each once, in citation order. Empty when unlabelled.
    func labels(forCitations numbers: [Int]) -> [String] {
        var found: [String] = []
        for number in numbers {
            if let name = label(forLine: number), !found.contains(name) { found.append(name) }
        }
        return found
    }

    /// Split one caption into sentence excerpts that share a channel and speaker.
    static func lines(_ text: String, channel: MeetingChannel,
                      speaker: String? = nil) -> [(channel: MeetingChannel, speaker: String?, text: String)] {
        MeetingEvidence.lines(text).map { (channel, speaker, $0) }
    }

    func excerpt(_ number: Int) -> MeetingExcerpt? {
        excerpts.indices.contains(number - 1) ? excerpts[number - 1] : nil
    }

    // MARK: Validation

    func issues() -> [Issue] {
        var found: [Issue] = []
        for section in MeetingSection.allCases {
            for (index, item) in summary[section].enumerated() {
                if item.citations.isEmpty { found.append(.unsupported(section, index: index)); continue }
                for number in item.citations where excerpt(number) == nil {
                    found.append(.missingExcerpt(section, index: index, number: number))
                }
            }
        }
        return found
    }

    func isSupported(_ section: MeetingSection, index: Int) -> Bool {
        guard summary[section].indices.contains(index) else { return false }
        let item = summary[section][index]
        return !item.citations.isEmpty && item.citations.allSatisfy { excerpt($0) != nil }
    }

    // MARK: Editing. The transcript is never touched.

    mutating func adopt(_ extraction: MeetingExtraction) { summary = extraction.summary }

    mutating func add(_ item: MeetingItem, to section: MeetingSection) { summary[section].append(Self.tidy(item)) }

    @discardableResult
    mutating func replace(_ section: MeetingSection, index: Int, with item: MeetingItem) -> Bool {
        guard summary[section].indices.contains(index) else { return false }
        summary[section][index] = Self.tidy(item)
        return true
    }

    @discardableResult
    mutating func remove(_ section: MeetingSection, index: Int) -> Bool {
        guard summary[section].indices.contains(index) else { return false }
        summary[section].remove(at: index)
        return true
    }

    private static func tidy(_ item: MeetingItem) -> MeetingItem {
        var copy = item
        copy.citations = Array(Set(item.citations)).sorted()
        return copy
    }
}

/// The result of a deterministic pass. It needs no model and invents nothing:
/// every word of an item, owner and deadline is a substring of a cited excerpt.
struct MeetingExtraction: Equatable, Sendable {
    var summary = MeetingSummary()
    /// Excerpts that correct or withdraw something earlier.
    var corrections: [Int] = []
    /// Excerpts whose facts disagree and need the person's judgement.
    var disputed: [Int] = []
    var needsReview: Bool = false
    /// Earlier lines that a later line withdrew or replaced.
    var withdrawn: [Withdrawal] = []

    struct Withdrawal: Equatable, Sendable {
        let line: Int
        let by: Int
    }
}

enum MeetingExtractor {
    private static let questionWords: Set<String> = ["who","what","when","where","why","which","how","whose"]
    private static let auxiliaries: Set<String> = ["can","could","do","does","did","is","are","should","would","will","shall"]
    private static let notNames: Set<String> = [
        "the","a","an","we","i","you","he","she","they","it","this","that","there","these","those","who",
        "someone","somebody","anyone","everyone","nobody","one","also","then","so","and","but","proxa","owner",
        "imagine","suppose","assume","maybe","perhaps","if","when","because","since","while","apparently","hopefully",
        "ok","okay","well","yes","no","sure","now","actually","honestly","basically","correction","let","lets","what","how"
    ]
    private static let calendarWords: Set<String> = [
        "monday","tuesday","wednesday","thursday","friday","saturday","sunday","today","tomorrow","tonight","next","this","last",
        "january","february","march","april","may","june","july","august","september","october","november","december"
    ]
    private static let weekdays: Set<String> = ["monday","tuesday","wednesday","thursday","friday","saturday","sunday"]
    private static let relativeDays: Set<String> = ["today","tomorrow","tonight"]

    /// `known` adds attendee names to the speaker labels already in the excerpts.
    static func extract(_ excerpts: [MeetingExcerpt], known: Set<String> = []) -> MeetingExtraction {
        var result = MeetingExtraction()
        // Numbers come from the excerpts, so a slice of a longer meeting still cites correctly.
        let review = MeetingReview(excerpts.map(\.text), numbers: excerpts.map(\.number))
        let names = Set(known.map { $0.lowercased() } + excerpts.compactMap { $0.speaker?.lowercased() })

        func item(_ line: MeetingBrief.Evidence, allowLooseDate: Bool) -> MeetingItem {
            let text = stripLead(line.sentence)
            let found = owner(in: text, known: names)
            let cited = ([line.number] + (review.replaced[line.number] ?? [])).sorted()
            return MeetingItem(text: text, owner: found?.name, ownerConfirmed: found?.confirmed ?? true,
                               deadline: deadline(in: text, loose: allowLooseDate), citations: cited)
        }
        result.summary.decisions = review.allDecisions.map { item($0, allowLooseDate: false) }
        result.summary.actions = review.allActions.map { item($0, allowLooseDate: true) }
        result.summary.needsReview = review.hedged.map { MeetingItem(text: $0.sentence, citations: [$0.number]) }

        let statements = excerpts.filter { !isQuestion($0.text) }.map(\.text)
        for excerpt in excerpts where isQuestion(excerpt.text) {
            if MeetingAnswer.isDirect(excerpt.text), MeetingAnswer.resolve(excerpt.text, facts: statements) != nil { continue }
            result.summary.openQuestions.append(MeetingItem(text: excerpt.text, citations: [excerpt.number]))
        }
        result.corrections = excerpts.filter { isCorrection($0.text) }.map(\.number)
        result.disputed = review.disputed.map(\.number)
        result.withdrawn = review.withdrawn.map { .init(line: $0.line.number, by: $0.by.number) }
        result.needsReview = review.needsReview || !review.hedged.isEmpty
        return result
    }

    static func isQuestion(_ text: String) -> Bool { MeetingReview.isQuestion(text) }

    static func isCorrection(_ text: String) -> Bool {
        let terms = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return terms.first == "correction" || terms.first == "actually" || MeetingAnswer.isWithdrawal(terms)
    }

    /// Drop only a leading "Correction," or "Actually,". The rest stays exactly as spoken.
    static func stripLead(_ sentence: String) -> String {
        for lead in ["correction", "actually"] {
            guard sentence.lowercased().hasPrefix(lead) else { continue }
            let rest = sentence.dropFirst(lead.count)
            guard let first = rest.first, first == "," || first == ":" || first == " " else { continue }
            let tail = rest.drop { $0 == "," || $0 == ":" || $0 == " " }
            if !tail.isEmpty { return String(tail) }
        }
        return sentence
    }

    /// A name copied from the sentence: an explicit "Owner is Mia", or capitalised words that start the
    /// sentence and come before "will", "owns", "leads" or "handles". Weekdays, months, relative days,
    /// pronouns, groups and lead-in words are never names. A single word that is not a known speaker or
    /// attendee could be a place or a topic, so it is returned unconfirmed.
    static func owner(in text: String, known: Set<String> = []) -> (name: String, confirmed: Bool)? {
        if let named = MeetingBrief.owner(text) { return (named, true) }
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let verbs: Set<String> = ["will", "owns", "leads", "handles"]
        guard let verb = parts.firstIndex(where: { verbs.contains($0.lowercased()) }), (1...3).contains(verb) else { return nil }
        let name = parts[..<verb]
        guard name.allSatisfy({ part in
            let bare = part.trimmingCharacters(in: .punctuationCharacters).lowercased()
            return part.trimmingCharacters(in: .punctuationCharacters).first?.isUppercase == true &&
                !notNames.contains(bare) && !calendarWords.contains(bare) &&
                bare.allSatisfy { $0.isLetter || "’'-".contains($0) }
        }) else { return nil }
        let joined = name.joined(separator: " ")
        let confirmed = name.count > 1 || known.contains(joined.lowercased())
        return (joined, confirmed)
    }

    /// The date wording exactly as spoken. Nothing is converted or resolved to a calendar date.
    static func deadline(in text: String, loose: Bool) -> String? {
        if let found = MeetingBrief.deadline(text) { return trimEnd(found) }
        guard loose else { return nil }
        let parts = text.split(separator: " ").map(String.init)
        for index in parts.indices {
            let word = parts[index].lowercased().trimmingCharacters(in: .punctuationCharacters)
            let before = index > 0 ? parts[index - 1].lowercased().trimmingCharacters(in: .punctuationCharacters) : ""
            if relativeDays.contains(word) { return trimEnd(parts[index]) }
            if weekdays.contains(word) && ["on", "next", "this"].contains(before) {
                let lead = before == "on" ? "" : parts[index - 1] + " "
                return trimEnd(lead + parts[index])
            }
        }
        return nil
    }

    private static func trimEnd(_ value: String) -> String {
        var text = value
        while let last = text.last, ".,;:!".contains(last) { text.removeLast() }
        return text
    }
}
