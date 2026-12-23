import Foundation

/// "Proxa, clear the draft", the draft's one-step clear and Undo, the concealed marker on the Copy card, and the
/// pins that tie the app to those decisions. Nothing here touches the pasteboard, the Keychain or a microphone.
func checkDraftClear() {
    checkDraftClearPhrase()
    checkDraftClearGate()
    checkDraftClearUndo()
    checkDraftClearConfirmation()
    checkCopyConcealed()
    checkDraftClearPins()
}

private func checkDraftClearPhrase() {
    for phrase in ["Proxa, clear the draft", "proxa clear the draft", "Proxa. Clear the draft.", "Proxa, clear my draft",
                   "Proxa clear draft", "Proxy, clear the draft", "Peroxa clear the draft!", "PROXA CLEAR THE DRAFT"] {
        check(DraftClear.matches(phrase), "clear phrase accepted: \(phrase)")
    }
    let refused = ["clear the draft", "Clear the draft", "Proxa, clear the draft please", "Proxa, clear the draft and send it",
                   "Proxa, clear captions", "Proxa, clear", "Proxa, clear all", "Proxa, delete the draft", "Proxa, clear the drafts",
                   "Proxa, clear the draft. Proxa, clear the draft", "Proxa add to draft clear the draft", "Proxa, forget everything",
                   "Proxa, clear the\ndraft", "Proxa, clear the draft\t", ", Proxa clear the draft",
                   "Proxa, scratch that", "Proxa, undo draft", "", " ", "Proxa"]
    for phrase in refused {
        check(!DraftClear.matches(phrase), "clear phrase refused: \(phrase)")
    }
    check(!DraftClear.matches("Proxa, clear the draft " + String(repeating: "a", count: 80)), "an overlong phrase is refused")
    // The clear is not a draft edit or a command, so no other route can claim or run it.
    check(DriveDraftEdit.parse("clear the draft") == nil && Command.parse("clear the draft") == nil, "no other parser claims the phrase")
    check(Command.parse("scratch that") == .undoDraft, "scratch that still undoes one phrase")
    check(DraftClear.wordCount("") == 0 && DraftClear.wordCount("  \n ") == 0, "an empty draft has no words")
    check(DraftClear.wordCount("one") == 1 && DraftClear.wordCount("one two\nthree  four") == 4, "words are counted between spaces and lines")
    check(DraftClear.detail(words: 1) == "1 word will be removed from the draft. Undo straight away brings it back.", "card line for one word")
    check(DraftClear.detail(words: 12) == "12 words will be removed from the draft. Undo straight away brings it back.", "card line states the count")
    let lines = [DraftClear.title, DraftClear.confirm, DraftClear.emptyLine, DraftClear.clearedLine, DraftClear.changedLine,
                 DraftClear.expiredLine, DraftClear.detail(words: 3), DraftClear.phrase]
    for line in lines { check(!line.contains("\u{2013}") && !line.contains("\u{2014}"), "no dashes: \(line)") }
}

private func checkDraftClearGate() {
    // Every combination of the five facts, with an empty and a filled draft: 64 rows against a plain reference.
    for bits in 0..<32 {
        for words in [0, 7] {
            let facts = DraftClear.Facts(heard: bits & 1 != 0, meetingLive: bits & 2 != 0, meetingDraft: bits & 4 != 0,
                                         practice: bits & 8 != 0, guided: bits & 16 != 0, words: words)
            let blocked = facts.meetingLive || facts.meetingDraft || facts.practice || facts.guided
            let expected: DraftClear.Decision
            if !facts.heard || blocked {
                expected = .ignore
            } else if words == 0 {
                expected = .empty
            } else {
                expected = .ask(words: words)
            }
            check(DraftClear.decide(facts) == expected, "clear gate \(bits) words \(words)")
            // In a meeting nothing is ever asked or cleared, whatever else is true.
            if facts.meetingLive { check(DraftClear.decide(facts) == .ignore, "ignored in a meeting \(bits)") }
        }
    }
    for bits in 0..<32 {
        let moment = DraftClear.Moment(sameDraft: bits & 1 != 0, meetingLive: bits & 2 != 0, meetingDraft: bits & 4 != 0,
                                       practice: bits & 8 != 0, guided: bits & 16 != 0)
        let expected = moment.sameDraft && !moment.meetingLive && !moment.meetingDraft && !moment.practice && !moment.guided
        check(DraftClear.mayClear(moment) == expected, "clear is checked again at the confirmation \(bits)")
    }
}

