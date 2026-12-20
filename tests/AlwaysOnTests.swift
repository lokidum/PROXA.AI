import Foundation

func checkAlwaysOn() {
    checkPresence()
    checkLoginItemState()
    checkMemoryRecords()
    checkRoutineRecords()
}

// MARK: Presence

private func checkPresence() {
    typealias E = PresenceEvent
    // Rows follow this event order. nil means refused. Fresh machine: no reasons, not asleep by request.
    let plain: [E] = [.wakePhrase, .sleepPhrase, .beginListening, .heardSomething, .heardNothing, .planned,
                      .needsPerson, .personAnswered, .finished, .stop, .stopSettled]
    let n: PresenceState? = nil
    let rows: [(PresenceState, [PresenceState?])] = [
        (.asleep,        [n, n, n, n, n, n, n, n, n, .asleep, n]),
        (.ready,         [n, .asleep, .listening, n, n, n, n, n, n, .stopped, n]),
        (.listening,     [n, .asleep, n, .thinking, .ready, n, n, n, n, .stopped, n]),
        (.thinking,      [n, n, n, n, n, .acting, .waitingForYou, n, .ready, .stopped, n]),
        (.acting,        [n, n, n, n, n, n, .waitingForYou, n, .ready, .stopped, n]),
        (.waitingForYou, [n, .asleep, n, n, n, n, n, .thinking, n, .stopped, n]),
        (.stopped,       [n, .asleep, n, n, n, n, n, n, n, .stopped, .ready])
    ]
    check(rows.map(\.0) == PresenceState.allCases, "table covers every state")
    for (state, expected) in rows {
        check(expected.count == plain.count, "row length for \(state)")
        for (event, result) in zip(plain, expected) {
            var machine = PresenceMachine(state: state)
            let accepted = machine.apply(event)
            check(accepted == (result != nil) && machine.state == (result ?? state), "presence \(state) + \(event)")
        }
        check(state.stopLive, "stop live in \(state)")
        check(!state.word.isEmpty && !state.symbol.isEmpty, "word and symbol for \(state)")
    }
    let events: [E] = plain + [.autoSleep(.screenLocked), .autoClear(.screenLocked)]
    // Stop is accepted from every state, with every kind of hold in place, and never reports not-live.
    for state in PresenceState.allCases {
        for reasons in [Set<SleepReason>(), Set(SleepReason.allCases)] {
            for person in [false, true] {
                var machine = PresenceMachine(state: state, reasons: reasons, personAsleep: person)
                check(machine.apply(.stop), "stop accepted in \(state)")
                check(machine.state.stopLive, "stop live after stop")
                for event in events {
                    var other = machine
                    other.apply(event)
                    check(other.state.stopLive, "no event disables stop: \(event)")
                }
            }
        }
    }
    check(PresenceState.allCases.allSatisfy { $0.stopLive }, "every state keeps Stop live")
    check(Set(PresenceState.allCases.map(\.word)).count == 7 && Set(PresenceState.allCases.map(\.symbol)).count == 7, "distinct words and symbols")
    check(PresenceState.allCases.filter(\.wakePhraseOnly) == [.asleep], "only asleep listens for the wake phrase alone")

    // Stop then settle: back to ready, or asleep when something holds Proxa down.
    var m = PresenceMachine(state: .acting)
    m.apply(.stop); m.apply(.stopSettled)
    check(m.state == .ready, "stop settles to ready")
    m = PresenceMachine(state: .acting)
    m.apply(.stop); m.apply(.autoSleep(.screenLocked)); m.apply(.stopSettled)
    check(m.state == .asleep, "stop while locked stays asleep")

    // Auto sleep from every state, reasons, and resume rules
    for state in PresenceState.allCases {
        for reason in SleepReason.allCases {
            var machine = PresenceMachine(state: state)
            check(machine.apply(.autoSleep(reason)) && machine.state == .asleep && machine.reasons == [reason], "auto sleep \(reason) from \(state)")
            check(!machine.apply(.beginListening) && machine.state == .asleep, "cannot listen while \(reason)")
            check(machine.apply(.autoClear(reason)) && machine.state == .ready, "resume when \(reason) clears")
        }
    }
    m = PresenceMachine(state: .ready)
    m.apply(.autoSleep(.screenLocked)); m.apply(.autoSleep(.secureInput))
    m.apply(.autoClear(.screenLocked))
    check(m.state == .asleep && m.reasons == [.secureInput], "stays asleep until every reason clears")
    check(!m.apply(.autoClear(.screenLocked)), "clearing a reason that is not held is refused")
    check(!m.apply(.wakePhrase) && m.state == .asleep, "wake phrase does nothing when asleep only for a reason")
    m.apply(.autoClear(.secureInput))
    check(m.state == .ready, "resumes after the last reason")
    // Person asleep: automatic clearing never wakes it
    m = PresenceMachine(state: .ready)
    check(m.apply(.sleepPhrase) && m.personAsleep && m.state == .asleep, "sleep phrase")
    m.apply(.autoSleep(.microphoneTaken)); m.apply(.autoClear(.microphoneTaken))
    check(m.state == .asleep && m.personAsleep, "automatic clear does not undo a spoken sleep")
    check(!m.apply(.sleepPhrase), "already asleep by request")
    check(m.apply(.wakePhrase) && m.state == .ready && !m.personAsleep, "wake phrase resumes")
    m = PresenceMachine(state: .ready)
    m.apply(.sleepPhrase); m.apply(.autoSleep(.screenLocked))
    check(m.apply(.wakePhrase) && m.state == .asleep && !m.personAsleep, "wake phrase while locked stays asleep")
    m.apply(.autoClear(.screenLocked))
    check(m.state == .ready, "then resumes once unlocked")
    check(PresenceMachine().state == .asleep && PresenceMachine().restingState == .ready, "default machine starts asleep")
    m = PresenceMachine(state: .thinking)
    check(!m.apply(.sleepPhrase) && m.state == .thinking, "sleep phrase refused mid task, Stop first")
    check(PresenceMachine(state: .asleep, reasons: [.screenLocked]).tooltip == SleepReason.screenLocked.word, "tooltip names the reason")
    check(PresenceMachine(state: .listening).tooltip == "Listening", "tooltip names the state")

    // Phrases
    for p in ["Proxa sleep", "proxa, sleep.", "PROXA go to sleep!", " Proxa  sleep "] { check(PresencePhrase.recognise(p) == .sleep, "sleep: \(p)") }
    for p in ["Proxa wake up", "proxa, wake up.", "Proxa wake"] { check(PresencePhrase.recognise(p) == .wake, "wake: \(p)") }
    for p in ["sleep", "wake up", "Proxa", "Proxa sleep now please", "Proxa, don't sleep", "I need to sleep, Proxa sleep", "Proxa stop",
              "Proxa wake up the dog", "Proxa sleeping", "", "Proxa sleep\nProxa stop"] {
        check(PresencePhrase.recognise(p) == nil || p.contains("\n") && PresencePhrase.recognise(p) == .sleep, "not a presence phrase: \(p)")
    }
    check(Command.parse("Proxa stop") == .stop && PresencePhrase.recognise("Proxa stop") == nil, "stop is never a presence phrase")
}

