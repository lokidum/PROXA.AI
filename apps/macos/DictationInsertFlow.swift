import Cocoa

/// "Proxa, insert it" for `proxa.dictation.insert` (off by default). This file is glue only. Every decision is
/// `DictationInsert.gate` in core, and `WebFieldInsert.gate` for a web text box in Chrome or, with
/// `proxa.browser.safari` on, Safari. The write is the existing reviewed and verified draft insertion in Desktop.swift
/// (`prepareWrite`, the review card, `execute(.write)` with its readback and undo). Nothing here types, pastes,
/// presses Return or a Send button, logs text or inserts without a click on the review card.
@MainActor extension App {
    var dictationInsertOn: Bool { ExperimentalFlags.effective(DictationInsert.key) }

    /// Called after a dictated phrase joins the draft. Holds both versions and the onset field, or nothing.
    func holdDictationInsertion(_ result: DictationResult?) {
        let taken = dictationCapture.consumeTaken()
        guard dictationInsertOn, let result, !result.sensitive, let taken, voiceTarget > 0,
              let held = DictationInsertion(draft: draft.text, result: result,
                                            onset: InsertTarget(pid: voiceTarget, context: taken.context),
                                            previous: sameField(taken.binding) ? dictationInsertion : nil) else {
            dictationInsertion = nil
            dictationBinding = nil
            dictationPending = nil
            return
        }
        dictationInsertion = held
        dictationBinding = taken.binding
        dictationPending = nil
    }

    /// True when the new binding is the very window and field of the held insertion. No binding, no match.
    private func sameField(_ next: Desktop.DictationBinding?) -> Bool {
        guard let next, let last = dictationBinding else { return false }
        return CFEqual(next.window, last.window) && CFEqual(next.field, last.field)
    }

    /// A model rewrite changed the latest phrase. The held insertion follows it, still bound to the same field.
    /// The person chose another wording for the latest phrase: "Proxa, insert it" now inserts that wording into
    /// the same field, bound at speech onset, with the same checks and warning card. Anything that no longer fits
    /// drops the held insertion, so "insert it" says there is nothing to insert rather than an older text.
    func chooseDictationWording(_ wording: String) {
        guard dictationInsertOn, let held = dictationInsertion, held.inserted == nil else { return }
        dictationInsertion = held.choosing(wording, draft: draft.text)
    }

    /// A shaped draft goes in as it is. The heard words go in only when this is the unchanged draft they came from.
    func rawDictationMatches(_ transfer: DraftTransfer) -> Bool {
        guard dictationInsertOn, let held = dictationInsertion, draft.text == held.fullDraft,
              transfer.revision == model.revision else { return false }
        return transfer.matches(text: held.raw, revision: model.revision)
    }

    private func refuseDictation(_ message: String) {
        desktop.cancel()
        dictationPending = nil
        report(message)
        finish(message, outcome: .failed)
    }

    func startDictationInsert(_ phrase: DictationInsert.Phrase) {
        let id = ticket
        let pid = voiceTarget
        guard model.continuous, !model.practice, !model.guided, !model.checking, island.request == nil,
              !island.exclusive, !island.paused, pid > 0 else { waitForDrive(); return }
        guard let held = dictationInsertion else {
            refuseDictation(phrase == .undo ? "Nothing inserted to undo." : "Nothing dictated to insert. Nothing inserted.")
            return
        }
        capturedAt = ProcessInfo.processInfo.systemUptime
        present(.thinking)
        guard let bundle = held.onset.bundle else {
            refuseDictation("Could not read the field. Nothing inserted.")
            return
        }
        // The field read is bounded and runs off the main thread. It reads no text and logs nothing.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let now = phrase == .undo ? WritingContext(bundle: bundle) : DictationFormatter.read(pid: pid, bundle: bundle, limit: 0.3)
            DispatchQueue.main.async {
                guard let self, self.ticket == id else { return }
                self.continueDictationInsert(phrase, held: held, pid: pid, id: id, context: now)
            }
        }
    }

    private func continueDictationInsert(_ phrase: DictationInsert.Phrase, held: DictationInsertion, pid: pid_t,
                                         id: UUID, context: WritingContext?) {
        desktop.captureDictation(pid, context: context, bound: phrase == .undo ? nil : dictationBinding) { [weak self] reading in
            guard let self, self.ticket == id, self.island.phase == .thinking else { return }
            if phrase == .undo {
                guard held.plan(.undo, enabled: self.dictationInsertOn, now: nil, draft: self.draft.text) == .undo, reading != nil else {
                    self.refuseDictation(held.inserted == nil ? "Nothing inserted to undo." : "Click back into the field and ask again.")
                    return
                }
                self.ask(.init(action: .desktop(.undo, pid), title: "Undo the insert?",
                               detail: "Remove the last verified insertion", symbol: "arrow.uturn.backward", confirm: "Undo"))
                return
            }
            let version: DictationInsertion.Version = phrase == .insert ? .shaped : .raw
            let name = DictationInsert.app(bundle: held.onset.bundle)?.name ?? "this app"
            // A web text box names the browser and the site, never the page title (core/WebFieldInsert.swift).
            var title = reading?.webField != nil ? WebFieldInsert.cardTitle(reading?.webField, bundle: held.onset.bundle) : "Insert in \(name)?"
            let text: String
            switch held.decide(phrase, enabled: self.dictationInsertOn, now: reading, draft: self.draft.text,
                               web: ExperimentalFlags.effective(WebFieldInsert.key), safari: SafariWeb.on) {
            case .refuse(let reason):
                self.refuseDictation(reason)
                return
            case .undo:
                self.refuseDictation("Nothing inserted.")
                return
            case .insert(let kept):
                text = kept
            case .ask(let kept, _):
                text = kept
                // A web page may react to text as it arrives, so the web card never says nothing is sent.
                title = reading?.webField != nil ? WebFieldInsert.askTitle(reading?.webField, bundle: held.onset.bundle)
                                                 : "Insert in \(name)? Nothing is sent."
            }
            guard let transfer = DraftTransfer(text: text, revision: self.model.revision) else {
                self.refuseDictation("Use plain text and line breaks in your draft. Nothing inserted.")
                return
            }
            self.dictationPending = version
            self.desktop.prepareWrite(transfer.text, pid: pid, isDraft: true) { [weak self] ready in
                guard let self, self.ticket == id, self.island.phase == .thinking, self.validateTransfer(transfer) else { return }
                guard ready else {
                    self.refuseDictation("Place the caret in the field with no text selected. Nothing inserted.")
                    return
                }
                self.ask(.init(action: .transfer(transfer, pid), title: title, detail: transfer.text,
                               symbol: "text.cursor", confirm: "Insert"))
            }
        }
    }

    /// The outcome of the existing write or undo, for the held insertion. Does nothing unless a dictation insert is held.
    func dictationResult(_ message: String) {
        guard dictationInsertion != nil else { return }
        switch message {
        case "Inserted · text verified", Desktop.unverified, WebFieldInsert.unverifiedWrite:
            if let version = dictationPending { dictationInsertion?.didInsert(version) }
            dictationPending = nil
        case "Restored · text verified":
            dictationInsertion?.didUndo()
        default:
            dictationPending = nil
        }
    }
}
