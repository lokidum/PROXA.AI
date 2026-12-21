import SwiftUI

enum WordProposal {
    case put(Vocabulary.Entry), remove(Vocabulary.Entry), erase
    case append(String,String,UUID), correct(String,String,UUID)
    /// "Proxa, forget everything", after a click. Never confirmed by voice.
    case forgetMemory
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
            ask(.init(action:.word(.correct(last,revised,model.revision)),title:"Change the last phrase?",
                      detail:"Original\n\(last)\n\nReplacement\n\(revised)",symbol:"pencil",confirm:"Change"))
        }
    }

    func wordError(_ message:String) {
        model.wordNotice = message
        report(message)
        openWords()
    }

    func acceptWord(_ proposal:WordProposal, keepOriginal:Bool = false) {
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
        case .forgetMemory:
            forgetMemoryConfirmed()
            return
        case let .append(original,revised,revision):
            guard revision == model.revision, model.vocabulary.applying(to:original) == revised else { stop(); return }
            appendPhrase(keepOriginal ? original : revised)
            return
        case let .correct(original,revised,revision):
            guard revision == model.revision, draft.latest == original, draft.replaceLatest(with:revised) else {
                report("Draft changed or too long. Try again.")
                present(.idle,page:.console)
                return
            }
            note(.edited,reversible:true)
            learnPhraseCorrection(original:original,revised:revised)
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

    func appendPhrase(_ phrase:String, options:DraftAlternatives? = nil) {
        guard draft.append(phrase) else {
            report("Draft full. Copy before quitting.")
            present(.idle,page:.console)
            return
        }
        if let options, options.original == phrase, !model.continuous, !model.recovered,
           !model.practice, !model.guided {
            offerWordings(options)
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    private var strong: Bool { contrast == .increased || finish == .contrast }
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Button { owner.show() } label: {
                    Image(systemName:"chevron.left").frame(width:44,height:44).contentShape(.rect)
                }.buttonStyle(PanelActionStyle(.quiet)).accessibilityLabel("Back to commands")
                WaveMark().frame(width:28,height:24).accessibilityHidden(true)
                Text(label).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { owner.openWords(history:!history) } label: {
                    Label(history ? "Dictionary" : "History",systemImage:history ? "book" : "clock.arrow.circlepath")
                        .frame(minHeight:44).contentShape(.rect)
                }.buttonStyle(PanelActionStyle(.quiet))
            }
            if history { activity } else { editor }
        }.padding(.horizontal,20).padding(.vertical,16).buttonStyle(.plain)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).glass(24, adaptive: true)
    }
    @ViewBuilder private var editor:some View {
        Text("Review spelling changes before adding a spoken phrase to your draft. Typed text stays literal.")
            .font(.body).foregroundStyle(palette.textPrimary).fixedSize(horizontal:false,vertical:true)
        HStack {
            field("Heard", "new nick", $model.wordSource)
            Image(systemName:"arrow.right").padding(.top,20).foregroundStyle(palette.textPrimary).accessibilityHidden(true)
            field("Write", "Nunik", $model.wordSpelling)
        }
        HStack {
            Toggle("Save on this Mac",isOn:$model.keepWord).toggleStyle(.switch).frame(minHeight:44)
            Spacer()
            Button {
                if let entry { owner.requestWord(.teach(entry)) }
            } label: {
                Text("Review").font(.headline).frame(width:108, height:44).contentShape(.rect)
            }.buttonStyle(PanelActionStyle(.primary))
                .accessibilityHint(explanation).disabled(entry == nil || model.practice)
        }
        Text(explanation)
            .font(.callout).foregroundStyle(palette.textPrimary).fixedSize(horizontal:false,vertical:true)
        Divider()
        HStack {
            Text("Spellings · \(model.vocabulary.entries.count)").font(.headline)
            Spacer()
            if !model.vocabulary.entries.isEmpty {
                Button {
                    owner.ask(.init(action:.word(.erase),title:"Clear all spellings?",detail:"Remove all saved and temporary spellings from this Mac.",symbol:"trash",confirm:"Clear all"))
                } label: { Text("Clear all").padding(.horizontal,12).frame(minHeight:44).contentShape(.rect) }
                .buttonStyle(PanelActionStyle(.destructive)).disabled(model.practice)
            }
        }
        ScrollView {
            if model.vocabulary.entries.isEmpty {
                emptyState("No spellings yet", hint:"Try “Teach new nick as Nunik”")
            }
            LazyVStack(spacing:8) {
                ForEach(model.vocabulary.entries) { item in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(item.heard + "  →  " + item.spelling).font(.body.weight(.medium))
                                .fixedSize(horizontal:false,vertical:true)
                                .accessibilityLabel("Heard " + item.heard + ", write " + item.spelling)
                            Text(item.saved ? "Saved on this Mac" : "This session").font(.caption).foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Button {
                            model.wordSource = item.heard
                            model.wordSpelling = item.spelling
                            model.keepWord = item.saved
                            model.wordNotice = ""
                        } label: { Image(systemName:"pencil").frame(width:44,height:44).contentShape(.rect) }
                            .buttonStyle(PanelActionStyle(.quiet)).accessibilityLabel("Edit " + item.heard)
                        Button { owner.requestWord(.forget(item.heard)) } label: {
                            Image(systemName:"trash").frame(width:44,height:44).contentShape(.rect)
                        }.buttonStyle(PanelActionStyle(.destructive)).accessibilityLabel("Forget " + item.heard)
                    }.padding(.leading,12).padding(.trailing,8).padding(.vertical,8)
                        .background(palette.surfaceRaised,in:.rect(cornerRadius:16,style:.continuous))
                        .disabled(model.practice)
                }
            }
        }
    }
    private func emptyState(_ title: String, hint: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            Text(hint).font(.body).foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }.padding(16).frame(maxWidth: .infinity, minHeight: 96)
            .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func field(_ label:String,_ hint:String,_ text:Binding<String>) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(label).font(.headline)
            TextField(label,text:text,prompt:Text(hint).foregroundStyle(palette.textSecondary)).textFieldStyle(.plain).font(.title3)
                .padding(.horizontal,12).frame(minHeight:44)
                .background(palette.surfaceRaised,in:.rect(cornerRadius:12, style:.continuous))
                .overlay {
                    RoundedRectangle(cornerRadius:12,style:.continuous)
                        .strokeBorder(strong ? palette.textPrimary : palette.separator, lineWidth:strong ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .accessibilityLabel(label).disabled(model.practice)
                .onChange(of:text.wrappedValue) { model.wordNotice = "" }
        }
    }
    @ViewBuilder var activity:some View {
        Toggle("Keep seven days of activity",isOn:Binding(get:{ model.historyEnabled },set:{ value in
            model.historyEnabled = value
            owner.historyStore?.enabled = value
            owner.persistActivity()
        })).toggleStyle(.switch).frame(minHeight:44)
        Text("Action names only. Turning this off clears history.").font(.callout).foregroundStyle(palette.textPrimary)
        Divider()
        ScrollView {
            if model.activity.isEmpty {
                emptyState("No activity yet", hint: model.historyEnabled ? "Recent actions will appear here." : "Activity history is off.")
            }
            LazyVStack(spacing:8) {
                ForEach(model.activity) { item in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(item.event.rawValue).font(.body.weight(.medium))
                            Text(item.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                .font(.caption.monospacedDigit()).foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        if item.revision == model.revision && model.draft.canUndo && !model.practice {
                            Button {
                                if item.revision == model.revision { owner.undoPhrase() }
                            } label: { Text("Undo").frame(minWidth:50,minHeight:44).contentShape(.rect) }.buttonStyle(PanelActionStyle(.quiet))
                        }
                        Button {
                            model.activity.removeAll { $0.id == item.id }
                            owner.persistActivity()
                        } label: { Image(systemName:"trash").frame(width:44,height:44).contentShape(.rect) }
                        .buttonStyle(PanelActionStyle(.destructive))
                        .accessibilityLabel("Remove " + item.event.rawValue + " from history")
                    }.padding(.leading,12).padding(.trailing,8).padding(.vertical,8)
                        .background(palette.surfaceRaised,in:.rect(cornerRadius:16,style:.continuous))
                }
            }
        }
        Button { model.activity.removeAll(); owner.persistActivity() } label: {
            Label("Clear history", systemImage: "trash")
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }.buttonStyle(PanelActionStyle(.destructive)).disabled(model.activity.isEmpty)
    }
}
