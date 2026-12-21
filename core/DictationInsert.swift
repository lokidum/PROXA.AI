import Foundation

/// Decision logic for "Proxa, insert it" into the field that was focused when the person began to speak
/// (`proxa.dictation.insert`, off by default). Pure Foundation. It decides what text may go and whether the
/// target still matches. It writes nothing and presses nothing: the text goes through the existing reviewed and
/// verified draft insertion (`DraftTransfer`, `WriteIdentity` in Desktop.swift), which also owns undo.

/// The field as it was at speech onset, reduced to what must still match when the person asks to insert.
struct InsertTarget: Equatable {
    var pid: Int32
    var bundle: String?
    var fieldRole: String?
    var fieldLabel: String?
    var host: String?
    var singleLine: Bool

    init(pid:Int32, context:WritingContext) {
        self.pid = pid
        bundle = context.bundle
        fieldRole = context.fieldRole
        fieldLabel = context.fieldLabel
        host = context.host
        singleLine = context.singleLine
    }
}

enum DictationInsert {
    static let key = "proxa.dictation.insert"
    /// Nothing here ever presses Return, Enter or a Send button. Tests pin this.
    static let pressesReturn = false

    enum Phrase: Equatable { case insert, useWhatISaid, undo }

    /// The spoken phrases, after the wake word. "Insert draft" stays the existing TextEdit command.
    static func parse(_ command:String) -> Phrase? {
        var text = PackText.normalised(command)
        if text.hasPrefix("proxa ") { text = String(text.dropFirst(6)) }
        switch text {
        case "insert it", "insert that", "insert it now": return .insert
        case "use what i said", "use what i said please", "use my words": return .useWhatISaid
        case "undo that", "undo the insert", "undo the insertion": return .undo
        default: return nil
        }
    }

    enum Decision: Equatable {
        /// This whole text goes to the existing reviewed insertion for the field that was focused at onset.
        case insert(String)
        /// Remove the last verified insertion through the existing undo.
        case undo
        case refuse(String)
    }
}

/// One dictated phrase that can be inserted, with both versions kept so "use what I said" and "undo that" work.
struct DictationInsertion: Equatable {
    enum Version: Equatable { case shaped, raw }

    let onset: InsertTarget
    let format: WritingFormat
    /// The whole draft with the latest phrase as shaped.
    let shaped: String
    /// The same draft with the latest phrase as heard, override and style words included.
    let raw: String
    private(set) var inserted: Version?

    /// nil for a secret field, for an empty or unplain draft, and when the draft no longer ends with the shaped phrase.
    init?(draft:String, result:DictationResult, onset:InsertTarget) {
        guard !result.sensitive, !result.shaped.isEmpty, draft.hasSuffix(result.shaped), DraftTransfer.accepts(draft) else { return nil }
        let head = draft.dropLast(result.shaped.count)
        self.onset = onset
        format = result.format
        shaped = draft
        raw = String(head) + result.spoken
        inserted = nil
    }

    /// Whether a line break could send or submit in this kind of field.
    private var breaksSubmit: Bool { onset.singleLine || [.message, .query, .entry].contains(format) }

    func text(_ version:Version) -> String { version == .shaped ? shaped : raw }

    /// What to do for a spoken phrase. `now` is the field reading at the moment of the request, nil when it
    /// could not be read. `draft` is the current draft text and must still equal the shaped draft.
    func plan(_ phrase:DictationInsert.Phrase, enabled:Bool, now:InsertTarget?, draft:String) -> DictationInsert.Decision {
        guard enabled else { return .refuse("Dictation insert is off") }
        if phrase == .undo {
            return inserted == nil ? .refuse("Nothing inserted to undo") : .undo
        }
        guard inserted == nil else { return .refuse("Already inserted. Say undo that first") }
        guard let now, now == onset else { return .refuse("The field changed. Click back into it and ask again") }
        guard draft == shaped else { return .refuse("The draft changed. Nothing inserted") }
        let version: Version = phrase == .insert ? .shaped : .raw
        if version == .raw, raw == shaped { return .refuse("What you said is the same text") }
        let text = self.text(version)
        guard DraftTransfer.accepts(text) else { return .refuse("Use plain text and line breaks in your draft") }
        if breaksSubmit, text.contains("\n") { return .refuse("A line break could send this. Insert it yourself") }
        return .insert(text)
    }

    /// Call only after the existing insertion verified the text.
    mutating func didInsert(_ version:Version) { inserted = version }
    mutating func didUndo() { inserted = nil }
}
