import Foundation

/// A short-lived choice of reading material, never a desktop command or a network grant.
struct ChapterPrompt:Sendable {
    let revision:UUID
    let question:String
    let choices:[PublisherChapter]
    let expires:ContinuousClock.Instant

    init?(_ question:String, revision:UUID, now:ContinuousClock.Instant = .now) {
        guard question.count <= 500, GuideLesson.allowsForeground(in:question),
              let product = GuideLesson.product(in:question),
              PublisherChapter.permitsLookup(question),
              LearningSession.isQuestion(question) || LearningSession.request(question)?.isEmpty == false else { return nil }
        let options = PublisherChapter.candidates(product,question:question)
        guard (2...3).contains(options.count), options.allSatisfy({ $0.valid && $0.guide == product }),
              Set(options.map(\.url)).count == options.count,
              Set(options.map { Self.label($0.choiceLabel) }).count == options.count else { return nil }
        self.revision = revision
        self.question = question
        choices = options
        expires = now.advanced(by:.seconds(90))
    }

    var product:String { choices[0].guide.title.components(separatedBy:" · ")[0] }
    func spoken(wake:Bool) -> String {
        let list = choices.enumerated().map { index, item in
            String(index+1) + ", " + item.choiceLabel.replacingOccurrences(of:" · ",with:", ")
        }
        return "Which one did you mean? " + list.joined(separator:". ") +
            (wake ? ". Say Proxa, then the number or name." : ". Say the number or name.")
    }

    private static func label(_ text:String) -> String {
        Command.normal(text.replacingOccurrences(of:" · ",with:" ").replacingOccurrences(of:",",with:" "))
    }

    func resolve(_ answer:String, revision:UUID, now:ContinuousClock.Instant = .now) -> PublisherChapter? {
        guard revision == self.revision, now < expires, answer.count <= 100,
              PublisherChapter.permitsLookup(answer), Command.parse(answer) != .stop else { return nil }
        let key = Self.label(answer)
        let ordinals = [["1","one","first","the first","the first one","option one","number one","option 1","number 1"],
                        ["2","two","second","the second","the second one","option two","number two","option 2","number 2"],
                        ["3","three","third","the third","the third one","option three","number three","option 3","number 3"]]
        if let index = ordinals.firstIndex(where:{ $0.contains(key) }) {
            return choices.indices.contains(index) ? choices[index] : nil
        }
        let matches = choices.filter { chapter in
            let parts = chapter.choiceLabel.components(separatedBy:" · ").map(Self.label)
            return key == Self.label(chapter.choiceLabel) || parts.contains(key) || parts.contains(where:{ "the " + $0 == key })
        }
        return matches.count == 1 ? matches[0] : nil
    }
}
