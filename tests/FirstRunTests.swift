import Foundation

// The first run: its pages, its three ways of working (voice, keyboard, one switch), the rules about
// permissions and timeouts, resuming, the two practices, and proof that practice cannot reach a command.

private func perms(_ mic: Bool = false, _ ax: Bool = false, _ screen: Bool = false) -> PermissionSnapshot {
    PermissionSnapshot(microphone: mic, speech: mic, accessibility: ax, screenRecording: screen)
}

private func countPrompts(_ effects: [FirstRunEffect]) -> Int {
    var count = 0
    for effect in effects {
        if case .openPrompt = effect { count += 1 }
    }
    return count
}

private func countCaptures(_ effects: [FirstRunEffect]) -> Int {
    var count = 0
    for effect in effects {
        if case .openCapture = effect { count += 1 }
    }
    return count
}

private func onlySpeech(_ effects: [FirstRunEffect]) -> Bool {
    for effect in effects {
        if case .speak = effect { continue }
        return false
    }
    return true
}

private func speaksWord(_ effects: [FirstRunEffect], _ word: String) -> Bool {
    for effect in effects {
        if case .speak(let text) = effect, text.contains(word) { return true }
    }
    return false
}

private func plain(_ text: String) -> Bool {
    for bad in ["\u{2014}", "\u{2013}", " - "] where text.contains(bad) { return false }
    return true
}

private func word(_ control: FirstRunControl) -> String? {
    for pair in FirstRunControl.spokenWords where pair.control == control { return pair.words }
    return nil
}

private enum Way { case voice, keyboard, switchScan }

private let allWays: [Way] = [.voice, .keyboard, .switchScan]

/// Does one control the way the person would in each mode. Returns the effects.
@discardableResult
private func act(_ run: inout FirstRun, _ control: FirstRunControl, _ way: Way) -> [FirstRunEffect] {
    switch way {
    case .voice:
        if let spoken = word(control) { return run.hear(spoken) }
        return run.press(control)
    case .keyboard:
        let key = run.actions.first(where: { $0.control == control })
        check(key != nil || control == .stop, "keyboard has a control for \(control.rawValue) on \(run.page.rawValue)")
        return run.press(control)
    case .switchScan:
        let rows = run.actions
        var scan = SwitchScan(rows: rows.count)
        if control == .stop {
            for _ in 0...rows.count where scan.target != .exit { scan.advance() }
            check(scan.target == .exit, "the last scan row is Stop")
            return run.press(.stop)
        }
        guard let index = rows.firstIndex(where: { $0.control == control }) else {
            check(false, "switch has a row for \(control.rawValue) on \(run.page.rawValue)")
            return []
        }
        for _ in 0...rows.count where scan.target != .row(index) { scan.advance() }
        check(scan.target == .row(index), "scan reaches row \(index)")
        return run.press(rows[index].control)
    }
}

private func grantNow(_ run: inout FirstRun, _ snapshot: PermissionSnapshot) {
    _ = run.observe(snapshot)
}

