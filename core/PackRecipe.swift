import Foundation

/// Binding one typed recipe step to a fresh screen, as an ordinary `AgentStep`. Nothing here acts: the step
/// then goes through the executor, which decides the risk, asks for a review card and verifies the effect.
/// Binding is as strict as a saved routine's: by role and exact label, exactly one control, native (not web
/// content), enabled and with a plain name.
enum PackRecipeBind {
    enum Outcome: Equatable {
        case step(AgentStep)
        case failure(String)
    }

    static func fold(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func notFound(_ label: String) -> String {
        "I couldn’t find one control called “" + (AgentPlan.clean(label, limit: 60) ?? "that") + "”."
    }

    /// `slots` hold the words the person said, by slot name. A pack never holds text to type.
    static func step(_ stored: AppPack.Step, in snapshot: ScreenSnapshot, slots: [String: String]) -> Outcome {
        guard !snapshot.partial, !snapshot.windowOnly else { return .failure("I can’t see this window well enough to follow the recipe.") }
        func index(role: ScreenSnapshot.Role, names: [String]) -> Int? {
            let wanted = Set(names.map(fold))
            let matches = snapshot.elements.indices.filter {
                snapshot.elements[$0].role == role && wanted.contains(fold(snapshot.elements[$0].label))
            }
            guard matches.count == 1, let found = matches.first else { return nil }
            let item = snapshot.elements[found]
            guard item.enabled, item.source == .ax, item.labelRisk == .read, !PackRisk.risky(item.label) else { return nil }
            return found
        }
        let first = stored.label ?? ""
        do {
            switch stored.op {
            case "press", "doublePress":
                guard let role = stored.role.flatMap(ScreenSnapshot.Role.init(rawValue:)), PackPolicy.pressRoles.contains(role.rawValue),
                      let found = index(role: role, names: [first] + (stored.alternates ?? [])) else { return .failure(notFound(first)) }
                return .step(try AgentStep.local(stored.op == "press" ? .press : .doublePress, [found], in: snapshot))
            case "menu":
                guard let path = stored.path else { return .failure("A menu step has no path.") }
                return .step(try AgentStep.local(.menu, [path], in: snapshot))
            case "key":
                guard let keys = stored.keys else { return .failure("A shortcut step has no keys.") }
                return .step(try AgentStep.local(.key, [keys], in: snapshot))
            case "type":
                guard let slot = stored.slot, PackPolicy.slots.contains(slot), let words = slots[slot], !words.isEmpty else {
                    return .failure("This recipe needs words from you.")
                }
                guard let found = index(role: .field, names: [first]) else { return .failure(notFound(first)) }
                return .step(try AgentStep.local(.type, [found, words], in: snapshot))
            case "wait":
                guard let seconds = stored.seconds else { return .failure("A wait step has no time.") }
                return .step(try AgentStep.local(.wait, [first, seconds], in: snapshot))
            case "openURL":
                guard let url = stored.url else { return .failure("A web step has no address.") }
                return .step(try AgentStep.local(.openURL, [url], in: snapshot))
            default:
                return .failure("That step type is not allowed.")
            }
        } catch {
            return .failure("That step could not be built safely.")
        }
    }
}

/// One run of a typed recipe, a step at a time. Pure: the caller reads the screen, binds, performs and tells the
/// person. Stop wins over everything. Every step is reviewed by the person (the executor treats a recipe step as
/// never grounded), and a step that cannot be bound uniquely or is not verified ends the run.
struct PackRecipeRun {
    enum Stop: Equatable {
        case unbound(Int), refused(Int), unverified(Int), cancelled, timeLimit
    }
    enum Next: Equatable {
        case step(Int), finished, stopped(Stop)
    }
    enum Action: Equatable {
        case perform(Int), end(String?)
    }

    let recipe: AppPack.TypedRecipe
    let slots: [String: String]
    private(set) var next: Next
    private(set) var verified = 0

    /// Nil when a slot the recipe needs is missing or empty.
    init?(_ recipe: AppPack.TypedRecipe, slots: [String: String] = [:], hosts: [String]) {
        guard recipe.problem(hosts: hosts) == nil,
              recipe.slotsNeeded.allSatisfy({ !(slots[$0] ?? "").isEmpty }) else { return nil }
        self.recipe = recipe
        self.slots = slots
        next = .step(0)
    }

    mutating func unbound() {
        guard case .step(let i) = next else { return }
        next = .stopped(.unbound(i))
    }

    mutating func performed(_ outcome: AgentOutcome) {
        guard case .step(let i) = next else { return }
        switch outcome {
        case .verified:
            verified += 1
            next = i + 1 < recipe.steps.count ? .step(i + 1) : .finished
        case .refused: next = .stopped(.refused(i))
        case .uncertain, .unverified: next = .stopped(.unverified(i))
        case .cancelled: next = .stopped(.cancelled)
        }
    }

