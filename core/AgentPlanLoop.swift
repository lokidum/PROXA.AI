import Foundation

/// Mirrors the executor's outcome so the loop logic stays testable without AppKit.
enum AgentOutcome: Equatable, Sendable {
    case verified(String), refused, uncertain, cancelled
    /// Dispatched, but no effect was observed in the bounded wait. Only a wide
    /// step (`proxa.agent.act.wide`) can end this way. The text is fixed local
    /// wording, never model output, and is told to the person as it is.
    case unverified(String)
}

/// Who proposed a step. A person's own command keeps the existing rules.
/// A planned step carries its grounding and the loop's hard end time.
/// A saved routine's step is never grounded and is always reviewed; only a
/// `RoutineReplay` at that step can make its ticket.
enum AgentStepSource: Equatable, Sendable {
    case person
    /// A fixed command phrase the person said (core/DefaultCommand.swift). Never a model, a screen or a saved routine.
    case spoken
    /// A press the person asked for by the number on a badge (core/NumberOverlay.swift). Only a press, and only
    /// the control that number named. `clean` is a plain spoken "click N"; anything else is always reviewed.
    case numbered(Int, clean: Bool)
    case planner(grounded: Bool, until: ContinuousClock.Instant)
    case routine(RoutineReplay.Ticket)
    /// A step of a typed recipe from an app's notes (core/PackRecipe.swift). Never grounded, always reviewed, and
    /// ended at `until` like a planned step.
    /// `web` is the bundled pack that owns the Chrome page this step may press on (core/PackWeb.swift), set only by
    /// the recipe flow from `PackWeb.trustedPack`. Nil for a native window, where a web control is never pressed.
    /// `dialog` is true only for a step whose bundled notes expect the control inside the page's one dialog
    /// (core/PackWebDialog.swift), set by the recipe flow after `PackWebDialog.mayRead`. The executor's fresh read
    /// for that step then reads the dialog alone.
    /// `bundled` is true only when the recipe is exactly one in a bundled, trusted pack (`PackRecipeRun.bundled`).
    /// Otherwise it came from the person's own or a downloaded notes file, and the card says so.
    case recipe(until: ContinuousClock.Instant, web: AppPack? = nil, dialog: Bool = false, bundled: Bool = false)
}

/// Everything the loop touches is injected. The perform closure is the only
/// path to an effect, and it owns risk assessment, review and verification.
struct AgentLoopEffects {
    /// Authorised, not cancelled and still the same Drive turn.
    var live: @MainActor () -> Bool
    var now: @MainActor () -> ContinuousClock.Instant = { .now }
    /// Nil asks for a planning inventory. An operation asks for the snapshot
    /// the executor expects for that operation.
    var read: @MainActor (AgentStep.Op?) async -> ScreenSnapshot?
    var model: @MainActor (String, Duration) async throws -> String
    var perform: @MainActor (AgentStep, ScreenSnapshot, AgentStepSource) async -> AgentOutcome
    var tell: @MainActor (String) -> Void
    /// Reference notes for the app on screen. Data for the prompt only.
    var pack: @MainActor (ScreenSnapshot) -> AppPack? = { _ in nil }
    /// Called only after the executor verified an open, switchTo, nextWindow,
    /// chooseWindow or desktop step that this loop performed, so `live` may
    /// now be false against the old binding. The caller must check the new
    /// front app and window itself (allowed, not protected, stable, the one
    /// the step aimed for), bind `live`, `read` and `perform` to it, and
    /// return true. Returning false, or a `live` that is still false, ends the
    /// loop. The default never rebinds, so the loop ends as it always did.
    var rebind: @MainActor (AgentStep) async -> Bool = { _ in false }
    /// True once Stop, task cancellation or the original authorisation (the
    /// caller's `valid()`) has failed. Unlike `live` it is not about which app
    /// is in front, so a verified front change never makes it true. The loop
    /// latches it: once seen, it stays true whatever the closure says later,
    /// and a rebind cannot reset it. A caller that rebuilds `live` for the new
    /// front must keep the original `valid()` and `Task.isCancelled` in it.
    var cancelled: @MainActor () -> Bool = { false }
}

struct AgentLoopResult: Equatable, Sendable {
    let reason: AgentStopReason
    /// The model's done summary or ask question, shown once and never logged.
    let message: String
    let steps: Int
    /// Set when the loop ended by asking the person. Model text, shown once.
    var question: String? = nil
}

enum AgentPlanLoop {
    static let modelDeadline: Duration = .seconds(12)

