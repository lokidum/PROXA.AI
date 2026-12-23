import Foundation

/// Review cards by keyboard and their timing, failure reasons heard before "Ready", plain Escape on sheets and
/// windows, switch names in help, rail hit targets and the number badges. Pure values and source pins only.
func checkAccessSurface() {
    checkReviewCardKeys()
    checkReviewCardSources()
    checkReRead()
    checkCueTurn()
    checkEscapeRoute()
    checkHelpSwitchNames()
    checkRailTargets()
    checkNumberBadges()
}

private func source(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }

private func noLongDashes(_ text: String, _ name: String) {
    check(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "no long dashes: " + name)
}

// MARK: 1. Review cards

private func checkReviewCardKeys() {
    typealias K = ReviewCardKeys
    typealias M = ReviewCardKeys.Mods
    let t0: TimeInterval = 1000
    let none: M = []
    // The flags AppKit really sends: arrows carry function and numeric pad; Shift Tab carries shift.
    let arrow: M = [.function, .numericPad]
    check(M.function.rawValue == 1 << 23 && M.numericPad.rawValue == 1 << 21 && M.shift.rawValue == 1 << 17 && M.command.rawValue == 1 << 20,
          "the flags have AppKit's raw values")
    check(K(opened: t0) != nil && K(opened: .nan) == nil && K(opened: t0, window: 8) == nil, "a card always gets at least 30 seconds")
    guard let fresh = K(opened: t0) else { return }
    check(fresh.deadline == t0 + 30 && K.window >= 30, "the deadline is 30 seconds from when the card shows")
    check(fresh.selected == .cancel, "Cancel is selected first")
    check(!fresh.expired(now: t0 + 29.9) && fresh.expired(now: t0 + 30), "expires at 30 seconds, not before")

    // A task that ends sooner caps the card, and says how long; too little time shows no card.
    check(K(opened: t0, cap: 12)?.deadline == t0 + 12 && K(opened: t0, cap: 90)?.deadline == t0 + 30, "a routine's own end caps the card")
    check(K(opened: t0, cap: 4) == nil && K(opened: t0, cap: .nan) == nil, "no card when the task has under 5 seconds left")
    check(K.timeLine(12.7) == "You have 12 seconds to answer." && K.timeLine(30) == nil, "the card says how long it has when under 30 seconds")

    func press(_ card: inout K, _ key: K.Key, _ at: TimeInterval, mods: M = [], repeating: Bool = false) -> K.Outcome {
        card.key(key, down: true, repeating: repeating, mods: mods, timestamp: t0 + at, now: t0 + at)
    }

    // In the first second, Return and Space do nothing at all: not Cancel either.
    for key in [K.Key.returnKey, .space] {
        var card = fresh
        check(press(&card, key, 0.1) == .consume && !card.answered, "a press in the first second does nothing at all")
        check(press(&card, key, 1.2) == .answer(false), "after the first second, a press on Cancel declines")
        check(card.answered && press(&card, key, 1.5) == .consume, "a card answers once")
    }

    // Moving to Continue, then the rules for the press.
    struct Row { let name: String; let moveAt: TimeInterval; let pressAt: TimeInterval; let repeating: Bool; let mods: M; let want: K.Outcome }
    let rows = [
        Row(name: "Return a moment after the card shows does nothing", moveAt: 0.2, pressAt: 0.5, repeating: false, mods: none, want: .consume),
        Row(name: "Return after the selection rested approves", moveAt: 0.4, pressAt: 1.2, repeating: false, mods: none, want: .answer(true)),
        Row(name: "Return too soon after the move is not ready", moveAt: 1.0, pressAt: 1.5, repeating: false, mods: none, want: .tooSoon),
        Row(name: "a repeating Return answers nothing", moveAt: 0.4, pressAt: 1.5, repeating: true, mods: none, want: .consume),
        Row(name: "Command Return answers nothing", moveAt: 0.4, pressAt: 1.5, repeating: false, mods: .command, want: .consume),
        Row(name: "Caps Lock does not count", moveAt: 0.2, pressAt: 1.5, repeating: false, mods: .capsLock, want: .answer(true)),
        Row(name: "exactly a second, after 0.7 s of rest, approves", moveAt: 0.3, pressAt: 1.0, repeating: false, mods: none, want: .answer(true)),
        Row(name: "a press stamped at the move answers nothing", moveAt: 1.5, pressAt: 1.5, repeating: false, mods: none, want: .consume),
        Row(name: "after the deadline nothing answers", moveAt: 0.4, pressAt: 30.0, repeating: false, mods: none, want: .consume)
    ]
    for row in rows {
        for key in [K.Key.returnKey, .space] {
            var card = fresh
            check(press(&card, .tab, row.moveAt) == .moved(.proceed), "Tab moves to Continue: " + row.name)
            check(press(&card, key, row.pressAt, mods: row.mods, repeating: row.repeating) == row.want, row.name)
        }
    }

    // The reviewer's case: Tab at 1.00 s then Space at 1.05 s never approves.
    var quick = fresh
    _ = press(&quick, .tab, 1.00)
    check(press(&quick, .space, 1.05) == .tooSoon && !quick.answered, "Tab then Space in typing rhythm never approves")

    // Arrows with the flags AppKit sends move the selection; Shift Tab with shift moves it back.
    var card = fresh
    check(press(&card, .right, 2.0, mods: arrow) == .moved(.proceed), "the right arrow, as AppKit sends it, moves")
    check(press(&card, .left, 2.1, mods: arrow) == .moved(.cancel), "the left arrow, as AppKit sends it, moves")
    check(press(&card, .backTab, 2.2, mods: .shift) == .moved(.proceed), "Shift Tab moves")
    check(press(&card, .right, 2.3, mods: arrow.union(.command)) != .moved(.cancel), "Command arrow is not a move")
    check(card.selected == .cancel, "a modified move puts the selection back on Cancel")
    check(press(&card, .tab, 2.4, mods: .command) == .typing(first: false), "Command Tab is not a move")

    // Typing: any other key puts the selection back on Cancel, restarts the wait, and is said once.
    var typed = fresh
    _ = press(&typed, .tab, 2.0)
    check(press(&typed, .other, 3.0) == .typing(first: true) && typed.selected == .cancel, "a typed key puts the selection back on Cancel")
    check(press(&typed, .other, 3.1) == .typing(first: false), "typing is said once per card")
    check(press(&typed, .tab, 3.2) == .moved(.cancel) && typed.selected == .cancel, "a Tab inside the quiet second after typing is typing too")
    check(press(&typed, .returnKey, 3.95) == .notYet(say: true), "Return within a second of a key does nothing, and says to wait")
    check(press(&typed, .returnKey, 4.2) == .notYet(say: false), "the wait line is not repeated straight away")
    check(press(&typed, .tab, 5.3) == .moved(.proceed), "a Tab after a pause is deliberate")
    check(press(&typed, .returnKey, 6.1) == .answer(true), "a deliberate Return after resting approves")

    // The second review's cases.
    func run(_ keys: [(K.Key, TimeInterval)], mods extra: M = []) -> [K.Outcome] {
        var card = fresh
        return keys.map { key, at in press(&card, key, at, mods: (key == .left || key == .right) ? arrow : (key == .returnKey ? extra : [])) }
    }
    // Form filling: 8 letters 150 ms apart, Tab 150 ms later, then Return after a pause of 0.85 to 1.2 s.
    for pause in [0.85, 0.9, 0.95, 1.0, 1.05, 1.2] {
        var keys: [(K.Key, TimeInterval)] = (0..<8).map { (.other, 1.0 + Double($0) * 0.15) }
        let tab = 1.0 + 8 * 0.15
        keys.append((.tab, tab))
        keys.append((.returnKey, tab + pause))
        check(!run(keys).contains(.answer(true)), "typing, Tab, then a pause of \(pause) s never approves")
        keys[keys.count - 1] = (.space, tab + pause)
        check(!run(keys).contains(.answer(true)), "typing, Tab, then Space after \(pause) s never approves")
    }
    // A deliberate Tab, a wait and Return still approves, by Tab or an arrow, and from the moment the card opens.
    check(run([(.tab, 2), (.returnKey, 3)]).last == .answer(true), "Tab, wait, Return approves")
    check(run([(.right, 2), (.space, 3)]).last == .answer(true), "right arrow, wait, Space approves")
    check(run([(.tab, 0), (.returnKey, 1.0)]).last == .answer(true), "Tab as the card opens, Return at one second approves")
    // A slow keyboard user who presses Return too soon and then every 0.8 s is told to wait, and approves by waiting.
    var slowKeys: [(K.Key, TimeInterval)] = [(.tab, 2), (.returnKey, 2.5)]
    for i in 1...10 { slowKeys.append((.returnKey, 2.5 + Double(i) * 0.8)) }
    let slow = run(slowKeys)
    check(slow[1] == .tooSoon && !slow.contains(.answer(true)) && !slow.contains(.consume), "a slow Return is never silent and never approves early")
    let spoken = slow.filter { $0 == .notYet(say: true) }.count
    check(spoken >= 2 && spoken <= 4, "the wait line is said, at most once every 3 seconds: \(spoken)")
    slowKeys.append((.returnKey, 2.5 + 10 * 0.8 + 1.2))
    check(run(slowKeys).last == .answer(true), "after waiting, one Return approves")
    // Keypad Enter is Return with the numeric pad flag.
    check(run([(.tab, 2), (.returnKey, 4)], mods: .numericPad).last == .answer(true), "keypad Enter approves")
    check(K.bare(.returnKey, .numericPad) && !K.bare(.space, .numericPad) && !K.bare(.tab, .numericPad), "only Return ignores the keypad flag")
    var escape = fresh
    check(press(&escape, .escape, 2.0) == .consume && escape.selected == .cancel, "Escape is kept and answers nothing on the card")

    // Realistic typing bursts: every order of Tab, Space and Return, with letters, keys 80 to 150 ms apart, never approve.
    let pieces: [K.Key] = [.tab, .space, .returnKey]
    let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
    let gaps: [TimeInterval] = [0.08, 0.1, 0.12, 0.15]
    var bursts = 0
    for start in [0.0, 0.5, 1.0, 2.0, 7.0] {
        for order in orders {
            for gap in gaps {
                for letters in 0...3 {
                    for doubled in [false, true] {
                        var burst = fresh
                        var at = start
                        var approved = false
                        var keys: [K.Key] = Array(repeating: .other, count: letters)
                        for i in order { keys.append(pieces[i]); if doubled { keys.append(pieces[i]) } }
                        keys += [.other, .tab, .space, .other, .returnKey, .tab, .returnKey]
                        for key in keys {
                            if press(&burst, key, at) == .answer(true) { approved = true }
                            at += gap
                        }
                        check(!approved, "a typing burst never approves: start \(start) order \(order) gap \(gap)")
                        bursts += 1
                    }
                }
            }
        }
    }
    check(bursts == 5 * 6 * 4 * 4 * 2, "every typing burst checked")

    // A key queued before the card showed, and a key up, answer nothing.
    var queued = fresh
    check(queued.key(.returnKey, down: true, repeating: false, mods: none, timestamp: t0 - 0.01, now: t0 + 0.01) == .consume,
          "a key queued before the card showed answers nothing")
    check(queued.key(.returnKey, down: false, repeating: false, mods: none, timestamp: t0 + 2, now: t0 + 2) == .consume, "a key up answers nothing")
    _ = queued.key(.tab, down: true, repeating: false, mods: none, timestamp: t0 + 2.0, now: t0 + 2.05)
    check(queued.key(.returnKey, down: true, repeating: false, mods: none, timestamp: t0 + 1.9, now: t0 + 2.1) == .consume,
          "a Return pressed before the move answers nothing")

    // Clicks and Accessibility presses.
    var click = fresh
    check(click.press(proceed: true, now: t0 + 0.3) == .tooSoon && !click.answered, "Continue inside the first second is too soon")
    check(click.press(proceed: true, now: t0 + 1.1) == .answer(true), "Continue after a second approves")
    var cancel = fresh
    check(cancel.press(proceed: false, now: t0 + 0.01) == .answer(false), "a click on Cancel is never too soon")
    var late = fresh
    check(late.press(proceed: true, now: t0 + 30) == .consume && late.press(proceed: false, now: t0 + 31) == .consume, "nothing after the deadline")

    // Wording.
    check(K.timedOut == "The card timed out. Nothing was done." && K.cancelledLine == "Cancelled. Nothing was done.", "the timeout and cancel lines")
    check(K.typingLine == "Your typing was paused. A review card has the keyboard.", "the typing line")
    check(K.waitLine == "Not yet. Wait a moment, then press Return once.", "the wait line")
    for line in [K.timedOut, K.cancelledLine, K.typingLine, K.waitLine, K.tooSoonLine, K.keysLine, ReRead.changedLine, ReRead.tooLateLine,
                 ReRead.outOfTimeLine, ReRead.renewLead, ReRead.againLine, ReRead.uncheckableLine, ReRead.noTimeLine] {
        check(!line.contains("Stopped"), "a card never says Stopped: " + line)
        noLongDashes(line, line)
    }
    let said = K.announcement(title: "Quit this app?", detail: "Quit TextEdit")
    check(said == "Review card. Quit this app? Quit TextEdit. " + K.keysLine, "the announcement says the title, what happens and the keys")
    let long = K.announcement(title: "Insert this text?", detail: String(repeating: "a", count: 400))
    check(long.contains(String(repeating: "a", count: 240) + "…") && !long.contains(String(repeating: "a", count: 241)), "the announcement is bounded")
    check(K.scanAnnouncement(title: "Press this control?", detail: "Press Save.").hasPrefix("Review card. Press this control? Press Save. "),
          "the switch-scanned card says the same title and detail")
    check(K.keysLine.contains("Cancel is selected") && K.keysLine.contains("Escape is Stop"), "the keys line says what Escape does")
}

