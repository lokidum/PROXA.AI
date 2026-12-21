import Foundation

/// Review the complete caption history before selecting the most recent rows.
/// References always point into the original transcript, including after a correction.
struct MeetingReview {
    typealias Evidence = MeetingBrief.Evidence
    private static let questions: Set<String> = [
        "who","what","when","where","why","which","how","whose","can","could","would","should",
        "will","do","does","did","has","have","had","is","are","was","were","may","must"
    ]
    private static let uncertain: Set<String> = [
        "no","not","never","neither","nor","without","if","unless","whether","maybe","perhaps",
        "might","could","would","should","possibly","pending","unconfirmed","proposed","tentative",
        "probably","likely","unsure","unknown","tbc","tbd","unassigned","or"
    ]
    private static let decisions: Set<String> = ["agreed","decided","approved","deferred"]
    private static let actions: Set<String> = ["will","must","need","needs","due","deadline","owns","responsible","ll"]
    private static let ignored: Set<String> = [
        "we","i","they","you","he","she","a","an","the","it","this","that","those","has","have","had",
        "been","is","was","are","were","be","to","for","of","on","by","our","no","not","longer","actually",
        "correction","approval","decision","date","deadline","owner","due","now","will","must","needs","need"
    ]

    private static let dates: Set<String> = [
        "monday","tuesday","wednesday","thursday","friday","saturday","sunday","today","tomorrow","tonight","next"
    ]

    /// One question test for review, records and live help: a question mark, or a question word first.
    static func isQuestion(_ sentence: String) -> Bool {
        let key = sentence.lowercased().replacingOccurrences(of: "’", with: "'")
        if key.contains("?") { return true }
        let terms = key.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return startsWithQuestion(terms)
    }

    private static func startsWithQuestion(_ terms: [String]) -> Bool {
        guard let first = terms.first, questions.contains(first) else { return false }
        let nameWithVerb = ["may","will"].contains(first) && terms.count > 1 &&
            ["will","must","needs","agreed","approved","decided"].contains(terms[1])
        return !nameWithVerb
    }

    // Lines that talk about something other than a current commitment. They are listed for review.
    private static let hypothetical: Set<String> = [
        "suppose","supposing","imagine","imagining","pretend","assume","assuming","hypothetically"
    ]
    private static let reported: Set<String> = [
        "said","says","told","mentioned","claimed","claims","reckons","reckoned","thinks","thought","heard","reported","apparently"
    ]
    private static let soft: Set<String> = [
        "if","unless","whether","would","could","might","maybe","perhaps","possibly","probably","likely"
    ]
    private static let negations: Set<String> = ["no","not","never","neither","nor","without"]

    private static func isHypothetical(_ key: String, _ terms: [String]) -> Bool {
        if !hypothetical.isDisjoint(with: terms) || !reported.isDisjoint(with: terms) { return true }
        if key.contains("let's say") || key.contains("let us say") || key.contains("lets say") { return true }
        for (a, b) in zip(terms, terms.dropFirst()) where a == "last" && ["year","week","month","quarter"].contains(b) { return true }
        return false
    }

    /// "Correction, not Mia, Sam will send it": the part after the negated name is the replacement.
    private static func replacementAfterNot(_ sentence: String) -> String? {
        let pattern = "^\\s*(?:correction|actually)[,:]?\\s+not\\s+[^,.]+,\\s*(.+)$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
              let range = Range(match.range(at: 1), in: sentence) else { return nil }
        return String(sentence[range])
    }

    struct Withdrawal {
        let line: Evidence   // the line that was withdrawn
        let by: Evidence     // the line that withdrew it
    }

    private struct Fact {
        let line: Evidence
        let words: Set<String>
        let normalised: String
        let decision: Bool
        let key: String
        let value: String
        var conflicted = false

