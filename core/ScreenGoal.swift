import Foundation

/// Strip the question frame only. Never infer an action or target from these words.
enum ScreenGoal {
    private static let prefixes = ["where do i ","where can i ","where should i ","show me where to "] +
        ["which button ","which control "].flatMap { noun in
            // Australian speech can transcribe “lets me” as “leads me”.
            ["lets me ","helps me ","leads me to ","leads me ","can i use to "].map { noun + $0 }
        }

    static func parse(_ command:String,raw:String) -> String? {
        let phrase = Command.normal(command)
        guard raw.utf8.count <= 160, raw.rangeOfCharacter(from:.controlCharacters) == nil,
              Drive.addressed(raw) == nil || Drive.validWake(raw),
              let prefix = prefixes.first(where:phrase.hasPrefix),
              !PointQuestion.matches(command), ManualRequest.parse(command) == nil else { return nil }
        let goal = String(phrase.dropFirst(prefix.count))
        let words = goal.split(separator:" ")
        guard !words.isEmpty, goal.allSatisfy({ $0.isLetter || $0 == " " }),
              Set(words).isDisjoint(with:["and","then","or","stop","proxa","password","passcode","secret","pin"]) else { return nil }
        return goal
    }
}
