import Foundation

/// Cards read aloud when VoiceOver is off (core/CardSpeech.swift), the echo rules around them (core/ApprovalEcho.swift)
/// and the planned step card's time (core/ReviewCardKeys.swift, core/CardSwitch.swift).
func checkCardSpeech() {
    // The words: what will happen, the exact payload, then how to answer.
    let voice = CardSpeech.voiceAnswer(action: "forget")
    check(voice == "After this, say: Proxa, confirm forget. Or say: Proxa, cancel.", "the phrases the card accepts")
    for action in ["Open", "Search", DraftClear.confirm, RoutineWords.confirm] {
        let said = CardSpeech.voiceAnswer(action: action).lowercased()
        let phrase = "proxa, confirm " + action.lowercased()
        check(said.contains(phrase) && Drive.confirms(phrase, action: action), "the phrase said is one the card takes: " + action)
    }
    let text = CardSpeech.script(title: "Insert in Notes?", detail: "Card ending ••42\nSecond line", answer: CardSpeech.buttonAnswer(confirm: "Insert"))
    check(text == "Insert in Notes?\nCard ending ••42\nSecond line.\nTo go ahead, choose the Insert button. Press Escape to cancel.",
          "title, payload as shown with its mask, then the answer")
    check(CardSpeech.buttonAnswer(confirm: "Use", other: "Use original").contains("Or choose the Use original button."), "a second button is named")
    check(CardSpeech.script(title: "Use this?", detail: "jon  →  John", answer: "") == "Use this?\njon  to  John.", "an arrow is said as to")
    let long = String(repeating: "word ", count: 2_000).trimmingCharacters(in: .whitespaces)
    check(CardSpeech.script(title: "Insert?", detail: long, answer: voice).contains(long), "a long payload is never cut")
    // A card tied to a screen reading says how to answer first when the words would use up its time.
    let tight = CardSpeech.script(title: "Insert?", detail: long, answer: "ANSWER", room: 20)
    let answerAt = tight.range(of: "ANSWER"), payloadAt = tight.range(of: "word word")
    check(tight.contains(long) && tight.contains("This card closes in about 20 seconds."), "the time is said, and the payload is whole")
    check(answerAt != nil && payloadAt != nil && answerAt!.lowerBound < payloadAt!.lowerBound, "how to answer comes first when time is short")
    let short = CardSpeech.script(title: "Click?", detail: "At the blue pointer", answer: "ANSWER", room: 20)
    check(short.hasPrefix("Click?\nAt the blue pointer.\nANSWER\nThis card closes in about "), "a short card keeps the usual order and says its time")
    check(!CardSpeech.script(title: "Switch?", detail: "Notes", answer: "ANSWER", room: 100).contains("closes"), "plenty of time is not counted out")
    check(!CardSpeech.plausible(long, elapsed: 1) && CardSpeech.plausible("Open Notes?", elapsed: 1), "speech that ends far too soon was not heard")
    // Nothing Proxa says about its own keys may stop it when its microphone hears it.
    for line in [CardSpeech.keysAnswer, CardSpeech.switchAnswer, CardSpeech.buttonAnswer(confirm: "Copy"), "Cancel button", "Continue button"] {
        for part in line.split(whereSeparator: { ".,".contains($0) }) {
            check(!VoiceSession.interrupts(String(part), driveInput: true), "Proxa's own line is not a Stop: " + part)
        }
    }

    let named = CardSpeech.script(title: String(repeating: "long title ", count: 30), detail: "In Safari", answer: "ANSWER", room: 15)
    check(named.contains("The card shows the rest of the title.") && named.count < 260, "a long title is cut only on a card whose time runs, and it says so")
    check(tight.hasPrefix("This card closes in about 20 seconds.\nANSWER\n"), "the time, then how to answer, then the card")
    check(CardSpeech.script(title: String(repeating: "word ", count: 60), detail: "", answer: "").contains(String(repeating: "word ", count: 59)),
          "no other title is cut")
    checkCardStop()
    checkPlannedClock()
    checkPhraseClock()
    checkSoundOutput()

    // The turn: speech, then the time to answer.
    var quiet = CardTurn(shown: 100, base: 130, leased: false, spoken: nil)
    check(quiet.state == .announced && quiet.deadline == 130 && !quiet.listens, "VoiceOver on: announced, as before, and it never listens")
    quiet.finished(after: 5, completed: true)
    check(quiet.state == .announced && quiet.deadline == 130, "nothing to finish")
    var card = CardTurn(shown: 100, base: 130, leased: false, spoken: long)
    check(card.state == .describing && !card.listens && card.deadline > 130 + CardSpeech.estimate(long), "it cannot expire while it is read")
    check(card.answerTime(at: 400) == 30, "the time to answer is kept meanwhile")
    card.finished(after: 600, completed: true)
    check(card.listens && card.deadline == 730, "thirty seconds from the end of the speech")
    card.finished(after: 700, completed: false)
    check(card.listens && card.deadline == 730, "it ends once")
    var cut = CardTurn(shown: 100, base: 130, leased: false, spoken: "Open Notes?")
    cut.finished(after: 2, completed: false)
    check(cut.state == .unspoken && !cut.listens && cut.deadline == 132, "a card that was not said never takes a spoken answer")
    var leased = CardTurn(shown: 100, base: 115, leased: true, spoken: long)
    check(leased.deadline == 115, "a screen reading's own end never moves")
    leased.finished(after: 10, completed: true)
    check(leased.deadline == 115 && leased.listens, "nor when the speech ends")
    leased.locked()
    check(!leased.listens, "a card read before the screen locked does not listen after it")
    var midway = CardTurn(shown: 100, base: 130, leased: false, spoken: "Open Notes?")
    midway.locked()
    midway.finished(after: 2, completed: false)
    check(!midway.listens, "nor one that was being read")
    var stalled = CardTurn(shown: 100, base: 130, leased: false, spoken: "Open Notes?")
    stalled.finished(after: 9_000, completed: true)
    check(stalled.deadline == 130 + CardSpeech.longest("Open Notes?"), "speech that stalls cannot hold a card open")

    // The planned step card.
    var keys = ReviewCardKeys(opened: 10)!
    keys.describing(longest: 60)
    check(keys.deadline == 100, "held while it is read")
    keys.described(at: 25)
    check(keys.deadline == 55, "then thirty seconds")
    keys.described(at: 50)
    check(keys.deadline == 55, "never made longer")
    var capped = ReviewCardKeys(opened: 10, cap: 20)!
    capped.describing(longest: 60)
    check(capped.deadline == 30, "never past the task's own end")
    capped.described(at: 12)
    check(capped.deadline == 30, "nor afterwards")
    var scan = CardSwitch(opened: 10, deadline: 100, speed: 1)!
    scan.close(at: 55)
    scan.close(at: 80)
    check(scan.deadline == 55, "the switch scan follows, and only nearer")

    // The echo tail follows the sound output.
    let codes: [(String, TimeInterval)] = [("airp", 2.5), ("blue", 2.5), ("blea", 2.5), ("bltn", 1), ("usb ", 1), ("hdmi", 1), ("grup", 1)]
    for (code, tail) in codes {
        let value = code.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        check(OwnSpeech.tail(transport: value) == tail, "the tail for " + code)
    }
    check(OwnSpeech.tail(transport: nil) == 1, "an unknown output has the usual tail")
    var own = OwnSpeech()
    own.set(true, at: 10, tail: 2.5)
    own.set(false, at: 12, tail: 1)
    check(own.wait(at: 12) == 2.5 && own.overlaps(captureFrom: 14) && !own.overlaps(captureFrom: 14.5), "an output changed meanwhile keeps the longer tail")
    own.set(true, at: 20, tail: 1)
    own.set(false, at: 21, tail: 1)
    check(own.wait(at: 21) == 1, "the next speech has its own")

    // Cancel in every spelling of the name, exact when quiet, first or last when Proxa was speaking.
    for name in Drive.wakeNames {
        for action in ["Open", "Search", DraftClear.confirm, RoutineWords.confirm] {
            check(ApprovalAnswer.decide(name + ", cancel.", action: action, overlapped: false) == .cancel, "cancel by " + name)
            check(ApprovalAnswer.decide(name + " cancel and the page went on", action: action, overlapped: true) == .cancel, "cancel first by " + name)
            check(ApprovalAnswer.decide("the page went on " + name + " cancel", action: action, overlapped: true) == .cancel, "cancel last by " + name)
            check(ApprovalAnswer.decide(name + " cancel and the page went on", action: action, overlapped: false) == .noMatch, "exact when quiet: " + name)
            check(ApprovalAnswer.decide("the page said " + name + " cancel and went on", action: action, overlapped: true) == .noMatch, "not in the middle: " + name)
        }
    }

    // Drive's own microphone over Proxa's voice.
    for line in ["stop", "Proxa, stop", "Proxa stop.", "the page went on Proxa stop", "Proxa, cancel", "Proxy cancel", "Proxa cancel and the page went on",
                 "the page went on Peroxa cancel"] {
        check(DriveEcho.decide(line) == .stop, "still stops: " + line)
    }
    let controls: [(String, PageText.Voice)] = [("pause reading", .pause), ("resume reading", .resume), ("skip ahead", .skipAhead), ("go back", .back),
                                                ("go back a paragraph", .back)]
    for (words, voice) in controls {
        check(DriveEcho.decide("Proxa, " + words + ".") == .reading(voice), "the reading moves: " + words)
        check(DriveEcho.decide("the history of the town Proxa, " + words) == .reading(voice), "as the last words too: " + words)
        check(DriveEcho.decide("Proxa, " + words + " said the page") == .ignore, "never first or in the middle: " + words)
        check(DriveEcho.decide("the page said " + words) == .ignore, "never without the name: " + words)
    }
    for line in ["Proxa, open Terminal", "Proxa, confirm open", "confirm open now", "Proxa, clear the draft", "Proxa, forget routine Tidy", "open Chrome",
                 "Proxa, go back to Notes", "Proxa, run routine Tidy", "an ordinary sentence"] {
        check(DriveEcho.decide(line) == .ignore, "ignored over Proxa's voice: " + line)
    }
    checkCardSpeechPins()
}