private func checkReviewCardSources() {
    let review = source("apps/macos/AgentReview.swift")
    check(!review.contains("keyboardShortcut(.defaultAction)") && !review.contains("keyboardShortcut(.return"),
          "pin: no button on a review card is the default")
    check(review.contains("window.orderFrontRegardless()\n                    window.makeKey()"), "pin: every card is made key, the same way as the switch-scanned card")
    check(!review.contains("NSApp.activate"), "pin: a card never activates Proxa, so the step's app stays in front")
    check(review.contains("ReviewCardKeys.announcement(title:title,detail:detail)") && review.contains("ReviewCardKeys.scanAnnouncement"),
          "pin: every card is announced with its title and what will happen")
    check(review.contains("ReviewCardKeys(opened:opened,cap:cap,lease:lease,answerTime:answerTime)") && review.contains("ContinuousClock.now.advanced(by:.seconds(wait))"),
          "pin: the card's time counts from when it shows, capped by the task's end")
    check(review.contains("self?.finish(.timedOut)") && !review.contains("Self.say(ReviewCardKeys.timedOut"),
          "pin: the card itself never says the timeout, so it is said once, by the caller")
    check(review.contains("ReviewCardKeys.Mods(rawValue:event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)")
          && !review.contains("intersection([.command,.option,.control,.shift,.function]).isEmpty"),
          "pin: the card passes AppKit's real flags, so arrows move")
    check(review.contains("if first { Self.say(ReviewCardKeys.typingLine,.high) }"), "pin: typing is said once per card")
    check(review.contains("closing?.orderOut(nil)") && review.range(of: "closing?.orderOut(nil)")!.lowerBound < review.range(of: "answer?.resume(returning:outcome)")!.lowerBound,
          "pin: the card is gone before the step goes on, so no press lands in it")
    check(review.contains("highlight.stop = .cancel"), "pin: Cancel is shown selected first")
    let executor = source("apps/macos/AgentExecutor.swift")
    check(executor.contains("var deadline = screen.takenAt.advanced(by:.seconds(8))"), "pin: the snapshot window for the recheck is unchanged")
    check(executor.contains("permit.consume(fresh,active:MacWorkspace().active,evidence:evidence,reviewed:reviewed)"), "pin: the recheck still consumes the permit")
    check(executor.contains("case .timedOut: return ReviewCardKeys.timedOut") && executor.contains("if answer == .timedOut { return gate.accepts(token) ? .timedOut : .cancelled }"),
          "pin: a timed-out card is told as a timeout, never Stopped")
    check(executor.contains("case .declined: return ReviewCardKeys.cancelledLine") && executor.contains("if answer == .declined { return gate.accepts(token) ? .declined : .cancelled }"),
          "pin: a cancelled card says Cancelled. Nothing was done., never Stopped")
    check(((try? String(contentsOfFile:"apps/macos/AgentReview.swift",encoding:.utf8)) ?? "").contains("limit:Duration = .milliseconds(250)"), "pin: the wait for a closed card to go is a quarter of a second at most")
    check(executor.contains("switch ReRead.next(now:.now,takenAt:screen.takenAt,rereads:refreshes,looked:fresh.takenAt,own:own,until:sourceUntil)")
          && executor.contains("guard !watch.dirty else { refusal = ReRead.changedLine; return .refused }")
          && executor.contains("guard !renewed else { refusal = ReRead.againLine; return .refused }")
          && executor.contains("approval = Approval(token:token,step:step,screen:screen,detail:prompt,field:field?.stamp,pinned:pinned,renew:own,values:values)")
          && executor.contains("approval = seen\n                    return .refused"),
          "pin: a late approval checks the watch, renews at most once, and is never simply acted on")
    check(executor.contains("let mode:ReRead.Mode = approved.renew ? .renew : .act") && executor.contains("noCard:noCard,renewed:true,stopToken:approved.token,before:approved)"),
          "pin: a step that matters on its own gets a fresh card, never a silent act")
    check(executor.contains("let ownTier = risk") && executor.contains("ReRead.ownConsequential(step.op,ownTier:ownTier"),
          "pin: the step's own tier decides renewal, not the source's card rule")
    let routine = source("apps/macos/RoutineFlow.swift")
    check(routine.contains("review.askRoutine(detail:text,until:until)") && routine.contains("ReviewCardKeys.timedOut")
          && routine.contains("ReviewCardKeys.cancelledLine"), "pin: the routine card is capped by the routine's end and says timeout or cancel")
    check(source("apps/macos/AgentLoop.swift").contains("case .timedOut, .declined:"), "pin: the plan loop says a card timed out or was cancelled")
    check(!source("core/ReviewCardKeys.swift").contains("Date()"), "the card rules read no clock of their own")
}

