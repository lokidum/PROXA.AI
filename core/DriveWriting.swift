import Foundation

/// Deterministic, local drafts. The payload is never passed back to the command parser.
enum DriveWriting: String, CaseIterable {
    case email = "Email"
    case message = "Message"
    case canva = "Canva prompt"
    case meeting = "Meeting notes"
    case plain = "Plain text"

    private static func clean(_ source:String, limit:Int = 8_000) -> String? {
        guard source.utf16.count <= limit else { return nil }
        let value = source.replacingOccurrences(of:"\r\n", with:"\n")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty, value.unicodeScalars.allSatisfy({
            $0 == "\n" || (!CharacterSet.controlCharacters.contains($0) && !$0.properties.isBidiControl)
        }) else { return nil }
        return value
    }

    static func parse(_ raw:String, bundle:String?) -> (DriveWriting,String)? {
        guard let input = clean(raw,limit:8_050) else { return nil }
        let contextual: Self = switch bundle?.lowercased() {
        case "com.apple.mail": .email
        case "com.apple.ichat", "com.apple.messages": .message
        default: .plain
        }
        let forms: [(String,Self)] = [
            ("write an email",.email), ("write a message",.message),
            ("canva prompt",.canva), ("meeting notes",.meeting), ("write",contextual)
        ]
        for (prefix,kind) in forms {
            guard let match = input.range(of:prefix,options:[.anchored,.caseInsensitive]) else { continue }
            let rest = input[match.upperBound...]
            guard let first = rest.first else { return nil }
            if rest.allSatisfy({ $0.isPunctuation || $0.isWhitespace }) { return nil }
            guard first.isWhitespace || first == "," || first == ":" else { continue }
            let body = rest.drop(while:{ $0.isWhitespace || $0 == "," || $0 == ":" })
            guard let payload = clean(String(body)), payload.contains(where:{ !$0.isPunctuation && !$0.isWhitespace }) else { return nil }
            return (kind,payload)
        }
        return nil
    }

    func format(_ source:String, signature:String) -> String {
        guard let text = Self.clean(source) else { return "" }
        switch self {
        case .plain: return text
        case .message: return Self.sentence(text)
        case .email:
            let first = text.lowercased().prefix(while:{ $0.isLetter })
            let greeted = ["hi","hello","hey","dear"].contains(String(first))
            let body = (greeted ? "" : "Hi,\n\n") + Self.sentence(text)
            guard let name = Self.clean(signature,limit:120) else { return body }
            return body + "\n\nKind regards,\n" + name
        case .canva:
            return "Create an editable Canva design based on this brief.\n\n" + text +
                "\n\nUse a clear visual hierarchy, readable type and strong contrast. Keep all names, dates and figures exactly as supplied."
        case .meeting: return Self.overview(text)
        }
    }

    private static func sentence(_ text:String) -> String {
        guard let first = text.first, let last = text.last else { return "" }
        let body = first.uppercased() + text.dropFirst()
        return last.isPunctuation || last.isSymbol ? body : body + "."
    }

    private static func overview(_ text:String) -> String {
        var sentences = [String]()
        for line in text.split(whereSeparator:\.isNewline) {
            let paragraph = String(line)
            paragraph.enumerateSubstrings(in:paragraph.startIndex...,options:.bySentences) { part,_,_,_ in
                if let part, let cleaned = clean(part) { sentences.append(cleaned) }
            }
        }
        if sentences.isEmpty { sentences = [text] }
        let interrogatives: Set<Substring> = [
            "who","what","when","where","why","which","how","whose","can","could","would","should",
            "will","do","does","did","has","have","had","is","are","was","were","may","must"
        ]
        let uncertain: Set<Substring> = [
            "no","not","never","neither","nor","without","if","unless","whether","maybe","perhaps",
            "might","could","would","should","possibly","pending","unconfirmed","proposed","tentative"
        ]
        var seen = Set<String>()
        var question: String?
        var inferredQuestion: String?
        var correction: String?
        var decisions = [String]()
        var actions = [String]()
        for sentence in sentences.reversed() {
            let key = sentence.lowercased().replacingOccurrences(of:"’",with:"'")
            guard seen.insert(key).inserted else { continue }
            let words = key.split { !$0.isLetter }
            guard let first = words.first else { continue }
            if key.contains("?") {
                if question == nil { question = sentence }
                continue
            }
            let nameWithVerb = ["may","will"].contains(first) && words.count > 1 &&
                ["will","must","needs","agreed","approved","decided"].contains(words[1])
            if interrogatives.contains(first) && !nameWithVerb {
                if inferredQuestion == nil { inferredQuestion = sentence }
                continue
            }
            let negative = key.contains("n't") || !uncertain.isDisjoint(with:words)
            let revisesCommitment = negative && words.contains {
                ["agreed","decided","approved","deferred","will","due","deadline"].contains($0)
            }
            if first == "correction" || first == "actually" || revisesCommitment {
                if correction == nil { correction = sentence }
                continue
            }
            // Earlier commitments may be obsolete. Keep the full transcript for review.
            guard correction == nil, !negative else { continue }
            if words.contains(where:{ ["agreed","decided","approved","deferred"].contains($0) }) {
                if decisions.count < 2 { decisions.append(sentence) }
            } else if actions.count < 2 && (key.contains("'ll ") ||
                words.contains(where:{ ["will","must","need","needs","due","deadline"].contains($0) })) {
                actions.append(sentence)
            }
        }
        var sections = [String]()
        func add(_ heading:String, _ lines:[String]) {
            guard !lines.isEmpty else { return }
            sections.append(heading + "\n" + lines.map { "• " + $0 }.joined(separator:"\n"))
        }
        question = question ?? inferredQuestion
        if let question { add("Latest question",[question]) }
        if let correction { add("Check this wording",[correction]) }
        add("Possible actions",actions)
        add("Possible decisions",decisions)
        let opening = sentences[0]
        if correction == nil && opening != question && !actions.contains(opening) && !decisions.contains(opening) {
            add("Opening context",[opening])
        }
        let topic = question ?? correction ?? actions.first ?? decisions.first ?? sentences.last ?? text
        let excerpt = topic.count > 100 ? String(topic.prefix(97)) + "…" : topic
        add("Suggested follow-up",["What still needs confirming about “" + excerpt + "”?"])
        return sections.joined(separator:"\n\n")
    }
}