/// The microphone that hears Stop while a card is read aloud must never take the card's own words for it.
private func checkCardStop() {
    func words(_ text: String) -> [String] { text.lowercased().split { $0.isWhitespace || $0.isPunctuation }.map(String.init) }
    let titles = ["Open Notes?", "Open Proxa stop?", "Forget the routine Proxa, stop?", "Search for proxy stop?", "Stop?", "Search Chrome for bus stop?",
                  "Forget Peroxa-stop now?", "Open Prox a stop?", "Search for proro is stop?", "Forget Proxa cancel?", "Cancel?", "Stop Sharing?"]
    let details = ["", "/Applications/Stop.app", "Proxa stop. Proxa, stop. PROXA STOP", "one, stop, two", "Card ending ••42", "please stop"]
    var answers = ["Open", "Search", DraftClear.confirm, RoutineWords.confirm].map { CardSpeech.voiceAnswer(action: $0) }
    answers += [CardSpeech.buttonAnswer(confirm: "Copy", other: "Keep draft"), CardSpeech.keysAnswer, CardSpeech.switchAnswer]
    var scripts: [String] = []
    for title in titles {
        for detail in details {
            for answer in answers {
                for room: TimeInterval? in [nil, 6] { scripts.append(CardSpeech.script(title: title, detail: detail, answer: answer, room: room)) }
            }
            for switched in [false, true] {
                let still = CardSpeech.still(title: title, detail: detail, switched: switched)
                scripts.append(still)
                scripts.append(CardSpeech.quick("Press " + CardSpeech.safe(title) + " " + CardSpeech.safe(detail), switched: switched))
            }
        }
    }
    for script in scripts {
        let said = words(script)
        var fired = false
        // Whatever part of the script the recogniser has: from any word, for one to eight words, and to the end.
        for start in said.indices {
            for end in Array((start + 1)...min(said.count, start + 8)) + [said.count] where end > start {
                if CardSpeech.stops(said[start..<end].joined(separator: " "), script: script) { fired = true }
            }
        }
        check(!fired && !CardSpeech.stops(script, script: script), "a card never stops itself: " + String(script.prefix(60)))
        check(CardSpeech.stops("Proxa, stop", script: script) && CardSpeech.stops(script + " Proxa stop", script: script), "the person's Stop always counts")
        check(!CardSpeech.stops("Proxa, cancel", script: script), "cancel is the card's own phrase, so it is not a Stop here")
    }
    let plain = CardSpeech.script(title: "Open Notes?", detail: "Notes", answer: CardSpeech.voiceAnswer(action: "Open"))
    check(CardSpeech.stops("stop", script: plain) && CardSpeech.stops("Stop.", script: plain), "the word stop alone counts when the card does not say it")
    // Drive's own microphone hears planned cards, and their words are neither Stop nor cancel there.
    for title in titles {
        for detail in details {
            let script = CardSpeech.script(title: "Review card. " + title, detail: detail, answer: CardSpeech.keysAnswer)
            check(DriveEcho.decide(script) == .ignore, "Drive does not take a card for a command: " + title + detail)
        }
    }
    check(CardSpeech.safe("Forget the routine Proxa stop?") == "Forget the routine Proxa then the word stop?", "no word is dropped")
    check(CardSpeech.safe("Open Notes, then type hello") == "Open Notes, then type hello", "ordinary words are untouched")
    for line in [ReviewCardKeys.timedOut, ReviewCardKeys.closedAloud, ReRead.changedLine, ReRead.tooLateLine, ReRead.outOfTimeLine, ReRead.againLine,
                 ReRead.uncheckableLine, ReRead.noTimeLine, ReRead.noNameLine, SoundOutput.unreadLine, "Approval expired. Nothing was done."] {
        for part in line.split(whereSeparator: { ".,".contains($0) }) {
            check(!VoiceSession.interrupts(String(part), driveInput: true), "a line said aloud is not a Stop: " + line)
        }
    }
}

