import AppKit

/// Presentation only. Each capture still checks authorisation independently.
enum ScreenAccess: Equatable {
    case unsupported, off, needsAccessibility, needsScreenRecording, ready

    static var supported: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }

    static func status(enabled: Bool, supported: Bool, accessibility: Bool,
                       preflight: () -> Bool) -> Self {
        guard supported else { return .unsupported }
        guard enabled else { return .off }
        guard accessibility else { return .needsAccessibility }
        return preflight() ? .ready : .needsScreenRecording
    }

    var detail: String {
        switch self {
        case .unsupported: "Visual reading requires macOS 14.2 or later."
        case .off: "Visual reading is off. Proxa can still use accessible control names with permission."
        case .needsAccessibility: "Allow Accessibility so Proxa can check which toolbar is safe to read."
        case .needsScreenRecording: "Screen Recording access is off. Proxa can still use accessible control names."
        case .ready: "Permissions granted. Guide and Learn can read supported toolbars locally. No images are saved."
        }
    }

    static func check() {
        var calls = 0
        for available in [false, true] {
            for enabled in [false, true] {
                for trusted in [false, true] {
                    for granted in [false, true] {
                        let before = calls
                        let result = status(enabled: enabled, supported: available, accessibility: trusted) {
                            calls += 1
                            return granted
                        }
                        let expected: Self = !available ? .unsupported : !enabled ? .off :
                            !trusted ? .needsAccessibility : granted ? .ready : .needsScreenRecording
                        precondition(result == expected && !result.detail.isEmpty)
                        precondition(calls - before == (available && enabled && trusted ? 1 : 0))
                    }
                }
            }
        }
        precondition(calls == 2)
        print("Visual permission states and inactive preflight isolation passed")
    }
}
