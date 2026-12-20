import Foundation

/// What the "Open Proxa at login" row shows. The real status is read back from macOS, never assumed
/// from what the person last clicked.
enum LoginItemState: Equatable, CaseIterable {
    case off, on, requiresApproval, notFound

    /// On while macOS reports the item enabled or waiting for approval. A pending item is registered, so the
    /// switch shows on and flipping it off withdraws the request.
    var switchIsOn: Bool { self == .on || self == .requiresApproval }

    var detail: String {
        switch self {
        case .off: "Proxa opens only when you start it."
        case .on: "Proxa opens when you log in."
        case .requiresApproval: "Waiting for approval in System Settings, under General, then Login Items."
        case .notFound: "Not registered yet. Switch on to try. If it fails, move Proxa to Applications and try again."
        }
    }

    /// The person can always try. A status of not found is normal before the first registration.
    var canChange: Bool { true }

    /// Offer the button that opens System Settings.
    var offersSettingsButton: Bool { self == .requiresApproval }
}