/// Walks every page to the end in one way, granting each permission the way macOS would (the person's own
/// action, seen only as a new reading), and returns the pages it passed through.
private func walk(_ way: Way) -> [FirstRunPage] {
    var run = FirstRun(permissions: perms())
    var seen: [FirstRunPage] = []
    var guardCount = 0
    while !run.finished && guardCount < 80 {
        guardCount += 1
        if seen.last != run.page { seen.append(run.page) }
        switch run.page {
        case .welcome, .brain:
            act(&run, .next, way)
        case .voiceAccess:
            let effects = act(&run, .allow, way)
            check(effects == [.openPrompt(.microphone)], "allow only opens the prompt")
            check(run.page == .voiceAccess && !run.voiceReady, "allow grants nothing")
            grantNow(&run, perms(true))
            check(run.voiceReady && run.page == .voiceAccess, "a reading shows granted but does not move on")
            act(&run, .next, way)
        case .accessibility:
            act(&run, .notNow, way)
            check(run.outcomes[.accessibility] == .declined && !run.permissions.accessibility, "declined stays declined")
        case .screenRecording:
            act(&run, .allow, way)
            check(run.page == .screenRecording, "allow does not move on")
            grantNow(&run, perms(true, false, true))
            act(&run, .next, way)
        case .sayName:
            if way == .voice {
                for _ in 0..<NamePractice.needed {
                    check(run.mainKey() == [.openCapture(.name)], "the main key opens one try")
                    run.hear("Proxa")
                }
                check(run.name.complete, "three tries finish the name practice")
                act(&run, .next, way)
            } else {
                act(&run, .skip, way)
            }
        case .stopPractice:
            for _ in 0..<StopPractice.needed {
                let opened = run.press(.startPractice)
                check(opened.contains(.startStopDemo) && opened.contains(.openCapture(.stop)), "start practice starts the demo")
                if way == .voice { run.hear("Stop") } else { act(&run, .stop, way) }
                _ = run.stopFinished(millis: 90, everythingHalted: true)
            }
            check(run.stop.complete, "two stops finish Stop practice")
            act(&run, .next, way)
        case .alwaysOn:
            act(&run, .no, way)
            act(&run, .no, way)
            check(!run.wakeChosen && !run.loginChosen, "both stay off unless chosen")
            act(&run, .next, way)
        case .done:
            if way == .voice { act(&run, .next, way) } else { act(&run, .finish, way) }
        }
    }
    check(run.exit == .completed, "the run finishes in every way")
    return seen
}

func checkFirstRun() {
    checkFirstRunPages()
    checkFirstRunSpoken()
    checkFirstRunWays()
    checkFirstRunPermissions()
    checkFirstRunTimeouts()
    checkFirstRunResume()
    checkFirstRunNamePractice()
    checkFirstRunStopPractice()
    checkFirstRunNoCommands()
    checkFirstRunContent()
    checkFirstRunInputsSweep()
}