/// A planned step's card read aloud can be answered until it closes, and a late answer is read again.
private func checkPlannedClock() {
    typealias R = ReRead
    let taken = ContinuousClock.now
    func at(_ seconds: Double) -> ContinuousClock.Instant { taken.advanced(by: .milliseconds(Int(seconds * 1000))) }
    check(R.next(now: at(3), takenAt: taken, rereads: false, looked: nil, own: false, until: nil) == .act, "a quick answer acts, as before")
    check(R.next(now: at(3), takenAt: taken, rereads: true, looked: nil, own: false, until: nil) == .act, "also on a card that was still being read")
    check(R.next(now: at(3), takenAt: taken, rereads: true, looked: at(2), own: false, until: nil) == .readAgain, "once Proxa has looked again, always from a new reading")
    check(R.next(now: at(16), takenAt: taken, rereads: false, looked: nil, own: false, until: nil) == .stale, "a late answer to a step that cannot be read again is late")
    for time in [6.6, 16, 20.1, 43, 70] {
        check(R.next(now: at(time), takenAt: taken, rereads: true, looked: at(2), own: false, until: nil) == .readAgain, "until the card closes, read again: \(time)")
        check(R.next(now: at(time), takenAt: taken, rereads: true, looked: nil, own: false, until: nil) == .readAgain, "looked or not: \(time)")
    }
    // A press that matters: only while the last look is fresh, and then one fresh card.
    check(R.next(now: at(3), takenAt: taken, rereads: true, looked: nil, own: true, until: nil) == .act, "a quick answer to a press acts")
    check(R.next(now: at(16), takenAt: taken, rereads: true, looked: at(13), own: true, until: nil) == .readAgain, "three seconds after the look, read again")
    check(R.next(now: at(19.6), takenAt: taken, rereads: true, looked: at(13), own: true, until: nil) == .stale, "later than 6.5 seconds after it, a fresh card")
    check(R.next(now: at(7), takenAt: taken, rereads: true, looked: nil, own: true, until: nil) == .stale, "with no look, from the first reading")
    check(abs(R.answerSeconds - 6.5) < 0.01, "the last card says its real time")
    check(R.next(now: at(16), takenAt: taken, rereads: true, looked: at(13), own: false, until: at(17)) == .outOfTime, "the task's own end still wins")
    check(abs(R.answerTime(now: at(1), takenAt: taken) - 5.5) < 0.01 && R.answerTime(now: at(30), takenAt: taken) == 0, "the time said on a quick card")
    let first = CardSpeech.script(title: "Review card. Quit this app?", detail: "Notes", answer: CardSpeech.keysAnswer)
    let still = CardSpeech.still(title: "Quit this app?", detail: "Notes", switched: false)
    check(still == "Still: Quit this app? Notes. Press Tab, wait a moment, then Return. Escape closes it.", "a second card with the same words is short")
    check(CardSpeech.estimate(still) < CardSpeech.estimate(first) / 1.5, "much shorter than the first")
    check(CardSpeech.still(title: "Insert this text?", detail: String(repeating: "word ", count: 40), switched: false).contains("The details are the same as before."),
          "and says a long payload is unchanged")
    checkQuickCards(taken)
}

