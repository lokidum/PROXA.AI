import Foundation

struct Draft {
    private var parts = [String]()
    private var removed = [String]()
    var text: String { parts.joined() }
    var canUndo: Bool { !parts.isEmpty }
    var canRedo: Bool { !removed.isEmpty }
    mutating func append(_ phrase: String) -> Bool {
        let separator = parts.isEmpty || parts.last == "\n" || phrase == "\n" ? "" : " "
        let part = separator + phrase
        guard !phrase.isEmpty, parts.count < 500, text.utf16.count + part.utf16.count <= 10000 else { return false }
        parts.append(part)
        removed.removeAll()
        return true
    }
    mutating func undo() {
        if let part = parts.popLast() { removed.append(part) }
    }
    mutating func redo() {
        if let part = removed.popLast() { parts.append(part) }
    }
}
