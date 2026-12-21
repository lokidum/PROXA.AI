import AppKit
import Carbon

/// Saving and replaying routines (`proxa.routines`, off by default). Saving
/// happens only when the person says a name; a replay goes through the same
/// executor as the plan loop, one step at a time, with an ungrounded planner
/// source so every step gets the strictest review.
@MainActor enum RoutineFlow {
    static let flag = "proxa.routines"
    static var enabled:Bool { ExperimentalFlags.effective(flag) }

    static var store:RoutineStore? { Memory.shared.map { RoutineStore(memory:$0) } }

    /// After a plan loop finished as done. Shows the offer; saves nothing.
    static func offer(_ capture:RoutineCapture,binding:AgentFollowUp.Binding,loop:AgentLoop,app:App) {
        guard enabled, let store, capture.shouldOffer(done:true,asked:false,book:store.book()),
              let draft = capture.draft else { return }
        loop.saveOffer.offer(draft,binding:binding)
        app.bubble.showRetryCue(RoutineSaveHold.prompt,duration:.seconds(6))
    }

    private static func outcome(_ result:AgentExecutor.Result) -> AgentOutcome {
        switch result {
        case .verified(let detail): return .verified(detail)
        case .refused: return .refused
        case .uncertain: return .uncertain
        case .cancelled: return .cancelled
        case .unverified(let note): return .unverified(note)
        }
    }

    /// `valid` is the same check the plan loop is started with.
    static func replay(_ routine:Routine,needsReview:Bool,store:RoutineStore,origin:AppIdentity,binding:ScreenBinding,
                       onset:GuideOnset,app:App,valid:@escaping @MainActor () -> Bool) async {
        // Every guard the plan loop holds, plus this flag. Never rebinds.
        let live:@MainActor () -> Bool = {
            valid() && app.agentLoopAllowed && AgentLoop.enabled && enabled && !Task.isCancelled &&
                !IsSecureEventInputEnabled() && !DirectControl.isProtected(origin.bundle) &&
                MacWorkspace().active == origin && binding.isCurrent(for:origin.pid) && onset.current(origin)
        }
        guard live(), let first = await SnapshotReader.read(origin,binding:binding,onset:onset), live() else { return }
        guard var replay = RoutineReplay(routine,needsReview:needsReview,bundle:first.bundle,host:first.host) else {
            app.bubble.showRetryCue("That routine was saved in another app or page")
            return
        }
        let until = ContinuousClock.now + AgentBudget.wallClock
        let review = AgentReview()
        defer { review.dismiss() }
        // The sequencing and every gate are in `RoutineReplay.action`.
        while true {
            switch replay.action(live:live(),timedOut:ContinuousClock.now >= until) {
            case .end(let message):
                if let message, valid() { app.bubble.showRetryCue(message,duration:.seconds(4)) }
                return
            case .review(let text):
                replay.reviewed(await review.askRoutine(detail:text,deadline:min(until,.now + .seconds(30))))
            case .perform(let index):
                let stored = routine.steps[index]
                guard let op = AgentStep.Op(rawValue:stored.op),
                      let screen = await SnapshotReader.forAction(op,origin:origin,binding:binding,onset:onset), live() else {
                    if live() { replay.unbound() } else { replay.cancel() }
                    continue
                }
                guard let step = RoutineMatch.step(stored,of:routine,in:screen),
                      let source = replay.source(until:until) else { replay.unbound(); continue }
                app.bubble.showRetryCue("Routine step \(index + 1): " + RoutineReplay.line(stored),duration:.seconds(4))
                let result = await app.agentExecutor.perform(step,screen:screen,origin:origin,binding:binding,onset:onset,
                                                             app:app,authorised:live,source:source)
                replay.performed(outcome(result))
            case .markReplayed:
                // Counted only after a complete, verified replay of exactly this routine.
                _ = try? store.markReplayed(routine)
            }
        }
    }
}

@MainActor extension App {
    /// The final wake-addressed Drive fallback. With routines on, only the
    /// exact routine phrases (`RoutineSpeech.route`) are handled here; everything
    /// else, with any held question, goes to the plan loop exactly as before. `save` is the offer taken at the start of this utterance.
    func startAgentRequest(_ command:String,raw:String,held:AgentFollowUp.Pending?,save:RoutineSaveHold.Pending?) -> Bool {
        switch RoutineSpeech.route(command,raw:raw,enabled:RoutineFlow.enabled) {
        case .goal: return startAgentLoop(command,raw:raw,held:held)
        case .save: return saveRoutine(command,offer:save)
        case .run(let name): return replayRoutine(name)
        case .badName:
            waitForDrive()
            bubble.showRetryCue("Routine names use letters, numbers and spaces")
            return true
        }
    }

    private func saveRoutine(_ command:String,offer:RoutineSaveHold.Pending?) -> Bool {
        guard agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen,
              speechScreenMatches(origin), appWorkspace.active == origin else { return false }
        waitForDrive()
        let here = AgentFollowUp.Binding(bundle:origin.bundle,pid:origin.pid,window:binding.window.id,mode:model.mode.rawValue)
        guard let routine = offer?.routine(command,binding:here,at:.now) else {
            bubble.showRetryCue("Finish a task first, then say “Proxa, save routine as” and a name")
            return true
        }
        guard let store = RoutineFlow.store else {
            bubble.showRetryCue("Routines can’t be saved right now")
            return true
        }
        // Never replace a routine the person already has.
        guard store.book().find(routine.name) == nil else {
            bubble.showRetryCue("You already have a routine with that name. Choose another")
            return true
        }
        let saved = (try? store.save(routine)) ?? false
        bubble.showRetryCue(saved ? "Saved the routine " + routine.name : "I couldn’t save that routine")
        return true
    }

    private func replayRoutine(_ name:String) -> Bool {
        guard AgentLoop.enabled, agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled() else { return false }
        guard let store = RoutineFlow.store, let routine = store.book().find(name) else {
            waitForDrive()
            bubble.showRetryCue("I don’t have a routine with that name")
            return true
        }
        let needsReview = store.needsReview(routine.name)
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid:@MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.agentLoopAllowed && self.voice.recording && self.voice.inputRunning
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
            guard valid() else { return }
            await RoutineFlow.replay(routine,needsReview:needsReview,store:store,origin:origin,binding:binding,
                                     onset:onset,app:self,valid:valid)
        }
        return true
    }
}
