import Foundation

/// Guide mode turns a planner's typed step into something to teach, never
/// something to do. Nothing in this file, or in the guide files beside it,
/// can press, type, send a key, open or choose a menu item. The cue only
/// names a control to point at, or words to say.

/// Where a cue's advice came from, in the order Proxa prefers.
enum GuideSource: Equatable, Sendable {
    case appPack(String)
    case manual(String)
    /// A line from the person's own pack file, never the app's notes.
    case userNotes
    /// The model's general knowledge. Not checked against this app.
    case unverified

    var label: String {
        switch self {
        case .appPack(let name): return "From the " + (AgentPlan.clean(name, limit: 60) ?? "app") + " notes"
        case .userNotes: return "From your notes"
        case .manual(let title): return "From the manual: " + (AgentPlan.clean(title, limit: 80) ?? "app help")
        case .unverified: return "Unverified: from general knowledge, not checked against this app"
        }
    }
    var verified: Bool { self != .unverified }
}

/// What should be different on screen once the learner has done the step.
enum GuideExpectation: Equatable, Sendable {
    case controlChanges, opens, focusMoves, windowChanges, screenChanges, anyChange

    var sentence: String {
        switch self {
        case .controlChanges: return "The control should react or change its name."
        case .opens: return "A menu or panel should open."
        case .focusMoves: return "The text cursor should land there."
        case .windowChanges: return "A new window should appear."
        case .screenChanges: return "The page or list should update."
        case .anyChange: return "The screen should change a little."
        }
    }
}

/// One teaching cue. `step` is the planner's proposal, kept only so the person
/// can say "do it for me", which hands that one step to the normal agent loop
/// with its normal checks. Guide mode itself never performs it.
struct GuideCue: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case point, say }

    let kind: Kind
    let step: AgentStep
    let target: ScreenSnapshot.ID?
    let role: ScreenSnapshot.Role?
    let label: String
    /// What a reference should mention for this cue to count as sourced: a label, a menu item or a shortcut.
    let topic: String
    let instruction: String
    let simple: String
    let explanation: String
    let expectation: GuideExpectation
    var source: GuideSource
    /// The real action this cue teaches (a press, a menu choice, typing, a scroll, a key), for "do it
    /// for me" only. A planner `point` becomes a `press` of the same control. Nil when nothing can be done.
    let act: AgentStep?
    /// False when a snapshot cannot show whether the learner succeeded (a toggle, a menu choice, a key).
    let observable: Bool
    /// The menu titles shown to the learner, for attribution.
    let path: [String]

    /// True when the step the cue teaches would act on the Mac if it were run.
    var actuating: Bool { GuidePlan.actuates((act ?? step).op) }
    /// A new app, not just a new window, is the expected result.
    var expectsApp: Bool { step.op == .open || step.op == .switchTo }

    func with(source: GuideSource) -> GuideCue {
        var copy = self
        copy.source = source
        return copy
    }
}

enum GuideProposal: Equatable, Sendable {
    case cue(GuideCue)
    case finished(String)
    case question(String)
    case refused
}

/// Facts only the native side can check. Without them an app name is never taught.
struct GuideFacts: Sendable {
    /// Lowercase names that resolved to an installed or running app through the existing resolver.
    var apps: Set<String> = []
}

enum GuidePlan {
    /// Every operation that would change something if it were performed.
    /// Guide mode maps each of these to a point or to words.
    static func actuates(_ op: AgentStep.Op) -> Bool {
        switch op {
        case .open, .quit, .hide, .switchTo, .moveWindow, .resizeWindow, .minimise, .zoomWindow, .fullScreen,
             .closeWindow, .nextWindow, .chooseWindow, .desktop, .missionControl, .moveToDisplay,
             .press, .doublePress, .secondaryPress, .drag, .menu, .scroll, .zoom, .pageZoom,
             .key, .type, .select, .clear, .selectObject, .moveObject, .resizeObject, .nudge,
             .findInApp, .findFile, .openFile, .revealInFinder, .searchWeb, .openURL, .openResult,
             .findOnPage, .undo, .choose:
            return true
        case .listApps, .hover, .point, .readPage, .read, .describeScreen, .readSelection, .lookupManual,
             .recallRoutine, .ask, .wait, .done:
            return false
        }
    }

