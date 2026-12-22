import Foundation

struct Draft {
    private struct Part {
        let separator: String
        var phrase: String
    }

    private enum Redo {
        case append(Part)
        case correction(String)
    }

    /// What a clear removed, so one Undo puts all of it back. Held in memory only, like the rest of the draft.
    private struct Cleared {
        let parts: [Part]
        let corrections: [(index: Int, previous: String)]
        let removed: [Redo]
    }

    private var parts = [Part]()
    private var removed = [Redo]()
    // Only the latest phrase can change. Retain at most 100 earlier spellings
    // in total, while every phrase remains independently removable.
    private var corrections: [(index: Int, previous: String)] = []
    // The last clear, restorable only by the first Undo after it. Any new text drops it from memory at once.
    private var cleared: Cleared?

    var text: String { parts.map { $0.separator + $0.phrase }.joined() }
    var latest: String? {
        guard let phrase = parts.last?.phrase, phrase != "\n" else { return nil }
        return phrase
    }
    var canUndo: Bool { !parts.isEmpty || cleared != nil }
    /// There is text to copy, read or insert. Not the same as `canUndo`, which is also true just after a clear.
    var hasText: Bool { !parts.isEmpty }
    var canRedo: Bool { !removed.isEmpty }

    mutating func append(_ phrase: String) -> Bool {
        let separator = parts.isEmpty || parts.last?.phrase == "\n" || phrase == "\n" ? "" : " "
        guard !phrase.isEmpty, parts.count < 500,
              text.utf16.count + separator.utf16.count + phrase.utf16.count <= 10_000 else { return false }
        cleared = nil
        parts.append(Part(separator: separator, phrase: phrase))
        removed.removeAll()
        return true
    }

    mutating func replaceLatest(with replacement: String) -> Bool {
        guard let original = latest, !replacement.isEmpty,
              replacement.rangeOfCharacter(from: .controlCharacters.union(.newlines).subtracting(CharacterSet(charactersIn:"\n"))) == nil,
              original.utf8.filter({ $0 == 10 }).count == replacement.utf8.filter({ $0 == 10 }).count,
              !original.utf16.elementsEqual(replacement.utf16),
              text.utf16.count - original.utf16.count + replacement.utf16.count <= 10_000 else { return false }
        correct(replacement)
        removed.removeAll()
        cleared = nil
        return true
    }

    private mutating func correct(_ replacement: String) {
        let index = parts.count - 1
        if corrections.count == 100 { corrections.removeFirst() }
        corrections.append((index, parts[index].phrase))
        parts[index].phrase = replacement
    }

    /// Empties the whole draft in one step. One Undo restores all of it. False when there is nothing to clear.
    mutating func clear() -> Bool {
        guard !parts.isEmpty else { return false }
        cleared = Cleared(parts: parts, corrections: corrections, removed: removed)
        parts.removeAll()
        corrections.removeAll()
        removed.removeAll()
        return true
    }

    mutating func undo() {
        if let revision = corrections.last, revision.index == parts.count - 1 {
            corrections.removeLast()
            removed.append(.correction(parts[revision.index].phrase))
            parts[revision.index].phrase = revision.previous
        } else if let part = parts.popLast() {
            removed.append(.append(part))
        } else if let last = cleared {
            // The redo history from before the clear comes back with it. The clear itself is not redoable.
            cleared = nil
            parts = last.parts
            corrections = last.corrections
            removed = last.removed
        }
    }

    mutating func redo() {
        guard let edit = removed.popLast() else { return }
        cleared = nil
        switch edit {
        case .append(let part): parts.append(part)
        case .correction(let phrase): correct(phrase)
        }
    }
}
