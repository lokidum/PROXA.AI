import Foundation

// The seam fixes: where a voice line goes on each page (setup keeps its page), how a Drive re-arm's "Listening" line
// is announced, when setup may open, the mark's redraw rate, the dwell timer's pace and private-window answer, and the
// experimental level gate for Always listen. All pure: no microphone, no panel, no permission.

func checkSeamFixes() {
    checkVoiceReportRoute()
    checkSetupVoiceLines()
    checkStatusVoice()
    checkSetupGate()
    checkSetupPermissionLoss()
    checkMarkFrameRate()
    checkGazePace()
    checkWakeLevelGate()
    checkWakePreRoll()
    checkWakeQuietSwitch()
}

private func checkVoiceReportRoute() {
    typealias R = VoiceReportRoute
    let pages: [R.Page] = [.setup, .video, .meeting, .drive, .inspector, .other]
    let phases: [R.Phase] = [.idle, .approval, .working, .other]
    var seen = 0
    for page in pages {
        for holding in [false, true] {
            for active in [false, true] {
                for note in [false, true] {
                    for phase in phases {
                        let facts = R.Facts(page: page, setupHolding: holding, voiceActive: active, dictatingNote: note, phase: phase)
                        let route = R.decide(facts)
                        let setup = page == .setup || holding
                        // The audit's case: on setup, nothing a voice says may show the idle console or end Drive.
                        if setup {
                            check(route == .setup, "a voice line on setup stays on setup \(facts)")
                            check(!R.endsDrive(facts), "a voice line on setup never ends Drive \(facts)")
                        } else {
                            check(route != .setup, "setup is only chosen when setup holds the page")
                        }
                        if page == .video && !holding { check(route == .video && !R.endsDrive(facts), "the video page keeps its notice") }
                        if !setup && page != .video {
                            check(R.endsDrive(facts) == !active, "a closed voice ends Drive everywhere else, as before")
                        }
                        seen += 1
                    }
                }
            }
        }
    }
    check(seen == 192, "every combination checked")
    // The old behaviour, unchanged away from setup.
    check(R.decide(.init(page: .other, voiceActive: false, phase: .idle)) == .idleConsole, "a closed voice shows the idle console")
    check(R.decide(.init(page: .drive, voiceActive: false, phase: .idle)) == .statusOnly, "Drive keeps its page")
    check(R.decide(.init(page: .meeting, voiceActive: false, phase: .idle)) == .meetingNotice, "the meeting shows the line")
    check(R.decide(.init(page: .other, voiceActive: false, phase: .approval)) == .statusOnly, "a card waiting keeps its page")
    check(R.decide(.init(page: .other, voiceActive: false, phase: .working)) == .statusOnly, "work under way keeps its page")
    check(R.decide(.init(page: .inspector, voiceActive: true, phase: .working)) == .listening(keepInspector: true), "the inspector's details stay")
    check(R.decide(.init(page: .inspector, voiceActive: true, phase: .idle)) == .listening(keepInspector: false), "an idle inspector folds")
    check(R.decide(.init(page: .other, voiceActive: true, dictatingNote: true)) == .dictation, "a dictated note")
    // The exact sequence the microphone Allow on the setup page reports, with the voice not active and the page idle.
    for _ in ["Choose Allow in the macOS microphone prompt.", "Microphone allowed", "Speech allowed. Try the sample check."] {
        check(R.decide(.init(page: .setup, voiceActive: false, phase: .idle)) == .setup, "the Allow lines keep setup on screen")
    }
}

private func checkSetupVoiceLines() {
    // Lines setup already says itself, or that name controls from other screens, are not shown.
    for line in ["Choose Allow in the macOS microphone prompt.", "Microphone allowed", "Speech allowed. Try the sample check.",
                 "Listening. Pause to finish.", "Choose Enable voice for microphone access"] {
        check(FirstRun.setupLine(forVoiceReport: line) == nil, "setup does not repeat: " + line)
    }
    let mapped = ["Microphone blocked. Choose Enable voice again for Settings.", "Speech blocked. Check Privacy & Security.",
                  "Microphone access is restricted", "Speech access is restricted", "Allow access in Privacy & Security"]
    for line in mapped {
        let said = FirstRun.setupLine(forVoiceReport: line) ?? ""
        check(!said.isEmpty, "setup words a refusal itself: " + line)
        check(!said.contains("Enable voice") && !said.contains("sample check"), "setup names no control from another screen: " + said)
        check(!said.contains("\u{2014}") && !said.contains("\u{2013}"), "no long dash: " + said)
    }
    let none = PermissionSnapshot(microphone: false, speech: false, accessibility: false, screenRecording: false)
    var run = FirstRun(permissions: none)
    _ = run.press(.next)
    let page = run.page
    check(run.voiceReported("Microphone allowed").isEmpty && run.page == page, "a line setup already says changes nothing")
    let effects = run.voiceReported("Microphone blocked. Choose Enable voice again for Settings.")
    check(run.page == page && run.message.hasPrefix("Microphone not allowed"), "a refusal is shown on the same page")
    check(effects.count == 1, "and only said, never a prompt, a capture or a page move")
    if case .speak = effects.first {} else { check(false, "the one effect is speech") }
}

