import Foundation

/// "Proxa, clear the draft". Shows the review card, which states how many words will be removed and never the text.
/// The card is answered by the spoken "Proxa, confirm clear" (the same grammar as the Open and Search cards) or by a
/// press, and Cancel keeps the draft. The clear is undone in one step with the draft's own Undo. The decisions are
/// pure and in `core/DraftClear.swift`; this file only reads the facts and acts on the answer.
@MainActor extension App {
    /// True when the phrase was handled here. False leaves the phrase to the rest of Drive, as before, which is what
    /// a meeting, practice and a guided lesson get.
    func askClearDraft(_ raw: String) -> Bool {
        let facts = DraftClear.Facts(heard: DraftClear.matches(raw), meetingLive: model.meetingLive,
                                     meetingDraft: model.meetingDraft, practice: model.practice,
                                     guided: model.guided, words: DraftClear.wordCount(draft.text))
        switch DraftClear.decide(facts) {
        case .ignore:
            return false
        case .empty:
            waitForDrive()
            bubble.showRetryCue(DraftClear.emptyLine)
            report(DraftClear.emptyLine)
            return true
        case .ask(let words):
            model.heard = ""
            model.plan = DraftClear.title
            let plan = DraftClear.Plan(revision: model.revision, words: words)
            ask(.init(action: .clearDraft(plan), title: DraftClear.title, detail: DraftClear.detail(words: words),
                      symbol: "trash", confirm: DraftClear.confirm))
            return true
        }
    }

    /// After the confirmation only. Checked again, so a draft edited or a meeting started since the card opened
    /// clears nothing.
    func clearDraftConfirmed(_ plan: DraftClear.Plan) {
        let moment = DraftClear.Moment(sameDraft: model.revision == plan.revision, meetingLive: model.meetingLive,
                                       meetingDraft: model.meetingDraft, practice: model.practice, guided: model.guided)
        var updated = draft
        guard DraftClear.mayClear(moment), updated.clear() else {
            report(DraftClear.changedLine)
            finish(DraftClear.changedLine, outcome: .failed)
            return
        }
        draft = updated
        // Text held for "insert it" came from the draft that was just cleared, so it goes too.
        dictationInsertion = nil
        dictationBinding = nil
        dictationPending = nil
        // The spoken "Proxa, undo draft" accepts the next undo, as it does after any other draft edit.
        driveDraftHistory = (model.revision, false)
        note(.draftCleared, reversible: true)
        report(DraftClear.clearedLine)
        finish(DraftClear.clearedLine, undo: .undoDraft, outcome: .verified)
    }
}
