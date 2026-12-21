import Foundation

@MainActor extension App {
    func checkWordFlow() {
        precondition(spellings == nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        func openSpellings() {
            let service = SpellingService(directory:folder,store:InMemorySpellingStore())
            _ = service.start()
            spellings = service
        }
        openSpellings()
        defer { try? FileManager.default.removeItem(at:folder); spellings = nil }
        draft = Draft()
        model.input = ""
        model.practice = true
        run("teach new nick as Nunik",pid:front,fromVoice:true)
        precondition(island.request == nil && model.vocabulary.entries.isEmpty)
        model.practice = false
        spellings = nil
        run("save spelling new nick as Nunik",pid:front)
        approve(island.request!.id)
        precondition(model.vocabulary.entries.isEmpty && island.page == .words && island.phase == .idle && model.wordNotice.contains("unavailable"))
        openSpellings()
        model.active = true
        model.finishing = true
        voice.execute("teach new nick as Nunik")
        precondition(!model.active && !model.finishing && island.phase == .approval)
        let stale = island.request!.id
        stop()
        approve(stale)
        precondition(model.vocabulary.entries.isEmpty)
        run("teach new nick as Nunik",pid:front)
        approve(island.request!.id)
        precondition(model.vocabulary.entries.count == 1 && island.page == .words)
        precondition(!FileManager.default.fileExists(atPath:folder.path))
        voice.execute("draft new nick")
        let keep = island.request!.id
        approve(keep,original:true)
        approve(keep)
        precondition(draft.text == "new nick")
        undoPhrase()
        run("draft new nick",pid:front)
        precondition(draft.text == "new nick")
        run("draft new nick",pid:front,fromVoice:true)
        precondition(island.request != nil && draft.text == "new nick")
        approve(island.request!.id)
        precondition(draft.text == "new nick Nunik" && model.activity.first?.revision == model.revision)
        run("change Nunik to Tuesday",pid:front)
        approve(island.request!.id)
        precondition(draft.text == "new nick Tuesday")
        undoPhrase()
        precondition(draft.text == "new nick Nunik")
        redoPhrase()
        precondition(draft.text == "new nick Tuesday")
        run("save spelling new nick as Nunik",pid:front)
        approve(island.request!.id)
        precondition(spellings?.savedEntries()?.count == 1)
        run("forget new nick",pid:front)
        approve(island.request!.id)
        precondition(spellings?.savedEntries()?.count == 0 && model.vocabulary.entries.isEmpty)
        for _ in 0..<50 { note(.stopped) }
        precondition(model.activity.count == 40)
        stop()
        print("Vocabulary, consent, persistence, draft corrections and activity passed")
    }
}
