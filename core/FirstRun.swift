import Foundation

/// The pages of the first run, in order. Eight numbered steps and a closing page.
enum FirstRunPage: String, CaseIterable, Equatable {
    case welcome, voiceAccess, accessibility, screenRecording, sayName, stopPractice, brain, alwaysOn, done

    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    /// The numbered steps. The closing page is not one of them.
    static var stepCount: Int { allCases.count - 1 }
    var previous: FirstRunPage? { index == 0 ? nil : Self.allCases[index - 1] }
    var following: FirstRunPage? { index + 1 < Self.allCases.count ? Self.allCases[index + 1] : nil }

    var progress: String {
        self == .done ? "All done" : "Step \(index + 1) of \(Self.stepCount)"
    }

    /// The permission this page asks about, for the three permission pages.
    var permission: PermissionKind? {
        switch self {
        case .voiceAccess: .microphone
        case .accessibility: .accessibility
        case .screenRecording: .screenRecording
        default: nil
        }
    }

    var isPractice: Bool { self == .sayName || self == .stopPractice }
}

/// Everything a person can do on a page, by any input. A spoken word, a button, a key and a switch row all
/// mean one of these, so the three ways of working cannot drift apart.
enum FirstRunControl: String, CaseIterable, Equatable {
    case next, back, skip, repeatPage, yes, no, allow, notNow, stop
    /// Visible controls only. No spoken word means any of these.
    case startPractice, listen, checkAgain, openSettings, finish

    var title: String {
        switch self {
        case .next: "Next"
        case .back: "Back"
        case .skip: "Skip"
        case .repeatPage: "Repeat"
        case .yes: "Yes"
        case .no: "No"
        case .allow: "Allow"
        case .notNow: "Not now"
        case .stop: "Stop"
        case .startPractice: "Start practice"
        case .listen: "Answer by voice"
        case .checkAgain: "Check again"
        case .openSettings: "Open Settings"
        case .finish: "Finish"
        }
    }

    /// The spoken answers. Exactly eleven words, each one whole utterance, with or without "Proxa" first.
    /// "finish" is here because the last page asks for it.
    static let spokenWords: [(words: String, control: FirstRunControl)] = [
        ("next", .next), ("continue", .next), ("back", .back), ("skip", .skip), ("repeat", .repeatPage),
        ("yes", .yes), ("no", .no), ("allow", .allow), ("not now", .notNow), ("stop", .stop), ("finish", .finish)
    ]

    static func spoken(_ text: String) -> FirstRunControl? {
        var words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.first == "proxa" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        let phrase = words.joined(separator: " ")
        return spokenWords.first(where: { $0.words == phrase })?.control
    }

    /// The keyboard equivalent when the control is not the primary one.
    var keyHint: String {
        switch self {
        case .next, .allow, .startPractice, .finish: "Command Return"
        case .yes: "Command Y"
        case .no, .notNow, .skip: "Command ]"
        case .back: "Command ["
        case .repeatPage: "Command R"
        case .listen: "Option Space"
        case .checkAgain: "Command K"
        case .openSettings: "Command O"
        case .stop: "Option Escape"
        }
    }
}

/// One control as a page offers it right now.
struct FirstRunAction: Equatable {
    let control: FirstRunControl
    let title: String
    let hint: String
    /// The one Return activates. Never a choice that turns something on.
    let primary: Bool
    /// A key in place of the usual one, used when a global shortcut could not be registered.
    var keyOverride: String? = nil

    /// The keyboard equivalent, as words. Return is the primary action. Option Escape is Stop and is never reused.
    var key: String {
        if let keyOverride { return keyOverride }
        return control == .stop ? "Option Escape" : (primary ? "Return" : control.keyHint)
    }
}

/// What the person can still be waiting on while a capture is open. A capture is one utterance and is only
/// ever opened by a visible control or the main key.
enum FirstRunCapture: Equatable { case answer, name, stop }

/// What the native side must do. None of these carries a command to run, and none grants anything: a permission
/// effect only opens the system's own prompt or Settings pane.
enum FirstRunEffect: Equatable {
    case speak(String)
    /// Open the system prompt for this permission, or its Settings pane when macOS will not ask again.
    case openPrompt(PermissionKind)
    case openSettings(PermissionKind)
    case recheckPermissions
    case openCapture(FirstRunCapture)
    case startStopDemo
    /// The real Stop path, exactly as the toolbar Stop runs it.
    case haltEverything
    case setWake(Bool)
    case setLogin(Bool)
    /// Read the always listening switch and the login item back from the system, then call `switchesRead`.
    case readSwitches
    case save
    case close(FirstRunExit)
}

enum FirstRunExit: Equatable { case completed, leftSetup }

enum FirstRunOutcome: String, Equatable { case completed, skipped, declined }

/// What is written to disk so quitting mid run resumes at the same page. Only the page and what was skipped.
/// A grant is never stored: it is read live every time.
struct FirstRunSaved: Equatable, Codable {
    var page: String
    var outcomes: [String: String]
}

/// Facts the pages state. Nothing here is looked up by the first run.
struct FirstRunFacts: Equatable {
    /// Installed local model names, or nil when nobody pressed "Check for local Ollama" (Proxa never looks by itself).
    var localModels: [String]?
    /// Whether Proxa reads aloud, so the Stop demo speaks its count.
    var speechOn = false
    /// The Settings switch "Read creative app controls visually" (`proxa.learning.vision`). Screen Recording is
    /// only needed while it is on.
    var visionOn = false
    /// The global shortcuts macOS would not register, by name ("Option Space", "Option Escape").
    var failedShortcuts: [String] = []

    init(localModels: [String]? = nil, speechOn: Bool = false, visionOn: Bool = false, failedShortcuts: [String] = []) {
        self.localModels = localModels
        self.speechOn = speechOn
        self.visionOn = visionOn
        self.failedShortcuts = failedShortcuts
    }

    var mainKeyWorks: Bool { !failedShortcuts.contains(FirstRun.mainKeyName) }
    var stopKeyWorks: Bool { !failedShortcuts.contains(FirstRun.stopKeyName) }
}

/// The two switches the always on page asks about, as the system reports them after any change. The page states
/// these, never what was last chosen.
struct FirstRunSwitches: Equatable {
    /// The stored switch. A no turns this off whenever it is on, whether or not the listener is armed.
    var wake: Bool
    var login: LoginItemState
    /// Whether the listener is armed and listening now. Only this is said as "on".
    var listening: Bool
    /// Whether this Mac can recognise speech on device, which the listener needs.
    var onDevice: Bool

