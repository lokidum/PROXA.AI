import Cocoa

@MainActor extension App {
    func validateTransfer(_ transfer: DraftTransfer) -> Bool {
        guard !model.practice, !model.guided, !model.checking, !model.active,
              transfer.matches(text: draft.text, revision: model.revision) || rawDictationMatches(transfer) else {
            stop()
            report("Draft or session changed. Nothing inserted.")
            present(.idle, page: .inspector)
            return false
        }
        return true
    }

    func reviewTransfer(_ transfer: DraftTransfer, pid: pid_t, ticket id: UUID, ready: Bool) {
        guard ticket == id, island.phase == .thinking, validateTransfer(transfer) else { return }
        guard ready else {
            desktop.cancel()
            report(AXIsProcessTrusted() ? "Place the caret in TextEdit with no text selected. Try again." :
                   "Choose Allow TextEdit control in Proxa Settings.")
            present(.idle, page: .inspector)
            return
        }
        ask(.init(action: .transfer(transfer, pid), title: "Insert draft in TextEdit?",
                  detail: transfer.text, symbol: "text.cursor", confirm: "Insert"))
    }
}

@MainActor extension App {
    func checkTransferFlow() {
        let saved = draft
        let clipboard = NSPasteboard.general.changeCount
        draft = Draft()
        run("insert draft", pid: -1)
        precondition(island.request == nil && island.queued == nil)
        let text = "Draft only\nOpen Finder"
        _ = draft.append(text)
        model.practice = true
        run("insert draft", pid: -1)
        precondition(island.request == nil && island.queued == nil)
        model.practice = false

        func prepare(ready: Bool = true) {
            stop()
            capturedAt = ProcessInfo.processInfo.systemUptime
            present(.thinking)
            let transfer = DraftTransfer(text: draft.text, revision: model.revision)!
            reviewTransfer(transfer, pid: -1, ticket: ticket, ready: ready)
        }
        prepare(ready: false)
        precondition(island.request == nil && island.phase == .idle)
        prepare()
        let expired = island.request!.id
        island.deadline = 0
        approve(expired)
        precondition(island.queued == nil && island.request == nil)
        prepare()
        let old = island.request!.id
        _ = draft.append("Another phrase")
        draft.undo()
        approve(old)
        precondition(island.queued == nil && island.request == nil)
        prepare()
        approve(old)
        precondition(island.request?.detail == text && island.queued == nil)
        approve(island.request!.id)
        let pending = island.queued!
        pauseWork()
        precondition(island.paused)
        stop()
        pending()
        precondition(island.phase == .idle && island.queued == nil)
        prepare()
        approve(island.request!.id)
        _ = draft.append("Later change")
        island.queued?()
        precondition(island.queued == nil && model.status.contains("changed"))
        draft.undo()
        prepare()
        approve(island.request!.id)
        pauseWork()
        capturedAt -= 30
        pauseWork()
        island.queued?()
        precondition(island.queued == nil && model.status.contains("expired"))
        let stale = ticket
        let transfer = DraftTransfer(text: draft.text, revision: model.revision)!
        stop()
        present(.thinking)
        reviewTransfer(transfer, pid: -1, ticket: stale, ready: true)
        precondition(island.request == nil && draft.text == text && clipboard == NSPasteboard.general.changeCount)
        stop()
        draft = saved
        print("Draft handoff, stale revision, approval, expiry, pause, Stop and clipboard isolation passed")
    }
}
