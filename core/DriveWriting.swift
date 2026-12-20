import Foundation

/// Deterministic, local drafts. The payload is never passed back to the command parser.
enum DriveWriting: String, CaseIterable {
    case email = "Email"
    case message = "Message"
    case canva = "Canva prompt"
    case meeting = "Meeting notes"
    case followUp = "Follow-up email"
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

    /// What a bare "write ..." means in an app. The writing-format classifier decides unless the legacy flag is on.
    private static func contextualKind(_ bundle:String?, legacy:Bool) -> Self {
        if legacy {
            switch bundle?.lowercased() {
            case "com.apple.mail": return .email
            case "com.apple.ichat", "com.apple.messages": return .message
            default: return .plain
            }
        }
        guard let bundle else { return .plain }
        switch WritingContext.format(for:WritingContext(bundle:bundle)) {
        case .email: return .email
        case .message: return .message
        default: return .plain
        }
    }

    static func parse(_ raw:String, bundle:String?,
                      legacy:Bool = UserDefaults.standard.bool(forKey:DictationPipeline.legacyWritingKey)) -> (DriveWriting,String)? {
        guard let input = clean(raw,limit:8_050) else { return nil }
        let contextual = contextualKind(bundle, legacy:legacy)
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
        case .followUp:
            let notes = Self.overview(text, email: true)
            let signOff = Self.clean(signature,limit:120).map { "\n\nKind regards,\n" + $0 } ?? ""
            return "Hi,\n\nThanks for meeting. Could you check these notes and confirm any corrections?\n\n" + notes + signOff
        }
    }

    private static func sentence(_ text:String) -> String {
        guard let first = text.first, let last = text.last else { return "" }
        let body = first.uppercased() + text.dropFirst()
        return last.isPunctuation || last.isSymbol ? body : body + "."
    }

    private static func overview(_ text:String, email:Bool = false) -> String {
        let sentences = MeetingEvidence.lines(text)
        guard let opening = sentences.first else { return "" }
        let review = MeetingReview(sentences)
        let question = review.question
        let actions = review.actions
        let decisions = review.decisions
        var sections = [String]()
        func add(_ heading:String, _ lines:[String]) {
            guard !lines.isEmpty else { return }
            sections.append(heading + "\n" + lines.map { "• " + $0 }.joined(separator:"\n"))
        }
        if let question { add("Latest question",[question.excerpt]) }
        add("Check this wording", review.reviewCues(email:email))
        add("Possible actions",actions.map(\.excerpt))
        add("Possible decisions",decisions.map(\.excerpt))
        if !actions.isEmpty {
            add("Owners",actions.map { action in
                action.reference + " " + (MeetingBrief.owner(action.sentence) ?? "Please confirm")
            })
            add("Deadlines",actions.map { action in
                action.reference + " " + (MeetingBrief.deadline(action.sentence) ?? "Please confirm")
            })
        }
        if !review.needsReview && opening != question?.sentence && !actions.contains(where: { $0.sentence == opening })
            && !decisions.contains(where: { $0.sentence == opening }) {
            add("Opening context",[opening + " [1]"])
        }
        if let question {
            add("Questions to resolve",["Is the question in " + question.reference + " still open?"])
            if !email {
                let source = review.answer(to:question)
                let reply = source?.sentence ?? MeetingBrief.suggestedReply(to:question.sentence)
                add("Suggested response",["“" + reply + "” " + (source ?? question).reference])
            }
        } else if !email && !review.needsReview {
            let topic = actions.first ?? decisions.first ?? MeetingBrief.Evidence(sentence:opening,number:1)
            let excerpt = topic.sentence.count > 100 ? String(topic.sentence.prefix(97)) + "…" : topic.sentence
            add("Suggested follow-up",["What still needs confirming about “" + excerpt + "”? " + topic.reference])
        }
        return sections.joined(separator:"\n\n")
    }
}
