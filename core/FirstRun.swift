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

    /// The spoken answers. Exactly ten words, each one whole utterance, with or without "Proxa" first.
    static let spokenWords: [(words: String, control: FirstRunControl)] = [
        ("next", .next), ("continue", .next), ("back", .back), ("skip", .skip), ("repeat", .repeatPage),
        ("yes", .yes), ("no", .no), ("allow", .allow), ("not now", .notNow), ("stop", .stop)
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

    /// The keyboard equivalent, as words. Return is the primary action. Option Escape is Stop and is never reused.
    var key: String { control == .stop ? "Option Escape" : (primary ? "Return" : control.keyHint) }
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

/// Facts the brain page states. Nothing here is looked up by the first run.
struct FirstRunFacts: Equatable {
    /// Installed local model names, or nil when nobody pressed "Check for local Ollama" (Proxa never looks by itself).
    var localModels: [String]?
    /// Whether Proxa reads aloud, so the Stop demo speaks its count.
    var speechOn = false
    init(localModels: [String]? = nil, speechOn: Bool = false) {
        self.localModels = localModels
        self.speechOn = speechOn
    }
}

/// The first run as an ordered state machine. Pure: no timers, audio, windows or permissions. The native side
/// feeds it presses, spoken text, timeouts and permission readings, and does what the effects say.
///
/// Rules the tests hold it to:
/// - A permission page completes only when the live reading says granted, or the person declines. No spoken
///   word, text on screen or timeout counts as a grant, and declining is recorded as declining.
/// - A spoken word on a permission page can only open the system prompt (after "allow"). The grant is the
///   person's own action in the system dialog.
/// - A timeout repeats the page once and then waits in silence. It never advances and never grants.
/// - Practice starts only from a visible control or the main key. Spoken words never start a microphone.
/// - Nothing here can reach a Drive command. The only effects are the ones listed above.
struct FirstRun: Equatable {
    enum AlwaysOnStep: Equatable { case wake, login, answered }

    private(set) var page: FirstRunPage = .welcome
    private(set) var outcomes: [FirstRunPage: FirstRunOutcome] = [:]
    private(set) var permissions: PermissionSnapshot
    private(set) var facts: FirstRunFacts
    private(set) var message = ""
    private(set) var name = NamePractice()
    private(set) var stop = StopPractice()
    private(set) var capture: FirstRunCapture?
    private(set) var alwaysOn = AlwaysOnStep.wake
    private(set) var wakeChosen = false
    private(set) var loginChosen = false
    private(set) var exit: FirstRunExit?
    private var idleRepeats = 0

    var finished: Bool { exit != nil }
    var voiceReady: Bool { permissions.microphone && permissions.speech }

    init(permissions: PermissionSnapshot, facts: FirstRunFacts = FirstRunFacts(), resuming saved: FirstRunSaved? = nil) {
        self.permissions = permissions
        self.facts = facts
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

    // MARK: What each page says

    /// What is spoken when the page opens and when it is repeated.
    var spoken: String {
        switch page {
        case .welcome:
            return "Welcome to Proxa. This takes a few minutes, and you can do all of it by voice, keyboard or one switch. Your microphone is off until you start it. Say next to begin, or skip to leave setup. Stop always works."
        case .voiceAccess:
            return voiceReady ? "Microphone and speech recognition are allowed. Say next." :
                "Proxa needs the microphone and speech recognition to hear you. Say allow and macOS will ask you. You answer in its own window. Or say not now to go on without voice."
        case .accessibility:
            return permissions.accessibility ? "Desktop control is allowed. Say next." :
                "Optional. Accessibility lets Proxa press controls in other apps. Say allow and macOS will take you to System Settings, where you choose. Or say not now."
        case .screenRecording:
            return permissions.screenRecording ? "Screen reading is allowed. Say next." :
                "Optional. Screen Recording lets Proxa read controls that apps do not name. Say allow and macOS will ask you. Or say not now."
        case .sayName:
            return voiceReady ? "Practise the name. Choose Start practice, then say Proxa. Do this three times. Say skip to leave it for now." :
                "Name practice needs the microphone and speech recognition. Say back to allow them, or say skip."
        case .stopPractice:
            return voiceReady ? "Practise Stop. Choose Start practice. A slow count begins. Say Stop, press Option Escape or use your switch. Do it twice. Stop always works, even in the middle of a sentence." :
                "Stop practice needs the microphone and speech recognition to practise by voice. Say back to allow them, or say skip. Option Escape and your switch always stop Proxa."
        case .brain:
            return "Here is what thinks for Proxa. Everything runs on this Mac. The cloud is optional and off. Say next."
        case .alwaysOn:
            switch alwaysOn {
            case .wake: return "Optional. Always listening is off. Do you want Proxa to listen for its name all day? Say yes or no. No is the default."
            case .login: return "Optional. Open Proxa when you log in is off. Do you want it on? Say yes or no. No is the default."
            case .answered: return "Both choices are made. Say next."
            }
        case .done:
            return "You are set. Here are five things to say first. Say finish to start."
        }
    }

    /// The lines shown under the title.
    var shown: [String] {
        switch page {
        case .welcome:
            return ["Use your voice to open apps, search the web and write on your Mac.",
                    "Your microphone is off. It opens only when you choose a control or press the main key, and it closes when you stop.",
                    "Your Mac processes your voice on this Mac. Practice never controls your apps.",
                    "Stop always works: the Stop button, Option Escape, a switch, or the word Stop."]
        case .voiceAccess:
            return ["Proxa asks macOS for Microphone and Speech Recognition. You choose in the macOS window. Proxa cannot choose for you, and nothing here counts as allowed until macOS says so.",
                    "Without them Proxa cannot hear you. Keyboard and switch still work."]
        case .accessibility:
            return ["Accessibility lets Proxa see and press controls in other apps. You allow it in System Settings and can turn it off there any time.",
                    "Skipping is fine. Proxa can then listen and write, but cannot act in other apps."]
        case .screenRecording:
            return ["Screen Recording lets Proxa read controls that an app does not name. Pictures stay on this Mac.",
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
            return ["Say Proxa, then one of these. Or choose the main key and say it."] + FirstRunDone.phrases().map { "Say: " + $0 }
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
        lines.append("Always listen for Proxa. Off. " + (wake?.summary ?? ""))
        lines.append("Risk. " + (wake?.risk ?? ""))
        lines.append(LoginOffer.title + ". Off. " + LoginOffer.detail)
        lines.append("Both stay off unless you say yes. You can change them later in Settings.")
        return lines
    }

    /// The spoken words this page accepts.
    var accepted: [FirstRunControl] {
        switch page {
        case .welcome: [.next, .skip, .repeatPage, .stop]
        case .voiceAccess, .accessibility, .screenRecording: [.allow, .notNow, .next, .back, .repeatPage, .stop]
        case .sayName, .stopPractice: [.next, .back, .skip, .repeatPage, .stop]
        case .brain, .done: [.next, .back, .repeatPage, .stop]
        case .alwaysOn: [.yes, .no, .next, .back, .skip, .repeatPage, .stop]
        }
    }

    /// What makes the page complete, in words.
    var completion: String {
        switch page {
        case .welcome: return "Next, or Skip setup to leave."
        case .voiceAccess: return "Microphone and Speech Recognition allowed in macOS, then Next. Or Not now."
        case .accessibility: return "Accessibility allowed in macOS, then Next. Or Not now."
        case .screenRecording: return "Screen Recording allowed in macOS, then Next. Or Not now."
        case .sayName: return "Heard \(NamePractice.needed) times, then Next. Or Skip."
        case .stopPractice: return "Stop worked \(StopPractice.needed) times, then Next. Or Skip."
        case .brain: return "Next."
        case .alwaysOn: return "Both questions answered. Anything unanswered stays off."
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
            if granted(page) {
                add(.next, "Next", "Goes to the next step.", primary: true)
            } else {
                add(.allow, "Allow", "Opens the macOS window for \(kind.name). You choose there.", primary: true)
                add(.openSettings, nil, "Opens the \(kind.name) pane in System Settings.")
                add(.checkAgain, nil, "Reads the setting again. Nothing changes.")
                add(.notNow, "Not now", "Goes on without \(kind.name).")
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
                add(.no, "Keep it off", "Leaves always listening off.", primary: true)
                add(.yes, "Turn on always listening", "Turns on the switch. The microphone stays on until you turn it off.")
            case .login:
                add(.no, "Keep it off", "Leaves open at login off.", primary: true)
                add(.yes, "Open at login", "Asks macOS to open Proxa when you log in.")
            case .answered:
                add(.next, "Next", "Goes to the last page.", primary: true)
            }
            if alwaysOn != .answered { add(.skip, "Skip both", "Leaves both off.") }
        case .done:
            add(.finish, "Finish", "Closes setup and opens Drive. The microphone stays off.", primary: true)
        }
        if voiceReady && !page.isPractice {
            add(.listen, nil, "Opens the microphone for one spoken answer.")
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

    /// The state in words, so nothing relies on colour or sound.
    var status: String {
        switch page {
        case .voiceAccess: voiceReady ? "Microphone and speech are on" : "Microphone and speech are off"
        case .accessibility: permissions.accessibility ? "Desktop control is on" : "Desktop control is off"
        case .screenRecording: permissions.screenRecording ? "Screen reading is on" : "Screen reading is off"
        case .sayName: "Heard \(name.heard) of \(NamePractice.needed)"
        case .stopPractice: "Stop worked \(stop.successes) of \(StopPractice.needed)"
        case .alwaysOn: "Always listening: \(wakeChosen ? "on" : "off"). Open at login: \(loginChosen ? "on" : "off")"
        default: ""
        }
    }

    var pageComplete: Bool {
        switch page {
        case .welcome, .brain, .done: return true
        case .voiceAccess, .accessibility, .screenRecording: return granted(page)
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
        case .checkAgain: return tell("Checking.", extra: [.recheckPermissions])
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
    @discardableResult
    mutating func mainKey() -> [FirstRunEffect] {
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

    /// A capture closed with nothing usable (silence, time limit, a closed microphone).
    mutating func captureEnded() -> [FirstRunEffect] {
        let open = capture
        capture = nil
        switch open {
        case .name:
            name.recordNothing()
            return tell(name.feedback)
        case .stop:
            return tell("No Stop was heard. The demo is still counting. Press Option Escape or use your switch, or choose Start practice to try your voice again.", say: false)
        case .answer:
            return tell("I did not hear an answer. Choose Answer by voice to try again.", say: false)
        case nil:
            return []
        }
    }

    /// Nothing happened for a while. Repeat once, then wait without a sound.
    mutating func timeout() -> [FirstRunEffect] {
        guard !finished, !stop.demoRunning, capture == nil, idleRepeats == 0 else { return [] }
        idleRepeats = 1
        return [.speak(spoken)]
    }

    /// A fresh reading of the permissions. Only ever changes what is shown. Never moves the page.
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
        if let kind = page.permission {
            let gainedKinds = change.gained
            let relevant: Bool = kind == .microphone ? (gainedKinds.contains(.microphone) || gainedKinds.contains(.speech)) : gainedKinds.contains(kind)
            if relevant && granted(page) { effects += tell("Allowed. Say next.") }
        }
        return effects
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
        self = FirstRun(permissions: keep, facts: factsNow)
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
        idleRepeats = 0
        message = spoken
        return (halt ? [FirstRunEffect.haltEverything] : []) + [.speak(spoken), .save]
    }

    private mutating func stopPressed() -> [FirstRunEffect] {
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
        message = "Opening System Settings. Choose there, then come back."
        return [.openSettings(kind == .microphone && permissions.microphone ? .speech : kind)]
    }

    private mutating func startPractice() -> [FirstRunEffect] {
        guard page.isPractice else { return tell("There is no practice on this step.", say: false) }
        guard voiceReady else {
            return tell("Practice needs microphone and speech access. Go back to allow them, or skip.", say: false)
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
        if granted(page) { return tell("Already allowed. Say next.") }
        let target: PermissionKind = (kind == .microphone && permissions.microphone) ? .speech : kind
        message = "Opening the macOS window for \(target.name). You choose there."
        return [.openPrompt(target)]
    }

    private mutating func next() -> [FirstRunEffect] {
        if page == .done { return finish() }
        if page == .alwaysOn && alwaysOn != .answered { return no() }
        guard pageComplete, let target = page.following else { return tell(refusal) }
        return move(to: target, outcome: .completed)
    }

    private var refusal: String {
        switch page {
        case .voiceAccess, .accessibility, .screenRecording:
            let name = page.permission == .microphone ? "Microphone and speech" : (page.permission?.name ?? "This")
            return "\(name) is not allowed yet. Say allow to open the macOS window, or say not now to go on without it."
        case .sayName:
            return voiceReady ? "Say Proxa three times first, or say skip." : "Practice needs microphone and speech access. Say back to allow them, or say skip."
        case .stopPractice:
            return voiceReady ? "Stop has to work twice first, or say skip." : "Practice needs microphone and speech access. Say back to allow them, or say skip."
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
        guard let target = page.following else { return tell("There is nothing to skip here. Say finish.", say: false) }
        var outcome = FirstRunOutcome.skipped
        if page.permission != nil { outcome = granted(page) ? .completed : .declined }
        return move(to: target, outcome: outcome)
    }

    private mutating func yes() -> [FirstRunEffect] {
        switch page {
        case .welcome, .brain: return next()
        case .done: return finish()
        case .alwaysOn:
            return answerAlwaysOn(on: true)
        case .voiceAccess, .accessibility, .screenRecording:
            return tell("To allow it, say allow. Then macOS asks you.", say: false)
        case .sayName, .stopPractice:
            return tell("Choose Start practice, or say skip.", say: false)
        }
    }

    private mutating func no() -> [FirstRunEffect] {
        switch page {
        case .alwaysOn: return answerAlwaysOn(on: false)
        case .voiceAccess, .accessibility, .screenRecording: return skip()
        default: return tell("Say next to go on, or skip.", say: false)
        }
    }

    private mutating func answerAlwaysOn(on: Bool) -> [FirstRunEffect] {
        var effects: [FirstRunEffect] = []
        switch alwaysOn {
        case .wake:
            if on {
                if voiceReady {
                    wakeChosen = true
                    effects.append(.setWake(true))
                    message = "Always listening is on. The microphone indicator stays on until you turn it off in Settings."
                } else {
                    message = "Always listening needs microphone and speech access, so it stays off."
                }
            } else {
                message = "Always listening stays off."
            }
            alwaysOn = .login
        case .login:
            if on {
                loginChosen = true
                effects.append(.setLogin(true))
                message = "Asking macOS to open Proxa at login."
            } else {
                message = "Open at login stays off."
            }
            alwaysOn = .answered
        case .answered:
            return next()
        }
        return [.speak(message)] + effects + [.speak(spoken), .save]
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
