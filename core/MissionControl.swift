import Foundation

/// "Proxa, mission control" and "show all windows". Mission Control is a view of the whole screen that Proxa
/// cannot read, so nothing may press, type or run a plan step while it is showing. This file holds the
/// grammar, the one route that exists, and the rule. Nothing here reads a screen or acts.
enum MissionControl: Sendable {
    enum Kind: Equatable, Sendable { case allWindows, appWindows, desktop, close }

    /// What was found by reading `/System/Applications/Mission Control.app` on macOS 27.2. Its Info.plist names
    /// the bundle `com.apple.exposelauncher` and marks it as an agent app. Its one executable holds no argument
    /// handling and only three Dock notice names (`com.apple.expose.awake`, `com.apple.showdesktop.awake`,
    /// `com.apple.expose.front.awake`), and its Menu.plist lists only the Dock menu items Show Desktop and Show
    /// Application Windows. No launch argument is documented. So the one public route is to open the bundle with
    /// no argument, which shows all windows. Show Desktop and App Windows have no public route and stay refused.
    static let bundlePath = "/System/Applications/Mission Control.app"
    static let bundleID = "com.apple.exposelauncher"

    enum Route: Equatable, Sendable {
        case open
        case dismiss
        case refused(String)
    }

    static let noDesktopRoute = "Show Desktop has no safe route on this Mac, so I did not do it. Say mission control to see all windows."
    static let noAppWindowsRoute = "App Windows has no safe route on this Mac, so I did not do it. Say mission control to see all windows."
    static let opened = "Mission Control opened. I can’t see inside it, so I will not press or type until you say close mission control."
    static let closed = "I asked Mission Control to close. If it is still showing, press Escape."
    static let pressEscape = "Press Escape to close Mission Control."
    static let unavailable = "I couldn’t open Mission Control."
    static let whileShowing = "Mission Control is showing. Say Proxa, close mission control, or press Escape."
    static let alreadyShowing = "Mission Control is already showing. Say Proxa, close mission control, or press Escape."

    /// Closing opens the launcher again, which toggles the view. That is only ever done on positive evidence that
    /// it is showing, never on a belief. Reading the window list cannot give that evidence (see
    /// `AppCycleFlow.missionEvidence`), so today the answer is to press Escape and nothing is sent.
    static func route(_ kind: Kind, evidence: Bool = false) -> Route {
        switch kind {
        case .allWindows: return .open
        case .close: return evidence ? .dismiss : .refused(pressEscape)
        case .appWindows: return .refused(noAppWindowsRoute)
        case .desktop: return .refused(noDesktopRoute)
        }
    }

    // MARK: Grammar

    private static let all: Set<String> = ["mission control", "show mission control", "open mission control",
                                           "show all windows", "show all my windows"]
    private static let appWindows: Set<String> = ["app windows", "show app windows", "show application windows"]
    private static let desktop: Set<String> = ["show desktop", "show the desktop"]
    private static let close: Set<String> = ["close mission control", "hide mission control", "dismiss mission control",
                                             "exit mission control"]

    /// Exact phrases after the wake name, already normalised. Anything else is a near miss.
    static func parse(_ phrase: String) -> Kind? {
        if all.contains(phrase) { return .allWindows }
        if appWindows.contains(phrase) { return .appWindows }
        if desktop.contains(phrase) { return .desktop }
        if close.contains(phrase) { return .close }
        return nil
    }

    // MARK: The rule

    /// How long Proxa believes it is showing when nothing says otherwise. It cannot see Mission Control, so a
    /// belief that outlives this is dropped, and a dismissed or abandoned view cannot block Proxa for good.
    static let holdSeconds: TimeInterval = 60

    struct Watch: Equatable, Sendable {
        private(set) var openedAt: TimeInterval?

        mutating func opened(at now: TimeInterval) { openedAt = now }
        mutating func cleared() { openedAt = nil }

        /// Stop only forgets the belief. It never opens or toggles anything, so it returns nothing to launch.
        mutating func stopped() { openedAt = nil }

        func showing(at now: TimeInterval) -> Bool {
            guard let openedAt, now >= openedAt else { return false }
            return now - openedAt < MissionControl.holdSeconds
        }
    }

    enum Gate: Equatable, Sendable { case pass, refuse(String) }

    /// A spoken phrase while Mission Control is showing. Only Stop and "close mission control" pass. Saying
    /// "mission control" again is refused so it cannot toggle the view shut by accident.
    static func gate(_ phrase: String, showing: Bool) -> Gate {
        guard showing else { return .pass }
        if Command.parse(phrase) == .stop { return .pass }
        switch parse(Command.normal(phrase)) {
        case .close?: return .pass
        case .allWindows?: return .refuse(alreadyShowing)
        default: return .refuse(whileShowing)
        }
    }

    /// An agent step while Mission Control is showing. Every step is refused, whatever it is.
    static func gate(step: AgentStep.Op, showing: Bool) -> Gate {
        showing ? .refuse(whileShowing) : .pass
    }
}