// MARK: 2. Failure reasons

private func checkCueTurn() {
    typealias C = CueTurn
    let reason = C.Cue(text: "Focus a supported window and repeat", kind: .failure)
    let spoken = C.Cue(text: "I can’t find that app.", kind: .status)
    let late = C.Cue(text: ReRead.changedLine, kind: .failure)
    let progress = C.Cue(text: "Opening Safari", kind: .progress)
    // Failure lines with none of the old failure words, from the second review.
    let notChrome = C.Cue(text: "I read the page in Chrome. Switch to Chrome and say it again.", kind: .failure)
    let saved = C.Cue(text: "That routine was saved in another app or page", kind: .failure)
    struct Row { let name: String; let ready: Bool; let cues: [C.Cue]; let reported: String?; let speaking: Bool; let want: [C.Step] }
    let rows = [
        Row(name: "nothing", ready: false, cues: [], reported: nil, speaking: false, want: []),
        Row(name: "ready alone is as before", ready: true, cues: [], reported: nil, speaking: false, want: [.status("Drive ready")]),
        Row(name: "a reason then ready: the reason first, Ready quietly after", ready: true, cues: [reason], reported: nil,
            speaking: false, want: [.status(reason.text), .quiet("Ready")]),
        Row(name: "a spoken cue then ready", ready: true, cues: [spoken], reported: nil, speaking: false,
            want: [.status(spoken.text), .quiet("Ready")]),
        Row(name: "several failures are each said, in order", ready: true, cues: [reason, saved, spoken], reported: nil, speaking: false,
            want: [.announce(reason.text), .announce(saved.text), .status(spoken.text), .quiet("Ready")]),
        Row(name: "a later cue never erases an earlier failure", ready: false, cues: [late, progress], reported: nil, speaking: false,
            want: [.announce(late.text), .announce(progress.text)]),
        Row(name: "of progress lines only the last is said", ready: false, cues: [progress, C.Cue(text: "Searching", kind: .progress)],
            reported: nil, speaking: false, want: [.announce("Searching")]),
        Row(name: "a failure without failure words is still said", ready: false, cues: [notChrome], reported: nil, speaking: false,
            want: [.announce(notChrome.text)]),
        Row(name: "a spoken cue alone becomes the status", ready: false, cues: [spoken], reported: nil, speaking: false,
            want: [.status(spoken.text)]),
        Row(name: "a line someone else reported in this turn stands, then Ready", ready: true, cues: [], reported: "Draft empty", speaking: false,
            want: [.quiet("Ready")]),
        Row(name: "a cue already reported in this turn is not said twice", ready: true, cues: [reason], reported: reason.text, speaking: false,
            want: [.quiet("Ready")]),
        Row(name: "a repeated refusal is said again", ready: true, cues: [reason], reported: nil, speaking: false,
            want: [.status(reason.text), .quiet("Ready")]),
        Row(name: "progress while reading aloud is not announced", ready: false, cues: [progress], reported: nil, speaking: true, want: []),
        Row(name: "progress while reading aloud, then ready", ready: true, cues: [progress], reported: nil, speaking: true,
            want: [.status("Drive ready")]),
        Row(name: "failures while reading aloud wait for the reading to end, every one", ready: false, cues: [late, notChrome, saved],
            reported: nil, speaking: true,
            want: [.later(late.text, status: false), .later(notChrome.text, status: false), .later(saved.text, status: false)]),
        Row(name: "a status cue while reading aloud is held too", ready: true, cues: [progress, spoken], reported: nil, speaking: true,
            want: [.later(spoken.text, status: true), .quiet("Ready")]),
        Row(name: "an empty cue says nothing", ready: false, cues: [C.Cue(text: "", kind: .failure)], reported: nil, speaking: false, want: [])
    ]
    for row in rows {
        check(C.plan(ready: row.ready, cues: row.cues, reported: row.reported, speaking: row.speaking) == row.want, "cue turn: " + row.name)
    }

    // Property: for every plan, each distinct failure or status cue given (and not already reported) is announced exactly
    // once, none is dropped, they come in the order given, and "Drive ready" never follows a cue.
    let pool = [reason, spoken, late, progress, notChrome, C.Cue(text: ReviewCardKeys.timedOut, kind: .failure),
                C.Cue(text: "Searching", kind: .progress)]
    var plans = 0
    for mask in 0..<(1 << pool.count) {
        let picked = pool.indices.filter { mask & (1 << $0) != 0 }.map { pool[$0] }
        for cues in [picked, picked.reversed(), picked + picked] {
            for ready in [false, true] {
                for speaking in [false, true] {
                    for reported in [nil, cues.first?.text, "Something else"] {
                        let plan = C.plan(ready: ready, cues: cues, reported: reported, speaking: speaking)
                        var said: [String] = []
                        for step in plan {
                            switch step {
                            case .status(let t), .announce(let t), .later(let t, _): said.append(t)
                            case .quiet: break
                            }
                        }
                        var musts: [String] = []
                        for cue in cues where cue.kind != .progress && cue.text != reported && !musts.contains(cue.text) { musts.append(cue.text) }
                        for text in musts {
                            check(said.filter { $0 == text }.count == 1, "a failure is said exactly once: \(mask) \(ready) \(speaking)")
                        }
                        check(said.filter { musts.contains($0) } == musts, "failures are said in order: \(mask)")
                        if said.contains(where: { $0 != C.readyStatus }) || reported != nil {
                            check(!plan.contains(.status("Drive ready")), "no Drive ready after a cue: \(mask)")
                        }
                        if speaking {
                            check(!plan.contains { if case .announce = $0 { return true }; if case .status(let t) = $0 { return t != C.readyStatus }; return false },
                                  "nothing is announced over the reading: \(mask)")
                        }
                        plans += 1
                    }
                }
            }
        }
    }
    check(plans == 128 * 3 * 2 * 2 * 3, "every plan checked")
    check(C.visible(.seconds(2)) == .seconds(4) && C.visible(.seconds(10)) == .seconds(10) && C.visible(.zero) == .seconds(4),
          "a cue stays at least four seconds")
    check(!source("core/CueTurn.swift").contains("isFailure") && !source("core/CueTurn.swift").contains("failureWords"),
          "no failure is guessed from its words")
    let bubble = source("apps/macos/BubbleState.swift")
    check(bubble.contains("let visible = CueTurn.visible(duration)") && bubble.contains("CueTurn.plan("), "pin: every cue goes through the turn plan")
    check(bubble.contains(".announcementRequested") && !bubble.contains("ReadAloud()") && !bubble.contains("AVSpeech"),
          "pin: cues use the accessibility announcement path, never speech")
    check(!bubble.contains("turnCues.removeAll()"), "pin: clearing the bubble never drops a cue the turn will announce")
    check(bubble.contains("told:CueTurn.Kind? = .failure)") && bubble.contains("if let told, !Self.captioning {")
          && bubble.contains("func showCaption("), "pin: a retry cue is a failure by default, and a caption is never announced")
    check(bubble.contains("let reported:String? = status != before ? status : nil") && bubble.contains("case .later(let text,let status): afterReading(text,status:status)"),
          "pin: the status is compared with the start of the turn, and a failure waits for the reading to end")
    check(source("apps/macos/PageReader.swift").contains("BubbleFeedback.asCaption { show(line, announce) }"),
          "pin: every page reader line is a caption")
    check(source("apps/macos/DriveDraft.swift").contains("bubble.showRetryCue(message,told:nil)")
          && source("apps/macos/EmailComposeFlow.swift").contains("bubble.showRetryCue(words, duration: .seconds(8), told: nil)"),
          "pin: a line already set and announced is shown only, so it is said once")
    for (file, line) in [("RoutineFlow.swift", "bubble.showRetryCue(\"Working\",told:.progress)"),
                         ("DriveDraft.swift", "bubble.showRetryCue(\"Working\",told:.progress)"),
                         ("DriveResults.swift", "bubble.showRetryCue(\"Sent to Chrome\",told:.progress)"),
                         ("DrivePairFlow.swift", "bubble.showRetryCue(\"Request sent to Chrome\",told:.progress)"),
                         ("ContextSearchFlow.swift", "told:.progress)")] {
        check(source("apps/macos/" + file).contains(line), "pin: a progress line says so: " + file)
    }
    let session = source("apps/macos/DriveSession.swift")
    check(!session.contains("reportCaptureStatus(\"Drive ready\")") && session.contains("bubble.readyAtTurnEnd()"),
          "pin: Drive ready waits for the end of the turn")
    let drive = source("apps/macos/AgentDrive.swift")
    check(drive.contains("bubble.showRetryCue(text,duration:.seconds(4),told:.status)"), "pin: spokenCue reports through the turn")
}

