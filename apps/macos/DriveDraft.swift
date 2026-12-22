import Foundation

/// What a snippet command learned from the memory queue. `loaded` is nil when the store could not be used.
enum DriveSnippetResult {
    case loaded([MemorySnapshot.Snippet]?)
    case saved(Bool,String)
}

/// Snippets already read off the main thread, shown to the same lookup the store would answer. It never saves.
struct FixedSnippets: SnippetSource {
    let items:[MemorySnapshot.Snippet]?

    func snippets() -> [MemorySnapshot.Snippet]? { items }
    func save(name:String, text:String) -> Bool { false }
}

@MainActor extension App {
    /// Only the current final can edit the volatile local draft. No payload
    /// passes through the desktop, vocabulary or navigation router.
    func applyDriveDraft(_ edit:DriveDraftEdit, capture:(ticket:UUID,revision:UUID)?, snippets:DriveSnippetResult? = nil) {
        // A snippet command comes back here once its store work has ended. A Stop in between changed the ticket,
        // and then nothing is shown or applied: Stop wins.
        if snippets != nil, capture?.ticket != ticket { return }
        guard model.continuous, model.mode == .selfDrive, !model.practice, !model.guided,
              !model.meetingLive, !model.meetingDraft, !model.checking, !model.recovered,
              model.input.isEmpty, !voice.active, island.request == nil, !island.exclusive,
              !island.paused, island.phase == .listening || island.phase == .thinking else { return }

        func feedback(_ message:String, success:Bool = false) {
            model.heard = ""
            model.plan = ""
            reportCaptureStatus(message)
            // Already set and announced as the status line: shown only, so it is said once.
            bubble.showRetryCue(message,told:nil)
            finish(message,outcome:success ? .verified : .failed)
        }
        guard let capture, capture.ticket == ticket, capture.revision == model.revision else {
            feedback("Draft changed. Try again")
            return
        }
        var updated = draft
        let event:ActivityItem.Event
        let message:String
        var dictated:DictationResult?
        var learned:LearnedEntry?
        switch edit {
        case .add(let phrase):
            dictated = shapeDictation(phrase)
            // "Verbatim:" with nothing after it leaves nothing to add.
            if let dictated, dictated.shaped.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                feedback(DictationPipeline.statusLine("Nothing to add",result:dictated,wordings:false))
                return
            }
            guard updated.append(dictated?.shaped ?? phrase) else { feedback("Draft full"); return }
            event = .added
            message = "Added to draft"
        case .replace(let phrase):
            guard updated.replaceLatest(with:phrase) else { feedback("No phrase replaced"); return }
            event = .edited
            message = "Phrase replaced"
        case .replaceWords(let count,let words):
            guard let last = updated.latest,
                  let replacement = Vocabulary.replacingLastWords(count,with:words,in:last),
                  updated.replaceLatest(with:replacement) else {
                feedback("Check the last words")
                return
            }
            event = .edited
            message = count == 1 ? "Last word replaced" : "Last words replaced"
        case .change(let entry):
            guard let last = updated.latest,
                  let replacement = Vocabulary.uniqueCorrection(entry,in:last),
                  updated.replaceLatest(with:replacement) else {
                feedback("Need one matching phrase")
                return
            }
            event = .edited
            message = "Draft corrected"
            learned = learnCorrection(heard:entry.heard,spelling:entry.spelling)
        case .insertSnippet(let name):
            guard case .loaded(let found)? = snippets else {
                // The Keychain and the file lock can take seconds, so the read runs on the memory queue.
                bubble.showRetryCue("Working",told:.progress)
                MemoryWork.shared.run({ MemorySnippetSource.shared.snippets() }) { [weak self] result in
                    self?.applyDriveDraft(edit,capture:capture,snippets:.loaded(result ?? nil))
                }
                return
            }
            let added = DraftSnippets.insert(name, into:updated, from:FixedSnippets(items:found))
            guard let next = added.draft else { feedback(added.message); return }
            updated = next
            event = .added
            message = added.message
        case .saveSnippet(let name):
            guard case .saved(let saved, let words)? = snippets else {
                let held = updated
                bubble.showRetryCue("Working",told:.progress)
                MemoryWork.shared.run(always: true, { DraftSnippets.save(name, draft:held, to:MemorySnippetSource.shared) }) { [weak self] result in
                    // Stop does not drop the write. A Forget queued after it removes what it wrote.
                    let outcome = result ?? (false,"Nothing was saved")
                    self?.applyDriveDraft(edit,capture:capture,snippets:.saved(outcome.saved,outcome.message))
                }
                return
            }
            feedback(words, success:saved)
            return
        case .undo, .redo:
            let redo = edit == .redo
            guard let history = driveDraftHistory, history.revision == model.revision,
                  history.redo == redo, redo ? updated.canRedo : updated.canUndo else {
                feedback(redo ? "Nothing to redo" : "Nothing to undo")
                return
            }
            // Undoing the correction that taught a pair takes the pair back out of the store.
            if !redo, let taught = LearnedCorrection.last, taught.revision == model.revision {
                LearnedCorrection.last = nil
                unlearnCorrection(taught.entry)
            }
            if redo { updated.redo() } else { updated.undo() }
            event = redo ? .restored : .undone
            message = redo ? "Draft edit restored" : "Draft edit undone"
        case .invalid:
            feedback("Check the draft command")
            return
        }
        draft = updated
        LearnedCorrection.last = learned.map { (model.revision,$0) }
        if case .add = edit { holdDictationInsertion(dictated) }
        driveDraftHistory = (model.revision,edit == .undo)
        note(event,reversible:edit != .undo)
        if let dictated, draft.latest == dictated.shaped {
            let others = voice.deliveredDraft?.choices ?? []
            // What was said is offered as soon as the deterministic text is in, whatever the model does later.
            offerSpokenWording(dictated,others:others)
            rewriteDictation(dictated,others:others)
        } else if case .add(let phrase) = edit, let options = voice.deliveredDraft,
           options.original == phrase, draft.latest == phrase {
            offerWordings(options)
        }
        // One high-priority line names the edit, every override or style phrase taken off the text and the
        // wordings hint, so nothing is dropped between two announcements.
        feedback(DictationPipeline.statusLine(message,result:dictated,wordings:model.wordings != nil),success:true)
    }

    func checkDriveDraft() {
        stop()
        let original = draft
        let activity = model.activity
        let savedWake = model.requireWake
        defer {
            stop()
            draft = original
            model.activity = activity
            model.requireWake = savedWake
        }
        model.continuous = true
        model.requireWake = false
        draft = Draft()
        func say(_ words:String, stale:Bool = false) {
            driveTask?.cancel()
            driveTask = nil
            ticket = UUID()
            draftCapture = (ticket,stale ? UUID() : model.revision)
            present(.thinking)
            driveHeard(words)
            precondition(draftCapture == nil && driveTask != nil && model.continuous)
            precondition(island.request == nil && island.launchPlan == nil && island.undo == nil)
        }
        say("Add to draft no wake")
        say("Proxa add to draft stale",stale:true)
        say("Proxa add to draft a\nb")
        say("Proxa\tmake a note unsafe")
        precondition(draft.text.isEmpty)
        say("Proxa add to draft Open Chrome")
        precondition(draft.text == "Open Chrome")
        say("Proxa add to draft Meet on Tuesday.")
        say("Proxa change Tuesday to Thursday")
        precondition(draft.text == "Open Chrome Meet on Thursday.")
        say("Proxa undo draft")
        say("Proxa undo draft")
        precondition(draft.text == "Open Chrome Meet on Tuesday.")
        say("Proxa redo draft")
        precondition(draft.text == "Open Chrome Meet on Thursday.")
        say("Proxa replace last phrase with bus stop")
        precondition(draft.text == "Open Chrome bus stop")
        say("Proxa replace last phrase with Hey,   Sam.")
        precondition(draft.latest == "Hey,   Sam.")
        say("Replace last word with Friday")
        say("Proxa replace last word with Friday",stale:true)
        precondition(draft.latest == "Hey,   Sam.")
        say("Proxa replace last word with Friday.")
        precondition(draft.latest == "Hey,   Friday.")
        say("Proxa undo draft")
        precondition(draft.latest == "Hey,   Sam.")
        say("Proxa restore draft")
        precondition(draft.latest == "Hey,   Friday.")
        say("Proxa replace last phrase with one one")
        say("Proxa change one to two")
        precondition(draft.latest == "one one")
        say("Proxa replace last word with two")
        precondition(draft.latest == "one two")
        say("Proxa replace last two words with Open Chrome")
        precondition(draft.latest == "Open Chrome")
        say("Proxa replace last three words with bus stop")
        precondition(draft.latest == "Open Chrome")
        precondition(draft.append("external edit"))
        say("Proxa undo draft")
        precondition(draft.latest == "external edit")
        driveHeard("Proxa replace last word with Proxa stop")
        precondition(!model.continuous && driveTask == nil && driveDraftHistory == nil)
        precondition(draft.latest == "external edit")
        model.continuous = true
        driveHeard("Proxa add to draft text Proxa stop")
        precondition(!model.continuous && driveTask == nil && driveDraftHistory == nil)
        precondition(draft.latest == "external edit")
    }
}
