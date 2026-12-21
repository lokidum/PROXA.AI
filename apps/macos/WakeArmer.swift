import AVFoundation
import Speech

/// What the recogniser side reports to the armer. A result's text goes straight to the wake gate and is dropped.
enum WakeRecognitionEvent {
    case result(task: Int, text: String, final: Bool, confidence: Double?)
    /// The task ended without a final result, with the error the recogniser gave, if any.
    case ended(task: Int, errorDomain: String?, errorCode: Int?)
    /// The audio route or the engine's configuration changed. The microphone must be opened again.
    case routeChanged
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
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.recogniser = recogniser
        self.retention = retention
        self.now = now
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
final class WakeFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var lastAudio: TimeInterval?

    func target(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = next
        lock.unlock()
    }

    func isTarget(_ candidate: SFSpeechAudioBufferRecognitionRequest) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return request === candidate
    }

    var secondsSinceAudio: TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return lastAudio.map { ProcessInfo.processInfo.systemUptime - $0 }
    }

    func started() {
        lock.lock()
        lastAudio = ProcessInfo.processInfo.systemUptime
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }
        lock.lock()
        lastAudio = ProcessInfo.processInfo.systemUptime
        request?.append(buffer)
        lock.unlock()
    }

    func install(on input: AVAudioInputNode) throws {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            try input.installAudioTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in
                append(AVAudioPCMBuffer(copying: audio))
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
