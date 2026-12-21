import AppKit
import AVFoundation
import Carbon
import SwiftUI

/// Runs the first run. Every decision is in `FirstRun` (core). This class reads permissions with status calls that
/// never prompt, does what the effects say, keeps the place on disk, and owns the two timers (the idle repeat and
/// the Stop demo). It opens the microphone only when `FirstRun` says `openCapture`, which only a visible control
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

    static let seenKey = "proxa.voiceSetup.seen"

    init(defaults: UserDefaults = .standard, checkMode: Bool = CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") }) {
        self.defaults = defaults
        self.checkMode = checkMode
        let saved = FirstRunStore.decode(defaults.string(forKey: FirstRunStore.stateKey))
        run = FirstRun(permissions: PermissionWatch.sample(analyzer: false), facts: FirstRunFacts(speechOn: Self.speechOn(defaults)), resuming: saved)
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
        refreshPermissions()
        if run.finished { restart() }
        lastInput = Date()
        startIdle()
        if observers.isEmpty {
            let centre = NotificationCenter.default
            observers.append(centre.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshPermissions() }
            })
        }
        announce(run.message)
    }

    func disappear() {
        holding = false
        idle?.invalidate(); idle = nil
        endScan()
        halt(silently: true)
    }

    /// "Start again", from Settings. Nothing is changed in the system: the person walks the pages again.
    func restart() {
        halt(silently: true)
        defaults.removeObject(forKey: FirstRunStore.doneKey)
        perform(run.restart())
        refreshPermissions()
    }

    func refreshPermissions() {
        let analyzer = owner?.model.usesAnalyzer ?? false
        perform(run.observe(PermissionWatch.sample(analyzer: analyzer)))
    }

    // MARK: Input

    func press(_ id: String) {
        guard let control = FirstRunControl(rawValue: id) else { return }
        lastInput = Date()
        if control == .stop { pendingStart = ProcessInfo.processInfo.systemUptime }
        perform(run.press(control))
    }

    /// The main key (Option Space) on this page. Down opens one capture, up closes it, as everywhere else.
    func mainKey(held: Bool) {
        lastInput = Date()
        if !checkMode { owner?.startedByKey = held }
        heldKey = held
        perform(run.mainKey())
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

    private func captureFailed(_ reason: String) {
        capture = nil
        owner?.startedByKey = false
        perform(run.captureEnded())
        if !reason.isEmpty { owner?.reportCaptureStatus(reason) }
    }

    // MARK: Effects

    private func perform(_ effects: [FirstRunEffect]) {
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
            case .save: save()
            case .close(let exit): close(exit)
            }
        }
        announce(run.message)
        if scan != nil { rebuildScan() }
        objectWillChange.send()
    }

    private func say(_ text: String) {
        guard Self.speechOn(defaults), !NSWorkspace.shared.isVoiceOverEnabled, !checkMode, let owner, capture == nil else { return }
        owner.speech.start(text, progress: { _ in }, finished: {})
    }

    private func announce(_ message: String) {
        guard !message.isEmpty, message != lastAnnounced, let panel = owner?.panel, !checkMode else { return }
        lastAnnounced = message
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// Only ever opens the system's own prompt, or the Settings pane when macOS will not ask again. The grant is the
    /// person's own action there, and is seen only by reading the permission again.
    private func prompt(_ kind: PermissionKind) {
        guard let owner, !checkMode else { return }
        switch kind {
        case .microphone: owner.voice.enable(micOnly: true)
        case .speech: owner.voice.enable(speechOnly: true)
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
    }

    private func setLogin(_ on: Bool) {
        guard !checkMode else { return }
        let login = LoginItem()
        do {
            let state = try login.set(on)
            owner?.reportCaptureStatus(LoginOffer.note(after: state))
        } catch {
            owner?.reportCaptureStatus(LoginOffer.note(after: login.state))
        }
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
        perform(run.demoTick())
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

    /// Called first by `App.handleSwitch`. Space belongs to the scan only while a scan runs on this page, so a
    /// keyboard user's Space on a focused button is never taken.
    func handleSwitch(_ event: NSEvent) -> Bool {
        guard event.keyCode == kVK_Space, event.type == .keyDown || event.type == .keyUp else { return false }
        let bare = event.modifierFlags.intersection([.command, .option, .control, .shift, .function]).isEmpty
        let panel = owner?.panel
        let eligible = scan != nil && bare && event.window === panel && panel?.isKeyWindow == true && panel?.isVisible == true
        switch switchKey.handle(down: event.type == .keyDown, repeating: event.isARepeat, eligible: eligible) {
        case .pass: return false
        case .consume: return true
        case .select:
            lastInput = Date()
            chooseScanRow()
            return true
        }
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