// MARK: 3. Escape

private func checkEscapeRoute() {
    typealias E = EscapeRoute
    // The full table: every combination of the six facts.
    var seen = 0
    for bits in 0..<64 {
        let option = bits & 1 != 0, other = bits & 2 != 0, repeating = bits & 4 != 0
        let own = bits & 8 != 0, cancels = bits & 16 != 0, running = bits & 32 != 0
        let got = E.route(option: option, otherModifiers: other, repeating: repeating, own: own, cancels: cancels, running: running)
        let want: E
        if other || own { want = .pass }
        else if !option && cancels && !running { want = .window }
        else { want = repeating ? .swallow : .stop }
        check(got == want, "escape route row \(bits)")
        // The safety rules, said directly.
        if option && !other && !own { check(got == .stop || got == .swallow, "Option Escape always stops \(bits)") }
        if running && !other && !own { check(got != .window, "while anything runs, Escape is Stop \(bits)") }
        if got == .window { check(!option && cancels && !running, "only an idle window with its own cancel gets Escape \(bits)") }
        seen += 1
    }
    check(seen == 64, "every combination checked")
    // The cases the audit named.
    check(E.route(option: false, otherModifiers: false, repeating: false, own: false, cancels: true, running: false) == .window,
          "the switch sheet and the update window get plain Escape when idle")
    check(E.route(option: false, otherModifiers: false, repeating: false, own: false, cancels: true, running: true) == .stop,
          "a running task: Stop wins over the sheet")
    check(E.route(option: true, otherModifiers: false, repeating: false, own: false, cancels: true, running: false) == .stop,
          "Option Escape stops even on a sheet")
    check(E.route(option: false, otherModifiers: false, repeating: false, own: false, cancels: false, running: false) == .stop,
          "plain Escape in a window without its own cancel is still Stop")
    noLongDashes(E.text, "escape text")
    let stop = source("apps/macos/Stop.swift")
    check(stop.contains("EscapeRoute.route(") && stop.contains("EscapeTarget.running()") && stop.contains("guard let app = NSApp.delegate as? App else { return true }"),
          "pin: Stop asks the pure route, and an unknown state counts as running")
    check(stop.contains("RegisterEventHotKey(UInt32(key),UInt32(optionKey)"), "pin: the global Option Escape is unchanged")
    let settings = source("apps/macos/ExperimentalSettings.swift")
    check(!settings.contains("Press Return to cancel, or Escape.") && settings.contains("Escape cancels too when Proxa is not busy")
          && settings.contains(".onExitCommand { model.pending = nil }"), "pin: the sheet says exactly what Escape does and cancels on it")
    check(source("apps/macos/UpdateController.swift").contains("panel.identifier = EscapeTarget.identifier"), "pin: the update window has its own cancel")
    let state = source("apps/macos/EscapeState.swift")
    for word in ["model.continuous", "voice.active", "agentWork", "agentExecutor.reviewing", "ReadAloud.speaking", "pointerDriver.active",
                 "firstRun.demoRunning", "if agentHasWork { return true }",
                 "UpdateController.shared.state.active", "numberOverlay.live", "video.exporting"] {
        check(state.contains(word), "pin: running includes " + word)
    }
    checkStopHasWorkMatchesInterrupt(state)
}

