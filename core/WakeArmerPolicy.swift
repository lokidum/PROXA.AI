import Foundation

// The decisions behind the always-listening wake armer, kept pure so every one is tested without a microphone.
// Nothing here holds text. A reading's words are passed to `WakeGate` by the owner and dropped.

/// How one recognition task ended, from what the recogniser reported.
enum WakeTaskEnd: Equatable {
    /// A final reading arrived or the task ended cleanly: the utterance is over. Not a failure.
    case utterance
    /// The recogniser reported that it heard no speech. Not a failure.
    case noSpeech
    /// The system's limit on the length of one task. Not a failure.
    case durationLimit
    /// Anything else. Counted, and the next start waits longer.
    case failure

    static let assistantDomain = "kAFAssistantErrorDomain"
    /// "No speech detected".
    static let noSpeechCodes: Set<Int> = [1110]
    /// A task this old that ends on an error has reached the system's length limit (about a minute).
    static let durationLimitAge: TimeInterval = 50

    static func classify(final: Bool, errorDomain: String?, errorCode: Int?, age: TimeInterval) -> WakeTaskEnd {
        guard let domain = errorDomain else { return .utterance }
        if domain == assistantDomain, let code = errorCode, noSpeechCodes.contains(code) { return .noSpeech }
        if age >= durationLimitAge { return .durationLimit }
        return final ? .utterance : .failure
    }
}

enum WakeRestart: Equatable {
    case now
    case after(TimeInterval)
    /// Stop trying and show that Proxa is not listening. Only turning the switch off and on tries again.
    case giveUp
}

/// When to start the next recognition task after one ends or the audio route changes. Capped backoff, and a
/// visible give-up after repeated failure instead of spinning.
struct WakeRestartPolicy {
    struct Settings: Equatable {
        var firstDelay: TimeInterval = 0.5
        var maximumDelay: TimeInterval = 8
        /// Failures in a row before giving up.
        var maximumFailures = 5
        /// A task that ran this long clears the failure count.
        var healthyRun: TimeInterval = 20
        /// More restarts than this inside `burstWindow`, for any reason, count as a failure.
        var burstLimit = 15
        var burstWindow: TimeInterval = 10
        /// Wait after an audio route or configuration change before opening the microphone again.
        var routeSettle: TimeInterval = 0.5
    }

    let settings: Settings
    private(set) var failures = 0
    private(set) var gaveUp = false
    private var startedAt: TimeInterval?
    private var recent: [TimeInterval] = []

    init(settings: Settings = Settings()) { self.settings = settings }

    /// The delay before the given failure's retry: doubling from `firstDelay`, never above `maximumDelay`.
    func delay(afterFailure count: Int) -> TimeInterval {
        let steps = Double(max(count, 1) - 1)
        return min(settings.firstDelay * pow(2, steps), settings.maximumDelay)
    }

    mutating func started(at time: TimeInterval) { startedAt = time }

    mutating func ended(_ end: WakeTaskEnd, at time: TimeInterval) -> WakeRestart {
        if gaveUp { return .giveUp }
        if let start = startedAt, time - start >= settings.healthyRun { failures = 0 }
        startedAt = nil
        let burst = note(time)
        if end == .failure || burst { return fail() }
        return .now
    }

    /// The audio route or the engine's configuration changed. The microphone is closed and opened again after
    /// a short settle. Each change counts like a failure until the reopened microphone has run for
    /// `healthyRun`, so one plugged-in headset costs nothing and a route that keeps flapping gives up.
    mutating func routeChanged(at time: TimeInterval) -> WakeRestart {
        if gaveUp { return .giveUp }
        if let start = startedAt, time - start >= settings.healthyRun { failures = 0 }
        startedAt = nil
        _ = note(time)
        let restart = fail()
        guard case .after(let delay) = restart else { return restart }
        return .after(max(delay, settings.routeSettle))
    }

    private mutating func note(_ time: TimeInterval) -> Bool {
        recent = recent.filter { time - $0 < settings.burstWindow }
        recent.append(time)
        return recent.count > settings.burstLimit
    }

    private mutating func fail() -> WakeRestart {
        failures += 1
        if failures >= settings.maximumFailures {
            gaveUp = true
            return .giveUp
        }
        return .after(delay(afterFailure: failures))
    }
}

enum WakeRecycle: Equatable {
    case keep
    /// End the task's audio and let its final reading arrive, then start a fresh task. Used at a pause, so a
    /// name said just before the pause can still be judged on the final.
    case finish
    /// Cancel the task at once. Its audio and text are dropped unread.
    case discard
}

