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
        ask(.init(action: .word(.forgetMemory), title: ForgetEverything.title, detail: ForgetEverything.detail,
                  symbol: "trash", confirm: ForgetEverything.confirm))
        return true
    }

    /// After the click only.
    func forgetMemoryConfirmed() {
        guard let store = Memory.shared else { wordError("Memory is off in this launch."); return }
        let done = (try? store.forgetAll()) != nil
        model.wordNotice = done ? "Everything in the memory file was forgotten." : "Some memory could not be removed."
        report(model.wordNotice)
        island.phase = .idle
        openWords()
    }
}
