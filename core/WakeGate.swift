import Foundation

/// One reading from the speech recogniser: a partial or a final text, when it arrived and how sure it was.
/// The text is judged and dropped. Nothing here stores it.
struct WakeHeard: Equatable {
    var text: String
    var final: Bool
    /// 0 to 1, or nil or 0 when the recogniser gave none (partial results usually carry none).
    var confidence: Double?
    var at: TimeInterval
}

/// What the gate needs to know about the app right now.
struct WakeContext: Equatable {
    /// Presence, including the reasons that hold Proxa asleep (lock, secure input, microphone taken).
    var machine: PresenceMachine
    /// Work is running that Stop would cancel (Proxa is thinking, acting or waiting for the person).
    var busy: Bool
    /// "Proxa sleep" and "Proxa wake up" are live only when the sleep and wake by voice switch is on.
    var sleepPhrasesLive: Bool

    init(machine: PresenceMachine = PresenceMachine(state: .ready), busy: Bool = false, sleepPhrasesLive: Bool = false) {
        self.machine = machine
        self.busy = busy
        self.sleepPhrasesLive = sleepPhrasesLive
    }
}

enum WakeIgnore: Equatable {
    case empty, notAddressed, ownSpeech, asleep, notReady, lowConfidence, waitingForStable
    case alreadyActed, refractory, nothingToStop
    case autoAsleep(SleepReason)
}

enum WakeDecision: Equatable {
    case ignore(WakeIgnore)
    /// Start listening, exactly as a manual start does.
    case wake
    /// "Proxa wake up" while the person had put Proxa to sleep. Feed `.wakePhrase` to presence.
    case wakeUp
    /// "Proxa sleep" while awake. Feed `.sleepPhrase` to presence.
    case sleep
    /// Stop, which passes in every state.
    case stop
}

/// Decides, from a stream of recogniser readings, whether Proxa was woken. Pure: no timers, audio or windows.
///
/// A reading must be one utterance. The owner restarts recognition at every final or pause, so the first word
/// of the text is the first word the person said. Rules:
/// - Only the exact wake name as the first word wakes (the rule `AgentPlan.startsGoal` uses for goals). The
///   looser aliases `Drive` tolerates once Drive is already open ("Proxy", "Proxes") never start a listener
///   that runs all day, and neither does the name in the middle of a sentence.
/// - A partial wakes only after the same first word has been seen twice running, or on the final, so a
///   revised guess cannot wake on its own. One utterance acts once however many partials it produces.
/// - Anything heard while Proxa is speaking, and for a short tail afterwards, is its own voice and never wakes.
/// - Asleep by the person's choice, only "Proxa wake up" and Stop get through. Asleep for a reason (lock,
///   secure input, another app on the microphone), nothing does except Stop.
/// - Stop passes in every state, but only when there is something to stop or Proxa is speaking or asleep, so
///   a podcast saying "stop" cannot raise a spurious Stop while idle.
struct WakeGate {
    struct Settings: Equatable {
        /// How long after Proxa's own speech ends its echo is still ignored.
        var echoTail: TimeInterval = 1.0
        /// Quiet longer than this makes the next reading a new utterance even without a final.
        var utteranceGap: TimeInterval = 1.5
        /// After an action no wake is accepted for this long.
        var refractory: TimeInterval = 3.0
        /// A known confidence below this rejects the reading. Unknown confidence is not penalised.
        var minimumConfidence: Double = 0.35
        /// Consecutive partials with the same first word needed before acting without a final.
        var stablePartials = 2
    }

    let settings: Settings
    private var speaking = false
    private var speechEndedAt: TimeInterval?
    private var lastHeardAt: TimeInterval?
    private var utteranceEnded = true
    private var stable = 0
    private var acted = false
    private var lastActionAt: TimeInterval?

    init(settings: Settings = Settings()) { self.settings = settings }

    /// Proxa started or stopped speaking (read aloud or a lesson voice). Everything heard inside this window
    /// is its own voice.
    mutating func proxaSpeech(_ on: Bool, at time: TimeInterval) {
        if on { speaking = true; speechEndedAt = nil } else if speaking { speaking = false; speechEndedAt = time }
    }

    /// The microphone was released. Forget the utterance in progress, and keep what is not about one utterance:
    /// whether Proxa is speaking, when it stopped (the echo tail) and the time of the last action (refractory).
    mutating func newUtterance() {
        lastHeardAt = nil
        utteranceEnded = true
        stable = 0
        acted = false
    }

    /// Whether a heard Stop would pass now: the same rule `consider` applies (Proxa speaking or inside the echo
    /// tail after it, work to stop, or asleep). The experimental level gate never holds the recogniser back then.
    func stopCanAct(at time: TimeInterval, busy: Bool, asleep: Bool) -> Bool {
        inEchoWindow(time) || busy || asleep
    }

