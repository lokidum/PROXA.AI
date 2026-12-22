import AppKit
import Carbon

/// Guide mode: the plan loop's perception and planner, but it points instead of pressing.
/// Off by default (proxa.guide.loop). Nothing here presses, types, sends a key, opens or
/// chooses a menu item for the learner. The one executor call is the hand off for a spoken
/// "do it for me", which goes through the normal agent executor with its normal checks.
///
/// The lesson has its own task handle. Speech onset and captions cancel the agent loop's task,
/// never this one. Stop, sleep, mode off, an app change and every guard still end it at once.
@MainActor final class GuideLoop {
    static let flag = "proxa.guide.loop"
    static var enabled: Bool { ExperimentalFlags.effective(flag) }

    private struct Context {
        let origin: AppIdentity
        let binding: ScreenBinding
        let onset: GuideOnset
    }

    var router = PlannerRouter()
    private let overlay = TeachingOverlay()
    private let research = GuideResearch()
    private var work: Task<Void, Never>?
    private var lessonID: UUID?
    private var session: GuideSession?
    private var context: Context?
    private var command: GuideCommand?
    private var hint = GuideHint()
    private var cueScreen: ScreenSnapshot?
    private var references: [GuideReference] = []
    private var referenceKey = ""
    private var paused = false
    private var parked: GuideRoute.Parked?

    var active: Bool { lessonID != nil && session?.active == true }

    static let starters = GuideGoal.starters

    /// The goal in a spoken request, or nil when the phrase is not a guide request.
    static func goal(from addressed: String) -> String? { GuideGoal.goal(from: addressed) }

    /// End the lesson now and forget any parked one. Stop, sleep and leaving Drive come here.
    /// True while a guided lesson runs, waits or is parked. Read by plain Escape (apps/macos/EscapeState.swift).
    var busy: Bool { work != nil || lessonID != nil || parked != nil }

    /// A lesson running or waiting. Voice setup waits for it.
    var lessonRunning: Bool { work != nil || lessonID != nil }

    /// A lesson parked within the window it can still be picked up in. A parked lesson is kept until Stop clears
    /// it, so `busy` stays true while Proxa is idle; Voice setup waits only while this is true.
    var parkedRecently: Bool {
        guard let parked else { return false }
        return ContinuousClock.now - parked.at < GuideRoute.Parked.window
    }

    func cancel() {
        work?.cancel()
        work = nil
        lessonID = nil
        parked = nil
        overlay.hide()
    }

    /// Spoken controls. True means the guide took the words and Drive should listen again.
    func handle(_ raw: String, app: App) -> Bool {
        let parkedNow = parked.flatMap { $0.claim(bundle: app.speechOrigin?.bundle ?? "", window: app.speechScreen?.window.id ?? 0) } != nil
        switch GuideRoute.decide(raw, requireWake: app.model.requireWake, active: active, parked: parkedNow) {
        case .pass: return false
        case .end:
            cancel()
            return false
        case .command(let spoken):
            command = spoken
            if hint.noteInput(at: .now) { overlay.hide() }
            return true
        case .resume:
            guard GuideLoop.enabled, app.agentLoopAllowed, let origin = app.speechOrigin, let binding = app.speechScreen,
                  let onset = app.guideOnset, app.speechScreenMatches(origin), app.appWorkspace.active == origin,
                  let kept = parked?.claim(bundle: origin.bundle, window: binding.window.id) else { return false }
            parked = nil
            begin(goal: kept.goal, resuming: kept, origin: origin, binding: binding, onset: onset, app: app)
            return true
        }
    }

    private func tell(_ text: String, app: App, seconds: Int = 8) {
        app.bubble.showRetryCue(text, duration: .seconds(seconds))
    }

