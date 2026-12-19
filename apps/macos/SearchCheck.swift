import Cocoa

@MainActor extension App {
    func sampleSearch() -> SearchSnapshot {
        let sample = "Send the brief on Tuesday.\nThe final review is on Tuesday at 10 am.\nConfirm Tuesday with Mia."
        return SearchSnapshot(id:UUID(),pid:front,deadline:ProcessInfo.processInfo.systemUptime+23,
                              matches:DocumentSearch.matches(in:sample,query:"Tuesday").map(\.preview))
    }

    func checkSearchFlow() {
        let clipboard = NSPasteboard.general.changeCount
        let saved = draft.text
        model.practice = true
        run("Find Tuesday in TextEdit",pid:front)
        precondition(island.request == nil && island.searchPID == nil)
        model.practice = false
        let snapshot = sampleSearch()
        island.searchPID = snapshot.pid
        showMatch(snapshot,index:0)
        let initial = island.request!.id
        moveSearch(-1,id:initial)
        precondition(island.request?.id == initial && island.deadline == snapshot.deadline)
        moveSearch(1,id:initial)
        let next = island.request!.id
        approve(initial)
        cancelSearch(initial)
        guard case .search(let current,1) = island.request?.action else { preconditionFailure() }
        precondition(next != initial && current.id == snapshot.id && island.deadline == snapshot.deadline)
        precondition(!model.status.contains("Tuesday") && island.request?.detail == "TextEdit")
        approve(next)
        let pending = island.queued!
        pauseWork()
        precondition(island.paused)
        stop()
        pending()
        precondition(island.queued == nil && island.searchPID == nil && island.request == nil)
        island.searchPID = snapshot.pid
        showMatch(snapshot,index:2)
        let last = island.request!.id
        moveSearch(1,id:last)
        precondition(island.request?.id == last)
        moveSearch(-1,id:last)
        island.deadline = 0
        approve(island.request!.id)
        precondition(island.request == nil && island.queued == nil && island.searchPID == nil)
        island.searchPID = snapshot.pid
        showMatch(snapshot,index:1)
        cancelSearch(island.request!.id)
        precondition(island.request == nil && island.searchPID == nil && island.queued == nil)
        precondition(clipboard == NSPasteboard.general.changeCount && saved == draft.text)
        stop()
        print("TextEdit search review, navigation, stale approval, expiry, pause, Stop and cancellation passed")
    }
}
