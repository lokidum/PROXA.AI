import AVFoundation
import Speech

/// What the recogniser side reports to the armer. A result's text goes straight to the wake gate and is dropped.
enum WakeRecognitionEvent {
    case result(task: Int, text: String, final: Bool, confidence: Double?)
    /// The task ended without a final result, with the error the recogniser gave, if any.
    case ended(task: Int, errorDomain: String?, errorCode: Int?)
    /// The audio route or the engine's configuration changed. The microphone must be opened again.
    case routeChanged
    /// The sound level rose above the room's background while no task was open. Only with the experimental
    /// "Save power when the room is quiet" switch on (core/WakeLevelGate.swift).
    case levelRose
}

/// The audio and speech side of the armer: its own audio engine, its own tap and its own on-device recognition
/// request, separate from the command capture in `Voice`. A fake stands in for it in `tools/WakeListenerCheck.swift`.
@MainActor protocol WakeRecognising: AnyObject {
    /// Open the microphone. Nil when open, or the plain reason it cannot. Never asks for a permission.
    func open(_ events: @escaping @MainActor (WakeRecognitionEvent) -> Void) -> String?
    /// Start a fresh recognition task fed by the open tap. Nil when it could not start.
    func startTask() -> Int?
    /// Stop feeding this task and let its final reading arrive.
    func finishTask(_ id: Int)
    /// Cancel this task. Its audio and text are dropped and no more events come from it.
    func cancelTask(_ id: Int)
    /// Seconds since the tap last delivered audio, or nil when nothing is open.
    var secondsSinceAudio: TimeInterval? { get }
    /// Release the microphone and every task.
    func close()
    /// The experimental level gate (core/WakeLevelGate.swift): on, the tap keeps a short pre-roll while no task is
    /// open and reports `levelRose` at an onset. Never called with the switch off.
    func setLevelGate(_ on: Bool)
    /// True unless the level gate is on and the room is at its background level.
    var levelOpen: Bool { get }
}

extension WakeRecognising {
    func setLevelGate(_ on: Bool) {}
    var levelOpen: Bool { true }
}

/// The real armer. It drives a `WakeRecognising` with the pure policies in `core/WakeArmerPolicy.swift`:
/// a fresh task at every pause, decision and rolling window, a restart at the system's duration limit, capped
/// backoff on errors, a short settle after a route change, and a visible give-up after repeated failure.
/// It keeps no text: each reading is handed to `heard` and dropped.
@MainActor final class RecognisingWakeArmer: WakeArming {
    /// No audio from the tap for this long means the input was lost (unplugged, or taken by another app).
    static let stallLimit: TimeInterval = 3

    private let recogniser: WakeRecognising
    private let now: () -> TimeInterval
    private let retention: WakeRetention.Settings
    /// The experimental "Save power when the room is quiet" switch, read when it matters. Off by default; with it
    /// off nothing below about the level gate runs.
    private let levelGateOn: () -> Bool
    /// Work Stop would cancel, Proxa speaking, or a hand-off under way: the recogniser is fed all the time then.
    private var stopNeeded = false
    /// What the tap was last told about the gate.
    private var feedGating = false
    /// No task is open because the room is quiet. The next onset, or Stop starting to matter, starts one.
    private var waitingForLevel = false
    private var policy = WakeRestartPolicy()
    private var heard: (@MainActor (WakeHeard) -> Void)?
    private var failed: (@MainActor () -> Void)?
    private var armed = false
    private var micOpen = false
    private var current: Int?
    private var currentStarted: TimeInterval = 0
    private var lastReading: TimeInterval?
    private var finishing: [Int: TimeInterval] = [:]
    private var restartAt: TimeInterval?

    init(recogniser: WakeRecognising, retention: WakeRetention.Settings = WakeRetention.Settings(),
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         levelGate: @escaping () -> Bool = { false }) {
        self.recogniser = recogniser
        self.retention = retention
        self.now = now
        self.levelGateOn = levelGate
    }

    /// From the listener: whether Stop could matter now. While it does, the level gate never holds a task back.
    func stopMatters(_ on: Bool) {
        stopNeeded = on
        guard armed else { return }
        syncGate()
    }

