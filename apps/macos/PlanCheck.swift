import Cocoa

@MainActor extension App {
    func checkPlanFlow() {
        let saved = draft
        let clipboard = NSPasteboard.general.changeCount
        let phrase = "Plan draft Open Finder then new line then draft Stop now"
        draft = Draft()
        _ = draft.append("Original")
        model.practice = true
        run(phrase,pid:front)
        precondition(island.request == nil && island.planRun == nil)
        model.practice = false
        run("plan draft Hello then open Finder",pid:front)
        precondition(island.request == nil && island.queued == nil && !island.canPause)
        run(phrase,pid:front,fromVoice:true)
        let initial = island.request!.id
        let deadline = island.deadline
        togglePlanStep(1,id:initial)
        let revised = island.request!
        precondition(revised.id != initial && revised.detail == "Open Finder Stop now" && island.deadline == deadline)
        approve(initial)
        cancelPlan(initial)
        precondition(island.request?.id == revised.id)
        approve(revised.id)
        approve(revised.id)
        advancePlan(island.timer)
        precondition(draft.text == "Original" && island.planRun?.staged.count == 1)
        let pending = island.timer
        pauseWork()
        advancePlan(pending)
        precondition(island.paused && draft.text == "Original")
        pauseWork()
        advancePlan(pending)
        precondition(island.planRun?.staged.count == 1)
        revisitPlan(revised.id)
        let again = island.request!.id
        precondition(island.planRun == nil && island.deadline == deadline && again != revised.id)
        togglePlanStep(1,id:again)
        approve(island.request!.id)
        advancePlan(island.timer)
        advancePlan(island.timer)
        let last = island.timer
        stop()
        advancePlan(last)
        precondition(draft.text == "Original" && island.planRun == nil)
        run(phrase,pid:front)
        approve(island.request!.id)
        advancePlan(island.timer)
        _ = draft.append("Intervening")
        advancePlan(island.timer)
        precondition(island.planRun == nil && draft.text == "Original Intervening")
        draft.undo()
        run(phrase,pid:front)
        approve(island.request!.id)
        for _ in 0..<3 { advancePlan(island.timer) }
        precondition(draft.text == "Original Open Finder\nStop now" && island.undo == .undoDraft)
        precondition(island.planRun == nil && !island.canPause && clipboard == NSPasteboard.general.changeCount)
        draft.undo()
        precondition(draft.text == "Original")
        draft.redo()
        precondition(draft.text == "Original Open Finder\nStop now")
        run(phrase,pid:front)
        togglePlanStep(0,id:island.request!.id)
        guard case .plan(let invalid) = island.request?.action else { preconditionFailure() }
        precondition(invalid.preview == nil)
        cancelPlan(island.request!.id)
        draft = saved
        stop()
        print("Draft plan review, skip, pause, revision, Stop, atomic undo and redo passed")
    }
}
