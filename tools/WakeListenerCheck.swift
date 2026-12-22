import Foundation
import AVFoundation

/// Checks the wake listener's owner and the real armer's driver with fakes: no microphone, no speech model, no
/// permission prompt and no stored text. A fake armer proves the owner arms only when everything allows it and
/// releases at once when anything stops allowing it. A fake recogniser drives `RecognisingWakeArmer` through a
/// wake, Stop, the hand-off to the command capture and back, error storms, duration limit restarts, route
/// changes, a lock, a meeting and the key going off, and accounts for Stop latency.
@MainActor final class FakeArmer: WakeArming {
    var arms = 0, disarms = 0, recycles = 0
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
    func recycle() { recycles += 1 }
    func tick() {}
    func disarm() { disarms += 1; feed = nil; fail = nil }
}

/// Stands in for the audio engine, tap and recognition request. Counts every open and task and logs the order.
@MainActor final class FakeRecogniser: WakeRecognising {
    var note: (String) -> Void = { _ in }
    var opens = 0, closes = 0, tasks = 0, cancels = 0, finishes = 0
    var refuseOpen: String?
    var audioGap: TimeInterval = 0
    var openDelay: useconds_t = 0
    private(set) var isOpen = false
    private(set) var current: Int?
    private var events: (@MainActor (WakeRecognitionEvent) -> Void)?

    func open(_ events: @escaping @MainActor (WakeRecognitionEvent) -> Void) -> String? {
        if let refuseOpen { return refuseOpen }
        if openDelay > 0 { usleep(openDelay) }
        opens += 1
        isOpen = true
        self.events = events
        note("open")
        return nil
    }
    func startTask() -> Int? {
        guard isOpen else { return nil }
        tasks += 1
        current = tasks
        note("task")
        return tasks
    }
    func finishTask(_ id: Int) { finishes += 1; note("finish") }
    func cancelTask(_ id: Int) { cancels += 1; if current == id { current = nil } }
    var secondsSinceAudio: TimeInterval? { isOpen ? audioGap : nil }
    func close() {
        closes += 1
        isOpen = false
        events = nil
        current = nil
        note("close")
    }

    func say(_ text: String, final: Bool = false) {
        guard let current else { return }
        events?(.result(task: current, text: text, final: final, confidence: nil))
    }
    func end(_ domain: String?, _ code: Int?) {
        guard let current else { return }
        events?(.ended(task: current, errorDomain: domain, errorCode: code))
    }
    func routeChange() { events?(.routeChanged) }

    // The experimental level gate: what the armer told the tap, and a room the check makes quiet or loud.
    var gateCalls: [Bool] = []
    var roomLoud = false
    func setLevelGate(_ on: Bool) { gateCalls.append(on); note(on ? "gate on" : "gate off") }
    var levelOpen: Bool { (gateCalls.last ?? false) ? roomLoud : true }
    /// The tap heard an onset with no task open.
    func rise() { roomLoud = true; events?(.levelRose) }
}

/// One listener, one real armer driver and one fake recogniser, on a clock the check moves.
@MainActor final class Rig {
    var time: TimeInterval = 100
    var facts = Rig.allowed()
    var log: [String] = []
    var made = 0
    var deferArm = false
    var pending: [@MainActor () -> Void] = []
    var openAtCapture: Bool?
    let recogniser = FakeRecogniser()
    var listener: WakeListener!

    static func allowed() -> WakeEligibility {
        WakeEligibility(keyOn: true, microphoneGranted: true, speechGranted: true, onDeviceAvailable: true,
                        screenLocked: false, secureInput: false, meetingLive: false, microphoneInUse: false,
                        systemSleeping: false)
    }

    /// The experimental "Save power when the room is quiet" switch, and whether work that Stop cancels is running.
    var quietSwitch = false
    var busy = false

    init(retention: WakeRetention.Settings = WakeRetention.Settings()) {
        recogniser.note = { [unowned self] in self.log.append($0) }
        let clock: () -> TimeInterval = { [unowned self] in self.time }
        let maker: @MainActor () -> WakeArming = { [unowned self] in
            self.made += 1
            return RecognisingWakeArmer(recogniser: self.recogniser, retention: retention, now: clock,
                                        levelGate: { [unowned self] in self.quietSwitch })
        }
        listener = WakeListener(makeArmer: maker, now: clock, schedule: { [unowned self] work in
            if self.deferArm { self.pending.append(work) } else { work() }
        })
        listener.eligibility = { [unowned self] in self.facts }
        listener.onWake = { [unowned self] in
            self.openAtCapture = self.recogniser.isOpen
            self.log.append("capture")
            self.facts.microphoneInUse = true
        }
        listener.onStop = { [unowned self] in self.log.append("stop") }
        listener.busy = { [unowned self] in self.busy }
    }

    func flush() {
        let work = pending
        pending = []
        for item in work { item() }
    }

    /// Move the clock in half second ticks, as the app's timer does.
    func advance(_ seconds: TimeInterval) {
        var left = seconds
        while left > 0.001 {
            time += 0.5
            left -= 0.5
            listener.tick()
        }
    }

    func position(_ entry: String) -> Int? { log.firstIndex(of: entry) }
}

@main @MainActor struct WakeListenerCheck {
    static var failures = 0
    static var count = 0
    static func check(_ ok: Bool, _ name: String) {
        count += 1
        if !ok { failures += 1; print("FAILED:", name) }
    }

    static func main() {
        checkOwner()
        checkKeyUnset()
        checkWakeAndHandoff()
        checkSettlingHandoff()
        checkStopWhileArmed()
        checkStopLatency()
        checkErrorStorm()
        checkDurationLimit()
        checkRollingWindow()
        checkRouteChange()
        checkBlockers()
        checkKeyOffMidSession()
        checkOtherCaptures()
        checkNoText()
        checkSpreadErrors()
        checkGiveUpRecovery()
        checkBlockersDuringWait()
        checkEchoAcrossRelease()
        checkTalkerNeverPauses()
        checkLockSignals()
        checkReviewerProbes()
        checkPowerAndIdle()
        checkTickRate()
        checkQuietRoomGate()
        checkWakeFeed()
        print("Wake listener: \(count) checks, \(failures) failed")
        if failures != 0 { exit(1) }
    }

    // MARK: the owner, with a fake armer

