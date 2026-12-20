import Foundation

/// What the "Open Proxa at login" row shows. The real status is read back from macOS, never assumed
/// from what the person last clicked.
enum LoginItemState: Equatable {
    case off, on, requiresApproval, notFound

    /// The switch is on only when macOS reports the item enabled. A pending approval shows as off with an
    /// explanation, because nothing opens at login until the person approves it.
    var switchIsOn: Bool { self == .on }

    var detail: String {
        switch self {
        case .off: "Proxa opens only when you start it."
        case .on: "Proxa opens when you log in."
        case .requiresApproval: "Requires approval in System Settings, under General, then Login Items."
        case .notFound: "macOS cannot find this copy of Proxa. Move it to Applications and try again."
        }
    }

    /// The person can change the setting except when macOS cannot see the app at all.
    var canChange: Bool { self != .notFound }
}
