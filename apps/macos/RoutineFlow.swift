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
        guard enabled, let store, capture.draft != nil else { return }
        // The routine book is read on the memory queue. The offer only shows a cue, so nothing is said about waiting.
        Task { @MainActor in
            guard let book = await MemoryWork.shared.value({ store.book() }), enabled, let draft = capture.draft else { return }
            if capture.shouldOffer(done:true,asked:false,book:book) {
                loop.saveOffer.offer(draft,binding:binding)
                app.bubble.showRetryCue(RoutineSaveHold.prompt,duration:.seconds(6))
            } else if let problem = capture.saveProblem(done:true,asked:false,book:book) {
                // Not offered, because a replay could not run in full. Held only so that a person who asks to save
                // it hears which step and why. Nothing is ever saved from it.
                loop.saveOffer.offer(draft,binding:binding,problem:problem)
            }
        }
    }

    /// A timed-out card ends the run like a cancel, after saying so (never "Stopped").
    private static func outcome(_ result:AgentExecutor.Result,app:App) -> AgentOutcome {
        if result == .timedOut || result == .declined { app.bubble.showRetryCue(result.message,duration:.seconds(4)) }
        // A late approval that found the screen changed, or a step that had to be answered sooner, says why.
        if result == .refused, let why = ReRead.told(app.agentExecutor.refusal) { app.bubble.showRetryCue(why,duration:.seconds(4)) }
        return result.outcome ?? .cancelled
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
            // The true reason: a step that cannot be replayed (and how to forget it), or another app or page.
            let why = RoutineMatch.replayProblem(routine,bundle:first.bundle,host:first.host) ?? "That routine can’t be replayed here"
            app.bubble.showRetryCue(why,duration:.seconds(8))
            app.report(why)
            return
        }
        let until = ContinuousClock.now + AgentBudget.wallClock
        // Taken before the first step: a replay that ends after Forget everything must not write the count back.
        let generation = store.memory.generation
        let review = AgentReview()
        defer { review.dismiss() }
        // The sequencing and every gate are in `RoutineReplay.action`.
        while true {
            switch replay.action(live:live(),timedOut:ContinuousClock.now >= until) {
            case .end(let message):
                if let message, valid() { app.bubble.showRetryCue(message,duration:.seconds(4)) }
                return
            case .review(let text):
                // The card waits 30 seconds from when it shows (core/ReviewCardKeys.swift).
                // Never longer than the routine has left, so an approval can still run (core/ReviewCardKeys.swift).
                let answer = await review.askRoutine(detail:text,until:until)
                if answer == .timedOut, valid() { app.bubble.showRetryCue(ReviewCardKeys.timedOut,duration:.seconds(4)) }
                if answer == .declined, valid() { app.bubble.showRetryCue(ReviewCardKeys.cancelledLine,duration:.seconds(4)) }
                if answer == .closed, valid(), let left = AgentReview.timeLeft(until), left < ReviewCardKeys.shortest {
                    app.bubble.showRetryCue(ReRead.outOfTimeLine,duration:.seconds(4))
                }
                replay.reviewed(answer == .approved)
            case .perform(let index):
                let stored = routine.steps[index]
                guard let op = AgentStep.Op(rawValue:stored.op),
                      let screen = await SnapshotReader.forAction(op,origin:origin,binding:binding,onset:onset), live() else {
                    if live() { replay.unbound() } else { replay.cancel() }
                    continue
                }
                guard let step = RoutineMatch.step(stored,of:routine,in:screen),
                      let source = replay.source(until:until) else { replay.unbound(); continue }
                app.bubble.showRetryCue("Routine step \(index + 1): " + RoutineReplay.line(stored),duration:.seconds(4),told:.progress)
                let result = await app.agentExecutor.perform(step,screen:screen,origin:origin,binding:binding,onset:onset,
                                                             app:app,authorised:live,source:source)
                replay.performed(outcome(result,app:app))
            case .markReplayed:
                // Counted only after a complete, verified replay of exactly this routine.
                // Bookkeeping only, so it runs on the memory queue and never holds up the replay or a Stop.
                MemoryWork.shared.run { _ = try? store.markReplayed(routine,since:generation) }
            }
        }
    }
}