/// A step that cannot be read again: the action and target first, or no card.
private func checkQuickCards(_ taken: ContinuousClock.Instant) {
    let lease = ReRead.answerTime(now: taken, takenAt: taken)
    check(abs(lease - 6.5) < 0.01, "the time such a card has")
    let double = AgentPointer.doubleDetail(app: "Finder", role: .row, name: "Report.pdf") ?? ""
    let quick = CardSpeech.brief(card: double, risky: true)?.words ?? ""
    check(quick == "Double click Report.pdf. Risky.", "the action, the target, then the consequence word")
    check(CardSpeech.quick(quick, switched: false) == "Double click Report.pdf. Risky. Tab, Return, or Escape.", "then the keys and nothing else")
    check(CardSpeech.quickFits(quick, seconds: lease), "it can be heard with time to answer")
    check(CardSpeech.quickFits(quick, seconds: lease, scan: 2) && !CardSpeech.quickFits(quick, seconds: lease, scan: 5), "a slow scan never reaches Continue in time")
    let name = "Quarterly report for the whole northern region, final"
    let long = CardSpeech.brief(card: AgentPointer.doubleDetail(app: "Finder", role: .row, name: name) ?? "", risky: true)?.words ?? ""
    check(long.contains(name + ". Risky.") && !CardSpeech.quickFits(long, seconds: lease), "a long name is never cut: no card is offered")
    checkBriefs()
    for keys in [CardSpeech.quickKeys, CardSpeech.quickSwitch] { check(keys.split(separator: " ").count <= 4, "at most four words of keys") }
    // The essential part ends where the detail ends, never at the same words earlier in the script.
    let words = CardSpeech.script(title: "Press this control?", detail: "Continue", answer: CardSpeech.keysAnswer)
    let end = CardSpeech.essential(words, detail: "Continue")
    check(end == "Press this control?\nContinue.".utf16.count, "the action and target end with the detail")
    let short = CardSpeech.script(title: "Press this control?", detail: "Continue", answer: CardSpeech.keysAnswer, room: 6)
    check(CardSpeech.essential(short, detail: "Continue") == short.utf16.count, "wherever the detail is said")
    check(CardSpeech.essential("Something else.", detail: "Notes") == 15 && CardSpeech.essential("Something else.", detail: "") == 15, "unknown means all of it")
    // Before that only the person's own keys and hand count.
    var card = ReviewCardKeys(opened: 10, lease: 6)!
    check(card.deadline == 16, "the card closes with its reading")
    card.describing(longest: 20)
    check(card.deadline == 16 && !card.heard, "and speech never makes it longer")
    check(card.press(proceed: true, now: 12, byHand: false) == .tooSoon, "a dwell before the target is said does not count")
    var hand = card, cancel = card
    check(hand.press(proceed: true, now: 12) == .answer(true), "a click does")
    check(cancel.press(proceed: false, now: 12, byHand: false) == .answer(false), "Cancel always does")
    var keyed = card
    _ = keyed.key(.tab, down: true, repeating: false, mods: [], timestamp: 11.5, now: 11.5)
    check(keyed.key(.returnKey, down: true, repeating: false, mods: [], timestamp: 13, now: 13) == .answer(true), "a key press does at any time")
    card.essentialSaid()
    check(card.press(proceed: true, now: 12.1, byHand: false) == .answer(true), "and the dwell does after it")
    var silent = ReviewCardKeys(opened: 10)!
    check(silent.press(proceed: true, now: 12, byHand: false) == .answer(true), "with VoiceOver on nothing changes")
    check(ReviewCardKeys(opened: 10, lease: 0.5) == nil, "no card with no time")
    var last = ReviewCardKeys(opened: 10, answerTime: 6.5)!
    last.describing(longest: 20)
    last.described(at: 18)
    check(last.deadline == 24.5, "a last card closes when its look is no longer fresh")
    // Not heard, because the sound is off or speech failed: never taken as heard, and the usual second applies.
    var unsaid = ReviewCardKeys(opened: 10)!
    unsaid.describing(longest: 20)
    unsaid.described(at: 14, said: false)
    check(!unsaid.heard && unsaid.unsaidAt == 14 && unsaid.deadline == 44, "an unspoken card is not a heard one")
    check(unsaid.press(proceed: true, now: 14.5, byHand: false) == .tooSoon, "a dwell does not count at once")
    check(unsaid.press(proceed: true, now: 15.1, byHand: false) == .answer(true), "it counts after the second every such press waits")
    var said = ReviewCardKeys(opened: 10)!
    said.describing(longest: 20)
    said.essentialSaid()
    said.described(at: 14, said: false)
    check(said.heard && said.unsaidAt == nil, "a card cut short after its target was said stays heard")
}

