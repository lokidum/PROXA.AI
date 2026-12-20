import Foundation

/// Why Proxa put itself to sleep without being told to.
enum SleepReason: String, CaseIterable, Hashable {
    case screenLocked, secureInput, microphoneTaken

    /// Short wording for the menu bar tooltip and the bubble.
    var word: String {
        switch self {
        case .screenLocked: "Asleep while the screen is locked"
        case .secureInput: "Asleep while a password field has the keyboard"
        case .microphoneTaken: "Asleep while another app uses the microphone"
        }
    }
}

/// The seven things Proxa can be doing. Pure data: no timers, no audio, no windows.
/// Stop is live in every state. That is a property of the type, not a setting.
enum PresenceState: String, CaseIterable {
    case asleep, ready, listening, thinking, acting, waitingForYou, stopped

    var word: String {
        switch self {
        case .asleep: "Asleep"
        case .ready: "Ready"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .acting: "Acting"
        case .waitingForYou: "Waiting for you"
        case .stopped: "Stopped"
        }
    }

    var symbol: String {
        switch self {
        case .asleep: "moon.zzz"
        case .ready: "waveform"
        case .listening: "mic.fill"
        case .thinking: "ellipsis.circle"
        case .acting: "cursorarrow.motionlines"
        case .waitingForYou: "hand.raised"
        case .stopped: "stop.circle"
        }
    }

    /// Always true. No state, event or sleep reason can switch the Stop controls off.
    var stopLive: Bool { true }

    /// While asleep the microphone may only be used to listen for the wake phrase, and only when the
    /// person asked for that. No other speech is acted on.
    var wakePhraseOnly: Bool { self == .asleep }

    /// Work in flight that Stop must cancel.
    var hasWorkToCancel: Bool { self == .thinking || self == .acting || self == .waitingForYou }
}

/// The two spoken phrases that change presence. Whole utterance only, so a sentence that merely
/// mentions sleeping is never a command.
enum PresencePhrase: Equatable {
    case sleep, wake

    static func recognise(_ spoken: String) -> PresencePhrase? {
        let folded = spoken.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                    locale: Locale(identifier: "en_AU"))
        let words = folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard words.first == "proxa" else { return nil }
        switch words.dropFirst().joined(separator: " ") {
        case "sleep", "go to sleep": return .sleep
        case "wake up", "wake": return .wake
        default: return nil
        }
    }
}

enum PresenceEvent: Hashable {
    case wakePhrase, sleepPhrase
    case autoSleep(SleepReason), autoClear(SleepReason)
    case beginListening, heardSomething, heardNothing
    case planned, needsPerson, personAnswered, finished
    case stop, stopSettled
}

/// Presence plus the reasons it may be asleep. Value type so tests can walk every transition.
struct PresenceMachine: Equatable {
    private(set) var state: PresenceState
    private(set) var reasons: Set<SleepReason>
    /// The person said "Proxa sleep". Only "Proxa wake up" (or an explicit switch) ends this.
    private(set) var personAsleep: Bool

    init(state: PresenceState = .asleep, reasons: Set<SleepReason> = [], personAsleep: Bool = false) {
        self.state = state
        self.reasons = reasons
        self.personAsleep = personAsleep
    }

    /// Whether Proxa may be awake at all: nothing automatic and nothing the person asked for holds it down.
    var canBeAwake: Bool { reasons.isEmpty && !personAsleep }

    /// The state a settled machine rests in: asleep while anything holds it down, otherwise ready.
    var restingState: PresenceState { canBeAwake ? .ready : .asleep }

    /// What an event did. `cancelWork` is true exactly when this event ended work that was in flight, so the
    /// caller must cancel it now. It is signalled once, on the move into `.stopped`, and never again.
    struct Outcome: Equatable {
        var accepted: Bool
        var state: PresenceState
        var cancelWork: Bool
    }

    /// Applies one event. A refused event changes nothing.
    @discardableResult
    mutating func apply(_ event: PresenceEvent) -> Outcome {
        let before = state
        var accepted = true
        var cancel = false
        switch event {
        case .stop:
            // Stop is accepted everywhere. Asleep there is nothing to cancel, so it stays asleep.
            if state != .asleep {
                cancel = state.hasWorkToCancel
                state = .stopped
            }
        case .autoSleep(let reason):
            reasons.insert(reason)
            if state.hasWorkToCancel {
                // Work is running. Go through stopped so the caller cancels it, then rest asleep.
                cancel = true
                state = .stopped
            } else {
                state = .asleep
            }
        case .autoClear(let reason):
            if reasons.contains(reason) {
                reasons.remove(reason)
                if state == .asleep && canBeAwake { state = .ready }
            } else { accepted = false }
        case .sleepPhrase:
            if personAsleep {
                accepted = false
            } else if state == .asleep {
                // Already asleep for a reason. Remember the request so it stays asleep when the reason clears.
                personAsleep = true
            } else if state == .ready || state == .listening || state == .waitingForYou || state == .stopped {
                // Thinking and acting need a Stop first, so a mis-heard phrase never drops work half done.
                personAsleep = true
                state = .asleep
            } else { accepted = false }
        case .wakePhrase:
            if state == .asleep && personAsleep {
                personAsleep = false
                // A lock, secure input or another app on the microphone still holds it asleep.
                if canBeAwake { state = .ready }
            } else { accepted = false }
        case .stopSettled:
            if state == .stopped { state = restingState } else { accepted = false }
        case .beginListening: accepted = move(from: [.ready], to: .listening)
        case .heardNothing: accepted = move(from: [.listening], to: .ready)
        case .heardSomething: accepted = move(from: [.listening], to: .thinking)
        case .planned: accepted = move(from: [.thinking], to: .acting)
        case .needsPerson: accepted = move(from: [.thinking, .acting], to: .waitingForYou)
        case .personAnswered: accepted = move(from: [.waitingForYou], to: .thinking)
        case .finished: accepted = move(from: [.thinking, .acting], to: .ready)
        }
        return Outcome(accepted: accepted, state: accepted ? state : before, cancelWork: cancel)
    }

    private mutating func move(from allowed: Set<PresenceState>, to next: PresenceState) -> Bool {
        guard allowed.contains(state), canBeAwake else { return false }
        state = next
        return true
    }

    /// Wording for the tooltip: the reason when an automatic one holds Proxa asleep.
    var tooltip: String {
        if state == .asleep, let reason = SleepReason.allCases.first(where: reasons.contains) { return reason.word }
        return state.word
    }
}