    static func checkOwner() {
        var facts = Rig.allowed()
        var time: TimeInterval = 100
        let armer = FakeArmer()
        var made = 0
        let listener = WakeListener(makeArmer: { made += 1; return armer }, now: { time }, schedule: { $0() })
        var wakes = 0, stops = 0
        var phrases: [PresenceEvent] = []
        listener.onWake = { wakes += 1; facts.microphoneInUse = true }
        listener.onStop = { stops += 1 }
        listener.applyPhrase = { phrases.append($0); return true }

        // Nothing configured: off, no microphone.
        listener.reconcile()
        check(!listener.armed && armer.arms == 0 && made == 0, "unconfigured listener stays off and makes no armer")

        listener.eligibility = { facts }
        facts.keyOn = false
        listener.reconcile()
        check(!listener.armed && armer.arms == 0 && made == 0 && WakeListener.status.contains("Off"), "key off never arms")
        var missing: [(String, () -> Void)] = []
        missing.append(("no microphone access", { facts.microphoneGranted = false }))
        missing.append(("no speech access", { facts.speechGranted = false }))
        missing.append(("no on-device model", { facts.onDeviceAvailable = false }))
        for (name, change) in missing {
            facts.keyOn = true
            change()
            listener.reconcile()
            check(!listener.armed && armer.arms == 0 && !WakeListener.status.isEmpty, "\(name) stays off and says why")
            facts.microphoneGranted = true; facts.speechGranted = true; facts.onDeviceAvailable = true
        }
        check(made == 0, "no armer is made until listening is allowed")

        // Everything in place: arms once, and reconcile again does not arm twice.
        facts.keyOn = true
        listener.reconcile()
        listener.reconcile()
        check(listener.armed && armer.arms == 1 && made == 1 && WakeListener.status.contains("not stored"), "arms once when everything allows")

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
        check(made == 1, "one armer is made and reused")

        // A wake: waits for quiet holding the microphone, then releases first, then starts, and re-arms only
        // after the capture has closed.
        let disarmsBefore = armer.disarms
        listener.receive(WakeHeard(text: "Proxa open Safari", final: true, confidence: nil, at: time))
        check(wakes == 0 && listener.armed && listener.handoffPhase == .settling, "a wake waits for quiet first")
        time += 0.5; listener.tick()
        check(wakes == 0, "not before the quiet")
        time += 0.5; listener.tick()
        check(wakes == 1 && armer.disarms == disarmsBefore + 1 && !listener.armed, "a wake releases the microphone then hands over once")
        listener.reconcile()
        check(!listener.armed, "not re-armed while the capture is open")
        time += 0.5; listener.tick()
        check(!listener.armed && listener.handoffPhase == .capturing, "the capture opened")
        facts.microphoneInUse = false
        time += 0.5; listener.tick()
        check(!listener.armed, "not re-armed the moment the capture closes")
        time += 0.5; listener.tick()
        check(listener.armed, "re-armed once the capture has closed and settled")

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
        let recyclesBefore = armer.recycles
        listener.receive(WakeHeard(text: "stop", final: true, confidence: nil, at: time + 1))
        check(stops == 1 && armer.recycles == recyclesBefore + 1, "stop reaches the Stop path, then the buffer is dropped")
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

        // The armer giving up releases and stays off until the key is cycled.
        listener.machine = { PresenceMachine(state: .ready) }
        armer.fail?()
        check(!listener.armed && WakeListener.status == WakeListener.gaveUp, "an armer giving up shows not listening")
        listener.reconcile()
        check(!listener.armed, "no retry loop after giving up")
        facts.keyOn = false
        listener.reconcile()
        facts.keyOn = true
        listener.reconcile()
        check(listener.armed, "turning the key off and on again retries")

        // A refusal from the armer is shown and not retried.
        listener.shutDown()
        check(!listener.armed, "shut down releases the microphone")
        armer.refuse = "Not listening. On-device English speech recognition is not available on this Mac."
        facts.keyOn = false
        listener.reconcile()
        facts.keyOn = true
        listener.reconcile()
        check(!listener.armed && WakeListener.status == armer.refuse, "an armer refusal is shown")
        for status in [WakeListener.gaveUp, WakeListener.listening, SpeechWakeRecogniser.unavailable] {
            check(!status.contains("\u{2014}") && !status.contains("\u{2013}"), "no dashes in status wording")
        }
    }

    // MARK: the key unset

    static func checkKeyUnset() {
        // The app never sets eligibility with the key off. Even with it set and the key off, nothing is made.
        var made = 0
        let real = WakeListener(makeArmer: {
            made += 1
            return RecognisingWakeArmer(recogniser: SpeechWakeRecogniser())
        }, schedule: { $0() })
        for _ in 0..<5 { real.reconcile(); real.tick() }
        var facts = Rig.allowed()
        facts.keyOn = false
        real.eligibility = { facts }
        for _ in 0..<5 { real.reconcile(); real.tick() }
        check(made == 0 && !real.armed, "key unset: no armer is made")
        check(SpeechWakeRecogniser.enginesMade == 0, "key unset: no audio engine is made")

        let rig = Rig()
        rig.facts.keyOn = false
        for _ in 0..<5 { rig.listener.reconcile() }
        rig.advance(10)
        check(rig.made == 0 && rig.recogniser.opens == 0 && rig.log.isEmpty, "key unset: the counting fake is never opened")
    }

    // MARK: wake and hand-off

    static func checkWakeAndHandoff() {
        let rig = Rig()
        rig.listener.reconcile()
        check(rig.listener.armed && rig.log == ["open", "task"], "arms with its own microphone and task")
        rig.time += 1
        rig.recogniser.say("Proxa")
        check(rig.position("capture") == nil, "one partial does not wake")
        rig.time += 0.2
        rig.recogniser.say("Proxa")
        check(rig.position("capture") == nil && rig.recogniser.isOpen, "two name-only partials wait for quiet")
        rig.advance(1)
        guard let closed = rig.position("close"), let captured = rig.position("capture") else {
            check(false, "the name wakes and hands over")
            return
        }
        check(closed < captured, "the armer's microphone closes before the capture starts")
        check(rig.openAtCapture == false, "two engines never hold the input together")
        check(!rig.listener.armed && rig.listener.handoffPhase == .handingOver, "handing over")

        // While the capture runs nothing opens the microphone again, however often the facts are read.
        rig.advance(5)
        rig.listener.reconcile()
        check(rig.recogniser.opens == 1 && rig.listener.handoffPhase == .capturing, "no re-arm while capturing")
        rig.facts.microphoneInUse = false
        rig.time += 0.5
        rig.listener.tick()
        check(rig.recogniser.opens == 1 && rig.listener.handoffPhase == .closing, "no re-arm as the capture closes")
        rig.advance(1)
        check(rig.recogniser.opens == 2 && rig.listener.armed, "re-arms after the capture has fully closed")
        check(rig.log.lastIndex(of: "open")! > captured, "the re-arm comes after the capture")
    }