private func checkFirstRunPages() {
    check(FirstRunPage.allCases.count == 9 && FirstRunPage.stepCount == 8, "eight steps and a last page")
    check(FirstRunPage.allCases.first == .welcome && FirstRunPage.allCases.last == .done, "welcome first, done last")
    check(FirstRunPage.accessibility.progress == "Step 3 of 8", "progress is text")
    check(FirstRunPage.done.progress == "All done", "the last page says so")
    for page in FirstRunPage.allCases {
        check(page.progress.hasPrefix("Step") || page == .done, "progress words")
    }
    for page in FirstRunPage.allCases {
        for state in [perms(), perms(true, true, true)] {
            var run = FirstRun(permissions: state, resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
            check(run.page == page, "resume reaches \(page.rawValue)")
            check(!run.spoken.isEmpty && !run.shown.isEmpty && !run.completion.isEmpty, "every page says, shows and completes")
            check(run.accepted.contains(.stop) && run.accepted.contains(.repeatPage), "Stop and repeat on every page")
            let keys = run.actions.map(\.key)
            check(Set(keys).count == keys.count, "keys are unique on \(page.rawValue)")
            check(run.actions.filter(\.primary).count <= 1, "one primary")
            check(!run.actions.contains { $0.key == "Option Escape" && $0.control != .stop }, "Option Escape stays Stop")
            check(run.actions.allSatisfy { !$0.title.isEmpty && !$0.hint.isEmpty }, "every control has a title and a hint")
            check(run.actions.contains { $0.control == .repeatPage }, "repeat is offered everywhere")
            var texts: [String] = [run.spoken, run.completion, FirstRun.timeoutRule, run.status]
            texts.append(contentsOf: run.shown)
            for action in run.actions { texts.append(action.hint) }
            for text in texts {
                let label: String = "plain punctuation: " + text
                check(plain(text), label)
            }
            _ = run.press(.repeatPage)
            check(run.message == run.spoken, "repeat shows what it says")
        }
    }
}

private func checkFirstRunSpoken() {
    for pair in FirstRunControl.spokenWords {
        check(FirstRunControl.spoken(pair.words) == pair.control, "spoken " + pair.words)
        check(FirstRunControl.spoken(pair.words.uppercased() + ".") == pair.control, "case and stop " + pair.words)
        check(FirstRunControl.spoken("Proxa, " + pair.words) == pair.control, "with the name " + pair.words)
    }
    check(FirstRunControl.spokenWords.count == 10, "ten spoken answers")
    check(Set(FirstRunControl.spokenWords.map(\.control)).count == 9, "continue is next")
    for text in ["start practice", "open mail", "allow microphone", "next step", "yes sir", "", "stop it now", "finish", "listen", "check again"] {
        check(FirstRunControl.spoken(text) == nil, "not an answer: " + text)
    }
}

private func checkFirstRunWays() {
    for way in allWays {
        let seen = walk(way)
        check(seen == FirstRunPage.allCases, "every page is reached and completed")
    }
    // Controls exist for every page and state, so none is a dead end for a keyboard or one switch.
    for page in FirstRunPage.allCases {
        for state in [perms(), perms(true, true, true)] {
            let run = FirstRun(permissions: state, resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
            let moves: Set<FirstRunControl> = [.next, .skip, .notNow, .no, .finish, .back]
            check(run.actions.contains { moves.contains($0.control) }, "a way onward or back on \(page.rawValue)")
            var scan = SwitchScan(rows: run.actions.count)
            var reached: [SwitchTarget] = []
            for _ in 0...run.actions.count { reached.append(scan.target); scan.advance() }
            check(reached.last == .exit || reached.contains(.exit), "Stop is in every scan")
            check(reached.filter { $0 != .exit }.count == run.actions.count, "every control is a row")
        }
    }
    // Voice needs a way to open the microphone, and only a visible control or the main key does.
    var run = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(run.actions.contains { $0.control == .listen }, "Answer by voice is offered when voice is ready")
    check(run.press(.listen) == [.openCapture(.answer)], "listen opens one capture")
    check(run.hear("next") == [.speak(run.spoken), .save] || run.page == .alwaysOn, "a spoken next moves on")
    var blind = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(blind.press(.listen).isEmpty && !blind.actions.contains { $0.control == .listen }, "no microphone, no listen control")
}

private func checkFirstRunPermissions() {
    for page in [FirstRunPage.voiceAccess, .accessibility, .screenRecording] {
        let saved = FirstRunSaved(page: page.rawValue, outcomes: [:])
        guard let kind = page.permission else { check(false, "permission page"); continue }
        // Nothing the person can say, press or wait for grants anything or skips as if it were granted.
        for control in FirstRunControl.allCases {
            var run = FirstRun(permissions: perms(), resuming: saved)
            let effects = run.press(control)
            check(run.permissions == perms(), "no input changes the readings: " + control.rawValue)
            check(!run.granted(page), "not granted by " + control.rawValue)
            let prompts: Int = countPrompts(effects)
            check(prompts == 0 || control == .allow, "only allow opens a prompt")
            if control == .next || control == .yes || control == .startPractice || control == .finish || control == .listen {
                check(run.page == page, "does not move on: " + control.rawValue)
            }
        }
        for text in ["yes", "next", "continue", "stop", "repeat", "proxa", "allow microphone please", "sure"] {
            var run = FirstRun(permissions: perms(), resuming: saved)
            let effects = run.hear(text)
            check(!effects.contains(.setWake(true)) && !effects.contains(.setLogin(true)), "no switch from " + text)
            if text != "stop" { check(run.page == page && run.outcomes.isEmpty, "stays put on " + text) }
        }
        var run = FirstRun(permissions: perms(), resuming: saved)
        let first: PermissionKind = kind
        check(run.hear("allow") == [.openPrompt(first)], "allow opens the prompt for \(first.name)")
        check(run.hear("Not now").contains(.save) && run.page != page, "not now goes on")
        check(run.outcomes[page] == .declined, "recorded as declined")
        check(!run.granted(page), "declined is not granted")
        // Granted live: the page shows it, waits, and next moves on as completed.
        var live = FirstRun(permissions: perms(), resuming: saved)
        _ = live.observe(perms(true, true, true))
        check(live.page == page && live.granted(page), "a reading shows granted and waits")
        check(live.hear("next").contains(.save) && live.outcomes[page] == .completed, "next after a grant completes it")
    }
    // Microphone and speech together: a partial grant is not enough.
    var half = FirstRun(permissions: PermissionSnapshot(microphone: true, speech: false, accessibility: false, screenRecording: false),
                        resuming: FirstRunSaved(page: "voiceAccess", outcomes: [:]))
    check(!half.voiceReady && onlySpeech(half.hear("next")), "half a grant is refused")
    check(half.page == .voiceAccess && half.hear("allow") == [.openPrompt(.speech)], "the missing half is asked for")
    // A revoke while on a page shows as not granted, and stops practice.
    var practising = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
    _ = practising.press(.startPractice)
    check(practising.stop.demoRunning, "demo running")
    let lost = practising.observe(perms())
    check(lost.contains(.haltEverything) && !practising.stop.demoRunning && practising.capture == nil, "losing the microphone halts practice")
    // Practice without voice is refused, with no capture opened.
    var mute = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "sayName", outcomes: [:]))
    check(mute.press(.startPractice).isEmpty && mute.capture == nil, "practice needs voice access")
    check(mute.hear("next").count == 1 && mute.page == .sayName, "next is refused without practice")
    // After the run, a lost permission is the recovery pages' job: the first run does nothing.
    var done = FirstRun(permissions: perms(true, true, true), resuming: FirstRunSaved(page: "done", outcomes: [:]))
    _ = done.press(.finish)
    check(done.finished && done.observe(perms()).isEmpty && done.page == .done, "a finished run leaves recovery to the recovery pages")
    check(done.press(.next).isEmpty, "a finished run takes no more input")
}

