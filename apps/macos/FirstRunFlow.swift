import AppKit
import AVFoundation
import Carbon
import SwiftUI

/// Runs the first run. Every decision is in `FirstRun` (core). This class reads permissions with status calls that
/// never prompt, does what the effects say, keeps the place on disk, and owns the timers (the idle repeat, the Stop
/// demo, and a light permission reading about once a second while a permission page shows). Proxa is a menu bar
/// app with a panel that does not activate it, so answering a macOS prompt or coming back from System Settings
/// does not make it active: the page reads again when the panel becomes key, when a request finishes, on that
/// timer, and before every press. It opens the microphone only when `FirstRun` says `openCapture`, which only a visible control
/// or the main key can cause, and never in a check or smoke launch.
@MainActor final class FirstRunHost: ObservableObject {
    @Published private(set) var run: FirstRun
    /// The id of the row a one switch scan is on, or nil.
    @Published private(set) var scanRow: String?

    weak var owner: App?
    private(set) var capture: Voice?
    private let defaults: UserDefaults
    private let checkMode: Bool
    private var demo: Timer?
    private var idle: Timer?
    private var lastInput = Date()
    private var lastAnnounced = ""
    private var scan: SwitchScan?
    private var scanTimer: Timer?
    private var switchKey = SwitchKey()
    private var stopStart: TimeInterval?
    private var pendingStart: TimeInterval?
    private var holding = false
    private var keepPage = false
    private var observers: [NSObjectProtocol] = []
    private var visibilityObserver: NSObjectProtocol?
    private var permissionTimer: Timer?
    /// The Space press that started a one switch scan. Its repeats and release are kept, never a choice.
    private var spaceStartedScan = false
    /// Setup is in front because the person brought it there (it opened at launch or from the menu, or they
    /// pressed the main key or a control), not because of the always listening wake word. Bare Space starts a
    /// scan only then.
    private var inFrontByPerson = false

    static let seenKey = "proxa.voiceSetup.seen"

    init(defaults: UserDefaults = .standard, checkMode: Bool = CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") }) {
        self.defaults = defaults
        self.checkMode = checkMode
        let saved = FirstRunStore.decode(defaults.string(forKey: FirstRunStore.stateKey))
        run = FirstRun(permissions: PermissionWatch.sample(analyzer: false),
                       facts: FirstRunFacts(speechOn: Self.speechOn(defaults), visionOn: defaults.bool(forKey: PermissionChange.visionKey)),
                       resuming: saved)
    }