/// For every kind of step that shows a card: what is said holds every name and payload the card's own text shows.
private func checkBriefs() {
    // A file row: the screen reading never names one, so the name can only come from the card.
    let row = ScreenSnapshot.Element(role: .row, label: "", enabled: true, focused: false, frame: CGRect(x: 100, y: 100, width: 80, height: 24),
                                     source: .ax, path: [0, 2])
    let live = "Report.pdf", app = "Finder"
    let popup = AgentReach.chooseDetail(app: app, popup: "Sort by", item: "Date added", current: "Name", consequential: false)
    let selection = AgentWide.selectionLine(count: 2, names: ["Alpha.txt", "Beta.txt"])
    let grown = AgentPointer.ResizePlan(field: "Width", width: true, delta: 5)
    let shortcut = AgentWide.ShortcutChoice(canonical: "command+shift+n", intent: "new folder")
    let toggle = AgentWide.Undo.toggle(label: "Show tags", before: "0", after: "1")
    typealias Sample = (kind: String, card: String?, keeps: [String], named: Bool)
    var samples: [Sample] = [
        ("double", AgentPointer.doubleDetail(app: app, role: row.role, name: live), [live], true),
        ("right", AgentPointer.rightDetail(app: app, role: row.role, name: live), [live], true),
        ("right, no name", AgentPointer.rightDetail(app: app, role: row.role, name: ""), [CardSpeech.hiddenName], false),
        ("context", AgentPointer.contextDetail(app: app, owner: live, item: "Move to Trash", consequential: true), ["Move to Trash", live], true),
        ("context, plain", AgentPointer.contextDetail(app: app, owner: live, item: "Get Info", consequential: false), ["Get Info", live], true),
        ("context, no owner", AgentPointer.contextDetail(app: app, owner: "", item: "Move to Trash", consequential: true),
         ["Move to Trash", CardSpeech.hiddenName], false),
        ("popup", popup, ["Date added", "Sort by", "Name"], true),
        ("drag", AgentPointer.dragDetail(app: app, source: live, destination: "Archive", dx: 0, dy: 0), [live, "Archive"], true)]
    let landing = (AgentPointer.dragDetail(app: app, source: live, destination: nil, dx: 10, dy: -4) ?? "") + " It lands on “Archive”."
    samples += [
        ("drag, offset", landing, [live, "10 points right and 4 points up", "Archive"], true),
        ("move", AgentPointer.moveDetail(app: app, name: "Logo", direction: "left", points: 5), ["Logo", "5 points left"], true),
        ("move, no name", AgentPointer.moveDetail(app: app, name: "", direction: "left", points: 5), [CardSpeech.hiddenName, "5 points left"], false),
        ("resize", AgentPointer.resizeDetail(app: app, name: "Logo", plan: grown), ["Logo", "5 points bigger", "Width"], true),
        ("resize, no name", AgentPointer.resizeDetail(app: app, name: "", plan: grown), [CardSpeech.hiddenName, "5 points bigger"], false),
        ("select object", AgentPointer.selectDetail(app: app), [app], false)]
    samples += [
        ("press", AgentWide.pressDetail(app: app, role: "AXButton", label: "Send", consequential: true), ["Send"], true),
        ("press, other names", AgentWide.pressDetail(app: app, role: "AXButton", label: "Send", labels: ["Send", "Sends to everyone"], consequential: true),
         ["Send", "Sends to everyone"], true),
        ("press, web", AgentWide.pressDetail(app: "Safari", role: "AXButton", label: "Share", selection: selection, consequential: true,
                                             host: "www.example.com", savesFile: true),
         ["Share", "www.example.com", "2 items", "Alpha.txt", "Beta.txt", "saves a file"], true),
        ("press, numbered", AgentWide.pressDetail(app: app, role: "AXButton", label: "Send", consequential: true, number: 7), ["Send", "7"], true),
        ("press, no name", AgentWide.pressDetail(app: app, role: "AXButton", label: "", selection: selection, consequential: true, number: 7),
         [CardSpeech.hiddenName, "7", "Alpha.txt"], false),
        ("type", AgentWide.typeDetail(app: "Mail", text: "See you at noon: bring lunch", consequential: true),
         ["focused field", "Mail", "See you at noon: bring lunch"], true)]
    samples += [
        ("menu", AgentWide.menuDetail(app: app, path: ["File", "Move to Trash"], selection: selection, consequential: true),
         ["File", "Move to Trash", "Alpha.txt", "Beta.txt"], true),
        ("key", AgentWide.shortcutDetail(app: app, pack: "Finder", choice: shortcut, selection: selection), ["command+shift+n", "new folder", "Alpha.txt"], true),
        ("undo", AgentWide.undoDetail(toggle, app: app), ["Show tags"], true),
        ("link", AgentReach.linkDetail(browser: "Safari", url: "https://example.com/a", grounded: false), ["example.com", "Safari", "You did not say"], true),
        ("manual", ManualLookup.reviewDetail(app: app, topic: "tags"), ["tags", app], true),
        ("plain", "Notes", ["Notes"], true)]
    for sample in samples {
        guard let card = sample.card, let brief = CardSpeech.brief(card: card, risky: true) else { check(false, "the sample card is valid: " + sample.kind); continue }
        for kept in sample.keeps + CardSpeech.names(card) {
            check(brief.words.contains(kept), "what is said names what the card shows: " + sample.kind + ", " + kept)
        }
        check(brief.named == sample.named && brief.words.contains(CardSpeech.hiddenName) == (!sample.named && sample.kind != "select object"),
              "a hidden name is said only when the card shows none: " + sample.kind)
        check(brief.words.hasSuffix(" Risky.") && CardSpeech.brief(card: card, risky: false)?.words == String(brief.words.dropLast(7)), "the consequence word: " + sample.kind)
    }
    check(CardSpeech.brief(card: samples[3].card ?? "", risky: true)?.words == "Choose Move to Trash of Report.pdf. Risky.", "a context menu item says what it is for")
    check(CardSpeech.brief(card: "Double click the row “A” and “B” in X.", risky: false)?.words == "Double click the row “A” and “B” in X.",
          "a text it does not know is said whole")
    check(CardSpeech.brief(card: "Send", bare: true, risky: true)?.words == "Press Send. Risky.", "a card that is only a name says what is done to it")
    check(CardSpeech.brief(card: "", bare: true, risky: true) == nil && CardSpeech.brief(card: "", risky: true) == nil, "nothing to say is no card")
    let steps = (try? String(contentsOfFile: "apps/macos/AgentExecutor.swift", encoding: .utf8)) ?? ""
    check(steps.contains("CardSpeech.brief(card:detail ?? prompt,bare:step.op == .press && widePress == nil,risky:own)") && steps.contains("if let said, !said.named, own { refusal = ReRead.noNameLine; return .refused }"),
          "pin: the card's own text is what is said, and a nameless step that matters gets no card")
    check(steps.contains("guard FieldValues.same(values,now) else { refusal = ReRead.changedLine; return .refused }"), "pin: changed fields refuse a press that matters")
}