    static func checkSettlingHandoff() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.time += 1
        rig.recogniser.say("Proxa open")
        rig.time += 0.2
        rig.recogniser.say("Proxa open")
        check(rig.position("capture") == nil && rig.listener.handoffPhase == .settling, "mid-sentence waits for a pause")
        check(rig.recogniser.isOpen && rig.recogniser.cancels == 1 && rig.recogniser.tasks == 2, "the buffer is dropped and a fresh task listens")
        rig.time += 0.3
        rig.recogniser.say("Safari")
        rig.time += 0.2
        rig.listener.tick()
        check(rig.position("capture") == nil, "still talking, no capture yet")
        rig.advance(1)
        guard let closed = rig.position("close"), let captured = rig.position("capture") else {
            check(false, "the pause hands over")
            return
        }
        check(closed < captured && rig.openAtCapture == false, "the pause releases then starts the capture")
    }

    // MARK: Stop

    static func checkStopWhileArmed() {
        let rig = Rig()
        rig.listener.reconcile()
        // Stop is acted on while Proxa speaks, while busy or while asleep, never while idle.
        rig.time += 1
        rig.recogniser.say("stop", final: true)
        check(rig.position("stop") == nil, "stop while idle and quiet is ignored")
        rig.listener.proxaSpeech(true)
        rig.time += 2
        let before = rig.log.count
        rig.recogniser.say("Proxa stop", final: true)
        check(rig.position("stop") == before, "Stop while armed goes first, before any armer call")
        check(rig.log.count > before + 1 && rig.listener.armed, "then the buffer is dropped and listening goes on")
        rig.listener.proxaSpeech(false)
        var asleep = PresenceMachine(state: .ready)
        asleep.apply(.sleepPhrase)
        rig.listener.machine = { asleep }
        rig.time += 5
        rig.recogniser.say("stop", final: true)
        check(rig.log.filter { $0 == "stop" }.count == 2, "Stop passes while asleep")
    }

    static func checkStopLatency() {
        // The Stop path calls reconcile (through the app's status update). With a slow microphone, that call
        // must not wait for the microphone to open: arming is deferred until after Stop has returned.
        let rig = Rig()
        rig.deferArm = true
        rig.recogniser.openDelay = 200_000
        var reconcileTime: TimeInterval = 0
        var opensDuringStop = -1
        rig.listener.onStop = { [unowned rig] in
            rig.log.append("stop")
            let start = ProcessInfo.processInfo.systemUptime
            rig.listener.reconcile()
            reconcileTime = ProcessInfo.processInfo.systemUptime - start
            opensDuringStop = rig.recogniser.opens
        }
        rig.listener.reconcile()
        check(rig.recogniser.opens == 0 && rig.pending.count == 1, "arming is deferred, not done in reconcile")
        rig.flush()
        check(rig.listener.armed && rig.recogniser.opens == 1, "the deferred arm opens the microphone")

        rig.listener.proxaSpeech(true)
        rig.time += 1
        let start = ProcessInfo.processInfo.systemUptime
        rig.recogniser.say("Proxa stop", final: true)
        let stopTime = ProcessInfo.processInfo.systemUptime - start
        check(opensDuringStop == 1 && reconcileTime < 0.05, "reconcile on the Stop path never opens the microphone")
        check(stopTime < 0.05, "the whole Stop path took \(Int(stopTime * 1000)) ms with a 200 ms microphone")

        // The same with the armer released: a Stop from the key path reconciles and returns at once.
        rig.facts.screenLocked = true
        rig.listener.reconcile()
        rig.facts.screenLocked = false
        let keyStart = ProcessInfo.processInfo.systemUptime
        rig.listener.onStop?()
        let keyTime = ProcessInfo.processInfo.systemUptime - keyStart
        check(keyTime < 0.05 && rig.recogniser.opens == 1 && rig.pending.count == 1, "a Stop key press does not wait on the armer")
        rig.flush()
        check(rig.listener.armed && rig.recogniser.opens == 2, "the armer returns after Stop has finished")
    }

    // MARK: restarts

    static func checkErrorStorm() {
        let rig = Rig()
        rig.listener.reconcile()
        var restarts: [Int] = []
        for _ in 0..<5 {
            rig.time += 1
            rig.recogniser.end("com.example.recogniser", 1)
            let tasks = rig.recogniser.tasks
            rig.advance(6)
            restarts.append(rig.recogniser.tasks - tasks)
        }
        check(restarts == [1, 1, 1, 1, 0], "errors restart with backoff, then stop")
        check(!rig.listener.armed && !rig.recogniser.isOpen, "giving up releases the microphone")
        check(WakeListener.status == WakeListener.gaveUp, "giving up shows a not listening status")
        let opens = rig.recogniser.opens
        rig.advance(30)
        rig.listener.reconcile()
        check(rig.recogniser.opens == opens, "no spinning after giving up")
        rig.facts.keyOn = false
        rig.listener.reconcile()
        rig.facts.keyOn = true
        rig.listener.reconcile()
        check(rig.listener.armed && rig.recogniser.opens == opens + 1, "the key off and on tries again")

        // Backoff timing: the second failure waits a second, not less.
        let timing = Rig()
        timing.listener.reconcile()
        timing.recogniser.end("x", 1)
        timing.advance(0.5)
        check(timing.recogniser.tasks == 2, "the first retry waits half a second")
        timing.time += 1
        timing.recogniser.end("x", 1)
        timing.advance(0.5)
        check(timing.recogniser.tasks == 2, "the second retry has not happened after half a second")
        timing.advance(0.5)
        check(timing.recogniser.tasks == 3, "the second retry waits a second")

        // A task that fails to start counts too, and the storm still ends.
        let refusing = Rig()
        refusing.listener.reconcile()
        refusing.recogniser.refuseOpen = "busy"
        refusing.recogniser.routeChange()
        refusing.advance(60)
        check(!refusing.listener.armed && WakeListener.status == WakeListener.gaveUp, "a microphone that will not reopen ends in a visible give-up")
    }

    static func checkDurationLimit() {
        let wide = WakeRetention.Settings(window: 1_000, hardWindow: 1_000)
        let rig = Rig(retention: wide)
        rig.listener.reconcile()
        for _ in 0..<4 {
            rig.advance(55)
            let tasks = rig.recogniser.tasks
            rig.recogniser.end(WakeTaskEnd.assistantDomain, 216)
            check(rig.recogniser.tasks == tasks + 1, "the duration limit restarts at once")
        }
        check(rig.listener.armed && rig.recogniser.opens == 1, "duration limit restarts never close the microphone or give up")
        let tasks = rig.recogniser.tasks
        rig.recogniser.end(WakeTaskEnd.assistantDomain, 1110)
        check(rig.recogniser.tasks == tasks + 1 && rig.listener.armed, "no speech restarts at once")
        rig.time += 1
        rig.recogniser.say("the weather", final: true)
        check(rig.recogniser.tasks == tasks + 2, "a final starts a fresh task")
    }

    static func checkRollingWindow() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.advance(8.5)
        check(rig.recogniser.tasks == 2 && rig.recogniser.finishes == 0, "a silent task is dropped on the window")
        rig.time += 0.1
        rig.recogniser.say("the next song is")
        rig.advance(1)
        check(rig.recogniser.finishes == 1 && rig.recogniser.tasks == 3, "a pause ends the utterance and starts fresh")
        for _ in 0..<80 {
            rig.time += 0.2
            rig.recogniser.say("talk radio keeps going")
            rig.listener.tick()
        }
        check(rig.recogniser.tasks >= 4, "constant talk is still cut on the hard window")
        check(rig.recogniser.opens == 1, "recycling never reopens the microphone")
    }

    static func checkRouteChange() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.recogniser.routeChange()
        check(!rig.recogniser.isOpen && rig.recogniser.closes == 1 && rig.listener.armed, "a route change closes the microphone")
        rig.advance(0.5)
        check(rig.recogniser.isOpen && rig.recogniser.opens == 2 && rig.recogniser.current != nil, "and opens it again after a settle")

        rig.recogniser.audioGap = 5
        rig.advance(0.5)
        check(!rig.recogniser.isOpen, "an input that stops delivering audio is closed")
        rig.recogniser.audioGap = 0
        rig.advance(1)
        check(rig.recogniser.isOpen && rig.listener.armed, "and reopened after a wait")

        let flapping = Rig()
        flapping.listener.reconcile()
        for _ in 0..<40 {
            flapping.time += 0.05
            flapping.recogniser.routeChange()
            flapping.advance(1)
        }
        check(!flapping.listener.armed && WakeListener.status == WakeListener.gaveUp, "a flapping route gives up visibly")
    }

    // MARK: blockers

    static func checkBlockers() {
        var cases: [(String, (inout WakeEligibility) -> Void, String)] = []
        cases.append(("lock", { $0.screenLocked = true }, "locked"))
        cases.append(("meeting start", { $0.meetingLive = true }, "meeting"))
        cases.append(("secure input", { $0.secureInput = true }, "password"))
        cases.append(("sleep", { $0.systemSleeping = true }, "sleeps"))
        for (name, block, word) in cases {
            let rig = Rig()
            rig.listener.reconcile()
            block(&rig.facts)
            rig.listener.tick()
            check(!rig.recogniser.isOpen && !rig.listener.armed, "\(name) releases the microphone on the next tick")
            check(WakeListener.status.contains(word), "\(name) says why")
            rig.advance(20)
            check(rig.recogniser.opens == 1, "never armed during \(name)")
            rig.recogniser.say("Proxa", final: true)
            check(rig.position("capture") == nil, "nothing heard during \(name) is acted on")
            rig.facts = Rig.allowed()
            rig.listener.tick()
            check(rig.listener.armed && rig.recogniser.opens == 2, "\(name) cleared, listening again")
        }
    }

    static func checkKeyOffMidSession() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.time += 1
        rig.recogniser.say("Proxa open")
        rig.time += 0.2
        rig.recogniser.say("Proxa open")
        check(rig.listener.handoffPhase == .settling, "woken mid-sentence")
        rig.facts.keyOn = false
        rig.listener.reconcile()
        check(!rig.recogniser.isOpen && rig.listener.handoffPhase == .idle, "the key off releases and abandons the hand-off")
        rig.advance(5)
        check(rig.position("capture") == nil && rig.recogniser.opens == 1, "no capture starts and nothing reopens")
        check(WakeListener.status.hasPrefix("Off"), "the status says off")
    }

    // MARK: captures started by the person

    static func checkOtherCaptures() {
        // A key press or another capture: the armer gives the input back before that capture's engine exists.
        let rig = Rig()
        rig.listener.reconcile()
        rig.listener.releaseForCapture()
        rig.log.append("other capture")
        rig.facts.microphoneInUse = true
        check(!rig.recogniser.isOpen && rig.position("close")! < rig.position("other capture")!, "the armer closes before another capture opens")
        rig.advance(5)
        check(rig.recogniser.opens == 1, "no re-arm while that capture runs")
        rig.facts.microphoneInUse = false
        rig.advance(1)
        check(rig.listener.armed && rig.recogniser.opens == 2, "re-arms after that capture closes")

        // Stop while waiting for the person to pause: no capture starts afterwards, and Stop waits on nothing.
        let stopped = Rig()
        stopped.listener.reconcile()
        stopped.time += 1
        stopped.recogniser.say("Proxa open")
        stopped.time += 0.2
        stopped.recogniser.say("Proxa open")
        check(stopped.listener.handoffPhase == .settling, "settling before Stop")
        stopped.deferArm = true
        let cancels = stopped.recogniser.cancels
        stopped.listener.stopPressed()
        check(stopped.listener.handoffPhase == .idle && stopped.recogniser.cancels == cancels, "Stop abandons the hand-off without touching the armer")
        stopped.flush()
        check(stopped.recogniser.cancels == cancels + 1, "the buffer is dropped after Stop returns")
        stopped.deferArm = false
        stopped.advance(5)
        check(stopped.position("capture") == nil && stopped.listener.armed, "no capture starts after Stop, and listening goes on")
    }

    // MARK: no text kept

    static func checkNoText() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.recogniser.say("Proxa this sentence must not be kept anywhere")
        var labels = Mirror(reflecting: rig.listener!).children.compactMap(\.label)
        labels += Mirror(reflecting: RecognisingWakeArmer(recogniser: FakeRecogniser())).children.compactMap(\.label)
        labels += Mirror(reflecting: SpeechWakeRecogniser()).children.compactMap(\.label)
        let banned = ["text", "transcript", "audio", "words", "history"]
        check(!labels.contains { label in banned.contains { label.lowercased().contains($0) } }, "no text, transcript or audio field")
        check(!WakeListener.status.contains("sentence"), "the status never echoes what was heard")
    }

    // MARK: review fixes

    /// One error every ten minutes for a day never gives up, through the real armer driver.
    static func checkSpreadErrors() {
        let rig = Rig()
        rig.listener.reconcile()
        var gaveUp = false
        for _ in 0..<(6 * 24) {
            rig.time += 600
            rig.listener.tick()
            rig.recogniser.end("com.example.recogniser", 1)
            rig.advance(2)
            if !rig.listener.armed { gaveUp = true }
        }
        check(!gaveUp && rig.listener.armed, "an error every ten minutes for a day never gives up")
        // A real storm still does.
        rig.advance(600)
        for _ in 0..<5 {
            rig.recogniser.end("com.example.recogniser", 1)
            rig.advance(5)
        }
        check(!rig.listener.armed && WakeListener.status == WakeListener.gaveUp, "a real storm still gives up visibly")
    }

    /// After a give-up: one try after five minutes, then one per eligibility change. Never a loop.
    static func checkGiveUpRecovery() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.recogniser.refuseOpen = "busy"
        rig.recogniser.routeChange()
        rig.advance(60)
        check(!rig.listener.armed && WakeListener.status.contains("5 minutes"), "the give-up says when it tries again")
        let opens = rig.recogniser.opens
        rig.advance(240)
        check(rig.recogniser.opens == opens && !rig.listener.armed, "nothing is tried before five minutes")
        rig.recogniser.refuseOpen = nil
        rig.advance(61)
        check(rig.listener.armed && rig.recogniser.opens == opens + 1, "it recovers after five minutes")

        // Fails again: no more timed retries, but a capture ending tries once.
        rig.recogniser.refuseOpen = "busy"
        rig.recogniser.routeChange()
        rig.advance(60)
        check(!rig.listener.armed && WakeListener.status == WakeListener.gaveUpAgain, "the second give-up names only the event retry")
        let later = rig.recogniser.opens
        rig.advance(900)
        check(rig.recogniser.opens == later, "only one timed retry, so no spinning")
        rig.recogniser.refuseOpen = nil
        rig.facts.microphoneInUse = true
        rig.advance(1)
        rig.facts.microphoneInUse = false
        rig.advance(1)
        check(rig.listener.armed, "a capture ending tries again")

        // An unlock tries again too.
        rig.recogniser.refuseOpen = "busy"
        rig.recogniser.routeChange()
        rig.advance(60)
        check(!rig.listener.armed, "given up once more")
        rig.recogniser.refuseOpen = nil
        rig.listener.screenLockChanged(true)
        rig.advance(1)
        check(!rig.listener.armed, "locked: not listening")
        rig.listener.screenLockChanged(false)
        rig.advance(1)
        check(rig.listener.armed, "an unlock tries again")
    }

    /// Every blocker arriving while a hand-off waits for quiet cancels it: no capture ever opens.
    static func checkBlockersDuringWait() {
        var cases: [(String, (inout WakeEligibility) -> Void)] = []
        cases.append(("secure input", { $0.secureInput = true }))
        cases.append(("microphone access lost", { $0.microphoneGranted = false }))
        cases.append(("speech access lost", { $0.speechGranted = false }))
        cases.append(("meeting start", { $0.meetingLive = true }))
        cases.append(("lock", { $0.screenLocked = true }))
        cases.append(("sleep", { $0.systemSleeping = true }))
        cases.append(("key off", { $0.keyOn = false }))
        for (name, block) in cases {
            let rig = Rig()
            rig.listener.reconcile()
            rig.time += 0.1
            rig.recogniser.say("Proxa open")
            rig.time += 0.1
            rig.recogniser.say("Proxa open my")
            check(rig.listener.handoffPhase == .settling, "\(name): waiting for quiet")
            rig.listener.tick()
            block(&rig.facts)
            rig.advance(5)
            check(rig.position("capture") == nil && rig.listener.handoffPhase == .idle, "\(name) during the wait: no capture")
            check(!rig.recogniser.isOpen, "\(name) during the wait: the microphone is released")
        }
        // The blocker arrives between the tick's reconcile and the hand-off itself: the effect checks again.
        let rig = Rig()
        rig.listener.reconcile()
        rig.time += 0.1
        rig.recogniser.say("Proxa open")
        rig.time += 0.1
        rig.recogniser.say("Proxa open my")
        var reads = 0
        rig.listener.eligibility = { [unowned rig] in
            reads += 1
            var facts = rig.facts
            if reads > 1 { facts.secureInput = true }
            return facts
        }
        rig.time += 1
        rig.listener.tick()
        check(rig.position("capture") == nil, "a blocker that arrives at the hand-off itself still stops the capture")
        check(rig.listener.handoffPhase == .idle && !rig.recogniser.isOpen, "and nothing is left waiting")
        for (name, signal) in [("lock signal", true), ("display sleep", false)] {
            let lock = Rig()
            lock.listener.reconcile()
            lock.time += 0.1
            lock.recogniser.say("Proxa open")
            lock.time += 0.1
            lock.recogniser.say("Proxa open my")
            if signal { lock.listener.screenLockChanged(true) } else { lock.listener.displaysChanged(asleep: true) }
            lock.advance(5)
            check(lock.position("capture") == nil && !lock.recogniser.isOpen, "\(name) during the wait: no capture")
        }
    }

    /// The reviewer's sequence: Proxa speaks, a blocker releases the armer, it clears while Proxa still speaks.
    static func checkEchoAcrossRelease() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.listener.proxaSpeech(true)
        rig.facts.secureInput = true
        rig.advance(0.5)
        rig.facts.secureInput = false
        rig.advance(0.5)
        check(rig.listener.armed, "re-armed while Proxa still speaks")
        rig.time += 0.1
        rig.recogniser.say("Proxa open Safari")
        rig.time += 0.1
        rig.recogniser.say("Proxa open Safari", final: true)
        rig.advance(3)
        check(rig.position("capture") == nil, "Proxa never wakes itself after a release")
        // Speech ends while released: the echo tail still applies on re-arm.
        rig.facts.secureInput = true
        rig.advance(0.5)
        rig.listener.proxaSpeech(false)
        rig.facts.secureInput = false
        rig.advance(0.5)
        rig.recogniser.say("Proxa open Safari", final: true)
        rig.advance(3)
        check(rig.position("capture") == nil, "the echo tail applies on re-arm")
    }

    /// A talker who never pauses: no capture ever opens, and the armer keeps listening.
    static func checkTalkerNeverPauses() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.time += 0.1
        rig.recogniser.say("Proxa delete")
        for _ in 0..<40 {
            rig.time += 0.25
            rig.recogniser.say("Proxa delete everything and keep talking")
            rig.listener.tick()
        }
        check(rig.position("capture") == nil && rig.listener.armed, "a talker who never pauses never opens a capture")
        check(rig.listener.handoffPhase == .idle, "the wake is dropped and listening goes on")
    }

    /// The lock and display signals release the microphone on their own and re-arm when cleared.
    static func checkLockSignals() {
        let rig = Rig()
        rig.listener.reconcile()
        rig.listener.screenLockChanged(true)
        check(!rig.recogniser.isOpen && WakeListener.status.contains("locked"), "the lock notification releases at once")
        rig.advance(5)
        check(rig.recogniser.opens == 1, "never armed while the lock signal holds")
        rig.listener.screenLockChanged(false)
        rig.advance(0.5)
        check(rig.listener.armed, "an unlock re-arms")
        rig.listener.displaysChanged(asleep: true)
        check(!rig.recogniser.isOpen && WakeListener.status.contains("sleeps"), "display sleep releases at once")
        rig.listener.displaysChanged(asleep: false)
        rig.advance(0.5)
        check(rig.listener.armed, "display wake re-arms")
    }

    /// Idleness never releases the microphone. Low Power Mode does only when the person chose it, says so once, and
    /// listening returns by itself, at once, with no input and not on the slow tick.
    static func checkPowerAndIdle() {
        // By default Low Power Mode changes nothing.
        let plain = Rig()
        plain.listener.setTicking(true)
        plain.listener.lowPower = { true }
        plain.listener.reconcile()
        plain.advance(0.5)
        check(plain.listener.armed, "power: Low Power Mode alone does not release the microphone")
        // Hours of quiet, no key and no click: still listening, display awake.
        for hours in [1.0, 6.0, 24.0, 72.0] {
            plain.time += hours * 3600
            plain.advance(0.5)
            check(plain.listener.armed && plain.listener.rate == .fast, "idle: still listening after \(Int(hours)) quiet hours")
        }

        let rig = Rig()
        rig.listener.setTicking(true)
        var lowPower = false
        var notices = [String]()
        rig.listener.lowPower = { lowPower }
        rig.listener.pauseInLowPower = { true }
        rig.listener.onNotice = { text, _ in notices.append(text) }
        rig.listener.reconcile()
        rig.advance(0.5)
        check(rig.listener.armed && notices.isEmpty, "power: choice on, Low Power Mode off, listening and no notice")
        lowPower = true
        rig.listener.reconcile()
        check(!rig.listener.armed && !rig.recogniser.isOpen && WakeListener.status.contains("Low Power"), "power: the chosen pause releases the microphone")
        check(notices == [WakeListenerNotice.lowPower], "power: one notice, shown and spoken, when the pause begins")
        rig.listener.reconcile()
        rig.listener.reconcile()
        check(notices.count == 1, "power: the notice is not repeated while paused")
        check(rig.listener.rate == .slow, "power: the timer is slow while paused")
        let opens = rig.recogniser.opens
        lowPower = false
        rig.listener.reconcile()
        rig.advance(0)
        check(rig.listener.armed && rig.recogniser.opens == opens + 1, "power: listening returns on the power notification, not the slow tick")
        lowPower = true
        rig.listener.reconcile()
        check(notices.count == 2, "power: a second pause says so again")
        lowPower = false
        rig.listener.reconcile()
        rig.advance(0)

        // Notice rules: key off, a higher reason in front, and a live meeting.
        let off = Rig()
        var offNotices = [String]()
        off.facts.keyOn = false
        off.listener.lowPower = { true }
        off.listener.pauseInLowPower = { true }
        off.listener.onNotice = { text, _ in offNotices.append(text) }
        off.listener.reconcile()
        check(offNotices.isEmpty, "notice: nothing with Always listen off")
        let higher = Rig()
        var higherNotices = [String]()
        higher.facts.systemSleeping = true
        higher.listener.lowPower = { true }
        higher.listener.pauseInLowPower = { true }
        higher.listener.onNotice = { text, _ in higherNotices.append(text) }
        higher.listener.reconcile()
        check(higherNotices.isEmpty, "notice: nothing while sleep is the reason in front")
        higher.facts.systemSleeping = false
        higher.listener.reconcile()
        check(higherNotices.count == 1, "notice: said once the Low Power pause is the reason")
        let meeting = Rig()
        var meetingNotices = [(String, Bool)]()
        meeting.facts.meetingLive = true
        meeting.listener.lowPower = { true }
        meeting.listener.pauseInLowPower = { true }
        meeting.listener.onNotice = { text, speak in meetingNotices.append((text, speak)) }
        meeting.listener.reconcile()
        check(meetingNotices.count == 1 && meetingNotices[0].1 == false, "notice: shown but not spoken in a live meeting")
        let plainNotice = Rig()
        var spoken = [Bool]()
        plainNotice.listener.lowPower = { true }
        plainNotice.listener.pauseInLowPower = { true }
        plainNotice.listener.onNotice = { _, speak in spoken.append(speak) }
        plainNotice.listener.reconcile()
        check(spoken == [true], "notice: spoken outside a meeting")

        // Locked or the display asleep: slow, then back at once with no input.
        rig.facts.screenLocked = true
        rig.listener.screenLockChanged(true)
        check(!rig.listener.armed && rig.listener.rate == .slow, "lock: released and slow")
        rig.facts.screenLocked = false
        rig.listener.screenLockChanged(false)
        rig.advance(0)
        check(rig.listener.armed && rig.listener.rate == .fast, "lock: listening returns on unlock with no input")
        rig.listener.displaysChanged(asleep: true)
        check(!rig.listener.armed && rig.listener.rate == .slow, "display: released and slow while asleep")
        rig.listener.displaysChanged(asleep: false)
        rig.advance(0)
        check(rig.listener.armed && rig.listener.rate == .fast, "display: listening returns on wake with no input")
        // The first command after a pause is heard inside fifteen seconds without waiting for any tick.
        rig.listener.displaysChanged(asleep: true)
        rig.listener.displaysChanged(asleep: false)
        rig.advance(0)
        rig.time += 1
        rig.listener.proxaSpeech(true)
        rig.time += 2
        rig.recogniser.say("Proxa stop", final: true)
        check(rig.position("stop") != nil, "wake: Stop is heard right after a pause")

        // Source guards: no idle path remains, and the choice is off by default.
        let listener = (try? String(contentsOfFile: "apps/macos/WakeListener.swift", encoding: .utf8)) ?? ""
        check(!listener.contains("inputIdle") && !listener.contains("WakeIdle") && !listener.contains("longIdle"), "idle: no idle release in the listener")
        check(!(UserDefaults.standard.object(forKey: WakeListenerNotice.pauseKey) as? Bool ?? false), "power: the Low Power choice is off by default")
    }

    /// The timer: off with the key, fast normally, slow while a lasting blocker holds, always with a tolerance.
    static func checkTickRate() {
        let rig = Rig()
        check(rig.listener.rate == .off, "rate: no timer before the key is on")
        rig.listener.setTicking(true)
        check(rig.listener.rate == .fast, "rate: fast when listening is allowed")
        rig.facts.screenLocked = true
        rig.listener.reconcile()
        check(rig.listener.rate == .slow, "rate: slow while the screen is locked")
        rig.facts.screenLocked = false
        rig.listener.reconcile()
        check(rig.listener.rate == .fast, "rate: fast again when the lock clears")
        rig.listener.displaysChanged(asleep: true)
        check(rig.listener.rate == .slow, "rate: slow while the displays sleep")
        rig.listener.displaysChanged(asleep: false)
        check(rig.listener.rate == .fast, "rate: fast when the displays wake")
        rig.facts.meetingLive = true
        rig.listener.reconcile()
        check(rig.listener.rate == .slow, "rate: slow during a live meeting")
        rig.facts.meetingLive = false
        rig.listener.reconcile()
        check(rig.listener.rate == .fast, "rate: fast when the meeting ends")
        rig.facts.microphoneInUse = true
        rig.listener.reconcile()
        check(rig.listener.rate == .fast, "rate: a short capture does not slow the timer")
        rig.facts.microphoneInUse = false
        rig.facts.keyOn = false
        rig.listener.reconcile()
        check(rig.listener.rate == .off, "rate: no timer with the key off")
        rig.facts.keyOn = true
        rig.listener.reconcile()
        check(rig.listener.rate == .fast, "rate: the key back on starts the timer")
        rig.listener.setTicking(false)
        check(rig.listener.rate == .off, "rate: setTicking(false) stops the timer")
        check(WakeTicking.fastTolerance > 0 && WakeTicking.slowTolerance > 0 && WakeTicking.slowSeconds >= 10, "rate: both paces carry a tolerance")
        // A quiet tick reads the facts once, not five times.
        let counted = Rig()
        counted.listener.setTicking(true)
        counted.listener.reconcile()
        counted.advance(0.5)
        var reads = 0
        counted.listener.eligibility = { reads += 1; return counted.facts }
        counted.listener.tick()
        check(reads == 1, "rate: a quiet tick reads the facts once, read \(reads)")
        let source = (try? String(contentsOfFile: "apps/macos/WakeListener.swift", encoding: .utf8)) ?? ""
        check(source.contains("timer.tolerance = tolerance"), "rate: the timer is given its tolerance")
        let support = (try? String(contentsOfFile: "apps/macos/WakeSupport.swift", encoding: .utf8)) ?? ""
        check(support.contains("isLowPowerModeEnabled") && support.contains("NSProcessInfoPowerStateDidChange"), "rate: Low Power Mode is read and watched")
        check(ExperimentalFlags.flag(WakeListener.key) != nil && !ExperimentalFlags.effective(WakeListener.key, UserDefaults(suiteName: "proxa.wake.rate.\(UUID().uuidString)")!), "rate: Always listen is off by default")
    }

    /// The reviewer's probe files, case by case (ArmerProbe.swift, ArmerProbe2.swift, PolicyProbe.swift).
    static func checkReviewerProbes() {
        // ArmerProbe 1: an error every 10 minutes with ticks in between never gives up.
        let sporadic = Rig()
        sporadic.listener.reconcile()
        for _ in 1...6 {
            sporadic.advance(600)
            sporadic.recogniser.end("x", 1)
        }
        sporadic.advance(2)
        check(sporadic.listener.armed, "probe 1: six errors ten minutes apart keep listening")
        // ArmerProbe 2: a route change once an hour.
        let hourly = Rig()
        hourly.listener.reconcile()
        for _ in 1...6 {
            hourly.advance(3600)
            hourly.recogniser.routeChange()
            hourly.advance(2)
        }
        check(hourly.listener.armed, "probe 2: an hourly route change keeps listening")
        // ArmerProbe2 B: two name-only partials mid-sentence do not hand over at once.
        let twice = Rig()
        twice.listener.reconcile()
        twice.time += 0.1
        twice.recogniser.say("Proxa")
        twice.time += 0.1
        twice.recogniser.say("Proxa")
        check(twice.position("capture") == nil && twice.recogniser.isOpen, "probe B: no hand-off on two partials")
        // ArmerProbe2 D: Stop does not release the armer. That is by design and documented: the armer keeps
        // listening for the name after Stop.
        let stop = Rig()
        stop.listener.reconcile()
        stop.listener.stopPressed()
        check(stop.listener.armed && stop.recogniser.isOpen, "probe D: Stop leaves the armer listening, as documented")
    }

    // MARK: the experimental level gate (core/WakeLevelGate.swift)

    static func checkQuietRoomGate() {
        // Switch off: the tap is never told about a gate and tasks run back to back as before.
        let off = Rig()
        off.listener.reconcile()
        off.advance(60)
        check(off.recogniser.gateCalls.isEmpty, "quiet switch off: the gate is never touched")
        check(off.recogniser.tasks >= 5, "quiet switch off: tasks keep starting in a quiet room, as before (\(off.recogniser.tasks))")
        // Switch on, quiet room: the microphone is open but no task starts, for a whole minute.
        let quiet = Rig()
        quiet.quietSwitch = true
        quiet.listener.reconcile()
        quiet.advance(60)
        check(quiet.recogniser.isOpen && quiet.listener.armed, "quiet switch on: still listening")
        check(quiet.recogniser.gateCalls == [true], "quiet switch on: the tap is told once")
        check(quiet.recogniser.tasks == 0, "quiet switch on: no recognition task in a quiet room (\(quiet.recogniser.tasks))")
        // An onset starts a task at once, and the wake word still works.
        quiet.recogniser.rise()
        check(quiet.recogniser.tasks == 1, "an onset starts a task at once")
        quiet.time += 0.1
        quiet.recogniser.say("Proxa")
        quiet.time += 0.2
        quiet.recogniser.say("Proxa")
        quiet.advance(1)
        check(quiet.position("capture") != nil, "the wake word still hands over after an onset")
        // Work running, as the app really has it: busy and the microphone counted in use (`wakeMicrophoneInUse`
        // is true whenever the model is active or the island is working or waiting on a card). The wake listener
        // is released then, with or without the switch, and Stop is heard by the separate Stop listener.
        let working = Rig()
        working.quietSwitch = true
        working.listener.reconcile()
        working.advance(2)
        check(working.recogniser.tasks == 0, "quiet before work starts")
        working.busy = true
        working.facts.microphoneInUse = true
        working.advance(2)
        check(!working.listener.armed && !working.recogniser.isOpen, "work running: the wake listener is released, switch or not")
        // Proxa speaking: Stop passes then, so the recogniser is fed at once.
        let speaking = Rig()
        speaking.quietSwitch = true
        speaking.listener.reconcile()
        speaking.advance(2)
        speaking.listener.proxaSpeech(true)
        check(speaking.recogniser.tasks >= 1 && speaking.recogniser.gateCalls.last == false, "Proxa speaking: a task starts at once, ungated")
        speaking.time += 0.1
        speaking.recogniser.say("Proxa stop", final: true)
        check(speaking.position("stop") != nil, "Stop is heard in a quiet room while Proxa speaks")
        // The echo tail just after Proxa speaks: still ungated, then gated again once it has passed.
        let echo = Rig()
        echo.quietSwitch = true
        echo.listener.reconcile()
        echo.advance(2)
        echo.listener.proxaSpeech(true)
        echo.listener.proxaSpeech(false)
        echo.advance(0.5)
        check(echo.recogniser.gateCalls.last == false, "inside the echo tail the recogniser is still fed")
        echo.advance(2)
        check(echo.recogniser.gateCalls.last == true, "after the echo tail the gate is back on")
        // Asleep: Stop passes then too, so nothing is gated.
        let asleep = Rig()
        asleep.quietSwitch = true
        asleep.listener.machine = { PresenceMachine(state: .asleep) }
        asleep.listener.reconcile()
        asleep.advance(2)
        check(asleep.listener.armed && asleep.recogniser.tasks >= 1 && asleep.recogniser.gateCalls.last != true,
              "asleep: still listening, fed all the time, as with the switch off")
        // Turning the switch off while waiting starts a task on the next tick, as before.
        let turned = Rig()
        turned.quietSwitch = true
        turned.listener.reconcile()
        turned.advance(2)
        turned.quietSwitch = false
        turned.advance(1)
        check(turned.recogniser.tasks >= 1 && turned.recogniser.gateCalls.last == false, "switching off mid wait feeds the recogniser again")
    }

    // MARK: the real tap feed, with synthetic buffers (no microphone, no engine, no recogniser)

    static func tone(_ value: Float, frames: Int = 1024, rate: Double = 16000, channels: UInt32 = 1,
                     interleaved: Bool = false) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: interleaved)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        let data = buffer.floatChannelData!
        let perChannel = interleaved ? frames * Int(channels) : frames
        let lanes = interleaved ? 1 : Int(channels)
        for lane in 0..<lanes {
            for index in 0..<perChannel { data[lane][index] = (index % 2 == 0 ? value : -value) }
        }
        return buffer
    }

    final class Recorder: WakeAudioSink {
        var buffers: [AVAudioPCMBuffer] = []
        func append(_ buffer: AVAudioPCMBuffer) { buffers.append(buffer) }
    }

    final class FeedClock: @unchecked Sendable {
        var time: TimeInterval = 100
    }

    final class Count: @unchecked Sendable {
        var rises = 0
    }

    /// Appends `seconds` of one level in 64 millisecond buffers, moving the clock with them.
    static func feed(_ feed: WakeFeed, _ clock: FeedClock, level: Float, seconds: Double) {
        var left = seconds
        while left > 0.0001 {
            clock.time += 0.064
            left -= 0.064
            feed.append(tone(level))
        }
    }

    static func checkWakeFeed() {
        // Level and copy.
        check(abs(WakeFeed.level(tone(0.1)) + 20) < 0.01, "feed: a 0.1 tone reads -20 dB")
        check(WakeFeed.level(tone(0)) == WakeLevelGate.silence, "feed: silence reads as silence")
        let int16 = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)!
        let whole = AVAudioPCMBuffer(pcmFormat: int16, frameCapacity: 256)!
        whole.frameLength = 256
        check(WakeFeed.level(whole) == 0, "feed: a format without float samples reads loud, so nothing is missed")
        let source = tone(0.25, channels: 2)
        let copy = WakeFeed.copy(source)
        check(copy != nil && copy !== source && copy!.frameLength == source.frameLength, "feed: copy is a new buffer of the same length")
        check(copy!.floatChannelData![1][3] == source.floatChannelData![1][3] && copy!.floatChannelData![0][0] == 0.25,
              "feed: copy keeps every channel's samples")
        let mixed = tone(0.5, channels: 2, interleaved: true)
        let mixedCopy = WakeFeed.copy(mixed)
        check(mixedCopy?.floatChannelData![0][2047] == mixed.floatChannelData![0][2047], "feed: copy keeps interleaved samples")

        // Switch off: straight to the task, nothing held.
        let clock = FeedClock()
        let plain = WakeFeed(clock: { clock.time })
        let sink = Recorder()
        plain.target(sink)
        let first = tone(0.001)
        plain.append(first)
        check(sink.buffers.count == 1 && sink.buffers[0] === first && plain.heldSeconds == 0, "feed off: each buffer goes straight to the task")
        plain.target(nil)
        feed(plain, clock, level: 0.001, seconds: 2)
        check(plain.heldSeconds == 0, "feed off: nothing is held with no task")

        // Switch on, a quiet room: about 0.6 seconds held, never a rise.
        let room = FeedClock()
        let gated = WakeFeed(clock: { room.time })
        let count = Count()
        gated.onRise { count.rises += 1 }
        gated.setGating(true, seed: -60)
        check(gated.levelOpen, "feed on: a new gate is open for its grace")
        feed(gated, room, level: 0.001, seconds: 5)
        check(count.rises == 0 && !gated.levelOpen, "feed on: a quiet room closes after the grace and stays closed")
        check(gated.heldSeconds >= 0.6 - 0.0001 && gated.heldSeconds < 0.7, "feed on: the pre-roll keeps about 0.6 seconds (\(gated.heldSeconds))")

        // An onset, then 0.9 seconds before the main thread opens the task: nothing from the onset is lost.
        let onset = tone(0.1)
        room.time += 0.064
        gated.append(onset)
        check(count.rises == 1 && gated.levelOpen, "feed on: an onset reports one rise and opens")
        feed(gated, room, level: 0.05, seconds: 0.9)
        check(gated.heldSeconds > 0.6 + 0.9, "feed on: from the onset nothing is trimmed while the task is awaited (\(gated.heldSeconds))")
        let task = Recorder()
        gated.target(task)
        check(task.buffers.contains { $0.floatChannelData![0][0] == 0.1 }, "feed on: the onset itself reaches the task")
        let levels = task.buffers.map { $0.floatChannelData![0][0] }
        check(levels.first == 0.001 && levels.last == 0.05, "feed on: pre-roll first, oldest to newest")
        check(gated.heldSeconds == 0, "feed on: the task took everything")
        gated.append(tone(0.05))
        check(task.buffers.count == levels.count + 1, "feed on: then each buffer goes to the task")

        // A task that never comes: the hold is capped at three seconds.
        gated.target(nil)
        room.time += 5
        feed(gated, room, level: 0.001, seconds: 3)
        feed(gated, room, level: 0.2, seconds: 6)
        check(gated.heldSeconds <= WakePreRoll<Int>.defaultCap + 0.0001, "feed on: the held sound never passes the cap (\(gated.heldSeconds))")

        // A rise that starts no task: once the gate closes, the hold ends and only the normal pre-roll stays.
        let lone = FeedClock()
        let orphan = WakeFeed(clock: { lone.time })
        orphan.setGating(true, seed: -60)
        feed(orphan, lone, level: 0.001, seconds: 5)
        feed(orphan, lone, level: 0.1, seconds: 0.5)
        check(orphan.heldSeconds > 0.6 + 0.4, "feed on: held from the onset while a task is awaited")
        feed(orphan, lone, level: 0.001, seconds: 3)
        check(!orphan.levelOpen && orphan.heldSeconds < 0.7, "feed on: no task came, so the gate closing drops the hold (\(orphan.heldSeconds))")

        // A rebuilt gate keeps the room's background and is open for its grace, so speech after it is heard.
        let rebuilt = FeedClock()
        let again = WakeFeed(clock: { rebuilt.time })
        again.setGating(true, seed: -60)
        feed(again, rebuilt, level: 0.001, seconds: 5)
        again.setGating(false)
        again.setGating(true)
        check(again.levelOpen, "feed rebuilt: open for its grace")
        feed(again, rebuilt, level: 0.001, seconds: 4)
        check(!again.levelOpen, "feed rebuilt: closes on the carried background")
        feed(again, rebuilt, level: 0.0178, seconds: 0.3)
        check(again.levelOpen, "feed rebuilt: speech at -35 dB opens it")
        // A stale loud background is never carried, and even a seeded gate hears speech in its grace.
        let loud = WakeFeed(clock: { rebuilt.time })
        loud.setGating(true, seed: -20)
        feed(loud, rebuilt, level: 0.02, seconds: 3)
        check(loud.levelOpen, "feed seeded loud: three seconds of speech at -34 dB are heard")
        // No background known at all: open from the start, so speech under way is heard.
        let fresh = FeedClock()
        let unseeded = WakeFeed(clock: { fresh.time })
        unseeded.setGating(true)
        check(unseeded.levelOpen, "feed new: opens at once with no background known")
        feed(unseeded, fresh, level: 0.0178, seconds: 2)
        check(unseeded.levelOpen, "feed new: two seconds of speech at -35 dB stay open")

        // The newer tap path hands over its own copy, which is kept as is.
        let owned = WakeFeed(clock: { fresh.time })
        owned.setGating(true, seed: -60)
        let mine = tone(0.001)
        owned.append(mine, owned: true)
        let taker = Recorder()
        owned.target(taker)
        check(taker.buffers.count == 1 && taker.buffers[0] === mine, "feed on: an owned buffer is not copied again")
    }
}