    init(wake: Bool = false, login: LoginItemState = .off, listening: Bool? = nil, onDevice: Bool = true) {
        self.wake = wake
        self.login = login
        self.listening = wake && (listening ?? onDevice)
        self.onDevice = onDevice
    }

    /// Off, on, or switched on but not listening, with the reason when it is known.
    var wakeWords: String {
        if !wake { return "off" }
        if listening { return "on" }
        if !onDevice { return "switched on, but not listening, because on-device speech recognition is not available on this Mac" }
        return "switched on, but not listening yet"
    }

    var loginWords: String {
        switch login {
        case .on: return "on"
        case .requiresApproval: return "waiting, because macOS needs your approval in Login Items"
        case .off, .notFound: return "off"
        }
    }

    /// "Always listening: off. Open at login: off." The same words on the always on page and the last page.
    var summary: String { "Always listening: \(wakeWords). Open at login: \(loginWords)." }
}

/// Why a capture on a setup page ended with nothing usable. Read from the capture's own report line, so the page
/// says the real reason instead of "I did not hear an answer".
enum FirstRunCaptureFailure: Equatable {
    case nothingHeard, noInput, englishMissing, accessOff, couldNotStart

    /// The capture's report line, as `Voice` writes it. Anything unknown is treated as nothing heard.
    static func from(_ report: String) -> FirstRunCaptureFailure {
        let line = report.lowercased()
        if line.contains("input device") { return .noInput }
        if line.contains("could not start the microphone") { return .couldNotStart }
        if line.contains("offline english") { return .englishMissing }
        for phrase in ["microphone access", "speech access", "microphone blocked", "speech blocked", "voice access changed", "restricted"]
            where line.contains(phrase) { return .accessOff }
        return .nothingHeard
    }

    var sentence: String {
        switch self {
        case .nothingHeard: return "Nothing was heard."
        case .noInput: return "No microphone was found. Check Sound input in System Settings, then try again."
        case .couldNotStart: return "The microphone could not start. Check Sound input in System Settings, then try again."
        case .englishMissing: return "Offline English speech is not ready on this Mac. Turn on Dictation in System Settings, under Keyboard, so English downloads, then try again."
        case .accessOff: return "Microphone or speech access is off. Step 2 of setup asks for it again."
        }
    }
}

/// The first run as an ordered state machine. Pure: no timers, audio, windows or permissions. The native side
/// feeds it presses, spoken text, timeouts and permission readings, and does what the effects say.
///
/// Rules the tests hold it to:
/// - A permission page completes only when the live reading says granted, or the person declines. No spoken
///   word, text on screen or timeout counts as a grant, and declining is recorded as declining.
/// - A spoken word on a permission page can only open the system prompt (after "allow"). The grant is the
///   person's own action in the system dialog. A reading never prompts: the one follow up is the speech prompt,
///   from the answer to the person's own Allow on the voice page while that page shows.
/// - A timeout repeats the page once and then waits in silence. It never advances and never grants.
/// - Practice starts only from a visible control or the main key. Spoken words never start a microphone.
/// - The always on page states the switches as the system reports them, and "on" only while the listener is
///   armed. No, Skip and Keep it off turn a switch off when it is on. Next leaves it as it is.
/// - Nothing here can reach a Drive command. The only effects are the ones listed above.
struct FirstRun: Equatable {
    enum AlwaysOnStep: Equatable { case wake, login, answered }
    /// What the always on page last asked the system to do, so the read back can be said truthfully.
    enum SwitchAnswer: Equatable { case wake(Bool), login(Bool), skipBoth }

    static let mainKeyName = "Option Space"
    static let stopKeyName = "Option Escape"
    /// The Settings switch that needs Screen Recording, by its label.
    static let visionSetting = "Read creative app controls visually"
    /// What the status line and announcement say when Stop closes setup.
    static let closedByStopLine = "Setup closed. Choose Voice setup in the Proxa menu to continue."

    private(set) var page: FirstRunPage = .welcome
    private(set) var outcomes: [FirstRunPage: FirstRunOutcome] = [:]
    private(set) var permissions: PermissionSnapshot
    private(set) var facts: FirstRunFacts
    private(set) var switches: FirstRunSwitches
    private(set) var message = ""
    private(set) var name = NamePractice()
    private(set) var stop = StopPractice()
    private(set) var capture: FirstRunCapture?
    private(set) var alwaysOn = AlwaysOnStep.wake
    /// Chosen on in this run and not undone since. The page never shows these: it shows `switches`.
    private(set) var wakeChosen = false
    private(set) var loginChosen = false
    private(set) var exit: FirstRunExit?
    private var idleRepeats = 0
    /// The person's own Allow opened the microphone window on the voice page, and its answer has not come back
    /// yet. Only that answer (`allowAnswered`) may then ask macOS about speech. Cleared on any close or Stop.
    private(set) var askedVoice = false
    private var pendingAnswer: SwitchAnswer?

    var finished: Bool { exit != nil }
    var voiceReady: Bool { permissions.microphone && permissions.speech }
    /// Screen Recording is needed only while the vision switch is on.
    var screenNeeded: Bool { facts.visionOn }

    init(permissions: PermissionSnapshot, facts: FirstRunFacts = FirstRunFacts(), switches: FirstRunSwitches = FirstRunSwitches(),
         resuming saved: FirstRunSaved? = nil) {
        self.permissions = permissions
        self.facts = facts
        self.switches = switches
        if let saved, let resumed = FirstRunPage(rawValue: saved.page) { page = resumed }
        if let saved {
            for (key, value) in saved.outcomes {
                if let key = FirstRunPage(rawValue: key), let value = FirstRunOutcome(rawValue: value) { outcomes[key] = value }
            }
        }
        message = spoken
    }

    var saved: FirstRunSaved {
        var map: [String: String] = [:]
        for (key, value) in outcomes { map[key.rawValue] = value.rawValue }
        return FirstRunSaved(page: page.rawValue, outcomes: map)
    }

    // MARK: Wording that depends on what works

    /// "Press Return, or say next" while Proxa can hear, "Press Return" while it cannot.
    private func returnOr(_ word: String) -> String {
        voiceReady ? "Press Return, or say \(word)," : "Press Return"
    }

    /// "say not now" while Proxa can hear, "choose Not now" while it cannot.
    private func sayOr(_ word: String, _ title: String) -> String {
        voiceReady ? "say \(word)" : "choose \(title)"
    }

    /// How to bring setup back after System Settings opens.
    var comeBack: String {
        facts.mainKeyWorks ? "Press \(Self.mainKeyName) to come back here." : "Choose Voice setup in the Proxa menu to come back here."
    }