    private static let noun: [ScreenSnapshot.Role: String] = [
        .button: "button", .menuButton: "menu button", .checkbox: "checkbox", .radio: "option", .tab: "tab",
        .popup: "pop-up menu", .slider: "slider", .field: "text field", .link: "link", .row: "row",
        .scrollArea: "scroll area", .menu: "menu", .item: "menu item"
    ]

    static func noun(_ role: ScreenSnapshot.Role) -> String { noun[role] ?? "control" }

    /// A short, plain description of what a control is for. Written here, not by a model.
    static func meaning(_ role: ScreenSnapshot.Role) -> String {
        switch role {
        case .button: return "It does one thing when you click it."
        case .menuButton, .popup: return "It opens a list of choices."
        case .checkbox: return "It switches an option on or off."
        case .radio: return "It picks one option from a group."
        case .tab: return "It switches to another section."
        case .slider: return "You drag it to change an amount."
        case .field: return "You type into it."
        case .link: return "It takes you to another page or place."
        case .row: return "It is an item in a list."
        case .scrollArea: return "It holds content that scrolls."
        case .menu, .item: return "It is part of a menu."
        }
    }

    private static func expectation(_ op: AgentStep.Op, role: ScreenSnapshot.Role?) -> GuideExpectation {
        switch op {
        case .menu, .key, .undo, .wait: return .anyChange
        case .open, .switchTo, .nextWindow: return .windowChanges
        case .type, .select, .clear: return .focusMoves
        case .scroll, .findInApp, .findOnPage: return .screenChanges
        default:
            switch role {
            case .menuButton?, .popup?, .menu?: return .opens
            case .field?: return .focusMoves
            case .link?, .scrollArea?: return .screenChanges
            case .some: return .controlChanges
            case nil: return .anyChange
            }
        }
    }

    /// A label from the screen, made safe to speak inside Proxa's own sentence: no quotes, short, one phrase,
    /// and never a sentence or a fake approval. Empty means "say the role instead".
    static func safeLabel(_ label: String) -> String {
        guard let clean = AgentPlan.clean(label, limit: 40) else { return "" }
        let words = clean.split(separator: " ")
        guard words.count <= 5, !clean.contains(where: { ".!?:;".contains($0) }) else { return "" }
        return clean
    }

    private static func phrase(_ label: String, role: ScreenSnapshot.Role) -> String {
        label.isEmpty ? "the highlighted " + noun(role) : "the “" + label + "” " + noun(role)
    }

    /// "cmd+shift+n" to "Command, Shift and N". Tokens are already validated by the step decoder.
    static func shortcut(_ text: String) -> String? {
        let names = ["cmd": "Command", "command": "Command", "shift": "Shift", "opt": "Option", "alt": "Option",
                     "option": "Option", "ctrl": "Control", "control": "Control"]
        let tokens = text.lowercased().split(whereSeparator: { "+ -".contains($0) }).map(String.init)
        guard (1...4).contains(tokens.count) else { return nil }
        let words = tokens.enumerated().map { index, token -> String in
            if let name = names[token], index < tokens.count - 1 { return name }
            return token.count == 1 ? token.uppercased() : token.prefix(1).uppercased() + token.dropFirst()
        }
        guard words.allSatisfy({ !$0.isEmpty && PackText.plain($0, limit: 24) }) else { return nil }
        if words.count == 1 { return words[0] }
        return words.dropLast().joined(separator: ", ") + " and " + words[words.count - 1]
    }

    private static func cue(_ kind: GuideCue.Kind, _ step: AgentStep, target: ScreenSnapshot.ID? = nil,
                            role: ScreenSnapshot.Role? = nil, label: String = "", topic: String = "", instruction: String,
                            simple: String, caution: String = "", act: AgentStep? = nil, observable: Bool = true,
                            path: [String] = [], suggested: Bool = false) -> GuideProposal {
        let expected = expectation(step.op, role: role)
        let note = caution.isEmpty ? "" : " " + caution
        let lead = suggested ? "Suggested: " : ""
        return .cue(GuideCue(kind: kind, step: step, target: target, role: role, label: label, topic: topic,
                             instruction: lead + instruction + note, simple: lead + simple,
                             explanation: lead + instruction + " " + expected.sentence + note,
                             expectation: expected, source: .unverified, act: act, observable: observable, path: path))
    }

