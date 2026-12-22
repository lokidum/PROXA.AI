import AppKit
import Carbon

/// Head and eye pointer input. macOS Head Pointer and eye tracker software move the system pointer. This reads
/// that pointer location, hands it to `GazeEngine` in core (which decides everything), and carries out the one
/// press the engine asks for. It reads no camera, installs no event tap and asks for no permission.
///
/// Dwell is behind `proxa.pointer.dwell`, off by default, and starts resting. A dwell press goes through the
/// executor with `noCard`, so it presses only what a spoken press of that named control presses without a card.
/// Nothing here can answer a review card: the card is a window of its own with real buttons, and this file never
/// reaches it.
@MainActor final class GazeSession {
    struct Context {
        let snapshot: ScreenSnapshot
        let binding: ScreenBinding
        let onset: GuideOnset
        let origin: AppIdentity
        let targets: [GazeTarget]
        let at: ContinuousClock.Instant
    }

    /// What one read of the front window came to.
    enum Reading {
        case context(Context)
        /// A sheet, a modal window or a dialog is in front. Nothing is read and nothing counts down.
        case dialog
        case none
    }

    static let signature: OSType = 0x50525A47
    static let confirmID: UInt32 = 1
    static let pauseID: UInt32 = 2
    static let refreshGap = 0.7
    nonisolated(unsafe) static weak var shared: GazeSession?

    var engine = GazeEngine()
    var gate = GazePressGate()
    /// The ring window is made the first time dwell shows it, so with the key off no window exists.
    private var ringStorage: GazeRing?
    var ring: GazeRing {
        if let made = ringStorage { return made }
        let made = GazeRing()
        ringStorage = made
        return made
    }
    var ringWindow: NSWindow? { ringStorage?.window }
    func hideRing() { ringStorage?.hide() }
    private(set) var resting = true
    private(set) var running = false
    private(set) var state = "Dwell to click is off."
    private(set) var context: Context?
    private var dialogSeen: (origin: AppIdentity, at: ContinuousClock.Instant)?
    private let epoch = ContinuousClock.now
    private var timer: Timer?
    private var reading = false
    private var lastRead = -10.0
    private var pressTask: Task<Void, Never>?
    /// True while a dwell press is on its way. Read by plain Escape (apps/macos/EscapeState.swift); Stop cancels it.
    var pressing: Bool { pressTask != nil }
    /// True while a dwell is locked on a target, before it becomes a press, or a press is on its way.
    var dwelling: Bool { pressTask != nil || engine.lock != nil }
    /// A countdown or a ready control, or a press on its way: dwell is about to act. Narrower than `dwelling`,
    /// whose cooldown lock stays after every cancel, so setup can open once dwell is idle.
    var aboutToAct: Bool { pressTask != nil || engine.countingOrReady }
    private var handler: EventHandlerRef?
    private var confirmKey: (ref: EventHotKeyRef, text: String)?
    private var pauseKey: (ref: EventHotKeyRef, text: String)?
    weak var menuItem: NSMenuItem?
    var wasEnabled = false
    var cue: ((String) -> Void)?
    var facts: (() -> GazeRules.Facts)?
    var screenFrames: (() -> [CGRect])?
    var proxaFrames: (() -> [CGRect])?
    var front: (() -> AppIdentity?)?
    var read: ((AppIdentity) async -> Reading)?
    var press: ((GazeTarget, Context, Bool) -> Void)?

