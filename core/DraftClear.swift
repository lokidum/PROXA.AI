import Foundation

/// "Proxa, clear the draft": the one spoken way to empty the whole draft in a single step. It is a reviewed
/// action. It shows the standard review card, which states how many words will be removed (a count, never any of
/// the text), and it waits for the spoken confirmation ("Proxa, confirm clear", the wake-name form only) or a press on the card. The clear
/// is undone with the draft's own Undo, in one step. It is ignored in a meeting and when nothing was said to Proxa
/// by name. Pure Foundation, no logging.
enum DraftClear {
    /// What the person says. Named in the updater's draft line, so a voice-only user can clear the draft block.
    static let phrase = "Proxa, clear the draft"
    static let title = "Clear the draft?"
    /// The card's button, and the word of its spoken confirmation: "Proxa, confirm clear".
    static let confirm = "Clear"
    static let emptyLine = "The draft is empty"
    static let clearedLine = "Draft cleared"
    static let changedLine = "Draft changed. Nothing was cleared."
    static let expiredLine = "Approval expired. Nothing was cleared."

    /// One review card, tied to the draft as it was when the card opened.
    struct Plan: Equatable {
        let revision: UUID
        let words: Int
    }

    /// True only for the exact phrase after the wake name: "clear the draft", "clear my draft" or "clear draft".
    /// Anything longer, or with control characters, is not this command.
    static func matches(_ raw: String) -> Bool {
        guard raw.utf16.count <= 60, raw.rangeOfCharacter(from: .controlCharacters) == nil,
              Drive.validWake(raw), let rest = Drive.addressed(raw) else { return false }
        let words = rest.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return words == ["clear", "the", "draft"] || words == ["clear", "my", "draft"] || words == ["clear", "draft"]
    }

    /// The number the card states. Words are runs of anything between spaces and new lines.
    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    /// What the card says: a count only.
    static func detail(words: Int) -> String {
        let count = words == 1 ? "1 word" : "\(words) words"
        return "\(count) will be removed from the draft. Undo straight away brings it back."
    }

    struct Facts: Equatable {
        /// `matches` said yes.
        var heard: Bool
        var meetingLive: Bool
        /// A meeting review is open.
        var meetingDraft: Bool
        var practice: Bool
        var guided: Bool
        var words: Int
    }

    enum Decision: Equatable { case ignore, empty, ask(words: Int) }

    /// A meeting, a review of its notes, practice and a guided lesson never clear the draft. An empty draft says so.
    static func decide(_ f: Facts) -> Decision {
        guard f.heard else { return .ignore }
        if f.meetingLive || f.meetingDraft || f.practice || f.guided { return .ignore }
        if f.words <= 0 { return .empty }
        return .ask(words: f.words)
    }

    struct Moment: Equatable {
        /// The draft's revision is still the one the card was opened for.
        var sameDraft: Bool
        var meetingLive: Bool
        var meetingDraft: Bool
        var practice: Bool
        var guided: Bool
    }

    /// Checked again at the confirmation, so a draft edited or a meeting started since the card opened clears nothing.
    static func mayClear(_ m: Moment) -> Bool {
        m.sameDraft && !m.meetingLive && !m.meetingDraft && !m.practice && !m.guided
    }
}
