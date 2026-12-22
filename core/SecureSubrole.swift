import Foundation

/// Whether a control may be acted on, judged from a read of its Accessibility subrole. An unreadable subrole
/// (a timeout, a failed read, a control that went away, a value that is not text) counts as secure and is
/// refused: a password field must never be acted on because an app was slow to answer. Only a subrole that is
/// plainly absent, or plainly some other subrole, allows the action.
enum SecureSubrole {
    enum Read: Equatable {
        /// The control has no subrole (most ordinary controls).
        case absent
        /// A subrole that was read as text.
        case text(String)
        /// A timeout, a failed read, an invalid element, or a value that is not text.
        case unreadable
    }

    static let secure: Set<String> = ["AXSecureTextField", "AXSecureTextArea"]

    static func allows(_ read: Read) -> Bool {
        switch read {
        case .absent: return true
        case .text(let subrole): return !secure.contains(subrole)
        case .unreadable: return false
        }
    }
}
