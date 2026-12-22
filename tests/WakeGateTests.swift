import Foundation

func checkWakeGate() {
    checkWakeTable()
    checkWakeDebounce()
    checkWakeEcho()
    checkWakeSleep()
    checkWakeEligibility()
    checkWakeArmerPolicy()
}

private func ready() -> WakeContext { WakeContext(machine: PresenceMachine(state: .ready), sleepPhrasesLive: true) }

/// One utterance as partials that grow word by word, then a final. Returns every decision.
private func say(_ gate: inout WakeGate, _ text: String, at start: TimeInterval,
                 _ context: WakeContext, confidence: Double? = nil) -> [WakeDecision] {
    let words = text.split(separator: " ").map(String.init)
    var out: [WakeDecision] = []
    for count in 1...max(words.count, 1) {
        let last = count == words.count
        let heard = WakeHeard(text: words.prefix(count).joined(separator: " "), final: last, confidence: confidence,
                              at: start + Double(count) * 0.2)
        out.append(gate.consider(heard, context))
    }
    return out
}

private func acted(_ decisions: [WakeDecision]) -> [WakeDecision] {
    decisions.filter { if case .ignore = $0 { return false }; return true }
}

private func checkWakeTable() {
    let cases: [(String, Bool)] = [
        ("Proxa", true), ("Proxa, open Safari", true), ("proxa open the calendar", true), ("PROXA what time is it", true),
        ("Proxa. Go back", true),
        ("I asked Proxa to open Safari", false), ("tell Proxa to stop", false), ("hey Proxa", false),
        ("Proxy open Safari", false), ("Proxy", false), ("Proxes open mail", false), ("Peroxa open mail", false),
        ("Proxima Centauri is close", false), ("Prox open mail", false), ("Proxa's battery is low", false),
        ("the weather today is fine", false), ("open Safari", false), ("", false), ("   ", false)
    ]
    for (text, wakes) in cases {
        var gate = WakeGate()
        let result = acted(say(&gate, text, at: 10, ready()))
        check(wakes ? result == [.wake] : result.isEmpty, "wake table: \(text.isEmpty ? "empty" : text) \(wakes ? "wakes once" : "does not wake")")
    }
    // Unknown confidence is not penalised. A known low confidence rejects. Zero means unknown.
    var gate = WakeGate()
    check(acted(say(&gate, "Proxa open mail", at: 10, ready(), confidence: 0.9)) == [.wake], "high confidence wakes")
    gate = WakeGate()
    check(acted(say(&gate, "Proxa open mail", at: 10, ready(), confidence: 0)) == [.wake], "zero confidence means unknown")
    gate = WakeGate()
    check(acted(say(&gate, "Proxa open mail", at: 10, ready(), confidence: 0.1)).isEmpty, "low confidence does not wake")
    // Busy states are not woken again.
    for state in [PresenceState.listening, .thinking, .acting, .waitingForYou, .stopped] {
        gate = WakeGate()
        let context = WakeContext(machine: PresenceMachine(state: state), busy: true, sleepPhrasesLive: true)
        check(acted(say(&gate, "Proxa open mail", at: 10, context)).isEmpty, "no wake while \(state)")
    }
}

private func checkWakeDebounce() {
    var gate = WakeGate()
    // Repeated partials, then the final, wake once.
    var decisions: [WakeDecision] = []
    for (index, text) in ["Proxa", "Proxa", "Proxa", "Proxa open", "Proxa open Safari"].enumerated() {
        decisions.append(gate.consider(WakeHeard(text: text, final: false, confidence: nil, at: 10 + Double(index) * 0.1), ready()))
    }
    decisions.append(gate.consider(WakeHeard(text: "Proxa open Safari", final: true, confidence: nil, at: 10.6), ready()))
    check(acted(decisions) == [.wake], "repeated partials wake once")
    check(decisions.first == .ignore(.waitingForStable), "a single partial waits for the next to agree")
    // A lone final wakes at once.
    gate = WakeGate()
    check(gate.consider(WakeHeard(text: "Proxa", final: true, confidence: nil, at: 5), ready()) == .wake, "a final wakes at once")
    // Refractory: a second utterance 1 second later is ignored, one after the period wakes.
    check(gate.consider(WakeHeard(text: "Proxa again", final: true, confidence: nil, at: 6), ready()) == .ignore(.refractory), "refractory period")
    check(gate.consider(WakeHeard(text: "Proxa again", final: true, confidence: nil, at: 8.5), ready()) == .wake, "wakes again after the refractory period")
    // A revised first word never wakes: "Proxa" then "Proxy open".
    gate = WakeGate()
    let first = gate.consider(WakeHeard(text: "Proxa", final: false, confidence: nil, at: 20), ready())
    let second = gate.consider(WakeHeard(text: "Proxy open", final: false, confidence: nil, at: 20.2), ready())
    let third = gate.consider(WakeHeard(text: "Proxy open Safari", final: true, confidence: nil, at: 20.4), ready())
    check(acted([first, second, third]).isEmpty, "a partial that is revised away never wakes")
    // A pause starts a new utterance even with no final.
    gate = WakeGate(settings: .init(refractory: 0))
    check(gate.consider(WakeHeard(text: "Proxa open", final: false, confidence: nil, at: 1), ready()) == .ignore(.waitingForStable), "first partial waits")
    check(gate.consider(WakeHeard(text: "Proxa open mail", final: false, confidence: nil, at: 1.2), ready()) == .wake, "second stable partial wakes")
    check(gate.consider(WakeHeard(text: "Proxa open mail now", final: false, confidence: nil, at: 1.4), ready()) == .ignore(.alreadyActed), "same utterance acts once")
    check(gate.consider(WakeHeard(text: "Proxa", final: false, confidence: nil, at: 5), ready()) == .ignore(.waitingForStable), "a pause begins a new utterance")
}

