import Foundation

/// What decides whether pointing may act. Pure values in, one answer out. Approval is never one of the answers:
/// nothing in this file, and nothing that reads it, can choose Continue on a review card, allow a permission or
/// answer any confirmation. A dwell only ever asks for one press of one control through the executor, which keeps
/// its own tier and card rules.
enum GazeRules {
    // MARK: Pausing

    enum Pause: String, CaseIterable, Sendable {
        case off, resting, ownWindow, reviewCard, setup, systemDialog, secureInput, protectedApp, meeting, typing
    }

    struct Facts: Equatable, Sendable {
        var featureOn = false
        /// The person said "rest" or pressed the pause key, or Proxa has just started.
        var resting = false
        var frontBundle = ""
        var reviewCardShowing = false
        /// Voice setup holds Proxa's panel. Setup takes the keyboard, so dwell never presses meanwhile.
        var setupShowing = false
        var systemDialog = false
        var secureInput = false
        var meetingRecording = false
        var secondsSinceKey = Double.infinity
    }

    /// Proxa's own bundle identifier starts with this, in every build.
    static let ownBundlePrefix = "co.nunik.proxa"

    static func isOwn(_ bundle: String) -> Bool { bundle.lowercased().hasPrefix(ownBundlePrefix) }

    /// Mail and Messages carry a review floor in `RiskTier.assess`. Dwell goes further and never counts down there.
    static let floorBundles = ["com.apple.mail", "com.apple.ichat", "com.apple.messages", "com.apple.mobilesms"]

    /// Proxa itself, a protected app, an app Proxa does not read, and Mail and Messages.
    static func neverRead(_ bundle: String) -> Bool {
        isOwn(bundle) || floorBundles.contains(bundle.lowercased()) || systemPromptHosts.contains(bundle.lowercased()) || !ScreenPrivacy.permits(bundle: bundle, viewOnly: false)
    }

    /// The first reason dwell must rest, or nil. The order is the order of the cases.
    static func pause(_ f: Facts) -> Pause? {
        if !f.featureOn { return .off }
        if f.resting { return .resting }
        if isOwn(f.frontBundle) { return .ownWindow }
        if f.reviewCardShowing { return .reviewCard }
        if f.setupShowing { return .setup }
        if f.systemDialog { return .systemDialog }
        if f.secureInput { return .secureInput }
        if neverRead(f.frontBundle) { return .protectedApp }
        if f.meetingRecording { return .meeting }
        if f.secondsSinceKey.isNaN || f.secondsSinceKey < GazeSettings.typingQuiet { return .typing }
        return nil
    }

    /// The ring is drawn only when nothing above rests dwell, so it is never over a protected or never read app.
    static func mayShowRing(_ f: Facts) -> Bool { pause(f) == nil }

    // MARK: Eligibility

    /// What the dwell may know about the window the control is in.
    struct Screen: Equatable, Sendable {
        var bundle = ""
        var windowOnly = false
        var partial = false
        /// An alert, a sheet or a dialog is the window the control is in.
        var inDialog = false
        var secureInput = false
    }

    /// A dwell may press only what the existing rules press without a card for a spoken press of that same
    /// named control: a native button, option or tab with an Accessibility source, one of the fixed navigation
    /// names, a name no other control in the window shares, and a name that carries no risk. Everything else
    /// stops at "ready". Nothing in a protected or never read app, in Proxa itself, under secure input or in a
    /// window the controls of which were not read is counted down at all.
    static func eligibility(_ t: GazeTarget, in screen: Screen) -> GazeEligibility {
        if neverRead(screen.bundle) || screen.secureInput || screen.windowOnly || !t.enabled { return .never }
        if screen.inDialog || screen.partial { return .readyOnly }
        if t.source != .ax || t.duplicated || t.label.isEmpty { return .readyOnly }
        if ![.button, .radio, .tab].contains(t.role) { return .readyOnly }
        // The same tier as a spoken press: the words alone, and the words on a control that acts when pressed.
        if t.labelRisk != .read || RiskTier.label(t.label) != .read { return .readyOnly }
        if RiskTier.label(t.label, role: t.role.rawValue) != .read { return .readyOnly }
        if !DirectControl.navigationLabels.contains(t.label.lowercased()) { return .readyOnly }
        return .press
    }

    /// Whether Proxa may even look at the screen to find a target.
    static func mayRead(bundle: String) -> Bool { !neverRead(bundle) }