    /// `answer` is the person's spoken answer to the question that ended the
    /// last loop. It is a separate field so that only the goal and the answer,
    /// never the marker words, count as what the person said.
    /// `shown`, when set, is what the planner is shown as the goal in place of `goal`. It can carry reviewed
    /// meeting items framed as data. Grounding and twin choice still use only `goal` and `answer`, so a word
    /// that appears only in `shown` is ungrounded and any typing of it needs a review card.
    @MainActor static func run(goal: String, answer: String? = nil, shown: String? = nil,
                               effects e: AgentLoopEffects) async -> AgentLoopResult {
        let spokenGoal = answer.map { goal + " " + $0 } ?? goal
        let shownGoal = shown ?? answer.map { AgentFollowUp.Joined(goal: goal, answer: $0).prompt } ?? goal
        var halted = false
        func stopped() -> Bool {
            if e.cancelled() { halted = true }
            return halted
        }
        var budget = AgentBudget(now: e.now())
        var history = AgentHistory()
        var loops = AgentLoopGuard()
        // Steps that ended unverified. The same step is never sent again in this loop.
        var unseen = Set<String>()
        func end(_ reason: AgentStopReason, _ message: String? = nil, question: String? = nil) -> AgentLoopResult {
            let text = message ?? reason.message
            if reason != .cancelled, e.live() { e.tell(text) }
            return AgentLoopResult(reason: reason, message: text, steps: budget.steps, question: question)
        }
        while true {
            if case .stop(let reason) = budget.verdict(now: e.now(), cancelled: !e.live() || stopped()) { return end(reason) }
            guard let screen = await e.read(nil) else { return e.live() ? end(.refused) : end(.cancelled) }
            guard e.live() else { return end(.cancelled) }
            guard let built = AgentPrompt.build(goal: shownGoal, snapshot: screen, history: history.turns, pack: e.pack(screen)) else {
                return end(.invalid)
            }
            var prompt = built.text
            var repairs = 0
            var proposal: AgentStep?
            while proposal == nil {
                let left = min(modelDeadline, budget.remaining(e.now()))
                guard left > .zero else { return end(.timeLimit) }
                let reply: String
                do { reply = try await e.model(prompt, left) }
                catch { return e.live() ? end(.refused) : end(.cancelled) }
                guard e.live() else { return end(.cancelled) }
                switch AgentPlan.decide(reply, built: built, snapshot: screen, repairs: repairs) {
                case .accept(let step): proposal = step
                case .repair(let next): prompt = next; repairs += 1
                case .invalid: return end(.invalid)
                }
            }
            guard let step = proposal else { return end(.invalid) }
            switch step.op {
            case .done: return end(.done, AgentPlan.shown(step.text ?? "", as: .done))
            case .ask:
                // A question ends the loop. The caller may remember it so the
                // next utterance can answer it (AgentFollowUp). The result
                // carries the question only for that and for display.
                let choices = step.arguments.compactMap { if case .list(let l) = $0 { return l }; return nil }.first
                let question = (step.text ?? "") + (choices.map { " " + $0.joined(separator: " or ") + "?" } ?? "")
                return end(.done, AgentPlan.shown(question, as: .ask), question: AgentPlan.clean(question))
            default: break
            }
            if let twin = AgentPlan.twin(step, goal: spokenGoal, snapshot: screen) {
                let name = AgentPlan.clean(twin.label, limit: 60) ?? "that name"
                return end(.done, "I can see \(twin.count) controls called “\(name)”. Say which one, for example the first or the last.",
                           question: "Which \(name)?")
            }
            // Decided before acting: a fourth change of app or window is never performed.
            if step.changesFront && !budget.canRebind { return end(.appLimit) }
            let line = AgentPlan.describe(step, in: screen)
            if loops.repeated(step, in: screen) {
                budget.recordFailure()
                history.record(AgentTurn(step: line, outcome: "repeated without a change"))
                continue
            }
            if unseen.contains(line) {
                budget.recordFailure()
                history.record(AgentTurn(step: line, outcome: "not retried after no visible change"))
                continue
            }
            budget.recordStep()
            e.tell("Step \(budget.steps): " + line)
            guard let fresh = await e.read(step.op) else { return e.live() ? end(.refused) : end(.cancelled) }
            guard e.live() else { return end(.cancelled) }
            guard let bound = AgentPlan.rebind(step, from: screen, to: fresh) else {
                budget.recordFailure()
                history.record(AgentTurn(step: line, outcome: "the screen changed before acting"))
                continue
            }
            guard budget.remaining(e.now()) > .zero else { return end(.timeLimit) }
            let source = AgentStepSource.planner(grounded: AgentPlan.grounded(bound, goal: spokenGoal, snapshot: fresh),
                                                 until: budget.start + AgentBudget.wallClock)
            let outcome = await e.perform(bound, fresh, source)
            if stopped() { return end(.cancelled) }
            if case .verified(let detail) = outcome, step.changesFront, !e.live() {
                // This step moved the front app or window on purpose, so the
                // old binding going stale is expected. Any other change, or
                // any outcome that is not verified, still ends the loop below.
                // A step that left the old binding intact needs no rebind.
                guard await e.rebind(step), !stopped(), e.live() else { return end(.cancelled) }
                budget.recordRebind()
                history.record(AgentTurn(step: line, outcome: "verified: " + detail))
                loops = AgentLoopGuard()
                continue
            }
            guard e.live() else { return end(.cancelled) }
            switch outcome {
            case .cancelled:
                if case .stop(.timeLimit) = budget.verdict(now: e.now()) { return end(.timeLimit) }
                return end(.cancelled)
            case .verified(let detail):
                var safe = step.op == .findFile ? AgentPlan.fileSummary(detail) : detail
                if step.op.readsOnly || step.op.returnsData {
                    // What was read is data. It is said once, cleaned and capped, and recorded as data for the
                    // next prompt. It is never parsed as a step and never counts as an approval.
                    safe = AgentReach.shown(detail)
                    e.tell(safe)
                }
                history.record(AgentTurn(step: line, outcome: "verified: " + safe))
            case .refused:
                budget.recordFailure()
                history.record(AgentTurn(step: line, outcome: "refused by the safety check"))
            case .uncertain:
                // Dispatched but not confirmed: never proposed again in this loop.
                budget.recordFailure()
                unseen.insert(line)
                history.record(AgentTurn(step: line, outcome: "could not be verified"))
            case .unverified(let note):
                budget.recordFailure()
                unseen.insert(line)
                e.tell(note)
                history.record(AgentTurn(step: line, outcome: "done but no change was seen, not retried"))
            }
        }
    }
}