    /// Keeps the tap's gate in line with the switch and with Stop, and starts a task that was waiting for sound
    /// once the gate allows it. Returns at once with the switch off and nothing left over from it being on.
    private func syncGate() {
        guard levelGateOn() || feedGating || waitingForLevel else { return }
        let gating = levelGateOn() && !stopNeeded
        if gating != feedGating {
            feedGating = gating
            recogniser.setLevelGate(gating)
        }
        guard waitingForLevel, current == nil, restartAt == nil else { return }
        if WakeLevelGate.mayStartTask(switchOn: levelGateOn(), stopMatters: stopNeeded, levelOpen: recogniser.levelOpen) {
            startTask()
        }
    }

    func arm(heard: @escaping @MainActor (WakeHeard) -> Void, failed: @escaping @MainActor () -> Void) -> String? {
        guard !armed else { return nil }
        policy = WakeRestartPolicy()
        if let refusal = recogniser.open({ [weak self] event in self?.receive(event) }) { return refusal }
        armed = true
        micOpen = true
        self.heard = heard
        self.failed = failed
        startTask()
        return nil
    }

    func disarm() {
        guard armed else { return }
        armed = false
        heard = nil
        failed = nil
        dropTasks()
        restartAt = nil
        micOpen = false
        feedGating = false
        waitingForLevel = false
        recogniser.close()
    }

    func recycle() {
        guard armed, let id = current else { return }
        recogniser.cancelTask(id)
        current = nil
        startTask()
    }

    func tick() {
        guard armed else { return }
        syncGate()
        let time = now()
        for (id, since) in finishing where time - since >= retention.finishGrace {
            recogniser.cancelTask(id)
            finishing[id] = nil
        }
        if let at = restartAt {
            if time >= at { restartAt = nil; startTask() }
            return
        }
        if micOpen, let quiet = recogniser.secondsSinceAudio, quiet >= Self.stallLimit {
            reopen(policy.ended(.failure, at: time))
            return
        }
        guard let id = current else { return }
        let age = time - currentStarted
        switch WakeRetention.onTick(taskAge: age, sinceLastReading: lastReading.map { time - $0 }, settings: retention) {
        case .keep:
            break
        case .discard:
            recogniser.cancelTask(id)
            current = nil
            startTask()
        case .finish:
            recogniser.finishTask(id)
            finishing[id] = time
            current = nil
            startTask()
        }
    }

    private func startTask() {
        guard armed else { return }
        if !micOpen {
            if recogniser.open({ [weak self] event in self?.receive(event) }) != nil {
                follow(policy.ended(.failure, at: now()))
                return
            }
            micOpen = true
            feedGating = false
        }
        // The experimental level gate. With the switch off and nothing left over from it, this is skipped.
        if levelGateOn() || feedGating || waitingForLevel {
            let gating = levelGateOn() && !stopNeeded
            if gating != feedGating {
                feedGating = gating
                recogniser.setLevelGate(gating)
            }
            if !WakeLevelGate.mayStartTask(switchOn: levelGateOn(), stopMatters: stopNeeded, levelOpen: recogniser.levelOpen) {
                // A quiet room: no task until the level rises. The tap keeps the pre-roll meanwhile.
                waitingForLevel = true
                current = nil
                lastReading = nil
                return
            }
            waitingForLevel = false
        }
        guard let id = recogniser.startTask() else {
            follow(policy.ended(.failure, at: now()))
            return
        }
        current = id
        currentStarted = now()
        lastReading = nil
    }

    private func follow(_ restart: WakeRestart) {
        switch restart {
        case .now: startTask()
        case .after(let delay): restartAt = now() + delay
        case .giveUp: giveUp()
        }
    }

    /// Close the microphone and open it again after the policy's wait. Used for a route change or a stall.
    private func reopen(_ restart: WakeRestart) {
        dropTasks()
        micOpen = false
        feedGating = false
        recogniser.close()
        follow(restart == .now ? .after(0) : restart)
    }

    private func giveUp() {
        let report = failed
        disarm()
        report?()
    }

    private func dropTasks() {
        if let id = current { recogniser.cancelTask(id) }
        for id in finishing.keys { recogniser.cancelTask(id) }
        current = nil
        finishing = [:]
        lastReading = nil
    }