    /// Whether the front window asks a question and waits: the executor's rule (`NumberOverlay.isDialog`, which
    /// covers dialogs, system dialogs, floating windows, modal windows and any window with a default or cancel
    /// button), plus a sheet, and any failed read. Dwell never counts down in one.
    static func isDialog(subrole: String, role: String, modal: Bool, sheets: Int, defaultButton: Bool,
                         cancelButton: Bool, readFailed: Bool) -> Bool {
        if readFailed || sheets > 0 || role == "AXSheet" || subrole == "AXSheet" { return true }
        return NumberOverlay.isDialog(subrole: subrole, modal: modal, defaultButton: defaultButton, cancelButton: cancelButton)
    }

    /// The hosts of system permission and authorisation prompts, and the lock screen. Nothing here is read, no
    /// ring is drawn over them and no "ready" or confirm exists for them. Confirmed on a Mac by reading each
    /// bundle's Info.plist, except SecurityAgent, whose identifier is the documented one.
    static let systemPromptHosts: Set<String> = [
        "com.apple.usernotificationcenter", "com.apple.coreservices.uiagent", "com.apple.tcc.authorizationpromptservice",
        "com.apple.universalaccesscontrol", "com.apple.securityagent", "com.apple.screencaptureui",
        "com.apple.loginwindow", "com.apple.screensaver.engine", "com.apple.accessibilityuiserver"
    ]

    /// Who owns a spoken line. With the dwell key off (or outside Self Drive) no word of the old grammar changes
    /// owner: "click that" and "press that" go where they went before this feature, to the highlight flow, whose
    /// own answer ("Ask where a button is first") stands. With dwell on, the pointer takes "click that" and
    /// "press that" only when no highlight offers a click and none did in the last few seconds, so a late
    /// "click that" never presses what happens to be under the pointer. Rest and resume are claimed only with
    /// dwell on. "Confirm" is always claimed with dwell on, and answers "Nothing is ready to confirm." when
    /// nothing is, so the word never reaches the planner.
    enum Route: Equatable, Sendable {
        case highlight, gaze(Spoken), other
    }

    /// How long after a highlight's offer ends that "click that" is still the highlight flow's.
    static let leaseGrace = 5.0

    static func route(_ raw: String, highlightOffered: Bool, recentlyOffered: Bool = false, dwellOn: Bool,
                      selfDrive: Bool = true, questionPending: Bool = false) -> Route {
        if dwellOn, selfDrive, let addressed = Drive.addressed(raw), Drive.validWake(raw), let spoken = Spoken.parse(addressed) {
            switch spoken {
            case .clickThat, .pressThat: if !highlightOffered && !recentlyOffered { return .gaze(spoken) }
            case .rest, .resume: return .gaze(spoken)
            // A question the planner asked is waiting for its answer. That answer wins, so "confirm" is not
            // taken from it. Without one, "confirm" is always the pointer's.
            case .confirm: if !questionPending { return .gaze(spoken) }
            }
        }
        if HighlightRequest.parse(raw, duringHighlight: highlightOffered) != nil { return .highlight }
        return .other
    }

    /// The decision the executor applies to a step that a dwell began. A step that would need a card, or that is
    /// a wide step, is refused before any card shows.
    static func refusesWithoutCard(noCard: Bool, wideReview: Bool, risk: RiskTier) -> Bool {
        noCard && (wideReview || risk >= .consequential)
    }

    // MARK: Words

    /// Said after the wake name. Exact, like every fixed command: anything else is nil.
    enum Spoken: Equatable, Sendable {
        case clickThat, pressThat, rest, resume, confirm

        static func parse(_ raw: String) -> Spoken? {
            guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
            switch Command.normal(raw) {
            case "click that": return .clickThat
            case "press that": return .pressThat
            case "rest dwell", "pause dwell": return .rest
            case "resume dwell": return .resume
            case "confirm": return .confirm
            default: return nil
            }
        }
    }

    /// Phrases the help list shows, each parsed by `Spoken.parse`.
    static let listed = ["click that", "press that", "rest dwell", "resume dwell"]

    static let readySentence = "Say Proxa confirm, or press your confirm key"
    /// Names the confirm key only when it could be registered, so the words never promise a key that is not there.
    static func readySentence(confirmKey: Bool) -> String { confirmKey ? readySentence : "Say Proxa confirm" }
    static let changed = "That changed. Look at it again."
    static let noTarget = "I can’t tell which control you mean. Hold the pointer on one control and say it again."
    static let nothingThere = "There is no control under the pointer. Hold it on a control and say it again."
    static let dialogNow = "A dialog is open. Dwell does not press there."
    static let nothingReady = "Nothing is ready to confirm."
    static let dwellOff = "Dwell to click is off. You can turn it on in Settings, Experimental."
    static let rested = "Dwell is resting. Say Proxa, resume dwell."
    static let resumed = "Dwell is on."
    static let notRested = "Dwell was not resting."
    static let neverPress = "Dwell never presses this. Use your voice."