    /// Plain lines about any global shortcut that could not be registered, and what still works instead.
    var shortcutNotes: [String] {
        var lines: [String] = []
        if !facts.mainKeyWorks {
            lines.append("\(Self.mainKeyName) could not be set up, so it does nothing. Another app may use it. Use the buttons on this page, Return, Space for one switch scanning, or Answer by voice.")
        }
        if !facts.stopKeyWorks {
            lines.append("\(Self.stopKeyName) could not be set up outside Proxa. Stop still works: the Stop button, the word Stop, or your switch.")
        }
        return lines
    }

    // MARK: What each page says

    /// What is spoken when the page opens and when it is repeated.
    var spoken: String {
        switch page {
        case .welcome:
            return "Welcome to Proxa. This takes a few minutes, and you can do all of it by voice, keyboard or one switch. Your microphone is off until you start it. \(returnOr("next")) to begin, or \(sayOr("skip", "Skip setup")) to leave setup. Press Space to scan with one switch. Stop always works."
        case .voiceAccess:
            if voiceReady { return "Microphone and speech recognition are allowed. \(returnOr("next")) to go on." }
            return "Proxa needs the microphone and speech recognition to hear you. Press Return and macOS asks you in its own window. Proxa notices your answer, or choose Check again. Or choose Not now to go on without voice."
        case .accessibility:
            if permissions.accessibility { return "Desktop control is allowed. \(returnOr("next")) to go on." }
            return "Optional. Accessibility lets Proxa press controls in other apps. \(returnOr("allow")) and macOS opens System Settings, where you choose. \(comeBack) Proxa notices the change, or choose Check again. Or \(sayOr("not now", "Not now"))."
        case .screenRecording:
            if permissions.screenRecording { return "Screen reading is allowed. \(returnOr("next")) to go on." }
            if !screenNeeded {
                return "Screen Recording is not needed now. Proxa uses it only when \(Self.visionSetting) is on in Settings. \(returnOr("next")) to go on."
            }
            return "Optional. Screen Recording lets Proxa read controls that apps do not name, because \(Self.visionSetting) is on. \(returnOr("allow")) and macOS asks you. Proxa notices your answer, or choose Check again. Or \(sayOr("not now", "Not now"))."
        case .sayName:
            return voiceReady ? "Practise the name. Choose Start practice, then say Proxa. Do this three times. Say skip to leave it for now." :
                "Name practice needs the microphone and speech recognition. Choose Back to allow them, or choose Skip practice."
        case .stopPractice:
            return voiceReady ? "Practise Stop. Choose Start practice. A slow count begins. Say Stop, press Option Escape or use your switch. Do it twice. Stop always works, even in the middle of a sentence." :
                "Stop practice needs the microphone and speech recognition to practise by voice. Choose Back to allow them, or choose Skip practice. Option Escape and your switch always stop Proxa."
        case .brain:
            return "Here is what thinks for Proxa. Everything runs on this Mac. The cloud is optional and off. \(returnOr("next")) to go on."
        case .alwaysOn:
            switch alwaysOn {
            case .wake:
                let choice = voiceReady ? " Say yes or no." : ""
                if switches.wake {
                    return "Optional. Always listening is \(switches.wakeWords) now. Do you want to keep it on?\(choice) Press Return to turn it off."
                }
                return "Optional. Always listening is off. Do you want Proxa to listen for its name all day?\(choice) No is the default. Press Return to keep it off."
            case .login:
                let choice = voiceReady ? " Say yes or no." : ""
                if switches.login.switchIsOn {
                    return "Optional. Open Proxa when you log in is \(switches.loginWords). Do you want to keep it?\(choice) Press Return to turn it off."
                }
                return "Optional. Open Proxa when you log in is off. Do you want it on?\(choice) No is the default. Press Return to keep it off."
            case .answered:
                return "Both choices are made. \(switches.summary) \(returnOr("next")) to go on."
            }
        case .done:
            if voiceReady { return "You are set. Here are five things to say first. Press Return, or say finish, to start." }
            return "You are set. Here are five commands for when voice is allowed. Press Return to finish."
        }
    }

    /// The lines shown under the title.
    var shown: [String] {
        shortcutNotes + pageLines
    }

    private var pageLines: [String] {
        switch page {
        case .welcome:
            return ["Use your voice to open apps, search the web and write on your Mac.",
                    "Your microphone is off. It opens only when you choose a control or press the main key, and it closes when you stop.",
                    "Your Mac processes your voice on this Mac. Practice never controls your apps.",
                    "One switch: press Space to start scanning. Space then chooses the highlighted control. Use one switch does the same.",
                    "Stop always works: the Stop button, Option Escape, a switch, or the word Stop."]
        case .voiceAccess:
            return ["Proxa asks macOS for Microphone and Speech Recognition, one after the other. You choose in the macOS window. Proxa cannot choose for you, and nothing here counts as allowed until macOS says so.",
                    "Proxa notices your answer within a second or two. Check again reads it at once.",
                    "Without them Proxa cannot hear you. Keyboard and switch still work."]
        case .accessibility:
            return ["Accessibility lets Proxa see and press controls in other apps. You allow it in System Settings and can turn it off there any time.",
                    "System Settings opens in front. \(comeBack)",
                    "Skipping is fine. Proxa can then listen and write, but cannot act in other apps."]
        case .screenRecording:
            if !screenNeeded && !permissions.screenRecording {
                return ["Screen Recording lets Proxa read controls that an app does not name. Proxa uses it only when \(Self.visionSetting) is on in Settings, and that is off.",
                        "Nothing is asked for here. If you turn that setting on later, Proxa asks then."]
            }
            return ["Screen Recording lets Proxa read controls that an app does not name, because \(Self.visionSetting) is on in Settings. Pictures stay on this Mac.",
                    "If macOS sends you to System Settings: \(comeBack)",
                    "Skipping is fine. Proxa still uses the names apps give their controls. After allowing it, quit and reopen Proxa."]
        case .sayName:
            return ["Say Proxa once each time you start. Proxa judges it the way it would for always listening, and shows heard or not heard.",
                    "Nothing you say here runs a command.",
                    NamePractice.fixedNameNote]
        case .stopPractice:
            return [StopPractice.explanation,
                    "The demo only counts. It does nothing else. It repeats until Stop works twice.",
                    facts.speechOn ? "Speech is on, so the demo says each number." : "Speech is off, so the demo shows each number without speaking."]
        case .brain:
            return brainLines
        case .alwaysOn:
            return alwaysOnLines
        case .done:
            var lines = ["Drive is how you use these. Choose Finish, then Start Drive, then say Proxa and one of these."]
            if facts.mainKeyWorks {
                lines.append("Or, without Drive, press \(Self.mainKeyName) once and say one of these.")
            }
            return lines + FirstRunDone.phrases().map { "Say: " + $0 }
        }
    }