private func checkWakeEcho() {
    var gate = WakeGate()
    gate.proxaSpeech(true, at: 100)
    for text in ["Proxa open mail", "Proxa", "Proxa, here is your draft"] {
        check(acted(say(&gate, text, at: 101, ready())).isEmpty, "own speech never wakes: \(text)")
    }
    // Stop still stops during read-aloud, every time it is a new utterance.
    check(gate.consider(WakeHeard(text: "Stop", final: true, confidence: nil, at: 103), ready()) == .stop, "stop passes during read aloud")
    check(gate.consider(WakeHeard(text: "Proxa stop", final: true, confidence: nil, at: 104), ready()) == .stop, "Proxa stop passes during read aloud")
    gate.proxaSpeech(false, at: 105)
    // The tail after the speech ends is still its echo.
    check(gate.consider(WakeHeard(text: "Proxa open mail", final: true, confidence: nil, at: 105.5), ready()) == .ignore(.ownSpeech), "echo tail never wakes")
    check(gate.consider(WakeHeard(text: "Proxa open mail", final: true, confidence: nil, at: 107), ready()) == .wake, "wakes once the tail has passed")
    // Idle with nothing to stop: a stray stop is not a Stop.
    gate = WakeGate()
    check(gate.consider(WakeHeard(text: "stop", final: true, confidence: nil, at: 1), ready()) == .ignore(.nothingToStop), "idle stray stop is ignored")
    let busy = WakeContext(machine: PresenceMachine(state: .acting), busy: true, sleepPhrasesLive: true)
    check(gate.consider(WakeHeard(text: "stop", final: true, confidence: nil, at: 3), busy) == .stop, "stop passes while working")
    // Stop is never held by low confidence.
    gate = WakeGate()
    check(gate.consider(WakeHeard(text: "stop", final: true, confidence: 0.05, at: 3), busy) == .stop, "stop ignores confidence")
}

