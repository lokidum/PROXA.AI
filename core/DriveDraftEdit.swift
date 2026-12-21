import Foundation

/// Receives a command after the caller has checked Stop and the wake word.
/// Literal content never enters the command router again.
enum DriveDraftEdit: Equatable {
    case add(String), replace(String), replaceWords(Int,String), change(Vocabulary.Entry), undo, redo, invalid
    /// "Insert my signature" adds a saved snippet to the draft. "Save this as snippet name" saves the draft.
    case insertSnippet(String), saveSnippet(String)

    static func parse(_ command: String) -> Self? {
        if let snippet = SnippetCommand.parse(command) {
            switch snippet {
            case .insert(let name): return .insertSnippet(name)
            case .save(let name): return .saveSnippet(name)
            case .invalid: return .invalid
            }
        }
        let text = command.trimmingCharacters(in: .whitespaces)
        let lower = text.lowercased()
        let prefixes = ["add to draft", "make a note", "replace last phrase", "replace last", "replace the last", "change", "undo draft", "redo draft", "restore draft"]
        guard let prefix = prefixes.first(where: { key in
            guard lower.hasPrefix(key) else { return false }
            guard let next = lower.dropFirst(key.count).first else { return true }
            return next.isWhitespace || next.isPunctuation
        }) else { return nil }
        guard command.utf16.count <= 1_050,
              command.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !command.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint })
        else { return .invalid }

        switch prefix {
        case "undo draft", "redo draft", "restore draft":
            guard lower == prefix || [".", "!", "?"].contains(String(lower.dropFirst(prefix.count))) else { return .invalid }
            return prefix == "undo draft" ? .undo : .redo
        case "replace last", "replace the last":
            let counts = ["word":1, "two words":2, "2 words":2, "three words":3, "3 words":3]
            for (noun,count) in counts {
                let leader = prefix + " " + noun + " with"
                guard let marker = [" ", ", ", ": "].first(where:{ lower.hasPrefix(leader + $0) }) else { continue }
                var words = String(text.dropFirst(leader.count + marker.count)).trimmingCharacters(in:.whitespaces)
                // The existing sentence owns its terminal punctuation.
                if let last = words.last, ".!?".contains(last) { words.removeLast() }
                guard Vocabulary.validReplacementWords(words) else { return .invalid }
                return .replaceWords(count,words)
            }
            return .invalid
        case "change":
            guard case .correct(let entry) = WordCommand.parse(text) else { return .invalid }
            return .change(entry)
        default:
            let add = prefix == "add to draft" || prefix == "make a note"
            let leader = add ? prefix : prefix + " with"
            guard let marker = [" ", ", ", ": "].first(where:{ lower.hasPrefix(leader + $0) }) else { return .invalid }
            let payload = String(text.dropFirst(leader.count + marker.count)).trimmingCharacters(in: .whitespaces)
            guard payload.utf16.count <= 1_000, payload.contains(where: { !$0.isWhitespace && !$0.isPunctuation })
            else { return .invalid }
            return add ? .add(payload) : .replace(payload)
        }
    }
}