    private func receive(_ event: WakeRecognitionEvent) {
        guard armed else { return }
        switch event {
        case .result(let id, let text, let final, let confidence):
            guard id == current || finishing[id] != nil else { return }
            if id == current { lastReading = now() }
            heard?(WakeHeard(text: text, final: final, confidence: confidence, at: now()))
            // The reading may have disarmed or recycled the armer.
            guard armed, final else { return }
            taskOver(id, .utterance)
        case .ended(let id, let domain, let code):
            let end = WakeTaskEnd.classify(final: false, errorDomain: domain, errorCode: code, age: now() - currentStarted)
            taskOver(id, end)
        case .routeChanged:
            reopen(policy.routeChanged(at: now()))
        case .levelRose:
            syncGate()
        }
    }

    private func taskOver(_ id: Int, _ end: WakeTaskEnd) {
        if finishing[id] != nil {
            finishing[id] = nil
            recogniser.cancelTask(id)
            return
        }
        guard id == current else { return }
        current = nil
        recogniser.cancelTask(id)
        follow(policy.ended(end, at: now()))
    }
}

/// Moves microphone buffers to the current recognition request. Locked, because the tap runs on the audio
/// thread. It holds one request at a time and no copy of any audio.
/// Where the tap's sound goes: a recognition request in the app, a recorder in the check.
protocol WakeAudioSink: AnyObject {
    func append(_ buffer: AVAudioPCMBuffer)
}

extension SFSpeechAudioBufferRecognitionRequest: WakeAudioSink {}

final class WakeFeed: @unchecked Sendable {
    private let lock = NSLock()
    private let clock: @Sendable () -> TimeInterval
    private var request: WakeAudioSink?
    private var lastAudio: TimeInterval?
    /// The experimental level gate (core/WakeLevelGate.swift). Off unless the armer turns it on, and with it off
    /// `append` and `target` do exactly what they always did.
    private var gating = false
    private var gate = WakeLevelGate()
    /// While gated and no task is open: the last stretch of sound, replaced all the time, handed to the next task.
    private var preRoll = WakePreRoll<AVAudioPCMBuffer>(keep: WakeLevelGate().preRoll)
    /// From an onset (or a gate that starts open) until a task takes the sound: the pre-roll is not trimmed then,
    /// up to its cap, so a slow main thread never costs the start of the word.
    private var holdingForTask = false
    /// When the gate last measured a buffer, so a rebuilt gate carries only a fresh background.
    private var gatedAt: TimeInterval?
    private var rose: (@Sendable () -> Void)?

    init(clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    func target(_ next: WakeAudioSink?) {
        lock.lock()
        request = next
        if let next, gating {
            for held in preRoll.drain() { next.append(held) }
            holdingForTask = false
        }
        lock.unlock()
    }

    /// Turns the level gate on or off. A change drops the pre-roll. The new gate starts from the background the
    /// last one measured, or `seed` (carried over from an earlier feed), so speech under way is not taken as the
    /// room's background; with neither it starts open for a short grace.
    func setGating(_ on: Bool, seed: Double? = nil) {
        lock.lock()
        if gating != on {
            gating = on
            let own = WakeLevelGate.seed(ambient: gate.hasReading ? gate.ambient : nil, measuredAt: gatedAt, now: clock())
            gate = WakeLevelGate(seed: own ?? seed)
            preRoll.clear()
            holdingForTask = false
        }
        lock.unlock()
    }

    /// The background level the gate has measured and when, to carry into the next feed. Nil before any reading.
    var ambient: (level: Double, at: TimeInterval)? {
        lock.lock()
        defer { lock.unlock() }
        guard gate.hasReading, let gatedAt else { return nil }
        return (gate.ambient, gatedAt)
    }

    /// The sound held for the next task, in seconds. For the check.
    var heldSeconds: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return preRoll.seconds
    }

    /// Called on the audio thread at an onset while no task is open.
    func onRise(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        rose = handler
        lock.unlock()
    }

