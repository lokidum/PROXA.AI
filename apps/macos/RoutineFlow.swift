import AppKit
import Carbon

/// Saving and replaying routines (`proxa.routines`, off by default). Saving
/// happens only when the person says a name; a replay goes through the same
/// executor as the plan loop, one step at a time, with an ungrounded planner
/// source so every step gets the strictest review.
@MainActor enum RoutineFlow {
    static let flag = "proxa.routines"
    static var enabled:Bool { ExperimentalFlags.effective(flag) }

    /// Set only by the smoke check: answers the name lookup, with no store and no memory queue.
    static var findForCheck:(@MainActor (String) async -> String?)?

    /// Set only by the smoke check: answers the lookup before a replay, and takes the removal after a confirmation.
    static var replayForCheck:(@MainActor (String) async -> (Routine,Bool)?)?
    static var removeForCheck:(@MainActor (String) -> Bool)?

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
        var first:ScreenSnapshot? = nil
        if live() { first = await SnapshotReader.read(origin,binding:binding,onset:onset) }
        if Task.isCancelled { return }
        guard let first, live() else { app.refuseAfterLookup(); return }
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
        // The person has heard why the replay is ending, so no later line replaces it.
        var told = false
        // The sequencing and every gate are in `RoutineReplay.action`.
        while true {
            switch replay.action(live:live(),timedOut:ContinuousClock.now >= until) {
            case .end:
                if Task.isCancelled { return }
                let here = live()
                if let line = replay.endLine(live:here,told:told) {
                    app.bubble.showRetryCue(line,duration:.seconds(here ? 4 : 6))
                    if !here { app.report(line) }
                }
                return
            case .review(let text):
                // The card waits 30 seconds from when it shows (core/ReviewCardKeys.swift).
                // Never longer than the routine has left, so an approval can still run (core/ReviewCardKeys.swift).
                let answer = await review.askRoutine(detail:text,until:until)
                // Said even when the window has changed since: it is the true reason nothing ran.
                if answer == .timedOut || answer == .declined, !Task.isCancelled {
                    app.bubble.showRetryCue(answer == .timedOut ? ReviewCardKeys.timedOut : ReviewCardKeys.cancelledLine,duration:.seconds(4))
                    told = true
                }
                if answer == .closed, valid(), let left = AgentReview.timeLeft(until), left < ReviewCardKeys.shortest {
                    app.bubble.showRetryCue(ReRead.outOfTimeLine,duration:.seconds(4))
                    told = true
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
                if result == .timedOut || result == .declined { told = true }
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
            return askForgetRoutine(name) { [weak self] start in
                self?.startAgentLoop(command,raw:raw,held:held,captured:start) ?? false
            }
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
            guard !Task.isCancelled, let self else { return }
            switch outcome ?? .failed {
            case .taken: self.bubble.showRetryCue("You already have a routine with that name. Choose another")
            case .saved: self.bubble.showRetryCue("Saved the routine " + routine.name,told:.progress)
            case .failed: self.bubble.showRetryCue("I couldn’t save that routine")
            }
        }
        return true
    }

    private func replayRoutine(_ name:String) -> Bool {
        guard AgentLoop.enabled, agentLoopAllowed, let start = agentStart else { return false }
        let origin = start.origin, binding = start.binding, onset = start.onset
        guard appWorkspace.active == origin, pairAllowed,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled() else { return false }
        let store = RoutineFlow.store
        let stand = RoutineFlow.replayForCheck
        // Taken above, before the re-arm clears it. The microphone opens now so that a spoken Stop is heard while
        // the store is read.
        waitForDrive()
        if store == nil, stand == nil {
            bubble.showRetryCue("I don’t have a routine with that name")
            return true
        }
        // Looking the routine up reads the Keychain and the file, so it waits on the memory queue inside the task
        // that Stop cancels. A Stop while it waits ends the task before anything is cleared or started.
        bubble.showRetryCue("Working",told:.progress)
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            var found:(Routine,Bool)? = nil
            if let stand {
                found = await stand(name)
            } else if let store {
                let looked = await MemoryWork.shared.value { () -> (Routine,Bool)? in
                    guard let routine = store.book().find(name) else { return nil }
                    return (routine,store.needsReview(routine.name))
                }
                if let looked { found = looked }
            }
            if Task.isCancelled { return }
            // A password field or another page came up while the store was read: say so and keep listening.
            guard self.agentLoopAllowed else { self.refuseAfterLookup(); return }
            guard let (routine,needsReview) = found, let store else {
                self.waitForDriveAfterLookup()
                self.bubble.showRetryCue("I don’t have a routine with that name")
                return
            }
            self.pointLesson.cancel()
            self.clearSearchOffer()
            self.pendingDriveLaunch = nil
            self.canvaFollowUp = nil
            self.clearResults()
            self.waitForDriveAfterLookup()
            let valid:@MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.agentLoopAllowed && self.driveCaptureLive
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
            guard valid() else {
                if !Task.isCancelled { self.refuseAfterLookup() }
                return
            }
            await RoutineFlow.replay(routine,needsReview:needsReview,store:store,origin:origin,binding:binding,
                                     onset:onset,app:self,valid:valid)
        }
        return true
    }