    private var brainLines: [String] {
        var lines = ["On this Mac. Speech is recognised on this Mac only. Proxa plans with the Apple on-device model first. Nothing leaves this Mac for that."]
        if let models = facts.localModels {
            lines.append(models.isEmpty ? "No local model is installed. Proxa works without one." :
                "A local model is installed: " + models.prefix(3).joined(separator: ", ") + ". You choose it in Settings, Experimental.")
        } else {
            lines.append("Local model: Proxa has not looked. It checks for one on your own Mac only when you press Check for local Ollama in Settings.")
        }
        lines.append("Cloud: optional and off. Nothing is sent unless you turn on Ask Claude (cloud) in Settings, add your own key, and click Send on a preview each time.")
        return lines
    }

    private var alwaysOnLines: [String] {
        let wake = ExperimentalFlags.flag("proxa.wake.listen")
        var lines: [String] = []
        lines.append("Always listen for Proxa. Now \(switches.wakeWords). " + (wake?.summary ?? ""))
        lines.append("Risk. " + (wake?.risk ?? ""))
        lines.append(LoginOffer.title + ". " + (switches.login.switchIsOn ? "On" : "Off") + " now. " + LoginOffer.detail)
        lines.append("No, Keep it off and Skip turn a switch off when it is on. Next leaves a switch as it is. You can change both later in Settings.")
        return lines
    }

    /// The spoken words this page accepts.
    var accepted: [FirstRunControl] {
        switch page {
        case .welcome: [.next, .skip, .repeatPage, .stop]
        case .voiceAccess, .accessibility, .screenRecording: [.allow, .notNow, .next, .back, .repeatPage, .stop]
        case .sayName, .stopPractice: [.next, .back, .skip, .repeatPage, .stop]
        case .brain: [.next, .back, .repeatPage, .stop]
        case .done: [.finish, .next, .back, .repeatPage, .stop]
        case .alwaysOn: [.yes, .no, .next, .back, .skip, .repeatPage, .stop]
        }
    }

    /// What makes the page complete, in words.
    var completion: String {
        switch page {
        case .welcome: return "Next, or Skip setup to leave."
        case .voiceAccess: return "Microphone and Speech Recognition allowed in macOS, then Next. Or Not now."
        case .accessibility: return "Accessibility allowed in macOS, then Next. Or Not now."
        case .screenRecording:
            return screenNeeded ? "Screen Recording allowed in macOS, then Next. Or Not now." : "Next. Nothing is needed here while \(Self.visionSetting) is off."
        case .sayName: return "Heard \(NamePractice.needed) times, then Next. Or Skip."
        case .stopPractice: return "Stop worked \(StopPractice.needed) times, then Next. Or Skip."
        case .brain: return "Next."
        case .alwaysOn: return "Both questions answered. Next leaves a switch as it is, and a no turns it off."
        case .done: return "Finish."
        }
    }

    /// What a timeout does, the same on every page.
    static let timeoutRule = "Repeats the page once, then waits in silence. It never moves on and never allows anything."

    // MARK: Controls offered now

    var actions: [FirstRunAction] {
        var list: [FirstRunAction] = []
        func add(_ control: FirstRunControl, _ title: String? = nil, _ hint: String, primary: Bool = false) {
            list.append(FirstRunAction(control: control, title: title ?? control.title, hint: hint, primary: primary))
        }
        switch page {
        case .welcome:
            add(.next, "Next", "Goes to the permission steps.", primary: true)
            add(.skip, "Skip setup", "Leaves setup. The microphone stays off.")
        case .voiceAccess, .accessibility, .screenRecording:
            guard let kind = page.permission else { break }
            if granted(page) || (page == .screenRecording && !screenNeeded) {
                add(.next, "Next", page == .screenRecording && !granted(page) ? "Goes to the next step. Nothing is asked for." : "Goes to the next step.", primary: true)
            } else {
                let asked: PermissionKind = (kind == .microphone && permissions.microphone) ? .speech : kind
                add(.allow, asked == .speech && kind == .microphone ? "Allow speech" : "Allow", "Opens the macOS window for \(asked.name). You choose there.", primary: true)
                add(.openSettings, nil, "Opens the \(asked.name) pane in System Settings.")
                add(.checkAgain, nil, "Reads the setting again. Nothing changes.")
                add(.notNow, "Not now", "Goes on without \(kind == .microphone ? "voice" : kind.name).")
            }
        case .sayName:
            if voiceReady {
                add(.startPractice, name.tries == 0 ? "Start practice" : "Try again", "Opens the microphone for one try. Say Proxa.", primary: !name.complete)
            }
            if name.complete { add(.next, "Next", "Goes to Stop practice.", primary: true) }
            add(.skip, "Skip practice", "Goes on without practising the name.")
        case .stopPractice:
            if stop.demoRunning {
                add(.stop, "Stop", "Stops the demo with the real Stop.", primary: true)
            } else if voiceReady {
                add(.startPractice, stop.successes == 0 && stop.failures == 0 ? "Start practice" : "Practise again", "Starts a slow count and opens the microphone for one try.", primary: !stop.complete)
            }
            if stop.complete && !stop.demoRunning { add(.next, "Next", "Goes to the brain step.", primary: true) }
            if !stop.demoRunning { add(.skip, "Skip practice", "Goes on without practising Stop.") }
        case .brain:
            add(.next, "Next", "Goes to the always on choice.", primary: true)
        case .alwaysOn:
            switch alwaysOn {
            case .wake:
                if switches.wake {
                    add(.no, "Turn it off", "Turns always listening off.", primary: true)
                    add(.yes, "Keep it on", "Leaves always listening on. The microphone stays on until you turn it off.")
                } else {
                    add(.no, "Keep it off", "Leaves always listening off.", primary: true)
                    add(.yes, "Turn on always listening", "Turns on the switch. The microphone stays on until you turn it off.")
                }
            case .login:
                if switches.login.switchIsOn {
                    add(.no, "Turn it off", "Asks macOS to stop opening Proxa when you log in.", primary: true)
                    add(.yes, "Keep it on", "Leaves open at login as it is.")
                } else {
                    add(.no, "Keep it off", "Leaves open at login off.", primary: true)
                    add(.yes, "Open at login", "Asks macOS to open Proxa when you log in.")
                }
            case .answered:
                add(.next, "Next", "Goes to the last page.", primary: true)
            }
            if alwaysOn == .wake { add(.skip, "Skip both", "Turns off always listening and open at login if they are on, then goes on.") }
            if alwaysOn == .login { add(.skip, "Skip", "Turns off open at login if it is on, then goes on. Always listening stays as you answered.") }
        case .done:
            add(.finish, "Finish", "Closes setup and opens Drive. The microphone stays off.", primary: true)
        }
        if voiceReady && !page.isPractice {
            add(.listen, nil, "Opens the microphone for one spoken answer.")
            if !facts.mainKeyWorks, let last = list.indices.last { list[last].keyOverride = "Command L" }
        }
        add(.repeatPage, nil, "Says this step again.")
        if page != .welcome { add(.back, nil, "Goes to the step before.") }
        return list
    }