    var levelOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !gating || gate.open
    }

    func isTarget(_ candidate: WakeAudioSink) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return request === candidate
    }

    var secondsSinceAudio: TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return lastAudio.map { clock() - $0 }
    }

    func started() {
        lock.lock()
        lastAudio = clock()
        lock.unlock()
    }

    /// `owned` is true when the buffer is already a copy nobody else reuses, so the pre-roll can keep it as is.
    func append(_ buffer: AVAudioPCMBuffer, owned: Bool = false) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }
        lock.lock()
        let time = clock()
        lastAudio = time
        guard gating else {
            request?.append(buffer)
            lock.unlock()
            return
        }
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        let event = gate.sample(level: Self.level(buffer), duration: seconds, at: time)
        gatedAt = time
        var notify = false
        if let request {
            request.append(buffer)
        } else {
            if gate.open { holdingForTask = true }
            if let held = owned ? buffer : Self.copy(buffer) {
                preRoll.append(held, seconds: seconds, hold: holdingForTask)
            }
            if event == .closed && holdingForTask {
                // The gate closed and no task took the sound (a restart backing off, a task that failed to start):
                // nothing more is held for it, and only the normal pre-roll stays.
                holdingForTask = false
                preRoll.trim()
            }
            notify = event == .opened
        }
        let handler = rose
        lock.unlock()
        if notify { handler?() }
    }

    /// The buffer's level in decibels. A format without float samples reads as loud, so the gate stays open and
    /// nothing is missed.
    static func level(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength) * (buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1)
        let samples = data[0]
        var sum: Float = 0
        for index in 0..<count { sum += samples[index] * samples[index] }
        return WakeLevelGate.decibels(rms: Double((sum / Float(count)).squareRoot()))
    }

    /// A copy the pre-roll can hold: the tap may reuse its buffer once the block returns.
    static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let source = buffer.floatChannelData,
              let out = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let target = out.floatChannelData else { return nil }
        out.frameLength = buffer.frameLength
        let frames = Int(buffer.frameLength)
        let channels = Int(buffer.format.channelCount)
        let bytes = MemoryLayout<Float>.size
        if buffer.format.isInterleaved {
            memcpy(target[0], source[0], frames * channels * bytes)
        } else {
            for channel in 0..<channels { memcpy(target[channel], source[channel], frames * bytes) }
        }
        return out
    }

    func install(on input: AVAudioInputNode) throws {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            try input.installAudioTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in
                append(AVAudioPCMBuffer(copying: audio), owned: true)
            }
        } else {
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in append(audio) }
        }
        #else
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in append(audio) }
        #endif
    }

    /// Recognition callbacks arrive on the recogniser's queue. Hop to the main actor and pass on only what the
    /// armer needs. Nonisolated so the closure carries no actor isolation onto that queue.
    nonisolated static func handler(task: Int, deliver: @escaping @MainActor @Sendable (WakeRecognitionEvent) -> Void)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        return { result, error in
            var events: [WakeRecognitionEvent] = []
            if let result {
                let segments = result.bestTranscription.segments
                let total = segments.reduce(Float(0)) { $0 + $1.confidence }
                let confidence = segments.isEmpty ? nil : Double(total / Float(segments.count))
                events.append(.result(task: task, text: result.bestTranscription.formattedString,
                                      final: result.isFinal, confidence: confidence))
            }
            if let error {
                let code = (error as NSError).code
                events.append(.ended(task: task, errorDomain: (error as NSError).domain, errorCode: code))
            }
            guard !events.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    for event in events { deliver(event) }
                }
            }
        }
    }
}

/// The real audio and speech side. Its own `AVAudioEngine`, its own tap and its own
/// `SFSpeechAudioBufferRecognitionRequest` with `requiresOnDeviceRecognition`. Nothing it hears can reach
/// command handling: the only way out is `WakeRecognitionEvent` to the armer, which passes text only to the gate.
/// Nothing is made until `open`, so creating one costs nothing and opens nothing.
@MainActor final class SpeechWakeRecogniser: WakeRecognising {
    /// Audio engines this type has made, ever. `tools/WakeListenerCheck.swift` reads it to show that with the
    /// key off no audio object is made.
    static private(set) var enginesMade = 0
    static let locales = ["en-AU", "en-US"]
    /// Deliberately empty: see `startTask`.
    static let contextualStrings: [String] = []
    static let unavailable = "Not listening. On-device English speech recognition is not available on this Mac, and Proxa never sends audio off it."

    private static var cachedLocale: (checked: TimeInterval, available: Bool)?