private func checkFirstRunTimeouts() {
    for page in FirstRunPage.allCases {
        for state in [perms(), perms(true, true, true)] {
            var run = FirstRun(permissions: state, resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
            let before = run
            let first = run.timeout()
            check(first == [.speak(run.spoken)], "a timeout repeats the page once on \(page.rawValue)")
            for _ in 0..<6 { check(run.timeout().isEmpty, "then silence") }
            check(run.page == page && run.outcomes == before.outcomes && run.permissions == before.permissions, "a timeout never moves, skips or grants")
            check(run.wakeChosen == false && run.loginChosen == false && run.capture == nil, "a timeout starts nothing")
            _ = run.press(.repeatPage)
            check(run.timeout() == [.speak(run.spoken)], "a person's input earns one more repeat")
        }
    }
    var running = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
    _ = running.press(.startPractice)
    check(running.timeout().isEmpty, "no repeat over a running demo")
}

private func checkFirstRunResume() {
    var run = FirstRun(permissions: perms(true))
    for _ in 0..<5 { _ = run.press(.next); if run.page == .voiceAccess { _ = run.press(.next) } }
    check(run.page == .sayName || run.page == .accessibility || run.page == .screenRecording, "advanced a few pages")
    _ = run.press(.skip)
    let text = FirstRunStore.encode(run.saved)
    check(text != nil, "state encodes")
    let again = FirstRun(permissions: perms(true), resuming: FirstRunStore.decode(text))
    check(again.page == run.page && again.outcomes == run.outcomes, "quitting mid run resumes at the same page")
    check(!(text ?? "").contains("true") && !(text ?? "").contains("granted"), "no grant is ever stored")
    // A grant revoked while Proxa was closed is read live on resume.
    var revoked = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "voiceAccess", outcomes: ["welcome": "completed"]))
    check(!revoked.voiceReady && revoked.hear("next").count == 1 && revoked.page == .voiceAccess, "a revoked grant is not assumed")
    for bad in [nil, "", "not json", "{\"page\":\"nowhere\",\"outcomes\":{}}", String(repeating: "x", count: 5000)] {
        let resumed = FirstRun(permissions: perms(), resuming: FirstRunStore.decode(bad))
        check(resumed.page == .welcome, "unreadable or unknown state starts at the welcome page")
    }
    // Start again, as Settings offers it.
    var fresh = run
    let effects = fresh.restart()
    check(fresh.page == .welcome && fresh.outcomes.isEmpty && fresh.exit == nil && effects.contains(.save), "start again")
    check(fresh.name == NamePractice() && fresh.stop == StopPractice(), "start again clears practice")
    var left = FirstRun(permissions: perms())
    let leave = left.press(.skip)
    check(leave.contains(.close(.leftSetup)) && left.finished, "skip setup leaves, microphone untouched")
    check(!leave.contains(where: { if case .openCapture = $0 { return true }; return false }), "leaving opens nothing")
}

