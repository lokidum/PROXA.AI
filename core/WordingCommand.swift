import Foundation

/// Only an explicitly addressed, complete utterance may select a local wording.
/// The caller validates the one-based index against the current draft revision.
enum WordingCommand: Equatable {
    case show, use(Int), keep, invalid

    static func parse(_ raw:String) -> Self? {
        guard let command = Drive.addressed(raw) else { return nil }
        let words = command.lowercased().split { !$0.isLetter && !$0.isNumber }
        guard let verb = words.first, ["show","use","keep"].contains(verb),
              let noun = words.dropFirst().first,
              noun.hasPrefix("wording") || noun.hasPrefix("alternative") else { return nil }
        guard raw.utf8.count <= 100, raw.utf8.allSatisfy({ (32...126).contains($0) }),
              validWake(raw) else { return .invalid }

        var phrase = command.lowercased()
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        switch phrase {
        case "show wordings", "show wording choices", "show alternatives": return .show
        case "use wording one", "use wording 1": return .use(1)
        // Australian dictation renders the isolated number as “to”.
        case "use wording two", "use wording 2", "use wording to": return .use(2)
        case "use wording three", "use wording 3": return .use(3)
        case "keep wording": return .keep
        default: return .invalid
        }
    }

    // Drive.addressed checks the recognised name. Only allow a speech
    // recogniser's single separator after it, never leading punctuation.
    static func validWake(_ raw:String) -> Bool {
        guard let wake = raw.split(separator:" ").first, let last = wake.last,
              wake.dropLast().allSatisfy(\.isLetter) else { return false }
        return last.isLetter || ",.:".contains(last)
    }
}
