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
    /// Stop trying and show that Proxa is not listening. `WakeRecovery` decides when the owner tries again.
    case giveUp
}

/// When to start the next recognition task after one ends or the audio route changes. Capped backoff, and a
/// visible give-up after repeated failure instead of spinning.
///
/// Failures are counted only while they come close together. Any utterance, no-speech or duration-limit end
/// shows the recogniser working and clears the count, and so does a stretch of `quietReset` with no failure.
/// Recognition tasks are recycled every few seconds, so the length of one task says nothing about health: the
/// count is measured from the last failure instead.
struct WakeRestartPolicy {
    struct Settings: Equatable {
        var firstDelay: TimeInterval = 0.5
        var maximumDelay: TimeInterval = 8
        /// Failures close together before giving up.
        var maximumFailures = 5
        /// This long with no failure clears the count.
        var quietReset: TimeInterval = 60
        /// More restarts than this inside `burstWindow`, for any reason, count as a failure.
        var burstLimit = 15
        var burstWindow: TimeInterval = 10
        /// Wait after an audio route or configuration change before opening the microphone again.
        var routeSettle: TimeInterval = 0.5
    }

    let settings: Settings
    private(set) var failures = 0
    private(set) var gaveUp = false
    private var lastFailureAt: TimeInterval?
    private var recent: [TimeInterval] = []

    init(settings: Settings = Settings()) { self.settings = settings }

    /// The delay before the given failure's retry: doubling from `firstDelay`, never above `maximumDelay`.
    func delay(afterFailure count: Int) -> TimeInterval {
        let steps = Double(min(max(count, 1) - 1, 30))
        return min(settings.firstDelay * pow(2, steps), settings.maximumDelay)
    }

    mutating func ended(_ end: WakeTaskEnd, at time: TimeInterval) -> WakeRestart {
        if gaveUp { return .giveUp }
        forgive(at: time)
        let burst = note(time)
        if end == .failure || burst { return fail(at: time) }
        // The recogniser delivered an ordinary end: it is working.
        failures = 0
        return .now
    }

    /// The audio route or the engine's configuration changed. The microphone is closed and opened again after
    /// a short settle. Each change counts like a failure, and the count clears after `quietReset`, so one
    /// plugged-in headset an hour costs nothing and a route that keeps flapping gives up.
    mutating func routeChanged(at time: TimeInterval) -> WakeRestart {
        if gaveUp { return .giveUp }
        forgive(at: time)
        _ = note(time)
        let restart = fail(at: time)
        guard case .after(let delay) = restart else { return restart }
        return .after(max(delay, settings.routeSettle))
    }

    private mutating func forgive(at time: TimeInterval) {
        if let last = lastFailureAt, time - last >= settings.quietReset { failures = 0 }
    }

    private mutating func note(_ time: TimeInterval) -> Bool {
        recent = recent.filter { time - $0 < settings.burstWindow && time >= $0 }
        recent.append(time)
        return recent.count > settings.burstLimit
    }

    private mutating func fail(at time: TimeInterval) -> WakeRestart {
        failures += 1
        lastFailureAt = time
        if failures >= settings.maximumFailures {
            gaveUp = true
            return .giveUp
        }
        return .after(delay(afterFailure: failures))
    }
}

/// What happens after the armer gave up. It never spins: one timed retry after `retryAfter`, then one retry
/// each time eligibility changes (the screen unlocks, a capture ends, a blocker clears). Turning the switch off
/// and on clears everything.
struct WakeRecovery: Equatable {
    static let retryAfter: TimeInterval = 300
    /// Armed this long before a give-up earns a fresh timed retry.
    static let healthyArming: TimeInterval = 600

    private(set) var gaveUpAt: TimeInterval?
    private(set) var timedRetryUsed = false

    var waiting: Bool { gaveUpAt != nil }

    /// The armer gave up. `armedAt` is when it last started listening.
    mutating func gaveUp(at time: TimeInterval, armedAt: TimeInterval?) {
        if let armedAt, time - armedAt >= Self.healthyArming { timedRetryUsed = false }
        gaveUpAt = time
    }

    /// True once, `retryAfter` after the first give-up.
    mutating func timedRetry(now: TimeInterval) -> Bool {
        guard let at = gaveUpAt, !timedRetryUsed, now - at >= Self.retryAfter else { return false }
        timedRetryUsed = true
        gaveUpAt = nil
        return true
    }

    /// Eligibility changed from blocked to allowed. True when that should try again.
    mutating func eligibilityChanged() -> Bool {
        guard gaveUpAt != nil else { return false }
        gaveUpAt = nil
        return true
    }

    mutating func reset() { self = WakeRecovery() }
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
/// The words said in the same breath as the name are not carried over (the armer passes on no text), so the
/// capture must never open mid-sentence. Every wake waits, with the armer still holding the microphone, until
/// no reading has arrived for `settleQuiet`. Only then is the armer released and the capture started. If the
/// person is still talking `settleCap` after the wake, the wake is dropped silently and the armer goes on
/// listening: no capture ever opens on a timer alone.
struct WakeHandoff {
    enum Phase: Equatable {
        /// No hand-off. The armer may hold the microphone.
        case idle
        /// Woken. The armer still holds the microphone and waits for real quiet.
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
        /// Quiet after the last reading needed before the capture may open.
        var settleQuiet: TimeInterval = 0.6
        /// Still talking this long after the wake: the wake is dropped.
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

    /// The gate woke. Never hands over at once: the buffer is dropped and the armer waits for quiet.
    mutating func woke(_ heard: WakeHeard) -> [Effect] {
        guard phase == .idle else { return [] }
        phase = .settling
        since = heard.at
        lastHeard = heard.at
        return [.recycle]
    }

    /// Any reading while settling shows the person is still talking.
    mutating func heard(at time: TimeInterval) {
        if phase == .settling { lastHeard = max(lastHeard, time) }
    }

    /// `captureOpen` is true while any capture or card holds the microphone or the person's attention.
    mutating func tick(now: TimeInterval, captureOpen: Bool) -> [Effect] {
        switch phase {
        case .idle:
            return []
        case .settling:
            // Talking past the cap: drop the wake, keep listening. Never hand over on the cap.
            if lastHeard - since >= settings.settleCap { phase = .idle; return [.recycle] }
            if now - lastHeard >= settings.settleQuiet { return handOver(at: now) }
            // A clock that jumped far ahead with no reading still means quiet, which the check above covers.
        case .handingOver:
            if captureOpen { phase = .capturing } else if now - since >= settings.startTimeout || now < since { phase = .idle }
        case .capturing:
            if !captureOpen { phase = .closing; since = now }
        case .closing:
            if captureOpen { phase = .capturing } else if now - since >= settings.closeSettle || now < since { phase = .idle }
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

    /// The capture was about to be started but a blocker had arrived. Nothing was started, so nothing is
    /// waited for.
    mutating func abandon() {
        if phase == .handingOver || phase == .settling { phase = .idle }
    }

    private mutating func handOver(at time: TimeInterval) -> [Effect] {
        phase = .handingOver
        since = time
        return [.disarm, .startCapture]
    }
}