private func checkFirstRunNamePractice() {
    check(NamePractice.judge("Proxa") == .heard, "the name alone")
    check(NamePractice.judge("proxa.") == .heard, "case and full stop")
    check(NamePractice.judge("Proxa, what time is it") == .heard, "the name first")
    check(NamePractice.judge("") == .notHeard(.silent), "silence")
    check(NamePractice.judge("hello there") == .notHeard(.wrongStart), "another word")
    check(NamePractice.judge("I said Proxa") == .notHeard(.wrongStart), "the name not first")
    check(NamePractice.judge("Proxy") == .notHeard(.wrongStart), "a looser alias does not count")
    check(NamePractice.judge("Proxa", confidence: 0.1) == .notHeard(.unclear), "low confidence")
    check(NamePractice.judge("Stop") == .notHeard(.wrongStart), "Stop is not the name")
    var practice = NamePractice()
    check(!practice.showsTips && practice.feedback.contains("Say Proxa"), "starts with an invitation")
    practice.record("what")
    check(!practice.showsTips && !practice.feedback.contains("quieter"), "no tips after one miss")
    practice.record("")
    check(practice.showsTips, "tips after two misses")
    for tip in NamePractice.tips { check(practice.feedback.contains(tip), "tip: " + tip) }
    for text in [practice.feedback] + NamePractice.tips + [NamePractice.fixedNameNote] { check(plain(text), "plain tips") }
    check(NamePractice.tips == ["Try a quieter room.", "Move a little closer to the microphone.", "Say it a little slower."], "quieter, closer, slower")
    check(!practice.complete && practice.tries == 2, "misses do not complete it")
    practice.record("Proxa"); practice.record("Proxa")
    check(!practice.complete && practice.feedback.hasPrefix("Heard. 2 of 3"), "two of three")
    practice.record("Proxa")
    check(practice.complete && practice.feedback.contains("3 of 3"), "three heard")
    practice.recordNothing()
    check(practice.misses == 3 && practice.complete, "an empty capture is a miss")
    check(NamePractice.fixedNameNote.contains("one name"), "no other wake name exists, and the page says so")
    // On the page: each try opens one capture and is judged, never echoed.
    var run = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "sayName", outcomes: [:]))
    check(run.press(.startPractice) == [.openCapture(.name)] && run.capture == .name, "start opens one try")
    let effects = run.hear("Proxa open the secret door")
    check(run.capture == nil && run.name.heard == 1, "one capture, one try")
    check(!speaksWord(effects, "secret"), "what was heard is not echoed")
    check(!run.message.contains("secret"), "or shown")
    _ = run.press(.startPractice)
    _ = run.captureEnded()
    check(run.name.misses == 1 && run.capture == nil, "a closed capture is a miss")
    _ = run.press(.startPractice)
    let halted = run.hear("stop")
    check(halted.contains(.haltEverything) && run.name.misses == 1, "a spoken Stop stops, and is not a miss")
    check(run.status == "Heard 1 of 3", "status in words")
}

