import Foundation

/// Adapted from Meetily's standard_meeting.json (Zackriya Solutions, MIT).
/// References use the current caption sentence number. The recogniser supplies
/// revisions, not stable speaker identities or per-sentence timestamps.
enum MeetingBrief {
    struct Evidence {
        let sentence: String
        let number: Int
        var reference: String { "[\(number)]" }
        var excerpt: String { sentence + " " + reference }
    }

    // Only expose an explicit assignment label. A person's name in a sentence
    // or a personal pronoun is insufficient evidence of ownership.
    static func owner(_ text: String) -> String? {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count > 1, ["owner:", "owner"].contains(parts[0].lowercased()) else { return nil }
        let start = parts[0].lowercased() == "owner:" ? 1 : 2
        guard start == 1 || parts[1].lowercased() == "is", parts.count > start else { return nil }
        let value = parts[start...].prefix { !["will","must","due","by","needs"].contains($0.lowercased()) }
        guard (1...3).contains(value.count) else { return nil }
        let name = value.joined(separator:" ").trimmingCharacters(in: .punctuationCharacters)
        guard !["tbd","tbc","unassigned","unknown","pending","me","you","us","them","undecided"].contains(name.lowercased()),
              name.split(separator:" ").allSatisfy({ $0.first?.isUppercase == true }),
              name.allSatisfy({ $0.isLetter || " ’'-".contains($0) }), !name.isEmpty else { return nil }
        return name
    }

    static func suggestedReply(to question: String) -> String {
        let words = question.lowercased().split { !$0.isLetter }
        switch words.first {
        case "who": return "Could we confirm who will take responsibility for that?"
        case "when": return "Could we check the deadline before we commit to a date?"
        case "how" where words.dropFirst().first == "much":
            return "Which figures should we include in the estimate?"
        case "which": return "What criteria should we use to choose between the options?"
        default: return "Let me check that before I give you an answer."
        }
    }

    static func deadline(_ text: String) -> String? {
        let parts = text.split(separator:" ")
        let dates = Set(["monday","tuesday","wednesday","thursday","friday","saturday","sunday",
                         "today","tomorrow","tonight","january","february","march","april","may",
                         "june","july","august","september","october","november","december"])
        for i in parts.indices {
            let marker = parts[i].lowercased().trimmingCharacters(in:.punctuationCharacters)
            guard ["by","due","deadline"].contains(marker) else { continue }
            let tail = parts[(i+1)...].drop(while: { ["is","on","by"].contains($0.lowercased()) })
            guard let start = tail.first else { continue }
            let first = start.lowercased().trimmingCharacters(in:.punctuationCharacters)
            let next = tail.dropFirst().first?.lowercased().trimmingCharacters(in:.punctuationCharacters)
            let months: Set<String> = ["january","february","march","april","may","june","july","august","september","october","november","december"]
            if months.contains(first), next?.first?.isNumber != true { continue }
            let explicitDate = first.first?.isNumber == true && (first.contains("/") || first.contains("-") || dates.contains(next ?? ""))
            guard dates.contains(first) || explicitDate || (first == "next" && dates.contains(next ?? "")) else { continue }
            // Keep the whole clause rather than truncating dates or converting relative times.
            return tail.joined(separator:" ")
        }
        return nil
    }
}