    private func inEchoWindow(_ time: TimeInterval) -> Bool {
        if speaking { return true }
        guard let ended = speechEndedAt else { return false }
        return time - ended < settings.echoTail
    }

    /// True when the words after the name are empty or only the start of "sleep", "go to sleep", "wake" or "wake up".
    private static func couldBecomeSleepPhrase(_ text: String) -> Bool {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).dropFirst()
        if words.isEmpty { return true }
        return [["sleep"], ["go", "to", "sleep"], ["wake", "up"]].contains { Array($0.prefix(words.count)) == Array(words) }
    }

    mutating func consider(_ heard: WakeHeard, _ context: WakeContext) -> WakeDecision {
        // New utterance: the last one ended with a final, or there has been a pause since.
        if utteranceEnded || lastHeardAt.map({ heard.at - $0 > settings.utteranceGap }) == true {
            stable = 0
            acted = false
        }
        utteranceEnded = heard.final
        lastHeardAt = heard.at

        let text = heard.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf16.count <= 400 else { return .ignore(.empty) }

        // Stop first, in every state. It is never held back by the echo guard or the gate's own debounce.
        if VoiceSession.interrupts(text, driveInput: true) {
            let asleep = context.machine.state == .asleep
            guard inEchoWindow(heard.at) || context.busy || asleep else { return .ignore(.nothingToStop) }
            guard !acted else { return .ignore(.alreadyActed) }
            acted = true
            return .stop
        }

        if inEchoWindow(heard.at) { return .ignore(.ownSpeech) }
        if let value = heard.confidence, value > 0, value < settings.minimumConfidence { return .ignore(.lowConfidence) }

        let machine = context.machine
        let phrase = PresencePhrase.recognise(text)
        let wanted: WakeDecision
        if machine.personAsleep {
            guard context.sleepPhrasesLive, phrase == .wake else { return .ignore(.asleep) }
            wanted = .wakeUp
        } else if let reason = SleepReason.allCases.first(where: machine.reasons.contains) {
            return .ignore(.autoAsleep(reason))
        } else if machine.state == .asleep {
            return .ignore(.asleep)
        } else {
            guard AgentPlan.startsGoal(text) else { return .ignore(.notAddressed) }
            guard machine.state == .ready else { return .ignore(.notReady) }
            wanted = context.sleepPhrasesLive && phrase == .sleep ? .sleep : .wake
        }

        if acted { return .ignore(.alreadyActed) }
        if let last = lastActionAt, heard.at - last < settings.refractory { return .ignore(.refractory) }
        // Sleep and wake up are whole-utterance phrases, so only a final can carry them. A partial such as
        // "Proxa wake" is just the start of a longer sentence.
        if wanted != .wake && !heard.final { return .ignore(.waitingForStable) }
        // While those phrases are live, a partial that could still grow into one waits for the final.
        if wanted == .wake && !heard.final && context.sleepPhrasesLive && Self.couldBecomeSleepPhrase(text) {
            return .ignore(.waitingForStable)
        }
        stable += 1
        guard heard.final || stable >= settings.stablePartials else { return .ignore(.waitingForStable) }
        acted = true
        lastActionAt = heard.at
        return wanted
    }
}

/// Whether the background listener may hold the microphone open at all. Pure, so every combination is tested.
struct WakeEligibility: Equatable {
    var keyOn: Bool
    var microphoneGranted: Bool
    var speechGranted: Bool
    var onDeviceAvailable: Bool
    var screenLocked: Bool
    var secureInput: Bool
    var meetingLive: Bool
    /// Something else already holds the microphone (a Drive turn, a dictation or a lesson capture).
    var microphoneInUse: Bool
    /// The Mac is going to sleep or has just woken.
    var systemSleeping: Bool
    /// Low Power Mode is on. Always listen stays off until it ends, then comes back by itself.
    var lowPowerMode = false

    /// nil when listening is allowed, otherwise the plain reason Settings shows.
    var blockedReason: String? {
        if !keyOn { return "Off. Turn on “Always listen for Proxa” to use it." }
        if !microphoneGranted { return "Needs microphone access, which Proxa never asks for from here. Allow it in System Settings." }
        if !speechGranted { return "Needs speech recognition access, which Proxa never asks for from here. Allow it in System Settings." }
        if !onDeviceAvailable { return "Needs the on-device English speech model. Nothing is sent off this Mac." }
        if systemSleeping { return "Paused while the Mac sleeps." }
        if lowPowerMode { return WakeListenerNotice.lowPower }
        if screenLocked { return "Paused while the screen is locked." }
        if secureInput { return "Paused while a password field has the keyboard." }
        if meetingLive { return "Paused during a live meeting." }
        if microphoneInUse { return "Paused while Proxa is already listening for something else." }
        return nil
    }

    var allowed: Bool { blockedReason == nil }
}