    mutating func cancel() {
        switch next {
        case .stopped, .finished: return
        default: next = .stopped(.cancelled)
        }
    }

    /// The gate before every move. Not live ends it silently, a timeout ends it with the time line.
    mutating func action(live: Bool, timedOut: Bool) -> Action {
        if case .step(let i) = next {
            guard live else { next = .stopped(.cancelled); return .end(nil) }
            guard !timedOut else { next = .stopped(.timeLimit); return .end(message) }
            return .perform(i)
        }
        return .end(message)
    }

    var completed: Bool { next == .finished && verified == recipe.steps.count }

    var message: String? {
        switch next {
        case .finished: return "Recipe finished"
        case .stopped(.cancelled): return nil
        case .stopped(.timeLimit): return AgentStopReason.timeLimit.message
        case .stopped(.unbound(let i)): return "I couldn’t find the control for step \(i + 1), so I stopped"
        case .stopped(.refused(let i)): return "Step \(i + 1) wasn’t allowed here, so I stopped"
        case .stopped(.unverified(let i)): return "I couldn’t confirm step \(i + 1), so I stopped"
        case .step: return nil
        }
    }

    /// The marker line on a review card for a recipe step. Fake approvals refuse.
    static func reviewDetail(_ detail: String) -> String? {
        guard !AgentPlan.impersonates(detail), detail.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return "From the app’s notes. Check before you continue.\n" + detail
    }
}

/// The old fixed spoken phrases, and which recipe of which pack now stands behind each. A phrase never names a
/// recipe from a file: the table is Swift's, so a pack can fill a recipe in but cannot make a phrase run it.
enum PackRoutes {
    static func editorRecipeID(_ action: EditorTransport) -> String {
        switch action {
        case .play: "play"
        case .pause: "pause"
        case .toggle: "toggle-playback"
        case .nextFrame: "next-frame"
        case .previousFrame: "previous-frame"
        case .nextEdit: "next-edit"
        case .previousEdit: "previous-edit"
        case .goToIn: "go-to-in"
        case .goToOut: "go-to-out"
        }
    }

    /// The pack file that holds an editor's transport recipes.
    static func editorPackID(_ editor: EditorApp) -> String? {
        switch editor {
        case .premiere: "premiere-pro"
        case .capcut: "capcut"
        default: nil
        }
    }

    static func canvaRecipeID(_ control: CanvaControl) -> String {
        switch control {
        case .customise: "customise-template"
        case .text: "show-text"
        case .heading: "add-heading"
        case .textBox: "add-text-box"
        }
    }

    /// The recipe for a transport phrase in this editor, or nil when the editor has no pack or no such recipe
    /// (the older code then handles it).
    static func recipe(_ action: EditorTransport, editor: EditorApp, in packs: AppPacks) -> (pack: AppPack, recipe: AppPack.TypedRecipe)? {
        guard let id = editorPackID(editor), let pack = packs.pack(id: id), pack.isValid,
              let recipe = pack.typedRecipe(id: editorRecipeID(action)) else { return nil }
        return (pack, recipe)
    }

    static func recipe(_ control: CanvaControl, in packs: AppPacks) -> (pack: AppPack, recipe: AppPack.TypedRecipe)? {
        guard let pack = packs.pack(id: "canva"), pack.isValid, let recipe = pack.typedRecipe(id: canvaRecipeID(control)) else { return nil }
        return (pack, recipe)
    }

    /// The one recipe of this pack that the spoken name picks, by exact normalised goal or alias, and that
    /// needs no words from the person. Two matches, or none, give nil.
    static func named(_ spoken: String, in pack: AppPack) -> AppPack.TypedRecipe? {
        let query = PackText.normalised(spoken)
        guard !query.isEmpty else { return nil }
        let found = (pack.typedRecipes ?? []).filter { recipe in
            recipe.slotsNeeded.isEmpty && ([recipe.goal] + recipe.aliases).map(PackText.normalised).contains(query)
        }
        return found.count == 1 ? found[0] : nil
    }
}

/// "Proxa, reload packs" and "Proxa, run recipe <name>". Whole, addressed phrases only.
enum PackCommand: Equatable {
    case reload
    case run(String)

    static func parse(_ raw: String) -> PackCommand? {
        guard raw.utf8.count <= 120, raw.utf8.allSatisfy({ (32...126).contains($0) }), Drive.validWake(raw),
              let command = Drive.addressed(raw) else { return nil }
        var phrase = Command.normal(command)
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        if ["reload packs", "reload the packs", "reload app notes", "reload my packs"].contains(phrase) { return .reload }
        if phrase.hasPrefix("run recipe ") {
            let name = String(phrase.dropFirst("run recipe ".count))
            guard (1...80).contains(name.utf8.count), PackText.normalised(name).split(separator: " ").count >= 2 else { return nil }
            return .run(name)
        }
        return nil
    }
}
