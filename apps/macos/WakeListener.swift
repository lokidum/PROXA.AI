import Foundation

/// The thing that actually holds the microphone and runs the on-device recogniser while Proxa waits for its
/// name. It is separate from `WakeListener` so the owner can be checked with no audio at all.
///
/// An armer must: use `requiresOnDeviceRecognition`, never request permission, restart recognition at every
/// final or pause so each reading is one utterance, hand every reading to `heard` and keep none, drop its
/// current recognition task and buffer on `recycle`, and release the microphone completely in `disarm`.
@MainActor protocol WakeArming: AnyObject {
    /// Nil once listening has started, or the plain reason it could not.
    func arm(heard: @escaping @MainActor (WakeHeard) -> Void, failed: @escaping @MainActor () -> Void) -> String?
    /// Drop the current recognition task, its audio and any text, and start a fresh one.
    func recycle()
    /// Called on the owner's timer: restarts, the rolling window and backoff live here.
    func tick()
    func disarm()
    /// Whether Stop could matter now (work Stop would cancel, Proxa speaking, a hand-off). Only the experimental
    /// level gate reads it, so Stop is never gated (core/WakeLevelGate.swift).
    func stopMatters(_ on: Bool)
}

extension WakeArming {
    func stopMatters(_ on: Bool) {}
}

/// Owns the wake gate, the hand-off and the armer. Thin on purpose: the decisions are in `core/WakeGate.swift`
/// and `core/WakeArmerPolicy.swift`.
///
/// It holds the microphone only while the key is on, microphone and speech access are already granted, and
/// nothing blocks it (lock, sleep, secure input, a live meeting, another capture). It never asks for a
/// permission, never records, and keeps no audio or text: a reading is judged and dropped.
///
/// The armer is made by `makeArmer` the first time listening is allowed, so with the key off no armer and no
/// audio object ever exists. Arming is deferred through `schedule`, so a reconcile on the Stop path never waits
/// for a microphone to open.
@MainActor final class WakeListener {
    static let key = "proxa.wake.listen"
    static let listening = "Listening for its name on this Mac. Audio is not stored."
    static let gaveUp = "Not listening. The microphone or speech recognition kept failing. Proxa tries again in 5 minutes, and when the screen unlocks or a capture ends. Turn Always listen for Proxa off and on to try now."
    static let gaveUpAgain = "Not listening. The microphone or speech recognition kept failing. Proxa tries again when the screen unlocks or a capture ends. Turn Always listen for Proxa off and on to try now."
    /// What Settings shows under the switch. Plain words, never a transcript.
    static private(set) var status = "Off."

    // Supplied by the app. Until they are set the listener stays off.
    var eligibility: (() -> WakeEligibility)?
    var machine: () -> PresenceMachine = { PresenceMachine(state: .ready) }
    var busy: () -> Bool = { false }
    var sleepPhrasesLive: () -> Bool = { false }
    /// Start the hands-free command capture exactly as a manual start does.
    var onWake: (() -> Void)?
    /// The existing Stop path.
    var onStop: (() -> Void)?
    /// Feed a heard sleep or wake phrase to presence. True when presence took it.
    var applyPhrase: (PresenceEvent) -> Bool = { _ in false }
    /// Set by the app around the Mac sleeping and waking.
    var systemSleeping = false
    /// The displays are asleep (`NSWorkspace.screensDidSleepNotification` until `screensDidWake`). Best effort.
    var displaysAsleep = false
    /// Whether Low Power Mode is on, and whether the person chose to pause here (off by default). Supplied by the
    /// app. Listening is never released for idleness, only for these and the lock, sleep and meeting facts.
    var lowPower: () -> Bool = { false }
    var pauseInLowPower: () -> Bool = { false }
    /// Called once when a pause the person chose begins, so the app can show and speak it.
    var onNotice: ((_ text: String, _ speak: Bool) -> Void)?
    private var lowPowerNoticed = false
    /// The screen lock reported by the distributed `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked`
    /// notifications. Undocumented, so best effort: confirmed only by a live check.
    var screenLockSignal = false

    private let makeArmer: @MainActor () -> WakeArming
    private var armer: WakeArming?
    private var gate = WakeGate()
    private var handoff = WakeHandoff()
    private(set) var armed = false
    private(set) var reason: String? = "Off."
    private var armerRefused = false
    private var refusal = "Off."
    private var recovery = WakeRecovery()
    private var armedAt: TimeInterval?
    private var wasBlocked = false
    private var lockObservers: [NSObjectProtocol] = []
    private var armPending = false
    private var observer: NSObjectProtocol?
    private var ticker: Timer?
    private var tickRate = WakeTicking.Rate.off
    private var tickWanted = false
    private let now: () -> TimeInterval
    private let schedule: (@escaping @MainActor () -> Void) -> Void

