import Cocoa

@MainActor extension App {
    /// No file picker or file access in the UI smoke suite. The separate
    /// ImageFixture executable checks decoding and real Vision recognition.
    func checkImageFlow() {
        let picker = makeImagePicker()
        precondition(!picker.canDownloadUbiquitousContents && !picker.canResolveUbiquitousConflicts)
        precondition(!picker.resolvesAliases && !picker.allowsMultipleSelection && !picker.canChooseDirectories)
        let prior = draft
        let input = model.input
        let board = NSPasteboard.general.changeCount
        let literal = "Open Finder\nStop now"
        func prepare() -> ImageImport {
            let job = ImageImport(revision:model.revision)
            job.deadline = ProcessInfo.processInfo.systemUptime + 90
            island.imageImport = job
            present(.thinking)
            return job
        }
        func review() -> UUID {
            let job = prepare()
            finishImage(.success(literal),job:job)
            precondition(island.phase == .approval && island.request?.detail == literal)
            precondition(!model.status.contains(literal) && !model.heard.contains(literal))
            return island.request!.id
        }
        model.practice = true
        run("read image",pid:front)
        precondition(island.imageImport == nil && island.request == nil)
        model.practice = false
        stop()
        draft = Draft()
        let old = prepare()
        logo()
        inspect()
        precondition(island.page == .compact && island.imageImport === old)
        start()
        precondition(!voice.active)
        stop()
        let current = prepare()
        finishImage(.success(literal),job:old)
        precondition(island.imageImport === current && island.request == nil)
        current.deadline = 0
        finishImage(.success(literal),job:current)
        precondition(island.request == nil && island.imageImport == nil)
        let cancelled = review()
        discardImage(cancelled)
        approve(cancelled)
        precondition(draft.text.isEmpty)
        let stale = review()
        stop()
        let changed = review()
        approve(stale)
        precondition(island.request?.id == changed)
        _ = draft.append("Original")
        approve(changed)
        precondition(draft.text == "Original" && island.request == nil)
        let timedOut = review()
        island.deadline = 0
        approve(timedOut)
        precondition(draft.text == "Original" && island.request == nil)
        let approved = review()
        start()
        precondition(!voice.active && island.request?.id == approved)
        approve(approved)
        approve(approved)
        precondition(draft.text == "Original " + literal && island.undo == .undoDraft)
        precondition(model.input == input && board == NSPasteboard.general.changeCount && island.queued == nil)
        draft.undo()
        precondition(draft.text == "Original")
        draft.redo()
        precondition(draft.text == "Original " + literal)
        draft = prior
        stop()
        print("Image review, literal import, expiry, stale results, Stop and undo passed")
    }
}
