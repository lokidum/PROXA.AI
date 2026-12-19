import Foundation

/// A direct answer is always an entire source sentence. Ambiguous assignments and
/// dates stay unresolved, even when a generative model is available.
enum MeetingAnswer {
    private static let uncertain: Set<String> = [
        "no", "not", "never", "neither", "nor", "without", "if", "unless", "whether",
        "maybe", "perhaps", "might", "could", "would", "should", "possibly", "pending",
        "unconfirmed", "proposed", "tentative", "probably", "likely", "unsure", "unknown",
        "wrong", "cancelled", "canceled", "tbc", "tbd", "unassigned", "instead", "was",
        "or", "and", "but", "except", "either", "until", "before", "after", "apparently",
        "then", "reportedly", "provisionally", "together", "t",
        "uncertain", "reassigned", "previously", "formerly", "rather", "tentatively"
    ]
    private static let fillers: Set<String> = [
        "a", "an", "the", "is", "are", "for", "of", "to", "on", "by", "it", "that", "this",
        "they", "we", "you", "our", "their", "when", "who", "will", "due", "deadline", "date",
        "owns", "owner", "responsible", "assigned", "lead", "leads", "handle", "handles"
    ]
    private static let pronouns: Set<String> = [
        "i", "me", "mine", "we", "us", "you", "he", "she", "his", "her", "him", "they",
        "them", "it", "someone", "somebody", "nobody", "anyone", "everyone", "unassigned"
    ]

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func isDirect(_ text: String) -> Bool {
        let words = tokens(text)
        return words.first == "when" || words.first == "who" ||
            (words.first == "what" && (words.contains("deadline") || words.contains("due")))
    }

    static let withdrawalWords: Set<String> = [
        "postponed", "rescheduled", "changed", "moved", "delayed", "reassigned", "withdrawn",
        "cancelled", "canceled", "revoked", "withdrew", "incorrect", "wrong", "retracted", "superseded"
    ]

    static func isWithdrawal(_ terms: [String]) -> Bool {
        !withdrawalWords.isDisjoint(with: terms) || terms.contains("no") && terms.contains("longer")
    }

    static func resolve(_ question: String, facts: [String]) -> String? {
        let words = tokens(question)
        let deadline = words.first == "when" || words.first == "what"
        let topic = words.filter { $0 != "what" && !fillers.contains($0) && !pronouns.contains($0) }
        guard question.count <= 400, !topic.isEmpty, uncertain.isDisjoint(with: words) else { return nil }
        var match: (value: String, sentence: String)?
        var ambiguous = false
        for sentence in facts {
            let raw = tokens(sentence)
            let correction = raw.first == "correction" || raw.first == "actually"
            let terms = correction ? Array(raw.dropFirst()) : raw
            let related = topic.allSatisfy(terms.contains)
            if correction {
                match = nil
                ambiguous = !related
            }
            let withdrawal = isWithdrawal(terms)
            // A short retraction may refer to the previous statement without naming its subject.
            let refersBack = ["it", "that", "this", "those"].contains(terms.first ?? "")
            // A retraction can name only the date or person from a previous answer.
            let retractsValue = withdrawal && match.map { prior in
                let value = tokens(prior.value).filter { $0 != "next" }
                return !value.isEmpty && value.allSatisfy(terms.contains)
            } == true
            if withdrawal && (related || refersBack || retractsValue) {
                ambiguous = true
                continue
            }
            guard related else { continue }
            let relevant = deadline ? terms.contains("due") || terms.contains("deadline") || terms.contains("by")
                : terms.contains { ["owner","own","owns","responsible","will","lead","leads","handle","handles","assigned"].contains($0) }
            guard relevant || correction else { continue }
            let clause = correction ? sentence.drop(while: { $0.isLetter }).drop(while: { ",: ".contains($0) }) : sentence[...]
            guard sentence.count <= 450, uncertain.isDisjoint(with: terms),
                  !clause.contains(where: { ";?!/|,".contains($0) }),
                  !sentence.unicodeScalars.contains(where: { $0.properties.isBidiControl }),
                  let value = deadline ? date(terms, topic: topic) :
                    person(sentence, terms: terms, question: words, topic: topic, correction: correction) else {
                ambiguous = true
                continue
            }
            if let match, match.value != value { ambiguous = true }
            match = (value, sentence)
        }
        return ambiguous ? nil : match?.sentence
    }