        init(_ line: Evidence, terms: [String], decision: Bool) {
            self.line = line
            self.words = Set(terms)
            self.normalised = line.sentence.lowercased()
            self.decision = decision
            var subject = terms[...]
            var field = ""
            var value = ""
            if let marker = terms.firstIndex(where: { ["approved","deferred"].contains($0) }) {
                field = "decision"
                subject = terms[(marker+1)...]
                value = terms[marker]
            } else if let marker = terms.firstIndex(where: { ["by","due","deadline"].contains($0) }) {
                field = "date"
                if terms[marker] == "deadline", terms.dropFirst(marker + 1).first == "for",
                   let verb = terms[(marker+2)...].firstIndex(of:"is") {
                    subject = terms[(marker+2)..<verb]
                    value = terms[(verb+1)...].drop { ["on","by"].contains($0) }.joined(separator:" ")
                } else {
                    subject = terms[..<marker]
                    value = terms[(marker+1)...].drop { ["on","by","is"].contains($0) }.joined(separator:" ")
                }
            } else if let marker = terms.firstIndex(where: { ["owns","responsible"].contains($0) }) {
                field = "owner"
                subject = terms[(marker+1)...]
                value = terms[..<marker].filter { $0 != "is" }.joined(separator:" ")
            } else if let marker = terms.firstIndex(of:"owner"), let verb = terms.firstIndex(of:"is") {
                field = "owner"
                subject = terms[..<max(verb,marker)]
                value = terms[(verb+1)...].joined(separator:" ")
            }
            let topic = subject.filter { !MeetingReview.ignored.contains($0) }.joined(separator:" ")
            self.key = field.isEmpty ? "" : field + ":" + topic
            self.value = value
        }
    }

    private var active: [Fact] = []
    private var explicitQuestion: Evidence?
    private var inferredQuestion: Evidence?
    private var revision: Evidence?
    private var quoteRevision = false
    private var statements: [Evidence] = []
    /// Lines removed from the current picture, with the line that removed each.
    private(set) var withdrawn: [Withdrawal] = []
    /// Possible decisions and actions that are hypothetical, hedged or second hand. Never treated as current.
    private(set) var hedged: [Evidence] = []
    /// For a line that replaces earlier facts: the numbers of the lines it replaced.
    private(set) var replaced: [Int: [Int]] = [:]
    var question: Evidence? { explicitQuestion ?? inferredQuestion }
    var actions: [Evidence] { recent(decisions:false) }
    var decisions: [Evidence] { recent(decisions:true) }

    private func recent(decisions: Bool) -> [Evidence] {
        active.reversed().filter { !$0.conflicted && $0.decision == decisions }.prefix(2).map(\.line)
    }

    /// Every current, undisputed line in order, for structured review. The notes keep the two-line limit above.
    var allActions: [Evidence] { active.filter { !$0.conflicted && !$0.decision }.map(\.line) }
    var allDecisions: [Evidence] { active.filter { !$0.conflicted && $0.decision }.map(\.line) }
    var disputed: [Evidence] { active.filter(\.conflicted).map(\.line) }

    var needsReview: Bool { revision != nil || active.contains(where: \.conflicted) }

    func reviewCues(email: Bool) -> [String] {
        var cues: [String] = []
        if let revision {
            cues.append(quoteRevision && !email ? revision.excerpt : "Check the change in " + revision.reference)
        }
        let disputed = active.filter(\.conflicted).map { $0.line.reference }
        if !disputed.isEmpty { cues.append("Confirm conflicting details in " + disputed.prefix(6).joined(separator:" ")) }
        return cues
    }

    func answer(to question: Evidence) -> Evidence? {
        guard MeetingAnswer.isDirect(question.sentence),
              let quote = MeetingAnswer.resolve(question.sentence, facts:statements.map(\.sentence)),
              let source = statements.last(where: { $0.sentence == quote }),
              active.contains(where: { !$0.conflicted && $0.line.number == source.number }) else { return nil }
        return source
    }

