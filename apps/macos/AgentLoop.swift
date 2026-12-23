import AppKit
import Carbon

/// Off by default. When on, a wake-addressed Drive request that matches no
/// fixed command becomes a goal for the guarded plan loop.
@MainActor final class AgentLoop {
    static let flag = "proxa.agent.loop"
    static var enabled: Bool { ExperimentalFlags.effective(flag) }

    var router = PlannerRouter()
    /// The optional cloud planner. Nil is never consulted. It is only offered through `router.resolve(cloud:context:)`.
    var cloud: ClaudePlanner? = ClaudePlanner.app
    /// The last question asked, for 30 seconds, so a spoken answer can follow.
    var followUp = AgentFollowUp()
    /// The last offer to save a finished task as a routine (`proxa.routines`), for 30 seconds.
    var saveOffer = RoutineSaveHold()

    /// One step per turn: perceive, plan, then the existing executor gates,
    /// reviews, acts and verifies. Nothing here can authorise a step.
    /// `joined` is set when the utterance answers a question taken from `held`.
    /// The answer applies only if the screen is still on the same web host.
    /// `shown` is set only by a meeting follow-up (`proxa.meeting.followup`). It is reviewed meeting text framed
    /// as data. It goes to the local planner as the goal wording and nowhere else: grounding uses `goal`, the
    /// cloud planner is never consulted, no routine is offered and no question is remembered for it.
    func run(goal: String, shown: String? = nil, joined: AgentFollowUp.Joined? = nil, held: AgentFollowUp.Pending? = nil,
             origin: AppIdentity, binding: ScreenBinding, onset: GuideOnset, app: App,
             valid: @escaping @MainActor () -> Bool) async {
        // Read once per loop. Off: the context is never replaced and no transit
        // is ever set, so every check below is the original one.
        let continues = AgentContinuity.enabled
        let records = RoutineFlow.enabled && shown == nil
        let context = AgentLoopContext(origin: origin, binding: binding, onset: onset)
        let live: @MainActor () -> Bool = {
            let origin = context.origin, binding = context.binding, onset = context.onset
            return valid() && app.agentLoopAllowed && Self.enabled && !Task.isCancelled && !IsSecureEventInputEnabled() &&
                !DirectControl.isProtected(origin.bundle) && MacWorkspace().active == origin &&
                binding.isCurrent(for: origin.pid) && onset.current(origin)
        }
        // The original authorisation, without the front checks, for the transit allowance only.
        let allowed: @MainActor () -> Bool = { valid() && app.agentLoopAllowed && Self.enabled && !Task.isCancelled }
        let authorised: @MainActor () -> Bool = continues ?
            { AgentContinuity.authorised(context, original: live(), valid: allowed) } : live
        // "Use Claude for this" only lets the cloud be considered. It never approves anything: each request
        // still waits for a click on its own preview card.
        // Only when the cloud switch is effectively on and Never is off; otherwise the goal is left exactly as spoken.
        let considering = shown != nil ? false : cloud.map { CloudGate.mayConsiderCloud(switchOn: $0.switches.on, never: $0.switches.never) } ?? false
        let asked = considering ? CloudGate.explicitRequest(in: goal) : (goal: goal, explicit: false)
        let cloudContext = CloudContext(explicit: asked.explicit, purpose: .agentPlan, live: {
            // A private window never yields a snapshot (SnapshotReader refuses it), so none can reach the cloud.
            // Chrome cannot confirm a window is ordinary, so the privacy state is unknown and no page text can go.
            CloudLive(meetingLive: app.model.meetingLive, protectedApp: DirectControl.isProtected(context.origin.bundle),
                      privateWindow: false, privacy: .unknown, authorised: live(), originFront: MacWorkspace().active == context.origin)
        })
        guard live(), let planner = await router.resolve(cloud: shown == nil ? cloud : nil, context: cloudContext), live() else {
            if valid() {
                let line = await app.explainNoPlanner()
                if valid() { app.bubble.showRetryCue(line, duration: .seconds(6)) }
            }
            return
        }
        var goal = asked.goal
        var answer: String?
        var host: String?
        if let joined, let held {
            let first = await SnapshotReader.read(origin, binding: binding, onset: onset)
            guard live() else { return }
            host = first?.host
            if held.hostMatches(host) { goal = joined.goal; answer = joined.answer }
        }
        var capture = RoutineCapture()
        var cloudStop: CloudStop?
        let effects = AgentLoopEffects(
            live: live,
            read: { op in
                let origin = context.origin, binding = context.binding, onset = context.onset
                if let op { return await SnapshotReader.forAction(op, origin: origin, binding: binding, onset: onset) }
                let screen = await SnapshotReader.read(origin, binding: binding, onset: onset)
                host = screen?.host
                return screen
            },
            model: { prompt, deadline in
                do { return try await planner.next(prompt: prompt, deadline: deadline) }
                catch let stop as CloudStop { cloudStop = stop; throw stop }
            },
            perform: { step, screen, source in
                // Only this loop's own front-changing step may set a transit target.
                let target = continues && step.changesFront ? await AgentContinuity.target(step, context: context) : nil
                let origin = context.origin, binding = context.binding, onset = context.onset
                context.begin(target)
                let result = await app.agentExecutor.perform(step, screen: screen, origin: origin, binding: binding,
                                                             onset: onset, app: app, authorised: authorised, source: source)
                if case .verified = result { context.end(verified: true, arrived: app.agentExecutor.arrived) }
                else { context.end(verified: false, arrived: nil) }
                if records, case .verified = result { capture.record(step, in: screen) }
                switch result {
                case .verified(let detail): return .verified(detail)
                case .refused:
                    if let why = app.agentExecutor.refusal { app.bubble.showRetryCue(why, duration: .seconds(4)) }
                    return .refused
                case .uncertain: return .uncertain
                case .cancelled: return .cancelled
                case .timedOut, .declined:
                    // Nobody answered the card, or Cancel was pressed. Said once, plainly, never as "Stopped", and the
                    // run ends as a cancel does.
                    app.bubble.showRetryCue(result.message, duration: .seconds(4))
                    return .cancelled
                case .unverified(let note): return .unverified(note)
                }
            },
            tell: { line in app.bubble.showRetryCue(line, duration: .seconds(4)) },
            pack: { AppPacks.current.pack(bundle: $0.bundle, host: $0.host) },
            rebind: { _ in continues ? await AgentContinuity.rebind(context, valid: allowed) : false },
            // Stop, task cancellation or the original authorisation failing. Any rebuilt live check must keep both.
            cancelled: { !valid() || Task.isCancelled })
        let result = await AgentPlanLoop.run(goal: goal, answer: answer, shown: shown, effects: effects)
        // A context menu a right click opened is closed when the loop ends, whatever ended it.
        app.agentExecutor.loopEnded()
        // A cloud planner that ended without an answer says so plainly, so the task never ends silently.
        if let cloudStop, result.reason == .refused || result.reason == .cancelled, valid() { app.bubble.showRetryCue(cloudStop.message, duration: .seconds(4)) }
        // Bound to the context current when the loop ended, which is where any question was asked.
        let ended = AgentFollowUp.Binding(bundle: context.origin.bundle, pid: context.origin.pid,
                                          window: context.binding.window.id, mode: app.model.mode.rawValue)
        // Only a question that was shown, in a loop still wanted, is remembered.
        if result.reason == .done, let question = result.question, valid(), shown == nil {
            followUp.ask(goal: answer.map { goal + " " + $0 } ?? goal, question: question, binding: ended, host: host)
        }
        if records, result.reason == .done, result.question == nil, valid(), live() {
            RoutineFlow.offer(capture, binding: ended, loop: self, app: app)
        }
    }
}

