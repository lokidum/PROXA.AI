/// Only the current review owns these copies. Never infer that a change made
/// to private notes is intended for an email, or vice versa.
struct MeetingEdits {
    private var active: DriveWriting?
    private var generated = ""
    private var edited: [DriveWriting: String] = [:]

    var isEmpty: Bool { active == nil && edited.isEmpty && generated.isEmpty }

    mutating func select(_ style: DriveWriting, current: String, template: String) -> String {
        if let active {
            // An intentionally emptied editor is still an edit.
            edited[active] = current == generated ? nil : current
        }
        active = style
        generated = template
        return edited[style] ?? template
    }

    /// The edited texts held now, including the one on screen if it differs from its template. Used when the
    /// person saves a meeting. Only styles the person actually changed are included.
    func edits(current: String) -> [SavedEdit] {
        var all = edited
        if let active { all[active] = current == generated ? nil : current }
        return all.sorted { $0.key.rawValue < $1.key.rawValue }.map { SavedEdit(style: $0.key.rawValue, text: $0.value) }
    }

    /// Put saved edits back when a saved meeting is opened. Unknown styles are ignored.
    mutating func restore(_ saved: [SavedEdit]) {
        edited = [:]
        for edit in saved {
            if let style = DriveWriting(rawValue: edit.style) { edited[style] = edit.text }
        }
    }
}
