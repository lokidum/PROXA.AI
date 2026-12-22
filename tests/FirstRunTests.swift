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
private let vision = FirstRunFacts(visionOn: true)

private func walk(_ way: Way) -> [FirstRunPage] {
    var run = FirstRun(permissions: perms(), facts: vision)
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
    checkFirstRunNoticesGrants()
    checkFirstRunWording()
    checkFirstRunScreenRecording()
    checkFirstRunShortcutsFailed()
    checkFirstRunCaptureReasons()
    checkFirstRunStopClose()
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
    check(FirstRunControl.spokenWords.count == 11, "eleven spoken answers")
    check(Set(FirstRunControl.spokenWords.map(\.control)).count == 10, "continue is next")
    check(FirstRunControl.spoken("finish") == .finish, "finish, which the last page asks for, is accepted")
    for text in ["start practice", "open mail", "allow microphone", "next step", "yes sir", "", "stop it now", "finish now", "listen", "check again"] {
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
            var run = FirstRun(permissions: perms(), facts: vision, resuming: saved)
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
            var run = FirstRun(permissions: perms(), facts: vision, resuming: saved)
            let effects = run.hear(text)
            check(!effects.contains(.setWake(true)) && !effects.contains(.setLogin(true)), "no switch from " + text)
            if text != "stop" { check(run.page == page && run.outcomes.isEmpty, "stays put on " + text) }
        }
        var run = FirstRun(permissions: perms(), facts: vision, resuming: saved)
        let first: PermissionKind = kind
        check(run.hear("allow") == [.openPrompt(first)], "allow opens the prompt for \(first.name)")
        check(run.hear("Not now").contains(.save) && run.page != page, "not now goes on")
        check(run.outcomes[page] == .declined, "recorded as declined")
        check(!run.granted(page), "declined is not granted")
        // Granted live: the page shows it, waits, and next moves on as completed.
        var live = FirstRun(permissions: perms(), facts: vision, resuming: saved)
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

/// The page notices a grant from a reading alone, asks for speech straight after the microphone, and states each
/// permission on its own. A reading never prompts by itself.
private func checkFirstRunNoticesGrants() {
    let saved = FirstRunSaved(page: "voiceAccess", outcomes: [:])
    let micOnly = PermissionSnapshot(microphone: true, speech: false, accessibility: false, screenRecording: false)
    var run = FirstRun(permissions: perms(), resuming: saved)
    check(run.status == "Microphone: not allowed yet. Speech Recognition: not allowed yet.", "each permission stated on its own")
    check(run.press(.allow) == [.openPrompt(.microphone)], "allow asks for the microphone")
    check(run.message.contains("Check again"), "the line says Check again also works")
    // The timer or the panel coming forward sees the grant first: it only shows it.
    let early = run.observe(micOnly)
    check(countPrompts(early) == 0, "a reading never asks for speech")
    check(!early.contains { if case .speak = $0 { return true } else { return false } }, "nothing contradicting is said before the Allow's own answer")
    check(run.actions.first?.title == "Allow speech", "an Allow speech button is offered")
    let follow = run.allowAnswered(micOnly)
    check(follow.contains(.openPrompt(.speech)) && countPrompts(follow) == 1, "the answer to the person's own Allow asks for speech")
    check(countPrompts(run.allowAnswered(micOnly)) == 0, "only once")
    check(run.status == "Microphone: allowed. Speech Recognition: not allowed yet.", "a partial grant is stated truthfully")
    check(run.observe(micOnly).isEmpty, "the same reading again does nothing")
    let done = run.observe(perms(true))
    check(countPrompts(done) == 0 && run.voiceReady && run.page == .voiceAccess, "the second grant is noticed and nothing more is asked")
    check(run.status == "Microphone: allowed. Speech Recognition: allowed.", "both allowed, in words")
    // Without this page's Allow, a reading never asks for anything.
    var quiet = FirstRun(permissions: perms(), resuming: saved)
    check(countPrompts(quiet.observe(micOnly)) == 0, "a reading alone never prompts")
    check(quiet.message.contains("Allow speech"), "without a pending Allow, the reading names Allow speech")
    check(countPrompts(quiet.allowAnswered(micOnly)) == 0, "an answer without this page's Allow never prompts")
    var elsewhere = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    _ = elsewhere.press(.allow)
    check(countPrompts(elsewhere.allowAnswered(micOnly)) == 0, "the speech follow up is only for the voice page")
    var closed = FirstRun(permissions: perms(), resuming: saved)
    _ = closed.press(.allow)
    closed.closedByStop()
    check(countPrompts(closed.allowAnswered(micOnly)) == 0, "not after Stop closed setup")
    var hidden = FirstRun(permissions: perms(), resuming: saved)
    _ = hidden.press(.allow)
    hidden.hidden()
    check(countPrompts(hidden.allowAnswered(micOnly)) == 0, "not after setup left the screen")
    var denied = FirstRun(permissions: perms(), resuming: saved)
    _ = denied.press(.allow)
    _ = denied.allowAnswered(perms())
    check(!denied.askedVoice && countPrompts(denied.observe(micOnly)) == 0 && countPrompts(denied.allowAnswered(micOnly)) == 0,
          "a denial forgets the Allow, and a later grant in Settings asks for nothing")
    // Leaving the page forgets the Allow.
    var left = FirstRun(permissions: perms(), resuming: saved)
    _ = left.press(.allow)
    _ = left.press(.back)
    _ = left.press(.next)
    check(countPrompts(left.allowAnswered(micOnly)) == 0, "the follow up does not outlive the page")
    checkFirstRunNoPromptWithoutAllow()
    // Accessibility and Screen Recording state their own permission.
    let ax = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    check(ax.status == "Accessibility: not allowed yet.", "accessibility in words")
    for page in [FirstRunPage.voiceAccess, .accessibility, .screenRecording] {
        let open = FirstRun(permissions: perms(), facts: vision, resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
        check(open.spoken.contains("Check again"), "the spoken line names Check again on " + page.rawValue)
    }
}

/// Spoken instructions match what can be heard: no "say" before voice works, and "finish" works on the last page.
private func checkFirstRunWording() {
    for page in FirstRunPage.allCases {
        let deaf = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
        check(!deaf.spoken.lowercased().contains("say "), "no spoken word is asked for before voice works on " + page.rawValue)
        check(deaf.spoken.contains("Return") || deaf.spoken.contains("Choose") || deaf.spoken.contains("choose"), "a key or a control is named on " + page.rawValue)
    }
    let welcome = FirstRun(permissions: perms(true))
    check(welcome.spoken.contains("Press Return, or say next, to begin"), "with voice, both ways are said")
    let blindWelcome = FirstRun(permissions: perms())
    check(blindWelcome.spoken.contains("Press Return to begin"), "without voice, the key only")
    check(blindWelcome.shown.joined(separator: " ").contains("press Space to start scanning"), "the welcome page says Space starts one switch scanning")
    var done = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "done", outcomes: [:]))
    check(done.spoken.contains("say finish"), "the last page asks for finish")
    check(done.accepted.contains(.finish), "and accepts it")
    check(done.hear("finish").contains(.close(.completed)) && done.finished, "a spoken finish finishes")
    let last = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "done", outcomes: [:]))
    let lines = last.shown.joined(separator: " ")
    check(lines.contains("Start Drive"), "the last page says how to start Drive")
    check(!lines.contains("choose the main key and say it"), "the old promise is gone")
    check(lines.contains("Option Space once"), "the main key route is named when it works")
}