    private var engine: AVAudioEngine?
    private var feed: WakeFeed?
    private var speech: SFSpeechRecognizer?
    private var tasks: [Int: (request: SFSpeechAudioBufferRecognitionRequest, task: SFSpeechRecognitionTask)] = [:]
    private var nextID = 0
    private var observer: NSObjectProtocol?
    private var events: (@MainActor (WakeRecognitionEvent) -> Void)?

    /// The on-device recogniser to use, or nil. Never a server recogniser.
    static func onDeviceRecogniser() -> SFSpeechRecognizer? {
        locales.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
            .first { $0.supportsOnDeviceRecognition && $0.isAvailable }
    }

    /// Whether on-device recognition is available, checked at most every 30 seconds. Never asks for access.
    static var onDeviceAvailable: Bool {
        let time = ProcessInfo.processInfo.systemUptime
        if let cached = cachedLocale, time - cached.checked < 30 { return cached.available }
        let available = onDeviceRecogniser() != nil
        cachedLocale = (time, available)
        return available
    }

    var secondsSinceAudio: TimeInterval? { engine == nil ? nil : feed?.secondsSinceAudio }

    /// The background the last feed measured, carried into the next one (a reopen after a route change or a
    /// restart), so a rebuilt gate does not take speech under way as the room's background.
    private var lastAmbient: (level: Double, at: TimeInterval)?

    func setLevelGate(_ on: Bool) {
        let seed = WakeLevelGate.seed(ambient: lastAmbient?.level, measuredAt: lastAmbient?.at,
                                      now: ProcessInfo.processInfo.systemUptime)
        feed?.setGating(on, seed: seed)
    }
    var levelOpen: Bool { feed?.levelOpen ?? true }

    func open(_ events: @escaping @MainActor (WakeRecognitionEvent) -> Void) -> String? {
        guard engine == nil else { return nil }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return "Needs microphone access, which Proxa never asks for from here. Allow it in System Settings."
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return "Needs speech recognition access, which Proxa never asks for from here. Allow it in System Settings."
        }
        guard let speech = Self.onDeviceRecogniser() else { return Self.unavailable }
        let engine = AVAudioEngine()
        Self.enginesMade += 1
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return "Not listening. No microphone input was found." }
        let feed = WakeFeed()
        // Only ever called with the experimental level gate on: an onset while no task is open.
        feed.onRise { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.events?(.levelRose) } }
        }
        do {
            try feed.install(on: input)
        } catch {
            return "Not listening. The microphone could not be opened."
        }
        self.events = events
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.events?(.routeChanged) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            self.events = nil
            return "Not listening. The microphone could not be opened."
        }
        feed.started()
        self.engine = engine
        self.feed = feed
        self.speech = speech
        return nil
    }

    func startTask() -> Int? {
        guard engine != nil, let speech, let feed, speech.isAvailable, speech.supportsOnDeviceRecognition else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // On this Mac only. If on-device recognition is not possible the task fails: it never falls back.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        // No contextual strings. A hint for "Proxa" would push ordinary speech towards the name, and this
        // recogniser hears everyone in the room all day, so it would raise false wakes. Missed wakes are measured
        // live instead (docs/ManualTests.md, "Wake armer, hands-on").
        request.contextualStrings = Self.contextualStrings
        nextID += 1
        let id = nextID
        let deliver: @MainActor @Sendable (WakeRecognitionEvent) -> Void = { [weak self] event in self?.events?(event) }
        let task = speech.recognitionTask(with: request, resultHandler: WakeFeed.handler(task: id, deliver: deliver))
        tasks[id] = (request, task)
        feed.target(request)
        return id
    }

    func finishTask(_ id: Int) {
        guard let entry = tasks[id] else { return }
        if feed?.isTarget(entry.request) == true { feed?.target(nil) }
        entry.request.endAudio()
    }

    func cancelTask(_ id: Int) {
        guard let entry = tasks.removeValue(forKey: id) else { return }
        if feed?.isTarget(entry.request) == true { feed?.target(nil) }
        entry.task.cancel()
    }

    func close() {
        if let measured = feed?.ambient { lastAmbient = measured }
        feed?.target(nil)
        for entry in tasks.values { entry.task.cancel() }
        tasks = [:]
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine = nil
        feed = nil
        speech = nil
        events = nil
    }
}
