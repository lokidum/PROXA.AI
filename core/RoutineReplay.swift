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

    /// For a task that would otherwise be offered, why it cannot be saved: which step and why. Nil when it can be
    /// offered, or when it would not be offered for another reason. Said only if the person asks to save it.
    func saveProblem(done: Bool, asked: Bool, book: RoutineBook) -> String? {
        guard done, !asked, !spoiled, let draft, draft.steps.count >= RoutineSaveOffer.minimumSteps,
              RoutineSaveOffer.shouldOffer(taskSucceeded: true, turns: turns, book: book) else { return nil }
        return RoutineMatch.saveProblem(draft)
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
        for prefix in prefixes where lower.hasPrefix(prefix + " ") || lower.hasPrefix(prefix + ",") || lower.hasPrefix(prefix + ":") {
            // "forget routine, Tidy": a pause after the phrase is not part of the name.
            var rest = Substring(said.dropFirst(prefix.count))
            while let first = rest.first, first == " " || first == "," || first == ":" { rest = rest.dropFirst() }
            let name = tidy(String(rest))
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

    /// “forget routine Morning tidy” or “forget my routine Morning tidy”.
    /// Words that name no one routine. "forget routine everything" is refused, never read as a name.
    static func forgetName(_ command: String) -> String? {
        var found = after(forgetPrefixes, in: command)
        if found == nil {
            let said = tidy(command)
            let range = NSRange(location: 0, length: (said as NSString).length)
            if let match = nameFirst.firstMatch(in: said, range: range) {
                let name = tidy((said as NSString).substring(with: match.range(at: 1)))
                if Routine.validName(name) { found = name }
            }
        }
        guard let name = found, !notNames.contains(name.lowercased()),
              !name.lowercased().split(separator: " ").contains(where: { ["routine", "routines"].contains($0) }) else { return nil }
        return name
    }
    private static let notNames: Set<String> = ["all", "everything", "all of them", "them", "the", "my", "all routines",
                                                "routines", "every routine", "each", "both", "any", "every", "that",
                                                "this", "these", "those", "all my", "all the", "all of my", "about my",
                                                "about the", "about", "each of my", "every one of my"]

    private static let runPrefixes = ["run my routine", "run routine"]
    private static let savePrefixes = ["save this routine as", "save routine as"]
    private static let forgetPrefixes: [String] = ["forget", "delete", "remove", "erase"].flatMap { verb in
        ["the routine", "my routine", "routine"].map { verb + " " + $0 }
    }
    private static let listPhrases: Set<String> = [
        "list routines", "list my routines", "list the routines", "list all routines", "list all my routines",
        "list routines please", "list my routines please", "list all routines please", "please list my routines",
        "please list routines", "what routines do i have", "which routines do i have", "what routines have i saved",
        "what are my routines", "show my routines", "show routines", "show all routines", "show all my routines"]
    /// A forget phrase with "routine" or "routines" anywhere in it. Every such phrase is a routine request: it
    /// names one routine or gets the fixed line, and never reaches the plan loop.
    private static let forgetAny = try! NSRegularExpression(
        pattern: "^forget\\b.*(?<![\\p{L}\\p{N}])routines?(?![\\p{L}\\p{N}])")
    /// "delete", "remove" or "erase" is a routine request without a name only in exactly this form:
    /// "delete my routines", "remove every routine", "erase the routine".
    private static let eraseAll = try! NSRegularExpression(
        pattern: "^(?:delete|remove|erase) (?:(?:my|the|all|every|all my|all the|all of my|each) )?routines?$")
    /// "delete my morning routine", "forget the Tidy routine": the name before the word "routine".
    private static let nameFirst = try! NSRegularExpression(
        pattern: "^(?:forget|delete|remove|erase) (?:my |the )?(.+?) routine$", options: [.caseInsensitive])

    private static func starts(_ prefixes: [String], _ command: String) -> Bool {
        let lower = tidy(command).lowercased()
        return prefixes.contains { lower == $0 || lower.hasPrefix($0 + " ") }
    }

    enum Route: Equatable {
        /// Not a routine phrase: the plan loop gets it exactly as before, with any held question.
        case goal
        case save(String)
        case run(String)
        /// “forget routine” and a name: a review card names it before anything is deleted.
        case forget(String)
        /// “list routines”: the saved names, spoken.
        case list
        /// A routine phrase with a name that cannot be a routine name.
        case badName
        /// "forget my routines", "forget all routines" or any other forget phrase that does not name one routine.
        /// Never a goal for the planner: Proxa says `RoutineWords.forgetOne`.
        case forgetOne
        /// A routine phrase while `proxa.routines` is off: Proxa says `RoutineWords.off`, never the planner.
        case off
        /// "delete", "remove" or "erase" and a name: the forget card only when a saved routine has exactly this
        /// name; otherwise the request goes to the plan loop unchanged.
        case forgetIfSaved(String)
    }

    /// Where a wake-addressed request goes. Only the exact routine phrases,
    /// only with `proxa.routines` on and only after exactly “Proxa”.
    static func route(_ command: String, raw: String, enabled: Bool) -> Route {
        guard AgentPlan.startsGoal(raw) else { return .goal }
        let found = phrase(command)
        if case .forgetIfSaved = found, !enabled { return .goal }
        return enabled || found == .goal ? found : .off
    }

    private static func phrase(_ command: String) -> Route {
        if starts(savePrefixes, command) { return saveName(command).map(Route.save) ?? .badName }
        if starts(runPrefixes, command) { return runName(command).map(Route.run) ?? .badName }
        let lower = tidy(command).lowercased()
        let whole = NSRange(location: 0, length: (lower as NSString).length)
        if forgetAny.firstMatch(in: lower, range: whole) != nil {
            return forgetName(command).map(Route.forget) ?? .forgetOne
        }
        if eraseAll.firstMatch(in: lower, range: whole) != nil { return .forgetOne }
        // "delete routine Tidy", "remove my Tidy routine": a routine request only if a saved routine has exactly
        // that name, which the app checks. Anything else ("remove routine from the title", "erase routine notes")
        // goes to the plan loop as before.
        if lower.hasPrefix("delete ") || lower.hasPrefix("remove ") || lower.hasPrefix("erase "),
           let name = forgetName(command) { return .forgetIfSaved(name) }
        if listPhrases.contains(lower) { return .list }
        return .goal
    }
}

/// The lines said for the routine list and for forgetting one routine. Names only, never steps.
enum RoutineWords {
    static let none = "You have no saved routines"
    static let missing = "I don’t have a routine with that name"
    static let unavailable = "Routines can’t be read right now"
    static let forgetOne = "Name one routine to forget, for example “Proxa, forget routine Morning tidy”, or say “Proxa, forget everything”"
    static let off = "Routines are off. Turn on Routines in Settings to use them"
    /// A forget phrase whose name matches no saved routine.
    static let forgetMissing = "I don’t have a routine with that name. " + forgetOne

    /// A "delete" or "remove" request that names no saved routine, when the plan loop could not start.
    static let notStarted = "I could not start that. Go back to the window you want and say it again"
    /// A replay step that was cancelled with nothing else said.
    static let stopped = "Routine stopped."
    /// The meeting guard behind the Forget card.
    static let meetingOn = "Nothing was forgotten because a meeting is on."
    /// A replay that ended in the middle because the window, the app or the permission to act changed.
    static let stoppedEarly = "The routine stopped before it finished. Check what it did so far"

    /// "You have 2 routines: Morning tidy and Inbox zero". At most ten names are read out.
    static func list(_ names: [String]) -> String {
        let shown = names.compactMap { AgentPlan.clean($0, limit: 60) }
        guard !shown.isEmpty else { return none }
        let count = shown.count == 1 ? "1 routine" : "\(shown.count) routines"
        let read = Array(shown.prefix(10))
        var joined = read.count == 1 ? read[0] : read.dropLast().joined(separator: ", ") + " and " + read[read.count - 1]
        if shown.count > read.count { joined += ", and \(shown.count - read.count) more" }
        return "You have " + count + ": " + joined
    }

    static func cardTitle(_ name: String) -> String { "Forget the routine “" + (AgentPlan.clean(name, limit: 60) ?? "this") + "”?" }
    static let cardDetail = "Its steps are removed from this Mac. This can’t be undone."
    static let confirm = "Forget"
    static func forgotten(_ name: String) -> String { "Forgot the routine " + (AgentPlan.clean(name, limit: 60) ?? "") }
    static let notForgotten = "I couldn’t forget that routine"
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
        /// Set when the task cannot be saved as a routine: which step and why. No routine is ever made from it.
        var problem: String? = nil

        /// The routine to save when the utterance names it, the offer is fresh, the screen is still the same app,
        /// process, window and mode, and every step can be replayed in full.
        func routine(_ command: String, binding now: AgentFollowUp.Binding, at time: ContinuousClock.Instant,
                     created: Date = Date()) -> Routine? {
            guard problem == nil, time >= offered, time - offered <= RoutineSaveHold.window, binding == now,
                  let name = RoutineSpeech.saveName(command) else { return nil }
            var routine = draft
            routine.name = name
            routine.created = created
            return routine.isValid && RoutineMatch.saveProblem(routine) == nil ? routine : nil
        }

        /// What to tell the person who asked to save a task that cannot replay in full, or nil.
        func refusal(_ command: String, binding now: AgentFollowUp.Binding, at time: ContinuousClock.Instant) -> String? {
            guard time >= offered, time - offered <= RoutineSaveHold.window, binding == now,
                  RoutineSpeech.saveName(command) != nil else { return nil }
            return problem ?? RoutineMatch.saveProblem(draft)
        }
    }

    private(set) var pending: Pending?

    mutating func offer(_ draft: Routine, binding: AgentFollowUp.Binding, now: ContinuousClock.Instant = .now,
                        problem: String? = nil) {
        pending = draft.isValid && !binding.bundle.isEmpty ? Pending(draft: draft, binding: binding, offered: now, problem: problem) : nil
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

    static func replayable(_ step: Routine.Step) -> Bool { problem(step) == nil }

    /// The label part of a stored target, or nil when there is no target.
    static func label(_ step: Routine.Step) -> String? {
        guard let target = step.target, let colon = target.firstIndex(of: ":") else { return nil }
        return String(target[target.index(after: colon)...])
    }

    /// Why a stored step cannot be found again and replayed, in words for the person, or nil when it can. A press
    /// needs a control with a name: a name the screen reader hid (one with a digit, "@" or "/") is stored empty,
    /// and a replay could never find that control, so it would stop part way with earlier steps done.
    static func problem(_ step: Routine.Step) -> String? {
        guard let op = AgentStep.Op(rawValue: step.op), step.text == nil else { return "it cannot be stored" }
        switch op {
        case .press, .doublePress, .menu: break
        case .scroll: return "it scrolls, and a routine can only repeat presses and menu choices"
        case .wait: return "it waits, and a routine can only repeat presses and menu choices"
        case .select: return "it selects text, and a routine can only repeat presses and menu choices"
        case .type: return "it types, and a routine never keeps typed text"
        default: return "a routine can only repeat presses and menu choices"
        }
        if op == .menu {
            return step.target == nil && (2...6).contains(step.words.count) ? nil : "its menu path is not complete"
        }
        if step.reviewFirst == true { return "it presses an item in a list or page, which I can’t find again by name" }
        guard step.words.isEmpty, let name = label(step) else { return "it has no control I can find again" }
        let shown = ScreenSnapshot.mask(name)
        guard !name.isEmpty, shown == name else {
            return "it presses a control with no name I can read, such as one with a number, @ or / in its name"
        }
        return nil
    }

    /// What to tell the person when this routine cannot be saved: the first step that could not be replayed, and
    /// why. Nil when every step can be replayed.
    /// What to say when a stored routine cannot start a replay here, or nil when it can. A routine saved before
    /// the replay rule (one whose step has no readable name) says which step, and how to forget it by name.
    static func replayProblem(_ routine: Routine, bundle: String, host: String?) -> String? {
        for (index, step) in routine.steps.enumerated() {
            if let why = problem(step) {
                return "That routine can’t be replayed. Step \(index + 1) " + why + ". To remove it, say “Proxa, forget routine "
                    + (AgentPlan.clean(routine.name, limit: 60) ?? "") + "”."
            }
        }
        guard routine.isValid else { return "That routine can’t be read" }
        guard routine.bundle == bundle, routine.host == host else { return "That routine was saved in another app or page" }
        return nil
    }

    static func saveProblem(_ routine: Routine) -> String? {
        for (index, step) in routine.steps.enumerated() {
            if let why = problem(step) { return "I can’t save that routine. Step \(index + 1) " + why + ", so a replay would stop there." }
        }
        return nil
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
    /// Whether a step was handed to the executor. Until then nothing in the routine ran.
    private(set) var ran = false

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
        ran = true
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

    /// The one line said when the replay ends, or nil when the person was already `told` why ("cancelled", "timed
    /// out"), which is never replaced. `live` is false when the window, the app or the permission to act changed.
    /// The last step can cause that change itself, so a replay with every step verified says it finished. A Stop
    /// says its own line, so the caller does not ask then.
    func endLine(live: Bool, told: Bool) -> String? {
        if let message { return message }
        if told { return nil }
        if verified == routine.steps.count { return "Routine finished" }
        if live { return RoutineWords.stopped }
        return ran ? RoutineWords.stoppedEarly : RoutineWords.notStarted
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