    func granted(_ page: FirstRunPage) -> Bool {
        switch page {
        case .voiceAccess: voiceReady
        case .accessibility: permissions.accessibility
        case .screenRecording: permissions.screenRecording
        default: false
        }
    }

    private func allowedWords(_ on: Bool) -> String { on ? "allowed" : "not allowed yet" }

    /// The state in words, so nothing relies on colour or sound. Each permission is stated on its own.
    var status: String {
        switch page {
        case .voiceAccess:
            return "Microphone: \(allowedWords(permissions.microphone)). Speech Recognition: \(allowedWords(permissions.speech))."
        case .accessibility:
            return "Accessibility: \(allowedWords(permissions.accessibility))."
        case .screenRecording:
            if !screenNeeded && !permissions.screenRecording { return "Screen Recording: not needed while \(Self.visionSetting) is off." }
            return "Screen Recording: \(allowedWords(permissions.screenRecording))."
        case .sayName: return "Heard \(name.heard) of \(NamePractice.needed)"
        case .stopPractice: return "Stop worked \(stop.successes) of \(StopPractice.needed)"
        case .alwaysOn, .done: return switches.summary
        case .welcome, .brain: return ""
        }
    }

    var pageComplete: Bool {
        switch page {
        case .welcome, .brain, .done: return true
        case .voiceAccess, .accessibility: return granted(page)
        case .screenRecording: return granted(page) || !screenNeeded
        case .sayName: return name.complete
        case .stopPractice: return stop.complete
        case .alwaysOn: return alwaysOn == .answered
        }
    }

    // MARK: Input

    @discardableResult
    mutating func press(_ control: FirstRunControl) -> [FirstRunEffect] {
        guard !finished else { return [] }
        idleRepeats = 0
        switch control {
        case .stop: return stopPressed()
        case .repeatPage: return tell(spoken)
        case .back: return goBack()
        case .listen: return listen()
        // The native side reads the permissions just before any press, so the status here is fresh.
        case .checkAgain: return tell(status.isEmpty ? "Checked." : "Checked. " + status, extra: [.recheckPermissions])
        case .openSettings: return openSettings()
        case .startPractice: return startPractice()
        case .allow: return allow()
        case .next: return next()
        case .skip, .notNow: return skip()
        case .yes: return yes()
        case .no: return no()
        case .finish: return finish()
        }
    }

    /// The main key. On a practice page it starts the practice. Elsewhere it opens one spoken answer.
    /// `byPerson` is false for the always listening wake word. That never opens a capture, starts a practice,
    /// moves the page or changes a setting: a setup answer comes only from the person's own key, switch, button or
    /// a capture they started.
    @discardableResult
    mutating func mainKey(byPerson: Bool = true) -> [FirstRunEffect] {
        guard byPerson else { return [] }
        if page.isPractice { return press(.startPractice) }
        return press(.listen)
    }

    /// Text from an open capture. What the text means depends on what the capture was opened for.
    @discardableResult
    mutating func hear(_ text: String) -> [FirstRunEffect] {
        guard !finished else { return [] }
        let open = capture
        if open != nil && open != .stop { capture = nil }
        idleRepeats = 0
        let stopWord = FirstRunControl.spoken(text) == .stop
        switch open {
        case .name:
            if stopWord { return press(.stop) }
            name.record(text)
            return tell(name.feedback, extra: [.save])
        case .stop:
            if stopWord { return press(.stop) }
            return tell("That was not Stop. Say Stop, press Option Escape, or use your switch.", say: false)
        case .answer, nil:
            guard let control = FirstRunControl.spoken(text) else {
                return tell(notUnderstood, say: false)
            }
            return press(control)
        }
    }

    var notUnderstood: String {
        let words = accepted.map { $0 == .repeatPage ? "repeat" : $0.title.lowercased() }
        return "I did not catch that. You can say " + words.joined(separator: ", ") + "."
    }

    /// " Choose Try again to try again." with the title of a retry control that is on this page now, or nothing.
    private var retryHint: String {
        guard let retry = actions.first(where: { $0.control == .startPractice || $0.control == .listen }) else { return "" }
        return " Choose \(retry.title) to try again."
    }

    /// A capture closed with nothing usable (silence, time limit, a closed microphone), or could not start. The
    /// page says the real reason, and a capture that never started is not counted as a miss.
    mutating func captureEnded(_ failure: FirstRunCaptureFailure = .nothingHeard) -> [FirstRunEffect] {
        let open = capture
        capture = nil
        if open == nil { return [] }
        if failure != .nothingHeard {
            let rest = open == .stop ? " The demo is still counting. Press Option Escape or use your switch." : retryHint
            return tell(failure.sentence + rest, say: false)
        }
        switch open {
        case .name:
            name.recordNothing()
            return tell(name.feedback)
        case .stop:
            return tell("No Stop was heard. The demo is still counting. Press Option Escape or use your switch, or choose Start practice to try your voice again.", say: false)
        case .answer, nil:
            return tell("I did not hear an answer." + retryHint, say: false)
        }
    }

    /// Nothing happened for a while. Repeat once, then wait without a sound.
    mutating func timeout() -> [FirstRunEffect] {
        guard !finished, !stop.demoRunning, capture == nil, idleRepeats == 0 else { return [] }
        idleRepeats = 1
        return [.speak(spoken)]
    }

