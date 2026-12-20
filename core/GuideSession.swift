import Foundation

/// What the next screen shows compared with the screen the cue was drawn on.
enum GuideChange: Equatable, Sendable {
    case gone, opened, changed, focusMoved, windowChanged, screenChanged
}

enum GuideOutcome: Equatable, Sendable {
    case advanced(GuideChange)
    case unchanged(prompts: Int)
    /// The learner did something other than the cue. Plan again from the new screen.
    case wentElsewhere
    case finished
    case gaveUp
}

/// Progress detection by comparing two snapshots. Pure, so it is table-tested.
enum GuideProgress {
    enum Observation: Equatable, Sendable {
        /// A different app, window or web host. Any cue drawn before is stale.
        case stale
        case change(GuideChange)
        case elsewhere
        case none
    }

    private struct Key: Hashable { let source: ScreenSnapshot.Source; let path: [Int] }
    private static func key(_ e: ScreenSnapshot.Element) -> Key { Key(source: e.source, path: e.path) }

    static func sameWindow(_ old: ScreenSnapshot, _ new: ScreenSnapshot) -> Bool {
        old.pid == new.pid && old.bundle == new.bundle && old.window.id == new.window.id && old.host == new.host
    }

    /// Compare for one cue. `target` is the cue's control as read in `before`.
    static func observe(cue: GuideCue, before: ScreenSnapshot, after: ScreenSnapshot) -> Observation {
        guard sameWindow(before, after) else { return .stale }
        guard !before.windowOnly, !after.windowOnly else { return .none }
        let old = Dictionary(before.elements.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(after.elements.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        let added = new.filter { old[$0.key] == nil }.map { $0.value }
        let removed = old.filter { new[$0.key] == nil }.map { $0.value }
        let changed = new.filter { old[$0.key] != nil && old[$0.key] != $0.value }.map { $0.value }

        let item = cue.target.flatMap { before.element($0) }
        if let item {
            let k = key(item)
            // The same control, even if its siblings shifted its place in the tree.
            let here = new[k].flatMap { $0.role == item.role && $0.label == item.label ? $0 : nil }
            let moved = item.label.isEmpty ? nil : after.elements.first { $0.role == item.role && $0.label == item.label }
            if let now = here ?? moved {
                if now.enabled != item.enabled { return .change(.changed) }
                let menuLike = added.contains { $0.role == .menu || $0.role == .item }
                let near = added.filter { $0.frame.insetBy(dx: -160, dy: -160).intersects(item.frame) }
                if (menuLike && !near.isEmpty) || near.count >= 2 { return .change(.opened) }
                if now.focused && !item.focused { return .change(.focusMoved) }
                // The target is untouched. Only a clear change elsewhere means the learner went another way.
                let otherFocus = after.elements.first(where: \.focused).map(key)
                let wasFocus = before.elements.first(where: \.focused).map(key)
                if let otherFocus, otherFocus != wasFocus, otherFocus != key(now) { return .elsewhere }
                if added.count + removed.count + changed.count >= 3 { return .elsewhere }
                return .none
            }
            // Same place and kind, new name: it changed. Otherwise it is gone. A partial read cannot prove absence.
            if new[k]?.role == item.role && after.elements.count == before.elements.count { return .change(.changed) }
            if !after.partial { return .change(.gone) }
            return .none
        }
        // A spoken step has no control. Any clear change counts, a window change is handled above.
        if cue.expectation == .windowChanges { return .none }
        return added.count + removed.count + changed.count >= 2 ? .change(.screenChanged) : .none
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
            // Never keep pointing at a control in a window that is no longer there.
            let sameApp = before.pid == snapshot.pid && before.bundle == snapshot.bundle && before.window.id != snapshot.window.id
            withdraw()
            if cue.expectation == .windowChanges && sameApp {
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

    /// "Do it for me". The step goes to the normal agent loop with its normal
    /// checks, review cards and verification. This struct only notes the fact.
    mutating func handOff() -> AgentStep? {
        guard status == .waiting, let cue = current else { return nil }
        status = .handedOff
        return cue.step
    }

    /// The executor's verdict. A verified step counts as taken. Anything else
    /// puts the cue back so the learner can still do it by hand.
    mutating func handOffDone(verified: Bool) {
        guard status == .handedOff, let cue = current else { return }
        if verified {
            record(cue, .screenChanged)
            withdraw()
        } else {
            status = .waiting
        }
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
            return current == nil ? .replan : .recheck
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
            guard let step = handOff() else { return .speak("There is no step to do yet.") }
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
