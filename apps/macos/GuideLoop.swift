import AppKit
import Carbon

/// Guide mode: the plan loop's perception and planner, but it points instead of pressing.
/// Off by default (proxa.guide.loop). Nothing here presses, types, sends a key, opens or
/// chooses a menu item. The one executor call is the hand off for a spoken "do it for me",
/// which goes through the normal agent executor with its normal checks and review cards.
@MainActor final class GuideLoop {
    static let flag = "proxa.guide.loop"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: flag) }

    private struct Context {
        let origin: AppIdentity
        let binding: ScreenBinding
        let onset: GuideOnset
    }

    var router = PlannerRouter()
    private let overlay = TeachingOverlay()
    private let research = GuideResearch()
    private var session: GuideSession?
    private var context: Context?
    private var queued: Context?
    private var command: GuideCommand?
    private var hint = GuideHint()
    private var cueScreen: ScreenSnapshot?
    private var references: [GuideReference] = []
    private var referenceBundle = ""
    private var paused = false

    var active: Bool { session?.active == true }

    static let starters = ["guide me to ", "guide me through ", "guide me ", "walk me through "]

    /// The goal in a spoken request, or nil when the phrase is not a guide request.
    static func goal(from addressed: String) -> String? {
        let key = Command.normal(addressed)
        guard let prefix = starters.first(where: key.hasPrefix) else { return nil }
        let rest = String(addressed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? nil : rest
    }

    /// Spoken controls while a lesson is running. Stop is left to the existing Stop path.
    func handle(_ raw: String, app: App) -> Bool {
        guard active, let parsed = GuideVoice.parse(raw), parsed != .stop else { return false }
        if let origin = app.speechOrigin, let binding = app.speechScreen, let onset = app.guideOnset,
           app.speechScreenMatches(origin), app.appWorkspace.active == origin, !DirectControl.isProtected(origin.bundle) {
            queued = Context(origin: origin, binding: binding, onset: onset)
        }
        command = parsed
        if hint.noteInput(at: .now) { overlay.hide() }
        return true
    }

    private func tell(_ text: String, app: App, seconds: Int = 8) {
        app.bubble.showRetryCue(text, duration: .seconds(seconds))
    }

    func run(goal: String, origin: AppIdentity, binding: ScreenBinding, onset: GuideOnset, app: App,
             valid: @escaping @MainActor () -> Bool) async {
        context = Context(origin: origin, binding: binding, onset: onset)
        let live: @MainActor () -> Bool = { [unowned self] in
            valid() && app.guideLoopAllowed && Self.enabled && !Task.isCancelled && !IsSecureEventInputEnabled() &&
                !DirectControl.isProtected(self.context?.origin.bundle ?? origin.bundle)
        }
        guard live(), let planner = await router.resolve(), live() else {
            if valid() { app.bubble.showRetryCue("No local planner is ready. Try a Drive command") }
            return
        }
        session = GuideSession(goal: goal)
        hint = GuideHint()
        paused = false
        command = nil
        defer {
            overlay.hide()
            session = nil
            context = nil
            queued = nil
            command = nil
            cueScreen = nil
        }
        tell("Guide on. I will point and you do each step. Say stop at any time", app: app, seconds: 5)
        var promptedAt = ContinuousClock.now
        var lastElements: [ScreenSnapshot.Element]?
        while live(), session?.active == true {
            if let spoken = command {
                command = nil
                if let queued, spoken != .stop { context = queued; self.queued = nil }
                switch session?.command(spoken) ?? .nothing {
                case .nothing: break
                case .speak(let line): tell(line, app: app)
                case .point(let cue): if let screen = cueScreen { show(cue, on: screen, app: app) }
                case .recheck: promptedAt = .now - .seconds(60)
                case .replan: paused = false; overlay.hide(); lastElements = nil
                case .stopped: return
                case .handOff(let step):
                    let verified = await handOff(step, goal: goal, app: app, live: live)
                    session?.handOffDone(verified: verified)
                    if verified { overlay.hide(); lastElements = nil } else { tell("I couldn’t do that one. You can still do it by hand", app: app) }
                }
                continue
            }
            switch session?.status {
            case .planning?:
                guard !paused else { try? await Task.sleep(for: .milliseconds(300)); continue }
                await plan(goal: goal, planner: planner, app: app, live: live)
                lastElements = nil
                promptedAt = .now
            case .waiting?:
                try? await Task.sleep(for: .milliseconds(1200))
                guard live(), command == nil else { continue }
                guard let ctx = context, current(ctx), let now = await SnapshotReader.read(ctx.origin, binding: ctx.binding, onset: ctx.onset),
                      live(), command == nil else {
                    if live(), command == nil { withdraw(app: app, line: "The window changed, so I took my pointer away. Say next when you are ready") }
                    continue
                }
                if let lastElements, lastElements != now.elements, hint.noteInput(at: .now) { overlay.hide() }
                lastElements = now.elements
                let due = ContinuousClock.now - promptedAt >= .seconds(12)
                let outcome = session?.observe(now, prompt: due) ?? .gaveUp
                switch outcome {
                case .advanced:
                    overlay.hide()
                    tell("Good. Looking at the next step", app: app, seconds: 3)
                case .unchanged:
                    if due, let cue = session?.current {
                        promptedAt = .now
                        tell("I don’t see a change yet. " + cue.simple, app: app)
                        show(cue, on: cueScreen ?? now, app: app, announce: false)
                    } else if let cue = session?.current, hint.due(now: .now, enabled: GuideHint.enabled(), lessonActive: true) {
                        show(cue, on: cueScreen ?? now, app: app, announce: false)
                    }
                case .wentElsewhere:
                    overlay.hide()
                    tell("You went a different way, so I am looking again", app: app, seconds: 4)
                case .gaveUp:
                    overlay.hide()
                    tell("I will stop here. Say resume to carry on", app: app)
                case .finished: break
                }
            case .handedOff?: try? await Task.sleep(for: .milliseconds(300))
            default: break
            }
        }
    }

    /// Same app, same window, still the front window the cue was read from.
    private func current(_ ctx: Context) -> Bool {
        MacWorkspace().active == ctx.origin && ctx.binding.isCurrent(for: ctx.origin.pid) && ctx.onset.current(ctx.origin)
    }

    private func withdraw(app: App, line: String) {
        session?.withdraw()
        overlay.hide()
        paused = true
        tell(line, app: app)
    }

    private func plan(goal: String, planner: any PlannerModel, app: App, live: @MainActor () -> Bool) async {
        guard let ctx = context, current(ctx),
              let screen = await SnapshotReader.read(ctx.origin, binding: ctx.binding, onset: ctx.onset), live() else {
            if live() { withdraw(app: app, line: "I can’t read this window. Say next when you are ready") }
            return
        }
        if referenceBundle != screen.bundle + (screen.host ?? "") {
            references = await gather(goal: goal, screen: screen, ctx: ctx, live: live)
            referenceBundle = screen.bundle + (screen.host ?? "")
        }
        guard live(), let built = GuidePrompt.build(goal: goal, snapshot: screen, taken: session?.taken ?? [], references: references) else {
            session?.stop()
            return
        }
        var prompt = built.text
        var repairs = 0
        var proposal: AgentStep?
        while proposal == nil {
            let reply: String
            do { reply = try await planner.next(prompt: prompt, deadline: AgentPlanLoop.modelDeadline) }
            catch { if live() { tell("The local planner did not answer. Say next to try again", app: app) }; paused = true; return }
            guard live() else { return }
            switch AgentPlan.decide(reply, built: built, snapshot: screen, repairs: repairs) {
            case .accept(let step): proposal = step
            case .repair(let next): prompt = next; repairs += 1
            case .invalid:
                if session?.refuse() != nil { tell("I couldn’t work out the next step, so I stopped", app: app) }
                return
            }
        }
        guard let step = proposal else { return }
        switch GuidePlan.interpret(step, in: screen) {
        case .finished(let text):
            session?.finish()
            tell(text, app: app)
        case .question(let text):
            session?.finish()
            tell(text, app: app)
        case .refused:
            if session?.refuse() != nil { tell("I couldn’t work out the next step, so I stopped", app: app) }
        case .cue(let found):
            let cue = found.with(source: GuideSources.attribute(found, to: references))
            session?.present(cue, on: screen)
            cueScreen = screen
            show(cue, on: screen, app: app)
        }
    }

    /// Pack recipe first, then offline manual excerpts for the front app. Never fetches a page.
    private func gather(goal: String, screen: ScreenSnapshot, ctx: Context, live: @MainActor () -> Bool) async -> [GuideReference] {
        let pack = AppPacks.builtIn.pack(bundle: screen.bundle, host: screen.host)
        var manual = [(title: String, text: String)]()
        if let url = LearningScreen.resourceApp(ctx.origin.pid),
           let found = await research.evidence(question: goal, appURL: url, appName: screen.app, publisher: nil,
                                               authorised: { live() }, current: { live() }),
           found.issue == nil {
            manual = zip(found.sources, found.passages).map { (title: $0.0, text: $0.1.text) }
        }
        return GuideSources.gather(goal: goal, pack: pack, manual: manual)
    }

    private func show(_ cue: GuideCue, on screen: ScreenSnapshot, app: App, announce: Bool = true) {
        overlay.hide()
        if announce {
            tell(cue.instruction + (cue.source.verified ? "" : " (Unverified)"), app: app, seconds: 12)
        }
        guard cue.kind == .point, let id = cue.target, let item = screen.element(id), let ctx = context, current(ctx),
              let top = ctx.binding.displays.first?.frame.maxY else { return }
        let tip = CGPoint(x: item.frame.midX, y: top - item.frame.midY)
        app.pointer.show(at: tip, animated: true)
        app.pointerPoint = tip
        app.model.pointerVisible = true
        let frame = CGRect(x: item.frame.minX, y: top - item.frame.maxY, width: item.frame.width, height: item.frame.height)
        _ = overlay.show(target: frame, label: item.label.isEmpty ? "Here" : item.label,
                         avoiding: [app.panel, app.rail].filter(\.isVisible).map(\.frame), duration: .seconds(20))
    }

    /// "Do it for me": one step to the normal executor, with its own gating, review and verification.
    private func handOff(_ step: AgentStep, goal: String, app: App, live: @escaping @MainActor () -> Bool) async -> Bool {
        guard let ctx = context, current(ctx), let screen = cueScreen,
              let fresh = await SnapshotReader.forAction(step.op, origin: ctx.origin, binding: ctx.binding, onset: ctx.onset),
              live(), let bound = AgentPlan.rebind(step, from: screen, to: fresh) else { return false }
        overlay.hide()
        let source = AgentStepSource.planner(grounded: AgentPlan.grounded(bound, goal: goal, snapshot: fresh),
                                             until: .now + .seconds(60))
        let outcome = await app.agentExecutor.perform(bound, screen: fresh, origin: ctx.origin, binding: ctx.binding,
                                                      onset: ctx.onset, app: app, authorised: live, source: source)
        if case .verified = outcome { return true }
        return false
    }
}

@MainActor extension App {
    /// The agent loop's guards, without the "input is empty" check: a learner
    /// speaks commands while a lesson is running.
    var guideLoopAllowed: Bool {
        pairAllowed && model.continuous && model.mode == .selfDrive && !model.meetingLive && !model.checking &&
            !model.practice && !model.guided && !model.recovered && !island.reading
    }

    /// Called from the Drive fallback with wake-addressed speech. Off unless proxa.guide.loop is on.
    func startGuideLoop(_ addressed: String, raw: String) -> Bool {
        guard GuideLoop.enabled, AgentPlan.startsGoal(raw), let goal = GuideLoop.goal(from: addressed),
              agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled() else { return false }
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        waitForDrive()
        agentWork?.cancel()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.guideLoopAllowed && self.voice.recording && self.voice.inputRunning
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard valid() else { return }
            await self.guideLoop.run(goal: goal, origin: origin, binding: binding, onset: onset, app: self, valid: valid)
        }
        return true
    }
}
