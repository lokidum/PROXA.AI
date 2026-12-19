import Foundation

/// Only one segment may vary. No alternative is ever a command.
struct DraftAlternatives: Equatable {
    let original:String
    let choices:[String]

    init?(parts:[String], options:[[String]], drive:Bool = false) {
        guard (1...8).contains(parts.count), parts.count == options.count else { return nil }
        let limit = drive ? 1050 : 1010
        func payload(_ segments:[String]) -> (prefix:String,body:String)? {
            let raw = segments.joined(separator:" ")
            guard raw.utf16.count <= limit,
                  raw.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
                  !raw.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint }),
                  !VoiceSession.interrupts(raw,driveInput:drive) else { return nil }
            if drive {
                let text = raw.trimmingCharacters(in:.whitespaces)
                guard Drive.addressed(text) != nil, WordingCommand.validWake(text),
                      let separator = text.firstIndex(of:" "),
                      case .add(let body) = DriveDraftEdit.parse(String(text[separator...])),
                      body.contains(where:{ $0.isLetter || $0.isNumber }) else { return nil }
                let words = body.lowercased().split { $0.isWhitespace || $0.isPunctuation }
                guard !words.contains(where:{ ["proxa","proxy","proxes","peroxa"].contains($0) }) else { return nil }
                return (String(text.dropLast(body.count)),body)
            }
            guard raw.lowercased().hasPrefix("draft ") || raw.lowercased().hasPrefix("draft, "),
                  case let .draft(body) = Command.parse(raw),
                  body.contains(where:{ $0.isLetter || $0.isNumber }) else { return nil }
            return ("",body)
        }
        guard let (prefix,primary) = payload(parts) else { return nil }
        var seen = Set([Command.normal(primary)])
        var values = [String]()
        for rank in 0..<5 {
            for index in parts.indices where options[index].indices.contains(rank) {
                let candidate = options[index][rank]
                guard candidate.utf16.count <= limit,
                      candidate.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil else { continue }
                var updated = parts
                updated[index] = candidate.trimmingCharacters(in:.whitespaces)
                guard !updated[index].isEmpty, let (leader,text) = payload(updated), leader == prefix,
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
