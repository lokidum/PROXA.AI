import Foundation

/// The verified steps of one plan loop, kept in memory only so the person can
/// choose to save them (`proxa.routines`, off by default). Never logged. Typed
/// text is never kept: a type step makes the task unofferable anyway.
struct RoutineCapture {
    private(set) var turns: [Routine.Turn] = []
    private(set) var bundle: String?
    private(set) var host: String?
    /// Set by a change of app, window, desktop or web host, or by too many steps.
    private(set) var spoiled = false

    /// Call only for a step the executor verified, with the snapshot it acted on.
    mutating func record(_ step: AgentStep, in snapshot: ScreenSnapshot) {
        guard !spoiled else { return }
        if step.changesFront || turns.count >= Routine.maxSteps { spoiled = true; return }
        if let bundle {
            guard bundle == snapshot.bundle, host == snapshot.host else { spoiled = true; return }
        } else {
            bundle = snapshot.bundle
            host = snapshot.host
        }
        let target = step.target.flatMap { index -> String? in
            guard snapshot.elements.indices.contains(index) else { return nil }
            let item = snapshot.elements[index]
            return Routine.target(label: item.label, role: item.role)
        }
        turns.append((op: step.op, target: target, text: nil, words: step.path))
    }

    /// The routine that would be saved, under a placeholder name.
    var draft: Routine? {
        guard !spoiled, let bundle, !bundle.isEmpty else { return nil }
        return Routine.record(name: "Saved task", bundle: bundle, host: host, turns: turns)
    }

    /// Offer only after a loop that finished as done without a question,
    /// in one app, when `RoutineSaveOffer` agrees and every stored step can
    /// be bound again on a fresh screen.
    func shouldOffer(done: Bool, asked: Bool, book: RoutineBook) -> Bool {
        guard done, !asked, !spoiled, let draft,
              RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: turns, book: book) else { return false }
        return draft.steps.count >= RoutineSaveOffer.minimumSteps && draft.steps.allSatisfy(RoutineMatch.replayable)
    }
}

/// Words the person says to save or run a routine, after the wake word.
enum RoutineSpeech {
    /// Spaces collapsed and closing punctuation dropped. Nothing else is
    /// removed, so any other symbol or control character fails the name check.
    private static func tidy(_ text: String) -> String {
        var words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = words.last, ".,!?".contains(last) { words.removeLast() }
        return words.trimmingCharacters(in: .whitespaces)
    }

    private static func after(_ prefixes: [String], in command: String) -> String? {
        let said = tidy(command)
        let lower = said.lowercased()
        for prefix in prefixes where lower.hasPrefix(prefix + " ") {
            let name = tidy(String(said.dropFirst(prefix.count + 1)))
            return Routine.validName(name) ? name : nil
        }
        return nil
    }

    /// “run routine Morning tidy” or “run my routine Morning tidy”. Nil for anything else,
    /// so “run the numbers” stays an ordinary goal.
    static func runName(_ command: String) -> String? { after(runPrefixes, in: command) }

    /// “save routine as Morning tidy” or “save this routine as Morning tidy”.
    /// Nil for anything else, so “save as PDF” stays an ordinary goal.
    static func saveName(_ command: String) -> String? { after(savePrefixes, in: command) }

    private static let runPrefixes = ["run my routine", "run routine"]
    private static let savePrefixes = ["save this routine as", "save routine as"]

    private static func starts(_ prefixes: [String], _ command: String) -> Bool {
        let lower = tidy(command).lowercased()
        return prefixes.contains { lower == $0 || lower.hasPrefix($0 + " ") }
    }

    enum Route: Equatable {
        /// Not a routine phrase: the plan loop gets it exactly as before, with any held question.
        case goal
        case save(String)
        case run(String)
        /// A routine phrase with a name that cannot be a routine name.
        case badName
    }

    /// Where a wake-addressed request goes. Only the exact routine phrases,
    /// only with `proxa.routines` on and only after exactly “Proxa”.
    static func route(_ command: String, raw: String, enabled: Bool) -> Route {
        guard enabled, AgentPlan.startsGoal(raw) else { return .goal }
        if starts(savePrefixes, command) { return saveName(command).map(Route.save) ?? .badName }
        if starts(runPrefixes, command) { return runName(command).map(Route.run) ?? .badName }
        return .goal
    }
}