private func checkDraftClearUndo() {
    var draft = Draft()
    check(!draft.clear() && !draft.canUndo && !draft.hasText, "an empty draft has nothing to clear")
    _ = draft.append("Hello there")
    _ = draft.append("\n")
    _ = draft.append("Second line here")
    check(draft.hasText, "a filled draft has text")
    let before = draft.text
    check(draft.clear() && draft.text.isEmpty && draft.latest == nil, "clear empties the whole draft in one step")
    check(draft.canUndo && !draft.hasText && !draft.canRedo, "after a clear Undo is possible but there is no text to copy, read or insert")
    draft.undo()
    check(draft.text == before && draft.hasText, "one Undo puts all of it back")
    check(!draft.canRedo, "the clear itself is not redoable")
    // Redo history from before the clear comes back when the clear is undone.
    var redoing = Draft()
    _ = redoing.append("one")
    _ = redoing.append("two")
    redoing.undo()
    check(redoing.canRedo && redoing.text == "one", "a phrase is waiting to be redone")
    check(redoing.clear() && !redoing.canRedo, "a clear drops the redo from view")
    redoing.undo()
    check(redoing.text == "one" && redoing.canRedo, "undoing the clear restores the redo history")
    redoing.redo()
    check(redoing.text == "one two", "and the redo still works")
    // New text after a clear drops the cleared draft from memory: Undo never brings it back.
    check(draft.clear(), "clear again")
    check(draft.append("New"), "a new phrase after a clear")
    check(draft.text == "New" && !draft.canRedo, "the new phrase starts a fresh history")
    draft.undo()
    check(draft.text.isEmpty, "Undo removes the new phrase")
    check(!draft.canUndo, "the cleared draft is gone for good once new text was added")
    draft.undo()
    check(draft.text.isEmpty, "a further Undo brings nothing back")
    // A correction or a redo after a clear also drops it, and a second clear replaces it.
    var corrected = Draft()
    _ = corrected.append("Meet on Tuesday")
    check(corrected.replaceLatest(with: "Meet on Thursday"), "correct the last phrase")
    check(corrected.clear(), "clear a corrected draft")
    corrected.undo()
    check(corrected.text == "Meet on Thursday", "restored as it was before the clear")
    corrected.undo()
    check(corrected.text == "Meet on Tuesday", "the correction is still undoable afterwards")
    corrected.undo()
    check(corrected.text.isEmpty && !corrected.canUndo, "and nothing older was kept")
    var twice = Draft()
    _ = twice.append("first")
    check(twice.clear(), "clear once")
    check(!twice.clear(), "a second clear of an empty draft does nothing")
    twice.undo()
    check(twice.text == "first", "the first clear is still the one restored")
}

