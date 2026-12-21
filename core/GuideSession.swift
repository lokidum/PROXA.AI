import Foundation

/// What the next screen shows compared with the screen the cue was drawn on.
enum GuideChange: Equatable, Sendable {
    case gone, opened, changed, focusMoved, windowChanged, screenChanged
    /// The learner said it worked. Used only when a snapshot cannot show it.
    case confirmed
}

enum GuideOutcome: Equatable, Sendable {
    case advanced(GuideChange)
    case unchanged(prompts: Int)
    /// A snapshot cannot show whether this step worked. Ask, and do not count it toward giving up.
    case confirm
    /// The learner did something other than the cue. Plan again from the new screen.
    case wentElsewhere
    case finished
    case gaveUp
}

/// Progress detection by comparing two snapshots. Pure, so it is table-tested.
/// The target is identified by role, label and neighbours, never by its path, because
/// paths shift when siblings come and go and many labels are blank by design.
enum GuideProgress {
    enum Observation: Equatable, Sendable {
        /// A different app, window or web host. Any cue drawn before is stale.
        case stale
        case change(GuideChange)
        case elsewhere
        case none
    }

    static func sameWindow(_ old: ScreenSnapshot, _ new: ScreenSnapshot) -> Bool {
        old.pid == new.pid && old.bundle == new.bundle && old.window.id == new.window.id && old.host == new.host
    }

    /// Frames relative to the window, so moving the window changes nothing.
    private static func rel(_ e: ScreenSnapshot.Element, _ s: ScreenSnapshot) -> CGRect {
        e.source == .menu ? e.frame : e.frame.offsetBy(dx: -s.window.bounds.minX, dy: -s.window.bounds.minY)
    }
    private static func near(_ a: CGRect, _ b: CGRect, _ slack: CGFloat = 24) -> Bool {
        abs(a.minX - b.minX) <= slack && abs(a.minY - b.minY) <= slack &&
            abs(a.width - b.width) <= slack && abs(a.height - b.height) <= slack
    }
    /// Identity for counting. Frames are ignored except to tell blank controls apart, coarsely.
    private static func signature(_ e: ScreenSnapshot.Element, _ s: ScreenSnapshot) -> String {
        let place = e.label.isEmpty ? { let r = rel(e, s); return "\(Int(r.minX / 24)),\(Int(r.minY / 24))" }() : ""
        return "\(e.source.rawValue)|\(e.role.rawValue)|\(e.label)|\(e.enabled)|\(place)"
    }
    /// Labels of the controls either side in reading order, which survive a shifted tree path.
    private static func neighbours(of item: ScreenSnapshot.Element, in s: ScreenSnapshot) -> Set<String> {
        let ordered = s.elements.filter { $0.source != .menu }.sorted {
            let a = rel($0, s), b = rel($1, s)
            let rowA = Int(a.midY / 20), rowB = Int(b.midY / 20)
            return rowA != rowB ? rowA < rowB : a.minX < b.minX
        }
        guard let at = ordered.firstIndex(where: { $0 == item }) else { return [] }
        var found = Set<String>()
        for offset in [-2, -1, 1, 2] where ordered.indices.contains(at + offset) {
            let label = ordered[at + offset].label
            if !label.isEmpty { found.insert(label) }
        }
        return found
    }