    /// A fresh reading of the permissions, from the timer, a panel coming forward or Check again. Only ever changes
    /// what is shown, and never moves the page or asks macOS for anything. The speech request follows only from
    /// `allowAnswered`, the answer to the person's own Allow.
    mutating func observe(_ now: PermissionSnapshot) -> [FirstRunEffect] {
        let before = permissions
        permissions = now
        guard !finished else { return [] }
        let change = PermissionChange.diff(before: before, after: now)
        if change.isEmpty { return [] }
        var effects: [FirstRunEffect] = []
        if !voiceReady && (capture != nil || stop.demoRunning) {
            capture = nil
            stop.abandon()
            effects.append(.haltEverything)
            message = "Microphone or speech access changed, so practice stopped."
            effects.append(.speak(message))
            return effects
        }
        // Lost here and now: the page's own permission is told by the page's own line; any other is said below.
        var ownKinds: [PermissionKind] = []
        if let kind = page.permission { ownKinds = kind == .microphone ? [.microphone, .speech] : [kind] }
        let lostElsewhere = PermissionChange.relevant(change.lost, visionOn: facts.visionOn).filter { !ownKinds.contains($0) }
        if page == .voiceAccess && change.gained.contains(.microphone) && !now.speech {
            // While the person's own Allow is waiting for its answer, that answer says the next step. Saying
            // "choose Allow speech" first would contradict it a moment later.
            if askedVoice { message = status; return Self.joinLoss(lostElsewhere, to: [], message: &message) }
            message = "Microphone allowed. Choose Allow speech to answer macOS about Speech Recognition."
            return Self.joinLoss(lostElsewhere, to: [.speak(message)], message: &message)
        }
        if let kind = page.permission {
            let gainedKinds = change.gained
            let relevant: Bool = kind == .microphone ? (gainedKinds.contains(.microphone) || gainedKinds.contains(.speech)) : gainedKinds.contains(kind)
            let lostHere: Bool = kind == .microphone ? (change.lost.contains(.microphone) || change.lost.contains(.speech)) : change.lost.contains(kind)
            if relevant && granted(page) {
                askedVoice = false
                effects += tell("Allowed. \(returnOr("next")) to go on.")
            } else if lostHere {
                // This page's own permission was lost: the page's own line says it, once.
                effects += tell(status)
            } else if relevant {
                // Say what changed without claiming more than the reading shows.
                message = status
            }
        }
        // Any other permission Proxa needs that was lost is said once, on whatever page is showing, in plain words,
        // joined to the page's own line when the same reading also gained or lost something here. A reading only
        // gets here on a change, so the same loss is not said again.
        return Self.joinLoss(lostElsewhere, to: effects, message: &message)
    }

    /// `effects` with the loss line for `lost` joined into its one spoken line, or added as the only one.
    private static func joinLoss(_ lost: [PermissionKind], to effects: [FirstRunEffect], message: inout String) -> [FirstRunEffect] {
        guard let line = lossLine(lost) else { return effects }
        var out: [FirstRunEffect] = []
        var joined = false
        for effect in effects {
            if !joined, case .speak(let text) = effect {
                message = text + " " + line
                out.append(.speak(message))
                joined = true
            } else {
                out.append(effect)
            }
        }
        if !joined {
            message = line
            out.append(.speak(line))
        }
        return out
    }

