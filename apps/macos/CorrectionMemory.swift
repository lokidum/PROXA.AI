import Foundation

/// The encrypted memory store seen as a correction sink. Used only when the person corrects a dictated word
/// with the learning key on. Says "unavailable" (nil) when memory is off in this launch or cannot be used.
struct MemoryCorrectionSink: CorrectionSink {
    let store: MemoryStore?

    static var shared: MemoryCorrectionSink { MemoryCorrectionSink(store: Memory.shared) }

    func corrections() -> [MemorySnapshot.Correction]? {
        guard let store, case .available = store.status else { return nil }
        return store.load().corrections
    }

    func save(app: String, heard: String, spelling: String) -> Bool {
        guard let store, case .available = store.status else { return false }
        var saved = false
        guard (try? store.update { saved = $0.saveCorrection(app: app, heard: heard, spelling: spelling) }) != nil else { return false }
        return saved
    }
}

@MainActor extension App {
    /// The person has just corrected a word. With the learning key on, keeps the wrong and right forms and the
    /// app they were typed into. Never the sentence, and never anything when the key is off.
    func learnCorrection(heard: String, spelling: String, sink: CorrectionSink? = nil) {
        let enabled = ExperimentalFlags.effective(CorrectionLearning.key)
        guard enabled, let record = CorrectionLearning.record(enabled: enabled, app: appWorkspace.active?.bundle,
                                                              heard: heard, spelling: spelling) else { return }
        _ = CorrectionLearning.learn(record, into: sink ?? MemoryCorrectionSink.shared)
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
        var results: [(target: ForgetEverything.Target, removed: Bool)] = []
        for target in ForgetEverything.targets(options) {
            switch target {
            case .memoryFile:
                guard let store = Memory.shared else { wordError("Memory is off in this launch."); results.append((target, false)); continue }
                results.append((target, (try? store.forgetAll(keepingSpellings: !options.spellings)) != nil))
            case .spellings:
                results.append((target, forgetSavedSpellings()))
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
        meetingRecords.discardSavedLink()
        openWords()
    }

    /// Removes the saved spellings from this Mac (the encrypted store and any old plain file) and from the open
    /// session, keeping any temporary ones. The memory file itself was already deleted just before this.
    private func forgetSavedSpellings() -> Bool {
        var kept = Vocabulary()
        for entry in model.vocabulary.entries where !entry.saved { _ = kept.put(entry) }
        guard let spellings, spellings.forgetSaved() else { return false }
        model.vocabulary = kept
        model.spellingNotice = ""
        return true
    }
}

extension Notification.Name {
    /// Posted after the Forget everything card was confirmed, so the Settings summary can read the files again.
    static let proxaMemoryForgotten = Notification.Name("proxa.memory.forgotten")
}
