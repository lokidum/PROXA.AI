import Foundation

/// Only one segment may vary. No alternative is ever a command.
struct DraftAlternatives: Equatable {
    let original:String
    let choices:[String]

    init?(parts:[String], options:[[String]]) {
        guard (1...8).contains(parts.count), parts.count == options.count else { return nil }
        func payload(_ segments:[String]) -> String? {
            let raw = segments.joined(separator:" ")
            guard raw.utf16.count <= 1010,
                  raw.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
                  !raw.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint }),
                  raw.lowercased().hasPrefix("draft ") || raw.lowercased().hasPrefix("draft, "),
                  !VoiceSession.interrupts(raw), case let .draft(body) = Command.parse(raw),
                  body.contains(where:{ $0.isLetter || $0.isNumber }) else { return nil }
            return body
        }
        guard let primary = payload(parts) else { return nil }
        var seen = Set([Command.normal(primary)])
        var values = [String]()
        for rank in 0..<5 {
            for index in parts.indices where options[index].indices.contains(rank) {
                let candidate = options[index][rank]
                guard candidate.utf16.count <= 1010,
                      candidate.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil else { continue }
                var updated = parts
                updated[index] = candidate.trimmingCharacters(in:.whitespaces)
                guard !updated[index].isEmpty, let text = payload(updated),
                      seen.insert(Command.normal(text)).inserted else { continue }
                values.append(text)
                if values.count == 3 { break }
            }
            if values.count == 3 { break }
        }
        guard !values.isEmpty else { return nil }
        original = primary
        choices = values
    }
}