/// The retention rule. A recognition task holds the audio it has been given, so it is thrown away often: on
/// every decision the gate makes, at every pause and on a short rolling window. No reading outlives its task.
enum WakeRetention {
    struct Settings: Equatable {
        /// Quiet after a reading longer than this ends the utterance.
        var quietGap: TimeInterval = 0.8
        /// A task older than this is ended at the next short quiet.
        var window: TimeInterval = 8
        /// A task older than this is discarded whatever is happening.
        var hardWindow: TimeInterval = 12
        /// The short quiet that lets a task past `window` end without cutting a word.
        var windowQuiet: TimeInterval = 0.3
        /// A task asked to finish that has not delivered its final by then is cancelled.
        var finishGrace: TimeInterval = 2
    }

    /// After the gate judged a reading. Anything it acted on (wake, Stop, sleep, wake up) drops the buffer.
    static func after(_ decision: WakeDecision) -> WakeRecycle {
        if case .ignore = decision { return .keep }
        return .discard
    }

    /// On each timer tick. `sinceLastReading` is nil when the task has produced no reading yet.
    static func onTick(taskAge: TimeInterval, sinceLastReading: TimeInterval?, settings: Settings = Settings()) -> WakeRecycle {
        if taskAge >= settings.hardWindow { return .discard }
        guard let quiet = sinceLastReading else {
            // Nothing heard: nothing to judge, so a long task is simply dropped.
            return taskAge >= settings.window ? .discard : .keep
        }
        if quiet >= settings.quietGap { return .finish }
        if taskAge >= settings.window && quiet >= settings.windowQuiet { return .finish }
        return .keep
    }
}

/// The hand-off between the wake armer and the hands-free command capture. Two engines never hold the input
/// together: the armer is released before the capture starts, and the armer may arm again only after the
/// capture has fully closed and settled.
///
/// The words said in the same breath as the name are not carried over (the armer passes on no text). When the
/// waking reading is only the name, or is final, the hand-off is immediate. When more words follow the name in
/// a partial, the armer waits for the person to pause first, so a fragment of that sentence is never the first
/// thing the command capture hears and runs.
struct WakeHandoff {
    enum Phase: Equatable {
        /// No hand-off. The armer may hold the microphone.
        case idle
        /// Woken mid-sentence. The armer still holds the microphone and waits for a pause.
        case settling
        /// The armer was released and the capture was asked to start.
        case handingOver
        /// The capture is open.
        case capturing
        /// The capture closed. Waiting a moment before the armer may take the input again.
        case closing
    }

    enum Effect: Equatable {
        /// Release the armer's microphone completely.
        case disarm
        /// Start the hands-free command capture, exactly as the key does.
        case startCapture
        /// Drop the armer's current recognition task and its buffer.
        case recycle
    }

    struct Settings: Equatable {
        var settleQuiet: TimeInterval = 0.6
        var settleCap: TimeInterval = 2.5
        /// A capture that has not opened by then never will (it was refused). Back to idle.
        var startTimeout: TimeInterval = 3
        var closeSettle: TimeInterval = 0.4
    }

    let settings: Settings
    private(set) var phase = Phase.idle
    private var since: TimeInterval = 0
    private var lastHeard: TimeInterval = 0

    init(settings: Settings = Settings()) { self.settings = settings }

    /// The armer may open the microphone.
    var mayArm: Bool { phase == .idle }

    /// True when the reading holds the wake name and nothing else.
    static func nameOnly(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.count == 1 && words[0] == "proxa"
    }

    mutating func woke(_ heard: WakeHeard) -> [Effect] {
        guard phase == .idle else { return [] }
        if heard.final || Self.nameOnly(heard.text) { return handOver(at: heard.at) }
        phase = .settling
        since = heard.at
        lastHeard = heard.at
        return [.recycle]
    }

    /// Any reading while settling shows the person is still talking.
    mutating func heard(at time: TimeInterval) {
        if phase == .settling { lastHeard = time }
    }

    /// `captureOpen` is true while any capture or card holds the microphone or the person's attention.
    mutating func tick(now: TimeInterval, captureOpen: Bool) -> [Effect] {
        switch phase {
        case .idle:
            return []
        case .settling:
            if now - lastHeard >= settings.settleQuiet || now - since >= settings.settleCap { return handOver(at: now) }
        case .handingOver:
            if captureOpen { phase = .capturing } else if now - since >= settings.startTimeout { phase = .idle }
        case .capturing:
            if !captureOpen { phase = .closing; since = now }
        case .closing:
            if captureOpen { phase = .capturing } else if now - since >= settings.closeSettle { phase = .idle }
        }
        return []
    }

    /// The listener was blocked (key off, lock, meeting) or Stop was heard. A hand-off still waiting for the
    /// person to pause is abandoned, so no capture starts. Once the capture has been asked to start it is the
    /// capture's own, with its own Stop, and the armer still waits for it to close before arming again.
    mutating func cancel() -> [Effect] {
        guard phase == .settling else { return [] }
        phase = .idle
        return [.recycle]
    }

    private mutating func handOver(at time: TimeInterval) -> [Effect] {
        phase = .handingOver
        since = time
        return [.disarm, .startCapture]
    }
}