/// Screen Recording is needed only while the vision switch is on, in setup and in loss detection.
private func checkFirstRunScreenRecording() {
    var off = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "screenRecording", outcomes: [:]))
    check(!off.screenNeeded && off.pageComplete, "not needed with the vision switch off")
    check(!off.actions.contains { $0.control == .allow || $0.control == .openSettings }, "nothing is asked for")
    check(off.spoken.contains(FirstRun.visionSetting) && off.status.contains(FirstRun.visionSetting), "the setting is named")
    check(countPrompts(off.press(.allow)) == 0 && countPrompts(off.press(.openSettings)) == 0, "allow cannot prompt while it is not needed")
    _ = off.press(.next)
    check(off.page == .sayName && off.outcomes[.screenRecording] == .skipped, "next goes on and records it as skipped, not granted")
    var on = FirstRun(permissions: perms(true), facts: vision, resuming: FirstRunSaved(page: "screenRecording", outcomes: [:]))
    check(on.screenNeeded && !on.pageComplete && on.press(.allow) == [.openPrompt(.screenRecording)], "needed with the switch on")
    check(FirstRun.visionSetting == PermissionChange.visionSetting, "one name for the setting")
    check(PermissionChange.relevant([.screenRecording], visionOn: false).isEmpty, "losing Screen Recording does not stop Drive with the switch off")
    check(PermissionChange.relevant([.screenRecording], visionOn: true) == [.screenRecording], "it does with the switch on")
    check(PermissionChange.relevant([.microphone, .screenRecording, .accessibility], visionOn: false) == [.microphone, .accessibility], "other losses still count")
    for kind in PermissionKind.allCases where kind != .screenRecording {
        check(PermissionChange.needed(kind, visionOn: false), "always needed: " + kind.name)
    }
    check(PermissionRecovery.content(for: .screenRecording).stopped.contains(PermissionChange.visionSetting), "the recovery page names the setting")
}