private func checkDraftClearConfirmation() {
    // The spoken confirmation uses the existing grammar, with the card's own word.
    check(Drive.confirms("Proxa, confirm clear", action: DraftClear.confirm), "spoken confirm: Proxa confirm clear")
    check(Drive.confirms("Proxy, confirm clear.", action: DraftClear.confirm) && Drive.confirms("Peroxa confirm clear", action: DraftClear.confirm),
          "spoken confirm: the recognised wake names")
    for near in ["Confirm clear now.", "Confirm clear", "Proxa confirm clear now", "Proxa, please confirm clear", "Proxa confirm",
                 "Proxa confirm clear clear", "confirm clear proxa", "Proxa, confirm clean", "Proxa confirm clear all", "Hey Proxa confirm clear", ""] {
        check(!Drive.confirms(near, action: DraftClear.confirm), "near miss refused: \(near)")
    }
    check(!Drive.confirms("Proxa confirm open", action: DraftClear.confirm), "an Open confirmation does not clear")
    check(!Drive.confirms("Proxa confirm clear", action: "Open"), "a clear confirmation does not open")
    check(!Drive.confirms("Proxa confirm clear", action: "Search"), "a clear confirmation does not search")
    check(!Drive.confirms("Proxa, clear the draft", action: DraftClear.confirm), "the request is not its own confirmation")
    check(!Drive.confirms("Proxa confirm clear it", action: DraftClear.confirm), "only the exact phrase confirms")
    check(Drive.confirms("Proxa confirm open", action: "Open") && Drive.confirms("Confirm search now", action: "Search")
          && Drive.confirms("Confirm open now.", action: "Open") && Drive.confirms("Proxa, confirm search", action: "Search"),
          "the Open and Search confirmations are unchanged")
    check(!Drive.confirms("Proxy confirm open", action: "Open") && !Drive.confirms("Confirm open", action: "Open"),
          "the Open card still takes only its two forms")
    // The forget a routine card follows the same rule with its own word.
    check(Drive.confirms("Proxa, confirm forget.", action: RoutineWords.confirm) && Drive.confirms("Proxy confirm forget", action: RoutineWords.confirm),
          "spoken confirm: Proxa confirm forget")
    for near in ["forget", "Forget.", "Proxa forget", "Confirm forget", "Confirm forget now", "Proxa confirm", "Proxa confirm forget now",
                 "Proxa confirm forget it", "Proxa confirm forget everything", "Proxa, forget routine Tidy", "Hey Proxa confirm forget",
                 "Proxa confirm clear", "Proxa confirm open", ""] {
        check(!Drive.confirms(near, action: RoutineWords.confirm), "the forget card refuses: \(near)")
    }
    for action in ["Open", "Search", DraftClear.confirm] {
        check(!Drive.confirms("Proxa confirm forget", action: action), "a forget confirmation answers no other card: " + action)
    }
    // Proxa's own voice never confirms a card. Cancel counts at all times.
    for action in ["Open", "Search", DraftClear.confirm, RoutineWords.confirm] {
        let yes = "Proxa, confirm " + action.lowercased() + "."
        check(ApprovalAnswer.decide(yes, action: action, overlapped: false) == .confirm, "a clean confirmation counts: " + action)
        check(ApprovalAnswer.decide(yes, action: action, overlapped: true) == .ownVoice, "one over Proxa's voice does not: " + action)
        for overlapped in [false, true] {
            check(ApprovalAnswer.decide("Proxa, cancel.", action: action, overlapped: overlapped) == .cancel, "cancel always counts: " + action)
            check(ApprovalAnswer.decide("something else", action: action, overlapped: overlapped) == .noMatch, "other words are no match: " + action)
        }
        check(ApprovalAnswer.decide("the page went on Proxa cancel", action: action, overlapped: true) == .cancel, "cancel over a reading: " + action)
        check(ApprovalAnswer.decide("the page went on Proxa cancel", action: action, overlapped: false) == .noMatch, "exact when quiet: " + action)
    }
    var own = OwnSpeech()
    check(own.wait(at: 10) == 0 && !own.overlaps(captureFrom: 10), "never spoken: the microphone may open")
    own.set(true, at: 10)
    check(own.wait(at: 11) == nil && own.overlaps(captureFrom: 9) && own.overlaps(captureFrom: 11), "speaking: it may not")
    own.set(false, at: 12)
    check(own.wait(at: 12) == OwnSpeech.nearTail && own.wait(at: 12 + OwnSpeech.nearTail) == 0, "it waits for the echo")
    check(own.overlaps(captureFrom: 11) && own.overlaps(captureFrom: 12.5) && !own.overlaps(captureFrom: 12 + OwnSpeech.nearTail), "speech and its echo overlap")
    own.set(false, at: 20)
    check(own.endedAt == 12, "an end with no start changes nothing")
    check(OwnSpeech.nearTail == WakeGate.Settings().echoTail, "the wake gate's own tail")
    // Every voice Proxa has goes through ReadAloud, which marks it. A second synthesiser would speak unmarked.
    // The say tool, started as a process, would too.
    var scanned = 0
    var speakers: [String] = []
    // One tool times the teacher's voice, with no sound, and is never part of the app.
    let timing = "tools/TeacherVoiceCheck.swift"
    for folder in ["apps", "core", "tools"] {
        let files = (FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] ?? []).filter { $0.hasSuffix(".swift") }
        for file in files {
            scanned += 1
            let text = (try? String(contentsOfFile: folder + "/" + file, encoding: .utf8)) ?? ""
            if speaksForItself(text) { speakers.append(folder + "/" + file) }
        }
    }
    check(scanned > 200 && speakers == ["apps/macos/ReadAloud.swift", timing], "pin: only ReadAloud speaks: " + speakers.joined(separator: ", "))
    let tool = (try? String(contentsOfFile: timing, encoding: .utf8)) ?? ""
    check(tool.contains("synth.write(line)") && !tool.contains(".speak("), "pin: that tool renders to memory and plays nothing")
    // The check scripts make their sample phrases as files, and never say one aloud. sbom.sh only looks for the words.
    let scripts = (FileManager.default.enumerator(atPath: "tools")?.allObjects as? [String] ?? []).filter { $0.hasSuffix(".sh") && $0 != "sbom.sh" }
    var made = 0
    for file in scripts {
        let text = (try? String(contentsOfFile: "tools/" + file, encoding: .utf8)) ?? ""
        for line in text.components(separatedBy: "\n") where line.contains("say -v") {
            made += 1
            check(line.contains(" -o "), "pin: a sample phrase goes to a file: " + file)
        }
    }
    check(made > 10, "the scripts were read")
    for line in ["let voice = AVSpeechSynthesizer()", "let voice: AVSpeechSynthesizer = .init()", "NSSpeechSynthesizer(voice: nil)",
                 "task.launchPath = \"/usr/bin/say\"", "let task = Process(); task.arguments = [\"say\", words]", "NSAppleScript(source: \"say \\\"hello\\\"\")"] {
        check(speaksForItself(line), "the scan finds it: " + line)
    }
    check(!speaksForItself("[\"say\", \"tell\"].contains(word)"), "the word say in a list of words is not speech")
    check(!Drive.confirms("Proxa confirm forget everything", action: "Forget everything") && !Drive.confirms("Proxa confirm clear all", action: "Clear all"),
          "no other card gained a spoken confirmation")
}