/// When the words of a Drive capture began.
private func checkPhraseClock() {
    /// A capture opened `opened` seconds after Proxa stopped at 100, in a room at `room`, with a command at `spoken`
    /// whose first words the recogniser gives 0.6 seconds later. True when it counts.
    func taken(_ tail: TimeInterval, room: Double, opened: TimeInterval, spoken: TimeInterval) -> Bool {
        var own = OwnSpeech()
        own.set(true, at: 90, tail: tail)
        own.set(false, at: 100, tail: tail)
        var clock = PhraseClock()
        var time = 100 + opened
        while time < 100 + spoken + 1.2 {
            time += 0.02
            clock.sample(rms: time >= 100 + spoken ? 0.05 : room, duration: 0.02, at: time)
            if time >= 100 + spoken + 0.6 { clock.words(at: time) }
        }
        return !own.overlaps(captureFrom: clock.start(at: time))
    }
    for tail in [OwnSpeech.nearTail, OwnSpeech.farTail] {
        for room in [0.0002, 0.0005, 0.002, 0.004, 0.008] {
            check(taken(tail, room: room, opened: 0.2, spoken: 6), "a command six seconds later counts: room \(room), tail \(tail)")
            check(!taken(tail, room: room, opened: 0.05, spoken: 0.3), "one in the echo does not: room \(room), tail \(tail)")
        }
    }
    check(taken(1, room: 0.002, opened: 0.2, spoken: 1.6), "nor does a short pause lose a command")
    // Proxa's last sentence reaches the recogniser late, and something else is heard in between.
    for delay in [0.6, 1.2, 1.6, 2.0, 2.4, 2.9] {
        for noise in [10.3, 10.6, 11.1] where noise < 10 + delay + 0.5 {
            var own = OwnSpeech()
            own.set(true, at: 0)
            own.set(false, at: 10)
            var clock = PhraseClock()
            var time = 4.0
            while time < 10 + delay {
                time += 0.02
                clock.sample(rms: time < 10 ? 0.03 : abs(time - noise) < 0.1 ? 0.05 : 0.002, duration: 0.02, at: time)
            }
            clock.words(at: time)
            check(own.overlaps(captureFrom: clock.start(at: time)), "Proxa's own late words are not the person's: \(delay) \(noise)")
        }
    }
    // Proxa's own words, then a noise. The words keep their own time.
    var own = OwnSpeech()
    own.set(true, at: 90)
    own.set(false, at: 100)
    var clock = PhraseClock()
    var time = 95.0
    while time < 106 {
        time += 0.02
        let page = time < 100, noise = time > 103 && time < 103.3
        clock.sample(rms: page ? 0.03 : noise ? 0.05 : 0.002, duration: 0.02, at: time)
        if time >= 98 { clock.words(at: time) }
    }
    check(own.overlaps(captureFrom: clock.start(at: time)), "a noise after a page never makes the page's words the person's")
    // The page's last words reach the recogniser after a cough.
    var late = PhraseClock()
    time = 98
    while time < 101.3 {
        time += 0.02
        late.sample(rms: time < 100 ? 0.03 : time > 101.1 ? 0.05 : 0.002, duration: 0.02, at: time)
    }
    late.words(at: time)
    check(own.overlaps(captureFrom: late.start(at: time)), "words that came late are taken as the page's")
    // A microphone that starts with digital silence has not measured the room.
    var starting = PhraseClock()
    time = 100.2
    while time < 104.6 {
        time += 0.02
        starting.sample(rms: time < 100.4 ? 0 : time > 104 ? 0.05 : 0.002, duration: 0.02, at: time)
    }
    starting.words(at: time)
    check(!own.overlaps(captureFrom: starting.start(at: time)), "the first silent buffers do not pin a command to the start")
    // Words with no sound over the room at all.
    var silent = PhraseClock()
    silent.words(at: 101.8)
    check(own.overlaps(captureFrom: silent.start(at: 101.8)), "with no burst, the earliest time is used")
}