/// A global shortcut that macOS would not register is named plainly, with what still works.
private func checkFirstRunShortcutsFailed() {
    let facts = FirstRunFacts(failedShortcuts: ["Option Space"])
    for page in FirstRunPage.allCases {
        let run = FirstRun(permissions: perms(true), facts: facts, resuming: FirstRunSaved(page: page.rawValue, outcomes: [:]))
        check(run.shown.first?.contains("Option Space could not be set up") == true, "named on " + page.rawValue)
        check(!run.actions.contains { $0.key == "Option Space" }, "no control offers the broken key on " + page.rawValue)
        let keys = run.actions.map(\.key)
        check(Set(keys).count == keys.count, "keys stay unique on " + page.rawValue)
    }
    let ax = FirstRun(permissions: perms(), facts: facts, resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    check(ax.comeBack.contains("Voice setup") && !ax.spoken.contains("Press Option Space"), "the way back does not rely on the broken key")
    let brain = FirstRun(permissions: perms(true), facts: facts, resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(brain.actions.contains { $0.control == .listen && $0.key == "Command L" }, "Answer by voice gets a key that works")
    let stopFailed = FirstRun(permissions: perms(), facts: FirstRunFacts(failedShortcuts: ["Option Escape"]))
    check(stopFailed.shown.first?.contains("Stop still works") == true, "a broken Stop key names the other Stops")
    let fine = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    check(fine.comeBack == "Press Option Space to come back here." && fine.spoken.contains(fine.comeBack), "the page says how to come back before Settings opens")
    var allow = fine
    _ = allow.press(.allow)
    check(allow.message.contains("Option Space to come back"), "and says it again as it opens")
}

/// A capture that fails says why, never counts as a miss, and names only controls on the page.
private func checkFirstRunCaptureReasons() {
    check(FirstRunCaptureFailure.from("Check your input device") == .noInput, "no input device")
    check(FirstRunCaptureFailure.from("Could not start the microphone. Check Sound input.") == .couldNotStart, "could not start")
    check(FirstRunCaptureFailure.from("Offline English unavailable. Check Dictation settings.") == .englishMissing, "offline English")
    check(FirstRunCaptureFailure.from("Choose Enable voice for microphone access") == .accessOff, "permission")
    check(FirstRunCaptureFailure.from("Voice access changed. Check Settings.") == .accessOff, "permission changed")
    check(FirstRunCaptureFailure.from("No speech") == .nothingHeard, "anything else is nothing heard")
    for failure in [FirstRunCaptureFailure.noInput, .couldNotStart, .englishMissing, .accessOff] {
        check(!failure.sentence.contains("Enable voice") && plain(failure.sentence), "no control from another screen")
        var name = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "sayName", outcomes: [:]))
        _ = name.press(.startPractice)
        _ = name.captureEnded(failure)
        check(name.name.misses == 0 && name.message.hasPrefix(failure.sentence), "a failed start is not a miss, and says why")
        check(!name.message.contains("Answer by voice"), "Answer by voice is not on a practice page")
        var answer = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
        _ = answer.press(.listen)
        _ = answer.captureEnded(failure)
        check(answer.message.contains(failure.sentence) && answer.message.contains("Answer by voice"), "the retry named is on the page")
        var demo = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
        _ = demo.press(.startPractice)
        _ = demo.captureEnded(failure)
        check(demo.message.contains("still counting") && demo.stop.demoRunning, "the demo goes on and Stop is named")
    }
    var heard = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "sayName", outcomes: [:]))
    _ = heard.press(.startPractice)
    _ = heard.captureEnded()
    check(heard.name.misses == 1, "silence is still a miss")
}