    /// Seconds on a clock that keeps counting through sleep.
    func now() -> Double {
        let d = ContinuousClock.now - epoch
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    /// The smoothed point while sampling is running and fresh, otherwise the plain pointer.
    func pointerNow() -> CGPoint {
        if running, let point = engine.smoothed { return point }
        return NSEvent.mouseLocation
    }

    /// How far the pointer may have moved during a question. A mouse holds still. A head or eye pointer does not.
    var slack: Double { running ? GazeSettings.fixationRadius : 6 }

    var dwellSeconds: Double {
        GazeSettings.dwell(UserDefaults.standard.object(forKey: GazeSettings.dwellSecondsKey) as? Double ?? GazeSettings.defaultDwell)
    }

    var toleranceValue: Double {
        GazeSettings.tolerance(UserDefaults.standard.object(forKey: GazeSettings.toleranceKey) as? Double ?? GazeSettings.defaultTolerance)
    }

    var enabled: Bool { ExperimentalFlags.effective(GazeSettings.dwellKey) }
    var isResting: Bool { resting }
    var dwellReady: Bool { engine.isReady }

    var confirmCombo: GazeKeys.Combo {
        GazeKeys.confirm(stored: UserDefaults.standard.string(forKey: GazeSettings.confirmKeyKey))
    }

    var pauseCombo: GazeKeys.Combo {
        GazeKeys.pause(stored: UserDefaults.standard.string(forKey: GazeSettings.pauseKeyKey), confirm: confirmCombo)
    }

    // MARK: Start, stop, rest

    func refresh() {
        wasEnabled = enabled
        engine.dwell.setSeconds(dwellSeconds)
        defer { syncKeys(); updateMenu() }
        guard enabled else {
            shutDown()
            state = "Dwell to click is off."
            return
        }
        installHandler()
        if resting {
            stopTimer()
            state = "Dwell is resting."
        } else {
            startTimer()
            state = "Dwell is on."
        }
    }

    private func updateMenu() {
        menuItem?.isHidden = !enabled
        menuItem?.title = resting ? "Resume dwell" : "Pause dwell"
    }

    func setResting(_ value: Bool) {
        guard enabled else { return }
        resting = value
        if value {
            cancel(.paused)
            hideRing()
        } else {
            engine.resume()
        }
        refresh()
    }

    func toggle() { setResting(!resting) }

    private func shutDown() {
        stopTimer()
        cancel(.paused)
        hideRing()
        context = nil
        dialogSeen = nil
        resting = true
    }

    private var activeInterval: Double { max(GazeSettings.sampleInterval, 1 / GazeSettings.maxSamplesPerSecond) }
    private var tickInterval: Double = 0

    private func startTimer() {
        guard timer == nil else { return }
        running = true
        schedule(activeInterval)
    }

    private func schedule(_ interval: Double) {
        timer?.invalidate()
        tickInterval = interval
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // A few milliseconds of slack lets the system batch this wake-up. The engine works from timestamps, not tick counts.
        timer?.tolerance = TimerPolicy.tolerance(forInterval:interval)
    }

    /// Once a second while dwell is paused, the screen is locked or the displays sleep (core/GazePace.swift), and
    /// back to the sample rate on the first tick after that ends.
    private func pace(paused: Bool) {
        guard timer != nil else { return }
        let power = ScreenPower.shared
        let wanted = GazePace.interval(paused: paused, screenLocked: power.screenLocked, displaysAsleep: power.displaysAsleep,
                                       active: activeInterval)
        if wanted != tickInterval { schedule(wanted) }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        tickInterval = 0
        running = false
        engine.resume()
    }

    /// Speech, Stop, a key, a switch, a click or pausing. Ends a countdown, hides the ring, and renews the press
    /// token, so a press already on its way finds it stale. Speech does not end "ready", because "Proxa confirm"
    /// is speech, but it does stop a press in flight.
    func cancel(_ why: GazeCancel) {
        gate.cancel(why)
        pressTask?.cancel()
        pressTask = nil
        let event = engine.cancel(why, at: now())
        if why != .speech || event != .none { hideRing() }
        syncKeys()
    }

    // MARK: One tick

    private func frame(now t: Double) -> GazeFrame? {
        let fresh = ContinuousClock.now
        let current = front?()
        if let seen = dialogSeen, seen.origin == current,
           fresh - seen.at < .seconds(GazeSettings.contextFreshness) {
            return GazeFrame(generation: UUID(), window: 0, bundle: seen.origin.bundle, windowOnly: false, partial: false,
                             inDialog: true, targets: [], fresh: true)
        }
        guard let held = context, held.origin == current else { return nil }
        let isFresh = fresh - held.at < .seconds(GazeSettings.contextFreshness)
        return GazeFrame(generation: held.snapshot.generation, window: held.snapshot.window.id, bundle: held.snapshot.bundle,
                         windowOnly: held.snapshot.windowOnly, partial: held.snapshot.partial, inDialog: false,
                         targets: held.targets, fresh: isFresh)
    }

    private func tick() {
        defer { syncKeys() }
        let t = now()
        guard let facts = facts?() else { return }
        let paused = GazeRules.pause(facts) != nil
        pace(paused: paused)
        // No pointer sample is read while any pause is in force.
        let raw: CGPoint? = paused ? nil : NSEvent.mouseLocation
        var edge = false
        if let raw { edge = GazeRest.resting(raw, screens: screenFrames?() ?? [], proxa: proxaFrames?() ?? []) }
        if !paused, !edge, let origin = front?() { refreshContext(origin: origin, t: t) }
        let input = GazeEngine.Input(time: t, raw: raw, facts: facts, rest: edge, buttonDown: NSEvent.pressedMouseButtons != 0,
                                     frame: paused ? nil : frame(now: t), tolerance: toleranceValue,
                                     top: Double(NSScreen.screens.first?.frame.maxY ?? 0))
        let out = engine.step(input)
        if let why = out.paused {
            state = GazeRules.resting(why)
            hideRing()
            return
        }
        syncKeys()
        state = "Dwell is on."
        handle(out.event)
        if let subject = engine.dwell.subject {
            let words = GazeRules.Ring.text(label: subject.label, state: engine.dwell.phase, progress: out.progress,
                                            eligibility: out.eligibility, confirmKey: confirmKeyRegistered)
            let caption = engine.isReady ? GazeRules.readySentence(confirmKey: confirmKeyRegistered) : subject.label
            ring.show(around: Self.appKit(subject.frame), caption: caption, fill: out.progress, ready: engine.isReady, spoken: words)
            ring.announce(engine.isReady ? words : "")
        } else {
            hideRing()
        }
    }

    private func handle(_ event: GazeDwell.Event) {
        switch event {
        case .none, .started, .confirm:
            break
        case .press(let target):
            if let held = context { press?(target, held, true) }
        case .ready(let target):
            cue?(GazeRules.readySentence(confirmKey: confirmKeyRegistered) + ": " + (target.label.isEmpty ? "this control" : target.label))
        case .cancelled:
            hideRing()
        }
    }

    // MARK: Confirm

    /// "Proxa confirm" and the confirm key. Bound to what was announced: the control is found again in the
    /// current reading and must have the same name, role and place, and the pointer must still pick it.
    func confirmNow() {
        let top = Double(NSScreen.screens.first?.frame.maxY ?? 0)
        let result = engine.confirm(time: now(), frame: frame(now: now()), tolerance: toleranceValue, top: top)
        switch result {
        case .press(let target):
            hideRing()
            if let held = context { press?(target, held, false) }
        case .changed:
            hideRing()
            cue?(GazeRules.changed)
        case .nothing:
            cue?(GazeRules.nothingReady)
        }
        syncKeys()
    }

    // MARK: Snapshot

    private func refreshContext(origin: AppIdentity, t: Double) {
        let age = context.map { ContinuousClock.now - $0.at } ?? .seconds(100)
        let stale = context.map { $0.origin != origin } ?? true || age > .milliseconds(1500)
        guard !reading, stale || engine.steady, t - lastRead >= Self.refreshGap else { return }
        reading = true
        lastRead = t
        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await self.read?(origin) ?? .none
            self.reading = false
            switch result {
            case .context(let fresh):
                self.context = fresh
                self.dialogSeen = nil
            case .dialog:
                self.context = nil
                self.dialogSeen = (origin, ContinuousClock.now)
                self.cancel(.paused)
            case .none:
                if stale { self.context = nil }
                self.dialogSeen = nil
            }
        }
    }

