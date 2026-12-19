import SwiftUI

enum WordProposal {
    case put(Vocabulary.Entry), remove(Vocabulary.Entry), erase
    case append(String,String), correct(String,String)
}

struct ActivityItem: Identifiable {
    enum Event:String, Codable {
        case added = "Text added to draft", edited = "Draft phrase corrected"
        case undone = "Draft change undone", restored = "Draft change restored"
        case taught = "Spelling updated", removed = "Spelling removed", cleared = "Vocabulary cleared"
        case copied = "Draft copied", inserted = "Text inserted in TextEdit", reverted = "TextEdit insertion undone"
        case stopped = "Stopped", opened = "App opened", read = "Draft read aloud"
    }
    let id = UUID()
    var date = Date()
    let event:Event
    let revision:UUID?
}

@MainActor extension App {
    func note(_ event:ActivityItem.Event, reversible:Bool = false) {
        guard historyStore?.enabled != false else { return }
        model.activity.insert(ActivityItem(event:event,revision:reversible ? model.revision : nil),at:0)
        if historyStore != nil { persistActivity() }
        else if model.activity.count > 40 { model.activity.removeLast() }
    }

    func openWords(history:Bool = false) {
        guard !island.exclusive else { return }
        guard !model.active, !model.checking, !model.guided, island.phase != .approval else { return }
        if island.phase == .working { stop() }
        resetIsland()
        if history { persistActivity() }
        present(.idle,page:history ? .history : .words)
        panel.makeKeyAndOrderFront(nil)
    }

    func requestWord(_ action:WordCommand) {
        guard !model.practice, !model.guided, !model.active, !model.checking, island.request == nil else { return }
        switch action {
        case .show: openWords()
        case .history: openWords(history:true)
        case .teach(let entry):
            let old = model.vocabulary.lookup(entry.heard)
            guard old != nil || model.vocabulary.entries.count < 100 else { wordError("Remove a spelling before adding another."); return }
            let scope = entry.saved ? "Save as plain text on this Mac for spoken drafts." : "Spoken drafts until Proxa quits."
            let previous = old.map { "Replaces “\($0.spelling)”" + ($0.saved && !entry.saved ? " and removes the saved copy." : ".") } ?? ""
            ask(.init(action:.word(.put(entry)),title:entry.saved ? "Save this spelling?" : "Use this spelling?",
                      detail:"\(entry.heard)  →  \(entry.spelling)\n\(scope)\n\(previous)",symbol:"textformat",confirm:entry.saved ? "Save" : "Use"))
        case .forget(let key):
            guard let entry = model.vocabulary.lookup(key) else { wordError("No matching spelling."); return }
            ask(.init(action:.word(.remove(entry)),title:"Forget this spelling?",
                      detail:"\(entry.heard)  →  \(entry.spelling)\n" + (entry.saved ? "Remove from this Mac." : "Remove from this session."),symbol:"trash",confirm:"Forget"))
        case .correct(let entry):
            var rule = Vocabulary()
            rule.put(entry)
            guard let last = draft.latest else {
                report("No matching words in the last phrase.")
                showDraft()
                return
            }
            let available = 10_000 - draft.text.utf16.count + last.utf16.count
            guard let revised = rule.applying(to:last,limit:available) else {
                report("That correction won’t fit in your draft.")
                showDraft()
                return
            }
            guard revised != last else {
                report("No matching words in the last phrase.")
                showDraft()
                return
            }
            ask(.init(action:.word(.correct(last,revised)),title:"Change the last phrase?",
                      detail:"Original\n\(last)\n\nReplacement\n\(revised)",symbol:"pencil",confirm:"Change"))
        }
    }

    func wordError(_ message:String) {
        model.wordNotice = message
        report(message)
        openWords()
    }