    init(_ sentences: [String], numbers: [Int]? = nil) {
        for (index, original) in sentences.enumerated() {
            let number = numbers.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? index + 1
            let replacement = Self.replacementAfterNot(original)
            let line = Evidence(sentence: replacement ?? original, number: number)
            let sentence = line.sentence
            let key = sentence.lowercased().replacingOccurrences(of:"’",with:"'")
            let terms = key.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            guard let first = terms.first else { continue }
            if key.contains("?") { explicitQuestion = line; continue }
            if Self.startsWithQuestion(terms) { inferredQuestion = line; continue }
            statements.append(line)
            let words = Set(terms)
            let decision = !Self.decisions.isDisjoint(with:words)
            let action = !Self.actions.isDisjoint(with:words) || words.contains("owner")
            let correction = replacement != nil || first == "correction" || first == "actually"
            if (decision || action) && !correction && Self.isHypothetical(key, terms) {
                hedged.append(line)
                continue
            }
            let negative = key.contains("n't") || !Self.uncertain.isDisjoint(with:words)
            if (decision || action) && !correction && negative && !Self.soft.isDisjoint(with: words) &&
                Self.negations.isDisjoint(with: words) && !key.contains("n't") {
                hedged.append(line)
            }
            let isWithdrawn = MeetingAnswer.isWithdrawal(terms)
            var fact = Fact(line, terms:terms, decision:decision)
            if correction || isWithdrawn || (negative && (decision || action)) {
                // A replacement date can already belong to another project.
                // Prefer a named subject, falling back to a date for value-only withdrawals.
                let targets = words.subtracting(Self.ignored).subtracting(Self.decisions)
                    .subtracting(MeetingAnswer.withdrawalWords).subtracting(Self.uncertain)
                let subject = targets.subtracting(Self.dates)
                let scope = subject.isEmpty ? targets : subject
                // An actor or verb can appear in several tasks. Prefer the most
                // specific overlap, retaining ties for ambiguous withdrawals.
                let strongest = active.lazy.map { $0.words.intersection(scope).count }.max() ?? 0
                let correctedKey = correction && !negative && !isWithdrawn && !fact.key.isEmpty ? fact.key : nil
                let keyedHit = correctedKey.map { key in
                    active.contains { key.hasSuffix(":") ? $0.key.hasPrefix(key) : $0.key == key }
                } ?? false
                func matches(_ fact: Fact) -> Bool {
                    if let correctedKey, keyedHit {
                        // A replacement with only “it” cannot identify which date changed.
                        return correctedKey.hasSuffix(":") ? fact.key.hasPrefix(correctedKey) : fact.key == correctedKey
                    }
                    if strongest > 0 { return fact.words.intersection(scope).count == strongest }
                    if words.contains("owner") { return fact.key.hasPrefix("owner:") }
                    if words.contains("approval") || words.contains("decision") || decision { return fact.decision }
                    if words.contains("date") || words.contains("deadline") { return fact.key.hasPrefix("date:") }
                    // Nothing overlaps. A plain correction is ambiguous and withdraws what it cannot place.
                    // A negation or withdrawal that matches nothing removes nothing.
                    return correction && !negative
                }
                let gone = active.filter(matches)
                active.removeAll(where: matches)
                for old in gone { withdrawn.append(Withdrawal(line: old.line, by: line)) }
                revision = line
                quoteRevision = negative && !isWithdrawn
                guard correction && !negative && !isWithdrawn else { continue }
                replaced[number] = gone.map(\.line.number)
                if fact.key == "date:" { continue }
            }
            guard !negative, decision || action else { continue }
            active.removeAll { $0.normalised == fact.normalised && !$0.conflicted }
            if !fact.key.isEmpty {
                for index in active.indices where active[index].key == fact.key &&
                    (active[index].conflicted || active[index].value != fact.value) {
                    active[index].conflicted = true
                    fact.conflicted = true
                }
            }
            active.append(fact)
        }
    }
}
