import Foundation

struct PlanReviewState {
    let plan: DraftPlan
    let revision: UUID
    let deadline: TimeInterval
    let skipped: Set<Int>
    let preview: String?

    init(plan:DraftPlan, revision:UUID, deadline:TimeInterval, skipped:Set<Int> = [], draft:Draft) {
        self.plan = plan
        self.revision = revision
        self.deadline = deadline
        self.skipped = skipped
        var trial = draft
        if let addition = plan.combined(skipping:skipped), trial.append(addition) {
            preview = addition
        } else { preview = nil }
    }

    var selected:[String] {
        plan.steps.enumerated().compactMap { skipped.contains($0.offset) ? nil : $0.element }
    }
}

struct PlanRun {
    let id:UUID
    let ticket:UUID
    let review:PlanReviewState
    var staged = [String]()
}

@MainActor extension App {
    func reviewPlan(_ plan:DraftPlan) {
        desktop.cancel()
        model.heard = ""
        presentPlan(PlanReviewState(plan:plan,revision:model.revision,
                                    deadline:ProcessInfo.processInfo.systemUptime+180,draft:draft))
    }

    private func presentPlan(_ review:PlanReviewState) {
        ask(.init(action:.plan(review),title:"Review draft plan",detail:review.preview ?? "",
                  symbol:"list.number",confirm:"Run plan"))
    }

    func togglePlanStep(_ index:Int,id:UUID) {
        guard island.phase == .approval, let request = island.request, request.id == id,
              case .plan(let review) = request.action, review.plan.steps.indices.contains(index) else { return }
        guard validPlan(review) else { abortPlan(); return }
        let skipped = review.skipped.symmetricDifference([index])
        let updated = PlanReviewState(plan:review.plan,revision:review.revision,
                                      deadline:review.deadline,skipped:skipped,draft:draft)
        presentPlan(updated)
    }

    func editPlanStep(_ index:Int,text:String,id:UUID) {
        guard island.phase == .approval, let request = island.request, request.id == id,
              case .plan(let review) = request.action, !review.skipped.contains(index),
              let updated = review.plan.editing(index,text:text) else { return }
        guard validPlan(review) else { abortPlan(); return }
        presentPlan(PlanReviewState(plan:updated,revision:review.revision,deadline:review.deadline,
                                    skipped:review.skipped,draft:draft))
    }

    func cancelPlan(_ id:UUID) {
        guard let request = island.request, request.id == id, case .plan = request.action else { return }
        stop()
    }

    private func validPlan(_ review:PlanReviewState) -> Bool {
        !model.practice && !model.guided && !model.checking && !model.active &&
            model.revision == review.revision && ProcessInfo.processInfo.systemUptime < review.deadline
    }

    private func abortPlan() {
        stop()
        report("Plan expired or draft changed. Nothing added.")
        present(.idle,page:.inspector)
    }

    func beginPlan(_ review:PlanReviewState,id:UUID) {
        guard validPlan(review), review.preview != nil else { abortPlan(); return }
        island.planRun = PlanRun(id:id,ticket:ticket,review:review)
        present(.working)
        schedulePlan()
        let remaining = max(0,review.deadline - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline:.now()+remaining) { [weak self] in
            guard let self, self.island.planRun?.id == id else { return }
            self.abortPlan()
        }
    }

    func revisitPlan(_ id:UUID) {
        guard let run = island.planRun, run.id == id, run.ticket == ticket, island.phase == .working else { return }
        guard validPlan(run.review) else { abortPlan(); return }
        resetIsland()
        presentPlan(run.review)
    }

    func schedulePlan() {
        guard let run = island.planRun, island.phase == .working, run.ticket == ticket, !island.paused else { return }
        guard validPlan(run.review) else { abortPlan(); return }
        let tick = UUID()
        island.timer = tick
        let steps = run.review.selected
        let index = run.staged.count
        model.plan = steps[index] == "\n" ? "Insert a line break" : "Add draft text"
        island.progress = Double(index+1) / Double(steps.count+1)
        report("Step \(index+1) of \(steps.count)")
        // Timers retain only their identity. Stop immediately drops all staged text.
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [weak self] in
            self?.advancePlan(tick)
        }
    }

    func advancePlan(_ tick:UUID) {
        guard tick == island.timer, var run = island.planRun, run.ticket == ticket,
              island.phase == .working, !island.paused else { return }
        guard validPlan(run.review) else { abortPlan(); return }
        let steps = run.review.selected
        run.staged.append(steps[run.staged.count])
        if run.staged.count < steps.count {
            island.planRun = run
            schedulePlan()
            return
        }
        let text = DraftPlan.join(run.staged)
        guard let approved = run.review.preview, text.utf16.elementsEqual(approved.utf16) else { abortPlan(); return }
        island.planRun = nil
        appendPhrase(text)
    }
}