    // MARK: Spaces

    /// AppKit points start at the bottom left. Accessibility frames start at the top left of the main display.
    static func quartz(_ point: CGPoint) -> CGPoint {
        GazeEngine.quartz(point, top: Double(NSScreen.screens.first?.frame.maxY ?? 0))
    }

    static func appKit(_ frame: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }

    // MARK: Hot keys (no permission, no event tap)

    private func installHandler() {
        guard handler == nil else { return }
        var events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == GazeSession.signature else { return OSStatus(eventNotHandledErr) }
            let id = key.id
            MainActor.assumeIsolated { GazeSession.shared?.hotKey(id) }
            return noErr
        }, 1, &events, nil, &handler)
        if status == noErr { Self.shared = self } else { handler = nil }
    }

    private func hotKey(_ id: UInt32) {
        guard enabled, !resting else { return }
        if id == Self.pauseID {
            setResting(true)
            cue?(GazeRules.rested)
        } else if id == Self.confirmID {
            confirmNow()
        }
    }

    /// Registers exactly the keys that may exist now, and removes the others. Called after every tick, every
    /// cancel and every change, so no way out of "ready" can leave the confirm key behind.
    func syncKeys() {
        let wanted = GazeKeys.wanted(enabled: enabled, resting: resting, ready: engine.isReady)
        confirmKey = reconcile(confirmKey, wanted: wanted.confirm, combo: confirmCombo, id: Self.confirmID)
        pauseKey = reconcile(pauseKey, wanted: wanted.pause, combo: pauseCombo, id: Self.pauseID)
    }

    /// A key that could not be registered (another app holds it) is not tried again for a few seconds, unless
    /// the person picks a different one, so a taken key costs nothing at 20 samples a second.
    private var keyFailures: [UInt32: (text: String, until: ContinuousClock.Instant)] = [:]
    static let retryAfter = Duration.seconds(5)

    /// Said in Settings when a wanted key could not be registered, or was changed because both were the same.
    private(set) var keyProblem: String?

    private func reconcile(_ held: (ref: EventHotKeyRef, text: String)?, wanted: Bool, combo: GazeKeys.Combo,
                           id: UInt32) -> (ref: EventHotKeyRef, text: String)? {
        if let held, wanted, held.text == combo.text { return held }
        if let held { UnregisterEventHotKey(held.ref) }
        guard wanted, handler != nil, let code = Self.keyCode(combo.key) else {
            if !wanted { keyFailures[id] = nil; updateKeyProblem() }
            return nil
        }
        if let failed = keyFailures[id], failed.text == combo.text, ContinuousClock.now < failed.until { return nil }
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(code, Self.modifierMask(combo), EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard result == noErr, let ref else {
            keyFailures[id] = (combo.text, ContinuousClock.now.advanced(by: Self.retryAfter))
            updateKeyProblem()
            return nil
        }
        keyFailures[id] = nil
        updateKeyProblem()
        return (ref, combo.text)
    }

    private func updateKeyProblem() {
        var lines: [String] = []
        if keyFailures[Self.confirmID] != nil { lines.append("The confirm key could not be used. Another app may hold it. Say Proxa confirm instead, or pick another key.") }
        if keyFailures[Self.pauseID] != nil { lines.append("The pause key could not be used. Another app may hold it. Say Proxa, rest dwell instead, or pick another key.") }
        keyProblem = lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    var confirmKeyRegistered: Bool { confirmKey != nil }
    var pauseKeyRegistered: Bool { pauseKey != nil }

    static func keyCode(_ key: String) -> UInt32? {
        switch key {
        case "return": return UInt32(kVK_Return)
        case "space": return UInt32(kVK_Space)
        case "p": return UInt32(kVK_ANSI_P)
        case "g": return UInt32(kVK_ANSI_G)
        case "k": return UInt32(kVK_ANSI_K)
        default: return nil
        }
    }

    static func modifierMask(_ combo: GazeKeys.Combo) -> UInt32 {
        var mask = 0
        for one in combo.modifiers {
            switch one {
            case .control: mask |= controlKey
            case .shift: mask |= shiftKey
            case .command: mask |= cmdKey
            case .option: mask |= optionKey
            }
        }
        return UInt32(mask)
    }

    // MARK: Press bookkeeping

    func begin(_ work: @escaping @MainActor (UUID) async -> Void) {
        let mine = gate.begin()
        pressTask?.cancel()
        pressTask = Task { @MainActor [weak self] in
            await work(mine)
            if self?.gate.isCurrent(mine) == true { self?.pressTask = nil }
        }
    }

    func current(_ mine: UUID) -> Bool { gate.isCurrent(mine) && !Task.isCancelled }
}

@MainActor extension App {
    /// The pointer for every question about "this" and "that": smoothed while dwell sampling runs.
    func gazePoint() -> CGPoint { gaze.pointerNow() }
    var gazeSlack: Double { gaze.slack }

    /// Wires the session to the app. Called once at launch. Sampling starts only if the key is on.
    func setUpGaze() {
        gaze.cue = { [weak self] text in self?.spokenCue(text) }
        gaze.front = { [weak self] in self?.appWorkspace.active }
        gaze.screenFrames = { NSScreen.screens.map { $0.frame } }
        gaze.proxaFrames = { [weak self] in
            guard let self else { return [] }
            return NSApp.windows.filter { $0.isVisible && !$0.ignoresMouseEvents && $0 !== self.gaze.ringWindow }.map { $0.frame }
        }
        gaze.facts = { [weak self] in self?.gazeFacts() ?? GazeRules.Facts() }
        gaze.read = { [weak self] origin in await self?.gazeRead(origin) ?? .none }
        gaze.press = { [weak self] target, context, withoutCard in
            self?.gazePress(target, context: context, withoutCard: withoutCard)
        }
        gaze.refresh()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.gaze.enabled != self.gaze.wasEnabled else { return }
                self.gaze.refresh()
            }
        }
    }

    @objc func toggleDwell() {
        guard gaze.enabled else { return }
        gaze.toggle()
        spokenCue(gaze.isResting ? GazeRules.rested : GazeRules.resumed)
    }

    private func gazeFacts() -> GazeRules.Facts {
        var facts = GazeRules.Facts()
        facts.featureOn = gaze.enabled
        facts.resting = gaze.isResting
        facts.frontBundle = appWorkspace.active?.bundle ?? ""
        facts.reviewCardShowing = agentExecutor.reviewing || island.request != nil
        facts.setupShowing = island.page == .welcome || firstRun.holdsPage
        facts.systemDialog = NSApp.modalWindow != nil
        facts.secureInput = IsSecureEventInputEnabled()
        facts.meetingRecording = model.meetingLive
        facts.secondsSinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        // The confirm key is a key press too. While a control is ready and that key is registered, holding its
        // modifiers is not typing, so the press cannot end "ready" before the hot key event arrives.
        var held = Set<GazeKeys.Modifier>()
        let flags = NSEvent.modifierFlags
        if flags.contains(.control) { held.insert(.control) }
        if flags.contains(.shift) { held.insert(.shift) }
        if flags.contains(.command) { held.insert(.command) }
        if flags.contains(.option) { held.insert(.option) }
        if GazeKeys.typingIgnored(ready: gaze.dwellReady, registered: gaze.confirmKeyRegistered, held: held, combo: gaze.confirmCombo) {
            facts.secondsSinceKey = .infinity
        }
        return facts
    }

    /// What Accessibility says about the focused window, read only: a sheet, a modal window or a dialog, and a
    /// private or incognito browser window. Nil when it cannot be told, which is treated as "do not read".
    /// Every Accessibility call happens off the main thread (`gazeWindowRead`). A browser's private state comes from
    /// the verdict `WindowPrivacyMemo` keeps from one full read, taken off the main thread exactly as the pointer
    /// paths take it, checked against a fresh cheap read of the window's own values (core/GazePace.swift). A missing,
    /// stale or other-window verdict counts as private, so dwell never reads and never presses there.
    private func gazeWindowState(_ pid: pid_t) async -> (dialog: Bool, privateWindow: Bool)? {
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
        let browser = PrivateWindow.isBrowser(bundle)
        let seen = await Task.detached(priority: .userInitiated) { App.gazeWindowRead(pid: pid, browser: browser) }.value
        guard let window = seen.window else { return (true, false) }
        let kept = browser ? WindowPrivacyMemo.entry(pid: pid, window: window) : nil
        // The full read (up to 800 nodes) starts only when no verdict is kept for this window. A kept one past half
        // its life starts its own refresh (`WindowPrivacyMemo.entry`). Until a verdict arrives this read refuses.
        if browser && kept == nil { WindowPrivacyMemo.prime(pid: pid, bundle: bundle) }
        let allowed = GazePace.mayRead(browser: browser, kept: kept, fresh: seen.fresh, fullRead: seen.mayRead)
        return (seen.dialog, !allowed)
    }

    nonisolated static func gazeWindowRead(pid: pid_t, browser: Bool) -> GazeWindowRead {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        // A value, or "failed" when Accessibility could not answer for a reason other than "this window has none".
        // A failed read counts as a dialog, the same rule as the executor's, so it is never the way past a card.
        func read(_ element: AXUIElement, _ name: String) -> (value: CFTypeRef?, failed: Bool) {
            var out: CFTypeRef?
            switch AXUIElementCopyAttributeValue(element, name as CFString, &out) {
            case .success: return (out, false)
            case .noValue, .attributeUnsupported: return (nil, false)
            default: return (nil, true)
            }
        }
        let focused = read(app, "AXFocusedWindow")
        // No focused window to read counts as a dialog.
        guard let raw = focused.value, CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return GazeWindowRead(dialog: true, window: nil, fresh: nil, mayRead: nil)
        }
        let window = raw as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.05)
        let subrole = read(window, "AXSubrole")
        let role = read(window, "AXRole")
        let modal = read(window, "AXModal")
        let sheets = read(window, "AXSheets")
        let standard = read(window, "AXDefaultButton")
        let cancel = read(window, "AXCancelButton")
        let failed = subrole.failed || role.failed || modal.failed || sheets.failed || standard.failed || cancel.failed
        let dialog = GazeRules.isDialog(subrole: subrole.value as? String ?? "", role: role.value as? String ?? "",
                                        modal: (modal.value as? Bool) ?? false,
                                        sheets: (sheets.value as? [AXUIElement])?.count ?? 0,
                                        defaultButton: standard.value != nil, cancelButton: cancel.value != nil,
                                        readFailed: failed)
        let tree = BrowserManual.LiveTree(pid: pid, deadline: .now.advanced(by: .milliseconds(400)), timeout: 0.05)
        if browser {
            let reading = BrowserManual.TreeReading(tree)
            let fresh = WindowPrivacyCache.Fresh(privateFlag: reading.bool(window, "AXPrivateBrowsing"),
                                                 incognitoFlag: reading.bool(window, "AXIncognito"),
                                                 title: reading.string(window, "AXTitle") ?? "",
                                                 identifier: reading.string(window, "AXIdentifier") ?? "",
                                                 read: !reading.failed)
            return GazeWindowRead(dialog: dialog, window: window, fresh: fresh, mayRead: nil)
        }
        // The shared private-window gate (core/PrivateWindow.swift, `mayRead`): any other app a read of its window's
        // own values with nothing private.
        return GazeWindowRead(dialog: dialog, window: window, fresh: nil, mayRead: BrowserManual.mayRead(tree, window: window))
    }

    /// One read of the front window, with the same checks a spoken press makes. Read at most about once every
    /// 0.7 seconds, and only while the pointer is steady or the window has changed.
    private func gazeRead(_ origin: AppIdentity) async -> GazeSession.Reading {
        guard GazeRules.mayRead(bundle: origin.bundle), origin.pid != getpid(), AXIsProcessTrusted(),
              !IsSecureEventInputEnabled() else { return .none }
        guard let state = await gazeWindowState(origin.pid), !state.privateWindow,
              !Task.isCancelled, appWorkspace.active == origin else { return .none }
        if state.dialog { return .dialog }
        guard let window = LearningScreen.frontWindowSnapshot(origin.pid),
              let binding = ScreenBinding(window: window, displays: ScreenBinding.currentDisplays(),
                                          pointer: pointerPoint, visible: model.pointerVisible),
              let onset = GuideOnset.capture(origin, deadline: .now.advanced(by: .milliseconds(16))),
              // Gate, not confirmed: a Chrome window needs its page stamp, issued only on the shared private-window
              // gate (`PrivateWindow.stamp`), and the snapshot reader checks that gate again.
              origin.bundle != "com.google.Chrome" || onset.pageStamp != nil,
              let snapshot = await SnapshotReader.forAction(.press, origin: origin, binding: binding, onset: onset),
              !Task.isCancelled, appWorkspace.active == origin else { return .none }
        return .context(GazeSession.Context(snapshot: snapshot, binding: binding, onset: onset, origin: origin,
                                            targets: GazeTarget.list(from: snapshot), at: ContinuousClock.now))
    }

    /// A dwell or confirm press. `withoutCard` is true for a countdown that finished: the executor refuses
    /// anything that would need a review card. A confirm is the same path as a spoken "click that".
    private func gazePress(_ target: GazeTarget, context: GazeSession.Context, withoutCard: Bool) {
        gaze.begin { [weak self] mine in
            guard let self else { return }
            // The executor needs every modifier key up, and a confirm key may still hold some of them.
            for _ in 0..<40 where !NSEvent.modifierFlags.intersection([.control, .command, .shift, .option]).isEmpty {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard self.gaze.current(mine), let step = try? AgentStep.local(.press, [target.index], in: context.snapshot) else { return }
            // The reading can be 2.5 seconds old. Ask Accessibility again, now, for a dialog or sheet.
            // Read off the main thread; a press cancelled meanwhile says nothing.
            let asked = await self.gazeWindowState(context.origin.pid)
            guard self.gaze.current(mine) else { return }
            if let now = asked {
                if now.dialog || now.privateWindow { self.gaze.hideRing(); self.spokenCue(GazeRules.dialogNow); return }
            } else { self.gaze.hideRing(); self.spokenCue(GazeRules.dialogNow); return }
            let live: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return self.gaze.current(mine) && !IsSecureEventInputEnabled() && self.island.request == nil
            }
            let outcome: AgentExecutor.Result
            if withoutCard {
                outcome = await self.agentExecutor.perform(step, screen: context.snapshot, origin: context.origin,
                                                           binding: context.binding, onset: context.onset, app: self,
                                                           authorised: live, source: .person, noCard: true)
            } else {
                outcome = await self.agentExecutor.perform(step, screen: context.snapshot, origin: context.origin,
                                                           binding: context.binding, onset: context.onset, app: self,
                                                           authorised: live, source: .person, noCard: false)
            }
            guard self.gaze.current(mine), outcome != .cancelled else { return }
            if outcome == .refused { self.spokenCue(GazeRules.neverPress) } else { self.spokenCue(outcome.message) }
        }
    }

    /// "Click that", "press that", and, with dwell on, "rest dwell", "resume dwell" and "confirm". True when
    /// handled here. The same `GazeRules.route` that the voice router uses decides, so the two cannot disagree.
    func handleGazeCommand(_ raw: String, questionPending: Bool = false) -> Bool {
        let route = GazeRules.route(raw, highlightOffered: highlightTurn || pointLesson.offersClick,
                                    recentlyOffered: pointLesson.recentlyOffered, dwellOn: gaze.enabled,
                                    selfDrive: model.mode == .selfDrive, questionPending: questionPending)
        guard case .gaze(let spoken) = route else { return false }
        switch spoken {
        case .rest, .resume:
            waitForDrive()
            let want = spoken == .rest
            if gaze.isResting == want { spokenCue(want ? GazeRules.rested : GazeRules.notRested) } else {
                gaze.setResting(want)
                spokenCue(want ? GazeRules.rested : GazeRules.resumed)
            }
            return true
        case .confirm:
            waitForDrive()
            if gaze.dwellReady { gaze.confirmNow() } else { spokenCue(GazeRules.nothingReady) }
            return true
        case .clickThat, .pressThat:
            return clickFixated()
        }
    }

    /// Presses the one control the pointer rests on, through the executor with its normal tier and card rules.
    private func clickFixated() -> Bool {
        guard let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset, let point = speechPoint,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed else {
            if holdForAccessibility() { return true }
            waitForDrive()
            bubble.showRetryCue("Focus a supported window and repeat")
            return true
        }
        guard GazeRules.mayRead(bundle: origin.bundle) else {
            waitForDrive()
            spokenCue(DefaultCommand.privateApp)
            return true
        }
        gaze.cancel(.speech)
        waitForDrive()
        let quartz = GazeSession.quartz(point)
        let tolerance = gaze.toleranceValue
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.pairAllowed && self.voice.recording && self.voice.inputRunning
            }
            guard valid(), let snapshot = await SnapshotReader.forAction(.press, origin: origin, binding: binding, onset: onset),
                  valid() else {
                if !Task.isCancelled { self.bubble.showRetryCue("I couldn’t verify this window") }
                return
            }
            let targets = GazeTarget.list(from: snapshot)
            let picked = GazeSnap.snap(at: quartz, in: targets, tolerance: tolerance)
            guard case .target(let target) = picked else {
                if case .tie = picked { return self.spokenCue(GazeRules.noTarget) }
                return self.spokenCue(GazeRules.nothingThere)
            }
            guard let step = try? AgentStep.local(.press, [target.index], in: snapshot) else {
                return self.spokenCue(GazeRules.noTarget)
            }
            let outcome = await self.agentExecutor.perform(step, screen: snapshot, origin: origin, binding: binding,
                                                           onset: onset, app: self, authorised: valid, source: .person)
            guard valid(), outcome != .cancelled else { return }
            self.spokenCue(outcome.message)
        }
        return true
    }
}

/// One read of the focused window for dwell, taken off the main thread (`App.gazeWindowRead`). Never used to act.
struct GazeWindowRead: @unchecked Sendable {
    let dialog: Bool
    /// The focused window, compared whole with the window a kept verdict was taken from.
    let window: AXUIElement?
    /// A browser's fresh cheap read of the window's own flags, title and identifier.
    let fresh: WindowPrivacyCache.Fresh?
    /// Any other app's full private-window answer (`BrowserManual.mayRead`).
    let mayRead: Bool?
}
