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

/// What is known about the window a page came from. Chrome does not say when a window is private, so a browser
/// window is `.unknown` and never `.ordinary`; only a state that was positively confirmed may be `.ordinary`.
enum PagePrivacy: Equatable, Sendable { case ordinary, privateWindow, unknown }

/// The answer from the preview card.
enum CloudDecision: Equatable, Sendable {
    case cancel
    /// Send this request: no page text.
    case send
    /// Send the variant that carries the first 80 characters of the page. Only ever from a tick on the card.
    case sendWithPageLead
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
    /// The app the task started in is still the front app. The card never takes the front, so this stays true
    /// through the click unless the person really changed app.
    var originFront = true
    /// The person clicked Send on the preview for this request.
    var approved = false
}

enum CloudGate {
    /// Everything except the click: the cloud planner may be offered, and its preview card may be shown.
    static func mayAsk(_ c: CloudConditions) -> Bool {
        c.purpose == .agentPlan && c.switchOn && c.keyPresent && !c.neverOn &&
            (!c.localAvailable || c.explicit) && !c.meetingLive && !c.protectedApp && !c.privateWindow && c.authorised && c.originFront
    }

    /// The only condition under which a request may leave the Mac.
    static func permits(_ c: CloudConditions) -> Bool { mayAsk(c) && c.approved }

    /// After the click: the same request, the same purpose and wish, and every condition still true, with the
    /// origin app still in front. `asked` is what held when the card was shown.
    static func holdsAfterClick(asked: CloudConditions, now: CloudConditions) -> Bool {
        permits(now) && now.purpose == asked.purpose && now.explicit == asked.explicit && now.localAvailable == asked.localAvailable
    }

    /// Whether the start of a page may even be offered on the card. All of it: the goal asks to read or summarise
    /// the page (decided from the spoken goal alone), a start of the page exists, and the window is positively known
    /// to be an ordinary one. A private window and an unknown state both refuse. The offer is still only a tick box
    /// on the card for this one request, off until the person ticks it, and it is asked again after the click.
    static func mayOfferPageLead(goal: String, privacy: PagePrivacy, leadPresent: Bool) -> Bool {
        leadPresent && privacy == .ordinary && PageText.asksToReadOrSummarise(goal)
    }

    /// Whether the phrase may be stripped from the goal at all. Key off means no difference: nothing changes
    /// unless the cloud switch is effectively on and the never switch is off.
    static func mayConsiderCloud(switchOn: Bool, never: Bool) -> Bool { switchOn && !never }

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

/// Where a click on the preview card came from. Only a real, fresh, human mouse click on the Send button counts.
/// Speech, screen text, the keyboard, an Accessibility press, a synthetic pointer event, a click that began
/// before the card had been up long enough, and a stale event never approve.
enum CloudApprovalSource: Equatable, Sendable {
    case mouseClick, keyboard, accessibilityPress, speech, screenText, stale, tooEarly, synthetic
}

/// One mouse or key event, reduced to what the rule needs. `userData` is the event's `eventSourceUserData`
/// (PointerDriver marks its own events with a non zero value; real hardware events carry 0). `hidSource` is
/// true when the event's source state is the HID system state.
struct CloudClickSample: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case mouseDown, mouseUp, key, other }
    var kind: Kind
    var time: Double
    var inside: Bool
    var userData: Int64
    var hidSource: Bool
}

enum CloudApprovalRule {
    /// Send is disabled for this long after the card appears, and no click that started earlier counts.
    static let delay = 0.8
    /// The release must be at most this old when the action runs.
    static let maxAge = 0.75

    static func grants(_ source: CloudApprovalSource) -> Bool { source == .mouseClick }

    static func sendEnabled(shownAt: Double, now: Double) -> Bool { now >= shownAt + delay }

    /// `down` is the last mouse down seen on the button, `up` the event that ran the action (nil for a press
    /// with no event at all), `now` the current system uptime and `shownAt` when the card appeared.
    static func source(shownAt: Double, now: Double, down: CloudClickSample?, up: CloudClickSample?) -> CloudApprovalSource {
        guard let up else { return .accessibilityPress }
        if up.kind == .key { return .keyboard }
        guard up.kind == .mouseUp, up.inside, let down, down.kind == .mouseDown, down.inside else { return .accessibilityPress }
        guard down.userData == 0, up.userData == 0, down.hidSource, up.hidSource else { return .synthetic }
        guard down.time >= shownAt + delay, up.time >= shownAt + delay, up.time >= down.time else { return .tooEarly }
        let age = now - up.time
        return age >= 0 && age <= maxAge ? .mouseClick : .stale
    }
}