private func checkFirstRunStopPractice() {
    var practice = StopPractice()
    check(!practice.stopRequested() && practice.successes == 0, "a stray Stop scores nothing")
    check(practice.start() && !practice.start(), "one demo at a time")
    practice.tick(); practice.tick()
    check(practice.count == 2 && practice.demoRunning, "the demo counts")
    check(practice.stopRequested() && !practice.demoRunning, "Stop ends the demo")
    practice.halted(millis: 120, everythingHalted: false)
    check(practice.successes == 0 && practice.failures == 1 && practice.feedback.contains("did not count"), "a Stop that left something running does not count")
    check(practice.start() && practice.stopRequested(), "again")
    practice.halted(millis: 120, everythingHalted: true)
    check(practice.successes == 1 && !practice.complete && practice.feedback.contains("120 milliseconds"), "one good Stop")
    check(practice.start() && practice.stopRequested(), "third try")
    practice.halted(millis: 1800, everythingHalted: true)
    check(practice.complete && practice.feedback.contains("slower than usual") && practice.feedback.contains("Stop works"), "twice, with a note on a slow one")
    for text in [practice.feedback, StopPractice.explanation] { check(plain(text), "plain Stop words") }
    check(StopPractice.explanation.contains("even in the middle of a sentence"), "Stop works mid sentence, said plainly")
    practice.reset()
    check(practice.start(), "start after reset")
    practice.abandon()
    check(practice.phase == .idle && practice.successes == 0, "abandon scores nothing")
    // On the page, by each way of stopping.
    for way in allWays {
        var run = FirstRun(permissions: perms(true), facts: FirstRunFacts(speechOn: true), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
        check(run.press(.startPractice).contains(.startStopDemo), "demo starts from the control")
        check(run.demoTick() == [.speak("1")] && run.stop.count == 1, "the count is spoken when speech is on")
        let effects: [FirstRunEffect] = way == .voice ? run.hear("Stop") : act(&run, .stop, way)
        check(effects.first == .haltEverything, "the real Stop path runs first")
        check(run.stop.phase == .stopping, "waiting for the halt report")
        _ = run.stopFinished(millis: 75, everythingHalted: true)
        check(run.stop.successes == 1 && run.message.contains("75 milliseconds"), "time shown in words")
    }
    var quiet = FirstRun(permissions: perms(true), facts: FirstRunFacts(speechOn: false), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
    _ = quiet.press(.startPractice)
    check(quiet.demoTick().isEmpty && quiet.stop.count == 1, "silent count when speech is off")
    _ = quiet.hear("scroll down")
    check(quiet.message.contains("not Stop"), "another phrase is not Stop")
    check(quiet.stop.demoRunning, "the demo keeps counting")
    _ = quiet.press(.stop)
    _ = quiet.press(.stop)
    check(quiet.stop.phase == .stopping, "a second Stop does not double count")
    // Stop anywhere else just stops.
    var other = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(other.press(.stop).first == .haltEverything && other.page == .brain, "Stop works on every page and moves nothing")
}

private func checkFirstRunNoCommands() {
    var phrases = DefaultCommand.catalogue.map(\.text)
    phrases += ["open Mail", "Proxa, open Mail", "send the email", "Proxa forget everything", "close window", "type hello", "turn on always listening"]
    let allowed: (FirstRunEffect) -> Bool = { effect in
        switch effect {
        case .speak, .save, .haltEverything: return true
        default: return false
        }
    }
    for phrase in phrases {
        var name = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "sayName", outcomes: [:]))
        _ = name.press(.startPractice)
        let effects = name.hear(phrase)
        check(effects.allSatisfy(allowed), "name practice runs nothing for " + phrase)
        check(!name.message.contains(phrase) || phrase.count < 6, "the phrase is not echoed: " + phrase)
        var stop = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
        _ = stop.press(.startPractice)
        let more = stop.hear(phrase)
        check(more.allSatisfy(allowed) && stop.page == .stopPractice, "Stop practice runs nothing for " + phrase)
        for page in FirstRunPage.allCases {
            var any = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
            let effects = any.hear(phrase)
            check(!effects.contains(.setWake(true)) && !effects.contains(.setLogin(true)), "no switch from a stray phrase")
            check(countPrompts(effects) == 0, "no prompt from a stray phrase")
        }
    }
    // The two practice sources name no command grammar at all.
    for file in ["core/FirstRun.swift", "core/FirstRunPractice.swift"] {
        guard let source = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
        for banned in ["Command.parse(", "DefaultCommand.parse(", "ActionPolicy", "Drive.addressed", "AgentExecution", "DriveWriting", "NSWorkspace"] {
            check(!source.contains(banned), "\(file) does not reach " + banned)
        }
        check(!source.contains("\u{2014}") && !source.contains("\u{2013}"), file + " has no long dashes")
    }
    check(FirstRunEffect.speak("a") != FirstRunEffect.save, "effects are a closed set")
}