    private static func date(_ terms: [String], topic: [String]) -> String? {
        guard let marker = terms.firstIndex(where: { ["deadline", "due", "by"].contains($0) }) else { return nil }
        let subjectWords: ArraySlice<String>
        let dateStart: Int
        if terms[marker] == "deadline", terms.dropFirst(marker + 1).first == "for",
           let verb = terms[(marker + 2)...].firstIndex(of: "is") {
            subjectWords = terms[(marker + 2)..<verb]
            dateStart = verb + 1
        } else {
            subjectWords = terms[..<marker]
            dateStart = marker + 1
        }
        let subject = subjectWords.filter { !["the", "a", "an", "is", "are", "our"].contains($0) }
        guard subject == topic else { return nil }
        let tail = terms[dateStart...].drop { ["is", "on", "by"].contains($0) }
        let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                      "september", "october", "november", "december"]
        guard let first = tail.first, let last = tail.last else { return nil }
        if tail.count == 1 && (weekdays.contains(first) || ["today","tomorrow","tonight"].contains(first)) {
            return first
        }
        guard tail.count == 2 else { return nil }
        if first == "next", weekdays.contains(last) { return "next " + last }
        let day = months.contains(first) ? last : first
        let month = months.contains(first) ? first : last
        guard let index = months.firstIndex(of: month), let n = Int(day),
              (1...[31,29,31,30,31,30,31,31,30,31,30,31][index]).contains(n) else { return nil }
        return day + " " + month
    }

    private static func person(_ sentence: String, terms: [String], question: [String],
                               topic: [String], correction: Bool) -> String? {
        let roles = ["will", "owns", "leads", "handles", "responsible"]
        let original = sentence.split { !$0.isLetter && !$0.isNumber }.dropFirst(correction ? 1 : 0)
        func name(_ parts: ArraySlice<String>) -> String? {
            guard (1...3).contains(parts.count), pronouns.isDisjoint(with: parts),
                  fillers.isDisjoint(with: parts), original.count == terms.count,
                  original.dropFirst(parts.startIndex).prefix(parts.count).allSatisfy({ $0.first?.isUppercase == true }) else { return nil }
            return parts.joined(separator:" ")
        }
        if let owner = terms.firstIndex(of: "owner"), let verb = terms.firstIndex(of: "is"),
           owner < verb, terms[..<owner].allSatisfy({ $0 == "the" }),
           terms[(owner + 1)..<verb].filter({ !["for", "of", "the"].contains($0) }) == topic,
           question.contains("owns") || question.contains("owner") {
            return name(terms[(verb + 1)...])
        }
        guard let verb = terms.firstIndex(where: roles.contains) else { return nil }
        var prefix = terms[..<verb]
        if prefix.first == "owner" { prefix = prefix.dropFirst().drop(while: { $0 == "is" }) }
        if terms[verb] == "responsible", prefix.last == "is" { prefix = prefix.dropLast() }
        let predicate = terms[verb...]
        let leading = question.contains("lead") || question.contains("leads")
        let handling = question.contains("handle") || question.contains("handles")
        if leading {
            guard terms[verb] == "leads" || predicate.starts(with: ["will", "lead"]) else { return nil }
        } else if handling {
            guard terms[verb] == "handles" || predicate.starts(with: ["will", "handle"]) else { return nil }
        } else if question.contains("will") {
            guard let action = question.drop(while: { $0 != "will" }).dropFirst().first,
                  predicate.starts(with: ["will", action]) else { return nil }
        } else {
            guard terms[verb] == "owns" || terms[verb] == "responsible" || terms.first == "owner" else { return nil }
        }
        guard topic.allSatisfy(predicate.contains), predicate.filter({ roles.contains($0) }).count == 1 else { return nil }
        if terms[verb] == "owns" || terms[verb] == "responsible" {
            let subject = predicate.dropFirst().filter { !["the", "a", "an", "for", "our"].contains($0) }
            guard subject == topic else { return nil }
        } else {
            // A matching verb elsewhere in a sentence is not an assignment.
            let object = predicate.dropFirst(terms[verb] == "will" ? 2 : 1)
            let subject = object.prefix { !["on", "by"].contains($0) }
            let remainder = object.dropFirst(subject.count)
            if !remainder.isEmpty {
                guard remainder.count == 2, let day = remainder.last,
                      ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"].contains(day)
                else { return nil }
            }
            let target = topic.dropFirst(question.contains("will") && !leading && !handling ? 1 : 0)
            guard !target.isEmpty, subject.suffix(target.count).elementsEqual(target),
                  !subject.contains(where: { ["to", "for", "from", "with", "about"].contains($0) }) else { return nil }
        }
        return name(prefix)
    }
}
