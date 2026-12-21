import Foundation

/// The optional cloud planner (B4). Every rule that decides whether Proxa may even ask Claude lives here,
/// as pure data, so one table test can walk every combination. Nothing in this file touches the network.
enum CloudKeys {
    /// Experimental switch. Off by default. Needs the agent loop on, and a confirmation sheet when turned on.
    static let enabled = "proxa.planner.cloud"
    /// "Never use cloud". Wins over everything, including an explicit "use Claude for this".
    static let never = "proxa.planner.cloud.never"
    /// The model id, a plain setting. The host is not a setting.
    static let model = "proxa.planner.cloud.model"
}

/// What a planner call is for. Only the agent loop's next step may ever go to the cloud in this version.
enum CloudPurpose: Equatable, Sendable { case agentPlan, guide, dictationRewrite, meeting }

struct CloudConditions: Equatable, Sendable {
    var purpose: CloudPurpose = .agentPlan
    var switchOn = false
    var keyPresent = false
    var neverOn = false
    var localAvailable = false
    var explicit = false
    var meetingLive = false
    var protectedApp = false
    var privateWindow = false
    /// The task is still authorised (Stop not pressed, still the same Drive turn).
    var authorised = true
    /// The person clicked Send on the preview for this request.
    var approved = false
}

enum CloudGate {
    /// Everything except the click: the cloud planner may be offered, and its preview card may be shown.
    static func mayAsk(_ c: CloudConditions) -> Bool {
        c.purpose == .agentPlan && c.switchOn && c.keyPresent && !c.neverOn &&
            (!c.localAvailable || c.explicit) && !c.meetingLive && !c.protectedApp && !c.privateWindow && c.authorised
    }

    /// The only condition under which a request may leave the Mac.
    static func permits(_ c: CloudConditions) -> Bool { mayAsk(c) && c.approved }

    private static let phrase = try! NSRegularExpression(pattern: #"\buse\s+claude\s+for\s+this\b[\s,.;:]*"#, options: [.caseInsensitive])

    /// Spoken "use Claude for this" lets the cloud be considered even when a local planner is ready. It never
    /// approves a preview. The words are removed from the goal so they are not sent.
    static func explicitRequest(in goal: String) -> (goal: String, explicit: Bool) {
        let range = NSRange(goal.startIndex..., in: goal)
        guard phrase.firstMatch(in: goal, range: range) != nil else { return (goal, false) }
        let stripped = phrase.stringByReplacingMatches(in: goal, range: range, withTemplate: " ")
        let tidy = stripped.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (tidy.isEmpty ? goal : tidy, true)
    }
}

/// Where a click on the preview card came from. Only a real, fresh mouse click inside the Send button counts.
/// Speech, screen text, the keyboard, an Accessibility press and a stale event never approve.
enum CloudApprovalSource: Equatable, Sendable {
    case mouseClick, keyboard, accessibilityPress, speech, screenText, stale
}

enum CloudApprovalRule {
    static func grants(_ source: CloudApprovalSource) -> Bool { source == .mouseClick }

    /// `age` is how old the event is in seconds. A press with no event, or an old one, is not a click.
    static func source(isMouseUp: Bool, isKey: Bool, insideButton: Bool, age: Double?) -> CloudApprovalSource {
        guard let age else { return .accessibilityPress }
        if isKey { return .keyboard }
        guard isMouseUp, insideButton else { return .accessibilityPress }
        return age >= 0 && age <= 0.75 ? .mouseClick : .stale
    }
}
