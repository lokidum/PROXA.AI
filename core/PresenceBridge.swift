import Foundation

/// What the app is doing, reduced to the five things presence cares about.
enum PresenceActivity: CaseIterable, Equatable {
    case resting, listening, thinking, acting, waiting

    /// The presence state a machine should settle in for this activity.
    var target: PresenceState {
        switch self {
        case .resting: .ready
        case .listening: .listening
        case .thinking: .thinking
        case .acting: .acting
        case .waiting: .waitingForYou
        }
    }
}

/// The facts the app already has. Nothing here needs a new permission or a new observer.
struct PresenceFacts: Equatable {
    var activity: PresenceActivity = .resting
    var screenLocked = false
    var secureInput = false
}

/// Pure decisions that connect `PresenceMachine` to the app. No timers, windows or audio.
/// Presence only describes and gates. It never cancels work: the existing Stop controls do that.
enum PresenceBridge {
    private static let moves: [PresenceEvent] = [.beginListening, .heardNothing, .heardSomething, .planned,
                                                  .needsPerson, .personAnswered, .finished]

    /// The events that bring `machine` in line with `facts`. The caller applies them in order to the real
    /// machine. Holds (lock, secure input) are level based, so a missed edge is repaired on the next call.
    /// A stopped machine is left alone until `.stopSettled`, and an asleep machine takes no activity.
    static func events(for machine: PresenceMachine, facts: PresenceFacts) -> [PresenceEvent] {
        var copy = machine
        var found: [PresenceEvent] = []
        func send(_ event: PresenceEvent) {
            if copy.apply(event).accepted { found.append(event) }
        }
        let holds: [(SleepReason, Bool)] = [(.screenLocked, facts.screenLocked), (.secureInput, facts.secureInput)]
        for (reason, on) in holds {
            let held = copy.reasons.contains(reason)
            if on && !held { send(.autoSleep(reason)) }
            if !on && held { send(.autoClear(reason)) }
        }
        guard copy.state != .stopped, copy.canBeAwake else { return found }
        for event in path(from: copy, to: facts.activity.target) { send(event) }
        return found
    }

    /// The shortest accepted run of events from the machine's state to the target, at most four long.
    /// Empty when already there or when no run exists.
    static func path(from machine: PresenceMachine, to target: PresenceState) -> [PresenceEvent] {
        if machine.state == target { return [] }
        var frontier: [(machine: PresenceMachine, events: [PresenceEvent])] = [(machine, [])]
        var seen: Set<PresenceState> = [machine.state]
        for _ in 0..<4 {
            var next: [(machine: PresenceMachine, events: [PresenceEvent])] = []
            for entry in frontier {
                for event in moves {
                    var trial = entry.machine
                    let outcome = trial.apply(event)
                    guard outcome.accepted, !seen.contains(trial.state) else { continue }
                    let run = entry.events + [event]
                    if trial.state == target { return run }
                    seen.insert(trial.state)
                    next.append((trial, run))
                }
            }
            frontier = next
        }
        return []
    }
}

/// What Drive does with one heard utterance when the person has asked Proxa to sleep or wake.
/// Stop is never touched here: it is recognised first and passed on as `.proceed`.
enum PresenceVoice {
    enum Decision: Equatable {
        /// Not for presence. Carry on exactly as before.
        case proceed
        /// A sleep or wake phrase. Feed this event to the machine and do nothing else with the speech.
        case consume(PresenceEvent)
        /// The person put Proxa to sleep and this is not the wake phrase or Stop. Act on nothing.
        case swallow
    }

    static func decide(_ spoken: String, machine: PresenceMachine) -> Decision {
        // Stop first, in every state, whatever else the words are.
        if VoiceSession.interrupts(spoken, driveInput: true) { return .proceed }
        switch PresencePhrase.recognise(spoken) {
        case .sleep?: return .consume(.sleepPhrase)
        case .wake?: return .consume(.wakePhrase)
        case nil: return machine.personAsleep ? .swallow : .proceed
        }
    }

    /// The short cue shown when speech was consumed or swallowed.
    static func cue(for machine: PresenceMachine) -> String {
        machine.personAsleep ? "Asleep. Say Proxa wake up" : "Awake"
    }
}
