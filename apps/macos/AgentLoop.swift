import AppKit
import Carbon

/// Off by default. When on, a wake-addressed Drive request that matches no
/// fixed command becomes a goal for the guarded plan loop.
@MainActor final class AgentLoop {
    static let flag = "proxa.agent.loop"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: flag) }

    var router = PlannerRouter()
    /// The last question asked, for 30 seconds, so a spoken answer can follow.
    var followUp = AgentFollowUp()

    /// One step per turn: perceive, plan, then the existing executor gates,
    /// reviews, acts and verifies. Nothing here can authorise a step.
    func run(goal: String, origin: AppIdentity, binding: ScreenBinding, onset: GuideOnset, app: App,
             valid: @escaping @MainActor () -> Bool) async {
        let live: @MainActor () -> Bool = {
            valid() && app.agentLoopAllowed && Self.enabled && !Task.isCancelled && !IsSecureEventInputEnabled() &&
                !DirectControl.isProtected(origin.bundle) && MacWorkspace().active == origin &&
                binding.isCurrent(for: origin.pid) && onset.current(origin)
        }
        guard live(), let planner = await router.resolve(), live() else {
            if valid() { app.bubble.showRetryCue("No local planner is ready. Try a Drive command") }
            return
        }
        let effects = AgentLoopEffects(
            live: live,
            read: { op in
                if let op { return await SnapshotReader.forAction(op, origin: origin, binding: binding, onset: onset) }
                return await SnapshotReader.read(origin, binding: binding, onset: onset)
            },
            model: { prompt, deadline in try await planner.next(prompt: prompt, deadline: deadline) },
            perform: { step, screen, source in
                switch await app.agentExecutor.perform(step, screen: screen, origin: origin, binding: binding,
                                                       onset: onset, app: app, authorised: live, source: source) {
                case .verified(let detail): return .verified(detail)
                case .refused: return .refused
                case .uncertain: return .uncertain
                case .cancelled: return .cancelled
                }
            },
            tell: { line in app.bubble.showRetryCue(line, duration: .seconds(4)) },
            pack: { AppPacks.builtIn.pack(bundle: $0.bundle, host: $0.host) })
        let result = await AgentPlanLoop.run(goal: goal, effects: effects)
        // Only a question that was shown, in a loop still wanted, is remembered.
        if result.reason == .done, let question = result.question, valid() {
            followUp.ask(goal: goal, question: question, bundle: origin.bundle)
        }
    }
}

@MainActor extension App {
    /// Called only from the final Drive fallback with wake-addressed speech.
    /// The sibling Drive flows' conditions, restated so a later change to
    /// one of them cannot quietly widen the loop.
    var agentLoopAllowed: Bool {
        pairAllowed && model.continuous && model.mode == .selfDrive && !model.meetingLive && !model.checking &&
            !model.practice && !model.guided && !model.recovered && !island.reading && model.input.isEmpty
    }

    func startAgentLoop(_ goal: String, raw: String) -> Bool {
        guard AgentLoop.enabled, AgentPlan.startsGoal(raw), agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled() else { return false }
        // A spoken answer to the last question joins that goal. Anything else is a fresh goal.
        let goal = agentLoop.followUp.answer(goal, bundle: origin.bundle) ?? goal
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.agentLoopAllowed && self.voice.recording && self.voice.inputRunning
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard valid() else { return }
            await self.agentLoop.run(goal: goal, origin: origin, binding: binding, onset: onset, app: self, valid: valid)
        }
        return true
    }
}
