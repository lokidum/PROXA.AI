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

    /// A native control with a plain, risk free name, or a web control of the page a bundled pack owns. On such a
    /// page a label that names a consequential action (Share, Download) may bind only when the pack's file could
    /// name it (`PackWeb.vetted`), and is reviewed with that label on the card.
    private static func plain(_ item: ScreenSnapshot.Element, snapshot: ScreenSnapshot, web: AppPack?) -> Bool {
        if item.source == .web {
            // Only a plain press reaches a web control. A field, a double press and the rest stay refused.
            guard let web, item.role != .field, PackWeb.owns(web, bundle: snapshot.bundle, host: snapshot.host), item.labelRisk != .blocked else { return false }
            return !PackRisk.risky(item.label) || PackWeb.vetted(label: item.label, hosts: web.hosts)
        }
        return item.source == .ax && item.labelRisk == .read && !PackRisk.risky(item.label)
    }

    /// `slots` hold the words the person said, by slot name. A pack never holds text to type. `web` is the bundled
    /// pack that owns the web page in this snapshot, from `PackWeb.trustedPack`, and is nil for a native window. A
    /// web control binds only when it is given and is that same pack's own page, so no other page can be pressed.
    static func step(_ stored: AppPack.Step, in snapshot: ScreenSnapshot, slots: [String: String], web: AppPack? = nil) -> Outcome {
        guard !snapshot.partial, !snapshot.windowOnly else { return .failure("I can’t see this window well enough to follow the recipe.") }
        func index(role: ScreenSnapshot.Role, names: [String], web: AppPack? = nil) -> Int? {
            let wanted = Set(names.map(fold))
            let matches = snapshot.elements.indices.filter {
                snapshot.elements[$0].role == role && wanted.contains(fold(snapshot.elements[$0].label))
            }
            guard matches.count == 1, let found = matches.first else { return nil }
            let item = snapshot.elements[found]
            guard item.enabled, plain(item, snapshot: snapshot, web: web) else { return nil }
            return found
        }
        let first = stored.label ?? ""
        do {
            switch stored.op {
            case "press", "doublePress":
                guard let role = stored.role.flatMap(ScreenSnapshot.Role.init(rawValue:)), PackPolicy.pressRoles.contains(role.rawValue),
                      let found = index(role: role, names: [first] + (stored.alternates ?? []), web: stored.op == "press" ? web : nil) else { return .failure(notFound(first)) }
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

    /// The marker line on a review card for a recipe step. Fake approvals refuse. Only a recipe from a bundled,
    /// trusted pack is called the app's notes. Anything from the person's own or a downloaded file is "your notes
    /// file" (core/AppPack.swift, `userLines`), which is also the answer when the source is not known.
    static func reviewDetail(_ detail: String, bundled: Bool = false) -> String? {
        guard !AgentPlan.impersonates(detail), detail.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let source = bundled ? "From the app’s notes." : "From your notes file."
        return source + " Check before you continue.\n" + detail
    }

    /// True only when the whole pack entry that supplied the recipe (id, bundles, hosts, every recipe and note)
    /// equals the bundled one in the trusted table, which holds only the files that ship with Proxa, and the
    /// recipe is in it. A person's file that adds to a bundled pack changes the entry, so it is never bundled.
    static func bundled(_ recipe: AppPack.TypedRecipe, pack: AppPack, trusted: AppPacks) -> Bool {
        guard let id = pack.id, let own = trusted.pack(id: id), own == pack else { return false }
        return (own.typedRecipes ?? []).contains(recipe)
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
        case .finalCut: "final-cut-pro"
        case .iMovie: "imovie"
        case .resolve: nil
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

/// Which Canva flows run from the app's notes and which stay on the built in Swift code, and why. This is the honest
/// list: a flow is on the recipe path only when one or more plain presses do all of it. Anything that has to read a
/// value from the page, choose from a list by what it says, or type the person's own words stays on Swift, whatever
/// the legacy key says. A phrase never names a recipe from a file; this table is Swift's.
enum CanvaRoute {
    enum Route: Equatable, Sendable {
        /// One of the Canva pack's typed recipes, run through the agent when the legacy key is off.
        case recipe(String)
        /// Built in Swift, always.
        case swift
    }

    struct Entry: Equatable, Sendable {
        let flow: String
        let route: Route
        let why: String
    }

    static let table: [Entry] = [
        Entry(flow: "customise this template", route: .recipe(PackRoutes.canvaRecipeID(.customise)),
              why: "One press of a named button."),
        Entry(flow: "show canva text", route: .recipe(PackRoutes.canvaRecipeID(.text)),
              why: "One press of a named button."),
        Entry(flow: "add a heading", route: .recipe(PackRoutes.canvaRecipeID(.heading)),
              why: "One press of a named button."),
        Entry(flow: "add a text box", route: .recipe(PackRoutes.canvaRecipeID(.textBox)),
              why: "One press of a named button."),
        Entry(flow: "add a heading or text box saying some words", route: .swift,
              why: "The words are typed into the new box. A recipe never holds or types words, and a web field is never typed into from notes."),
        Entry(flow: "change canva text from one thing to another", route: .swift,
              why: "It has to read the text on the page to find the one place to change, and a recipe step cannot read a value."),
        Entry(flow: "download canva as a PNG or a PDF", route: .swift,
              why: "It has to choose a file type in a list and read the options that appear, which a recipe step cannot do."),
        Entry(flow: "download this canva design (run recipe)", route: .recipe("download-design"),
              why: "Share, Download, Download as plain presses, only by name, with a card on each press and a warning on the card. It takes whatever file type Canva has chosen and does not choose one."),
        Entry(flow: "move or resize an object in canva", route: .swift,
              why: "Inactive. The web snapshot holds no selectable canvas objects, so there is nothing to select or nudge.")
    ]

    /// The route for a Canva control phrase.
    static func route(_ control: CanvaControl) -> Route { .recipe(PackRoutes.canvaRecipeID(control)) }

    /// Every flow that stays on Swift, for the docs and the tests.
    static var swiftFlows: [Entry] { table.filter { $0.route == .swift } }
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