    /// Change only the operation of a step, keeping its generation and arguments.
    static func rewrite(_ step: AgentStep, as op: AgentStep.Op) -> AgentStep? {
        guard let data = try? JSONEncoder().encode(step),
              var tuple = try? JSONSerialization.jsonObject(with: data) as? [Any], tuple.count >= 2 else { return nil }
        tuple[1] = op.rawValue
        guard let wire = try? JSONSerialization.data(withJSONObject: tuple) else { return nil }
        return try? AgentStep.decode(wire)
    }

    /// Interpret one planner step against the screen it was planned for.
    /// Control steps become a point at the control. Menu and key steps become
    /// spoken instructions. Anything else that acts is spoken or refused.
    /// Steps that need the agent loop as well as the guide: without it they are only pointed at, never run.
    static let pointerOps: Set<AgentStep.Op> = [.doublePress, .secondaryPress, .drag, .selectObject]

    static func interpret(_ step: AgentStep, in snapshot: ScreenSnapshot, goal: String = "",
                          facts: GuideFacts = GuideFacts(), pointerActs: Bool = false) -> GuideProposal {
        switch step.op {
        case .done:
            return .finished(AgentPlan.shown(step.text ?? "", as: .done))
        case .ask:
            let choices = step.arguments.compactMap { argument -> [String]? in
                if case .list(let list) = argument { return list }
                return nil
            }.first
            let question = (step.text ?? "") + (choices.map { " " + $0.joined(separator: " or ") + "?" } ?? "")
            return .question(AgentPlan.shown(question, as: .ask))
        case .press, .doublePress, .secondaryPress, .hover, .point, .read, .select, .clear, .selectObject,
             .type, .scroll, .drag, .moveObject, .resizeObject, .nudge:
            return control(step, in: snapshot, pointerActs: pointerActs)
        case .menu:
            return menu(step, in: snapshot)
        case .key:
            guard let keys = step.text.flatMap(shortcut) else { return .refused }
            return cue(.say, step, topic: step.text ?? "", instruction: "Press " + keys + " together.",
                       simple: "Press " + keys + ".", act: step, observable: false, suggested: true)
        case .undo:
            return cue(.say, step, topic: "cmd+z", instruction: "Press Command and Z to undo.",
                       simple: "Press Command and Z.", act: step, observable: false)
        case .open, .switchTo:
            // The name must have resolved to an installed or running app. Otherwise nothing is taught.
            guard let name = step.text.flatMap({ AgentPlan.clean($0, limit: 60) }),
                  facts.apps.contains(name.lowercased()) else { return .refused }
            let verb = step.op == .open ? "Open " : "Switch to "
            return cue(.say, step, topic: name, instruction: verb + name + ".", simple: verb + name + ".", act: step)
        case .nextWindow:
            return cue(.say, step, instruction: "Switch to this app’s next window.", simple: "Switch window.", act: step)
        case .findInApp, .findOnPage:
            // Free text from the model is shown only if the person's own words cover it.
            guard AgentPlan.grounded(step, goal: goal, snapshot: snapshot),
                  let words = step.text.flatMap({ AgentPlan.clean($0, limit: 80) }) else { return .refused }
            return cue(.say, step, instruction: "Use this app’s search and look for: " + words + ".",
                       simple: "Search for: " + words + ".", act: step)
        case .wait:
            return cue(.say, step, instruction: "Wait a moment for the screen to settle.", simple: "Wait a moment.")
        case .quit, .hide, .listApps, .moveWindow, .resizeWindow, .minimise, .zoomWindow, .fullScreen, .closeWindow,
             .chooseWindow, .desktop, .missionControl, .moveToDisplay, .zoom, .pageZoom, .findFile, .openFile,
             .revealInFinder, .searchWeb, .openURL, .openResult, .readPage, .describeScreen, .readSelection,
             .lookupManual, .recallRoutine, .choose:
            return .refused
        }
    }

