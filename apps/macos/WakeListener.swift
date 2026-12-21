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
    static let gaveUp = "Not listening. The microphone or speech recognition kept failing. Turn Always listen for Proxa off and on to try again."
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

    private let makeArmer: @MainActor () -> WakeArming
    private var armer: WakeArming?
    private var gate = WakeGate()
    private var handoff = WakeHandoff()
    private(set) var armed = false
    private(set) var reason: String? = "Off."
    private var armerRefused = false
    private var armPending = false
    private var observer: NSObjectProtocol?
    private var ticker: Timer?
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
        ticker?.invalidate()
    }

    /// The hand-off phase, for checks and Settings.
    var handoffPhase: WakeHandoff.Phase { handoff.phase }

    /// Bring the microphone in line with the facts. Cheap and idempotent, and safe to call on any change. The
    /// key going off, a lock, sleep, secure input or a meeting all end up here and release the microphone.
    /// It never opens the microphone itself: an allowed arm is scheduled, so callers on the Stop path return
    /// at once.
    func reconcile() {
        guard let eligibility else { setOff("Off."); return }
        let facts = eligibility()
        if let blocked = facts.blockedReason {
            run(handoff.cancel())
            if armed { release() }
            if !facts.keyOn { armerRefused = false }
            publish(blocked)
            return
        }
        if armed { publish(Self.listening); return }
        guard !armerRefused, handoff.mayArm, !armPending else { return }
        armPending = true
        schedule { [weak self] in self?.armNow() }
    }

    private func armNow() {
        armPending = false
        guard let eligibility, eligibility().allowed, !armed, !armerRefused, handoff.mayArm else { return }
        let armer = self.armer ?? makeArmer()
        self.armer = armer
        if let refusal = armer.arm(heard: { [weak self] heard in self?.receive(heard) },
                                   failed: { [weak self] in self?.armerFailed() }) {
            armerRefused = true
            publish(refusal)
        } else {
            armed = true
            publish(Self.listening)
        }
    }

    /// The app's timer. Moves the hand-off on, lets the armer restart and recycle, and re-checks the facts so a
    /// secure input field or a lost route is noticed without another event.
    func tick() {
        guard let eligibility else { return }
        let captureOpen = eligibility().microphoneInUse
        run(handoff.tick(now: now(), captureOpen: captureOpen))
        if armed { armer?.tick() }
        reconcile()
    }

    /// The app starts the timer while the key is on and stops it when the key goes off.
    func setTicking(_ on: Bool) {
        if on, ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } else if !on, let ticker {
            ticker.invalidate()
            self.ticker = nil
        }
    }

    /// Proxa started or stopped speaking. Everything heard inside that window is its own voice.
    func proxaSpeech(_ on: Bool) { gate.proxaSpeech(on, at: now()) }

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
            case .startCapture: onWake?()
            case .recycle: if armed { armer?.recycle() }
            }
        }
    }

    private func armerFailed() {
        release()
        armerRefused = true
        publish(Self.gaveUp)
    }

    private func release() {
        guard armed else { return }
        armed = false
        armer?.disarm()
        gate = WakeGate(settings: gate.settings)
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
