import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
        case draftCleared = "Draft cleared"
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
        if historyStore != nil {
            // Capped as it grows, written on a short debounce, and always at quit and on the hourly timer.
            let excess = ActivityLimit.excess(model.activity.count)
            if excess > 0 { model.activity.removeLast(excess) }
            scheduleActivitySave()
        } else if model.activity.count > 40 { model.activity.removeLast() }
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
            // One step only: a pair whose output another pair would change again is refused, never chained.
            guard !model.vocabulary.conflicts(adding:entry) else {
                wordError("That spelling would be changed again by another saved spelling, so it was not added. Forget the other one first.")
                return
            }
            let scope = entry.saved ? "Save in Proxa’s encrypted store on this Mac for spoken drafts." : "Spoken drafts until Proxa quits."
            let previous = old.map { "Replaces “\($0.spelling)”" + ($0.saved && !entry.saved ? " and removes the saved copy." : ".") } ?? ""
            // A pair whose heard form is another pair's spelling is fine to keep; the card says what it will not do.
            let warning = model.vocabulary.warning(adding:entry).map { "\n" + $0 } ?? ""
            ask(.init(action:.word(.put(entry)),title:entry.saved ? "Save this spelling?" : "Use this spelling?",
                      detail:"\(entry.heard)  →  \(entry.spelling)\n\(scope)\n\(previous)\(warning)",symbol:"textformat",confirm:entry.saved ? "Save" : "Use"))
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

    /// Tells the store which saved spellings just changed a phrase. At most one write a day for each.
    func noteSpellingsUsed(source:String, result:String?) {
        guard let spellings, spellings.mode == .ready, let result, result != source else { return }
        let used = model.vocabulary.entries.filter { entry in
            guard entry.saved else { return false }
            var rule = Vocabulary()
            rule.put(entry)
            return rule.applying(to:source) != source
        }
        spellings.noteUsed(used)
    }

    /// The first load has finished: the stored spellings join any temporary ones made in the meantime.
    func publishSpellings(_ entries:[Vocabulary.Entry], notice:String) {
        var rebuilt = Vocabulary()
        for entry in entries where entry.saved { rebuilt.put(entry) }
        for entry in model.vocabulary.entries where !entry.saved { rebuilt.put(entry) }
        for entry in entries where !entry.saved && rebuilt.lookup(entry.heard) == nil { rebuilt.put(entry) }
        model.vocabulary = rebuilt
        model.spellingNotice = notice
    }

    /// When the app becomes active, reads the store again so another copy's changes show. Off the main thread.
    func refreshSpellings() {
        guard let spellings, spellings.mode == .ready, !model.practice else { return }
        Task.detached(priority:.utility) { [weak self] in
            guard let saved = spellings.reload() else { return }
            await MainActor.run {
                guard let self else { return }
                var rebuilt = Vocabulary()
                for entry in saved { rebuilt.put(entry) }
                for entry in self.model.vocabulary.entries where !entry.saved { rebuilt.put(entry) }
                if rebuilt.entries != self.model.vocabulary.entries { self.model.vocabulary = rebuilt }
            }
        }
    }

    /// Rebuilds the open dictionary after an import: the saved entries read from the store, then the temporary ones.
    private func reloadSavedSpellings(_ saved: [Vocabulary.Entry]?) {
        var rebuilt = Vocabulary()
        for entry in saved ?? [] { rebuilt.put(entry) }
        for entry in model.vocabulary.entries where !entry.saved { rebuilt.put(entry) }
        model.vocabulary = rebuilt
    }

    /// "Export my spellings". The person picks the place. The file is plain text and is not encrypted.
    /// Reading the store waits on the memory queue, so a Keychain prompt never freezes the panel.
    func exportSpellings() {
        guard !model.practice else { return }
        guard let service = spellings else { model.wordNotice = "Saved spellings cannot be read right now. Nothing was exported."; return }
        model.wordNotice = "Working. Reading your spellings."
        MemoryWork.shared.run({ service.exportData() }) { [weak self] result in
            guard let self else { return }
            guard let data = result ?? nil else {
                self.model.wordNotice = "Saved spellings cannot be read right now. Nothing was exported."
                return
            }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Proxa spellings.json"
            panel.allowedContentTypes = [UTType.json]
            panel.message = "This file is plain text and is not encrypted. Save it somewhere private."
            NSApp.activate()
            guard panel.runModal() == .OK, let url = panel.url else { self.model.wordNotice = "Export cancelled. Nothing was written."; return }
            self.model.wordNotice = (try? MemoryStore.writeExport(data, to:url)) == nil
                ? "The file could not be saved."
                : "Exported. The file is plain text and is not encrypted."
        }
    }

    /// "Import". The person picks a spellings file, such as one exported earlier. Clashing words take the
    /// imported spelling. Nothing is imported if the file has any entry Proxa cannot use.
    func importSpellings() {
        guard !model.practice, !model.guided else { return }
        guard let spellings else { model.wordNotice = "Storage unavailable. Nothing was imported."; return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a spellings file. Proxa reads it and adds its spellings to your dictionary."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let size = (try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize, size <= SpellingFile.byteLimit,
              let data = try? Data(contentsOf:url) else { model.wordNotice = "The file could not be read. Nothing was imported."; return }
        // The merge and the read back wait on the memory queue. Stop does not drop them. A Forget queued after them removes what they wrote.
        model.wordNotice = "Working. Adding your spellings."
        MemoryWork.shared.run(always: true, { () -> (SpellingService.ImportResult, [Vocabulary.Entry]?) in
            let result = spellings.importData(data)
            if case .imported = result { return (result, spellings.savedEntries()) }
            return (result, nil)
        }) { [weak self] outcome in
            guard let self else { return }
            guard let outcome else { self.model.wordNotice = "Nothing was imported."; return }
            switch outcome.0 {
            case .refused(let words): self.model.wordNotice = words
            case .imported(let report):
                self.reloadSavedSpellings(outcome.1)
                self.model.wordNotice = SpellingService.importWords(report)
                self.note(.taught)
            }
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
            guard !updated.conflicts(adding:entry) else {
                wordError("That spelling would be changed again by another saved spelling, so it was not added. Forget the other one first.")
                return
            }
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
            guard let spellings else { wordError("Storage unavailable. Changes were not saved."); return }
            do {
                let stored = try spellings.save(updated)
                // The store may hold other copies' changes too, so what it returns is what is shown.
                var rebuilt = Vocabulary()
                for entry in stored { rebuilt.put(entry) }
                for entry in updated.entries where !entry.saved { rebuilt.put(entry) }
                updated = rebuilt
            }
            catch { wordError((error as? SpellingRefusal)?.words ?? SpellingRefusal.notSaved.words); return }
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
        return model.keepWord ? "Saved in Proxa’s encrypted store on this Mac." : "Temporary spellings disappear when you quit."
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
        if !model.spellingNotice.isEmpty {
            Text(model.spellingNotice).font(.callout).foregroundStyle(palette.textPrimary).fixedSize(horizontal:false,vertical:true)
        }
        Divider()
        HStack {
            Text("Spellings · \(model.vocabulary.entries.count)").font(.headline)
            Spacer()
            Button { owner.importSpellings() } label: { Text("Import").padding(.horizontal,12).frame(minHeight:44).contentShape(.rect) }
                .buttonStyle(PanelActionStyle(.quiet)).disabled(model.practice)
                .accessibilityHint("Adds spellings from a file you choose.")
            Button { owner.exportSpellings() } label: { Text("Export my spellings").padding(.horizontal,12).frame(minHeight:44).contentShape(.rect) }
                .buttonStyle(PanelActionStyle(.quiet)).disabled(model.practice || model.vocabulary.entries.filter(\.saved).isEmpty)
                .accessibilityHint("Saves a plain text file you choose the place for. It is not encrypted.")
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
