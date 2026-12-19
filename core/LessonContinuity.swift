import Foundation

/// Conversation state is never used to grant permission to fetch a source or act on the desktop.
struct LessonContinuity {
    enum Turn: Equatable {
        case simpler, recap, explain, diagram
    }

    struct Citation {
        let title: String
        let source: String
        let passage: LessonReference.Passage
        let quote: String
        let publisher: Bool
    }

    private(set) var product: PublisherGuide?
    private(set) var citation: Citation?

    mutating func begin(_ guide:PublisherGuide?) {
        product = guide
        citation = nil
    }

    mutating func cite(_ value:Citation) {
        citation = value
    }

    static func turn(_ question:String) -> Turn? {
        let key = Command.normal(question)
        switch key {
        case "simpler","more simply","make it simpler","break it down","explain simply","say it more simply","simplify that":
            return .simpler
        case "where was i","recap","back to the lesson","back to the step","resume lesson","repeat the step","what step am i on":
            return .recap
        case "draw a diagram","show a diagram","show me a diagram","show the diagram","draw that","illustrate that":
            return .diagram
        case "why","why is that","why do that","why do i do that","why does that work","what does that mean",
             "how does that work","what does it do","what does that do","why is that important","explain this",
             "explain that","explain more","tell me more","why should i do that","can you explain that","what is that":
            return .explain
        default: return nil
        }
    }

    static func aboutCurrentStep(_ question:String,step:String) -> Bool {
        // A fresh task can share its object with the current step.
        if LessonReference.procedureTask(question) != nil { return false }
        guard GuideLesson.product(in:question) == nil, GuideLesson.allowsForeground(in:question) else { return false }
        let key = Command.normal(question)
        guard ["why ","how ","what ","where ","can you explain ","could you explain "].contains(where:key.hasPrefix) else { return false }
        let ignored:Set<String> = ["that","this","what","where","should","would","could","with","have","does","step","your","from","need","when","then","want","about","into","just","using","there","which"]
        func terms(_ text:String) -> Set<String> {
            Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
                .filter { $0.count >= 4 && !ignored.contains($0) })
        }
        return !terms(key).isDisjoint(with:terms(step))
    }

    /// A previously named product can resolve a related lesson even when Finder is in front.
    func lesson(_ text:String, front:String) -> GuideLesson? {
        if let product, GuideLesson.product(in:text) == nil, GuideLesson.allowsForeground(in:text) {
            let name = String(product.title.prefix { $0 != "·" }).trimmingCharacters(in:.whitespaces)
            if let linked = GuideLesson.match(text,app:name) { return linked }
        }
        return GuideLesson.match(text,app:front)
    }
}
