import Foundation

/// A saved multi-step task. Steps hold control labels, never indexes or coordinates, so a replay
/// must find each control again on a fresh snapshot.
struct Routine: Codable, Equatable {
    struct Step: Codable, Equatable {
        var op: String
        /// "role:label" as written by `Routine.target(label:role:)`.
        var target: String?
        var text: String?
        var words: [String]
        /// Set when the target is content (a row, link or item) whose text was not kept. A replay of such a
        /// step cannot find its control by name, so it always needs a person to confirm it.
        var reviewFirst: Bool? = nil
    }

    typealias Turn = (op: AgentStep.Op, target: String?, text: String?, words: [String])

    var name: String
    var bundle: String?
    var host: String?
    var created: Date
    var steps: [Step]

    static let maxSteps = 12
    static let maxText = 2000

    /// Only these seven ops can ever be stored. Typed text is never stored: a type step keeps its target
    /// and a replay must ask for the text.
    static let allowed: Set<AgentStep.Op> = [.press, .doublePress, .select, .scroll, .menu, .wait, .type]
    /// These make the whole recording refuse, because a replay of them is consequential in nature.
    /// Every other op outside `allowed` (undo, done, ask, open, hide and so on) is silently dropped.
    private static let refused: Set<AgentStep.Op> = [
        .quit, .closeWindow, .key, .openURL, .openFile, .clear, .drag, .moveObject, .resizeObject
    ]

    static func target(label: String, role: ScreenSnapshot.Role) -> String { role.rawValue + ":" + label }

    /// Rows, links and items hold content, such as a person's name in a list or a page title, not a control name.
    static let contentRoles: Set<ScreenSnapshot.Role> = [.row, .link, .item]

    private static func parts(_ target: String) -> (role: ScreenSnapshot.Role, label: String)? {
        guard let colon = target.firstIndex(of: ":"),
              let role = ScreenSnapshot.Role(rawValue: String(target[..<colon])) else { return nil }
        return (role, String(target[target.index(after: colon)...]))
    }

    private static func plainText(_ text: String, limit: Int) -> Bool {
        PackText.plain(text, limit: limit) && !PackRisk.risky(text)
    }

    static func validName(_ name: String) -> Bool {
        (1...60).contains(name.utf8.count) && PackText.plain(name, limit: 60) &&
            name == name.trimmingCharacters(in: .whitespaces) &&
            name.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " }
    }

    /// The same rules as `record`, applied to stored data.
    var isValid: Bool {
        guard Self.validName(name), (1...Self.maxSteps).contains(steps.count),
              bundle.map({ !$0.isEmpty && PackText.plain($0, limit: 255) }) ?? true,
              host.map({ !$0.isEmpty && PackText.plain($0, limit: 253) }) ?? true else { return false }
        for step in steps {
            guard let op = AgentStep.Op(rawValue: step.op), Self.allowed.contains(op), step.text == nil else { return false }
            if let target = step.target {
                guard target.utf8.count <= 200, PackText.plain(target, limit: 200),
                      let split = Self.parts(target), Self.plainText(split.label, limit: 96) || split.label.isEmpty
                else { return false }
            }
            if op == .menu {
                guard (2...6).contains(step.words.count),
                      step.words.allSatisfy({ !$0.isEmpty && Self.plainText($0, limit: 96) }) else { return false }
            } else if !step.words.isEmpty { return false }
        }
        return true
    }

    /// Words are menu titles for a menu step. Returns nil when the routine cannot be stored safely.
    static func record(name: String, bundle: String?, host: String?, created: Date = Date(),
                       turns: [Turn]) -> Routine? {
        guard !turns.isEmpty, turns.count <= maxSteps, validName(name) else { return nil }
        var steps = [Step]()
        for turn in turns {
            if refused.contains(turn.op) { return nil }
            guard allowed.contains(turn.op) else { continue }
            if let text = turn.text, text.utf8.count > maxText { return nil }
            steps.append(Step(op: turn.op.rawValue, target: turn.target, text: nil,
                              words: turn.op == .menu ? turn.words : []))
        }
        let routine = Routine(name: name, bundle: bundle, host: host, created: created, steps: steps)
        guard routine.isValid else { return nil }
        // Validated with the full labels above, then the labels of content roles are dropped before storing.
        var kept = routine
        for index in kept.steps.indices {
            guard let target = kept.steps[index].target, let split = parts(target), contentRoles.contains(split.role) else { continue }
            kept.steps[index].target = split.role.rawValue + ":"
            kept.steps[index].reviewFirst = true
        }
        return kept.isValid ? kept : nil
    }

    /// The index of the one element with this role and exact label, or nil. Nil too when the snapshot is
    /// partial, there are zero or several matches (disabled ones count), or the match is disabled, not
    /// from the accessibility tree, or risky. The index is into `snapshot.elements`.
    func resolve(_ step: Step, in snapshot: ScreenSnapshot) -> Int? {
        guard !snapshot.partial, let target = step.target, let split = Self.parts(target),
              !split.label.isEmpty else { return nil }
        let matches = snapshot.elements.indices.filter {
            snapshot.elements[$0].role == split.role && snapshot.elements[$0].label == split.label
        }
        guard matches.count == 1, let index = matches.first else { return nil }
        let item = snapshot.elements[index]
        guard item.enabled, item.source == .ax, item.labelRisk == .read, !PackRisk.risky(item.label) else { return nil }
        return index
    }
}

/// Saved routines. Names are unique ignoring case and spacing.
struct RoutineBook: Codable, Equatable {
    var routines: [Routine] = []

    static let maxRoutines = 100
    static let maxBytes = 512 * 1024

    private func index(of name: String) -> Int? {
        let key = PackText.normalised(name)
        return routines.firstIndex { PackText.normalised($0.name) == key }
    }

    /// False when the routine is invalid, cannot be replayed in full, the name is taken, or the book is full.
    mutating func save(_ routine: Routine) -> Bool {
        guard routine.isValid, RoutineMatch.saveProblem(routine) == nil, routines.count < Self.maxRoutines,
              index(of: routine.name) == nil else { return false }
        routines.append(routine)
        return true
    }

    mutating func remove(named name: String) -> Bool {
        guard let at = index(of: name) else { return false }
        routines.remove(at: at)
        return true
    }

    /// Normalised exact match on the whole spoken name only.
    func find(_ spoken: String) -> Routine? { index(of: spoken).map { routines[$0] } }

    static func decode(_ data: Data) -> RoutineBook? {
        guard data.count <= maxBytes, let book = try? JSONDecoder().decode(RoutineBook.self, from: data),
              book.routines.count <= maxRoutines, book.routines.allSatisfy({ $0.isValid }),
              Set(book.routines.map { PackText.normalised($0.name) }).count == book.routines.count else { return nil }
        return book
    }
}