    private static func control(_ step: AgentStep, in snapshot: ScreenSnapshot, pointerActs: Bool) -> GuideProposal {
        guard let index = step.target, step.generation == snapshot.generation,
              let item = snapshot.element(snapshot.id(index)), item.enabled else { return .refused }
        // A label the screen supplies never speaks in Proxa's voice: quotes are stripped, long or
        // sentence-like text and fake approvals fall back to the role.
        let label = safeLabel(item.label)
        let name = phrase(label, role: item.role)
        let direction: String = step.arguments.compactMap { argument -> String? in
            if case .word(let word) = argument, ["up", "down", "left", "right"].contains(word) { return word }
            return nil
        }.first ?? ""
        let verb: String, simple: String
        var act: AgentStep? = step
        // Pointer steps run from the guide only when the agent loop is on too. Otherwise they only point.
        if pointerOps.contains(step.op), !pointerActs { act = nil }
        switch step.op {
        case .doublePress: verb = "Double-click " + name + "."; simple = "Double-click the marked control."
        case .secondaryPress: verb = "Right-click " + name + "."; simple = "Right-click the marked control."
        case .hover: verb = "Move the pointer over " + name + "."; simple = "Move the pointer to the marker."; act = nil
        case .read: verb = "Look at " + name + "."; simple = "Look at the marker."; act = nil
        case .select: verb = "Select the text in " + name + "."; simple = "Select the text there."
        case .clear: verb = "Clear " + name + "."; simple = "Clear the marked field."
        case .selectObject: verb = "Select " + name + "."; simple = "Select the marked item."
        case .type:
            verb = "Click into " + name + ", then type what you need."
            simple = "Click into the marked field and type."
        case .scroll:
            verb = "Scroll" + (direction.isEmpty ? "" : " " + direction) + " in " + name + "."
            simple = "Scroll at the marker."
        case .drag: verb = "Drag " + name + " to where it needs to go."; simple = "Drag the marked control."
        case .moveObject, .nudge:
            verb = "Move " + name + (direction.isEmpty ? "" : " " + direction) + "."; simple = "Move the marked item."
        case .resizeObject: verb = "Resize " + name + "."; simple = "Resize the marked item."
        default:
            // A planner `point` in guide mode means "this is where to click". The action it teaches is a press.
            if step.op == .point { act = rewrite(step, as: .press) }
            switch item.role {
            case .field: verb = "Click into " + name + "."; simple = "Click into the marked field."
            case .slider: verb = "Adjust " + name + "."; simple = "Adjust the marked slider."
            default: verb = "Click " + name + "."; simple = "Click the marked control."
            }
        }
        let caution = item.labelRisk >= .consequential ? "Check this carefully before you click." : ""
        let hidden = [.checkbox, .radio, .slider].contains(item.role)
        return cue(.point, step, target: snapshot.id(index), role: item.role, label: label, topic: label, instruction: verb,
                   simple: simple, caution: caution, act: act, observable: !hidden)
    }

    /// How many leading titles of a menu path the live menu bar and any opened menu confirm.
    static func verifiedPrefix(_ titles: [String], in snapshot: ScreenSnapshot) -> Int {
        let live = Set(snapshot.elements.filter { $0.source == .menu && !$0.label.isEmpty }.map { $0.label.lowercased() })
        var count = 0
        for title in titles { if live.contains(title.lowercased()) { count += 1 } else { break } }
        return count
    }

    private static func menu(_ step: AgentStep, in snapshot: ScreenSnapshot) -> GuideProposal {
        let all = step.path.compactMap { AgentPlan.clean($0, limit: 48) }
        guard all.count == step.path.count, all.count >= 2 else { return .refused }
        // Only titles the screen itself confirms are spoken. The rest wait until the menu is open.
        let known = verifiedPrefix(all, in: snapshot)
        guard known >= 1, let bar = snapshot.elements.firstIndex(where: {
            $0.source == .menu && $0.enabled && $0.label.caseInsensitiveCompare(all[0]) == .orderedSame
        }) else { return .refused }
        let titles = Array(all.prefix(known))
        var line = "Open the " + titles[0] + " menu"
        for title in titles.dropFirst() { line += ", then choose " + title }
        line += "."
        return cue(.point, step, target: snapshot.id(bar), role: snapshot.elements[bar].role,
                   label: safeLabel(snapshot.elements[bar].label), topic: titles[titles.count - 1], instruction: line,
                   simple: "Open the " + titles[0] + " menu.", act: step, observable: false, path: titles)
    }
}
