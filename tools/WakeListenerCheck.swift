import Foundation

/// Checks the wake listener's owner with a fake armer: no microphone, no speech model, no permission prompt
/// and no stored text. It proves the listener arms only when everything allows it, releases at once when
/// anything stops allowing it, hands a wake to the manual start entry point and routes Stop.
@MainActor final class FakeArmer: WakeArming {
    var arms = 0, disarms = 0
    var refuse: String?
    var feed: (@MainActor (WakeHeard) -> Void)?
    var fail: (@MainActor () -> Void)?
    func arm(heard: @escaping @MainActor (WakeHeard) -> Void, failed: @escaping @MainActor () -> Void) -> String? {
        if let refuse { return refuse }
        arms += 1
        feed = heard
        fail = failed
        return nil
    }
    func disarm() { disarms += 1; feed = nil; fail = nil }
}

@main @MainActor struct WakeListenerCheck {
    static var failures = 0
    static var count = 0
    static func check(_ ok: Bool, _ name: String) {
        count += 1
        if !ok { failures += 1; print("FAILED:", name) }
    }

    static func main() {
        var facts = WakeEligibility(keyOn: true, microphoneGranted: true, speechGranted: true, onDeviceAvailable: true,
                                    screenLocked: false, secureInput: false, meetingLive: false, microphoneInUse: false,
                                    systemSleeping: false)
        var time: TimeInterval = 100
        let armer = FakeArmer()
        let listener = WakeListener(armer: armer, now: { time })
        var wakes = 0, stops = 0
        var phrases: [PresenceEvent] = []
        listener.onWake = { wakes += 1 }
        listener.onStop = { stops += 1 }
        listener.applyPhrase = { phrases.append($0); return true }

        // Nothing configured: off, no microphone.
        listener.reconcile()
        check(!listener.armed && armer.arms == 0, "unconfigured listener stays off")

        listener.eligibility = { facts }
        facts.keyOn = false
        listener.reconcile()
        check(!listener.armed && armer.arms == 0 && WakeListener.status.contains("Off"), "key off never arms")
        for (name, change) in [("no microphone access", { facts.microphoneGranted = false }), ("no speech access", { facts.speechGranted = false }),
                               ("no on-device model", { facts.onDeviceAvailable = false })] as [(String, () -> Void)] {
            facts.keyOn = true
            change()
            listener.reconcile()
            check(!listener.armed && armer.arms == 0 && !WakeListener.status.isEmpty, "\(name) stays off and says why")
            facts.microphoneGranted = true; facts.speechGranted = true; facts.onDeviceAvailable = true
        }

        // Everything in place: arms once, and reconcile again does not arm twice.
        facts.keyOn = true
        listener.reconcile()
        listener.reconcile()
        check(listener.armed && armer.arms == 1 && WakeListener.status.contains("not stored"), "arms once when everything allows")

        // Every blocker releases the microphone at once, and re-arms when it clears.
        var blockers: [(String, () -> Void, () -> Void)] = []
        blockers.append(("lock", { facts.screenLocked = true }, { facts.screenLocked = false }))
        blockers.append(("secure input", { facts.secureInput = true }, { facts.secureInput = false }))
        blockers.append(("meeting", { facts.meetingLive = true }, { facts.meetingLive = false }))
        blockers.append(("another capture", { facts.microphoneInUse = true }, { facts.microphoneInUse = false }))
        blockers.append(("sleep", { facts.systemSleeping = true }, { facts.systemSleeping = false }))
        blockers.append(("key off", { facts.keyOn = false }, { facts.keyOn = true }))
        blockers.append(("microphone revoked", { facts.microphoneGranted = false }, { facts.microphoneGranted = true }))
        for (name, on, off) in blockers {
            let before = armer.disarms
            on()
            listener.reconcile()
            check(!listener.armed && armer.disarms == before + 1 && armer.feed == nil, "\(name) releases the microphone")
            listener.receive(WakeHeard(text: "Proxa", final: true, confidence: nil, at: time))
            check(wakes == 0, "a reading after \(name) is not acted on")
            off()
            listener.reconcile()
            check(listener.armed, "\(name) cleared, listening again")
        }

        // A wake: releases the microphone first, then starts.
        let disarmsBefore = armer.disarms
        listener.receive(WakeHeard(text: "Proxa open Safari", final: true, confidence: nil, at: time))
        check(wakes == 1 && armer.disarms == disarmsBefore + 1 && !listener.armed, "a wake releases the microphone then hands over once")
        listener.reconcile()
        check(listener.armed, "re-armed once idle again")

        // Mid-sentence and homophones do nothing.
        time += 10
        for text in ["I told Proxa to open Safari", "Proxy open Safari", "the weather is fine"] {
            listener.receive(WakeHeard(text: text, final: true, confidence: nil, at: time))
            time += 10
        }
        check(wakes == 1 && listener.armed, "ordinary speech never wakes")

        // Proxa's own speech never wakes, and Stop still reaches the existing Stop path.
        listener.proxaSpeech(true)
        listener.receive(WakeHeard(text: "Proxa here is your draft", final: true, confidence: nil, at: time))
        check(wakes == 1, "its own speech never wakes")
        listener.receive(WakeHeard(text: "stop", final: true, confidence: nil, at: time + 1))
        check(stops == 1, "stop reaches the Stop path during read aloud")
        listener.proxaSpeech(false)

        // Presence phrases go to presence only when the voice switch is live.
        time += 20
        listener.sleepPhrasesLive = { true }
        listener.receive(WakeHeard(text: "Proxa sleep", final: true, confidence: nil, at: time))
        check(phrases == [.sleepPhrase] && wakes == 1, "Proxa sleep goes through presence")
        var asleep = PresenceMachine(state: .ready)
        asleep.apply(.sleepPhrase)
        listener.machine = { asleep }
        time += 20
        listener.receive(WakeHeard(text: "Proxa wake up", final: true, confidence: nil, at: time))
        check(phrases == [.sleepPhrase, .wakePhrase], "Proxa wake up goes through presence")
        listener.receive(WakeHeard(text: "Proxa open mail", final: true, confidence: nil, at: time + 10))
        check(wakes == 1, "asleep ignores everything but wake up")

        // The armer failing releases and stays off until the key is cycled.
        listener.machine = { PresenceMachine(state: .ready) }
        armer.fail?()
        check(!listener.armed && WakeListener.status.contains("could not be kept open"), "an armer failure stops listening")
        listener.reconcile()
        check(!listener.armed, "no retry loop after a failure")
        facts.keyOn = false
        listener.reconcile()
        facts.keyOn = true
        listener.reconcile()
        check(listener.armed, "turning the key off and on again retries")

        // shutDown releases.
        listener.shutDown()
        check(!listener.armed, "shut down releases the microphone")

        // The native armer in this build does not listen, and says so.
        let native = WakeListener(armer: UnavailableWakeArmer())
        native.eligibility = { facts }
        native.reconcile()
        check(!native.armed && WakeListener.status == UnavailableWakeArmer.reason, "the native armer is a stub that reports not available")
        check(!UnavailableWakeArmer.reason.contains("\u{2014}") && !UnavailableWakeArmer.reason.contains("\u{2013}"), "no dashes in the stub reason")

        // The listener keeps no text: it has no stored string other than its own status wording.
        let labels = Mirror(reflecting: listener).children.compactMap(\.label)
        check(!labels.contains { $0.lowercased().contains("text") || $0.lowercased().contains("transcript") || $0.lowercased().contains("audio") }, "no text, transcript or audio field")

        print("Wake listener: \(count) checks, \(failures) failed")
        if failures != 0 { exit(1) }
    }
}