/// Stop that closes setup says how to come back, and setup resumes at the same page.
private func checkFirstRunStopClose() {
    var run = FirstRun(permissions: perms(), resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    let effects = run.press(.stop)
    check(effects.first == .haltEverything, "Stop still stops everything")
    run.closedByStop()
    check(run.message == "Setup closed. Choose Voice setup in the Proxa menu to continue.", "the way back is said")
    check(run.page == .accessibility, "the page is kept")
    run.reopened()
    check(run.message == run.spoken && run.page == .accessibility, "reopened at the same step, saying the page again")
    let saved = FirstRun(permissions: perms(), resuming: FirstRunStore.decode(FirstRunStore.encode(run.saved)))
    check(saved.page == .accessibility, "and after a quit too")
}

/// Every sequence up to five of grant, deny, close, reopen, timer tick, panel key, Allow and the Allow's answer,
/// on the voice page. A request to macOS appears only on an Allow press, or on the answer that follows the
/// person's own Allow with no close, Stop or page change in between.
private func checkFirstRunNoPromptWithoutAllow() {
    enum Event: CaseIterable { case grantMicrophone, grantSpeech, deny, close, reopen, tick, panelKey, allow, answered, stop, back, wake }
    var sequences: [[Event]] = [[]]
    var frontier: [[Event]] = [[]]
    for _ in 0..<5 {
        var grown: [[Event]] = []
        for sequence in frontier { for event in Event.allCases { grown.append(sequence + [event]) } }
        sequences += grown
        frontier = grown
    }
    var requests = 0
    for sequence in sequences {
        var granted = perms()
        var run = FirstRun(permissions: granted, resuming: FirstRunSaved(page: "voiceAccess", outcomes: [:]))
        var allowPending = false
        for event in sequence {
            var effects: [FirstRunEffect] = []
            switch event {
            case .grantMicrophone:
                granted = PermissionSnapshot(microphone: true, speech: granted.speech, accessibility: false, screenRecording: false)
                effects = run.observe(granted)
            case .grantSpeech:
                granted = PermissionSnapshot(microphone: granted.microphone, speech: true, accessibility: false, screenRecording: false)
                effects = run.observe(granted)
            case .deny, .tick, .panelKey: effects = run.observe(granted)
            case .close: run.closedByStop(); run.hidden(); allowPending = false
            case .reopen: run.reopened(); effects = run.observe(granted)
            case .allow:
                effects = run.press(.allow)
                allowPending = effects.contains(.openPrompt(.microphone))
            case .answered:
                effects = run.allowAnswered(granted)
            case .stop: effects = run.press(.stop); allowPending = false
            case .back: effects = run.press(.back); allowPending = false
            case .wake:
                let before = run
                effects = run.mainKey(byPerson: false)
                check(effects.isEmpty && run == before, "the wake word changes nothing on setup")
            }
            let asks = countPrompts(effects)
            if asks > 0 {
                requests += 1
                check(event == .allow || (event == .answered && allowPending), "a request only on Allow or its own answer")
                if event == .answered { check(effects.contains(.openPrompt(.speech)) && run.page == .voiceAccess, "the answer asks only for speech, on its page") }
            }
            if event == .answered { allowPending = false }
        }
    }
    check(requests > 0, "requests happen where they should")
    print("First run prompts: \(sequences.count) event sequences, \(requests) requests, each on Allow or its own answer")
}

// MARK: The always on page, against a pretend system

private struct PretendSystem {
    var wake: Bool
    var login: LoginItemState
    /// macOS registers the login item but waits for approval.
    var approval: Bool
    /// Turning the wake switch off does nothing (a broken write), so the page must say it is still on.
    var stuck: Bool
    /// On-device recognition is available, so a switched on listener is armed.
    var onDevice = true
    var lastSpoken = ""

    var listening: Bool { wake && onDevice }
    var switches: FirstRunSwitches { FirstRunSwitches(wake: wake, login: login, listening: listening, onDevice: onDevice) }

    /// Does the effects the way FirstRunHost does, in order, reading the switches back where asked.
    mutating func perform(_ effects: [FirstRunEffect], _ run: inout FirstRun) {
        var queue = effects
        while !queue.isEmpty {
            let effect = queue.removeFirst()
            switch effect {
            case .setWake(let on): if !(stuck && !on) { wake = on }
            case .setLogin(let on): login = on ? (approval ? .requiresApproval : .on) : .off
            case .readSwitches: queue.insert(contentsOf: run.switchesRead(switches), at: 0)
            case .speak(let text): lastSpoken = text
            default: break
            }
        }
    }
}

/// True when the text says nothing about the switches that the system contradicts.
private func agrees(_ text: String, _ system: PretendSystem) -> Bool {
    let lower = text.lowercased()
    if lower.contains("always listening is on") && !system.listening { return false }
    if lower.contains("always listening is off") && system.wake { return false }
    if lower.contains("always listening: on") && !system.listening { return false }
    if lower.contains("always listening: off") && system.wake { return false }
    if lower.contains("not listening") && system.listening { return false }
    let loginOn = system.login.switchIsOn
    for phrase in ["open at login is off", "open at login: off", "log in is off"] where lower.contains(phrase) && loginOn { return false }
    for phrase in ["open at login is on", "open at login: on", "log in is on"] where lower.contains(phrase) && system.login != .on { return false }
    if lower.contains("waiting") && lower.contains("login") && system.login != .requiresApproval { return false }
    return true
}

/// Every answer sequence of length up to 4, Back included, from the always on page and from the last page, over
/// every starting state. After each step the shown and the spoken state equal the system's, and a No or a Skip
/// leaves the switch it answers off unless the system refused.
func checkFirstRunAlwaysOn() {
    let inputs: [FirstRunControl] = [.yes, .no, .skip, .back, .next]
    var sequences: [[FirstRunControl]] = [[]]
    var frontier: [[FirstRunControl]] = [[]]
    for _ in 0..<4 {
        var grown: [[FirstRunControl]] = []
        for sequence in frontier { for input in inputs { grown.append(sequence + [input]) } }
        sequences += grown
        frontier = grown
    }
    check(sequences.count == 1 + 5 + 25 + 125 + 625, "every sequence up to four")
    var runs = 0
    for start in ["alwaysOn", "done"] {
        for wake in [false, true] {
            for login in [LoginItemState.off, .on, .requiresApproval] {
                for approval in [false, true] {
                    for stuck in [false, true] {
                        for voice in [true, false] {
                          for onDevice in [true, false] {
                            for sequence in sequences {
                                runs += 1
                                var system = PretendSystem(wake: wake, login: login, approval: approval, stuck: stuck, onDevice: onDevice)
                                var run = FirstRun(permissions: perms(voice), switches: system.switches,
                                                   resuming: FirstRunSaved(page: start, outcomes: [:]))
                                for input in sequence {
                                    if run.finished { break }
                                    let step = run.alwaysOn
                                    let page = run.page
                                    let wakeBefore = system.wake
                                    let loginBefore = system.login
                                    var woken = run
                                    check(woken.mainKey(byPerson: false).isEmpty && woken == run, "the wake word changes no setting and no page")
                                    let effects = run.press(input)
                                    system.perform(effects, &run)
                                    if page == .alwaysOn && step != .answered && input == .next {
                                        check(system.wake == wakeBefore && system.login == loginBefore, "next leaves the switches as they are")
                                    }
                                    if page == .alwaysOn && step == .login && input == .skip {
                                        check(system.wake == wakeBefore, "skip on the login question leaves listening as answered")
                                    }
                                    if page == .alwaysOn && step != .answered && (input == .no || input == .skip) {
                                        let answersWake = step == .wake
                                        if answersWake && !stuck { check(!system.wake, "a no or a skip turns always listening off") }
                                        let answersLogin = step == .login || input == .skip
                                        if answersLogin { check(!system.login.switchIsOn, "a no or a skip turns open at login off") }
                                        if answersWake { check(!run.wakeChosen || system.wake, "the stored wake choice is cleared") }
                                    }
                                    if !voice && input == .yes && page == .alwaysOn && step == .wake {
                                        check(system.wake == wakeBefore, "yes without voice access changes nothing")
                                    }
                                    if run.page == .alwaysOn || run.page == .done {
                                        check(run.status == system.switches.summary, "the shown state is the real state")
                                    }
                                    check(agrees(run.message, system), "the shown message agrees with the system")
                                    check(agrees(system.lastSpoken, system), "the spoken line agrees with the system")
                                    for line in run.shown where run.page == .alwaysOn {
                                        if line.hasPrefix("Always listen for Proxa.") {
                                            check(line.contains("Now " + system.switches.wakeWords + "."), "the shown switch line is real")
                                        }
                                    }
                                }
                            }
                          }
                        }
                    }
                }
            }
        }
    }
    check(runs > 60_000, "the table ran")
    print("First run always on: \(runs) answer sequences, shown and spoken state equal to the system's")
    // The defect as reported: yes, then the last page, Back, then Keep it off.
    var system = PretendSystem(wake: false, login: .off, approval: false, stuck: false)
    var run = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    for input in [FirstRunControl.yes, .no, .next] { system.perform(run.press(input), &run) }
    check(run.page == .done && system.wake && run.status.contains("Always listening: on"), "on, and the last page says so")
    system.perform(run.press(.back), &run)
    check(run.spoken.contains("Always listening is on now"), "back on the page, it says on")
    system.perform(run.press(.no), &run)
    check(!system.wake && !run.wakeChosen && run.message == "Always listening is off.", "Keep it off really turns it off")
    var skipped = FirstRun(permissions: perms(true), switches: FirstRunSwitches(wake: true, login: .requiresApproval),
                           resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    var other = PretendSystem(wake: true, login: .requiresApproval, approval: true, stuck: false)
    other.perform(skipped.press(.skip), &skipped)
    check(!other.wake && other.login == .off && skipped.page == .done, "Skip both turns both off")
    var once = FirstRun(permissions: perms(true), switches: FirstRunSwitches(wake: true, login: .on), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    var onceSystem = PretendSystem(wake: true, login: .on, approval: false, stuck: false)
    var spoken: [String] = []
    var queue = once.press(.skip)
    while !queue.isEmpty {
        let effect = queue.removeFirst()
        switch effect {
        case .setWake(let on): onceSystem.wake = on
        case .setLogin(let on): onceSystem.login = on ? .on : .off
        case .readSwitches: queue.insert(contentsOf: once.switchesRead(onceSystem.switches), at: 0)
        case .speak(let text): spoken.append(text)
        default: break
        }
    }
    check(spoken.count == 1 && spoken[0].hasPrefix("Always listening is off.") && spoken[0].contains(once.spoken),
          "Skip both says one line: what is now true, then the last page")
    // Next leaves things as they are, and the login Skip skips only login.
    var keep = FirstRun(permissions: perms(true), switches: FirstRunSwitches(wake: true, login: .on), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    var kept = PretendSystem(wake: true, login: .on, approval: false, stuck: false)
    kept.perform(keep.press(.next), &keep)
    kept.perform(keep.press(.next), &keep)
    check(kept.wake && kept.login == .on && keep.alwaysOn == .answered, "next twice changes nothing")
    var yesThenSkip = FirstRun(permissions: perms(true), switches: FirstRunSwitches(wake: false, login: .on),
                               resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    var yesSystem = PretendSystem(wake: false, login: .on, approval: false, stuck: false)
    yesSystem.perform(yesThenSkip.press(.yes), &yesThenSkip)
    yesSystem.perform(yesThenSkip.press(.skip), &yesThenSkip)
    check(yesSystem.wake && yesSystem.login == .off && yesThenSkip.page == .done, "yes to listening, then Skip, turns only login off")
    // A switched on listener that is not armed is never called on.
    let unarmed = FirstRun(permissions: perms(true), switches: FirstRunSwitches(wake: true, login: .off, listening: false, onDevice: false),
                           resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    check(unarmed.status.contains("not listening") && unarmed.status.contains("on-device"), "no on-device recognition is said")
    check(!unarmed.spoken.contains("Always listening is on now"), "and it is not claimed to listen")
    check(skipped.status == "Always listening: off. Open at login: off.", "and the last page says so")
    var pending = FirstRun(permissions: perms(true), resuming: FirstRunSaved(page: "alwaysOn", outcomes: [:]))
    var approving = PretendSystem(wake: false, login: .off, approval: true, stuck: false)
    approving.perform(pending.press(.no), &pending)
    approving.perform(pending.press(.yes), &pending)
    check(pending.message.contains("approval") && pending.message.contains("Login Items"), "macOS needs your approval in Login Items, said plainly")
}