    static func speechOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: "proxa.learning.voice") as? Bool != false
    }

    var visible: Bool { owner?.island.page == .welcome }
    var holdsPage: Bool { holding }

    // MARK: Showing

    /// The page is on screen. Reads the permissions fresh, resumes where the person left off and starts the idle watch.
    func appear() {
        holding = true
        inFrontByPerson = true
        run.reopened()
        refreshPermissions()
        _ = run.switchesRead(readSwitches())
        if run.finished { restart() }
        lastInput = Date()
        startIdle()
        if visibilityObserver == nil, let panel = owner?.panel {
            // The panel can be hidden without SwiftUI noticing (screen lock, sleep). Reading follows what is shown.
            visibilityObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                                        object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.followVisibility() }
            }
        }
        resumeReading()
        announce(run.message)
        objectWillChange.send()
    }

    func disappear() {
        holding = false
        inFrontByPerson = false
        if let visibilityObserver { NotificationCenter.default.removeObserver(visibilityObserver) }
        visibilityObserver = nil
        pauseReading()
        idle?.invalidate(); idle = nil
        endScan()
        halt(silently: true)
    }

    /// True while the setup panel is really on screen.
    private var panelShowing: Bool { owner?.panel.isVisible ?? false }

    /// The panel was hidden by the screen lock or sleep, which SwiftUI does not report. Called from `App` there.
    func panelHidden() {
        pauseReading()
    }

    private func followVisibility() {
        if holding && panelShowing { resumeReading() } else { pauseReading() }
    }

    /// The observers and the timer, only while setup holds the page and the panel shows.
    private func resumeReading() {
        guard holding, panelShowing else { return }
        if observers.isEmpty {
            let centre = NotificationCenter.default
            observers.append(centre.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshPermissions() }
            })
            // The panel does not activate Proxa, so coming back to it is seen only as the panel becoming key.
            observers.append(centre.addObserver(forName: NSWindow.didBecomeKeyNotification, object: owner?.panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshPermissions() }
            })
        }
        updatePermissionTimer()
        refreshPermissions()
    }

    /// Nothing keeps reading, or can follow up an Allow, while setup is not on screen.
    private func pauseReading() {
        run.hidden()
        let centre = NotificationCenter.default
        for observer in observers { centre.removeObserver(observer) }
        observers.removeAll()
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    /// "Start again", from Settings. Nothing is changed in the system: the person walks the pages again.
    func restart() {
        halt(silently: true)
        defaults.removeObject(forKey: FirstRunStore.doneKey)
        perform(run.restart())
        refreshPermissions()
    }

    /// Read only: status calls that never show a prompt. Changes only what the page shows, unless the person's
    /// own Allow on the voice page is waiting for the speech prompt that follows the microphone.
    func refreshPermissions() {
        guard holding, panelShowing, !checkMode else { return }
        let analyzer = owner?.model.usesAnalyzer ?? false
        let now = PermissionWatch.sample(analyzer: analyzer)
        let facts = currentFacts()
        guard now != run.permissions || facts != run.facts else { return }
        run.update(facts: facts)
        perform(run.observe(now))
    }

    /// The answer to the person's own Allow. Only here, and only while setup still shows that page, may the
    /// speech request follow (core decides). The timer and the observers never ask for anything.
    private func allowAnswered() {
        guard holding, panelShowing, !checkMode else { return }
        let analyzer = owner?.model.usesAnalyzer ?? false
        run.update(facts: currentFacts())
        perform(run.allowAnswered(PermissionWatch.sample(analyzer: analyzer)))
    }

    /// The facts the pages state, read now: the vision switch, the shortcuts that failed, and speech.
    private func currentFacts() -> FirstRunFacts {
        var failed: [String] = []
        let ids = owner?.model.failed ?? []
        if ids.contains(1) { failed.append(FirstRun.mainKeyName) }
        if ids.contains(2) { failed.append(FirstRun.stopKeyName) }
        return FirstRunFacts(localModels: run.facts.localModels, speechOn: Self.speechOn(defaults),
                             visionOn: defaults.bool(forKey: PermissionChange.visionKey), failedShortcuts: failed)
    }

    /// The always listening switch and the login item, as stored and as macOS reports them. Reads only.
    private func readSwitches() -> FirstRunSwitches {
        let wake = ExperimentalFlags.effective(WakeListener.key, defaults)
        if checkMode { return FirstRunSwitches(wake: wake, login: .off, listening: false, onDevice: true) }
        // "On" only while the listener is armed, and the reason when on-device recognition is missing.
        let armed = owner?.wakeListener.armed ?? false
        return FirstRunSwitches(wake: wake, login: LoginItem().state, listening: armed,
                                onDevice: SpeechWakeRecogniser.onDeviceAvailable)
    }

    /// About once a second, and only while a permission page is on screen.
    private func updatePermissionTimer() {
        let wanted = holding && panelShowing && !checkMode && !run.finished && run.page.permission != nil
        guard wanted else {
            permissionTimer?.invalidate()
            permissionTimer = nil
            return
        }
        guard permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
        timer.tolerance = TimerPolicy.tolerance(forInterval: 1)
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    // MARK: Input

    func press(_ id: String) {
        guard let control = FirstRunControl(rawValue: id) else { return }
        lastInput = Date()
        inFrontByPerson = true
        if control == .stop { pendingStart = ProcessInfo.processInfo.systemUptime }
        // A fresh reading first, so Allow never acts on a stale "off".
        if control != .stop { refreshPermissions() }
        perform(run.press(control))
    }

    /// The main key (Option Space) on this page. Down opens one capture, up closes it, as everywhere else.
    /// `byPerson` is false for the always listening wake word, which never brings setup forward or makes it key.
    func mainKey(held: Bool, byPerson: Bool = true) {
        // The wake word never answers setup: no capture, practice, page move or setting (core holds the rule too).
        guard byPerson else { perform(run.mainKey(byPerson: false)); return }
        lastInput = Date()
        // The person's main key always brings setup back in front, for example from System Settings.
        if byPerson {
            inFrontByPerson = true
            if !checkMode, let panel = owner?.panel { panel.makeKeyAndOrderFront(nil) }
        }
        if !checkMode { owner?.startedByKey = held }
        refreshPermissions()
        heldKey = held
        perform(run.mainKey(byPerson: true))
    }

    private var heldKey = false

    func recognised(_ text: String) {
        let at = ProcessInfo.processInfo.systemUptime
        capture = nil
        owner?.startedByKey = false
        lastInput = Date()
        let lowered = FirstRunControl.spoken(text) == .stop
        if lowered { pendingStart = at }
        perform(run.hear(text))
    }

    /// The capture closed or could not start. The page says the real reason, in its own words, and names only
    /// controls that are on the page. The capture's own line, which names controls from other screens, is not shown.
    private func captureFailed(_ reason: String) {
        capture = nil
        owner?.startedByKey = false
        perform(run.captureEnded(FirstRunCaptureFailure.from(reason)))
    }

    // MARK: Effects

    /// `rebuild` is false for a demo tick, so a running scan keeps moving towards the Stop row.
    private func perform(_ effects: [FirstRunEffect], rebuild: Bool = true) {
        for effect in effects {
            switch effect {
            case .speak(let text): say(text)
            case .openPrompt(let kind): prompt(kind)
            case .openSettings(let kind): openSettings(kind)
            case .recheckPermissions: refreshPermissions()
            case .openCapture(let kind): openCapture(kind)
            case .startStopDemo: startDemo()
            case .haltEverything: halt(silently: false)
            case .setWake(let on): setWake(on)
            case .setLogin(let on): setLogin(on)
            case .readSwitches: perform(run.switchesRead(readSwitches()))
            case .save: save()
            case .close(let exit): close(exit)
            }
        }
        announce(run.message)
        if rebuild, scan != nil { rebuildScan() }
        updatePermissionTimer()
        objectWillChange.send()
    }

    private func say(_ text: String) {
        guard Self.speechOn(defaults), !NSWorkspace.shared.isVoiceOverEnabled, !checkMode, let owner, capture == nil else { return }
        owner.speech.start(text, progress: { _ in }, finished: {})
    }

    private func announce(_ message: String, high: Bool = false) {
        guard !message.isEmpty, message != lastAnnounced, let panel = owner?.panel, !checkMode else { return }
        lastAnnounced = message
        // A closed panel cannot speak, so the app itself carries the line once setup has gone.
        let element: Any = panel.isVisible ? panel as Any : NSApp as Any
        let level = high ? NSAccessibilityPriorityLevel.high : NSAccessibilityPriorityLevel.medium
        NSAccessibility.post(element: element, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: level.rawValue])
    }

    /// Only ever opens the system's own prompt, or the Settings pane when macOS will not ask again. The grant is the
    /// person's own action there, and is seen only by reading the permission again.
    private func prompt(_ kind: PermissionKind) {
        guard let owner, !checkMode else { return }
        // Read again as soon as macOS has the answer, without waiting for the timer.
        let answered: @MainActor () -> Void = { [weak self] in self?.allowAnswered() }
        switch kind {
        case .microphone: owner.voice.enable(micOnly: true, answered: answered)
        case .speech: owner.voice.enable(speechOnly: true, answered: answered)
        case .accessibility: owner.access()
        case .screenRecording:
            if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        }
    }

    private func openSettings(_ kind: PermissionKind) {
        guard !checkMode, let url = URL(string: PermissionRecovery.content(for: kind).settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    private func setWake(_ on: Bool) {
        // The same switch Settings shows. Turning it on needs no confirmation sheet because it does not let Proxa act.
        guard !checkMode else { return }
        ExperimentalFlags.set(WakeListener.key, on, defaults)
        // Bring the listener in line now, so the read back says whether it is really listening.
        owner?.syncWake()
    }

    /// The page then reads the item back (`readSwitches`) and says what macOS did, including approval in Login Items.
    private func setLogin(_ on: Bool) {
        guard !checkMode else { return }
        _ = try? LoginItem().set(on)
    }

    private func save() {
        if let text = FirstRunStore.encode(run.saved) { defaults.set(text, forKey: FirstRunStore.stateKey) }
    }

    private func close(_ exit: FirstRunExit) {
        defaults.set(true, forKey: Self.seenKey)
        if exit == .completed { defaults.set(true, forKey: FirstRunStore.doneKey) }
        defaults.removeObject(forKey: FirstRunStore.stateKey)
        holding = false
        idle?.invalidate(); idle = nil
        endScan()
        owner?.openDrive()
    }

    // MARK: Capture and the Stop demo

    private func openCapture(_ kind: FirstRunCapture) {
        guard !checkMode, let owner else { return }
        owner.speech.stop()
        capture?.cancel()
        let voice = Voice()
        voice.practiceRecognition = true
        voice.installed = owner.voice.installed
        voice.localFailure = owner.voice.localFailure
        voice.execute = { [weak self, weak voice] text in
            guard let self, let voice, self.capture === voice else { return }
            self.recognised(text)
        }
        voice.review = { [weak self, weak voice] text in
            guard let self, let voice, self.capture === voice else { return }
            self.recognised(text)
        }
        voice.spokenStop = { [weak self, weak voice] in
            guard let self, let voice, self.capture === voice else { return }
            self.recognised("stop")
        }
        voice.report = { [weak self, weak voice] message in
            guard let self, let voice, self.capture === voice else { return }
            if !voice.active { self.captureFailed(message) } else { self.owner?.reportCaptureStatus(message) }
        }
        capture = voice
        voice.begin(handsFree: !heldKey, limit: 15)
    }

    func releaseKey() {
        guard heldKey else { return }
        heldKey = false
        capture?.release()
    }

    private func startDemo() {
        demo?.invalidate()
        demo = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickDemo() }
        }
    }

    private func tickDemo() {
        perform(run.demoTick(), rebuild: false)
    }

    /// The real Stop path. Everything the first run owns closes first, then `App.stop()` runs exactly as the toolbar
    /// button does, and `stopEnded` measures from the recognised word (or the press) until all of it had halted.
    private func halt(silently: Bool) {
        let begun = ProcessInfo.processInfo.systemUptime
        if pendingStart == nil { pendingStart = begun }
        closeOwned()
        guard !silently, let owner else { pendingStart = nil; return }
        owner.stop()
    }

    private func closeOwned() {
        demo?.invalidate(); demo = nil
        capture?.cancel(); capture = nil
        heldKey = false
        owner?.startedByKey = false
        owner?.speech.stop()
    }

    // MARK: The Stop hooks, called from App's one Stop path

    /// First thing in `App.interrupt`. Any Stop, from any source, passes through here.
    func stopBegan() {
        guard holding else { return }
        stopStart = pendingStart ?? ProcessInfo.processInfo.systemUptime
        pendingStart = nil
        // A Stop in the middle of a practice, or with a capture or the demo open, keeps the page. A Stop on any
        // other page closes it as Stop always has, and the person resumes from the Proxa menu.
        keepPage = run.page.isPractice || capture != nil || demo != nil
        closeOwned()
        // The same Stop, seen from the page: idempotent when the page asked for it.
        _ = run.press(.stop)
    }

    var everythingHalted: Bool {
        guard let owner else { return demo == nil && capture == nil }
        return demo == nil && capture == nil && !owner.speech.isSpeaking && owner.voice.isClosed
    }

    /// Last thing in `App.interrupt`. The page stays on screen, and a Stop practice try is scored.
    func stopEnded() {
        guard holding, let start = stopStart else { return }
        stopStart = nil
        if keepPage { owner?.present(.idle, page: .welcome) }
        if !keepPage {
            // Stop closed setup. Say how to come back, and keep the place for the Proxa menu.
            run.closedByStop()
            save()
            owner?.reportCaptureStatus(FirstRun.closedByStopLine)
            announce(FirstRun.closedByStopLine, high: true)
        }
        keepPage = false
        if run.stop.phase == .stopping {
            let millis = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            perform(run.stopFinished(millis: millis, everythingHalted: everythingHalted))
        } else {
            objectWillChange.send()
        }
    }

    // MARK: Idle

    private func startIdle() {
        idle?.invalidate()
        idle = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.visible, Date().timeIntervalSince(self.lastInput) >= 20 else { return }
                self.perform(self.run.timeout())
            }
        }
    }

    // MARK: One switch

    var scanning: Bool { scan != nil }

    func toggleScan() {
        if scan != nil { endScan() } else { rebuildScan() }
    }

    private func rebuildScan() {
        scan = SwitchScan(rows: run.actions.count, speed: owner?.scanSpeed ?? 2)
        showRow()
        scheduleAdvance()
    }

    private func endScan() {
        scanTimer?.invalidate(); scanTimer = nil
        scan = nil
        scanRow = nil
    }

    private func showRow() {
        guard let scan else { scanRow = nil; return }
        let actions = run.actions
        switch scan.target {
        case .row(let index) where actions.indices.contains(index):
            scanRow = actions[index].control.rawValue
            announce(actions[index].title)
        default:
            scanRow = FirstRunControl.stop.rawValue
            announce("Stop")
        }
    }

    private func scheduleAdvance() {
        scanTimer?.invalidate()
        guard let scan else { return }
        scanTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(scan.speed), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.scan != nil else { return }
                self.scan?.advance()
                self.showRow()
                self.scheduleAdvance()
            }
        }
    }

    /// Space while a scan runs chooses the highlighted row. The row is a control of this page, or Stop.
    private func chooseScanRow() {
        guard let scan else { return }
        let actions = run.actions
        var control = FirstRunControl.stop
        if case .row(let index) = scan.target, actions.indices.contains(index) { control = actions[index].control }
        if control == .stop { endScan() }
        press(control.rawValue)
    }

    /// Called first by `App.handleSwitch`. While a scan runs, Space chooses the highlighted row. With no scan, a bare
    /// Space starts one, but only while no control has keyboard focus (Full Keyboard Access off, and no text or
    /// control first responder), so a keyboard user's Space on a focused button is never taken.
    func handleSwitch(_ event: NSEvent) -> Bool {
        guard event.keyCode == kVK_Space, event.type == .keyDown || event.type == .keyUp else { return false }
        let bare = event.modifierFlags.intersection([.command, .option, .control, .shift, .function]).isEmpty
        let panel = owner?.panel
        let inFront = bare && event.window === panel && panel?.isKeyWindow == true && panel?.isVisible == true
        if spaceStartedScan {
            if event.type == .keyUp { spaceStartedScan = false }
            if event.type == .keyUp || event.isARepeat { return true }
            spaceStartedScan = false
        }
        if scan == nil {
            guard event.type == .keyDown, !event.isARepeat, inFront, inFrontByPerson, let panel, Self.noControlFocused(panel) else { return false }
            spaceStartedScan = true
            lastInput = Date()
            rebuildScan()
            objectWillChange.send()
            return true
        }
        let eligible = inFront
        switch switchKey.handle(down: event.type == .keyDown, repeating: event.isARepeat, eligible: eligible) {
        case .pass: return false
        case .consume: return true
        case .select:
            lastInput = Date()
            chooseScanRow()
            return true
        }
    }

    /// True when Space would not press anything: Full Keyboard Access is off and no text field or control is first
    /// responder. With Full Keyboard Access on, a SwiftUI button may hold focus, so Space is left to it and the
    /// "Use one switch" button starts the scan instead.
    static func noControlFocused(_ panel: NSWindow) -> Bool {
        guard !NSApp.isFullKeyboardAccessEnabled else { return false }
        let responder = panel.firstResponder
        return !(responder is NSText) && !(responder is NSControl)
    }

    // MARK: What the view draws

    var pageData: FirstRunPageData {
        let screen = run
        var practice: FirstRunPracticeData?
        if screen.page == .sayName {
            var slots = [FirstRunPracticeData.Slot](repeating: .waiting, count: NamePractice.needed)
            for index in 0..<min(screen.name.heard, NamePractice.needed) { slots[index] = .heard }
            practice = FirstRunPracticeData(kind: .name, slots: slots, feedback: screen.name.feedback,
                                            tips: screen.name.showsTips ? NamePractice.tips : [])
        } else if screen.page == .stopPractice {
            var slots = [FirstRunPracticeData.Slot](repeating: .waiting, count: StopPractice.needed)
            for index in 0..<min(screen.stop.successes, StopPractice.needed) { slots[index] = .heard }
            var timing = ""
            if let millis = screen.stop.lastMillis, screen.stop.lastHalted == true { timing = "Last Stop: everything halted in \(millis) milliseconds." }
            practice = FirstRunPracticeData(kind: .stop, slots: slots, running: screen.stop.demoRunning, count: screen.stop.count,
                                            feedback: screen.stop.feedback, timing: timing)
        }
        let title: String
        switch screen.page {
        case .welcome: title = "Welcome to Proxa"
        case .voiceAccess: title = "Let Proxa hear you"
        case .accessibility: title = "Allow desktop control"
        case .screenRecording: title = "Allow screen reading"
        case .sayName: title = "Say the name"
        case .stopPractice: title = "Practise Stop"
        case .brain: title = "What thinks for Proxa"
        case .alwaysOn: title = "Always on, if you want it"
        case .done: title = "You are set"
        }
        let actions = screen.actions.map {
            FirstRunActionData(id: $0.control.rawValue, title: $0.title, hint: $0.hint, key: $0.key, primary: $0.primary)
        }
        return FirstRunPageData(progress: screen.page.progress, title: title, lines: screen.shown, status: screen.status,
                                message: screen.message, actions: actions, practice: practice)
    }
}