/// A speech synthesiser of either kind, the say tool by its path, or "say" in a file that starts processes or scripts.
private func speaksForItself(_ text: String) -> Bool {
    if text.contains("SpeechSynthesizer") || text.contains("/bin/say") { return true }
    let launches = ["Process()", "NSTask", "posix_spawn", "NSAppleScript", "osascript", "/bin/sh", "/bin/zsh", "/usr/bin/env"]
    guard launches.contains(where: { text.contains($0) }) else { return false }
    return text.contains("\"say\"") || text.contains("\"say ")
}

private func checkCopyConcealed() {
    check(ClipboardMarker.concealed == "org.nspasteboard.ConcealedType", "the concealed marker is the published type")
    check(!ClipboardMarker.concealedValue.isEmpty, "the marker has a value")
    let island = (try? String(contentsOfFile: "apps/macos/Island.swift", encoding: .utf8)) ?? ""
    guard let copy = island.range(of: "case let .copy(text,revision):"),
          let end = island.range(of: "case let .window(snapshot,choice)", range: copy.upperBound..<island.endIndex) else {
        check(false, "the Copy card is in Island.swift")
        return
    }
    let body = String(island[copy.lowerBound..<end.lowerBound])
    check(body.contains("board.changeCount == revision") && body.contains("draft.text.utf16.elementsEqual(text.utf16)"),
          "pin: the change count and draft checks are kept")
    check(body.contains("board.prepareForNewContents(with:.currentHostOnly)"), "pin: the copy stays on this Mac")
    check(body.contains("board.setString(text,forType:.string)"), "pin: the draft is written as a string")
    check(body.contains("NSPasteboard.PasteboardType(ClipboardMarker.concealed)"), "pin: the concealed marker is written beside it")
    let order = [body.range(of: "board.changeCount == revision"), body.range(of: "prepareForNewContents"),
                 body.range(of: "setString(text,forType:.string)"), body.range(of: "ClipboardMarker.concealed")]
    var inOrder = true
    var last: String.Index?
    for found in order {
        guard let found else { inOrder = false; break }
        if let previous = last, found.lowerBound < previous { inOrder = false }
        last = found.lowerBound
    }
    check(inOrder, "pin: the check comes before the write, and the marker after the string")
    check(!island.contains("TransientType"), "pin: the transient marker is not used")
    let marker = (try? String(contentsOfFile: "core/ClipboardMarker.swift", encoding: .utf8)) ?? ""
    check(!marker.contains("static let transient"), "pin: no transient marker is defined")
    check(!body.contains("print(") && !body.contains("NSLog") && !body.contains("os_log"), "pin: the copy path logs nothing")
}

