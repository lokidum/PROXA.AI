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
        let cues = Set(["agreed","decided","approved","blocked","deferred","pending","will","must","need","due","deadline"])
        let relevant = sentences.indices.filter { index in
            sentences[index].lowercased().split(whereSeparator:{ !$0.isLetter }).contains { cues.contains(String($0)) }
        }
        var selected = [0]
        for index in relevant + Array(sentences.indices) {
            if selected.count == 3 { break }
            if !selected.contains(index) { selected.append(index) }
        }
        let overview = selected.sorted().map { "• " + sentences[$0] }.joined(separator:"\n")
        let openQuestions = sentences.filter { $0.hasSuffix("?") }
        var questions = Array(openQuestions.prefix(2))
        if questions.isEmpty {
            let topic = sentences[relevant.first ?? 0]
            let excerpt = topic.count > 100 ? String(topic.prefix(97)) + "…" : topic
            questions.append("What still needs confirming about “" + excerpt + "”?")
        }
        if questions.count == 1 { questions.append("Who will follow up, and by when?") }
        return "Overview\n" + overview + "\n\nQuestions to follow up\n" + questions.map { "• " + $0 }.joined(separator:"\n")
    }
}
