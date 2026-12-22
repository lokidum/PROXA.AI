import SwiftUI

struct DraftWordings {
    var id = UUID()
    let expiryID = UUID()
    let revision:UUID
    var ticket:UUID
    let deadline:TimeInterval
    let original:String
    /// A model suggestion may be added later to the offer for the same phrase (`rewriteDictation`).
    var choices:[String]
    var drive = false
    var shown = false
    var mode = ProxaMode.selfDrive
}

@MainActor extension App {
    /// The same matcher dictation uses: quoted text, links and addresses are never rewritten, and a spelling
    /// already written is passed over, so a phrase the saved spellings shaped passes its own recheck.
    func unchangedByDictionary(_ phrase:String) -> Bool {
        phrase.utf16.count <= 1000 && DictationVocabulary.apply(model.vocabulary, to:phrase) == phrase &&
        !DictationHints(model.vocabulary.entries.map(\.spelling)).likelyEcho(phrase)
    }

    func offerWordings(_ options:DraftAlternatives) {
        guard unchangedByDictionary(options.original) else { return }
        let choices = options.choices.filter { unchangedByDictionary($0) }
        guard !choices.isEmpty else { return }
        let list = DraftWordings(revision:model.revision,ticket:ticket,
                                 deadline:ProcessInfo.processInfo.systemUptime + 60,original:options.original,choices:choices,drive:model.continuous,mode:model.mode)
        model.wordings = list
        let id = list.expiryID
        DispatchQueue.main.asyncAfter(deadline:.now()+60) { [weak self] in
            self?.expireWording(id)
        }
    }

    func selectWording(id:UUID,index:Int) {
        guard let list = model.wordings, list.id == id else { return }
        model.wordings = nil
        defer { position() }
        guard !list.drive, list.mode == model.mode, list.revision == model.revision, list.ticket == ticket,
              ProcessInfo.processInfo.systemUptime < list.deadline,
              !model.practice, !model.guided, !model.recovered, !model.continuous,
              !voice.active, !model.active, !model.checking, !island.exclusive,
              model.input.isEmpty, model.drawer == .draft, island.page == .console,
              island.phase == .idle || island.phase == .completed, island.request == nil,
              draft.latest == list.original, unchangedByDictionary(list.original),
              list.choices.indices.contains(index), unchangedByDictionary(list.choices[index]) else { return }
        var updated = draft
        guard updated.replaceLatest(with:list.choices[index]) else {
            report("That wording won’t fit in the draft.")
            return
        }
        draft = updated
        chooseDictationWording(list.choices[index])
        note(.edited,reversible:true)
        report("Wording updated")
        finish("Wording updated",undo:.undoDraft,outcome:.verified)
    }

    func checkWordings() {
        stop()
        let saved = (draft,model.activity,model.vocabulary)
        defer { stop(); draft = saved.0; model.activity = saved.1; model.vocabulary = saved.2 }
        model.vocabulary = Vocabulary()
        let sample = DraftAlternatives(parts:["Draft","does stop."],options:[[],["bus stop.","open Chrome"]])!
        func stage() -> UUID {
            draft = Draft()
            appendPhrase(sample.original,options:sample)
            present(.idle,page:.console)
            return model.wordings!.id
        }
        let first = stage()
        selectWording(id:first,index:1)
        precondition(draft.text == "open Chrome" && island.request == nil && island.queued == nil)
        selectWording(id:first,index:0)
        precondition(draft.text == "open Chrome")
        draft.undo()
        precondition(draft.text == sample.original)
        let stale = stage()
        _ = draft.append("temporary")
        draft.undo()
        selectWording(id:stale,index:0)
        precondition(draft.text == sample.original && model.wordings == nil)
        let cancelled = stage()
        stop()
        selectWording(id:cancelled,index:0)
        precondition(draft.text == sample.original && model.wordings == nil)
        model.vocabulary.put(.init(heard:"new nick",spelling:"Nunik",saved:false)!)
        let previous = stage()
        let current = stage()
        selectWording(id:previous,index:0)
        precondition(model.wordings?.id == current && draft.latest == sample.original)
        drawer(nil)
        drawer(.draft)
        selectWording(id:current,index:0)
        precondition(draft.latest == sample.original && model.wordings == nil)
        for mismatch in 0...2 {
            let expired = DraftWordings(revision:mismatch == 0 ? UUID() : model.revision,
                                        ticket:mismatch == 1 ? UUID() : ticket,
                                        deadline:mismatch == 2 ? 0 : ProcessInfo.processInfo.systemUptime + 5,
                                        original:sample.original,choices:sample.choices)
            model.wordings = expired
            selectWording(id:expired.id,index:0)
            precondition(draft.latest == sample.original && model.wordings == nil)
        }
        for original in [false,true] {
            run("Draft new nick",pid:front,fromVoice:true)
            let request = island.request!
            _ = draft.append("temporary")
            draft.undo()
            approve(request.id,original:original)
            precondition(draft.text == sample.original)
        }
        run("Change does to bus",pid:front)
        let request = island.request!
        _ = draft.append("temporary")
        draft.undo()
        approve(request.id)
        precondition(draft.text == sample.original)
        print("Draft wording, undo, literal actions, Stop and stale spelling checks passed")
    }
}

@MainActor struct DraftWordingCard:View {
    let owner:App
    let list:DraftWordings

    var body:some View {
        DraftWordingContent(original:list.original,choices:list.choices,select:{ index in
            owner.selectWording(id:list.id,index:index)
        },keep:{
            guard owner.model.wordings?.id == list.id else { return }
            owner.model.wordings = nil
            owner.showDraft()
        },close:owner.hide).glass(24,adaptive:true)
    }
}