private func checkDraftClearPins() {
    let console = (try? String(contentsOfFile: "apps/macos/Console.swift", encoding: .utf8)) ?? ""
    check(console.contains("wideButton(\"Read aloud\",action:owner.readPhrase).disabled(!model.draft.hasText)")
          && console.contains("wideButton(\"Copy\",action:owner.copyDraft).disabled(!model.draft.hasText)")
          && console.contains(".disabled(!model.draft.hasText || model.practice"), "pin: Copy, Read aloud and Insert follow the text, not Undo")
    check(console.contains("wideButton(\"Undo\",action:owner.undoPhrase).disabled(!model.draft.canUndo)"), "pin: Undo still follows canUndo")
    let main = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
    check(main.contains("guard draft.hasText else { report(\"Draft empty\"); return }"), "pin: Copy on an empty draft says so")
    let wave = (try? String(contentsOfFile: "apps/macos/WaveControls.swift", encoding: .utf8)) ?? ""
    check(wave.contains("request.isClearDraft ? \"Say “Proxa, confirm clear”\""), "pin: the clear card shows exactly the phrase it accepts")
    check(wave.contains("request.isForgetRoutine ? \"Say “Proxa, confirm forget”\""), "pin: the forget card shows exactly the phrase it accepts")
    let flow = (try? String(contentsOfFile: "apps/macos/DraftClearFlow.swift", encoding: .utf8)) ?? ""
    check(flow.contains("DraftClear.decide(facts)") && flow.contains("DraftClear.mayClear(moment)"), "pin: the flow asks the pure decisions")
    check(flow.contains("ask(.init(action: .clearDraft(plan)"), "pin: the clear goes through the standard review card")
    check(flow.contains("note(.draftCleared, reversible: true)") && flow.contains("undo: .undoDraft"), "pin: the clear is undone with the draft Undo")
    check(!flow.contains("detail: draft.text") && !flow.contains("print(") && !flow.contains("NSLog"),
          "pin: the card and the flow never carry or log the draft")
    let session = (try? String(contentsOfFile: "apps/macos/DriveSession.swift", encoding: .utf8)) ?? ""
    check(session.contains("if addressed != nil, askClearDraft(raw) { return }"), "pin: only speech addressed to Proxa asks")
    if let stop = session.range(of: "if parsed == .stop { stop(); return }"), let ask = session.range(of: "askClearDraft(raw)") {
        check(stop.lowerBound < ask.lowerBound, "pin: Stop is checked before the clear")
    } else {
        check(false, "pin: Stop comes first")
    }
    check(session.contains("case .launchPlan, .pointer, .clearDraft, .forgetRoutine:"), "pin: Cancel on the card keeps driving and keeps the draft")
    let island = (try? String(contentsOfFile: "apps/macos/Island.swift", encoding: .utf8)) ?? ""
    check(island.contains("case let .clearDraft(plan): clearDraftConfirmed(plan)"), "pin: approval runs the checked clear")
    check(island.contains("var spokenApproval:Bool { isLaunch || isClearDraft || isForgetRoutine }"), "pin: only launch, clear and forget a routine cards listen for a spoken confirmation")
    let review = (try? String(contentsOfFile: "apps/macos/DriveReview.swift", encoding: .utf8)) ?? ""
    check(review.contains("guard request.spokenApproval, model.continuous else { return }"), "pin: the spoken confirmation needs Drive on")
    let words = (try? String(contentsOfFile: "apps/macos/Words.swift", encoding: .utf8)) ?? ""
    check(words.contains("case draftCleared = \"Draft cleared\""), "pin: the history names the clear without any text")
}