private func checkWakeSleep() {
    var asleep = PresenceMachine(state: .ready)
    asleep.apply(.sleepPhrase)
    let sleeping = WakeContext(machine: asleep, sleepPhrasesLive: true)
    for text in ["Proxa open mail", "Proxa", "Proxa sleep", "wake up", "open Safari", "Proxa wake up please"] {
        var gate = WakeGate()
        check(acted(say(&gate, text, at: 10, sleeping)).isEmpty, "asleep by choice ignores \(text)")
    }
    for text in ["Proxa wake up", "proxa wake", "Proxa, wake up."] {
        var gate = WakeGate()
        check(acted(say(&gate, text, at: 10, sleeping)) == [.wakeUp], "asleep wakes on \(text)")
    }
    var gate = WakeGate()
    check(gate.consider(WakeHeard(text: "Stop", final: true, confidence: nil, at: 10), sleeping) == .stop, "stop passes while asleep")
    // With the voice switch off, asleep is not reachable by phrase: the gate does not offer wake up.
    let off = WakeContext(machine: asleep, sleepPhrasesLive: false)
    gate = WakeGate()
    check(acted(say(&gate, "Proxa wake up", at: 10, off)).isEmpty, "wake up is live only with the voice switch")
    // Awake: sleep phrase.
    gate = WakeGate()
    check(acted(say(&gate, "Proxa sleep", at: 10, ready())) == [.sleep], "Proxa sleep puts it to sleep")
    gate = WakeGate()
    check(acted(say(&gate, "Proxa go to sleep", at: 10, ready())) == [.sleep], "Proxa go to sleep")
    gate = WakeGate()
    check(acted(say(&gate, "Proxa sleep", at: 10, WakeContext(machine: PresenceMachine(state: .ready), sleepPhrasesLive: false))) == [.wake],
          "with the voice switch off sleep is only a wake")
    // Auto sleep, one case per reason: nothing wakes, Stop still passes.
    for reason in SleepReason.allCases {
        var machine = PresenceMachine(state: .ready)
        machine.apply(.autoSleep(reason))
        let context = WakeContext(machine: machine, sleepPhrasesLive: true)
        gate = WakeGate()
        check(acted(say(&gate, "Proxa open mail", at: 10, context)).isEmpty, "no wake while \(reason)")
        gate = WakeGate()
        check(acted(say(&gate, "Proxa wake up", at: 10, context)).isEmpty, "no wake up while \(reason) when not asleep by choice")
        gate = WakeGate()
        check(gate.consider(WakeHeard(text: "stop", final: true, confidence: nil, at: 10), context) == .stop, "stop passes while \(reason)")
        // Asleep by choice and by reason: wake up clears the choice only. The reason still holds.
        var both = machine
        both.apply(.sleepPhrase)
        gate = WakeGate()
        check(acted(say(&gate, "Proxa wake up", at: 10, WakeContext(machine: both, sleepPhrasesLive: true))) == [.wakeUp], "wake up reaches the machine for \(reason)")
        var after = both
        after.apply(.wakePhrase)
        check(after.state == .asleep && !after.canBeAwake, "still asleep for \(reason) after wake up")
    }
}

private func checkWakeEligibility() {
    let ok = WakeEligibility(keyOn: true, microphoneGranted: true, speechGranted: true, onDeviceAvailable: true,
                             screenLocked: false, secureInput: false, meetingLive: false, microphoneInUse: false,
                             systemSleeping: false)
    check(ok.allowed && ok.blockedReason == nil, "everything in place is allowed")
    var variants: [(String, WakeEligibility)] = []
    func with(_ name: String, _ change: (inout WakeEligibility) -> Void) { var e = ok; change(&e); variants.append((name, e)) }
    with("key off") { $0.keyOn = false }
    with("no microphone") { $0.microphoneGranted = false }
    with("no speech") { $0.speechGranted = false }
    with("no on-device model") { $0.onDeviceAvailable = false }
    with("locked") { $0.screenLocked = true }
    with("secure input") { $0.secureInput = true }
    with("meeting") { $0.meetingLive = true }
    with("mic in use") { $0.microphoneInUse = true }
    with("sleeping") { $0.systemSleeping = true }
    with("low power") { $0.lowPowerMode = true }
    check(WakeTicking.rate(ok) == .fast, "the timer is fast when nothing lasting blocks")
    check(WakeTicking.rate(variants.first { $0.0 == "key off" }!.1) == .off, "the timer is off with the key off")
    for name in ["locked", "meeting", "sleeping", "low power"] {
        check(WakeTicking.rate(variants.first { $0.0 == name }!.1) == .slow, "the timer is slow while \(name)")
    }
    for name in ["no microphone", "secure input", "mic in use"] {
        check(WakeTicking.rate(variants.first { $0.0 == name }!.1) == .fast, "the timer stays fast for \(name)")
    }
    for (name, e) in variants {
        check(!e.allowed && !(e.blockedReason ?? "").isEmpty, "not allowed: \(name)")
        check(!(e.blockedReason ?? "").contains("\u{2014}") && !(e.blockedReason ?? "").contains("\u{2013}"), "no dashes in the reason for \(name)")
    }
    // The key is read through the flag table, off by default.
    check(ExperimentalFlags.flag("proxa.wake.listen") != nil && ExperimentalFlags.flag("proxa.memory.learn") != nil, "both keys are in the table")
    let defaults = UserDefaults(suiteName: "proxa.wake.test.\(UUID().uuidString)")!
    check(!ExperimentalFlags.effective("proxa.wake.listen", defaults) && !ExperimentalFlags.effective("proxa.memory.learn", defaults), "both keys default off")
    check(ExperimentalFlags.flag("proxa.wake.listen")?.risk.contains("never leaves the Mac") == true, "the risk sentence names audio never leaves the Mac")
    check(ExperimentalFlags.flag("proxa.wake.listen")?.parent == nil && ExperimentalFlags.flag("proxa.memory.learn")?.parent == nil, "the new keys stand alone")
}