private func checkFirstRunContent() {
    // Done page: five things, from the help catalogue, all of which parse.
    let five = FirstRunDone.phrases()
    check(five.count == 5 && Set(five).count == 5, "five different things to say first")
    let parsing = DefaultCommand.catalogue.filter(DefaultCommand.parses)
    for phrase in five {
        check(parsing.contains { $0.text == phrase }, "from the catalogue and parses: " + phrase)
        check(plain(phrase), "plain phrase")
    }
    check(parsing.contains { $0.text == "stop" } && five.contains("stop"), "Stop is among the five")
    let done = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "done", outcomes: [:]))
    for phrase in five { check(done.shown.contains("Say: " + phrase), "shown on the done page: " + phrase) }
    // The brain page is honest about what runs where.
    let brain = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    let text = brain.shown.joined(separator: " ")
    check(text.contains("on this Mac") || text.contains("On this Mac"), "says what runs on this Mac")
    check(text.contains("Cloud: optional and off"), "the cloud is named as optional and off")
    check(text.contains("has not looked"), "no local model is looked for by itself")
    let found = FirstRun(permissions: perms(), facts: FirstRunFacts(localModels: ["qwen3:8b"]), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(found.shown.joined(separator: " ").contains("qwen3:8b"), "an installed model is named")
    let none = FirstRun(permissions: perms(), facts: FirstRunFacts(localModels: []), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(none.shown.joined(separator: " ").contains("No local model is installed"), "none installed")
    check(brain.actions.map(\.control).filter { $0 == .yes || $0 == .no }.isEmpty, "the brain page changes no setting")
    // The always on page uses the flag's own sentences, and both stay off unless chosen.
    let flag = ExperimentalFlags.flag("proxa.wake.listen")
    var always = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    let shown = always.shown.joined(separator: " ")
    check(flag != nil && shown.contains(flag?.risk ?? "#") && shown.contains(flag?.summary ?? "#"), "the flag's own words")
    check(shown.contains("microphone indicator stays on") || (flag?.risk ?? "").contains("indicator stays on"), "indicator and Stop wording")
    check(flag?.risk.contains("even after Stop") == true && shown.contains("even after Stop"), "Stop does not close the wake microphone")
    check(!always.wakeChosen && !always.loginChosen && always.actions.first?.control == .no && always.actions.first?.primary == true, "off is the default and the primary")
    check(always.hear("no").isEmpty == false && !always.wakeChosen, "no leaves it off")
    check(always.hear("yes").contains(.setLogin(true)) && always.loginChosen, "yes turns on the second choice")
    var wake = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    check(wake.hear("yes").contains(.setWake(true)) && wake.wakeChosen, "yes turns on the wake word")
    var noMic = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    check(!noMic.hear("yes").contains(.setWake(true)) && !noMic.wakeChosen, "no microphone access, no wake word")
    var skipBoth = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    let skipped = skipBoth.hear("skip")
    check(!skipped.contains(.setWake(true)) && !skipped.contains(.setLogin(true)) && skipBoth.page == .done, "skip leaves both off")
    check(ExperimentalFlags.flag("proxa.wake.listen")?.acts == false, "the wake switch is the same switch Settings shows")
}

/// A deterministic sweep: many mixed inputs on every page with nothing granted. No sequence grants, turns on
/// the wake word or login item, opens a microphone, or runs anything, and the page only ever moves one step.
private func checkFirstRunInputsSweep() {
    var seed: UInt64 = 7
    func roll(_ bound: Int) -> Int {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Int((seed >> 33) % UInt64(bound))
    }
    let spoken = ["next", "continue", "back", "skip", "repeat", "yes", "no", "allow", "not now", "stop", "banana", "proxa open mail", ""]
    for page in FirstRunPage.allCases {
        for state in [perms(), perms(true)] {
            var run = FirstRun(permissions: state, resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
            for _ in 0..<60 {
                if run.finished { break }
                let before = run.page
                var effects: [FirstRunEffect] = []
                switch roll(4) {
                case 0: effects = run.hear(spoken[roll(spoken.count)])
                case 1: effects = run.timeout()
                case 2: effects = run.press(FirstRunControl.allCases[roll(FirstRunControl.allCases.count)])
                default: effects = run.hear(spoken[roll(spoken.count)])
                }
                check(run.permissions == state, "only a reading changes a permission")
                check(abs(run.page.index - before.index) <= 1, "the page moves one step at most")
                if state == perms() {
                    check(!effects.contains(.setWake(true)), "no wake word without voice access")
                    let opened: Int = countCaptures(effects)
                    check(opened == 0, "no microphone without voice access")
                }
                for effect in effects {
                    if case .speak(let text) = effect { check(plain(text), "plain spoken text") }
                }
                check(plain(run.message), "plain message")
            }
        }
    }
}