    init(makeArmer: @escaping @MainActor () -> WakeArming,
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         schedule: @escaping (@escaping @MainActor () -> Void) -> Void = { work in
             DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
         }) {
        self.makeArmer = makeArmer
        self.now = now
        self.schedule = schedule
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reconcile() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        for token in lockObservers { DistributedNotificationCenter.default().removeObserver(token) }
        ticker?.invalidate()
    }

    /// Watch the screen lock notifications. Called by the app only once the key is on.
    func observeScreenLock() {
        guard lockObservers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            lockObservers.append(center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLockChanged(locked) }
            })
        }
    }

    /// The screen locked or unlocked. Releases at once on a lock.
    func screenLockChanged(_ locked: Bool) {
        screenLockSignal = locked
        reconcile()
    }

    /// The displays slept or woke. Releases at once when they sleep.
    func displaysChanged(asleep: Bool) {
        displaysAsleep = asleep
        reconcile()
    }

    /// The app's facts, with the listener's own lock and display signals folded in.
    private func facts() -> WakeEligibility? {
        guard var facts = eligibility?() else { return nil }
        if screenLockSignal { facts.screenLocked = true }
        if displaysAsleep || systemSleeping { facts.systemSleeping = true }
        if pauseInLowPower(), lowPower() { facts.lowPowerMode = true }
        return facts
    }

    /// The hand-off phase, for checks and Settings.
    var handoffPhase: WakeHandoff.Phase { handoff.phase }

    /// Bring the microphone in line with the facts. Cheap and idempotent, and safe to call on any change. The
    /// key going off, a lock, sleep, secure input or a meeting all end up here and release the microphone.
    /// It never opens the microphone itself: an allowed arm is scheduled, so callers on the Stop path return
    /// at once.
    func reconcile() { reconcile(facts()) }

    /// The same, with facts the caller already read, so a tick reads them once.
    private func reconcile(_ read: WakeEligibility?) {
        defer { applyRate(read) }
        guard let facts = read else { setOff("Off."); return }
        // The notice is for the pause the person chose, and only while that is what is blocking: with the key
        // off or a higher reason (sleep) in front, there is nothing to say. During a live meeting it is shown
        // but not spoken, so it never talks over the meeting.
        if facts.keyOn, facts.blockedReason == WakeListenerNotice.lowPower {
            if !lowPowerNoticed {
                lowPowerNoticed = true
                onNotice?(WakeListenerNotice.lowPower, !facts.meetingLive)
            }
        } else {
            lowPowerNoticed = false
        }
        if let blocked = facts.blockedReason {
            run(handoff.cancel())
            if armed { release() }
            if !facts.keyOn {
                armerRefused = false
                recovery.reset()
            }
            wasBlocked = true
            publish(blocked)
            return
        }
        if wasBlocked {
            // Eligibility changed: unlocked, woke, a capture ended. One more try after a refusal or give-up.
            wasBlocked = false
            if armerRefused {
                _ = recovery.eligibilityChanged()
                armerRefused = false
            }
        }
        if armed { publish(Self.listening); return }
        if armerRefused { publish(refusal); return }
        guard handoff.mayArm, !armPending else { return }
        armPending = true
        schedule { [weak self] in self?.armNow() }
    }

    private func armNow() {
        armPending = false
        guard let facts = facts(), facts.allowed, !armed, !armerRefused, handoff.mayArm else { return }
        let armer = self.armer ?? makeArmer()
        self.armer = armer
        if let refused = armer.arm(heard: { [weak self] heard in self?.receive(heard) },
                                   failed: { [weak self] in self?.armerFailed() }) {
            armerRefused = true
            refusal = refused
            publish(refused)
        } else {
            armed = true
            armedAt = now()
            publish(Self.listening)
        }
    }

    /// The app's timer. Moves the hand-off on, lets the armer restart and recycle, and re-checks the facts so a
    /// secure input field or a lost route is noticed without another event.
    func tick() {
        // Blockers first: a lock, secure input or the key going off cancels a hand-off still waiting for quiet
        // before that hand-off can start a capture on this tick.
        let read = facts()
        reconcile(read)
        guard let facts = read else { return }
        let phase = handoff.phase
        let wasArmed = armed
        let wasRefused = armerRefused
        if armerRefused, recovery.timedRetry(now: now()) { armerRefused = false }
        run(handoff.tick(now: now(), captureOpen: facts.microphoneInUse))
        if armed {
            armer?.stopMatters(stopMattersNow)
            armer?.tick()
        }
        // The facts are reused unless this tick changed something that could change what is allowed.
        if handoff.phase != phase || armed != wasArmed || armerRefused != wasRefused { reconcile() }
    }

    /// The app starts the timer while the key is on and stops it when the key goes off.
    func setTicking(_ on: Bool) {
        tickWanted = on
        applyRate(facts())
    }

    /// The timer's current pace, for checks.
    var rate: WakeTicking.Rate { tickRate }

    /// Keeps the timer at the pace the facts call for (`WakeTicking`): stopped with the key off, slow while a
    /// lasting blocker holds, and fast otherwise. Every timer carries a tolerance so the system can batch it.
    private func applyRate(_ read: WakeEligibility?) {
        let wanted: WakeTicking.Rate
        if !tickWanted { wanted = .off } else if let facts = read { wanted = WakeTicking.rate(facts) } else { wanted = .fast }
        guard wanted != tickRate || (wanted != .off && ticker == nil) else { return }
        tickRate = wanted
        ticker?.invalidate()
        ticker = nil
        let seconds: TimeInterval
        let tolerance: TimeInterval
        switch wanted {
        case .off: return
        case .fast: seconds = WakeTicking.fastSeconds; tolerance = WakeTicking.fastTolerance
        case .slow: seconds = WakeTicking.slowSeconds; tolerance = WakeTicking.slowTolerance
        }
        let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = tolerance
        ticker = timer
    }

    /// Proxa started or stopped speaking. Everything heard inside that window is its own voice.
    func proxaSpeech(_ on: Bool) {
        gate.proxaSpeech(on, at: now())
        proxaSpeaking = on
        if armed { armer?.stopMatters(stopMattersNow) }
    }

    /// Proxa is reading aloud or a lesson voice speaks.
    private var proxaSpeaking = false
    /// Stop could act now, by the wake gate's own rule (core/WakeGate.swift `stopCanAct`: Proxa speaking or in the
    /// echo tail after it, work to stop, or asleep), or a hand-off is under way. While Proxa works on a task the
    /// listener is released anyway (`wakeMicrophoneInUse`) and Stop is heard by the separate Stop listener.
    private var stopMattersNow: Bool {
        proxaSpeaking || handoff.phase != .idle ||
            gate.stopCanAct(at: now(), busy: busy(), asleep: machine().state == .asleep)
    }

    /// One reading. Judged and dropped: the text is never kept, shown, logged or passed on.
    func receive(_ heard: WakeHeard) {
        guard armed else { return }
        handoff.heard(at: heard.at)
        let context = WakeContext(machine: machine(), busy: busy(), sleepPhrasesLive: sleepPhrasesLive())
        let decision = gate.consider(heard, context)
        switch decision {
        case .ignore:
            return
        case .stop:
            // Stop goes first and waits on nothing. The armer is touched only after the Stop path returns.
            onStop?()
            run(handoff.cancel())
        case .sleep:
            _ = applyPhrase(.sleepPhrase)
        case .wakeUp:
            _ = applyPhrase(.wakePhrase)
        case .wake:
            // Releases the microphone before the capture opens, or waits for the person to pause first.
            run(handoff.woke(heard))
            return
        }
        if armed, WakeRetention.after(decision) == .discard { armer?.recycle() }
    }

    /// Another capture is about to make its audio engine. Give the input back now, before it opens, so two
    /// engines never hold it together. A hand-off still waiting for a pause is abandoned: the person started
    /// a capture themselves. The armer comes back through the hand-off's close and settle, or the next tick.
    func releaseForCapture() {
        if handoff.phase == .settling { _ = handoff.cancel() }
        release()
    }

    /// The existing Stop path ran. A hand-off still waiting for the person to pause is abandoned, so no capture
    /// starts after Stop. The armer's buffer is dropped after Stop has returned, never during it.
    func stopPressed() {
        guard handoff.phase == .settling else { return }
        _ = handoff.cancel()
        schedule { [weak self] in
            guard let self, self.armed else { return }
            self.armer?.recycle()
        }
    }

    /// The key went off or the app is quitting.
    func shutDown() {
        run(handoff.cancel())
        release()
        publish(reason ?? "Off.")
    }

    private func run(_ effects: [WakeHandoff.Effect]) {
        for effect in effects {
            switch effect {
            case .disarm: release()
            case .startCapture:
                // Checked again here, so no blocker can be bypassed by a hand-off that was waiting.
                if facts()?.allowed == true {
                    onWake?()
                } else {
                    handoff.abandon()
                    reconcile()
                }
            case .recycle: if armed { armer?.recycle() }
            }
        }
    }

    private func armerFailed() {
        let since = armedAt
        release()
        armerRefused = true
        recovery.gaveUp(at: now(), armedAt: since)
        refusal = recovery.timedRetryUsed ? Self.gaveUpAgain : Self.gaveUp
        publish(refusal)
    }

    private func release() {
        guard armed else { return }
        armed = false
        armedAt = nil
        armer?.disarm()
        // The utterance is forgotten. Whether Proxa is speaking, and its echo tail, are kept, so a release during
        // read aloud cannot let Proxa wake itself when the armer comes back.
        gate.newUtterance()
    }

    private func setOff(_ text: String) {
        if armed { release() }
        publish(text)
    }

    private func publish(_ text: String) {
        reason = text
        Self.status = text
    }
}