    /// Starts a lesson on its own task. Replaces any lesson already running.
    func begin(goal: String, resuming: GuideSession? = nil, origin: AppIdentity, binding: ScreenBinding, onset: GuideOnset, app: App) {
        work?.cancel()
        let id = UUID()
        lessonID = id
        work = Task { @MainActor [weak self, weak app] in
            guard let self, let app else { return }
            let valid: @MainActor () -> Bool = { [weak app] in
                guard let app else { return false }
                return !Task.isCancelled && app.guideLoopAllowed
            }
            for _ in 0..<20 {
                if app.voice.recording && app.voice.inputRunning { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            await self.run(id: id, goal: goal, resuming: resuming, origin: origin, binding: binding, onset: onset, app: app, valid: valid)
        }
    }

    private func run(id: UUID, goal: String, resuming: GuideSession?, origin: AppIdentity, binding: ScreenBinding,
                     onset: GuideOnset, app: App, valid: @escaping @MainActor () -> Bool) async {
        context = Context(origin: origin, binding: binding, onset: onset)
        // Everything below belongs to this lesson only. A later lesson is never cleared by this one's exit.
        references = []
        referenceKey = ""
        let live: @MainActor () -> Bool = { [unowned self] in
            self.lessonID == id && valid() && GuideLoop.enabled && !IsSecureEventInputEnabled() &&
                !DirectControl.isProtected(self.context?.origin.bundle ?? origin.bundle)
        }
        defer {
            if lessonID == id {
                overlay.hide()
                if let kept = session, kept.status == .gaveUp || paused, let ctx = context {
                    parked = GuideRoute.Parked(kept, bundle: ctx.origin.bundle, window: ctx.binding.window.id)
                }
                session = nil
                context = nil
                command = nil
                cueScreen = nil
                lessonID = nil
            }
        }
        guard live(), let planner = await router.resolve(), live() else {
            if valid() {
                let line = await app.explainNoPlanner()
                if valid() { app.bubble.showRetryCue(line, duration: .seconds(6)) }
            }
            return
        }
        session = resuming ?? GuideSession(goal: goal)
        if resuming != nil { _ = session?.command(.resume) }
        hint = GuideHint()
        paused = false
        command = nil
        var pausedAt = ContinuousClock.now
        tell(resuming == nil ? "Guide on. I will point and you do each step. Say stop at any time" : "Carrying on", app: app, seconds: 5)
        var promptedAt = ContinuousClock.now
        var lastElements: [ScreenSnapshot.Element]?
        while live(), session?.active == true {
            if let spoken = command {
                command = nil
                switch session?.command(spoken) ?? .nothing {
                case .nothing: break
                case .speak(let line): tell(line, app: app)
                case .point(let cue): if let screen = cueScreen { show(cue, on: screen, app: app) }
                case .recheck: promptedAt = .now - .seconds(60)
                case .replan: paused = false; overlay.hide(); lastElements = nil
                case .stopped: return
                case .handOff(let act):
                    let done = await handOff(act, goal: goal, app: app, live: live)
                    session?.handOffDone()
                    if done { tell("Done on my side. Checking the screen", app: app, seconds: 3); promptedAt = .now - .seconds(8) }
                    else { tell("I can’t do that one for you yet. You can do it by hand", app: app) }
                    lastElements = nil
                }
                continue
            }
            switch session?.status {
            case .planning?:
                guard !paused else {
                    if ContinuousClock.now - pausedAt > GuideRoute.Parked.window { return }
                    try? await Task.sleep(for: .milliseconds(300))
                    continue
                }
                await plan(goal: goal, planner: planner, app: app, live: live)
                if paused { pausedAt = .now }
                lastElements = nil
                promptedAt = .now
            case .waiting?:
                try? await Task.sleep(for: .milliseconds(1200))
                guard live(), command == nil else { continue }
                // Read the window as it is now, so moving or resizing it is harmless and a new window can be judged.
                guard let ctx = refresh(app), let now = await SnapshotReader.read(ctx.origin, binding: ctx.binding, onset: ctx.onset),
                      live(), command == nil else {
                    if live(), command == nil { withdraw(app: app, line: "I can’t see the window any more, so I took my pointer away. Say Proxa next when you are ready"); pausedAt = .now }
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
                case .confirm:
                    promptedAt = .now
                    tell("Did that work? Say Proxa next to carry on", app: app)
                case .wentElsewhere:
                    overlay.hide()
                    if session?.active == true { tell("You went a different way, so I am looking again", app: app, seconds: 4) }
                case .gaveUp:
                    overlay.hide()
                    tell("I will stop here. Say Proxa resume to carry on", app: app)
                case .finished: break
                }
            case .handedOff?: try? await Task.sleep(for: .milliseconds(300))
            default: break
            }
        }
        if session?.status == .gaveUp { paused = true }
    }

    /// The front window of the front app, captured afresh. Nil when it cannot be read safely.
    private func refresh(_ app: App) -> Context? {
        guard let origin = MacWorkspace().active, origin.pid != getpid(), !DirectControl.isProtected(origin.bundle),
              let window = LearningScreen.frontWindowSnapshot(origin.pid),
              let binding = ScreenBinding(window: window, displays: ScreenBinding.currentDisplays(),
                                          pointer: app.pointerPoint, visible: app.model.pointerVisible),
              let onset = GuideOnset.capture(origin, deadline: .now.advanced(by: .milliseconds(16))) else { return nil }
        let fresh = Context(origin: origin, binding: binding, onset: onset)
        context = fresh
        return fresh
    }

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
        guard let ctx = refresh(app),
              let screen = await SnapshotReader.read(ctx.origin, binding: ctx.binding, onset: ctx.onset), live() else {
            if live() { withdraw(app: app, line: "I can’t read this window. Say Proxa next when you are ready") }
            return
        }
        let key = screen.bundle + "|" + (screen.host ?? "") + "|" + goal
        if referenceKey != key {
            references = await gather(goal: goal, screen: screen, ctx: ctx, live: live)
            referenceKey = key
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
            catch { if live() { tell("The local planner did not answer. Say Proxa next to try again", app: app) }; paused = true; return }
            guard live() else { return }
            switch AgentPlan.decide(reply, built: built, snapshot: screen, repairs: repairs) {
            case .accept(let step): proposal = step
            case .repair(let next): prompt = next; repairs += 1
            case .invalid:
                if session?.refuse() != nil { tell("I couldn’t work out the next step, so I stopped. Say Proxa resume to try again", app: app) }
                return
            }
        }
        guard let step = proposal else { return }
        var facts = GuideFacts()
        if step.op == .open || step.op == .switchTo, let name = step.text {
            // The existing resolver decides whether this is a real, installed or running app.
            let found = await Task.detached(priority: .userInitiated) { LaunchTarget.resolve(name) }.value
            if found != nil { facts.apps.insert(name.lowercased()) }
        }
        // The screen may have changed while the model thought. Never show a cue for a window that moved on.
        guard live(), current(ctx) else { return }
        switch GuidePlan.interpret(step, in: screen, goal: goal, facts: facts, pointerActs: AgentLoop.enabled) {
        case .finished(let text):
            session?.finish()
            tell(text, app: app)
        case .question(let text):
            session?.finish()
            tell(text, app: app)
        case .refused:
            if session?.refuse() != nil { tell("I couldn’t work out the next step, so I stopped. Say Proxa resume to try again", app: app) }
        case .cue(let found):
            let cue = found.with(source: GuideSources.attribute(found, to: references))
            session?.present(cue, on: screen)
            cueScreen = screen
            show(cue, on: screen, app: app)
        }
    }

    /// Pack recipe first, then offline manual excerpts for the front app. Never fetches a page.
    private func gather(goal: String, screen: ScreenSnapshot, ctx: Context, live: @MainActor () -> Bool) async -> [GuideReference] {
        let pack = AppPacks.current.pack(bundle: screen.bundle, host: screen.host)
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
        // The cue's own label is already safe to show. Never the raw label.
        _ = overlay.show(target: frame, label: cue.label.isEmpty ? "Here" : cue.label,
                         avoiding: [app.panel, app.rail].filter(\.isVisible).map(\.frame), duration: .seconds(20))
    }

    /// "Do it for me": the one action the cue teaches goes to the normal executor, with its normal checks,
    /// review cards and verification. Refused is the common answer, and then nothing happens.
    private func handOff(_ act: AgentStep, goal: String, app: App, live: @escaping @MainActor () -> Bool) async -> Bool {
        guard AgentLoop.enabled || !GuidePlan.pointerOps.contains(act.op),
              let ctx = refresh(app), current(ctx), let screen = cueScreen,
              AgentPlan.twin(act, goal: goal, snapshot: screen) == nil,
              let fresh = await SnapshotReader.forAction(act.op, origin: ctx.origin, binding: ctx.binding, onset: ctx.onset),
              live(), let bound = AgentPlan.rebind(act, from: screen, to: fresh) else { return false }
        overlay.hide()
        // Typing always shows its text in a review card first, so it is never treated as grounded.
        let grounded = act.op != .type && AgentPlan.grounded(bound, goal: goal, snapshot: fresh)
        let source = AgentStepSource.planner(grounded: grounded, until: .now + .seconds(60))
        let outcome = await app.agentExecutor.perform(bound, screen: fresh, origin: ctx.origin, binding: ctx.binding,
                                                      onset: ctx.onset, app: app, authorised: live, source: source)
        if case .verified = outcome { return true }
        // A card that timed out, was cancelled or was answered after the screen changed says so, once.
        if outcome == .timedOut || outcome == .declined { app.bubble.showRetryCue(outcome.message, duration: .seconds(4)) }
        if outcome == .refused, let why = ReRead.told(app.agentExecutor.refusal) { app.bubble.showRetryCue(why, duration: .seconds(4)) }
        return false
    }
}

@MainActor extension App {
    /// The agent loop's guards, without the "input is empty" check: a learner
    /// speaks commands while a lesson is running.
    var guideLoopAllowed: Bool {
        pairAllowed && model.continuous && model.mode == .selfDrive && !model.meetingLive && !model.checking &&
            !model.practice && !model.guided && !model.recovered && !island.reading && !island.paused
    }

    /// Called from the Drive fallback with wake-addressed speech. Off unless proxa.guide.loop is on.
    func startGuideLoop(_ addressed: String, raw: String) -> Bool {
        guard GuideLoop.enabled, AgentPlan.startsGoal(raw), let goal = GuideLoop.goal(from: addressed),
              agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled() else { return false }
        WindowPrivacyMemo.prime(origin)
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        waitForDrive()
        guideLoop.begin(goal: goal, origin: origin, binding: binding, onset: onset, app: self)
        return true
    }
}
