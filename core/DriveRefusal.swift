import Foundation

/// Why Proxa did not start an open-ended request. Each case has one plain sentence, so a refusal is never
/// the same unexplained "Try show grid".
enum DriveRefusal: CaseIterable, Equatable {
    case protectedApp, secureTyping, meetingLive, windowChanged, pairNotAllowed
    case noPlannerAppleAndOllama, noPlannerApple, noPlannerOllama
    case switchOff, accessibilityMissing, guideNeedsSelfDrive

    var sentence: String {
        switch self {
        case .protectedApp: "Proxa does not act in this app, to keep it safe."
        case .secureTyping: "A secure field is active, so Proxa will not act here."
        case .meetingLive: "A meeting is being recorded, so Proxa will not act now."
        case .windowChanged: "The window changed, so Proxa stopped. Please ask again."
        case .pairNotAllowed: "Proxa cannot start that while something else is open."
        case .noPlannerAppleAndOllama: "The Apple on-device model is unavailable and Ollama is not running."
        case .noPlannerApple: "The Apple on-device model is unavailable on this Mac."
        case .noPlannerOllama: "Ollama is not running on this Mac."
        case .switchOff: "That needs the Agent switch in Settings, Experimental."
        case .accessibilityMissing: "Proxa can listen but cannot act in other apps yet."
        case .guideNeedsSelfDrive: "Switch to Self-drive mode to be guided through that."
        }
    }

    /// Added after a missing model, so the person knows where to fix it.
    static let modelPickerHint = "Choose a model in Settings, Experimental."

    /// The line shown when no local planner can be used.
    static func noPlanner(apple: Bool, ollama: Bool) -> DriveRefusal {
        switch (apple, ollama) {
        case (false, false): .noPlannerAppleAndOllama
        case (false, true): .noPlannerApple
        default: .noPlannerOllama
        }
    }

    /// What was true when an open-ended request could not start. Plain values, read once by the app.
    struct Facts: Equatable {
        var agentSwitchOn: Bool
        var accessibilityTrusted: Bool
        var meetingLive: Bool
        var secureTyping: Bool
        var protectedApp: Bool
        var windowCurrent: Bool
        var pairAllowed: Bool
    }

    /// The first reason that applies, most useful first, or nil when nothing here explains it.
    static func reason(_ facts: Facts) -> DriveRefusal? {
        if !facts.agentSwitchOn { return .switchOff }
        if facts.meetingLive { return .meetingLive }
        if !facts.accessibilityTrusted { return .accessibilityMissing }
        if facts.secureTyping { return .secureTyping }
        if facts.protectedApp { return .protectedApp }
        if !facts.windowCurrent { return .windowChanged }
        if !facts.pairAllowed { return .pairNotAllowed }
        return nil
    }
}