    func acceptWord(_ proposal:WordProposal) {
        guard !model.practice, !model.guided else { return }
        var updated = model.vocabulary
        let event: ActivityItem.Event
        switch proposal {
        case .put(let entry):
            guard updated.put(entry) else { wordError("Vocabulary full."); return }
            event = .taught
        case .remove(let entry):
            guard updated.lookup(entry.heard) == entry else { wordError("Spelling changed. Try again."); return }
            updated.remove(entry.heard)
            event = .removed
        case .erase: updated = Vocabulary(); event = .cleared
        case let .append(original,revised):
            guard model.vocabulary.applying(to:original) == revised else { stop(); return }
            appendPhrase(revised)
            return
        case let .correct(original,revised):
            guard draft.latest == original, draft.replaceLatest(with:revised) else {
                report("Draft changed or too long. Try again.")
                present(.idle,page:.console)
                return
            }
            note(.edited,reversible:true)
            report("Phrase corrected")
            finish("Phrase corrected",undo:.undoDraft,outcome:.verified)
            return
        }
        if updated.entries.filter(\.saved) != model.vocabulary.entries.filter(\.saved) {
            guard let wordStore else { wordError("Storage unavailable. Changes were not saved."); return }
            do { try wordStore.save(updated) }
            catch { wordError("Couldn’t update the local file. No changes made."); return }
        }
        model.vocabulary = updated
        model.wordSource = ""
        model.wordSpelling = ""
        model.keepWord = false
        model.wordNotice = event.rawValue
        note(event)
        report(event.rawValue)
        island.phase = .idle
        openWords()
    }

    func appendPhrase(_ phrase:String) {
        guard draft.append(phrase) else {
            report("Draft full. Copy before quitting.")
            present(.idle,page:.console)
            return
        }
        model.drawer = .draft
        note(.added,reversible:true)
        report("Draft · \(draft.text.count) characters")
        finish("Text added",undo:.undoDraft,outcome:.verified)
    }
}