/// Everything Stop's `interrupt` (and `stop` and `revokeWork`) in apps/macos/main.swift does, one level into
/// `endDrive`, `resetIsland` and `Desktop.cancel`: every call and every assignment that clears state, side by side with
/// the flag `stopHasWork` checks for it, or the reason it is not work. Anything new there that is not in this table
/// fails, so plain Escape can never close a sheet while Stop still has work.
private func checkStopHasWorkMatchesInterrupt(_ state: String) {
    // Left: what Stop calls or clears. Right: what stopHasWork checks for it, or nil with the reason it is not work.
    let table: [(stop: String, checks: String?, why: String)] = [
        // interrupt, stop and revokeWork: calls.
        ("stopSequence.urgent", "voice.active", "listening"),
        ("agentExecutor.halt", "agentExecutor.busy", "a running or checked step, a late approval or its re-read"),
        ("gaze.cancel", "gaze.dwelling", "a dwell locked on a target, or a dwell press on its way"),
        ("firstRun.stopBegan", "firstRun.capture != nil", "a first run practice capture"),
        ("firstRun.stopEnded", "firstRun.demoRunning", "the setup Stop demo"),
        ("editorSession.cancel", "editorSession.busy", "a Canva lookup, capture or press"),
        ("numberOverlay.end", "numberOverlay.live", "numbers on screen"),
        ("dismissMissionForStop", "AppCycleWatch.shared.missionShowing", "Mission Control opened by a command"),
        ("revokeWork", "dictationInsertion != nil", "queued dictation and email work"),
        ("dictationCapture.cancelAll", "dictationCapture.rewrite != nil", "a dictation rewrite"),
        ("emailFlow.stop", "emailFlow.active", "an email being composed"),
        ("desktop.cancel", "island.windowNumbers != nil || island.searchPID != nil", "Desktop's window and search leases, and its target below"),
        ("MemoryWork.shared.cancelPending", "MemoryWork.shared.working", "saved memory work"),
        ("meetingRecords.endListening", "meetingRecords.listening", "meeting listening"),
        ("wakeListener.stopPressed", "wakeListener.handoffPhase != .idle", "the wake listener handing over"),
        ("pointerDriver.cancel", "pointerDriver.active", "a pointer move or drag"),
        ("stopSequence.menus", "agentExecutor.pointerMac.holding != nil", "a held context menu or drag"),
        ("agentExecutor.cancel", "agentExecutor.pointerMac.holding != nil", "the same"),
        ("stopHeldShortcut", "shortcutHeld()", "the talk key held"),
        ("endDrive", "model.continuous", "Drive, and the rows below"),
        ("cancelRehearsalAudio", "model.guided", "a guided rehearsal"),
        ("finishClosingRehearsal", "model.guided", "the same"),
        ("voice.cancel", "voice.active", "listening"),
        ("cancelCheck", "model.checking", "a check"),
        ("resetIsland", "island.phase != .idle", "the island's work, and the rows below"),
        ("pointLesson.cancel", "pointLesson.busy", "a lesson finding or pointing"),
        ("tutor.clear", "tutor.thinking", "a lesson that is thinking"),
        ("pointer.hideCoach", "pointer.busy", "the coach card"),
        ("pointer.interruptMotion", "pointer.busy", "a pointer flight"),
        ("pointer.hideGrid", "pointer.busy", "the grid"),
        ("stopSequence.updater", "UpdateController.shared.state.active", "an update"),
        ("UpdateController.shared.stop", "UpdateController.shared.state.active", "an update"),
        ("presence.stopPressed", nil, "presence is a standing setting; Stop only settles it"),
        ("SetupGate.stopKeepsUpdate", nil, "reads whether a Stop is setup's practice, to keep a waiting update; it ends nothing"),
        ("WindowPrivacyMemo.clear", nil, "a cache of verdicts, not work"),
        ("interrupt", nil, "Stop itself"),
        ("SpeechOnset", nil, "a reset value"),
        ("PhraseClock", nil, "a reset value"),
        ("phrase", nil, "a reset value"),
        ("DispatchTime.now", nil, "a debug time stamp"),
        ("UUID", nil, "a new ticket or timer"),
        ("reportCaptureStatus", nil, "says Stopped"),
        ("present", nil, "shows the idle panel"),
        ("note", nil, "records the Stop"),
        // interrupt, stop and revokeWork: assignments.
        ("ticket", nil, "a new ticket, set by revokeWork with the work it drops"),
        ("dictationInsertion", "dictationInsertion != nil", "a dictation insertion"),
        ("dictationBinding", "dictationBinding != nil", "the dictation target"),
        ("dictationPending", "dictationPending != nil", "a pending dictation insertion"),
        ("lastRevocation", nil, "a time stamp"),
        ("lastSpeechCancellation", nil, "a debug time stamp"),
        ("onset", nil, "a reset value"),
        ("highlightTurn", nil, "a display flag"),
        ("hasSpeechTarget", nil, "remembers where speech began, not work"),
        ("speechPoint", nil, "the same"),
        ("speechOrigin", nil, "the same"),
        ("speechWindowID", nil, "the same"),
        ("model.editorPrompt", nil, "typed text in a field"),
        ("guideAfterLaunch", nil, "read only when a launch finishes, which island.phase covers"),
        ("model.coachHelp", nil, "a display mode"),
        ("model.simpleGuide", nil, "a display mode"),
        ("model.mode", nil, "a display mode"),
        ("model.driveTopic", nil, "a label"),
        ("model.driveStep", nil, "a counter"),
        ("canvaFollowUp", "canvaFollowUp != nil", "a Canva follow-up waiting for an answer"),
        ("model.drawer", nil, "an open drawer, which has its own close"),
        ("model.input", nil, "typed text in a field"),
        ("model.recovered", nil, "a display flag"),
        ("model.heard", nil, "shown words"),
        ("model.plan", nil, "shown words"),
        ("bubble.stopped", nil, "a display flag"),
        // endDrive.
        ("cancelAgentWork", "agentWork != nil", "agent work"),
        ("guideLoop.cancel", "guideLoop.busy", "a guided lesson running, waiting or parked"),
        ("cancel", nil, "driveTask?.cancel and guidePreparation?.cancel, paired by their assignments"),
        ("canvaArrival.cancel", "canvaArrival.pending != nil", "a Canva arrival being watched"),
        ("cancelObservation", "observationTask != nil", "an action being observed"),
        ("clearSearchOffer", "searchOffer != nil", "a search offer waiting for an answer"),
        ("cancelPair", "pairRun != nil", "a two step pair"),
        ("clearResults", "resultSession.read != nil", "results being read"),
        ("bubble.clearRetryCue", nil, "a shown cue"),
        ("bubble.clearConfirmation", nil, "a shown badge"),
        ("closeApprovalVoice", "model.approvalListening", "listening for an approval"),
        ("cardStop.end", "island.phase != .idle", "the microphone that hears Stop while a card is read, open only while its card is"),
        ("DriveRecovery", nil, "a reset value"),
        ("guidePreparation", "guidePreparation != nil", "a guide being prepared"),
        ("browserGuide", "browserGuide != nil", "a browser guide running"),
        ("model.wordings", nil, "a shown list"),
        ("wordingCapture", "wordingCapture != nil", "a wording capture"),
        ("wordingOnly", nil, "a mode flag"),
        ("draftCapture", "draftCapture != nil", "a draft capture"),
        ("driveDraftHistory", nil, "kept history"),
        ("pendingDriveLaunch", "pendingDriveLaunch != nil", "a launch waiting to run"),
        ("driveTask", "driveTask != nil", "Drive's own task"),
        ("model.continuous", "model.continuous", "Drive"),
        ("island.accessNotice", nil, "a notice"),
        ("island.keyboardNotice", nil, "a notice"),
        ("voice.directSpeech", nil, "a listening setting, covered by voice.active"),
        ("voice.renewSilence", nil, "the same"),
        ("voice.inputLost", nil, "the same"),
        ("voice.recoverEmptyDrive", nil, "the same"),
        ("driveRecovery", nil, "a reset value"),
        // resetIsland.
        ("subtitles.stop", "subtitles.phase", "subtitles"),
        ("video.cancel", "video.busy", "a video"),
        ("stopMeeting", "model.meetingLive", "a meeting capture"),
        ("meetingRecords.discard", "meetingRecords.listening", "a meeting record"),
        ("savedMeetings.clear", nil, "a shown list"),
        ("cancelImage", "island.imageImport != nil", "an image import"),
        ("windowBadges.hide", "island.windowNumbers != nil", "window numbers"),
        ("endNumbers", "island.numbersID != nil", "numbers"),
        ("marker.hide", nil, "a shown marker"),
        ("pageReader.stop", "island.reading", "reading a page"),
        ("speech.stop", "ReadAloud.speaking", "reading aloud"),
        ("bubble.partial", nil, "a display flag"),
        ("island.outcome", nil, "a display value"),
        ("model.viewingMeetingRecord", nil, "a page being viewed"),
        ("model.viewingSavedMeetings", nil, "a page being viewed"),
        ("model.writing", nil, "shown text"),
        ("model.writingSource", nil, "shown text"),
        ("writingRevision", nil, "a revision stamp"),
        ("island.launchPlan", "island.launchPlan != nil", "a launch plan"),
        ("island.route", nil, "the route of the launch plan above"),
        ("island.routeStep", nil, "the same"),
        ("island.apps", nil, "a shown list"),
        ("island.destination", nil, "the destination of the launch plan above"),
        ("island.searchPID", "island.searchPID != nil", "a native search holding Desktop's search lease"),
        ("island.planRun", "island.planRun != nil", "a planned task"),
        ("island.windowNumbers", "island.windowNumbers != nil", "window numbers holding Desktop's window lease"),
        ("island.timer", nil, "a new timer stamp"),
        ("island.request", "island.request != nil", "a request"),
        ("island.queued", "island.queued != nil", "a queued request"),
        ("island.reading", "island.reading", "reading"),
        ("island.paused", "island.paused", "paused reading"),
        ("island.progress", nil, "a progress value"),
        ("island.undo", nil, "an offered undo"),
        ("island.phase", "island.phase != .idle", "the island's phase"),
        // Desktop.cancel.
        ("gate.renew", nil, "Desktop's own gate, renewed with the leases below"),
        ("target", "dictationBinding != nil", "the dictation target, bound on the main side by dictationBinding"),
        ("windowLease", "island.windowNumbers != nil", "the window lease, held while window numbers show"),
        ("searchLease", "island.searchPID != nil", "the search lease, held while a native search runs"),
        ("undo", nil, "an offered undo, cleared only when asked")
    ]
    func body(_ path: String, _ from: String) -> String {
        let text = source(path)
        guard let start = text.range(of: from), let open = text[start.upperBound...].firstIndex(of: "{") else { return "" }
        var depth = 0
        var index = open
        while index < text.endIndex {
            if text[index] == "{" { depth += 1 }
            if text[index] == "}" { depth -= 1; if depth == 0 { return String(text[open...index]) } }
            index = text.index(after: index)
        }
        return ""
    }
    let main = source("apps/macos/main.swift")
    var stopBody = ""
    if let a = main.range(of: "    func revokeWork() {"), let b = main.range(of: "    @objc func checkForUpdates()") {
        stopBody = String(main[a.lowerBound..<b.lowerBound])
    }
    check(!stopBody.isEmpty && stopBody.contains("private func interrupt("), "pin: interrupt is where the table reads it")
    let bodies = [("interrupt", stopBody), ("endDrive", body("apps/macos/DriveSession.swift", "func endDrive(")),
                  ("resetIsland", body("apps/macos/Island.swift", "func resetIsland(")),
                  ("Desktop.cancel", body("apps/macos/Desktop.swift", "func cancel(clearUndo"))]
    let callPattern = try? NSRegularExpression(pattern: "([A-Za-z_][A-Za-z0-9_.]*)\\(")
    let assignPattern = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9_.!<>=])(?<!let )(?<!var )([A-Za-z_][A-Za-z0-9_.]*)\\s*=(?!=)")
    let known = Set(table.map(\.stop))
    var seen = 0
    for (name, text) in bodies {
        check(text.count > 100, "pin: the body of " + name + " was read")
        let ns = text as NSString
        var found = Set<String>()
        for match in callPattern?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            var call = ns.substring(with: match.range(at: 1))
            if call.hasPrefix(".") { continue }
            if call.hasSuffix(".init") { call = String(call.dropLast(5)) }
            // The declarations of stop and clear themselves.
            if ["func", "if", "guard", "stop", "clear"].contains(call) { continue }
            found.insert(call)
        }
        for match in assignPattern?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            var target = ns.substring(with: match.range(at: 1))
            if target.hasPrefix("self.") { target = String(target.dropFirst(5)) }
            found.insert(target)
        }
        for item in found.sorted() {
            check(known.contains(item), "Stop (" + name + ") gained something stopHasWork does not check: " + item)
        }
        seen += found.count
    }
    check(seen >= 120, "every body was read: \(seen) calls and assignments")
    for row in table {
        if let checks = row.checks { check(state.contains(checks), "stopHasWork checks " + checks + " for " + row.stop + " (" + row.why + ")") }
    }
}

// MARK: 4. Help names real switches