    /// A request that waited and can no longer start: Drive listens again and the person is told. A card, a reading
    /// or a pause that came up meanwhile owns the microphone and re-arms Drive when it ends, so it is left alone.
    func refuseAfterLookup() {
        agentWork = nil
        if island.request == nil, !island.reading, !island.paused { waitForDriveAfterLookup() }
        bubble.showRetryCue(RoutineWords.notStarted,duration:.seconds(6))
        report(RoutineWords.notStarted)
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
    /// names it. Nothing is deleted until the person presses Forget or says "Proxa, confirm forget". Cancel is the default.
    /// `otherwise` runs, instead of any routine line, when no saved routine has exactly this name: a "delete" or
    /// "remove" request that names no routine is an ordinary goal. It is handed what the request was spoken over,
    /// taken here before the lookup, and says whether the plan loop started.
    /// The microphone opens before the lookup, so a spoken Stop is heard while "Working" shows. Every outcome keeps
    /// that capture (`waitForDriveAfterLookup`), because a second re-arm would meet it and end Drive.
    private func askForgetRoutine(_ name:String, otherwise:(@MainActor (AgentStart) -> Bool)? = nil) -> Bool {
        guard agentLoopAllowed else { return false }
        var planned:(@MainActor () -> Bool)? = nil
        if let otherwise {
            let start = agentStart
            let plan:@MainActor () -> Bool = {
                guard let start else { return false }
                return otherwise(start)
            }
            planned = plan
        }
        let store = RoutineFlow.store
        let stand = RoutineFlow.findForCheck
        waitForDrive()
        if store == nil, stand == nil {
            if let planned { settleForget(name,found:nil,otherwise:planned); return true }
            bubble.showRetryCue(RoutineWords.unavailable)
            return true
        }
        bubble.showRetryCue("Working",told:.progress)
        agentWork = Task { @MainActor [weak self] in
            var found:String? = nil
            if let stand {
                found = await stand(name)
            } else if let store {
                let looked = await MemoryWork.shared.value { store.book().find(name)?.name }
                if let looked { found = looked }
            }
            // A Stop or a newer request already owns `agentWork`.
            guard !Task.isCancelled, let self else { return }
            guard self.agentLoopAllowed else { self.refuseAfterLookup(); return }
            self.settleForget(name,found:found,otherwise:planned)
        }
        return true
    }

    /// The end of the lookup: the card for a saved routine, the plan loop for an ordinary goal, or a line that says
    /// why nothing happened. `agentWork` is cleared only when the plan loop did not take it over.
    private func settleForget(_ name:String,found:String?,otherwise:(@MainActor () -> Bool)?) {
        if let found, otherwise == nil || found.lowercased() == name.lowercased() {
            agentWork = nil
            // Drive's capture closes, and the card opens its own for Stop, "Proxa cancel" and the confirmation
            // (`listenForApproval`). Drive listens again when the card ends (`finish`).
            driveTask?.cancel()
            driveTask = nil
            if driveCaptureOpen { closeDriveCapture() }
            model.heard = ""
            model.plan = RoutineWords.cardTitle(found)
            ask(.init(action:.forgetRoutine(found),title:RoutineWords.cardTitle(found),detail:RoutineWords.cardDetail,
                      symbol:"trash",confirm:RoutineWords.confirm))
            return
        }
        if let otherwise {
            if !otherwise() { refuseAfterLookup() }
            return
        }
        agentWork = nil
        waitForDriveAfterLookup()
        bubble.showRetryCue(RoutineWords.forgetMissing,duration:.seconds(8))
        report(RoutineWords.forgetMissing)
    }

    /// The smoke check for "delete" and "remove" requests that name no saved routine: the real request, routing,
    /// lookup task, re-arm and plan loop start. The lookup answers later, as the memory queue does, and Drive's
    /// microphone, the store and the loop itself are stood in for. No window, store, microphone or model is used.
    func checkRoutineFallback() {
        let workspace = appWorkspace, savedPID = voiceTarget
        let fake = SampleWorkspace()
        let defaults = UserDefaults.standard
        let arguments = defaults.volatileDomain(forName:UserDefaults.argumentDomain)
        var switched = arguments
        for key in [RoutineFlow.flag,AgentLoop.flag] {
            switched[key] = true
            for parent in ExperimentalFlags.flag(key)?.allParents ?? [] { switched[parent] = true }
        }
        defaults.setVolatileDomain(switched,forName:UserDefaults.argumentDomain)
        appWorkspace = fake
        var current = true
        let element = AXUIElementCreateApplication(fake.origin.pid)
        let bounds = CGRect(x:0,y:0,width:640,height:480)
        let display = ScreenBinding.Display(id:1,frame:bounds,visible:bounds,scale:1,rotation:0)
        guard let screen = ScreenBinding(window:.init(id:44,bounds:bounds),displays:[display],pointer:.zero,visible:true) else {
            preconditionFailure("the sample window is valid")
        }
        AgentStart.forCheck = AgentStart(origin:fake.origin,
            binding:screen,
            onset:GuideOnset(pid:fake.origin.pid,focus:.init(window:element,focus:element,role:"AXTextArea",area:nil,selection:nil),pageStamp:nil),
            current:{ current })
        defer {
            RoutineFlow.findForCheck = nil
            RoutineFlow.replayForCheck = nil
            RoutineFlow.removeForCheck = nil
            AgentStart.forCheck = nil
            AgentStart.runForCheck = nil
            stop()
            DriveCaptureStandIn.current = nil
            appWorkspace = workspace
            voiceTarget = savedPID
            defaults.setVolatileDomain(arguments,forName:UserDefaults.argumentDomain)
        }
        precondition(RoutineFlow.enabled && AgentLoop.enabled,"routines and the plan loop are on for this check only")
        var capture = DriveCaptureStandIn()
        var ran:[String] = []
        var stopped = 0
        AgentStart.runForCheck = { goal in
            ran.append(goal)
            while !Task.isCancelled { do { try await Task.sleep(for:.milliseconds(5)) } catch { break } }
            stopped += 1
        }
        /// Lets the queued work run until `done`, or for two seconds.
        func settle(_ done:() -> Bool) {
            let end = Date().addingTimeInterval(2)
            while !done(), Date() < end { RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.01)) }
        }
        func pause(_ seconds:TimeInterval) {
            let end = Date().addingTimeInterval(seconds)
            settle { Date() >= end }
        }
        var hold = false
        func lookup() async {
            repeat { do { try await Task.sleep(for:.milliseconds(60)) } catch { return } } while hold && !Task.isCancelled
        }
        /// `quick` answers the lookup at once, so it ends about when the re-arm queued ahead of it runs.
        func stage(found:String? = nil,quick:Bool = false) {
            stop()
            capture = DriveCaptureStandIn()
            DriveCaptureStandIn.current = capture
            ran = []
            stopped = 0
            hold = false
            model.continuous = true
            model.mode = .selfDrive
            voiceTarget = fake.origin.pid
            speechOrigin = fake.origin
            bubble.clearRetryCue()
            RoutineFlow.findForCheck = { _ in
                if !quick { await lookup() }
                return found
            }
            RoutineFlow.replayForCheck = { _ in
                await lookup()
                return nil
            }
        }
        func request(_ said:String) {
            precondition(startAgentRequest(said,raw:"Proxa, " + said,held:nil,save:nil),"the request is taken: " + said)
        }
        for said in ["delete the word routine","delete routine Nothing"] {
            for quick in [false,true] {
                stage(quick:quick)
                request(said)
                settle { !ran.isEmpty || !model.continuous }
                pause(0.1)
                precondition(model.continuous,"Drive stays on: " + said)
                precondition(capture.opened == 1 && capture.open,"the microphone opens once: " + said)
                precondition(ran == [said] && stopped == 0 && agentWork != nil,"the plan loop runs: " + said)
                precondition(bubble.retryCue != RoutineWords.notStarted,"nothing was refused: " + said)
                stop()
                settle { stopped == 1 }
                precondition(stopped == 1 && agentWork == nil && !model.continuous,"Stop ends the plan loop: " + said)
            }
        }
        // The microphone is open while the store is read, so a spoken Stop is heard, and then nothing starts.
        for said in ["delete the word routine","run routine Tidy"] {
            stage()
            hold = true
            request(said)
            settle { capture.open }
            precondition(capture.open && capture.opened == 1 && agentWork != nil && ran.isEmpty,"Stop can be heard during the lookup: " + said)
            stop()
            hold = false
            pause(0.2)
            precondition(ran.isEmpty && capture.opened == 1 && agentWork == nil && !model.continuous
                         && bubble.retryCue != RoutineWords.notStarted,"a Stop during the lookup ends the request: " + said)
        }
        // The capture ended while the store was read: it opens again and the loop runs.
        stage()
        hold = true
        request("delete the word routine")
        settle { capture.open }
        capture.open = false
        hold = false
        settle { !ran.isEmpty }
        precondition(model.continuous && capture.open && capture.opened == 2 && ran.count == 1,"a closed capture opens again after the lookup")
        // The window changed while the store was read: nothing starts, the person is told and Drive still listens.
        stage()
        current = false
        request("delete the word routine")
        settle { bubble.retryCue == RoutineWords.notStarted }
        pause(0.05)
        precondition(agentWork == nil && ran.isEmpty && model.continuous && capture.open && capture.opened == 1,"a refused start keeps listening")
        precondition(bubble.retryCue == RoutineWords.notStarted,"a refused start says a line")
        // Nothing was captured in the first place: the same line, never silence.
        stage()
        current = true
        speechOrigin = nil
        request("delete routine Nothing")
        settle { bubble.retryCue == RoutineWords.notStarted }
        pause(0.05)
        precondition(agentWork == nil && bubble.retryCue == RoutineWords.notStarted && capture.open && capture.opened == 1,
                     "a request with no window says a line")
        // The permission to act is lost while the store is read, as when another page or a password field comes up:
        // the line is said and Drive listens, also when its capture had ended by then.
        for said in ["run routine Tidy","delete the word routine","forget routine Tidy"] {
            for closed in [false,true] {
                stage(found:said.hasPrefix("forget") ? "Tidy" : nil)
                hold = true
                request(said)
                settle { capture.open }
                island.page = .inspector
                if closed { capture.open = false }
                hold = false
                settle { bubble.retryCue == RoutineWords.notStarted }
                settle { capture.open }
                precondition(bubble.retryCue == RoutineWords.notStarted,"a request that lost its permission says a line: " + said)
                precondition(model.continuous && capture.open && capture.opened == (closed ? 2 : 1) && agentWork == nil
                             && island.request == nil && ran.isEmpty,"Drive listens again after a lost permission: " + said)
                island.page = .compact
            }
        }
        // A saved routine with that name still gets its card, and nothing starts. Drive's capture closes behind the
        // card and opens once after it, with Drive still on.
        var removed:[String] = []
        RoutineFlow.removeForCheck = { name in removed.append(name); return true }
        func card(quick:Bool = false) {
            stage(found:"Tidy",quick:quick)
            request("delete routine tidy")
            settle { island.request != nil }
            pause(0.05)
            precondition(agentWork == nil && island.request?.title == RoutineWords.cardTitle("Tidy") && model.continuous,"a saved routine shows its card")
            precondition(!capture.open && capture.opened <= 1,"Drive's own capture is closed behind the card")
        }
        for quick in [false,true] {
            card(quick:quick)
            let before = capture.opened
            dismissDriveRequest()
            settle { capture.open }
            pause(0.05)
            precondition(model.continuous && capture.opened == before + 1 && ran.isEmpty && removed.isEmpty,"Drive listens again after the card")
        }
        // The card's own capture answers by voice, as the open and clear cards do. With VoiceOver on, no card listens.
        if !NSWorkspace.shared.isVoiceOverEnabled {
            card()
            precondition(capture.approval != nil && island.request?.spokenApproval == true,"the card listens")
            capture.approval?.execute("Proxa cancel")
            settle { capture.open }
            precondition(island.request == nil && model.continuous && capture.opened == 2 && removed.isEmpty,"“Proxa cancel” keeps the routine and Drive")
            card()
            precondition(capture.approval?.spokenStop != nil,"the card hears a Stop")
            capture.approval?.spokenStop?()
            pause(0.1)
            precondition(island.request == nil && !model.continuous && !capture.open && removed.isEmpty,"a spoken Stop ends the card and Drive")
            for near in ["forget","Proxa forget","Confirm forget now","Proxa confirm","Proxa confirm clear","Proxa confirm forget it"] {
                card()
                let first = capture.approval
                first?.execute(near)
                precondition(removed.isEmpty && island.request != nil,"only the exact phrase confirms: " + near)
                settle { capture.approval !== first }
                precondition(capture.approval !== first && island.request != nil && removed.isEmpty,"the card listens again: " + near)
            }
            card()
            capture.approval?.execute("Proxa, confirm forget.")
            settle { capture.open }
            precondition(removed == ["Tidy"] && island.request == nil && model.continuous && capture.opened == 2,
                         "the exact phrase forgets that routine, and Drive listens again")
        }
        // A re-arm that still meets an open capture ends Drive, closes the microphone and stops the work.
        stage()
        capture.open = true
        agentWork = Task { @MainActor in await AgentStart.runForCheck?("held") }
        settle { !ran.isEmpty }
        listenAgain()
        settle { stopped == 1 }
        precondition(!model.continuous && !capture.open && stopped == 1,"no capture is left open once Drive has ended")
    }

    /// After the person pressed Forget on the card, or said "Proxa, confirm forget" to it. The removal is an `always` job on the memory queue, like
    /// every other removal the person asked for, so a Stop does not drop it. The result is said afterwards.
    func forgetRoutineConfirmed(_ name:String) {
        guard !model.meetingLive else {
            report(RoutineWords.meetingOn)
            finish(RoutineWords.meetingOn,outcome:.failed)
            return
        }
        if let remove = RoutineFlow.removeForCheck {
            let line = remove(name) ? RoutineWords.forgotten(name) : RoutineWords.notForgotten
            report(line)
            finish(line,outcome:.verified)
            return
        }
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