    /// "Accessibility is no longer allowed for Proxa. ..." for the permissions just lost, or nil for none.
    static func lossLine(_ lost: [PermissionKind]) -> String? {
        guard !lost.isEmpty else { return nil }
        let names = lost.map(\.name)
        let list: String
        if names.count == 1 { list = names[0] }
        else { list = names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1] }
        let verb = names.count == 1 ? "is" : "are"
        let them = names.count == 1 ? "it" : "them"
        return list + " " + verb + " no longer allowed for Proxa. You can allow " + them + " again in System Settings, Privacy and Security."
    }

    /// The answer to the person's own Allow on the voice page, as macOS gave it. Straight after the microphone is
    /// allowed there, macOS is asked about speech. Any other answer, page or state asks nothing.
    mutating func allowAnswered(_ now: PermissionSnapshot) -> [FirstRunEffect] {
        let asked = askedVoice
        askedVoice = false
        var effects = observe(now)
        guard asked, !finished, page == .voiceAccess, now.microphone, !now.speech else { return effects }
        effects.removeAll { if case .speak = $0 { return true } else { return false } }
        message = "Microphone allowed. Now macOS asks about Speech Recognition. You choose there."
        return effects + [.speak(message), .openPrompt(.speech)]
    }

    /// Setup left the screen for any reason. Nothing it asked for is followed up later.
    mutating func hidden() {
        askedVoice = false
    }

    /// Replaces the facts the pages state (the vision switch, failed shortcuts, speech). Never moves the page.
    mutating func update(facts now: FirstRunFacts) {
        facts = now
    }

    /// The always listening switch and the login item as the system reports them, after any change the page asked
    /// for. What the page says next comes from this reading, never from what was chosen.
    mutating func switchesRead(_ now: FirstRunSwitches) -> [FirstRunEffect] {
        switches = now
        guard let answer = pendingAnswer else { return [] }
        pendingAnswer = nil
        if !now.wake { wakeChosen = false }
        if !now.login.switchIsOn { loginChosen = false }
        let sentence = switchSentence(answer)
        var effects: [FirstRunEffect] = []
        if page == .done {
            // One line: what is now true, then the last page, so neither cuts the other off.
            message = sentence + " " + spoken
            effects.append(.speak(message))
        } else {
            message = sentence
            effects.append(.speak(message))
            if page == .alwaysOn { effects.append(.speak(spoken)) }
        }
        effects.append(.save)
        return effects
    }

    private var wakeSentence: String {
        if !switches.wake { return "Always listening is off." }
        if switches.listening { return "Always listening is on. The microphone indicator stays on until you turn it off in Settings." }
        return "Always listening is \(switches.wakeWords)."
    }

    private var loginSentence: String {
        switch switches.login {
        case .on: return "Open at login is on."
        case .requiresApproval: return "Open at login is waiting. macOS needs your approval in System Settings, under General, then Login Items."
        case .off, .notFound: return "Open at login is off."
        }
    }

    private func switchSentence(_ answer: SwitchAnswer) -> String {
        switch answer {
        case .wake(let on):
            if on && !switches.wake {
                return (voiceReady ? "macOS did not turn always listening on. " : "Always listening needs microphone and speech access. ") + wakeSentence
            }
            if !on && switches.wake { return "Always listening could not be turned off here, so it is still on. Turn it off in Settings, Experimental." }
            return wakeSentence
        case .login(let on):
            if on && !switches.login.switchIsOn { return "macOS did not turn open at login on. " + loginSentence }
            if !on && switches.login.switchIsOn { return "Open at login could not be turned off here. " + loginSentence + " Turn it off in Settings." }
            return loginSentence
        case .skipBoth:
            return wakeSentence + " " + loginSentence
        }
    }

    /// A sleep, a lock or a switch of user came while setup held the page. A practice try under way is not scored
    /// (the Stop that ended it was the system's, not the person's), the demo goes back to its start with the tries
    /// already scored kept, any question to macOS is forgotten, and the page's own words are what is said when the
    /// person is back. Nothing is spoken here.
    mutating func sessionInterrupted() {
        askedVoice = false
        capture = nil
        stop.rewind()
        message = spoken
    }

    /// Stop closed setup. Said in the status line and announced. The page and its place stay, for the menu.
    mutating func closedByStop() {
        askedVoice = false
        message = Self.closedByStopLine
    }

    /// What setup says for a line the main voice reported while setup held the page (core/VoiceReportRoute.swift).
    /// Nil when setup's own line already says it ("Choose Allow in the macOS microphone prompt.", "Microphone
    /// allowed", "Speech allowed. Try the sample check."), or when the line names a control from another screen.
    static func setupLine(forVoiceReport line: String) -> String? {
        if line.hasPrefix("Microphone blocked") {
            return "Microphone not allowed. You can allow it in System Settings, Privacy and Security, Microphone."
        }
        if line.hasPrefix("Speech blocked") {
            return "Speech Recognition not allowed. You can allow it in System Settings, Privacy and Security, Speech Recognition."
        }
        if line == "Microphone access is restricted" || line == "Speech access is restricted" { return line + " on this Mac." }
        if line == "Allow access in Privacy & Security" { return "System Settings is open at Privacy and Security. You choose there." }
        return nil
    }

    /// A line from the main voice while setup holds the page. The page never moves for it; setup shows and says
    /// its own wording, or nothing when its own line already covers it.
    mutating func voiceReported(_ line: String) -> [FirstRunEffect] {
        guard !finished, let said = Self.setupLine(forVoiceReport: line) else { return [] }
        message = said
        return [.speak(said)]
    }

    /// Setup is on screen again after Stop closed it. The page says itself again, not the closing line.
    mutating func reopened() {
        if message == Self.closedByStopLine || message == "Stopped. Nothing is running." { message = spoken }
    }

    /// The native side reports that the real Stop path has run on the demo.
    mutating func stopFinished(millis: Int, everythingHalted: Bool) -> [FirstRunEffect] {
        guard page == .stopPractice else { return [] }
        capture = nil
        stop.halted(millis: millis, everythingHalted: everythingHalted)
        return tell(stop.feedback, extra: [.save])
    }

    /// One tick of the demo. The native side calls it about once a second while the demo runs.
    mutating func demoTick() -> [FirstRunEffect] {
        guard stop.demoRunning else { return [] }
        stop.tick()
        return facts.speechOn ? [.speak(String(stop.count))] : []
    }

    /// "Start again", offered in Settings.
    mutating func restart() -> [FirstRunEffect] {
        let keep = permissions
        let factsNow = facts
        let switchesNow = switches
        self = FirstRun(permissions: keep, facts: factsNow, switches: switchesNow)
        return [.save, .speak(spoken)]
    }

    // MARK: Moves

    private mutating func tell(_ text: String, say: Bool = true, extra: [FirstRunEffect] = []) -> [FirstRunEffect] {
        message = text
        return (say ? [FirstRunEffect.speak(text)] : []) + extra
    }

    private mutating func move(to target: FirstRunPage, outcome: FirstRunOutcome?) -> [FirstRunEffect] {
        // Leaving with a microphone open or the demo running closes both through the real Stop.
        let halt = capture != nil || stop.demoRunning
        if let outcome { outcomes[page] = outcome }
        stop.abandon()
        page = target
        capture = nil
        alwaysOn = .wake
        askedVoice = false
        idleRepeats = 0
        message = spoken
        return (halt ? [FirstRunEffect.haltEverything] : []) + [.speak(spoken), .save]
    }

    private mutating func stopPressed() -> [FirstRunEffect] {
        askedVoice = false
        var effects: [FirstRunEffect] = [.haltEverything]
        capture = nil
        if page == .stopPractice && (stop.stopRequested() || stop.phase == .stopping) {
            message = stop.feedback
            return effects
        }
        stop.abandon()
        message = "Stopped. Nothing is running."
        effects.append(.speak(message))
        return effects
    }

    private mutating func goBack() -> [FirstRunEffect] {
        guard let target = page.previous else { return tell("This is the first step.") }
        return move(to: target, outcome: nil)
    }

    private mutating func listen() -> [FirstRunEffect] {
        guard voiceReady else {
            return tell("Voice answers need microphone and speech access. Use the keyboard or your switch for this step.", say: false)
        }
        capture = .answer
        message = "Listening for one answer. Say " + accepted.map { $0 == .repeatPage ? "repeat" : $0.title.lowercased() }.joined(separator: ", ") + "."
        return [.openCapture(.answer)]
    }

    private mutating func openSettings() -> [FirstRunEffect] {
        guard let kind = page.permission, !granted(page) else { return tell("There is nothing to open on this step.", say: false) }
        if kind == .screenRecording && !screenNeeded { return tell("Screen Recording is not needed while \(Self.visionSetting) is off.", say: false) }
        message = "Opening System Settings. Choose there. \(comeBack) Proxa notices the change, or choose Check again."
        return [.openSettings(kind == .microphone && permissions.microphone ? .speech : kind)]
    }

    private mutating func startPractice() -> [FirstRunEffect] {
        guard page.isPractice else { return tell("There is no practice on this step.", say: false) }
        guard voiceReady else {
            return tell("Practice needs microphone and speech access. Choose Back to allow them, or Skip practice.", say: false)
        }
        if capture != nil { return tell("Already listening.", say: false) }
        if page == .sayName {
            capture = .name
            message = "Listening. Say Proxa."
            return [.openCapture(.name)]
        }
        if stop.demoRunning {
            capture = .stop
            message = "Listening. Say Stop."
            return [.openCapture(.stop)]
        }
        guard stop.start() else { return [] }
        capture = .stop
        message = stop.feedback
        return [.startStopDemo, .openCapture(.stop)]
    }

    private mutating func allow() -> [FirstRunEffect] {
        guard let kind = page.permission else {
            return tell("Allow is only for the steps that ask macOS for access.", say: false)
        }
        if granted(page) { return tell("Already allowed. \(returnOr("next")) to go on.") }
        if kind == .screenRecording && !screenNeeded {
            return tell("Screen Recording is not needed while \(Self.visionSetting) is off. \(returnOr("next")) to go on.")
        }
        let target: PermissionKind = (kind == .microphone && permissions.microphone) ? .speech : kind
        askedVoice = target == .microphone
        let place = kind == .accessibility ? "System Settings, at \(target.name)" : "the macOS window for \(target.name)"
        message = "Opening \(place). You choose there. \(comeBack) Proxa notices your answer, or choose Check again."
        return [.openPrompt(target)]
    }

    private mutating func next() -> [FirstRunEffect] {
        if page == .done { return finish() }
        if page == .alwaysOn && alwaysOn != .answered { return leaveAsItIs() }
        guard pageComplete, let target = page.following else { return tell(refusal) }
        let outcome: FirstRunOutcome = (page == .screenRecording && !granted(page)) ? .skipped : .completed
        return move(to: target, outcome: outcome)
    }

    private var refusal: String {
        switch page {
        case .voiceAccess, .accessibility, .screenRecording:
            let name = page.permission == .microphone ? "Microphone and speech" : (page.permission?.name ?? "This")
            return "\(name) is not allowed yet. \(returnOr("allow")) to open the macOS window, or \(sayOr("not now", "Not now")) to go on without it."
        case .sayName:
            return voiceReady ? "Say Proxa three times first, or say skip." : "Practice needs microphone and speech access. Choose Back to allow them, or choose Skip practice."
        case .stopPractice:
            return voiceReady ? "Stop has to work twice first, or say skip." : "Practice needs microphone and speech access. Choose Back to allow them, or choose Skip practice."
        default:
            return "This step is not finished yet."
        }
    }

    private mutating func skip() -> [FirstRunEffect] {
        if page == .welcome {
            exit = .leftSetup
            message = "Setup closed. The microphone is off."
            return [.speak(message), .save, .close(.leftSetup)]
        }
        guard let target = page.following else { return tell("There is nothing to skip here. \(returnOr("finish")) to finish.", say: false) }
        if page == .alwaysOn && alwaysOn == .wake { return skipBoth(to: target) }
        if page == .alwaysOn && alwaysOn == .login { return skipLogin(to: target) }
        var outcome = FirstRunOutcome.skipped
        if page.permission != nil { outcome = granted(page) ? .completed : (page == .screenRecording && !screenNeeded ? .skipped : .declined) }
        return move(to: target, outcome: outcome)
    }

    /// "Skip both": whatever is on is turned off, the stored choice is cleared, and the reading is said.
    private mutating func skipBoth(to target: FirstRunPage) -> [FirstRunEffect] {
        var effects: [FirstRunEffect] = []
        if switches.wake { effects.append(.setWake(false)) }
        if switches.login.switchIsOn { effects.append(.setLogin(false)) }
        wakeChosen = false
        loginChosen = false
        // The last page is said once, after the read back, joined to what is now true (`switchesRead`).
        let moved = move(to: target, outcome: .skipped).filter { if case .speak = $0 { return false } else { return true } }
        pendingAnswer = .skipBoth
        return effects + moved + [.readSwitches]
    }

    /// "Skip" on the login question: only open at login is turned off when it is on. The listening answer stands.
    private mutating func skipLogin(to target: FirstRunPage) -> [FirstRunEffect] {
        var effects: [FirstRunEffect] = []
        if switches.login.switchIsOn { effects.append(.setLogin(false)) }
        loginChosen = false
        let moved = move(to: target, outcome: .skipped).filter { if case .speak = $0 { return false } else { return true } }
        pendingAnswer = .login(false)
        return effects + moved + [.readSwitches]
    }

    /// Next on an unanswered question: nothing is changed, and the page says how the switch is now.
    private mutating func leaveAsItIs() -> [FirstRunEffect] {
        let said: String
        switch alwaysOn {
        case .wake:
            alwaysOn = .login
            said = "Left as it is. " + wakeSentence
        case .login:
            alwaysOn = .answered
            said = "Left as it is. " + loginSentence
        case .answered:
            return next()
        }
        message = said
        return [.speak(said), .speak(spoken)]
    }

    private mutating func yes() -> [FirstRunEffect] {
        switch page {
        case .welcome, .brain: return next()
        case .done: return finish()
        case .alwaysOn:
            return answerAlwaysOn(on: true)
        case .voiceAccess, .accessibility, .screenRecording:
            return tell(voiceReady ? "To allow it, say allow. Then macOS asks you." : "To allow it, press Return. Then macOS asks you.", say: false)
        case .sayName, .stopPractice:
            return tell("Choose Start practice, or say skip.", say: false)
        }
    }

    private mutating func no() -> [FirstRunEffect] {
        switch page {
        case .alwaysOn: return answerAlwaysOn(on: false)
        case .voiceAccess, .accessibility, .screenRecording: return skip()
        default: return tell(voiceReady ? "Say next to go on, or skip." : "Press Return to go on.", say: false)
        }
    }

    /// One answer on the always on page. Yes turns the switch on (the wake word only with voice access). No turns
    /// it off when it is on, and clears the stored choice. Either way the switch is read back before anything is
    /// said, so the page never says off while it is on.
    private mutating func answerAlwaysOn(on: Bool) -> [FirstRunEffect] {
        var effects: [FirstRunEffect] = []
        switch alwaysOn {
        case .wake:
            if on {
                if voiceReady {
                    wakeChosen = true
                    if !switches.wake { effects.append(.setWake(true)) }
                }
            } else {
                wakeChosen = false
                if switches.wake { effects.append(.setWake(false)) }
            }
            alwaysOn = .login
            pendingAnswer = .wake(on)
        case .login:
            if on {
                loginChosen = true
                if !switches.login.switchIsOn { effects.append(.setLogin(true)) }
            } else {
                loginChosen = false
                if switches.login.switchIsOn { effects.append(.setLogin(false)) }
            }
            alwaysOn = .answered
            pendingAnswer = .login(on)
        case .answered:
            return next()
        }
        message = "Checking the switch."
        return effects + [.readSwitches]
    }

    private mutating func finish() -> [FirstRunEffect] {
        guard page == .done else { return tell("Finish is on the last page.", say: false) }
        outcomes[.done] = .completed
        exit = .completed
        message = "Setup finished. The microphone is off."
        return [.speak(message), .save, .close(.completed)]
    }
}

/// The five things to say first, taken from the help catalogue so they cannot drift from what parses.
enum FirstRunDone {
    /// Topics in the order they are tried. The first phrase that parses is taken from each.
    static let topics: [DefaultCommand.Topic] = [.openAndSwitch, .scroll, .zoom, .windows, .stop]

    static func phrases(count: Int = 5) -> [String] {
        let parsing = DefaultCommand.catalogue.filter(DefaultCommand.parses)
        var found: [String] = []
        for topic in topics {
            if let phrase = parsing.first(where: { $0.topic == topic }) { found.append(phrase.text) }
        }
        for phrase in parsing where found.count < count && !found.contains(phrase.text) { found.append(phrase.text) }
        return Array(found.prefix(count))
    }
}

/// Where the first run keeps its place. Defaults keys only. The page is saved, never a grant.
enum FirstRunStore {
    static let stateKey = "proxa.firstRun.state"
    static let doneKey = "proxa.firstRun.done"

    static func encode(_ saved: FirstRunSaved) -> String? {
        guard let data = try? JSONEncoder().encode(saved) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ text: String?) -> FirstRunSaved? {
        guard let text, text.utf8.count < 2000, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FirstRunSaved.self, from: data)
    }
}