private func checkStatusVoice() {
    for drive in [false, true] {
        for active in [false, true] {
            for rearm in [false, true] {
                let got = StatusVoice.capture(driveOn: drive, voiceActive: active, rearm: rearm)
                check(got == (drive && active && rearm ? .low : .high), "a re-arm is queued, every other line is high \(drive) \(active) \(rearm)")
            }
        }
    }
    // The order VoiceOver hears after a failed Drive step: the reason (high), Ready (low), then Listening (low, queued).
    let plan = CueTurn.plan(ready: true, cues: [CueTurn.Cue(text: "I couldn't find Save", kind: .failure)], reported: nil)
    check(plan == [.status("I couldn't find Save"), .quiet(CueTurn.readyAfterCue)], "the turn says the reason, then Ready")
    check(StatusVoice.capture(driveOn: true, voiceActive: true, rearm: true) != .high, "the re-arm's Listening line never interrupts it")
}

private func checkSetupGate() {
    for card in [false, true] {
        for agent in [false, true] {
            for other in [false, true] {
                let gate = SetupGate.decide(reviewCard: card, agentWork: agent, otherWork: other)
                check(gate.allowed == (!card && !agent && !other), "setup opens only when nothing runs \(card) \(agent) \(other)")
                if card { check(gate.reason == SetupGate.cardLine, "a card is named first") }
                else if agent { check(gate.reason == SetupGate.stepLine, "a step is named") }
                else if other { check(gate.reason == SetupGate.busyLine, "anything else") }
                else { check(gate.reason == nil, "no reason when open") }
            }
        }
    }
    for line in [SetupGate.cardLine, SetupGate.stepLine, SetupGate.busyLine] + SetupGate.Cause.allCases.map(SetupGate.line) {
        check(!line.contains("\u{2014}") && !line.contains("\u{2013}"), "no long dash in " + line)
        check(line.hasSuffix("then open Voice setup."), "each line ends with what to do: " + line)
    }
    // Each cause has its own true line, and none borrows another's.
    let lines = SetupGate.Cause.allCases.map(SetupGate.line)
    check(Set(lines).count == lines.count, "every cause has its own line")
    check(SetupGate.decide(nil) == .open, "nothing in the way opens setup")
    for cause in SetupGate.Cause.allCases { check(SetupGate.decide(cause).reason == SetupGate.line(cause), "the reason is the cause's line") }
    check(SetupGate.line(.readingAloud).contains("Wait until I finish reading"), "reading aloud says so")
    check(SetupGate.line(.updateDownloading).contains("Wait for the update to finish downloading"), "a download says so")
    check(SetupGate.line(.dwell).contains("Dwell"), "a dwell countdown says so")
    check(SetupGate.line(.reviewCard) == SetupGate.cardLine && SetupGate.line(.agentStep) == SetupGate.stepLine &&
          SetupGate.line(.other) == SetupGate.busyLine, "the card, step and catch-all lines are unchanged")
    // Only an update moving bytes or installing keeps setup closed: a check or a verified update waiting does not.
    let states: [(UpdateState, SetupGate.Cause?)] = [
        (.idle, nil), (.checking, nil), (.upToDate, nil), (.readyToInstall, nil), (.unsupportedBuild(nil), nil),
        (.downloading(0.4), .updateDownloading), (.verifying, .updateDownloading), (.installing, .updateInstalling)]
    for (state, cause) in states {
        check(SetupGate.updateCause(state) == cause, "update \(state) keeps setup closed only while it moves or installs")
    }
    check(UpdateState.readyToInstall.active && UpdateState.checking.active, "Stop still counts a check and a waiting update")
    // Setup's Stop practice keeps only a verified update waiting for Install; any other Stop discards as before.
    for (state, _) in states {
        check(SetupGate.stopKeepsUpdate(state, practiceOnly: true) == (state == .readyToInstall), "practice Stop keeps only a waiting update: \(state)")
        check(!SetupGate.stopKeepsUpdate(state, practiceOnly: false), "a Stop outside the practice keeps nothing: \(state)")
    }
    check(SetupGate.line(.lessonPaused) == "A lesson is paused. Say Proxa stop to end it, or wait a couple of minutes, then open Voice setup.",
          "a paused lesson says so")
    check(SetupGate.line(.dictationWaiting).contains("waiting to be typed") && SetupGate.line(.subtitlesQuestion).contains("subtitles question") &&
          SetupGate.line(.subtitlesStarting).contains("starting"), "waiting dictation and subtitles each say what they are")
    // The lock state: a live answer stands; with none, the last notification stands.
    check(!ScreenLockReading.locked(live: false, cached: true), "a missed unlock notification never mutes setup")
    check(ScreenLockReading.locked(live: true, cached: false), "a live lock is quiet")
    check(ScreenLockReading.locked(live: nil, cached: true) && !ScreenLockReading.locked(live: nil, cached: false), "unknown follows the last notification")
    check(ScreenLockReading.live(nil) == nil && ScreenLockReading.live([:]) == false && ScreenLockReading.live([ScreenLockReading.lockedKey: true]) == true &&
          ScreenLockReading.live([ScreenLockReading.lockedKey: NSNumber(value: 1)]) == true, "the session dictionary is read as macOS gives it")
}

