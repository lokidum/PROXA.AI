import Foundation

/// Only the two-word general speech miss is eligible. Never infer a verb,
/// wake word, destination, extra step or approval from a lower-ranked option.
enum ChromeVoiceEvidence {
    private static func phrase(_ raw:String) -> String? {
        guard (1...32).contains(raw.utf8.count),
              raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        var text = raw.lowercased().trimmingCharacters(in:.whitespaces)
        if text.last == "." { text.removeLast() }
        return text
    }

    static func needsReading(_ parts:[String],alternatives:[[String]]) -> Bool {
        guard (1...2).contains(parts.count), parts.count == alternatives.count,
              phrase(parts.joined(separator:" ")) == "open crime" else { return false }
        var sawChrome = false
        for index in parts.indices {
            let options = alternatives[index]
            guard (1...5).contains(options.count) else { return false }
            for raw in options {
                guard let value = phrase(raw) else { return false }
                if parts.count == 2 && index == 0 {
                    guard raw.trimmingCharacters(in:.whitespaces).lowercased() == "open" else { return false }
                } else {
                    let prefix = parts.count == 1 ? "open " : ""
                    if value == prefix + "chrome" { sawChrome = true }
                    // Prime and Chrime can compete for a second reading. Neither can
                    // independently request one or pass the final check.
                    else if value != prefix + "crime" && value != prefix + "prime" && value != prefix + "chrime" { return false }
                }
            }
        }
        return sawChrome
    }

    static func consistentFinal(_ parts:[String],alternatives:[[String]]) -> Bool {
        guard (1...2).contains(parts.count), parts.count == alternatives.count,
              corroborates(parts.joined(separator:" ")) else { return false }
        for index in parts.indices {
            let options = alternatives[index]
            guard (1...5).contains(options.count) else { return false }
            for raw in options {
                guard let value = phrase(raw) else { return false }
                if parts.count == 1 {
                    // A shorter alternative may omit the verb, never change
                    // the app. Both top readings must supply the verb.
                    guard value == "open chrome" || value == "chrome" else { return false }
                } else if index == 0 {
                    guard raw.trimmingCharacters(in:.whitespaces).lowercased() == "open" else { return false }
                } else if value != "chrome" { return false }
            }
        }
        return true
    }

    static func corroborates(_ reading:String) -> Bool {
        phrase(reading) == "open chrome"
    }
}