private func checkSoundOutput() {
    check(SoundOutput.silent(mutes: [true, nil, nil], volumes: [0.5, nil, nil]), "muted")
    check(SoundOutput.silent(mutes: [false, nil, nil], volumes: [0, nil, nil]), "volume at zero")
    check(SoundOutput.silent(mutes: [nil, nil, nil], volumes: [nil, 0, 0]) && SoundOutput.silent(mutes: [nil, true, true], volumes: [nil, 0.4, 0.4]), "by channel")
    check(!SoundOutput.silent(mutes: [nil, nil, nil], volumes: [nil, 0, 0.3]) && !SoundOutput.silent(mutes: [nil, false, true], volumes: [nil, nil, nil]), "one side can be heard")
    check(!SoundOutput.silent(mutes: [nil, nil, nil], volumes: [nil, nil, nil]) && !SoundOutput.silent(mutes: [], volumes: []), "unknown is not silent")
    check(!SoundOutput.silent(mutes: [false, nil, nil], volumes: [0.2, 0, 0]), "the main volume decides")
}

private func checkCardSpeechPins() {
    func source(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
    let island = source("apps/macos/Island.swift")
    let describe = island.range(of: "CardVoice.shared.describe(request.id,words)")
    let finished = island.range(of: "self.island.turn?.finished(after:")
    let listen = island.range(of: "self.listenForApproval(current,origin:origin)")
    check(describe != nil && finished != nil && listen != nil, "pin: every card goes through the description")
    if let describe, let finished, let listen {
        check(describe.lowerBound < finished.lowerBound && finished.lowerBound < listen.lowerBound, "pin: speech, then its end, then listening")
    }
    let review = source("apps/macos/DriveReview.swift")
    check(review.contains("island.deadline == scope.deadline, island.turn?.listens == true else { return nil }"), "pin: no answer counts on a card that was not read out")
    check(island.contains("if !request.action.leased, island.request != nil"), "pin: a card tied to a screen reading is never made longer")
    let ear = source("apps/macos/CardStopEar.swift")
    check(ear.contains("capture.execute = { [weak self, weak capture] _ in self?.drop(capture, failed: false) }")
          && ear.contains("capture.review = { [weak self, weak capture] _ in self?.drop(capture, failed: false) }")
          && ear.contains("capture.stopFilter = { CardSpeech.stops($0, script: script) }"), "pin: the microphone during a reading hears only Stop")
    let voiceSource = source("apps/macos/Voice.swift")
    check(voiceSource.contains("if effect == .stop, let stopFilter = stopFilter, !stopFilter(text) {"), "pin: its Stop is checked against the card's own words")
    let steps = source("apps/macos/AgentExecutor.swift")
    check(steps.contains("if case .same = look.verdict { fresh.takenAt = reading.takenAt; return }") && steps.contains("self.review.dismiss()"),
          "pin: a changed screen closes the card")
    check(steps.components(separatedBy: "behindCard:true").count == 2 && steps.contains("numbered:named != nil,behindCard:true)\n                        // No reading"),
          "pin: only the look behind the open card leaves Proxa's own windows out")
    check(steps.contains("refusal = ReRead.noTimeLine"), "pin: a step that cannot be said in time gets no card, and says why")
    check(steps.contains("if result == .refused, let why = ReRead.told(refusal) { CardVoice.shared.line(why) }"), "pin: why a step was refused is said aloud")
    let main = source("apps/macos/main.swift")
    check(main.contains("if self.heardOwnVoice { self.answerOwnVoice(text); return }"), "pin: Drive checks for Proxa's own voice before anything else runs")
    let voice = source("apps/macos/CardVoice.swift")
    check(!voice.contains("print(") && !voice.contains("NSLog") && !voice.contains("Logger"), "pin: a card's words are never logged")
    let agent = source("apps/macos/AgentReview.swift")
    check(agent.contains("CardVoice.shared.describe(request,script,progress:") && agent.contains("room:cap"), "pin: the planned step card is read aloud within its task's time")
}