private func checkLoginItemState() {
    check(LoginItemState.on.switchIsOn && !LoginItemState.off.switchIsOn && !LoginItemState.requiresApproval.switchIsOn, "switch follows the real status")
    check(LoginItemState.requiresApproval.detail.contains("approval in System Settings"), "approval wording")
    check(LoginItemState.notFound.canChange == false && LoginItemState.off.canChange && LoginItemState.requiresApproval.canChange, "can change")
    for state in [LoginItemState.off, .on, .requiresApproval, .notFound] {
        check(!state.detail.isEmpty && !state.detail.contains("\u{2014}") && !state.detail.contains("\u{2013}"), "plain wording")
    }
}

// MARK: Memory records

private func checkMemoryRecords() {
    let nowish = Date(timeIntervalSince1970: 1_800_000_000)
    func routine(_ name: String = "Morning notes") -> Routine {
        Routine.record(name: name, bundle: "com.apple.Notes", host: nil, created: nowish,
                       turns: [(.press, "button:Bold", nil, []), (.press, "button:Italic", nil, [])])!
    }
    var m = MemorySnapshot()
    check(m.isEmpty && m.isValid, "empty snapshot valid")
    check(m.setPreference("speech.rate", "slow") && m.preferences["speech.rate"] == "slow", "preference")
    check(!m.setPreference("Bad Key", "x") && !m.setPreference("", "x") && !m.setPreference(String(repeating: "a", count: 61), "x"), "preference key rules")
    check(!m.setPreference("ok", String(repeating: "a", count: 201)) && !m.setPreference("ok", "a\nb") && !m.setPreference("ok", "a\u{202E}b"), "preference value rules")
    for i in 0..<99 { _ = m.setPreference("k\(i)", "v") }
    check(m.preferences.count == 100 && !m.setPreference("extra", "v") && m.setPreference("k1", "new"), "100 preferences, existing still editable")

    check(m.saveSpelling(heard: "nunik", spelling: "Nunik") && m.vocabulary.count == 1, "spelling")
    check(m.saveSpelling(heard: "NUNIK", spelling: "Nunik Co") && m.vocabulary.count == 1 && m.vocabulary[0].spelling == "Nunik Co", "spelling replaces ignoring case")
    check(!m.saveSpelling(heard: "no\nnewline", spelling: "x") && !m.saveSpelling(heard: "ok", spelling: "") && !m.saveSpelling(heard: "123", spelling: "x"), "spelling rules")

    check(m.saveSnippet(name: "Sign off", text: "Kind regards,\nAlex") && m.snippets.count == 1, "snippet keeps line breaks")
    check(m.saveSnippet(name: "sign  OFF", text: "Cheers") && m.snippets.count == 1 && m.snippets[0].text == "Cheers", "snippet replaces by normalised name")
    check(!m.saveSnippet(name: "", text: "x") && !m.saveSnippet(name: " pad", text: "x") && !m.saveSnippet(name: "ok", text: "") &&
          !m.saveSnippet(name: "ok", text: String(repeating: "a", count: 2001)) && !m.saveSnippet(name: "ok", text: "a\u{202E}b") &&
          !m.saveSnippet(name: "ok", text: "bell\u{7}"), "snippet rules")
    check(m.saveSnippet(name: "Max", text: String(repeating: "a", count: 2000)), "snippet at 2000 bytes")

    check(m.saveCorrection(app: "com.apple.Notes", heard: "cafe", spelling: "Café") && m.corrections.count == 1, "correction")
    check(m.saveCorrection(app: "com.apple.mail", heard: "cafe", spelling: "Cafe") && m.corrections.count == 2, "same words in another app")
    check(!m.saveCorrection(app: "bad app", heard: "cafe", spelling: "x") && !m.saveCorrection(app: "", heard: "cafe", spelling: "x"), "correction app rules")

    check(m.saveRoutine(routine()) && m.routines.count == 1 && m.routines[0].needsReview, "routine saved unreviewed")
    check(m.markReplayed("morning NOTES") && !m.routines[0].needsReview, "replay recorded by normalised name")
    check(!m.markReplayed("missing"), "unknown routine not marked")
    check(m.saveRoutine(routine()) && m.routines[0].needsReview, "replacing a routine resets review")
    check(!m.saveRoutine(Routine(name: "", bundle: nil, host: nil, created: nowish, steps: [])), "invalid routine refused")
    check(m.routineBook.routines.count == 1 && m.routineBook.find("morning notes") != nil, "book view for the executor")
    check(m.isValid, "snapshot stays valid")

    // Encode and decode
    guard let data = MemoryCodec.encode(m) else { check(false, "encode"); return }
    check(MemoryCodec.decode(data) == .memory(m), "round trip")
    check(MemoryCodec.decode(Data()) == .invalid && MemoryCodec.decode(Data("{".utf8)) == .invalid && MemoryCodec.decode(Data("[]".utf8)) == .invalid, "garbage")
    let json = String(decoding: data, as: UTF8.self)
    check(json.hasPrefix("{\"memory\":") && json.contains("\"version\":1"), "versioned envelope")
    let future = Data("{\"version\":2,\"memory\":{\"anything\":true}}".utf8)
    check(MemoryCodec.decode(future) == .newerVersion(2), "newer version recognised, not misread")
    check(MemoryCodec.decode(Data("{\"version\":0,\"memory\":{}}".utf8)) == .invalid, "version zero invalid")
    // An over-limit or invalid record never decodes
    var bad = m
    bad.snippets.append(.init(name: "Bad", text: "a\u{202E}b"))
    check(!bad.isValid && MemoryCodec.encode(bad) == nil, "invalid snapshot refuses to encode")
    let tampered = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"Cheers\"", with: "\"Che\\u202Eers\"")
    check(MemoryCodec.decode(Data(tampered.utf8)) == .invalid, "invalid stored content refused on decode")
    var dup = m
    dup.snippets.append(.init(name: "SIGN OFF", text: "again"))
    check(!dup.isValid, "duplicate snippet names refused")
    var big = MemorySnapshot()
    for i in 0..<100 { _ = big.saveSnippet(name: "Snippet \(i)", text: String(repeating: "x", count: 2000)) }
    check(big.isValid && MemoryCodec.encode(big) != nil, "full snippets fit the size limit")
    check(MemorySnapshot.maxBytes == 1_048_576, "size limit")

    // Only the five kinds of thing are stored
    let mirror = Mirror(reflecting: MemorySnapshot())
    check(mirror.children.compactMap(\.label).sorted() == ["corrections", "preferences", "routines", "snippets", "vocabulary"], "nothing but the five kinds is stored")
    for word in ["draft", "dictation", "transcript", "screen", "audio"] { check(!json.lowercased().contains("\"" + word), "no \(word) field") }

    // Export
    guard let export = MemoryCodec.exportJSON(m) else { check(false, "export"); return }
    let text = String(decoding: export, as: UTF8.self)
    check(text.contains("\n") && text.contains("\"snippets\"") && !text.lowercased().contains("key\" :"), "export is readable JSON")
    check(MemoryCodec.decode(export) == .memory(m), "export imports back")

    // Merge
    var base = MemorySnapshot()
    _ = base.setPreference("a", "1"); _ = base.saveSnippet(name: "Hi", text: "old"); _ = base.saveRoutine(routine("Keep")); _ = base.markReplayed("Keep")
    var other = MemorySnapshot()
    _ = other.setPreference("a", "2"); _ = other.setPreference("b", "3"); _ = other.saveSnippet(name: "hi", text: "new")
    _ = other.saveSnippet(name: "Extra", text: "e"); _ = other.saveRoutine(routine("Keep")); _ = other.saveSpelling(heard: "zed", spelling: "Zed")
    let report = base.merge(other)
    check(base.preferences == ["a": "2", "b": "3"] && base.snippets.count == 2 && base.snippets[0].text == "new", "incoming wins on a clash")
    check(base.routines[0].needsReview, "merged routine returns to review")
    check(report == .init(added: 3, replaced: 3, dropped: 0), "merge report")
    var full = MemorySnapshot()
    for i in 0..<100 { _ = full.saveSnippet(name: "S\(i)", text: "x") }
    var more = MemorySnapshot()
    _ = more.saveSnippet(name: "Overflow", text: "x"); _ = more.saveSnippet(name: "S1", text: "y")
    let overflow = full.merge(more)
    check(overflow == .init(added: 0, replaced: 1, dropped: 1) && full.snippets.count == 100, "merge drops over the limit, never removes")
    check(full.merge(.empty) == .init() && full.snippets.count == 100, "merging nothing changes nothing")

    // Forget everything
    var forgotten = m
    forgotten.forgetEverything()
    check(forgotten == .empty && forgotten.isEmpty && forgotten.isValid, "forget everything empties every kind")
    check(String(decoding: MemoryCodec.encode(forgotten) ?? Data(), as: UTF8.self).contains("\"routines\":[]"), "forgotten snapshot encodes as empty lists")
}

