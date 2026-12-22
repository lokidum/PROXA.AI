import Foundation

/// The last correction learned from a Drive draft edit, with the draft revision that edit made. Undoing exactly
/// that edit takes the pair out of the encrypted store again, but only when that edit created it. In memory only,
/// and cleared by Forget everything.
@MainActor enum LearnedCorrection {
    static var last: (revision: UUID, entry: LearnedEntry)?
}

@MainActor extension App {
    /// The person has just corrected a word. With the learning key on, keeps the wrong and right forms and the
    /// app they were typed into. Never the sentence, and never anything when the key is off.
    /// Returns what was queued, so an undo of the same edit can take it back if this edit created it.
    @discardableResult
    func learnCorrection(heard: String, spelling: String, sink: CorrectionSink? = nil) -> LearnedEntry? {
        let enabled = ExperimentalFlags.effective(CorrectionLearning.key)
        guard enabled, let record = CorrectionLearning.record(enabled: enabled, app: appWorkspace.active?.bundle,
                                                              heard: heard, spelling: spelling) else { return nil }
        let entry = LearnedEntry(record: record, generation: Memory.shared?.generation)
        // A sink given by a check runs at once and touches no store. The real one runs on the memory queue, so a
        // Keychain prompt or a second copy holding the file lock never freezes the panel or delays Stop.
        if let sink { entry.created = CorrectionLearning.learnNew(record, into: sink).created; return entry }
        // Always: Stop does not drop a correction. A Forget runs behind it in the queue and removes it.
        MemoryWork.shared.run(always: true) { entry.created = CorrectionLearning.learnNew(record, into: MemoryCorrectionSink.shared).created }
        return entry
    }

    /// The person undid the draft edit that taught `entry`: take the pair back out of the store, queued behind
    /// the save so it always runs after it, and only if that save created it. A Forget everything since then
    /// means nothing is written at all (`MemoryCorrectionSink.since`).
    func unlearnCorrection(_ entry: LearnedEntry) {
        MemoryWork.shared.run(always: true) { _ = entry.undo(into: MemoryCorrectionSink(store: Memory.shared, since: entry.generation)) }
    }

    /// A whole-phrase correction: only the one changed run of words is learned.
    func learnPhraseCorrection(original: String, revised: String) {
        guard ExperimentalFlags.effective(CorrectionLearning.key),
              let pair = CorrectionLearning.pair(original: original, revised: revised) else { return }
        learnCorrection(heard: pair.heard, spelling: pair.spelling)
    }

    /// "Proxa, forget everything" heard from the microphone in Drive. Shows the card and nothing else: the
    /// person clicks, and Cancel is the default. Meeting audio and screen text never reach this.
    func askForgetEverything(_ raw: String) -> Bool {
        guard ForgetEverything.shouldAsk(raw, enabled: ExperimentalFlags.effective(CorrectionLearning.key),
                                         source: .microphone, meetingLive: model.meetingLive) else { return false }
        showForgetCard()
        return true
    }

    /// The one "Forget everything" card, with its two ticked options. The spoken phrase and the Settings
    /// button both come here, so they cannot differ. False when something else is on screen or a meeting is
    /// being recorded, and then nothing is shown and nothing is deleted.
    @discardableResult
    func presentForgetCard() -> Bool {
        guard !model.meetingLive, island.request == nil, !island.exclusive else { return false }
        showForgetCard()
        return true
    }

    private func showForgetCard() {
        ForgetChoice.shared.reset()
        ask(.init(action: .word(.forgetMemory), title: ForgetEverything.title,
                  detail: ForgetEverything.detail(ForgetChoice.shared.options),
                  symbol: "trash", confirm: ForgetEverything.confirm))
    }

    /// After the click only. The memory file always goes. Saved spellings and the activity history go only if
    /// their boxes were ticked on the card. Nothing here is logged or noted, so the history is left empty.
    func forgetMemoryConfirmed() {
        let options = ForgetChoice.shared.options
        let targets = ForgetEverything.targets(options)
        // Everything queued before this click is dropped, so a correction learned a moment ago cannot land after it.
        MemoryWork.shared.forgotten()
        // An undo after this must not touch the store again.
        LearnedCorrection.last = nil
        armMeetingAlerts()
        meetingRecords.forgetClicked()
        guard let store = Memory.shared else {
            wordError("Memory is off in this launch.")
            let service = targets.contains(.spellings) ? spellings : nil
            MemoryWork.shared.run(always: true, { service?.forgetSaved() }) { [weak self] removed in
                self?.finishForget(targets, memoryRemoved: false, spellingsRemoved: removed ?? nil)
            }
            return
        }
        // The Keychain and the file lock can take seconds. Show a plain line and do the work off the main thread.
        model.wordNotice = ForgetEverything.workingNotice
        reportCaptureStatus(model.wordNotice)
        openWords()
        let keep = !options.spellings
        let service = targets.contains(.spellings) ? spellings : nil
        // The memory file goes first, then the saved spellings, in that order, on the one queue. This job is never
        // dropped: it is the Forget itself.
        MemoryWork.shared.run(always: true, { () -> (memory: Bool, spellings: Bool?) in
            let removed = store.forgetAllRecorded(keepingSpellings: keep)
            return (removed, service?.forgetSaved())
        }) { [weak self] outcome in
            self?.finishForget(targets, memoryRemoved: outcome?.memory ?? false, spellingsRemoved: outcome?.spellings)
        }
    }

    /// The rest of Forget everything, on the main actor once the memory file step has ended.
    private func finishForget(_ targets: [ForgetEverything.Target], memoryRemoved: Bool, spellingsRemoved: Bool?) {
        var results: [(target: ForgetEverything.Target, removed: Bool)] = []
        for target in targets {
            switch target {
            case .memoryFile:
                results.append((target, memoryRemoved))
            case .spellings:
                results.append((target, applyForgottenSpellings(spellingsRemoved)))
            case .history:
                model.activity = []
                historyStore?.clear()
                results.append((target, true))
            }
        }
        ForgetChoice.shared.reset()
        model.wordNotice = ForgetEverything.notice(results)
        report(model.wordNotice)
        island.phase = .idle
        NotificationCenter.default.post(name: .proxaMemoryForgotten, object: nil)
        savedMeetings.refresh()
        // Only the link: a save started after the click is an ordinary save and stays.
        meetingRecords.forgetEnded()
        openWords()
    }

    /// The saved spellings were removed from this Mac (the encrypted store and any old plain file) by the memory
    /// queue. This clears them from the open session too, keeping any temporary ones. `removed` is nil when there
    /// was no spelling service, which counts as not removed.
    private func applyForgottenSpellings(_ removed: Bool?) -> Bool {
        guard removed == true else { return false }
        var kept = Vocabulary()
        for entry in model.vocabulary.entries where !entry.saved { _ = kept.put(entry) }
        model.vocabulary = kept
        model.spellingNotice = ""
        return true
    }
}

extension Notification.Name {
    /// Posted after the Forget everything card was confirmed, so the Settings summary can read the files again.
    static let proxaMemoryForgotten = Notification.Name("proxa.memory.forgotten")
}