private func checkHelpSwitchNames() {
    let titles = Set(ExperimentalFlags.all.map(\.title))
    for phrase in DefaultCommand.catalogue(dwellOn: false) + DefaultCommand.catalogue(dwellOn: true, pageReading: true) {
        check(phrase.needs == nil, "every phrase in the default list works with default settings: " + phrase.text)
    }
    check(!DefaultCommand.catalogue.contains { $0.text == "guide me through Chrome" }, "the guide phrase is not in the default list")
    check(!DefaultCommand.shortHelp().contains("guide me through"), "the short help does not offer it")
    check(!DefaultCommand.needingSwitch.isEmpty, "phrases that need a switch are listed apart")
    for phrase in DefaultCommand.needingSwitch {
        guard let key = phrase.needs, let flag = ExperimentalFlags.flag(key) else { check(false, "needs a real switch: " + phrase.text); continue }
        check(DefaultCommand.parses(phrase), "a needs-switch phrase still parses: " + phrase.text)
        check(DefaultCommand.switchLines().contains(phrase.text + ": turn on “" + flag.title + "” in Settings, Experimental"),
              "the line names the switch by its title: " + phrase.text)
    }
    check(DefaultCommand.lines().contains { $0.title == "Guide" && $0.text.contains(DefaultCommand.needsSwitchTitle) },
          "the Guide line points to the needs-switch group")
    // Every line that names a switch names it by its real title.
    let named: [(String, String)] = [
        (DefaultCommand.guideSwitchOff, "proxa.guide.loop"),
        (NumberOverlay.webSwitchOff, "proxa.numbers.web"),
        (AgentPointer.objectsOff, "proxa.canvas.objects"),
        (GazeRules.dwellOff, "proxa.pointer.dwell"),
        (EmailCompose.offHint, "proxa.dictation.email"),
        (MeetingReviewListen.needsKey, "proxa.meeting.followup")
    ]
    for (line, key) in named {
        guard let title = ExperimentalFlags.flag(key)?.title else { check(false, "a real key " + key); continue }
        check(titles.contains(title) && line.contains(title), "names the switch by its title: " + line)
        noLongDashes(line, key)
    }
    check(!DefaultCommand.guideSwitchOff.contains("Guide loop") && !NumberOverlay.webSwitchOff.contains("Web numbers"),
          "the old names are gone")
    check(DefaultCommand.switchTitle("proxa.no.such.key") == "proxa.no.such.key", "an unknown key shows as itself, which a test would catch")
    check(source("apps/macos/Console.swift").contains("section(DefaultCommand.needsSwitchTitle, DefaultCommand.switchLines()"),
          "pin: the help page shows the needs-switch group")
}

// MARK: 5. Rail targets

private func checkRailTargets() {
    let wave = source("apps/macos/WaveControls.swift")
    // The drawn circles are 40 and 42 points; the button style gives every rail button a 44 point hit target.
    check(wave.contains(".frame(minWidth:44,minHeight:44)\n                .contentShape(.rect)"), "pin: the rail style's hit target is at least 44 points")
    check(wave.contains(".buttonStyle(RailStyle(signal:liveMic))"), "pin: the microphone uses the rail style")
    check(wave.contains("}.buttonStyle(RailStyle(signal:active))"), "pin: every tool button uses the rail style")
    check(wave.contains("        .buttonStyle(RailStyle())\n        .frame(maxWidth:.infinity,maxHeight:.infinity)"), "pin: Stop and the rest inherit the rail style")
    check(wave.contains(".buttonStyle(RailStyle(signal:true))"), "pin: the logo uses the rail style")
    // Six 44 point buttons, the 52 point logo, the separator and the gaps fit the expanded rail.
    check(52 + 6 * 44 + 1 + 7 * 4 <= 356, "the rail still fits at 44 points a button")
}

// MARK: 6. Number badges

private func checkNumberBadges() {
    typealias O = NumberOverlay
    let quiet: [O.Change] = [.pressed, .stop]
    let loud: [O.Change] = [.focus, .scroll, .window(nil), .app(3)]
    for reason in loud {
        check(O.announcesEnd(reason, showing: true, told: false), "an ending by itself is announced")
        check(!O.announcesEnd(reason, showing: false, told: false), "nothing to say when no badges were showing")
        check(!O.announcesEnd(reason, showing: true, told: true), "the caller's own line is not doubled")
    }
    for reason in quiet {
        check(!O.announcesEnd(reason, showing: true, told: false), "choosing a number or Stop says nothing extra")
    }
    check(O.endedLine == "Numbers hidden" && O.endedLine == O.hidden, "the ending line")
    check(O.BadgeSize.allCases.map(\.rawValue) == ["1x", "1.5x", "2x"], "three badge sizes")
    check(O.BadgeSize.allCases.map(\.scale) == [1, 1.5, 2], "their scales")
    check(O.BadgeSize.stored(nil) == .standard && O.BadgeSize.stored("3x") == .standard && O.BadgeSize.stored("2x") == .largest,
          "an unknown stored size is the standard size")
    check(O.badgeSize(count: 5, scale: 2).height > O.badgeSize(count: 5, scale: 1).height, "a larger choice draws larger badges")
    let view = source("apps/macos/NumberOverlayView.swift")
    check(!view.contains("preferredFont(forTextStyle:.body)"), "pin: the badges no longer guess from the body font, which is always 13 points")
    check(view.contains("NumberOverlay.BadgeSize.stored(UserDefaults.standard.string(forKey:NumberOverlay.BadgeSize.key)).scale"),
          "pin: the badges follow the Larger number badges choice")
    check(view.contains("NumberOverlay.announcesEnd(reason,showing:showing,told:told)"), "pin: the overlay asks the pure rule")
    check(view.contains("numberOverlay.end(.focus,told:true)\n            say(NumberOverlay.hidden)"), "pin: hide numbers says its own line once")
    check(source("apps/macos/Appearance.swift").contains("Picker(\"Larger number badges\""), "pin: the setting is in Settings")
}

// MARK: 1b. A late approval reads the screen again

private let rrWindow = ScreenBinding.Window(id: 31, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))

private func rrItem(_ role: ScreenSnapshot.Role = .button, _ label: String = "Save", path: [Int] = [0, 2],
                    frame: CGRect = CGRect(x: 100, y: 100, width: 80, height: 24), enabled: Bool = true,
                    focused: Bool = false, source: ScreenSnapshot.Source = .ax) -> ScreenSnapshot.Element {
    ScreenSnapshot.Element(role: role, label: label, enabled: enabled, focused: focused, frame: frame, source: source, path: path)
}

private func rrShot(_ items: [ScreenSnapshot.Element], window: ScreenBinding.Window = rrWindow, bundle: String = "test.editor",
                    pid: Int32 = 51, partial: Bool = false, host: String? = nil,
                    at: ContinuousClock.Instant) -> ScreenSnapshot? {
    ScreenSnapshot(app: "Editor", bundle: bundle, pid: pid, window: window, host: host, candidates: items, partial: partial, takenAt: at)
}