private func checkRoutineRecords() {
    typealias Turn = Routine.Turn
    func turn(_ op: AgentStep.Op, _ target: String? = nil) -> Turn { (op: op, target: target, text: nil, words: []) }
    let bold = "button:Bold", italic = "button:Italic"
    let empty = RoutineBook()
    check(RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, bold), turn(.press, italic)], book: empty), "offer after two stored steps")
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: false, turns: [turn(.press, bold), turn(.press, italic)], book: empty), "no offer after a failure")
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, bold)], book: empty), "no offer for one step")
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, bold), turn(.done), turn(.undo)], book: empty), "dropped steps do not count")
    check(RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, bold), turn(.describeScreen), turn(.press, italic)], book: empty), "dropped steps are skipped, two remain")
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, bold), turn(.press, italic), turn(.quit)], book: empty), "no offer when a step is consequential")
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, "button:Send"), turn(.press, italic)], book: empty), "no offer for a risky control")
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [], book: empty), "no offer for no steps")
    var book = RoutineBook()
    for i in 0..<RoutineBook.maxRoutines {
        _ = book.save(Routine.record(name: "Routine \(i)", bundle: nil, host: nil, turns: [turn(.press, bold)])!)
    }
    check(!RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: [turn(.press, bold), turn(.press, italic)], book: book), "no offer when the book is full")

    let routine = Routine.record(name: "Fresh", bundle: nil, host: nil, turns: [turn(.press, bold), turn(.press, italic)])!
    var stored = StoredRoutine(routine: routine)
    check(stored.needsReview && stored.replays == 0 && stored.isValid, "new record needs review")
    stored.markReplayed()
    check(!stored.needsReview && stored.replays == 1, "reviewed once")
    let again = try? JSONDecoder().decode(StoredRoutine.self, from: JSONEncoder().encode(stored))
    check(again == stored && again?.needsReview == false, "flag survives encode and decode")
    check(!StoredRoutine(routine: routine, replays: -1).isValid, "negative count invalid")
}
