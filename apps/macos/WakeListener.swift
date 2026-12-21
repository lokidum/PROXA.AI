import Foundation

/// The thing that actually holds the microphone and runs the on-device recogniser while Proxa waits for its
/// name. It is separate from `WakeListener` so the owner can be checked with no audio at all.
///
/// A real armer must: use `requiresOnDeviceRecognition`, never request permission, restart recognition at
/// every final or pause so each reading is one utterance, hand every reading to `heard` and keep none, and
/// release the microphone completely in `disarm`.
@MainActor protocol WakeArming: AnyObject {
    /// Nil once listening has started, or the plain reason it could not.
    func arm(heard: @escaping @MainActor (WakeHeard) -> Void, failed: @escaping @MainActor () -> Void) -> String?
    func disarm()
}

/// The native armer in this build. It does not listen.
///
/// The recogniser start path the app already has is `Voice.begin`. It is a capture session, not a spotter: it
/// runs for a limited time, drives the level meter and captions, and delivers its final text to command
/// handling. Leaving it armed all day would put background speech through command handling and the capture
/// UI. Making it safe to re-arm means a second audio engine and recogniser, which this change does not add.
/// So this armer reports "not available" and the listener stays off, with that reason shown in Settings.
@MainActor final class UnavailableWakeArmer: WakeArming {
    static let reason = "Not available in this build. The microphone is not opened. Say Proxa after you press the key or open Drive, as before."
    func arm(heard: @escaping @MainActor (WakeHeard) -> Void, failed: @escaping @MainActor () -> Void) -> String? { Self.reason }
    func disarm() {}
}

/// Owns the wake gate and the armer. Thin on purpose: the decisions are in `core/WakeGate.swift`.
///
/// It holds the microphone only while the key is on, microphone and speech access are already granted, and
/// nothing blocks it (lock, sleep, secure input, a live meeting, another capture). It never asks for a
/// permission, never records, and keeps no audio or text: a reading is judged and dropped.
@MainActor final class WakeListener {
    static let key = "proxa.wake.listen"
    /// What Settings shows under the switch. Plain words, never a transcript.
    static private(set) var status = "Off."

    // Supplied by the app. Until they are set the listener stays off.
    var eligibility: (() -> WakeEligibility)?
    var machine: () -> PresenceMachine = { PresenceMachine(state: .ready) }
    var busy: () -> Bool = { false }
    var sleepPhrasesLive: () -> Bool = { false }
    /// Start listening exactly as a manual start does.
    var onWake: (() -> Void)?
    /// The existing Stop path.
    var onStop: (() -> Void)?
    /// Feed a heard sleep or wake phrase to presence. True when presence took it.
    var applyPhrase: (PresenceEvent) -> Bool = { _ in false }
    /// Set by the app around the Mac sleeping and waking.
    var systemSleeping = false

    private var armer: WakeArming
    private var gate = WakeGate()
    private(set) var armed = false
    private(set) var reason: String? = "Off."
    private var armerRefused = false
    private var observer: NSObjectProtocol?
    private let now: () -> TimeInterval

    init(armer: WakeArming? = nil, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.armer = armer ?? UnavailableWakeArmer()
        self.now = now
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reconcile() }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    /// Bring the microphone in line with the facts. Cheap and idempotent, and safe to call on any change. The
    /// key going off, a lock, sleep, secure input or a meeting all end up here and release the microphone.
    func reconcile() {
        guard let eligibility else { setOff("Off."); return }
        let facts = eligibility()
        if let blocked = facts.blockedReason {
            if armed { release() }
            if !facts.keyOn { armerRefused = false }
            publish(blocked)
            return
        }
        if armed { publish("Listening for its name on this Mac. Audio is not stored."); return }
        if armerRefused { return }
        if let refusal = armer.arm(heard: { [weak self] heard in self?.receive(heard) },
                                   failed: { [weak self] in self?.armerFailed() }) {
            armerRefused = true
            publish(refusal)
        } else {
            armed = true
            publish("Listening for its name on this Mac. Audio is not stored.")
        }
    }

    /// Proxa started or stopped speaking. Everything heard inside that window is its own voice.
    func proxaSpeech(_ on: Bool) { gate.proxaSpeech(on, at: now()) }

    /// One reading. Judged and dropped: the text is never kept.
    func receive(_ heard: WakeHeard) {
        guard armed else { return }
        let context = WakeContext(machine: machine(), busy: busy(), sleepPhrasesLive: sleepPhrasesLive())
        switch gate.consider(heard, context) {
        case .ignore: break
        case .stop: onStop?()
        case .sleep: _ = applyPhrase(.sleepPhrase)
        case .wakeUp: _ = applyPhrase(.wakePhrase)
        case .wake:
            // Give the microphone back first: the manual start opens its own capture.
            release()
            onWake?()
        }
    }

    /// The key went off or the app is quitting.
    func shutDown() { release(); publish(reason ?? "Off.") }

    private func armerFailed() {
        release()
        armerRefused = true
        publish("Stopped after the microphone could not be kept open.")
    }

    private func release() {
        guard armed else { return }
        armed = false
        armer.disarm()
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