/// The first run page. The panel's own Stop button stays on screen above it.
@MainActor struct FirstRunHostView: View {
    @ObservedObject var host: FirstRunHost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FirstRunContent(page: host.pageData, press: { host.press($0) }, still: reduceMotion, scanning: host.scanRow)
                Button(action: host.toggleScan) {
                    Text(host.scanning ? "Stop scanning" : "Use one switch")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: FirstRunButtonStyle.minHeight)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(host.scanning ? "Stop scanning" : "Use one switch")
                .accessibilityHint(host.scanning ?
                    "Stops the highlight moving. Space no longer chooses." :
                    "Highlights each control in turn. Press Space to choose the highlighted one. The last stop in the scan is Stop.")
            }
            .padding(24)
        }
        .frame(width: 440, height: 600)
        .glass(24, adaptive: true)
        .onAppear { host.appear() }
        .onDisappear { host.disappear() }
    }
}

@MainActor extension App {
    /// Settings, Always on. Walks the first run pages again. Nothing in the system changes until a page is used.
    func startFirstRunAgain() -> Bool {
        guard island.phase == .idle, !island.exclusive else { return false }
        firstRun.restart()
        showVoiceSetup()
        return island.page == .welcome
    }

    /// The headless walk the smoke check runs: a throwaway host with its own defaults, no owner and no microphone.
    func checkFirstRunPages() {
        let suite = "proxa.firstrun.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let host = FirstRunHost(defaults: defaults, checkMode: true)
        let none = PermissionSnapshot(microphone: false, speech: false, accessibility: false, screenRecording: false)
        let all = PermissionSnapshot(microphone: true, speech: true, accessibility: true, screenRecording: true)
        host.refreshPermissionsForCheck(none)
        var seen: [FirstRunPage] = [host.run.page]
        host.press("next")
        seen.append(host.run.page)
        host.refreshPermissionsForCheck(all)
        for _ in 0..<40 where !host.run.finished {
            let page = host.run.page
            switch page {
            case .sayName, .stopPractice: host.press("skip")
            case .alwaysOn: host.press("no"); host.press("no"); host.press("next")
            case .done: host.press("finish")
            default: host.press("next")
            }
            if host.run.page != page && !host.run.finished { seen.append(host.run.page) }
        }
        precondition(seen == FirstRunPage.allCases, "the headless walk reaches every page")
        precondition(host.run.finished && host.run.exit == .completed, "the headless walk finishes")
        precondition(host.capture == nil && !host.run.wakeChosen && !host.run.loginChosen, "the walk opened and changed nothing")
        precondition(defaults.bool(forKey: FirstRunStore.doneKey) && defaults.object(forKey: WakeListener.key) == nil, "only the done mark was written")
        precondition(!voice.active && rehearsal == nil, "no microphone in the walk")
        print("First run pages walked headlessly, no microphone, nothing granted or registered passed")
    }
}

extension FirstRunHost {
    /// For the headless check only: a reading that did not come from the system.
    func refreshPermissionsForCheck(_ snapshot: PermissionSnapshot) {
        precondition(checkMode)
        perform(run.observe(snapshot))
    }
}
