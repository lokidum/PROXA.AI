import Foundation

/// The four system permissions Proxa can lose while it runs. Pure data: the native side reads the real states
/// with status calls that never prompt, and `PermissionChange.diff` says what was lost and gained.
enum PermissionKind: String, CaseIterable, Equatable {
    case microphone, speech, accessibility, screenRecording

    var name: String {
        switch self {
        case .microphone: "Microphone"
        case .speech: "Speech Recognition"
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        }
    }
}

/// Which of the four are granted right now. For speech, true also covers a Mac that does not need the classic grant.
struct PermissionSnapshot: Equatable {
    var microphone: Bool
    var speech: Bool
    var accessibility: Bool
    var screenRecording: Bool

    func granted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .microphone: microphone
        case .speech: speech
        case .accessibility: accessibility
        case .screenRecording: screenRecording
        }
    }
}

struct PermissionChange: Equatable {
    var lost: [PermissionKind]
    var gained: [PermissionKind]

    static func diff(before: PermissionSnapshot, after: PermissionSnapshot) -> PermissionChange {
        var lost: [PermissionKind] = []
        var gained: [PermissionKind] = []
        for kind in PermissionKind.allCases {
            let was = before.granted(kind)
            let now = after.granted(kind)
            if was && !now { lost.append(kind) }
            if !was && now { gained.append(kind) }
        }
        return PermissionChange(lost: lost, gained: gained)
    }

    var isEmpty: Bool { lost.isEmpty && gained.isEmpty }

    /// The Settings switch "Read creative app controls visually". Screen Recording is used only while it is on.
    static let visionKey = "proxa.learning.vision"
    static let visionSetting = "Read creative app controls visually"

    /// Whether Proxa uses this permission now. Screen Recording only matters while the vision switch is on, so
    /// with it off neither setup asks for it nor does losing it stop Drive.
    static func needed(_ kind: PermissionKind, visionOn: Bool) -> Bool {
        kind != .screenRecording || visionOn
    }

    /// The losses that should stop Drive and open a recovery page.
    static func relevant(_ lost: [PermissionKind], visionOn: Bool) -> [PermissionKind] {
        lost.filter { needed($0, visionOn: visionOn) }
    }

    static let accessibilityURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
}

/// What a recovery page says for one lost permission.
struct PermissionRecovery: Equatable {
    let kind: PermissionKind
    let title: String
    /// What stopped working, in one plain sentence.
    let stopped: String
    let settingsURL: String
    /// True only when Proxa is still useful without it. Then the page offers "Continue without it".
    let canContinue: Bool
    /// What still works when the person continues. Empty when they cannot.
    let continueNote: String

    static func content(for kind: PermissionKind) -> PermissionRecovery {
        let base = "x-apple.systempreferences:com.apple.preference.security?Privacy_"
        switch kind {
        case .microphone:
            return PermissionRecovery(kind: kind, title: "Microphone access was turned off",
                stopped: "Proxa can no longer hear you, so Drive has stopped.",
                settingsURL: base + "Microphone", canContinue: false, continueNote: "")
        case .speech:
            return PermissionRecovery(kind: kind, title: "Speech Recognition was turned off",
                stopped: "Proxa can no longer turn your voice into words, so Drive has stopped.",
                settingsURL: base + "SpeechRecognition", canContinue: false, continueNote: "")
        case .accessibility:
            return PermissionRecovery(kind: kind, title: "Accessibility was turned off",
                stopped: "Proxa can no longer see or act in other apps, so Drive has stopped.",
                settingsURL: PermissionChange.accessibilityURL, canContinue: true,
                continueNote: "Proxa can still listen and write, but cannot act in other apps.")
        case .screenRecording:
            return PermissionRecovery(kind: kind, title: "Screen Recording was turned off",
                stopped: "Proxa can no longer read controls it cannot name, and " + PermissionChange.visionSetting + " is on in Settings, so Drive has stopped. " + DriveSentences.screenRecordingReopen,
                settingsURL: base + "ScreenCapture", canContinue: true,
                continueNote: "Proxa can still use the names apps give their controls. To stop needing Screen Recording, turn off " + PermissionChange.visionSetting + " in Settings.")
        }
    }
}

/// The lost permissions still waiting for the person, one page each, first lost first.
struct PermissionRecoveryQueue: Equatable {
    private(set) var pending: [PermissionKind] = []
    /// True after "Check again" found the current permission still off. Cleared when the page moves on.
    private(set) var stillOff = false

    init(_ lost: [PermissionKind] = []) { add(lost) }

    var current: PermissionKind? { pending.first }
    var isEmpty: Bool { pending.isEmpty }

    mutating func add(_ kinds: [PermissionKind]) {
        for kind in kinds where !pending.contains(kind) { pending.append(kind) }
    }

    /// Drops every permission that is granted again. Reports whether the current page's permission is back.
    @discardableResult
    mutating func recheck(_ now: PermissionSnapshot) -> Bool {
        let before = current
        pending.removeAll { now.granted($0) }
        stillOff = current != nil && current == before
        return before != nil && current != before
    }

    /// Moves past the current page when Proxa can work without it. Never skips one it cannot work without.
    @discardableResult
    mutating func continueWithout() -> Bool {
        guard let kind = current, PermissionRecovery.content(for: kind).canContinue else { return false }
        pending.removeFirst()
        stillOff = false
        return true
    }
}