/// What the one routine save job did.
private enum RoutineSave: Sendable { case taken, saved, failed }

@MainActor extension App {
    /// The final wake-addressed Drive fallback. With routines on, only the
    /// exact routine phrases (`RoutineSpeech.route`) are handled here; everything
    /// else, with any held question, goes to the plan loop exactly as before. `save` is the offer taken at the start of this utterance.
    func startAgentRequest(_ command:String,raw:String,held:AgentFollowUp.Pending?,save:RoutineSaveHold.Pending?) -> Bool {
        switch RoutineSpeech.route(command,raw:raw,enabled:RoutineFlow.enabled) {
        case .goal: return startAgentLoop(command,raw:raw,held:held)
        case .save: return saveRoutine(command,offer:save)
        case .run(let name): return replayRoutine(name)
        case .forget(let name): return askForgetRoutine(name)
        case .forgetIfSaved(let name):
            return askForgetRoutine(name) { [weak self] in _ = self?.startAgentLoop(command,raw:raw,held:held) }
        case .list: return listRoutines()
        case .off:
            waitForDrive()
            bubble.showRetryCue(RoutineWords.off,duration:.seconds(6))
            report(RoutineWords.off)
            return true
        case .forgetOne:
            waitForDrive()
            bubble.showRetryCue(RoutineWords.forgetOne,duration:.seconds(8))
            report(RoutineWords.forgetOne)
            return true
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
            // A task that cannot replay in full is never saved: say which step and why.
            if let why = offer?.refusal(command,binding:here,at:.now) {
                bubble.showRetryCue(why,duration:.seconds(8))
                report(why)
                return true
            }
            bubble.showRetryCue("Finish a task first, then say “Proxa, save routine as” and a name")
            return true
        }
        guard let store = RoutineFlow.store else {
            bubble.showRetryCue("Routines can’t be saved right now")
            return true
        }
        guard agentWork == nil else {
            bubble.showRetryCue("Wait for the task to finish, then save the routine")
            return true
        }
        // The Keychain and the file lock can take seconds, so the checks and the write run on the memory queue,
        // inside the task that Stop cancels. A Stop ends the task and shows nothing, but it does not drop the write the person asked for, and a Forget queued after it removes what it wrote.
        bubble.showRetryCue("Working",told:.progress)
        agentWork = Task { @MainActor [weak self] in
            defer { if !Task.isCancelled { self?.agentWork = nil } }
            // The name check and the write are one job, so nothing can be saved between them. Never replace a
            // routine the person already has.
            let outcome = await MemoryWork.shared.value(always: true) { () -> RoutineSave in
                if store.book().find(routine.name) != nil { return .taken }
                return ((try? store.save(routine)) ?? false) ? .saved : .failed
            }
            guard !Task.isCancelled, let self, let outcome else { return }
            switch outcome {
            case .taken: self.bubble.showRetryCue("You already have a routine with that name. Choose another")
            case .saved: self.bubble.showRetryCue("Saved the routine " + routine.name,told:.progress)
            case .failed: self.bubble.showRetryCue("I couldn’t save that routine")
            }
        }
        return true
    }

