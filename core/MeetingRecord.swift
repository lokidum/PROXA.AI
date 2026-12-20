import Foundation

/// Which input heard the words. App audio is other people. It is never the person at the Mac.
enum MeetingChannel: String, CaseIterable, Sendable { case microphone, appAudio }

/// One numbered line of the transcript. The text is exactly what the recogniser produced.
struct MeetingExcerpt: Equatable, Sendable {
    let number: Int
    let channel: MeetingChannel
    let speaker: String?
    let text: String
}

/// A summary line. Every item must cite the numbered excerpts that support it.
struct MeetingItem: Equatable, Sendable {
    var text: String
    var owner: String?
    var deadline: String?
    var citations: [Int]
    init(text: String, owner: String? = nil, deadline: String? = nil, citations: [Int]) {
        self.text = text
        self.owner = owner
        self.deadline = deadline
        self.citations = citations
    }
}

enum MeetingSection: String, CaseIterable, Sendable { case decisions, actions, openQuestions }

struct MeetingSummary: Equatable, Sendable {
    var decisions: [MeetingItem] = []
    var actions: [MeetingItem] = []
    var openQuestions: [MeetingItem] = []

    subscript(section: MeetingSection) -> [MeetingItem] {
        get {
            switch section {
            case .decisions: return decisions
            case .actions: return actions
            case .openQuestions: return openQuestions
            }
        }
        set {
            switch section {
            case .decisions: decisions = newValue
            case .actions: actions = newValue
            case .openQuestions: openQuestions = newValue
            }
        }
    }

    var isEmpty: Bool { decisions.isEmpty && actions.isEmpty && openQuestions.isEmpty }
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
}

enum MeetingExtractor {
    private static let questionWords: Set<String> = ["who","what","when","where","why","which","how","whose"]
    private static let auxiliaries: Set<String> = ["can","could","do","does","did","is","are","should","would","will","shall"]
    private static let notNames: Set<String> = [
        "the","a","an","we","i","you","he","she","they","it","this","that","there","these","those","who",
        "someone","somebody","anyone","everyone","nobody","one","also","then","so","and","but","proxa","owner"
    ]
    private static let weekdays: Set<String> = ["monday","tuesday","wednesday","thursday","friday","saturday","sunday"]
    private static let relativeDays: Set<String> = ["today","tomorrow","tonight"]

    static func extract(_ excerpts: [MeetingExcerpt]) -> MeetingExtraction {
        var result = MeetingExtraction()
        let review = MeetingReview(excerpts.map(\.text))

        func item(_ line: MeetingBrief.Evidence, allowLooseDate: Bool) -> MeetingItem {
            let text = stripLead(line.sentence)
            return MeetingItem(text: text, owner: owner(in: text),
                               deadline: deadline(in: text, loose: allowLooseDate), citations: [line.number])
        }
        result.summary.decisions = review.allDecisions.map { item($0, allowLooseDate: false) }
        result.summary.actions = review.allActions.map { item($0, allowLooseDate: true) }

        let statements = excerpts.filter { !isQuestion($0.text) }.map(\.text)
        for excerpt in excerpts where isQuestion(excerpt.text) {
            if MeetingAnswer.isDirect(excerpt.text), MeetingAnswer.resolve(excerpt.text, facts: statements) != nil { continue }
            result.summary.openQuestions.append(MeetingItem(text: excerpt.text, citations: [excerpt.number]))
        }
        result.corrections = excerpts.filter { isCorrection($0.text) }.map(\.number)
        result.disputed = review.disputed.map(\.number)
        result.needsReview = review.needsReview
        return result
    }

    static func isQuestion(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = trimmed.lowercased().split { !$0.isLetter && $0 != "’" && $0 != "'" }.first.map(String.init) ?? ""
        if questionWords.contains(first) { return true }
        return trimmed.hasSuffix("?") && auxiliaries.contains(first)
    }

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

    /// A name copied from the sentence: an explicit "Owner is Mia", or capitalised words before
    /// "will", "owns", "leads" or "handles". Pronouns and groups stay unassigned.
    static func owner(in text: String) -> String? {
        if let named = MeetingBrief.owner(text) { return named }
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let verbs: Set<String> = ["will", "owns", "leads", "handles"]
        guard let verb = parts.firstIndex(where: { verbs.contains($0.lowercased()) }), (1...3).contains(verb) else { return nil }
        let name = parts[..<verb]
        guard name.allSatisfy({ part in
            let bare = part.trimmingCharacters(in: .punctuationCharacters)
            return bare.first?.isUppercase == true && !notNames.contains(bare.lowercased()) &&
                bare.allSatisfy { $0.isLetter || "’'-".contains($0) }
        }) else { return nil }
        return name.joined(separator: " ")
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
