import Foundation

/// A review contains literal data only. Apply the exact preview as a single
/// undoable draft edit, without parsing commands or applying speech spellings.
struct ImageText {
    let text: String
    let revision: UUID

    enum Failure: Error { case unsafe, empty, full, changed }

    init(_ text: String, draft: Draft, revision: UUID) throws {
        guard text.utf16.count <= 10_000 else { throw Failure.full }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw Failure.empty }
        for scalar in text.unicodeScalars where scalar != "\n" {
            guard !scalar.properties.isBidiControl,
                  scalar.properties.generalCategory != .control,
                  !CharacterSet.newlines.contains(scalar) else { throw Failure.unsafe }
        }
        var candidate = draft
        guard candidate.append(text) else { throw Failure.full }
        self.text = text
        self.revision = revision
    }

    func applying(to draft: Draft, revision: UUID) throws -> Draft {
        guard self.revision == revision else { throw Failure.changed }
        var output = draft
        guard output.append(text) else { throw Failure.full }
        return output
    }
}
