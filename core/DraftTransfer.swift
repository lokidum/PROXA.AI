import Foundation

/// A reviewed transfer always refers to one exact revision of the local draft.
struct DraftTransfer {
    static let maximumLength = 10_000
    let text: String
    let revision: UUID

    init?(text: String, revision: UUID) {
        guard Self.accepts(text) else { return nil }
        self.text = text
        self.revision = revision
    }

    static func accepts(_ text: String) -> Bool {
        let blocked = CharacterSet.controlCharacters.union(.newlines).subtracting(CharacterSet(charactersIn: "\n"))
        return text.utf16.prefix(maximumLength + 1).count <= maximumLength &&
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.rangeOfCharacter(from: blocked) == nil &&
            !text.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint })
    }

    func matches(text: String, revision: UUID) -> Bool {
        self.revision == revision && self.text.utf16.elementsEqual(text.utf16)
    }
}
