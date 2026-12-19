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
}