    /// Compare for one cue. The cue's control is read in `before` and looked for in `after`.
    static func observe(cue: GuideCue, before: ScreenSnapshot, after: ScreenSnapshot) -> Observation {
        guard sameWindow(before, after) else { return .stale }
        guard !before.windowOnly, !after.windowOnly else { return .none }
        let partial = before.partial || after.partial

        var remaining = [String: Int]()
        for e in before.elements { remaining[signature(e, before), default: 0] += 1 }
        var added = [ScreenSnapshot.Element]()
        var kept = [String: Int]()
        for e in after.elements {
            let key = signature(e, after)
            if let n = remaining[key], n > 0 { remaining[key] = n - 1; kept[key, default: 0] += 1 } else { added.append(e) }
        }
        let removedCount = remaining.values.reduce(0, +)
        let differences = max(added.count, removedCount)

        let item = cue.target.flatMap { before.element($0) }
        guard let item else {
            // A spoken step has no control. A clear change counts. A partial read proves nothing.
            if cue.expectation == .windowChanges || partial { return .none }
            return differences >= 2 ? .change(.screenChanged) : .none
        }

        let itemFrame = rel(item, before)
        let sameKind = after.elements.filter { $0.role == item.role && $0.source == item.source }
        let twins = before.elements.filter { $0.role == item.role && $0.label == item.label }.count
        var candidates: [ScreenSnapshot.Element]
        if item.label.isEmpty {
            let mine = neighbours(of: item, in: before)
            candidates = sameKind.filter { $0.label.isEmpty && (near(rel($0, after), itemFrame) ||
                (!mine.isEmpty && !mine.isDisjoint(with: neighbours(of: $0, in: after)))) }
        } else {
            candidates = sameKind.filter { $0.label == item.label }
            if twins > 1 { candidates = candidates.filter { near(rel($0, after), itemFrame) } }
        }
        candidates.sort {
            hypot(rel($0, after).minX - itemFrame.minX, rel($0, after).minY - itemFrame.minY) <
                hypot(rel($1, after).minX - itemFrame.minX, rel($1, after).minY - itemFrame.minY)
        }

        if let now = candidates.first {
            if now.enabled != item.enabled { return .change(.changed) }
            let nearby = added.filter { rel($0, after).insetBy(dx: -160, dy: -160).intersects(rel(now, after)) }
            let menuLike = nearby.contains { $0.role == .menu || $0.role == .item }
            if (menuLike) || nearby.count >= 2 { return .change(.opened) }
            if now.focused && !item.focused { return .change(.focusMoved) }
            if partial { return .none }
            let focusAfter = after.elements.first(where: \.focused)
            let focusBefore = before.elements.first(where: \.focused)
            if let focusAfter, focusAfter != now, focusBefore.map({ signature($0, before) != signature(focusAfter, after) }) ?? true {
                return .elsewhere
            }
            return differences >= 3 ? .elsewhere : .none
        }

        // Not found. A rename in place (a toggle's name flipping) needs the rest of the screen to be steady.
        let others = before.elements.filter { $0 != item && !$0.label.isEmpty }
        let steady = others.isEmpty ? 1.0 : Double(others.filter { o in
            after.elements.contains { $0.role == o.role && $0.label == o.label }
        }.count) / Double(others.count)
        if !item.label.isEmpty,
           sameKind.contains(where: { $0.label != item.label && near(rel($0, after), itemFrame) }), steady >= 0.8 {
            return .change(.changed)
        }
        // A partial read cannot prove a control is gone or that the learner went elsewhere.
        if partial { return .none }
        if others.count >= 3 && steady < 0.5 {
            return cue.expectation == .screenChanges ? .change(.screenChanged) : .elsewhere
        }
        return .change(.gone)
    }
}

/// Real step state for guide mode, kept in memory only and never logged.
/// The loop feeds it snapshots; it never reads or acts on the screen itself.
struct GuideSession: Sendable {
    struct Taken: Equatable, Sendable {
        let instruction: String
        let change: GuideChange
        let source: GuideSource
    }
    enum Status: Equatable, Sendable { case planning, waiting, finished, gaveUp, stopped, handedOff }

    static let maxUnchanged = 3
    static let maxTaken = 15
    static let maxReplans = 6
    static let maxRefusals = 2
    static let goalLimit = 500

    let goal: String
    private(set) var taken: [Taken] = []
    private(set) var current: GuideCue?
    private(set) var expectedChange: GuideExpectation?
    private(set) var status: Status = .planning
    private(set) var unchanged = 0
    private(set) var replans = 0
    private(set) var refusals = 0
    private(set) var confirms = 0
    static let maxConfirms = 2
    private var baseline: ScreenSnapshot?

    init(goal: String) {
        self.goal = String(AgentPlan.flatten(goal).prefix(Self.goalLimit))
    }

    var active: Bool { [.planning, .waiting, .handedOff].contains(status) }
    var last: Taken? { taken.last }

    // MARK: Cues

    /// A new cue drawn on this screen. Replaces any earlier cue.
    mutating func present(_ cue: GuideCue, on snapshot: ScreenSnapshot) {
        guard active else { return }
        current = cue
        expectedChange = cue.expectation
        baseline = snapshot
        unchanged = 0
        confirms = 0
        refusals = 0
        status = .waiting
    }

    /// The planner's step could not be taught. Two in a row end the session.
    mutating func refuse() -> GuideOutcome? {
        guard active else { return nil }
        refusals += 1
        guard refusals >= Self.maxRefusals else { return nil }
        withdraw()
        status = .gaveUp
        return .gaveUp
    }

    /// Take any cue away. The next step is planned from a fresh screen.
    mutating func withdraw() {
        current = nil
        expectedChange = nil
        baseline = nil
        if status == .waiting || status == .handedOff { status = .planning }
    }

    mutating func finish() {
        withdraw()
        status = .finished
    }

    mutating func stop() {
        withdraw()
        status = .stopped
    }

