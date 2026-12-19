import Foundation

/// Receives a command after the caller has checked Stop and the wake word.
/// Literal content never enters the command router again.
enum DriveDraftEdit: Equatable {
    case add(String), replace(String), change(Vocabulary.Entry), undo, redo, invalid

    static func parse(_ command: String) -> Self? {
        let text = command.trimmingCharacters(in: .whitespaces)
        let lower = text.lowercased()
        let prefixes = ["add to draft", "make a note", "replace last phrase", "change", "undo draft", "redo draft", "restore draft"]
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