@MainActor struct WordsView:View {
    let owner:App
    @Bindable var model:ConsoleState
    private var history:Bool { owner.island.page == .history }
    private var entry:Vocabulary.Entry? {
        .init(heard:model.wordSource,spelling:model.wordSpelling,saved:model.keepWord)
    }
    private var explanation:String {
        if model.practice { return "Practice is on. Editing is disabled." }
        if !model.wordNotice.isEmpty { return model.wordNotice }
        if entry == nil && (!model.wordSource.isEmpty || !model.wordSpelling.isEmpty) {
            return "Use letters and spaces in Heard. Write needs a letter. Limit each field to 80 characters."
        }
        return model.keepWord ? "Stored locally as plain text. Avoid private details." : "Temporary spellings disappear when you quit."
    }
    private var label:String { history ? "History" : "Dictionary" }
    private let ink = Color(red:0.025,green:0.12,blue:0.25)
    private let accent = Color(red:0,green:0.32,blue:0.72)
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                Button { owner.show() } label: {
                    Image(systemName:"chevron.left").frame(width:44,height:44).contentShape(.rect)
                }.accessibilityLabel("Back to commands")
                WaveMark().frame(width:34,height:22)
                Text(label).font(.system(size:21,weight:.semibold))
                Spacer()
                Button { owner.openWords(history:!history) } label: {
                    Label(history ? "Dictionary" : "History",systemImage:history ? "book" : "clock.arrow.circlepath")
                        .frame(minHeight:44).contentShape(.rect)
                }.foregroundStyle(accent)
            }
            if history { activity } else { editor }
        }.padding(.horizontal,22).padding(.vertical,15).buttonStyle(.plain)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).glass(25)
    }
    @ViewBuilder private var editor:some View {
        Text("Review spelling changes before adding a spoken phrase to your draft. Typed text stays literal.")
            .foregroundStyle(ink.opacity(0.78)).fixedSize(horizontal:false,vertical:true)
        HStack {
            field("Heard", "new nick", $model.wordSource)
            Image(systemName:"arrow.right").padding(.top,20)
            field("Write", "Nunik", $model.wordSpelling)
        }
        HStack {
            Toggle("Save on this Mac",isOn:$model.keepWord).toggleStyle(.switch)
            Spacer()
            Button {
                if let entry { owner.requestWord(.teach(entry)) }
            } label: {
                Text("Review").fontWeight(.semibold).foregroundStyle(.white).frame(width:105,height:44)
                    .background(accent.gradient,in:.rect(cornerRadius:13))
            }.accessibilityHint(explanation).disabled(entry == nil || model.practice).opacity(entry == nil || model.practice ? 0.5 : 1)
        }
        Text(explanation)
            .font(.callout).foregroundStyle(ink.opacity(0.8)).fixedSize(horizontal:false,vertical:true)
        Divider()
        HStack {
            Text("Spellings · \(model.vocabulary.entries.count)").font(.headline)
            Spacer()
            if !model.vocabulary.entries.isEmpty {
                Button {
                    owner.ask(.init(action:.word(.erase),title:"Clear all spellings?",detail:"Remove all saved and temporary spellings from this Mac.",symbol:"trash",confirm:"Clear all"))
                } label: { Text("Clear all").frame(minHeight:44).contentShape(.rect) }.disabled(model.practice).foregroundStyle(accent)
            }
        }
        ScrollView {
            if model.vocabulary.entries.isEmpty {
                Text("Try “Teach new nick as Nunik”").frame(maxWidth:.infinity).padding(.vertical,28)
                    .background(.white.opacity(0.38),in:.rect(cornerRadius:14))
            }
            LazyVStack(spacing:5) {
                ForEach(model.vocabulary.entries) { item in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(item.heard + "  →  " + item.spelling).font(.system(size:15,weight:.medium))
                            Text(item.saved ? "Saved on this Mac" : "This session").font(.caption)
                        }
                        Spacer()
                        Button {
                            model.wordSource = item.heard
                            model.wordSpelling = item.spelling
                            model.keepWord = item.saved
                            model.wordNotice = ""
                        } label: { Image(systemName:"pencil").frame(width:44,height:44).contentShape(.rect) }
                            .accessibilityLabel("Edit " + item.heard)
                        Button { owner.requestWord(.forget(item.heard)) } label: {
                            Image(systemName:"trash").frame(width:44,height:44).contentShape(.rect)
                        }.accessibilityLabel("Forget " + item.heard)
                    }.padding(.leading,13).padding(.vertical,5).background(.white.opacity(0.52),in:.rect(cornerRadius:13))
                        .disabled(model.practice)
                }
            }
        }
    }
    func field(_ label:String,_ hint:String,_ text:Binding<String>) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(label).font(.headline)
            TextField(label,text:text,prompt:Text(hint).foregroundStyle(ink.opacity(0.48))).textFieldStyle(.plain).font(.system(size:16))
                .padding(.horizontal,12).frame(height:44).background(.white.opacity(0.75),in:.rect(cornerRadius:12))
                .accessibilityLabel(label).disabled(model.practice)
                .onChange(of:text.wrappedValue) { model.wordNotice = "" }
        }
    }
    @ViewBuilder var activity:some View {
        Toggle("Keep seven days of activity",isOn:Binding(get:{ model.historyEnabled },set:{ value in
            model.historyEnabled = value
            owner.historyStore?.enabled = value
            owner.persistActivity()
        })).toggleStyle(.switch)
        Text("Action names only. Turning this off clears history.").font(.caption).foregroundStyle(Ink.soft)
        Divider()
        ScrollView {
            if model.activity.isEmpty { Text("No activity yet").padding(.top,50) }
            LazyVStack(spacing:6) {
                ForEach(model.activity) { item in
                    HStack {
                        Text(item.date.formatted(.dateTime.weekday(.abbreviated).hour().minute())).font(.caption.monospacedDigit())
                        Text(item.event.rawValue).font(.body.weight(.medium))
                        Spacer()
                        if item.revision == model.revision && model.draft.canUndo && !model.practice {
                            Button {
                                if item.revision == model.revision { owner.undoPhrase() }
                            } label: { Text("Undo").frame(minWidth:50,minHeight:44).contentShape(.rect) }.foregroundStyle(accent)
                        }
                        Button {
                            model.activity.removeAll { $0.id == item.id }
                            owner.persistActivity()
                        } label: { Image(systemName:"trash").frame(width:44,height:44) }
                        .accessibilityLabel("Remove " + item.event.rawValue + " from history")
                    }.padding(.horizontal,12).frame(minHeight:46)
                        .background(.white.opacity(0.55),in:.rect(cornerRadius:12))
                }
            }
        }
        Button("Clear history") { model.activity.removeAll(); owner.persistActivity() }.frame(minHeight:44).disabled(model.activity.isEmpty)
    }
}