    /// Look at the next screen. With `prompt` false an unchanged screen is not counted,
    /// so a loop can poll quickly and only count a prompt once its patience has run out.
    mutating func observe(_ snapshot: ScreenSnapshot, prompt: Bool = true) -> GuideOutcome {
        switch status {
        case .finished: return .finished
        case .gaveUp, .stopped: return .gaveUp
        case .planning: return .unchanged(prompts: unchanged)
        case .waiting, .handedOff: break
        }
        guard let cue = current, let before = baseline else { return .unchanged(prompts: unchanged) }
        switch GuideProgress.observe(cue: cue, before: before, after: snapshot) {
        case .stale:
            // Never keep pointing at a control in a window that is no longer there. Only the change the
            // cue itself expects counts as progress: a new window, or a new app for open and switch.
            let samePlace = before.pid == snapshot.pid && before.bundle == snapshot.bundle
            let newWindow = samePlace && before.window.id != snapshot.window.id
            let newApp = cue.expectsApp && !samePlace
            withdraw()
            if cue.expectation == .windowChanges && (newWindow || newApp) {
                record(cue, .windowChanged)
                return .advanced(.windowChanged)
            }
            return noteElsewhere()
        case .change(let change):
            withdraw()
            record(cue, change)
            if taken.count >= Self.maxTaken { status = .gaveUp; return .gaveUp }
            return .advanced(change)
        case .elsewhere:
            withdraw()
            return noteElsewhere()
        case .none:
            guard prompt else { return .unchanged(prompts: unchanged) }
            // Some steps leave no mark on a snapshot. Ask instead of guessing, and never give up over it.
            if !cue.observable {
                confirms += 1
                return confirms <= Self.maxConfirms ? .confirm : .unchanged(prompts: unchanged)
            }
            unchanged += 1
            if unchanged >= Self.maxUnchanged {
                withdraw()
                status = .gaveUp
                return .gaveUp
            }
            return .unchanged(prompts: unchanged)
        }
    }

    private mutating func noteElsewhere() -> GuideOutcome {
        replans += 1
        if replans > Self.maxReplans { status = .gaveUp; return .gaveUp }
        return .wentElsewhere
    }

    private mutating func record(_ cue: GuideCue, _ change: GuideChange) {
        taken.append(Taken(instruction: cue.instruction, change: change, source: cue.source))
    }

    // MARK: Hand off

    /// "Do it for me". The action the cue teaches goes to the normal agent loop with its normal
    /// checks, review cards and verification. This struct only notes the fact.
    mutating func handOff() -> AgentStep? {
        guard status == .waiting, let act = current?.act else { return nil }
        status = .handedOff
        return act
    }

    /// Whatever the executor said, the cue stays. A step counts as taken only when a later snapshot
    /// shows a change, or the learner confirms a step no snapshot can show.
    mutating func handOffDone() {
        guard status == .handedOff, current != nil else { return }
        status = .waiting
        unchanged = 0
    }

    // MARK: Voice

    mutating func command(_ command: GuideCommand) -> GuideReaction {
        if command == .stop {
            stop()
            return .stopped
        }
        switch status {
        case .finished, .stopped: return .nothing
        case .gaveUp:
            guard command == .resume || command == .next else { return .nothing }
            status = .planning
            unchanged = 0
            replans = 0
            refusals = 0
            return .replan
        case .handedOff: return .nothing
        case .planning, .waiting: break
        }
        switch command {
        case .stop: return .stopped
        case .next:
            guard let cue = current else { return .replan }
            if !cue.observable {
                // The learner is the only witness to a toggle or a menu choice.
                record(cue, .confirmed)
                withdraw()
                if taken.count >= Self.maxTaken { status = .gaveUp; return .speak("That is 15 steps. Say Proxa resume to carry on.") }
                return .replan
            }
            return .recheck
        case .resume:
            guard current == nil else { return .speak(current?.instruction ?? "") }
            return .replan
        case .back:
            guard let previous = last else { return .speak("That was the first step.") }
            return .speak("The last step was: " + previous.instruction)
        case .repeatStep:
            return current.map { .speak($0.instruction) } ?? .speak("There is no step to repeat yet.")
        case .simpler:
            return current.map { .speak($0.simple) } ?? .speak("There is no step to simplify yet.")
        case .why:
            guard let cue = current else { return .speak("There is no step to explain yet.") }
            return .speak(cue.explanation + " " + cue.source.label + ".")
        case .whatIsThis:
            guard let cue = current, let role = cue.role else {
                return .speak(current?.instruction ?? "There is nothing marked yet.")
            }
            let name = cue.label.isEmpty ? "the marked " + GuidePlan.noun(role) : "the “" + cue.label + "” " + GuidePlan.noun(role)
            return .speak("That is " + name + ". " + GuidePlan.meaning(role))
        case .showMe:
            guard let cue = current else { return .speak("There is nothing to show yet.") }
            return cue.kind == .point ? .point(cue) : .speak(cue.instruction)
        case .doItForMe:
            guard current != nil else { return .speak("There is no step to do yet.") }
            guard let step = handOff() else { return .speak("I can’t do that one for you yet.") }
            return .handOff(step)
        }
    }
}

/// Spoken controls for a guided lesson.
enum GuideCommand: Equatable, CaseIterable, Sendable {
    case next, back, repeatStep, simpler, why, whatIsThis, showMe, doItForMe, resume, stop
}

enum GuideReaction: Equatable, Sendable {
    case speak(String)
    case point(GuideCue)
    /// Read the screen again and compare it with the cue's screen.
    case recheck
    /// Plan the next step from the screen as it is now.
    case replan
    /// One step, for the normal agent loop to check and run.
    case handOff(AgentStep)
    case stopped
    case nothing
}