    private func replayRoutine(_ name:String) -> Bool {
        guard AgentLoop.enabled, agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled() else { return false }
        guard let store = RoutineFlow.store else {
            waitForDrive()
            bubble.showRetryCue("I don’t have a routine with that name")
            return true
        }
        // Looking the routine up reads the Keychain and the file, so it waits on the memory queue inside the task
        // that Stop cancels. A Stop while it waits ends the task before anything is cleared or started.
        bubble.showRetryCue("Working",told:.progress)
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let looked = await MemoryWork.shared.value { () -> (Routine,Bool)? in
                guard let routine = store.book().find(name) else { return nil }
                return (routine,store.needsReview(routine.name))
            }
            let found:(Routine,Bool)? = looked ?? nil
            guard !Task.isCancelled, self.agentLoopAllowed else { return }
            guard let (routine,needsReview) = found else {
                self.waitForDrive()
                self.bubble.showRetryCue("I don’t have a routine with that name")
                return
            }
            self.pointLesson.cancel()
            self.clearSearchOffer()
            self.pendingDriveLaunch = nil
            self.canvaFollowUp = nil
            self.clearResults()
            self.waitForDrive()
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

    /// "Proxa, list routines". Reads the names on the memory queue and says them. Names only, never steps.
    private func listRoutines() -> Bool {
        guard agentLoopAllowed else { return false }
        waitForDrive()
        guard let store = RoutineFlow.store else {
            bubble.showRetryCue(RoutineWords.unavailable)
            return true
        }
        bubble.showRetryCue("Working",told:.progress)
        agentWork = Task { @MainActor [weak self] in
            defer { if !Task.isCancelled { self?.agentWork = nil } }
            let names = await MemoryWork.shared.value { store.book().routines.map(\.name) }
            guard !Task.isCancelled, let self else { return }
            let line = names.map(RoutineWords.list) ?? RoutineWords.unavailable
            self.bubble.showRetryCue(line,duration:.seconds(8))
            self.report(line)
        }
        return true
    }

    /// "Proxa, forget routine" and a name. Finds the routine on the memory queue, then shows a review card that
    /// names it. Nothing is deleted until the person presses Forget. Cancel is the default.
    /// `otherwise` runs, instead of any routine line, when no saved routine has exactly this name: a "delete" or
    /// "remove" request that names no routine is an ordinary goal.
    private func askForgetRoutine(_ name:String, otherwise:(@MainActor () -> Void)? = nil) -> Bool {
        guard agentLoopAllowed else { return false }
        waitForDrive()
        guard let store = RoutineFlow.store else {
            if let otherwise { otherwise(); return true }
            bubble.showRetryCue(RoutineWords.unavailable)
            return true
        }
        bubble.showRetryCue("Working",told:.progress)
        agentWork = Task { @MainActor [weak self] in
            defer { if !Task.isCancelled { self?.agentWork = nil } }
            let looked = await MemoryWork.shared.value { store.book().find(name)?.name }
            guard !Task.isCancelled, let self else { return }
            guard let found = looked ?? nil, otherwise == nil || found == name || found.lowercased() == name.lowercased() else {
                if let otherwise { otherwise(); return }
                self.bubble.showRetryCue(RoutineWords.forgetMissing,duration:.seconds(8))
                self.report(RoutineWords.forgetMissing)
                return
            }
            self.model.heard = ""
            self.model.plan = RoutineWords.cardTitle(found)
            self.ask(.init(action:.forgetRoutine(found),title:RoutineWords.cardTitle(found),detail:RoutineWords.cardDetail,
                           symbol:"trash",confirm:RoutineWords.confirm))
        }
        return true
    }

    /// After the person pressed Forget on the card only. The removal is an `always` job on the memory queue, like
    /// every other removal the person asked for, so a Stop does not drop it. The result is said afterwards.
    func forgetRoutineConfirmed(_ name:String) {
        guard let store = RoutineFlow.store else {
            report(RoutineWords.notForgotten)
            finish(RoutineWords.notForgotten,outcome:.failed)
            return
        }
        island.phase = .working
        MemoryWork.shared.run(always:true,{ (try? store.remove(named:name)) ?? false }) { [weak self] removed in
            guard let self else { return }
            let line = removed == true ? RoutineWords.forgotten(name) : RoutineWords.notForgotten
            self.report(line)
            self.finish(line,outcome:removed == true ? .verified : .failed)
        }
    }
}
