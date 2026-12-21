import Foundation

/// The optional step in first-run setup that explains "Open Proxa at login". Nothing is registered unless the
/// person presses the button, and skipping, which is the default, changes nothing.
enum LoginOffer {
    static let title = "Open Proxa at login (optional)"
    static let detail = "Proxa can open itself when you log in, so it is ready without you starting it. It starts asleep to the microphone: nothing listens until you use it. You can change this later in Settings."
    static let button = "Open at login"
    static let skipNote = "Skipping is fine. Proxa then opens only when you start it."

    /// Shown only while it could still help. Already on or waiting for approval means there is nothing to offer.
    static func shows(_ state: LoginItemState) -> Bool { state == .off || state == .notFound }

    static func note(after state: LoginItemState) -> String {
        switch state {
        case .on: "Done. Proxa will open when you log in."
        case .requiresApproval: "Approve Proxa in System Settings, under General, then Login Items."
        default: "macOS did not turn it on. You can try again in Settings."
        }
    }
}