private func checkSetupPermissionLoss() {
    func snap(_ mic: Bool, _ ax: Bool, _ screen: Bool) -> PermissionSnapshot {
        PermissionSnapshot(microphone: mic, speech: mic, accessibility: ax, screenRecording: screen)
    }
    // Accessibility lost on a page that is not about it is said, once, in plain words.
    for page in ["stopPractice", "brain", "alwaysOn", "sayName", "welcome"] {
        var run = FirstRun(permissions: snap(true, true, true), resuming: FirstRunSaved(page: page, outcomes: [:]))
        let first = run.observe(snap(true, false, true))
        let line = FirstRun.lossLine([.accessibility]) ?? ""
        check(first.contains(.speak(line)) && run.message == line, "losing Accessibility on " + page + " is said")
        check(run.observe(snap(true, false, true)).isEmpty, "and only once on " + page)
        check(line.contains("Accessibility is no longer allowed for Proxa") && !line.contains("\u{2014}") && !line.contains("\u{2013}"),
              "the loss line is plain")
    }
    // Screen Recording counts only while vision is on.
    var seeing = FirstRun(permissions: snap(true, true, true), facts: FirstRunFacts(visionOn: true),
                          resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(seeing.observe(snap(true, true, false)).contains(.speak(FirstRun.lossLine([.screenRecording]) ?? "")), "Screen Recording lost with vision on")
    var blind = FirstRun(permissions: snap(true, true, true), resuming: FirstRunSaved(page: "brain", outcomes: [:]))
    check(!blind.observe(snap(true, true, false)).contains { if case .speak = $0 { return true }; return false },
          "Screen Recording lost with vision off is not said")
    // On the lost permission's own page, the page's own line says it, not the general one.
    var axPage = FirstRun(permissions: snap(true, true, true), resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    let own = axPage.observe(snap(true, false, true))
    check(own == [.speak(axPage.message)] && axPage.message == axPage.status && axPage.message != FirstRun.lossLine([.accessibility]),
          "own page: its own line, once")
    // Gained here and lost elsewhere in one reading: one line with both.
    var mixed = FirstRun(permissions: snap(true, false, true), resuming: FirstRunSaved(page: "accessibility", outcomes: [:]))
    let both = mixed.observe(snap(false, true, true))
    let spoken = both.compactMap { effect -> String? in if case .speak(let text) = effect { return text }; return nil }
    check(spoken.count == 1 && spoken[0].hasPrefix("Allowed.") && spoken[0].hasSuffix(FirstRun.lossLine([.microphone, .speech]) ?? "!"),
          "a gain and a loss together are one line: \(spoken)")
    // Two at once are named together.
    check(FirstRun.lossLine([.accessibility, .screenRecording]) ==
          "Accessibility and Screen Recording are no longer allowed for Proxa. You can allow them again in System Settings, Privacy and Security.",
          "two losses in one line")
    check(FirstRun.lossLine([]) == nil, "nothing lost, nothing said")
    // A sleep or lock during the Stop demo: not scored, back to the start, nothing about Stop said.
    var demo = FirstRun(permissions: snap(true, true, true), resuming: FirstRunSaved(page: "stopPractice", outcomes: [:]))
    _ = demo.press(.startPractice)
    check(demo.stop.demoRunning, "the demo is counting")
    demo.sessionInterrupted()
    check(!demo.stop.demoRunning && demo.capture == nil && demo.page == .stopPractice, "the demo is back at its start")
    check(demo.message == demo.spoken && !demo.message.contains("Stop worked"), "the page's own words, not Stop feedback")
}

private func checkMarkFrameRate() {
    typealias M = MarkFrameRate
    var seen = 0
    for activity in [M.Activity.idle, .moving, .settled] {
        for still in [false, true] {
            for visible in [false, true] {
                for locked in [false, true] {
                    for asleep in [false, true] {
                        for low in [false, true] {
                            let facts = M.Facts(activity: activity, still: still, visible: visible, screenLocked: locked,
                                                displaysAsleep: asleep, lowPower: low)
                            let got = M.schedule(facts)
                            let unseen = !visible || locked || asleep
                            if still || activity == .settled { check(got == .still, "Reduce Motion and settled states stay still") }
                            if unseen { check(got == .still, "nothing moves while nobody can see it \(facts)") }
                            if activity == .idle {
                                if !still && !unseen && !low { check(got == .every(M.idleInterval), "idle is slow") }
                                if low { check(got == .still, "idle in Low Power Mode is still") }
                                if case .every(let seconds) = got { check(seconds >= 1.0 / 15 - 0.0001, "idle never redraws faster than 15 a second") }
                            }
                            if activity == .moving && !still && !unseen {
                                check(got == .every(low ? M.lowPowerMovingInterval : M.movingInterval), "a working state keeps moving")
                            }
                            seen += 1
                        }
                    }
                }
            }
        }
    }
    check(seen == 96, "every mark combination checked")
    check(M.idleInterval >= 1.0 / 15 - 0.0001 && M.idleInterval <= 1.0 / 12 + 0.0001, "idle is about 12 to 15 frames a second")
    check(M.Schedule.still.paused && !M.Schedule.every(0.1).paused && M.Schedule.every(0.1).interval == 0.1, "schedule values")
}

private func checkGazePace() {
    let active = 0.05
    for paused in [false, true] {
        for locked in [false, true] {
            for asleep in [false, true] {
                let got = GazePace.interval(paused: paused, screenLocked: locked, displaysAsleep: asleep, active: active)
                check(got == (paused || locked || asleep ? 1.0 : active), "dwell ticks once a second while paused, locked or asleep")
            }
        }
    }
    // The private-window answer fails closed.
    let chrome = "com.google.Chrome"
    let install = PrivateWindow.Install(version: PrivateWindow.chromium["chrome"]?.version, locales: PrivateWindow.chromiumLocales("chrome"))
    let key = WindowPrivacyCache.Key(pid: 70, window: 1234)
    var cache = WindowPrivacyCache()
    _ = cache.store(key, bundle: chrome, verdict: PrivateWindow.Verdict(signal: .unknown, sources: [:], complete: true), install: install, read: true, at: 100)
    let kept = cache.lookup(key, bundle: chrome, at: 101)
    let plain = WindowPrivacyCache.Fresh(privateFlag: nil, incognitoFlag: nil, title: "Example Domain - Google Chrome")
    check(kept != nil, "the fixture keeps a verdict")
    check(GazePace.mayRead(browser: true, kept: kept, fresh: plain, fullRead: nil), "a kept ordinary verdict and a plain fresh read may read")
    check(!GazePace.mayRead(browser: true, kept: nil, fresh: plain, fullRead: true), "a missing verdict refuses, whatever else says")
    check(!GazePace.mayRead(browser: true, kept: cache.lookup(key, bundle: chrome, at: 100 + WindowPrivacyCache.lifetime + 1),
                            fresh: plain, fullRead: true), "a stale verdict refuses")
    check(!GazePace.mayRead(browser: true, kept: kept, fresh: nil, fullRead: true), "no fresh read refuses")
    var failed = plain
    failed.read = false
    check(!GazePace.mayRead(browser: true, kept: kept, fresh: failed, fullRead: nil), "a fresh read that failed refuses")
    check(!GazePace.mayRead(browser: true, kept: kept, fresh: .init(title: "Example (Incognito)"), fullRead: nil), "a private title refuses")
    check(!GazePace.mayRead(browser: true, kept: kept, fresh: .init(privateFlag: nil, incognitoFlag: true), fullRead: nil), "an incognito flag refuses")
    check(GazePace.mayRead(browser: false, kept: nil, fresh: nil, fullRead: true), "another app reads on its own full answer")
    check(!GazePace.mayRead(browser: false, kept: nil, fresh: nil, fullRead: false), "a private answer refuses")
    check(!GazePace.mayRead(browser: false, kept: kept, fresh: plain, fullRead: nil), "a missing full answer refuses")
}

/// Feeds the gate `seconds` of one level in 20 millisecond buffers, returning the events and the clock.
private func feed(_ gate: inout WakeLevelGate, level: Double, seconds: Double, from start: Double) -> (events: [WakeLevelGate.Event], end: Double) {
    var time = start
    var events: [WakeLevelGate.Event] = []
    let step = 0.02
    var left = seconds
    while left > 0.0001 {
        time += step
        left -= step
        let event = gate.sample(level: level, duration: step, at: time)
        if event != .none { events.append(event) }
    }
    return (events, time)
}

private func checkWakeLevelGate() {
    check(WakeLevelGate.decibels(rms: 1) == 0 && abs(WakeLevelGate.decibels(rms: 0.1) + 20) < 0.0001, "decibels")
    check(WakeLevelGate.decibels(rms: 0) == WakeLevelGate.silence && WakeLevelGate.decibels(rms: .nan) == WakeLevelGate.silence &&
          WakeLevelGate.decibels(rms: -1) == WakeLevelGate.silence, "silence and broken values")
    // Onset: a quiet room, then speech well above it.
    var gate = WakeLevelGate(seed: -55)
    var step = feed(&gate, level: -55, seconds: 10, from: 0)
    check(!step.events.contains(.opened) && !gate.open, "a steady quiet room closes the gate after the grace and never opens it")
    check(abs(gate.ambient + 55) < 0.5, "the background settles on the room's level")
    step = feed(&gate, level: -30, seconds: 0.2, from: step.end)
    check(step.events == [.opened] && gate.open, "speech above the background opens the gate once")
    // Held open between words, closed after the hold.
    step = feed(&gate, level: -55, seconds: 1.0, from: step.end)
    check(step.events.isEmpty && gate.open, "a short pause keeps the gate open")
    step = feed(&gate, level: -55, seconds: 1.0, from: step.end)
    check(step.events == [.closed] && !gate.open, "it closes after the hold")
    // A small rise is not an onset.
    step = feed(&gate, level: -50, seconds: 2, from: step.end)
    check(step.events.isEmpty, "a rise smaller than the margin is not an onset")
    // Ambient tracking: a louder room becomes the background, slowly.
    var room = WakeLevelGate(seed: -60)
    var t = feed(&room, level: -60, seconds: 5, from: 0).end
    t = feed(&room, level: -54, seconds: 1, from: t).end
    check(room.ambient > -60 && room.ambient < -54, "the background rises slowly")
    t = feed(&room, level: -54, seconds: 30, from: t).end
    check(abs(room.ambient + 54) < 0.5, "and settles on a new steady level")
    t = feed(&room, level: -64, seconds: 3, from: t).end
    check(abs(room.ambient + 64) < 0.5, "a quieter room is followed quickly")
    // A noise that starts and stays: open, then the background catches up and the gate closes.
    var fan = WakeLevelGate(seed: -60)
    t = feed(&fan, level: -60, seconds: 5, from: 0).end
    let opened = feed(&fan, level: -45, seconds: 0.1, from: t)
    check(opened.events == [.opened], "a new noise opens the gate")
    let later = feed(&fan, level: -45, seconds: 120, from: opened.end)
    check(later.events.contains(.closed) && !fan.open, "a steady noise becomes the background and the gate closes")
    // Nothing below the floor is an onset, even from digital silence.
    var silent = WakeLevelGate(seed: WakeLevelGate.silence)
    t = feed(&silent, level: WakeLevelGate.silence, seconds: 4, from: 0).end
    check(feed(&silent, level: -80, seconds: 0.5, from: t).events.isEmpty, "a rise that stays below the floor is not an onset")
    // A clock that goes backwards keeps the gate open.
    var back = WakeLevelGate(seed: -60)
    t = feed(&back, level: -60, seconds: 3, from: 100).end
    t = feed(&back, level: -30, seconds: 0.1, from: t).end
    check(back.sample(level: -60, duration: 0.02, at: 50) == .none && back.open, "a clock that went backwards keeps it open")
    // Broken values do not crash or open.
    var broken = WakeLevelGate(seed: -60)
    _ = broken.sample(level: -60, duration: 0.02, at: 1)
    check(broken.sample(level: .nan, duration: .infinity, at: 1.02) == .none, "a broken level or duration is ignored")
    // No background known: open from the start for the grace, so speech already under way is heard.
    var unseeded = WakeLevelGate()
    check(unseeded.open && !unseeded.hasReading, "a new gate with no background starts open")
    var run = feed(&unseeded, level: -35, seconds: 2, from: 0)
    check(unseeded.open && !run.events.contains(.closed), "two seconds of speech at -35 dB after a rebuild keep it open")
    run = feed(&unseeded, level: -60, seconds: 3, from: run.end)
    check(!unseeded.open && run.events == [.closed], "after the grace and the hold it closes on a quiet room")
    run = feed(&unseeded, level: -60, seconds: 3, from: run.end)
    check(feed(&unseeded, level: -35, seconds: 0.2, from: run.end).events == [.opened], "and opens again for speech")
    // Carried across a rebuild: the old background seeds the new gate, which still starts open for the grace.
    var rebuilt = WakeLevelGate(seed: unseeded.ambient)
    check(rebuilt.open && rebuilt.hasReading && abs(rebuilt.ambient - unseeded.ambient) < 0.0001, "a seeded gate starts open on that background")
    var settle = feed(&rebuilt, level: -60, seconds: 4, from: 500)
    check(!rebuilt.open && settle.events == [.closed], "a seeded gate closes after the grace in a quiet room")
    check(feed(&rebuilt, level: -35, seconds: 0.2, from: settle.end).events == [.opened], "speech after a seeded rebuild opens it")
    check(!WakeLevelGate(seed: .nan).hasReading, "a broken seed counts as none")
    // The reviewer's probe: a stale loud background (-20 dB) and then speech at -34 dB. Open throughout.
    var stale = WakeLevelGate(seed: -20)
    settle = feed(&stale, level: -34, seconds: 3, from: 0)
    check(stale.open && !settle.events.contains(.closed), "a loud stale seed never keeps speech out: open for all 3 seconds")
    // Only a background measured moments ago is carried.
    check(WakeLevelGate.seed(ambient: -50, measuredAt: 10, now: 12) == -50, "a background two seconds old is carried")
    check(WakeLevelGate.seed(ambient: -50, measuredAt: 10, now: 10 + WakeLevelGate.seedFreshness + 0.1) == nil, "an old background is not")
    check(WakeLevelGate.seed(ambient: -50, measuredAt: 10, now: 9) == nil, "a clock that went backwards carries nothing")
    check(WakeLevelGate.seed(ambient: nil, measuredAt: 10, now: 11) == nil && WakeLevelGate.seed(ambient: -50, measuredAt: nil, now: 11) == nil,
          "nothing measured carries nothing")
    // The Stop rule the level gate follows is the wake gate's own.
    var wake = WakeGate()
    check(!wake.stopCanAct(at: 10, busy: false, asleep: false), "idle and quiet: Stop has nothing to act on")
    check(wake.stopCanAct(at: 10, busy: true, asleep: false) && wake.stopCanAct(at: 10, busy: false, asleep: true), "busy or asleep: Stop acts")
    wake.proxaSpeech(true, at: 10)
    check(wake.stopCanAct(at: 11, busy: false, asleep: false), "while Proxa speaks Stop acts")
    wake.proxaSpeech(false, at: 12)
    check(wake.stopCanAct(at: 12.5, busy: false, asleep: false), "inside the echo tail Stop acts")
    check(!wake.stopCanAct(at: 13.5, busy: false, asleep: false), "after the echo tail it does not")
    // Never gates Stop, and with the switch off nothing is gated.
    for switchOn in [false, true] {
        for stop in [false, true] {
            for open in [false, true] {
                let may = WakeLevelGate.mayStartTask(switchOn: switchOn, stopMatters: stop, levelOpen: open)
                check(may == (!switchOn || stop || open), "a task starts unless the switch is on, Stop cannot matter and the room is quiet")
                if stop { check(may, "Stop is never gated") }
                if !switchOn { check(may, "the switch off gates nothing") }
            }
        }
    }
}

private func checkWakePreRoll() {
    var roll = WakePreRoll<Int>(keep: 0.6)
    for index in 0..<100 { roll.append(index, seconds: 0.02) }
    check(roll.seconds >= 0.6 - 0.0001 && roll.seconds < 0.62 + 0.0001, "the pre-roll keeps at least 0.6 seconds and little more")
    check(roll.items.last == 99 && roll.items.first == 100 - roll.items.count, "oldest first, newest last, in order")
    check(roll.items.count >= 30, "at least 30 buffers of 20 milliseconds")
    let drained = roll.drain()
    check(drained.count >= 30 && roll.items.isEmpty && roll.seconds == 0, "draining hands everything over and empties it")
    var short = WakePreRoll<Int>(keep: 0.1)
    check(short.keep >= 0.5, "never less than half a second")
    for index in 0..<10 { short.append(index, seconds: 0.1) }
    check(short.seconds >= 0.5 - 0.0001, "a short setting still keeps half a second")
    var one = WakePreRoll<Int>(keep: 0.5)
    one.append(1, seconds: 2)
    check(one.items == [1], "one long piece is kept whole")
    one.append(2, seconds: .nan)
    check(one.seconds == 2, "a broken length counts as nothing")
    check(WakeLevelGate().preRoll >= 0.5, "the gate's pre-roll is at least half a second")
    // Held from an onset until a task takes it: nothing trimmed, up to the cap.
    var held = WakePreRoll<Int>(keep: 0.6)
    for index in 0..<30 { held.append(index, seconds: 0.064) }
    for index in 30..<45 { held.append(index, seconds: 0.064, hold: true) }
    check(held.items.count >= 15 + 9 && held.items.last == 44, "holding keeps everything since the onset and the pre-roll before it")
    for index in 45..<200 { held.append(index, seconds: 0.064, hold: true) }
    check(held.seconds <= held.cap + 0.0001 && held.seconds > held.cap - 0.07 && held.items.last == 199, "holding never passes the cap")
    check(WakePreRoll<Int>(keep: 0.6, cap: 0.1).cap >= 0.6, "the cap is never below what is kept")
    held.trim()
    check(held.seconds >= 0.6 - 0.0001 && held.seconds < 0.7 && held.items.last == 199, "trimming goes back to the normal pre-roll, newest kept")
}

private func checkWakeQuietSwitch() {
    let flag = ExperimentalFlags.flag(WakeLevelGate.key)
    check(flag != nil && flag?.parent == "proxa.wake.listen" && flag?.acts == false, "the quiet room switch is a child of Always listen")
    check(flag?.title == "Save power when the room is quiet", "its title")
    check(flag?.risk.contains("not been tested with real microphones") == true && flag?.risk.contains("does not hear it") == true,
          "the risk says it is untested and may miss a quiet wake word")
    check(flag?.summary.contains("Proxa stop is never held back there") == true && flag?.summary.contains("never kept") == true,
          "the summary says where Stop is never gated and that no sound is kept")
    check(flag?.summary.contains("While Proxa works on a task Always listen is paused, with or without this switch") == true &&
          flag?.summary.contains("its own Stop listener") == true && !(flag?.summary.contains("working or speaking it listens") ?? true),
          "the summary does not claim the wake listener hears Stop during work")
    check(flag?.summary.contains("Normally about half a second") == true && flag?.summary.contains("up to three seconds is held") == true,
          "the summary says how much sound is held: about 0.6 seconds, up to 3 while a task is opening")
    let defaults = UserDefaults(suiteName: "proxa.quiet.test." + UUID().uuidString)!
    check(!ExperimentalFlags.effective(WakeLevelGate.key, defaults), "off by default")
    defaults.set(true, forKey: WakeLevelGate.key)
    check(!ExperimentalFlags.effective(WakeLevelGate.key, defaults), "on alone it does nothing without Always listen")
    defaults.set(true, forKey: "proxa.wake.listen")
    check(ExperimentalFlags.effective(WakeLevelGate.key, defaults), "on with Always listen")
}