    static func resting(_ why: Pause) -> String {
        switch why {
        case .off: return "Dwell is off."
        case .resting: return "Dwell is resting."
        case .ownWindow: return "Dwell is resting while Proxa is in front."
        case .reviewCard: return "Dwell is resting while a review card is up."
        case .setup: return "Dwell is resting while Voice setup is open."
        case .systemDialog: return "Dwell is resting while a system dialog is up."
        case .secureInput: return "Dwell is resting while you type a password."
        case .protectedApp: return "Dwell is resting in this app, to keep it private."
        case .meeting: return "Dwell is resting during a meeting."
        case .typing: return "Dwell is resting while you type."
        }
    }

    // MARK: Ring

    /// What the ring shows and says. Colour is never the only signal: the countdown is a shape that fills,
    /// and the state is also text for VoiceOver.
    enum Ring {
        /// Black on white, in both directions, which is 21 to 1, above the 7 to 1 asked for.
        static let ink: UInt32 = 0x000000
        static let halo: UInt32 = 0xFFFFFF

        static func luminance(_ hex: UInt32) -> Double {
            func channel(_ v: UInt32) -> Double {
                let c = Double(v) / 255.0
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            let r = channel((hex >> 16) & 0xFF), g = channel((hex >> 8) & 0xFF), b = channel(hex & 0xFF)
            return 0.2126 * r + 0.7152 * g + 0.0722 * b
        }

        static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
            let la = luminance(a), lb = luminance(b)
            return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
        }

        /// With Reduce Motion on, the fill steps in quarters instead of growing smoothly.
        static func shown(_ progress: Double, reduceMotion: Bool) -> Double {
            guard progress.isFinite else { return 0 }
            let p = min(1, max(0, progress))
            guard reduceMotion else { return p }
            return (p * 4).rounded(.down) / 4
        }

        static func text(label: String, state: GazeDwell.Phase, progress: Double, eligibility: GazeEligibility,
                         confirmKey: Bool = true) -> String {
            let name = label.isEmpty ? "unnamed control" : label
            switch state {
            case .counting:
                let percent = Int((min(1, max(0, progress)) * 100).rounded())
                let verb = eligibility == .press ? "Pressing" : "Getting ready on"
                let percentText: String = String(percent)
                let parts: [String] = [verb, " ", name, ", ", percentText, " percent. Move away to cancel."]
                return parts.joined()
            case .ready:
                let parts: [String] = [name, " is ready. ", readySentence(confirmKey: confirmKey), "."]
                return parts.joined()
            case .pressed: return "Pressed " + name + "."
            case .disarmed, .waiting, .idle: return name
            }
        }
    }
}

/// The calibration free check on the Head and eye pointer page. It only reports whether the pointer reaches each
/// corner of the main display. It changes nothing and stores nothing.
enum GazeCorners {
    enum Corner: String, CaseIterable, Sendable {
        case topLeft = "Top left", topRight = "Top right", bottomLeft = "Bottom left", bottomRight = "Bottom right"
    }

    /// Distance, in points, within which the pointer counts as at a corner.
    static let reach = 24.0

    /// `screen` and `point` share one coordinate space and one origin. Which end is up does not matter here.
    static func corner(of point: CGPoint, in screen: CGRect, within: Double = reach) -> Corner? {
        guard point.x.isFinite, point.y.isFinite, screen.width > 0, screen.height > 0,
              screen.width.isFinite, screen.height.isFinite else { return nil }
        let reachX = CGFloat(within), reachY = CGFloat(within)
        let left = point.x - screen.minX <= reachX, right = screen.maxX - point.x <= reachX
        let low = point.y - screen.minY <= reachY, high = screen.maxY - point.y <= reachY
        guard point.x >= screen.minX, point.x <= screen.maxX, point.y >= screen.minY, point.y <= screen.maxY else { return nil }
        if left && high { return .topLeft }
        if right && high { return .topRight }
        if left && low { return .bottomLeft }
        if right && low { return .bottomRight }
        return nil
    }

    struct Progress: Equatable, Sendable {
        private(set) var reached: Set<Corner> = []

        mutating func feed(_ point: CGPoint, in screen: CGRect) {
            if let found = GazeCorners.corner(of: point, in: screen) { reached.insert(found) }
        }

        var complete: Bool { reached.count == Corner.allCases.count }
        var missing: [Corner] { Corner.allCases.filter { !reached.contains($0) } }

        var summary: String {
            if complete { return "Your pointer reached all four corners." }
            let names = missing.map { $0.rawValue.lowercased() }.joined(separator: ", ")
            if reached.isEmpty { return "Move your pointer to each corner of the screen." }
            return "Not reached yet: " + names + "."
        }
    }
}