/// The one save offer, held for a short time. In memory only. Taking it removes
/// it, so the very next wake-addressed utterance uses it or it is gone.
struct RoutineSaveHold {
    static let window: Duration = .seconds(30)
    static let prompt = "Save this as a routine? Say “Proxa, save routine as” and a name"

    struct Pending: Equatable {
        let draft: Routine
        let binding: AgentFollowUp.Binding
        let offered: ContinuousClock.Instant

        /// The routine to save when the utterance names it, the offer is
        /// fresh and the screen is still the same app, process, window and mode.
        func routine(_ command: String, binding now: AgentFollowUp.Binding, at time: ContinuousClock.Instant,
                     created: Date = Date()) -> Routine? {
            guard time >= offered, time - offered <= RoutineSaveHold.window, binding == now,
                  let name = RoutineSpeech.saveName(command) else { return nil }
            var routine = draft
            routine.name = name
            routine.created = created
            return routine.isValid ? routine : nil
        }
    }

    private(set) var pending: Pending?

    mutating func offer(_ draft: Routine, binding: AgentFollowUp.Binding, now: ContinuousClock.Instant = .now) {
        pending = draft.isValid && !binding.bundle.isEmpty ? Pending(draft: draft, binding: binding, offered: now) : nil
    }

    mutating func take() -> Pending? {
        defer { pending = nil }
        return pending
    }

    mutating func clear() { pending = nil }
}

/// Binds one stored step to a fresh snapshot, by role and exact label only.
enum RoutineMatch {
    /// Stored steps keep no scroll amount, wait time, selection range or
    /// typed text, so only these can be rebuilt without guessing.
    static let ops: Set<AgentStep.Op> = [.press, .doublePress, .menu]

    static func replayable(_ step: Routine.Step) -> Bool {
        guard let op = AgentStep.Op(rawValue: step.op), ops.contains(op), step.text == nil, step.reviewFirst != true
        else { return false }
        return op == .menu ? step.target == nil && (2...6).contains(step.words.count) : step.target != nil && step.words.isEmpty
    }

    /// A step for this snapshot, or nil when the snapshot is another app or
    /// host, or the control cannot be found uniquely (see `Routine.resolve`).
    static func step(_ stored: Routine.Step, of routine: Routine, in snapshot: ScreenSnapshot) -> AgentStep? {
        guard replayable(stored), let bundle = routine.bundle, snapshot.bundle == bundle, snapshot.host == routine.host,
              !snapshot.windowOnly, let op = AgentStep.Op(rawValue: stored.op) else { return nil }
        if op == .menu { return try? AgentStep.local(.menu, [stored.words], in: snapshot) }
        guard let index = routine.resolve(stored, in: snapshot) else { return nil }
        return try? AgentStep.local(op, [index], in: snapshot)
    }
}

/// One replay, a step at a time. Pure: the caller reads, binds and performs.
struct RoutineReplay {
    enum Stop: Equatable {
        case declined, unbound(Int), refused(Int), unverified(Int), cancelled, timeLimit, unshowable
    }
    enum Next: Equatable {
        /// `counted` follows `finished` once the caller was told to mark the replay.
        case review, step(Int), finished, counted, stopped(Stop)
    }
    /// What the caller does next. The caller only reads, binds, performs and stores.
    enum Action: Equatable {
        case review(String), perform(Int), markReplayed, end(String?)
    }

    /// Proof that a step comes from this replay. Only `source(until:)` makes one.
    struct Ticket: Equatable, Sendable {
        let until: ContinuousClock.Instant
        let step: Int
        fileprivate init(until: ContinuousClock.Instant, step: Int) {
            self.until = until
            self.step = step
        }
    }

    static let reviewLimit = 720

    let routine: Routine
    private(set) var next: Next
    private(set) var verified = 0

    /// Nil when the routine does not belong to this app and host, or holds a
    /// step that cannot be rebuilt. `needsReview` shows the whole routine first.
    init?(_ routine: Routine, needsReview: Bool, bundle: String, host: String?) {
        guard routine.isValid, let own = routine.bundle, own == bundle, routine.host == host,
              routine.steps.allSatisfy(RoutineMatch.replayable) else { return nil }
        self.routine = routine
        next = needsReview ? .review : .step(0)
    }

    mutating func reviewed(_ accepted: Bool) {
        guard next == .review else { return }
        next = accepted ? .step(0) : .stopped(.declined)
    }