private func checkReRead() {
    typealias R = ReRead
    let t0 = ContinuousClock.now
    let later = t0.advanced(by: .seconds(15))
    let other = rrItem(.button, "Cancel", path: [0, 3], frame: CGRect(x: 200, y: 100, width: 80, height: 24))
    guard let before = rrShot([rrItem(), other], at: t0) else { check(false, "re-read fixture"); return }
    let front = R.Front(bundle: "test.editor", pid: 51)
    func fresh(_ snapshot: ScreenSnapshot?, front f: R.Front? = front, privateWindow: Bool = false, secure: Bool = false,
               identity: Bool? = true, inBudget: Bool = true, inCollection: Bool? = false, dirty: Bool = false) -> R.Fresh {
        R.Fresh(snapshot: snapshot, front: f, privateWindow: privateWindow, secureInput: secure, identity: identity, inBudget: inBudget,
                inCollection: inCollection, watchDirty: dirty)
    }
    // Finding the control again for a renewed card: the same control at a new index, a frame within 2 points.
    let newcomer = rrItem(.button, "Help", path: [0, 1], frame: CGRect(x: 400, y: 100, width: 80, height: 24))
    check(R.decide(before: before, target: 0, fresh: fresh(rrShot([newcomer, rrItem(), other], at: later)), mode: .renew) == .same(target: 1),
          "re-read: the same control at a new index is found for a fresh card")
    check(R.decide(before: before, target: 0, fresh: fresh(rrShot([rrItem(frame: CGRect(x: 101.5, y: 99, width: 80, height: 25)), other], at: later)))
          == .same(target: 0), "re-read: a frame within 2 points is the same")
    check(R.decide(before: before, target: 0, fresh: fresh(rrShot([rrItem(), other], at: later))) == .same(target: 0),
          "re-read: the whole window as approved, the same element by identity, acts")
    check(R.decide(before: before, target: nil, fresh: fresh(rrShot([rrItem(), other], at: later), identity: nil)) == .same(target: nil),
          "re-read: a step with no target needs the same window and app")

    // Acting without a new card needs the whole window as approved, not just the target.
    struct ActRow { let name: String; let fresh: R.Fresh }
    let actRows: [ActRow] = [
        ActRow(name: "a new control came first", fresh: fresh(rrShot([newcomer, rrItem(), other], at: later))),
        ActRow(name: "another control's label changed", fresh: fresh(rrShot([rrItem(), rrItem(.button, "Cancel All", path: [0, 3], frame: other.frame)], at: later))),
        ActRow(name: "another control moved 3 points", fresh: fresh(rrShot([rrItem(), rrItem(.button, "Cancel", path: [0, 3], frame: other.frame.offsetBy(dx: 3, dy: 0))], at: later))),
        ActRow(name: "another control is disabled", fresh: fresh(rrShot([rrItem(), rrItem(.button, "Cancel", path: [0, 3], frame: other.frame, enabled: false)], at: later))),
        ActRow(name: "another control took focus", fresh: fresh(rrShot([rrItem(), rrItem(.button, "Cancel", path: [0, 3], frame: other.frame, focused: true)], at: later))),
        ActRow(name: "another control is gone", fresh: fresh(rrShot([rrItem()], at: later))),
        ActRow(name: "the app reported a change while the card was open", fresh: fresh(rrShot([rrItem(), other], at: later), dirty: true)),
        ActRow(name: "the reader gave no identity for the target", fresh: fresh(rrShot([rrItem(), other], at: later), identity: nil)),
        ActRow(name: "the target is in a table or list row", fresh: fresh(rrShot([rrItem(), other], at: later), inCollection: true)),
        ActRow(name: "whether it is in a row could not be read", fresh: fresh(rrShot([rrItem(), other], at: later), inCollection: nil))
    ]
    for row in actRows {
        check(R.decide(before: before, target: 0, fresh: row.fresh) == .changed, "re-read will not act when " + row.name)
    }
    check(R.decide(before: before, target: nil, fresh: fresh(rrShot([other], at: later), identity: nil)) == .changed,
          "re-read: a step with no target still needs the whole window")
    // A row cell: the target itself or anything inside a row or item.
    let row = rrItem(.row, "Inbox 3", path: [0, 8], frame: CGRect(x: 100, y: 300, width: 400, height: 24))
    let inRow = rrItem(.button, "Flag", path: [0, 8, 1], frame: CGRect(x: 450, y: 300, width: 24, height: 24))
    if let listed = rrShot([row, inRow, other], at: t0) {
        let cell = listed.elements.firstIndex { $0.path == [0, 8, 1] } ?? 0
        let rowAt = listed.elements.firstIndex { $0.path == [0, 8] } ?? 0
        let outside = listed.elements.firstIndex { $0.path == [0, 3] } ?? 0
        check(R.inRow(listed, target: cell) && R.inRow(listed, target: rowAt) && !R.inRow(listed, target: outside),
              "re-read: a control inside a row is a row cell, one outside is not")
        check(R.inRow(listed, target: 99), "re-read: an unknown target counts as a row cell")
    }

    // The reviewer's compose window: the same Send, but the message it would send changed.
    let send = rrItem(.button, "Send", path: [0, 1], frame: CGRect(x: 10, y: 10, width: 60, height: 24))
    if let alice = rrShot([send, rrItem(.button, "Reply to Alice", path: [0, 2], frame: CGRect(x: 40, y: 60, width: 120, height: 24))], at: t0),
       let bob = rrShot([send, rrItem(.button, "Reply to Bob", path: [0, 2], frame: CGRect(x: 40, y: 60, width: 120, height: 24))], at: later) {
        let at = alice.elements.firstIndex { $0.label == "Send" }
        check(R.decide(before: alice, target: at, fresh: fresh(bob)) == .changed, "compose window: Send is never acted on in a changed message")
        check(R.ownConsequential(.press, ownTier: .read, flagged: false, labels: ["Send"]), "compose window: Send gets a fresh card, not a re-read")
    }

    struct Row { let name: String; let fresh: R.Fresh }
    let rows: [Row] = [
        Row(name: "the role changed", fresh: fresh(rrShot([rrItem(.checkbox), other], at: later))),
        Row(name: "the label changed", fresh: fresh(rrShot([rrItem(.button, "Save As"), other], at: later))),
        Row(name: "the control is disabled", fresh: fresh(rrShot([rrItem(enabled: false), other], at: later))),
        Row(name: "the control moved", fresh: fresh(rrShot([rrItem(frame: CGRect(x: 110, y: 100, width: 80, height: 24)), other], at: later))),
        Row(name: "the control grew", fresh: fresh(rrShot([rrItem(frame: CGRect(x: 100, y: 100, width: 120, height: 24)), other], at: later))),
        Row(name: "the control moved in its parent", fresh: fresh(rrShot([rrItem(path: [0, 4]), other], at: later))),
        Row(name: "the control is gone", fresh: fresh(rrShot([other], at: later))),
        Row(name: "the control is now focused", fresh: fresh(rrShot([rrItem(focused: true), other], at: later))),
        Row(name: "the control came from a picture", fresh: fresh(rrShot([rrItem(source: .vision), other], at: later))),
        Row(name: "a second Save appeared", fresh: fresh(rrShot([rrItem(), other, rrItem(path: [0, 7], frame: CGRect(x: 300, y: 300, width: 80, height: 24))], at: later))),
        Row(name: "a different element by the reader's identity", fresh: fresh(rrShot([rrItem(), other], at: later), identity: false)),
        Row(name: "the window was replaced by another with the same title",
            fresh: fresh(rrShot([rrItem(), other], window: ScreenBinding.Window(id: 32, bounds: rrWindow.bounds), at: later))),
        Row(name: "the window moved", fresh: fresh(rrShot([rrItem(), other], window: ScreenBinding.Window(id: 31, bounds: CGRect(x: 40, y: 0, width: 800, height: 600)), at: later))),
        Row(name: "a different app is in front", fresh: fresh(rrShot([rrItem(), other], at: later), front: R.Front(bundle: "test.other", pid: 52))),
        Row(name: "nothing is in front", fresh: fresh(rrShot([rrItem(), other], at: later), front: nil)),
        Row(name: "the same app relaunched", fresh: fresh(rrShot([rrItem(), other], pid: 53, at: later), front: R.Front(bundle: "test.editor", pid: 53))),
        Row(name: "a private window", fresh: fresh(rrShot([rrItem(), other], at: later), privateWindow: true)),
        Row(name: "a secure field is focused", fresh: fresh(rrShot([rrItem(), other], at: later), secure: true)),
        Row(name: "the reader refused or gave nothing", fresh: fresh(nil)),
        Row(name: "the reading is partial", fresh: fresh(rrShot([rrItem(), other], partial: true, at: later))),
        Row(name: "the reading took too long", fresh: fresh(rrShot([rrItem(), other], at: later), inBudget: false)),
        Row(name: "the reading is older than the card's", fresh: fresh(rrShot([rrItem(), other], at: t0.advanced(by: .seconds(-1))))),
        Row(name: "the page host changed", fresh: fresh(rrShot([rrItem(), other], host: "example.com", at: later)))
    ]
    for row in rows {
        check(R.decide(before: before, target: 0, fresh: row.fresh) == .changed, "re-read refuses when " + row.name)
        check(R.decide(before: before, target: 0, fresh: row.fresh, mode: .renew) == .changed, "a fresh card is not offered when " + row.name)
    }
    check(R.decide(before: before, target: 9, fresh: fresh(rrShot([rrItem(), other], at: later))) == .changed, "re-read: a target out of range")
    // A control with no name is the same only as the one focused field.
    let blank = rrItem(.button, "", path: [0, 5])
    if let unnamed = rrShot([blank, other], at: t0) {
        let at = unnamed.elements.firstIndex { $0.path == [0, 5] }
        let same = fresh(rrShot([blank, other], at: later))
        check(at != nil && R.decide(before: unnamed, target: at, fresh: same) == .uncheckable
              && R.decide(before: unnamed, target: at, fresh: same, mode: .renew) == .uncheckable,
              "re-read: a control with a masked name is never found again, and says so instead of 'changed'")
        check(R.told(R.uncheckableLine) == R.uncheckableLine && R.uncheckableLine.contains("answer within 8 seconds"),
              "the masked-name line is told and says what to do")
    }
    let fieldItem = rrItem(.field, "", path: [0, 6], frame: CGRect(x: 100, y: 200, width: 300, height: 24), focused: true)
    if let typed = rrShot([fieldItem, other], at: t0) {
        check(R.decide(before: typed, target: 0, fresh: fresh(rrShot([fieldItem, other], at: later)), mode: .renew) == .same(target: 0), "re-read: the one focused field")
        check(R.decide(before: typed, target: 0, fresh: fresh(rrShot([fieldItem, other], at: later), secure: true)) == .changed, "re-read: the field is now secure")
    }

    // The card's words and the field's contents must be exactly what was approved.
    check(R.samePayload(before: "Choose File > Export…", after: "Choose File > Export…", fieldBefore: nil, fieldAfter: nil), "payload: the same menu path")
    check(!R.samePayload(before: "Choose File > Export…", after: "Choose File > Export as PDF…", fieldBefore: nil, fieldAfter: nil), "payload: a different menu path")
    check(!R.samePayload(before: "Open /Users/a/Report.pdf", after: "Open /Users/a/Report 2.pdf", fieldBefore: nil, fieldAfter: nil), "payload: a different file")
    check(!R.samePayload(before: "Open https://example.com/a", after: "Open https://example.com/b", fieldBefore: nil, fieldAfter: nil), "payload: a different address")
    check(!R.samePayload(before: "Insert “hi”", after: "Insert “hi”", fieldBefore: "4:4:0:x", fieldAfter: "5:5:0:y"), "payload: the field's contents changed")
    check(!R.samePayload(before: "Insert “hi”", after: "Insert “hi”", fieldBefore: "4:4:0:x", fieldAfter: nil), "payload: the field is gone")
    check(R.samePayload(before: "Insert “hi”", after: "Insert “hi”", fieldBefore: "4:4:0:x", fieldAfter: "4:4:0:x"), "payload: the same field and contents")
    check(!R.samePayload(before: "Quit Notes", after: nil, fieldBefore: nil, fieldAfter: nil) && !R.samePayload(before: "", after: "", fieldBefore: nil, fieldAfter: nil),
          "payload: no card words, no approval")

    // When it is late, and why.
    check(R.late(now: t0.advanced(by: .seconds(5)), takenAt: t0, until: nil) == .none, "late: 5 seconds is in time")
    check(R.late(now: t0.advanced(by: .milliseconds(6400)), takenAt: t0, until: nil) == .none, "late: 6.4 seconds is in time")
    check(R.late(now: t0.advanced(by: .milliseconds(6500)), takenAt: t0, until: nil) == .stale, "late: 6.5 seconds leaves too little for the recheck")
    check(R.late(now: t0.advanced(by: .milliseconds(7500)), takenAt: t0, until: nil) == .stale, "late: the reviewer's 7.5 seconds is late")
    check(R.late(now: t0.advanced(by: .seconds(8)), takenAt: t0, until: nil) == .stale, "late: 8 seconds needs a re-read")
    check(R.late(now: t0.advanced(by: .seconds(28)), takenAt: t0, until: nil) == .stale, "late: 28 seconds needs a re-read")
    check(R.late(now: t0.advanced(by: .seconds(15)), takenAt: t0, until: t0.advanced(by: .seconds(60))) == .stale, "late: a plan with time left")
    check(R.late(now: t0.advanced(by: .seconds(59)), takenAt: t0, until: t0.advanced(by: .seconds(60))) == .outOfTime, "late: a plan nearly out of time")
    check(R.late(now: t0.advanced(by: .seconds(3)), takenAt: t0, until: t0.advanced(by: .seconds(2))) == .outOfTime, "late: a plan out of time")

    // Which kinds may be read again.
    for op in [AgentStep.Op.press, .menu, .closeWindow, .type, .select, .clear, .choose, .key, .open, .switchTo, .hide, .quit,
               .openURL, .openFile, .revealInFinder, .openResult, .searchWeb, .findInApp, .undo, .lookupManual] {
        check(R.kind(op, target: op == .press ? .ax : nil, pointer: false, webRecipe: false) == .reread, "re-read allowed: " + op.rawValue)
    }
    check(R.kind(.press, target: .vision, pointer: false, webRecipe: false) == .refuse(.vision), "re-read refused: a control from a picture")
    check(R.kind(.press, target: .web, pointer: false, webRecipe: false) == .refuse(.web), "re-read refused: a web press")
    check(R.kind(.type, target: .web, pointer: false, webRecipe: false) == .refuse(.web), "re-read refused: a web text box")
    check(R.kind(.press, target: .web, pointer: false, webRecipe: true) == .refuse(.webRecipe), "re-read refused: a pack's web recipe")
    for op in [AgentStep.Op.drag, .doublePress, .secondaryPress, .hover, .selectObject, .nudge, .moveObject, .resizeObject] {
        check(R.kind(op, target: .ax, pointer: true, webRecipe: false) == .refuse(.pointer), "re-read refused: pointer step " + op.rawValue)
    }
    check(R.kind(.choose, target: .ax, pointer: true, webRecipe: false) == .refuse(.pointer), "re-read refused: a held context menu")
    check(R.kind(.wait, target: nil, pointer: false, webRecipe: false) == .refuse(.notReviewed), "re-read refused: no card")

    // Which steps matter on their own, and so get one fresh card instead of a re-read.
    struct OwnRow { let name: String; let op: AgentStep.Op; let tier: RiskTier; let flagged: Bool; let labels: [String]; let want: Bool }
    let own: [OwnRow] = [
        OwnRow(name: "a plain Save press", op: .press, tier: .reversible, flagged: false, labels: ["Save"], want: false),
        OwnRow(name: "a view menu", op: .menu, tier: .reversible, flagged: false, labels: ["View", "Show Sidebar"], want: false),
        OwnRow(name: "opening an app", op: .open, tier: .reversible, flagged: false, labels: ["Notes"], want: false),
        OwnRow(name: "a search", op: .searchWeb, tier: .reversible, flagged: false, labels: ["weather"], want: false),
        OwnRow(name: "quitting", op: .quit, tier: .reversible, flagged: false, labels: [], want: true),
        OwnRow(name: "closing a window", op: .closeWindow, tier: .reversible, flagged: false, labels: [], want: true),
        OwnRow(name: "a shortcut", op: .key, tier: .reversible, flagged: false, labels: [], want: true),
        OwnRow(name: "a consequential tier", op: .press, tier: .consequential, flagged: false, labels: ["Go"], want: true),
        OwnRow(name: "a proof that says so", op: .press, tier: .reversible, flagged: true, labels: ["Go"], want: true),
        OwnRow(name: "typing into a form with a Send button", op: .type, tier: .reversible, flagged: false, labels: ["Message", "Send"], want: true),
        OwnRow(name: "a menu item with a risky word", op: .menu, tier: .reversible, flagged: false, labels: ["File", "Share…"], want: true)
    ]
    for row in own {
        check(R.ownConsequential(row.op, ownTier: row.tier, flagged: row.flagged, labels: row.labels) == row.want, "matters on its own: " + row.name)
    }
    for word in ["Send", "Post", "Publish", "Share", "Submit", "Pay", "Buy now", "Delete", "Remove", "Erase", "Install", "Sign in", "Grant",
                 "Allow", "Log Out"] {
        check(R.risky(word) || RiskTier.label(word) >= .consequential, "a risky word: " + word)
        check(R.ownConsequential(.press, ownTier: .read, flagged: false, labels: [word]), "a press on " + word + " gets a fresh card")
    }
    check(!R.risky("Sender details") && !R.risky("Payload"), "risky words are whole words")

    // Retargeting keeps the op and words and moves only the target.
    if let after = rrShot([newcomer, rrItem(), other], at: later), let step = try? AgentStep.local(.press, [0], in: before) {
        let moved = R.retarget(step, to: after, target: 1)
        check(moved?.generation == after.generation && moved?.target == 1 && moved?.op == .press, "retarget: the new index on the fresh reading")
        check(R.retarget(step, to: after, target: nil) == nil, "retarget: a target cannot be dropped")
    }

    // Wiring pins.
    let executor = source("apps/macos/AgentExecutor.swift")
    check(executor.contains("ContinuousClock.now - start <= .seconds(AXBudget.rereadSeconds)"), "pin: the re-read's time comes from AXBudget")
    check(executor.contains("refusal = verdict == .uncheckable ? ReRead.uncheckableLine : ReRead.changedLine"),
          "pin: a masked control says Proxa cannot check it, not that the screen changed")
    check(executor.contains("if let stopToken { guard gate.accepts(stopToken) else { return .cancelled } }")
          && executor.contains("noCard:noCard,renewed:true,stopToken:approved.token,before:approved)"),
          "pin: a renewed card checks the earlier run's token after the await and before renewing, so a Stop there wins")
    if let admit = executor.range(of: "let held = await pointerMac.admit(step,screen:screen)"),
       let check7 = executor.range(of: "if let stopToken { guard gate.accepts(stopToken)"),
       let renew = executor.range(of: "            token = gate.renew()\n") {
        check(admit.lowerBound < check7.lowerBound && check7.lowerBound < renew.lowerBound, "pin: admit, then the Stop check, then the renewal")
    } else { check(false, "pin: the renewal order is readable") }
    check(executor.contains("rereading = true") && executor.contains("|| rereading }"), "pin: the executor is busy for the whole re-read")
    check(executor.contains("inCollection:inCollection,watchDirty:false") && executor.contains("Self.inCollection($0,since:start)"),
          "pin: the late path reads whether the target is in a row")
    check(executor.contains("guard gate.accepts(approved.token) else { return .cancelled }") && !executor.contains("approved.token = gate.renew"),
          "pin: a re-read never renews the gate, so a Stop since the card wins")
    check(executor.contains("let reading = await SnapshotReader.forAction(approved.step.op,origin:origin,binding:binding,onset:onset,viewOnly:viewOnlyStep)"),
          "pin: the re-read uses the same reader as a new step")
    check(executor.contains("ReRead.samePayload(before:approved.detail,after:prompt,fieldBefore:approved.field,fieldAfter:field?.stamp)"),
          "pin: the re-run's card words must match what was approved")
    check(executor.contains("permit.consume(fresh,active:MacWorkspace().active,evidence:evidence,reviewed:reviewed)"), "pin: the pre-dispatch recheck still runs last")
    check(source("core/AgentExecution.swift").contains("now - snapshot.takenAt <= .seconds(8)") && source("core/RiskTier.swift").contains("now - snapshot.takenAt <= .seconds(8)"),
          "pin: the 8 second freshness limit is unchanged")
    check(!source("core/ReRead.swift").contains("Date()"), "the re-read rules read no clock of their own")
}
