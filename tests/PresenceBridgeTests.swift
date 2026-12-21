import Foundation

func checkPresenceBridge() {
    checkPresenceActivityTable()
    checkPresenceHolds()
    checkPresenceVoiceTable()
    checkPresencePaths()
}

private func settled(_ machine: PresenceMachine, _ facts: PresenceFacts) -> PresenceMachine {
    var copy = machine
    for event in PresenceBridge.events(for: machine, facts: facts) { copy.apply(event) }
    return copy
}

private func checkPresenceActivityTable() {
    // Every state against every activity, no holds. Stopped and asleep are left alone.
    for state in PresenceState.allCases {
        for activity in PresenceActivity.allCases {
            let machine = PresenceMachine(state: state)
            var facts = PresenceFacts()
            facts.activity = activity
            let events = PresenceBridge.events(for: machine, facts: facts)
            let after = settled(machine, facts)
            if state == .stopped || state == .asleep {
                check(events.isEmpty && after.state == state, "presence \(state) takes no activity \(activity)")
            } else {
                check(after.state == activity.target, "presence \(state) reaches \(activity.target) for \(activity)")
            }
            check(!events.contains(.stop), "the bridge never sends Stop by itself")
        }
    }
    // Already there means no events.
    var listening = PresenceFacts()
    listening.activity = .listening
    check(PresenceBridge.events(for: PresenceMachine(state: .listening), facts: listening).isEmpty, "no events when already there")
}

private func checkPresenceHolds() {
    var locked = PresenceFacts()
    locked.screenLocked = true
    let ready = PresenceMachine(state: .ready)
    check(PresenceBridge.events(for: ready, facts: locked) == [.autoSleep(.screenLocked)], "lock puts a ready machine to sleep")
    let asleep = settled(ready, locked)
    check(asleep.state == .asleep && asleep.tooltip == SleepReason.screenLocked.word, "asleep while locked with its reason")
    // Level based: the same facts again change nothing.
    check(PresenceBridge.events(for: asleep, facts: locked).isEmpty, "a repeated lock changes nothing")
    var unlockedListening = PresenceFacts()
    unlockedListening.activity = .listening
    let back = PresenceBridge.events(for: asleep, facts: unlockedListening)
    check(back == [.autoClear(.screenLocked), .beginListening], "unlock clears the hold and follows the activity")
    check(settled(asleep, unlockedListening).state == .listening, "unlock then listening")

    var secure = PresenceFacts()
    secure.secureInput = true
    secure.activity = .listening
    check(settled(ready, secure).state == .asleep, "secure input holds it asleep and activity is ignored")
    check(settled(ready, secure).tooltip == SleepReason.secureInput.word, "secure input wording")

    // A hold while work is running goes through stopped and is signalled, then waits to settle.
    var acting = PresenceMachine(state: .acting)
    var lock = PresenceFacts()
    lock.screenLocked = true
    for event in PresenceBridge.events(for: acting, facts: lock) {
        let outcome = acting.apply(event)
        check(outcome.cancelWork == (event == .autoSleep(.screenLocked)), "work is signalled once on the hold")
    }
    check(acting.state == .stopped, "a hold during work goes through stopped")
    check(PresenceBridge.events(for: acting, facts: lock).isEmpty, "nothing more until stopped settles")
    acting.apply(.stopSettled)
    check(acting.state == .asleep, "settles asleep while held")

    // The person's own sleep is never cleared by the bridge.
    var person = PresenceMachine(state: .ready)
    person.apply(.sleepPhrase)
    var busy = PresenceFacts()
    busy.activity = .acting
    check(PresenceBridge.events(for: person, facts: busy).isEmpty && person.state == .asleep, "asked to sleep, activity is ignored")
    check(PresenceBridge.events(for: person, facts: PresenceFacts()).isEmpty, "no lock change wakes a person's sleep")
}

private func checkPresenceVoiceTable() {
    typealias D = PresenceVoice.Decision
    let awake = PresenceMachine(state: .ready)
    var sleeper = PresenceMachine(state: .ready)
    sleeper.apply(.sleepPhrase)
    var autoAsleep = PresenceMachine(state: .ready)
    autoAsleep.apply(.autoSleep(.screenLocked))

    var rows: [(String, PresenceMachine, D, String)] = []
    rows.append(("Proxa sleep", awake, .consume(.sleepPhrase), "sleep phrase"))
    rows.append(("Proxa, go to sleep", awake, .consume(.sleepPhrase), "go to sleep"))
    rows.append(("proxa SLEEP.", awake, .consume(.sleepPhrase), "case and punctuation"))
    rows.append(("Proxa wake up", sleeper, .consume(.wakePhrase), "wake phrase"))
    rows.append(("Proxa, wake", sleeper, .consume(.wakePhrase), "short wake"))
    rows.append(("Proxa wake up", awake, .consume(.wakePhrase), "wake while awake is consumed and refused"))
    rows.append(("open Mail", awake, .proceed, "awake speech carries on"))
    rows.append(("I could do with some sleep", awake, .proceed, "a sentence about sleep is not a command"))
    rows.append(("Proxa sleep please", awake, .proceed, "extra words are not the phrase"))
    rows.append(("open Mail", sleeper, .swallow, "asleep swallows plain speech"))
    rows.append(("Proxa, open Mail", sleeper, .swallow, "asleep swallows addressed speech"))
    rows.append(("wake up", sleeper, .swallow, "wake needs the name"))
    rows.append(("Proxa sleep please", sleeper, .swallow, "asleep swallows near misses"))
    rows.append(("Proxa, open Mail", autoAsleep, .proceed, "an automatic hold is display only here"))
    for (spoken, machine, expected, name) in rows {
        check(PresenceVoice.decide(spoken, machine: machine) == expected, "presence voice: " + name)
    }
    // Stop is never consumed or swallowed, in any state, asleep or not.
    let stops = ["Proxa stop", "Proxa, stop", "stop", "Stop.", "Proxa stop listening"]
    for state in PresenceState.allCases {
        for person in [false, true] {
            for reasons in [Set<SleepReason>(), Set<SleepReason>([.screenLocked])] {
                let machine = PresenceMachine(state: state, reasons: reasons, personAsleep: person)
                for phrase in stops {
                    check(PresenceVoice.decide(phrase, machine: machine) == .proceed, "Stop proceeds in \(state)")
                }
            }
        }
    }
    check(PresenceVoice.cue(for: sleeper) == "Asleep. Say Proxa wake up" && PresenceVoice.cue(for: awake) == "Awake", "cue wording")
}

private func checkPresencePaths() {
    let ready = PresenceMachine(state: .ready)
    check(PresenceBridge.path(from: ready, to: .acting) == [.beginListening, .heardSomething, .planned], "ready to acting")
    check(PresenceBridge.path(from: ready, to: .ready).isEmpty, "no path needed")
    var held = PresenceMachine(state: .ready)
    held.apply(.autoSleep(.secureInput))
    check(PresenceBridge.path(from: held, to: .listening).isEmpty, "no path while held asleep")
    // Words and shapes are distinct, so no state relies on colour or on the shape alone.
    check(Set(PresenceState.allCases.map(\.symbol)).count == PresenceState.allCases.count, "every state has its own shape")
    check(Set(PresenceState.allCases.map(\.word)).count == PresenceState.allCases.count, "every state has its own word")
    var text = PresenceState.allCases.map(\.word)
    text.append(PresenceVoice.cue(for: ready))
    text.append(contentsOf: SleepReason.allCases.map(\.word))
    check(!text.contains { $0.contains("\u{2013}") || $0.contains("\u{2014}") }, "no en or em dashes in presence wording")
}