    /// The current step could not be bound uniquely on the fresh screen.
    mutating func unbound() {
        guard case .step(let i) = next else { return }
        next = .stopped(.unbound(i))
    }

    mutating func performed(_ outcome: AgentOutcome) {
        guard case .step(let i) = next else { return }
        switch outcome {
        case .verified:
            verified += 1
            next = i + 1 < routine.steps.count ? .step(i + 1) : .finished
        case .refused: next = .stopped(.refused(i))
        case .uncertain, .unverified: next = .stopped(.unverified(i))
        case .cancelled: next = .stopped(.cancelled)
        }
    }

    /// Stop wins over everything, even a replay that has just finished,
    /// unless it was already counted.
    mutating func cancel() {
        switch next {
        case .stopped, .counted: return
        default: next = .stopped(.cancelled)
        }
    }

    /// The source for the current step, or nil when no step is due.
    func source(until: ContinuousClock.Instant) -> AgentStepSource? {
        guard case .step(let i) = next else { return nil }
        return .routine(Ticket(until: until, step: i))
    }

    /// The gate before every move. Not live ends it silently, a timeout ends it
    /// with the time line, the review always comes before the first step, and
    /// `markReplayed` is asked for once, only after a complete verified replay.
    mutating func action(live: Bool, timedOut: Bool) -> Action {
        switch next {
        case .stopped: return .end(message)
        case .counted: return .end(message)
        default: break
        }
        guard live else { next = .stopped(.cancelled); return .end(nil) }
        guard !timedOut else { next = .stopped(.timeLimit); return .end(message) }
        switch next {
        case .review:
            guard let text = Self.summary(routine) else { next = .stopped(.unshowable); return .end(message) }
            return .review(text)
        case .step(let i):
            return .perform(i)
        case .finished:
            guard completed else { next = .stopped(.cancelled); return .end(nil) }
            next = .counted
            return .markReplayed
        case .counted, .stopped:
            return .end(message)
        }
    }

    /// The marker line on a review card for a routine step. Fake approvals refuse.
    static func reviewDetail(_ detail: String) -> String? {
        guard !AgentPlan.impersonates(detail), detail.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return "From your saved routine. Check before you continue.\n" + detail
    }

    /// Every step ran and was verified, and nothing stopped it.
    var completed: Bool { next == .finished && verified == routine.steps.count }

    /// What to tell the person when it ends. Stop is silent.
    var message: String? {
        switch next {
        case .finished, .counted: return "Routine finished"
        case .stopped(.declined), .stopped(.cancelled): return nil
        case .stopped(.timeLimit): return AgentStopReason.timeLimit.message
        case .stopped(.unshowable): return "That routine is too long to show, so I didn’t run it"
        case .stopped(.unbound(let i)): return "I couldn’t find the control for step \(i + 1), so I stopped"
        case .stopped(.refused(let i)): return "Step \(i + 1) wasn’t allowed here, so I stopped"
        case .stopped(.unverified(let i)): return "I couldn’t confirm step \(i + 1), so I stopped"
        case .review, .step: return nil
        }
    }

    /// One line for a stored step, from stored labels only.
    static func line(_ step: Routine.Step) -> String {
        if step.op == AgentStep.Op.menu.rawValue {
            return "choose " + (AgentPlan.clean(step.words.joined(separator: " > "), limit: 80) ?? "a menu item")
        }
        let name = step.target.flatMap { target -> String? in
            guard let colon = target.firstIndex(of: ":") else { return nil }
            return AgentPlan.clean(String(target[target.index(after: colon)...]), limit: 60)
        }
        let verb = step.op == AgentStep.Op.doublePress.rawValue ? "double press" : "press"
        return verb + " " + (name.map { "“" + $0 + "”" } ?? "a control")
    }

    /// The whole routine for the first review, or nil when it cannot be shown in full.
    static func summary(_ routine: Routine) -> String? {
        guard let name = AgentPlan.clean(routine.name, limit: 60) else { return nil }
        let lines = routine.steps.enumerated().map { "\($0.offset + 1). " + line($0.element) }
        let text = "Replay “\(name)”, \(routine.steps.count) steps, one at a time:\n" + lines.joined(separator: "\n")
        guard text.count <= reviewLimit, !AgentPlan.impersonates(text) else { return nil }
        return text
    }
}