/// The app, window and focus a spoken request was made over, taken while its speech evidence still stands. A
/// re-armed microphone clears that evidence, so a flow that reads a store before it starts the plan loop takes
/// this first and hands it over (`replayRoutine` does the same with its own copies).
@MainActor struct AgentStart {
    let origin: AppIdentity
    let binding: ScreenBinding
    let onset: GuideOnset
    /// The same window is still in front with the same focus.
    let current: @MainActor () -> Bool

    /// Set only by the smoke check: stands in for a real window. It still needs the speech evidence to stand.
    static var forCheck: AgentStart?
    /// Set only by the smoke check: runs in place of the plan loop once Drive listens, so no model is asked.
    static var runForCheck: (@MainActor (String) async -> Void)?
}

@MainActor extension App {
    /// What the current request was spoken over, or nil once the microphone was re-armed.
    var agentStart: AgentStart? {
        guard let origin = speechOrigin else { return nil }
        if let fake = AgentStart.forCheck { return fake }
        guard let binding = speechScreen, let onset = guideOnset, speechScreenMatches(origin) else { return nil }
        return AgentStart(origin: origin, binding: binding, onset: onset) {
            binding.isCurrent(for: origin.pid) && onset.current(origin)
        }
    }

    /// Called only from the final Drive fallback with wake-addressed speech.
    /// The sibling Drive flows' conditions, restated so a later change to
    /// one of them cannot quietly widen the loop.
    var agentLoopAllowed: Bool {
        pairAllowed && model.continuous && model.mode == .selfDrive && !model.meetingLive && !model.checking &&
            !model.practice && !model.guided && !model.recovered && !island.reading && model.input.isEmpty
    }

    /// `held` is the question taken at the start of this utterance. It is used
    /// here or not at all. `captured` is a start taken earlier in the same request, before a store lookup;
    /// the window and focus are checked again here and all through the loop.
    func startAgentLoop(_ goal: String, raw: String, held: AgentFollowUp.Pending? = nil, shown: String? = nil,
                        captured: AgentStart? = nil) -> Bool {
        guard AgentLoop.enabled, AgentPlan.startsGoal(raw), agentLoopAllowed, let start = captured ?? agentStart,
              captured == nil || start.current(), appWorkspace.active == start.origin, pairAllowed,
              !DirectControl.isProtected(start.origin.bundle), !IsSecureEventInputEnabled() else { return false }
        let origin = start.origin, binding = start.binding, onset = start.onset
        // A spoken answer to the last question joins that goal, if it is still the same app,
        // process, window and mode. Anything else is a fresh goal.
        let asked = AgentFollowUp.Binding(bundle: origin.bundle, pid: origin.pid, window: binding.window.id,
                                          mode: model.mode.rawValue)
        let joined = held?.answer(goal, binding: asked, at: .now)
        WindowPrivacyMemo.prime(origin)
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        if captured == nil { waitForDrive() } else { waitForDriveAfterLookup() }
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.agentLoopAllowed && self.driveCaptureLive
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard valid() else {
                if !Task.isCancelled { self.refuseAfterLookup() }
                return
            }
            if let run = AgentStart.runForCheck { await run(goal); return }
            await self.agentLoop.run(goal: goal, shown: shown, joined: joined, held: held, origin: origin, binding: binding, onset: onset, app: self, valid: valid)
        }
        return true
    }
}
