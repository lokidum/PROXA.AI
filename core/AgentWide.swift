import Foundation

/// Wider native actions for the plan loop, behind one UserDefaults key that is
/// off by default (`proxa.agent.act.wide`). Every decision that can be made
/// from values lives here so the native code stays thin glue. Nothing here
/// acts, reads the screen or decodes model output into authority. Nothing here
/// lowers a tier: with the key off `assess` is exactly `RiskTier.assess` and
/// `dispatchable` is exactly today's native preparation.
///
/// In this first version every new press, menu path, shortcut and typing step
/// is reviewed: it runs only after the person clicks Continue on the card.
enum AgentWide {
    static let flag = "proxa.agent.act.wide"
    /// The longest text a wide typing step may insert, in UTF-16 units. The
    /// field's whole value before and after must also stay within 1,024 UTF-8
    /// bytes (the checked write path, AgentField.Edit.safe).
    static let textLimit = 1000
    static let fieldByteLimit = 1024
    /// A wide review card shows the full text, so it may be longer than 240.
    static let reviewLimit = 1400

    /// Fixed local wording for outcomes. Never model or screen text.
    static let pressedNoChange = "I pressed it but could not see a change"
    static let chosenNoChange = "I chose it but could not see a change"
    static let shortcutNoChange = "I used the shortcut but could not see a change"
    static let typedNoChange = "I typed it but could not read it back"
    static let noUndo = "That step has no undo I can check, so I left it as it is"
    static let typedUndoUnavailable = "I can’t safely remove typed text yet, so I left it as it is"
    static let englishOnly = "I can only do that in English apps for now"
    static let openedMenu = "I opened the pop-up menu but cannot choose in it yet, so I closed it"

    enum Decision: Equatable, Sendable {
        case refuse
        /// Today's path, unchanged by the key.
        case today
        /// Runs only after the person clicks Continue. `consequential` is said on the card.
        case review(consequential: Bool)
    }

    static let consequentialBundles: Set<String> = ["com.apple.mail", "com.apple.ichat", "com.apple.messages",
                                                    "com.apple.mobilesms"]

    /// Apps no wide step acts in, on top of DirectControl.isProtected (which
    /// today's paths keep using unchanged). Lowercased fragments of the bundle.
    private static let refusedApps = ["com.apple.automator", "com.apple.shortcuts", "scripteditor", "com.apple.dt.xcode",
                                      "com.apple.diskutility", "com.apple.activitymonitor", "com.apple.console",
                                      "com.apple.migrateassistant", "keychain", "com.apple.passwords", "password",
                                      "systempreferences", "systemsettings", "terminal", "iterm", "warp", "alacritty",
                                      "kitty", "hyper", "ghostty", "wezterm", "tabby", "termius"]

    static func refusedApp(_ bundle: String) -> Bool {
        let key = bundle.lowercased()
        return DirectControl.isProtected(bundle) || refusedApps.contains { key.contains($0) }
    }

    /// Words that make a wide step consequential on top of RiskTier and PackRisk.
    private static let consequentialWords: Set<String> = [
        "run", "push", "archive", "get", "accept", "agree", "call", "join", "download", "duplicate", "clear",
        "reset", "restore", "sleep", "restart", "eject", "format", "erase", "empty", "merge", "revert",
        "unsubscribe", "block", "report"]

    static func consequentialWording(_ text: String) -> Bool {
        if RiskTier.label(text) >= .consequential || PackRisk.risky(text) { return true }
        let words = PackText.normalised(text).split(separator: " ").map(String.init)
        if words.joined(separator: " ").contains("shut down") || words.contains("shutdown") { return true }
        return words.contains { word in
            consequentialWords.contains(word) || (word.hasSuffix("s") && consequentialWords.contains(String(word.dropLast())))
        }
    }

    /// Every wide step needs an English interface: the app's chosen
    /// localisation is English and its menu bar has File and Edit.
    static func english(localisation: String?, menuTitles: [String]) -> Bool {
        guard let localisation, localisation.lowercased().hasPrefix("en") else { return false }
        return menuTitles.contains("File") && menuTitles.contains("Edit")
    }

    /// Word stems a wide step refuses on top of RiskTier's blocked words, so a
    /// plural or compound ("Passwords", "Keychains", "Payments") cannot slip past.
    private static let sensitiveStems = ["password", "passkey", "passcode", "keychain", "payment", "wallet",
                                         "creditcard", "banking", "checkout", "applepay", "paypal"]

    static func sensitive(_ text: String) -> Bool {
        if RiskTier.label(text) == .blocked { return true }
        let words = PackText.normalised(text).split(separator: " ").map(String.init)
        let joined = words.joined()
        return sensitiveStems.contains { stem in joined.contains(stem) || words.contains { $0.hasPrefix(stem) } }
    }

    // MARK: Press

    /// The native roles a wide press may target. Web content never qualifies.
    /// Links are refused in this version: a link can open a page, an app or a download.
    static let pressRoles: Set<String> = ["AXButton", "AXRadioButton", "AXCheckBox", "AXTab", "AXPopUpButton",
                                          "AXDisclosureTriangle"]

    /// What the native resolver read live for the control the planner chose.
    struct Control: Equatable, Sendable {
        var role: String
        var subrole = ""
        /// The masked label the snapshot holds for the chosen element.
        var label: String
        /// Every live name (title, description, help, and a text value), unmasked.
        var labels: [String]
        var enabled = true
        var web = false
        var secure = false
        /// A sheet is attached to the bound window, so the control is behind it.
        var sheet = false
        var ownApp = false
        var protectedApp = false
        /// Other controls in the snapshot with the same role and label.
        var twins = 0
        /// `.consequential` in Mail or Messages or from vision, `.blocked` for anything refused.
        var context: RiskTier = .read
    }

    /// The opposite label today's verified navigation press expects. Shared
    /// with the executor so the key never changes what it accepts.
    static let navigationOpposite = ["back": "Forward", "forward": "Back",
                                     "show sidebar": "Hide Sidebar", "hide sidebar": "Show Sidebar"]

    /// The roles a press by number may target: the wide ones, and a link or a menu button. A numbered press is
    /// only ever for the control the person named by its badge (core/NumberOverlay.swift).
    static let numberedRoles: Set<String> = pressRoles.union(["AXLink", "AXMenuButton"])

    /// `numbered` is a press the person named by number. It allows the two extra roles, a control with no name
    /// (always reviewed, since nothing says what it does) and twins (the badge, not the name, picked it). Web
    /// content qualifies only with `web`, which the native code sets from its own switch. A numbered press
    /// in web content is always reviewed.
    /// `packWeb` is a press from a bundled pack's recipe on that pack's own web page (core/PackWeb.swift). It allows a
    /// web control (and only a web control, in the plain press roles, with a name) and is always reviewed.
    static func press(_ c: Control, numbered: Bool = false, web: Bool = false, packWeb: Bool = false) -> Decision {
        // Today's eligibility first, so the key never changes a press that runs today.
        if !((numbered || packWeb) && c.web), DirectControl.canPress(role: c.role, labels: c.labels) { return .today }
        let roles = numbered ? numberedRoles : pressRoles
        let named = !c.label.isEmpty
        let webAllowed = packWeb ? (c.web && named) : (!c.web || (numbered && web))
        guard roles.contains(c.role), c.enabled, webAllowed, !c.secure, !c.sheet, !c.ownApp,
              !c.protectedApp, !c.subrole.contains("Secure"), c.context != .blocked, named || numbered,
              !named || AgentPlan.clean(c.label, limit: 96) == c.label, !named || c.labels.contains(c.label),
              !c.labels.contains(where: sensitive) else { return .refuse }
        let wording = c.labels.contains(where: consequentialWording) || (packWeb && c.labels.contains(where: PackWeb.consequentialLabel))
        var careful = wording || c.context >= .consequential || packWeb
        if numbered {
            // An allow-list, not a blocklist: only what NumberOverlay.plainAllowed names skips the card.
            careful = careful || c.web || !NumberOverlay.plainAllowed(axRole: c.role, label: c.label)
        } else {
            careful = careful || c.twins > 0
        }
        return .review(consequential: careful)
    }

    static func roleName(_ role: String) -> String {
        switch role {
        case "AXRadioButton": return "option"
        case "AXCheckBox": return "checkbox"
        case "AXLink": return "link"
        case "AXMenuButton": return "menu button"
        case "AXTab": return "tab"
        case "AXPopUpButton": return "pop-up menu"
        case "AXDisclosureTriangle": return "disclosure triangle"
        default: return "button"
        }
    }

    private static let warning = " This may send, delete or change something that cannot be undone."

    /// The exact target read back on the card, with any other name the control
    /// carries (description, help) and the selection line when there is one.
    /// Nil when anything cannot be shown safely.
    /// `host` is the live page host of a web press from a pack. It is read by Swift, never from the pack, and it is
    /// shown on the card. `savesFile` adds that the press saves a file.
    static func pressDetail(app: String, role: String, label: String, labels: [String] = [],
                            selection: String? = nil, consequential: Bool, number: Int? = nil,
                            host: String? = nil, savesFile: Bool = false) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        var text: String
        if label.isEmpty, let number {
            // A control with no name: the card says so, and that the person chose it by its number.
            text = "Press the unnamed \(roleName(role)) numbered \(number) in \(owner)."
        } else {
            guard let name = AgentPlan.clean(label, limit: 60), name == label else { return nil }
            text = "Press the \(roleName(role)) “\(name)” in \(owner)"
            if let host {
                guard PackWeb.asciiHost(host), host.utf8.count <= 80 else { return nil }
                text += " on \(host)"
            }
            text += "."
            if let number { text += " You chose number \(number)." }
        }
        var others = [String]()
        for other in labels where other != label && !others.contains(other) {
            guard let clean = AgentPlan.clean(other, limit: 120), clean == other else { return nil }
            others.append(clean)
        }
        if !others.isEmpty { text += " It is also described as " + others.map { "“\($0)”" }.joined(separator: " and ") + "." }
        if let selection { text += " " + selection }
        if savesFile { text += " This saves a file to your Mac." }
        text += consequential ? warning : " I will check that something changed."
        return text.count <= 600 && !AgentPlan.impersonates(text) ? text : nil
    }

    // MARK: Selection

    static let unreadSelection = "This acts on whatever is selected."

    /// One line about what a menu path, shortcut or Finder press acts on.
    /// Names are masked like labels; nil names means the selection could not be read.
    static func selectionLine(count: Int?, names: [String]) -> String {
        guard let count else { return unreadSelection }
        if count == 0 { return "Nothing is selected." }
        let shown = names.prefix(2).map { ScreenSnapshot.mask($0) }.map { $0.isEmpty ? "an item" : "“\($0)”" }
        let noun = count == 1 ? "1 item" : "\(count) items"
        guard !shown.isEmpty else { return "Selected: \(noun)." }
        return "Selected: \(noun), " + shown.joined(separator: ", ") + (count > shown.count ? " and others." : ".")
    }

    /// The selection a card was built on, compared again just before dispatch.
    /// Unreadable at both times passes (the card said so); any other difference refuses.
    struct Selection: Equatable, Sendable {
        var count: Int?
        var names: [String] = []
        var line: String { AgentWide.selectionLine(count: count, names: names) }
    }

    static func selectionUnchanged(_ card: Selection, _ now: Selection) -> Bool { card == now }

    /// The card's decision again on a fresh read, just before the press.
    static func pressUnchanged(card: Control, now: Control, numbered: Bool = false, web: Bool = false, packWeb: Bool = false) -> Bool {
        card == now && press(now, numbered: numbered, web: web, packWeb: packWeb) == press(card, numbered: numbered, web: web, packWeb: packWeb)
    }

    // MARK: Observed effects

    /// One reading of what a press, menu choice or shortcut can change. Nil in
    /// any field means it could not be read, and an unknown field never counts.
    /// Field contents are never part of it.
    struct Observation: Equatable, Sendable {
        /// The bound app is still frontmost. When it is not, nothing counts.
        var front = true
        /// The target control still exists.
        var present: Bool?
        var label: String?
        /// The control's own state, such as a checkbox's 0 or 1 or a pop-up's title.
        var value: String?
        var enabled: Bool?
        /// A menu item's checkmark.
        var mark: String?
        /// The bound window still exists.
        var bound: Bool?
        /// Windows of the same app.
        var windows: Int?
        /// Sheets and popovers attached to the bound window.
        var sheets: Int?
        var popovers: Int?
        /// A menu attached to the target (a pop-up's list) is open.
        var menuOpen: Bool?
        /// The focused element, and whether it is inside the bound window.
        var focus: Int?
        var focusInside: Bool?
        /// The target's frame, as text, for a drag, a move or a nudge. Never a content value.
        var moved: String?
        /// Which rows are selected, as a process-local hash. Never a name.
        var picked: String?
    }

    enum Effect: String, Sendable {
        case gone, value, label, enabled, mark, closed, windows, sheet, popover, focus, menu, moved, selection
    }

    private static func changed<T: Equatable>(_ a: T?, _ b: T?) -> Bool {
        guard let a, let b else { return false }
        return a != b
    }

    /// Evidence tied to the target control or the bound window only. A window
    /// title change, focus leaving the window or app, an unread value or a
    /// notification from elsewhere in the app is never evidence.
    static func effect(_ before: Observation, _ after: Observation) -> Effect? {
        guard before.front, after.front else { return nil }
        if before.present == true, after.present == false { return .gone }
        if before.present == true, after.present == true {
            if changed(before.value, after.value) { return .value }
            if changed(before.label, after.label) { return .label }
            if changed(before.enabled, after.enabled) { return .enabled }
            if changed(before.mark, after.mark) { return .mark }
            if changed(before.menuOpen, after.menuOpen) { return .menu }
        }
        if before.bound == true, after.bound == false { return .closed }
        if let a = before.windows, let b = after.windows, b > a { return .windows }
        if changed(before.sheets, after.sheets) { return .sheet }
        if changed(before.popovers, after.popovers) { return .popover }
        if before.present != false, after.present != false {
            if changed(before.moved, after.moved) { return .moved }
            if changed(before.picked, after.picked) { return .selection }
        }
        if after.focusInside == true, before.focus != nil, changed(before.focus, after.focus) { return .focus }
        return nil
    }

    enum Verdict: Equatable, Sendable { case effect(Effect), none, cancelled }

    /// About 1.2 seconds in all. Observation only: nothing is retried.
    static let delays: [Duration] = [.milliseconds(90), .milliseconds(160), .milliseconds(240),
                                     .milliseconds(320), .milliseconds(400)]

    /// The bounded wait after one dispatch. Stops sampling as soon as `live`
    /// fails or the sleep is cancelled. A nil sample (a read failed) is skipped,
    /// never evidence. `close`, when given, runs exactly once on every outcome,
    /// so no menu or pop-up list Proxa opened is left open after success,
    /// failure or Stop.
    @MainActor static func verify(before: Observation, delays: [Duration] = delays,
                                  live: () -> Bool, sleep: (Duration) async -> Bool,
                                  sample: () async -> Observation?, close: (() -> Void)? = nil) async -> Verdict {
        var verdict = Verdict.none
        for delay in delays {
            guard live(), await sleep(delay), live() else { verdict = .cancelled; break }
            let after = await sample()
            guard live() else { verdict = .cancelled; break }
            guard let after else { continue }
            if let found = effect(before, after) { verdict = .effect(found); break }
        }
        close?()
        return verdict
    }

    /// What a wide press reports. A pop-up press whose only effect was opening
    /// its list is not success: the list is closed and the step says so.
    static func pressOutcome(role: String, verdict: Verdict) -> Verdict {
        if role == "AXPopUpButton", verdict == .effect(.menu) { return .none }
        return verdict
    }

    // MARK: Menu paths

    /// A menu as a value, for tests and stand-ins. The native resolver walks
    /// only the requested branch with the same rules (SnapshotMenu.resolve).
    struct MenuNode: Equatable, Sendable {
        var title: String
        var enabled = true
        var hidden = false
        var children: [MenuNode] = []
        var mark: String? = nil
    }

    /// Titles a wide path never goes through: lists of other apps, services,
    /// sharing targets and recent items act on things the card cannot show.
    private static let refusedMenus: Set<String> = ["services", "share", "open with", "open recent"]

    private static func bare(_ title: String) -> String {
        title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .…"))
    }

    /// 2 to 6 plain, unmasked titles, never the Apple menu, a recent items list,
    /// Services, Share or Open With.
    static func menuTitlesValid(_ path: [String]) -> Bool {
        guard (2...6).contains(path.count), let first = path.first, bare(first) != "apple", first != "\u{F8FF}" else { return false }
        return path.allSatisfy { title in
            !title.isEmpty && title.utf8.count <= 96 && ScreenSnapshot.mask(title) == title &&
                PackText.plain(title, limit: 96) && !title.lowercased().contains("recent") &&
                !refusedMenus.contains(bare(title))
        }
    }

    /// A menu item may be the leaf only when nothing says it opens a submenu,
    /// including a lazily built one that has no children yet.
    static func menuLeaf(attributes: [String], children: Int, title: String) -> Bool {
        guard children == 0, !attributes.contains("AXSubmenu"), !attributes.contains("AXMenuItemSubmenu") else { return false }
        let tail = title.trimmingCharacters(in: .whitespaces).last
        return !["▸", "▶", "►", "›", ">"].contains(tail)
    }

    /// Exact titles, enabled and visible at each level, unique among siblings,
    /// and a leaf with no submenu. Returns the index at each level.
    static func resolve(_ path: [String], in bar: [MenuNode]) -> [Int]? {
        guard menuTitlesValid(path) else { return nil }
        var level = bar
        var indices = [Int]()
        for (depth, title) in path.enumerated() {
            let matches = level.indices.filter { level[$0].title == title }
            guard matches.count == 1, let index = matches.first, level[index].enabled, !level[index].hidden else { return nil }
            indices.append(index)
            let node = level[index]
            if depth == path.count - 1 { return node.children.isEmpty ? indices : nil }
            guard !node.children.isEmpty else { return nil }
            level = node.children
        }
        return nil
    }

    /// Today's reviewed View toggle, the only menu path that runs with the key off.
    static func viewInverse(_ path: [String]) -> [String]? {
        guard path.count == 2, path.first == "View" else { return nil }
        for name in ["Sidebar", "Toolbar", "Status Bar", "Path Bar", "Tab Bar"] {
            if path[1] == "Show " + name { return ["View", "Hide " + name] }
            if path[1] == "Hide " + name { return ["View", "Show " + name] }
        }
        return nil
    }

    /// Apple-signed apps and apps with a built-in pack only. Blocked wording on
    /// any title refuses; consequential or pack-risky wording says so on the card.
    static func menu(_ path: [String], appleSigned: Bool, builtInPack: Bool) -> Decision {
        if viewInverse(path) != nil { return .today }
        guard menuTitlesValid(path), appleSigned || builtInPack,
              !path.contains(where: sensitive) else { return .refuse }
        return .review(consequential: path.contains(where: consequentialWording))
    }

    /// Menu items that cut a clip in a project. They are undone with Command Z, and the card says so. The list is
    /// Swift's own; a pack cannot add to it.
    static let projectEdits: Set<String> = ["split clip", "blade"]

    static func projectEdit(_ titles: [String]) -> Bool {
        guard let last = titles.last else { return false }
        return projectEdits.contains(PackText.normalised(last))
    }

    static func menuDetail(app: String, path: [String], selection: String = unreadSelection,
                           consequential: Bool) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        let titles = path.compactMap { AgentPlan.clean($0, limit: 96) }
        guard titles == path else { return nil }
        let edits = projectEdit(titles)
        let closing = edits ? " This changes your project. Press Command Z to undo it."
                            : (consequential ? warning : " I will check that something changed.")
        let text = "Choose " + ([owner] + titles).joined(separator: " › ") + " from the menu bar. " + selection + closing
        return text.count <= 600 && !AgentPlan.impersonates(text) ? text : nil
    }

    // MARK: Shortcuts

    struct ShortcutChoice: Equatable, Sendable {
        let canonical: String
        /// The pack's own description of what the shortcut does.
        let intent: String
    }

    /// Only a shortcut the app's built-in pack lists, written in canonical
    /// form, never a risky one, and listed under exactly one intent.
    static func shortcut(_ text: String?, pack: AppPack?) -> ShortcutChoice? {
        guard let text, let pack, pack.isValid, let canonical = Shortcut.canonical(text), canonical == text,
              !PackRisk.riskyShortcut(canonical) else { return nil }
        let intents = pack.shortcuts.filter { entry in
            Shortcut.canonical(entry.value) == canonical && AppPack.validIntent(entry.key) && PackRisk.promptSafe(entry.key)
        }.map(\.key)
        guard intents.count == 1, let intent = intents.first else { return nil }
        return ShortcutChoice(canonical: canonical, intent: intent)
    }

    /// The evidence RiskTier needs to stop blocking exactly these shortcuts and nothing else.
    static func shortcuts(_ pack: AppPack?, bundle: String) -> [String: Set<String>] {
        guard let pack, pack.bundles.contains(where: { $0.lowercased() == bundle.lowercased() }) else { return [:] }
        let keys = Set(pack.shortcuts.values.compactMap(Shortcut.canonical).filter { shortcut($0, pack: pack) != nil })
        return keys.isEmpty ? [:] : [bundle: keys]
    }

    static func shortcutDetail(app: String, pack: String, choice: ShortcutChoice,
                               selection: String = unreadSelection, menuTitle: String? = nil) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), let notes = AgentPlan.clean(pack, limit: 40),
              let intent = AgentPlan.clean(choice.intent, limit: 40) else { return nil }
        // The live menu item that owns the key, when the app has one, is what the card says will happen. The
        // notes' wording is only a fallback and is never shown for a key the app's own menu names differently.
        let does = menuTitle.flatMap { AgentPlan.clean($0, limit: 60) }
        let text: String
        if let does {
            text = "Press \(choice.canonical) in \(owner). The app's menu says it does: \(does). " + selection +
                " I will check that something changed."
        } else {
            text = "Press \(choice.canonical) in \(owner). The \(notes) notes say it does: \(intent). " + selection +
                " I will check that something changed."
        }
        return text.count <= 600 && !AgentPlan.impersonates(text) ? text : nil
    }

    /// True when a live menu item's key (its AXMenuItemCmdChar and AXMenuItemCmdModifiers bit mask) is this
    /// keystroke. The mask is the Carbon one: shift 1, option 2, control 4, and 8 when Command is NOT used.
    static func menuKeyMatches(char: String, mask: Int, stroke: Keystroke) -> Bool {
        // "+" and "=" are one key: Command and equals is what Zoom In shows as Command and plus.
        func same(_ text: String) -> String { text == "+" ? "=" : text.uppercased() }
        guard let wanted = stroke.character, char.count == 1, same(String(wanted)) == same(char) else { return false }
        let wantsCommand = stroke.modifiers.contains("cmd")
        let hasCommand = mask & 8 == 0
        return wantsCommand == hasCommand && (mask & 1 != 0) == stroke.modifiers.contains("shift") &&
            (mask & 2 != 0) == stroke.modifiers.contains("opt") && (mask & 4 != 0) == stroke.modifiers.contains("ctrl")
    }

    /// While a sheet is attached to the bound window no shortcut is sent.
    static func shortcutAllowed(sheet: Bool, secureInput: Bool, front: Bool) -> Bool { !sheet && !secureInput && front }

    /// One key of the current keyboard layout: what it types with the
    /// shortcut's modifiers other than Command, and what the app receives with
    /// all of them, Command included.
    struct KeyRow: Equatable, Sendable {
        let code: Int
        let base: String
        let command: String
    }

    /// The one key that delivers the intended character with the shortcut's
    /// real modifiers, and also types it without Command. Nil when no key or
    /// more than one delivers it, or when the layout's Command table differs
    /// from its base table for that character (as on "Dvorak, QWERTY Command"),
    /// so a shortcut can never land as a different one.
    static func layoutKey(_ wanted: Character, rows: [KeyRow]) -> Int? {
        let target = String(wanted).lowercased()
        let delivering = rows.filter { $0.command.lowercased() == target }
        let typing = rows.filter { $0.base.lowercased() == target }
        guard delivering.count == 1, typing.count == 1, let key = delivering.first, typing.first == key,
              key.base.lowercased() == key.command.lowercased() else { return nil }
        return key.code
    }

    /// The canonical shortcut the app will receive for this keystroke and the
    /// character the layout delivers. Re-checked for risk before posting.
    static func delivered(_ stroke: Keystroke, character: String) -> String? {
        guard character.count == 1, let only = character.lowercased().first else { return nil }
        let names = Dictionary(uniqueKeysWithValues: punctuationCharacters.map { ($0.value, $0.key) })
        let key = names[only] ?? String(only)
        let order = ["ctrl", "opt", "shift", "cmd"].filter(stroke.modifiers.contains)
        return Shortcut.canonical((order + [key]).joined(separator: "+"))
    }

    /// The delivered shortcut must be exactly the reviewed one and not risky.
    static func deliveredSafe(reviewed: String, delivered: String?) -> Bool {
        guard let delivered else { return false }
        return delivered == reviewed && !PackRisk.riskyShortcut(delivered)
    }

    /// The keyboard layout must be the one the card was built under.
    static func sameLayout(card: String?, now: String?) -> Bool {
        guard let card, let now else { return false }
        return card == now
    }

    /// A canonical shortcut split into modifiers and either one character or a named key.
    struct Keystroke: Equatable, Sendable {
        let modifiers: Set<String>
        let character: Character?
        let named: String?
    }

    private static let punctuationCharacters: [String: Character] = [
        "equals": "=", "minus": "-", "comma": ",", "period": ".", "slash": "/", "leftbracket": "[",
        "rightbracket": "]", "semicolon": ";", "quote": "'"
    ]
    static let namedKeys: Set<String> = Set(["up", "down", "left", "right", "tab", "space"] + (1...12).map { "f\($0)" })

    static func keystroke(_ canonical: String) -> Keystroke? {
        guard let parsed = Shortcut.parse(canonical), parsed.canonical == canonical, !parsed.modifiers.isEmpty,
              Shortcut.packValid(canonical) else { return nil }
        let modifiers = Set(parsed.modifiers)
        if let mark = punctuationCharacters[parsed.key] { return Keystroke(modifiers: modifiers, character: mark, named: nil) }
        if namedKeys.contains(parsed.key) { return Keystroke(modifiers: modifiers, character: nil, named: parsed.key) }
        guard parsed.key.count == 1, let only = parsed.key.first, only.isASCII, only.isLetter || only.isNumber else { return nil }
        return Keystroke(modifiers: modifiers, character: only, named: nil)
    }

    // MARK: Typing

    /// A search field is a text field with the search subrole, so it is
    /// covered. Combo boxes are refused: the focus reader records no selection for them.
    static let fieldRoles: Set<String> = ["AXTextArea", "AXTextField"]

    struct Field: Equatable, Sendable {
        var role: String
        var focused = true
        var enabled = true
        var web = false
        var secure = false
        var protectedApp = false
        var ownApp = false
    }

    /// The checked write path's own text rule (AgentField.Edit.safe), mirrored
    /// so the stand-ins refuse what native refuses: addresses, links, six or
    /// more digits, secrets and PINs, and invisible characters.
    static func writable(_ text: String) -> Bool {
        text.utf8.count <= fieldByteLimit && RiskTier.label(text) != .blocked &&
            !text.contains("@") && !text.contains("://") &&
            !text.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint }) &&
            text.range(of: #"(?i)\b(secret|token|password|pin|api[ _-]?key|verification code)\b|(?:\d[ -]?){6}"#,
                       options: .regularExpression) == nil
    }

    /// Any native focused text field in the bound window. A window holding a
    /// send, post, submit or pay button, or Mail or Messages, makes it consequential.
    static func field(_ f: Field, text: String?, buttons: [(label: String, risk: RiskTier)], bundle: String) -> Decision {
        guard let text, !text.isEmpty, text.utf16.count <= textLimit,
              fieldRoles.contains(f.role), f.focused, f.enabled, !f.web, !f.secure, !f.protectedApp, !f.ownApp,
              text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              writable(text), !sensitive(text) else { return .refuse }
        let form = buttons.contains { $0.risk >= .consequential || consequentialWording($0.label) }
        return .review(consequential: form || consequentialBundles.contains(bundle.lowercased()))
    }

    /// The full text on one line. The card never wraps it in a fake approval.
    static func typeDetail(app: String, text: String, consequential: Bool) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), !text.isEmpty, text.utf16.count <= textLimit,
              text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else { return nil }
        var detail = "Type into the focused field in \(owner), without pressing Return: \(text)"
        if consequential { detail += ". This window has a send, post, submit or pay button, so check the text first." }
        return detail.count <= reviewLimit - 80 && !AgentPlan.impersonates(detail) ? detail : nil
    }

    /// The inserted text is in the value at the insertion point.
    static func landed(_ value: String, inserted: String, at offset: Int) -> Bool {
        let units = Array(value.utf16), wanted = Array(inserted.utf16)
        guard !wanted.isEmpty, offset >= 0, offset + wanted.count <= units.count else { return false }
        return Array(units[offset..<(offset + wanted.count)]) == wanted
    }

    // MARK: Undo

    enum Undo: Equatable, Sendable {
        /// Remove exactly this text, only while the value still ends with it.
        case typed(text: String, at: Int)
        /// Press the checkbox again, only while its state is still `after`.
        case toggle(label: String, before: String, after: String)
        case none
    }

    static func undo(pressed role: String, label: String, before: String?, after: String?) -> Undo {
        guard role == "AXCheckBox", let before, let after, before != after,
              ["0", "1"].contains(before), ["0", "1"].contains(after) else { return .none }
        return .toggle(label: label, before: before, after: after)
    }

    /// The value with the typed text removed, or nil when it no longer ends with it there.
    static func undoTyped(_ value: String, undo: Undo) -> String? {
        guard case .typed(let text, let at) = undo, landed(value, inserted: text, at: at),
              at + text.utf16.count == value.utf16.count else { return nil }
        return String(decoding: Array(value.utf16.prefix(at)), as: UTF16.self)
    }

    static func toggleStill(_ undo: Undo, now: String?) -> Bool {
        guard case .toggle(_, _, let after) = undo else { return false }
        return now == after
    }

    /// What was recorded when a checkbox press was verified.
    struct ToggleRecord: Equatable, Sendable {
        var window: UInt32
        var label: String
        var frame: CGRect
        var undo: Undo
    }

    /// A fresh reading of that checkbox just before undoing it.
    struct ToggleLive: Equatable, Sendable {
        var window: UInt32
        var role: String?
        var labels: [String]
        var frame: CGRect?
        var bounds: CGRect
        var state: String?
        /// The hit test at the frame's centre found this same element.
        var hit: Bool
        var sheet = false
        /// Focus is in a web area, which the wide paths never touch.
        var webFocus = false
    }

    /// The same checkbox, label, frame and window, visible, unobstructed and
    /// still in the state the recorded step left it in.
    static func toggleValid(_ r: ToggleRecord, _ l: ToggleLive) -> Bool {
        guard case .toggle = r.undo, l.window == r.window, l.role == "AXCheckBox", l.labels.contains(r.label),
              l.frame == r.frame, l.bounds.contains(CGPoint(x: r.frame.midX, y: r.frame.midY)),
              l.hit, !l.sheet, !l.webFocus else { return false }
        return toggleStill(r.undo, now: l.state)
    }

    /// Which undo a spoken “undo” reaches. Every wide step that reaches
    /// dispatch leaves an entry, whatever its outcome, so “undo” can never
    /// skip past it to an older window move. Only a later verified step that
    /// is not wide clears it, because that step is now the newest.
    struct UndoLedger: Equatable, Sendable {
        private(set) var entry: Undo?
        enum Route: Equatable, Sendable { case window, wide(Undo) }
        var route: Route { entry.map { .wide($0) } ?? .window }
        mutating func dispatched() { entry = Undo.none }
        mutating func verified(_ undo: Undo) { entry = undo }
        mutating func undone() { entry = Undo.none }
        mutating func finished(op: AgentStep.Op, wide: Bool, verified: Bool) {
            if op != .undo, !wide, verified { entry = nil }
        }
    }

    static func undoDetail(_ undo: Undo, app: String) -> String? {
        guard case .toggle(let label, _, _) = undo, let name = AgentPlan.clean(label, limit: 60), name == label,
              let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        return "Press the checkbox “\(name)” in \(owner) again to undo the last step."
    }

    // MARK: The executor's rules as values

    /// The executor's tier. Off: exactly RiskTier.assess. On: web and vision
    /// targets are refused, and every press, menu path, shortcut and typing
    /// step that today's navigation path does not already cover is reviewed.
    static func assess(_ step: AgentStep, in s: ScreenSnapshot, evidence: AgentEvidence, wide: Bool) -> RiskTier {
        let base = RiskTier.assess(step, in: s, evidence: evidence)
        guard wide, base != .blocked else { return base }
        switch step.op {
        case .press, .type:
            guard let index = step.target, let item = s.element(s.id(index)), item.source == .ax else { return .blocked }
            return step.op == .press ? base : max(base, .consequential)
        case .key:
            guard s.host == nil else { return .blocked }
            return max(base, .consequential)
        case .menu: return max(base, .consequential)
        case .doublePress, .secondaryPress, .hover, .drag, .selectObject, .resizeObject, .nudge, .moveObject:
            // Native, labelled targets only: a web page or a vision guess is never pointed at. The one exception is the
            // drop end of a general drag (core/AgentDrag.swift), which may be a vision guess and is then always a card.
            // What is picked up is always native.
            guard s.host == nil, let index = step.target, let item = s.element(s.id(index)), item.source == .ax else { return .blocked }
            if let other = step.destination {
                guard let drop = s.element(s.id(other)) else { return .blocked }
                let vision: Bool = step.op == .drag && evidence.dragGeneral && drop.source == .vision
                guard drop.source == .ax || vision else { return .blocked }
                if vision { return max(base, .consequential) }
            }
            // Arrow keys are keys: they are reviewed like a shortcut.
            return step.op == .nudge || step.op == .moveObject ? max(base, .consequential) : base
        default: return base
        }
    }

    static func axRole(_ role: ScreenSnapshot.Role) -> String {
        switch role {
        case .button: return "AXButton"
        case .radio: return "AXRadioButton"
        case .checkbox: return "AXCheckBox"
        case .tab: return "AXTab"
        case .popup: return "AXPopUpButton"
        case .link: return "AXLink"
        case .menuButton: return "AXMenuButton"
        case .field: return "AXTextArea"
        default: return "AX" + role.rawValue
        }
    }

    /// What native reads live for a step, so the stand-ins are fed the same
    /// inputs. The defaults are the most permissive reading.
    struct Live: Sendable {
        /// Every live name of the target, or nil for the snapshot label alone.
        var labels: [String]?
        var subrole = ""
        var web = false
        var secure = false
        var sheet = false
        var english = true
        var vision = false
        /// The current keyboard layout, or nil for a plain one.
        var layout: [KeyRow]?
        /// The app's own View menu has the zoom item asked for. Stand-ins default to the permissive reading.
        var zoomMenu = true
        /// What a pop-up button shows now. Nil means it could not be read.
        var popupValue: String? = "Current"
    }

    /// A layout where every key types the same character with or without Command.
    static let plainLayout: [KeyRow] = Array("abcdefghijklmnopqrstuvwxyz0123456789=-,./[];'").enumerated().map {
        KeyRow(code: $0.offset, base: String($0.element), command: String($0.element))
    }

    /// The one place a press target becomes a Control, for native and stand-ins.
    static func control(role: String, item: ScreenSnapshot.Element, in s: ScreenSnapshot, live: Live,
                        ownApp: Bool = false) -> Control {
        let twins = s.elements.filter { $0.path != item.path && $0.role == item.role && $0.label == item.label }.count
        let context: RiskTier = consequentialBundles.contains(s.bundle.lowercased()) || live.vision ? .consequential : .read
        return Control(role: role, subrole: live.subrole, label: item.label, labels: live.labels ?? [item.label],
                       enabled: item.enabled, web: live.web || item.source != .ax || s.host != nil,
                       secure: live.secure, sheet: live.sheet, ownApp: ownApp, protectedApp: refusedApp(s.bundle),
                       twins: twins, context: context)
    }

    /// The key a shortcut needs on this layout, or nil when it must be refused.
    static func shortcutKey(_ choice: ShortcutChoice, layout: [KeyRow]) -> Bool {
        guard let stroke = keystroke(choice.canonical) else { return false }
        if stroke.named != nil { return true }
        guard let character = stroke.character, let code = layoutKey(character, rows: layout),
              let row = layout.first(where: { $0.code == code }) else { return false }
        return deliveredSafe(reviewed: choice.canonical, delivered: delivered(stroke, character: row.command))
    }

    /// Today's native preparation (key off) or the wide one (key on), judged
    /// from the snapshot and the same live inputs native reads. Stand-ins use
    /// it so they follow the executor's order: prepare, assess, review, permit.
    static func dispatchable(_ step: AgentStep, in s: ScreenSnapshot, wide: Bool, pack: AppPack? = nil,
                             appleSigned: Bool = false, live: Live = Live(), hold: AgentPointer.Hold? = nil,
                             pointer: AgentPointer.Live = AgentPointer.Live()) -> Bool {
        let item = step.target.flatMap { s.element(s.id($0)) }
        let open = wide && live.english
        switch step.op {
        case .press:
            guard let item, item.source == .ax else { return false }
            let decision = press(control(role: axRole(item.role), item: item, in: s, live: live))
            if decision == .today { return navigationOpposite[item.label.lowercased()] != nil }
            guard open, case .review = decision else { return false }
            return true
        case .menu:
            let decision = menu(step.path, appleSigned: appleSigned, builtInPack: pack?.vouches == true)
            if decision == .today { return true }
            guard open, !refusedApp(s.bundle), case .review = decision else { return false }
            return true
        case .key:
            guard open, s.host == nil, !refusedApp(s.bundle),
                  shortcutAllowed(sheet: live.sheet, secureInput: live.secure, front: true),
                  let choice = shortcut(step.text, pack: pack) else { return false }
            return shortcutKey(choice, layout: live.layout ?? plainLayout)
        case .type:
            guard let item else { return false }
            if s.bundle == "com.apple.TextEdit" && item.role == .field && item.focused { return true }
            guard open else { return false }
            let buttons = s.elements.filter { [.button, .menuButton].contains($0.role) }.map { (label: $0.label, risk: $0.labelRisk) }
            let f = Field(role: axRole(item.role), focused: item.focused, enabled: item.enabled,
                          web: live.web || item.source != .ax || s.host != nil, secure: live.secure,
                          protectedApp: refusedApp(s.bundle))
            return field(f, text: step.text, buttons: buttons, bundle: s.bundle) != .refuse
        case .zoom:
            // The app's own View menu item or a pack shortcut, through the same menu and shortcut rules.
            guard open, !refusedApp(s.bundle), case .word(let word)? = step.arguments.first else { return false }
            let route = AgentReach.zoomRoute(word, pack: pack, menuExists: { _ in live.zoomMenu })
            switch route {
            case .menu(let path)?:
                guard case .review = menu(path, appleSigned: appleSigned, builtInPack: pack?.vouches == true) else { return false }
                return true
            case .shortcut(let keys)?:
                guard s.host == nil, shortcutAllowed(sheet: live.sheet, secureInput: live.secure, front: true),
                      let choice = shortcut(keys, pack: pack) else { return false }
                return shortcutKey(choice, layout: live.layout ?? plainLayout)
            case nil: return false
            }
        case .choose:
            guard open, let item, item.source == .ax, let wanted = step.text else { return false }
            if item.role != .popup {
                // The control whose context menu was just opened and held, and nothing else.
                guard let hold, hold.matches(item, in: s) else { return false }
                return AgentPointer.contextChoose(hold, wanted: wanted, live: nil).allowed
            }
            let c = control(role: axRole(item.role), item: item, in: s, live: live)
            guard case .review = AgentReach.choose(c, wanted: wanted, current: live.popupValue) else { return false }
            return true
        case .openURL:
            // Needs the key but not English: the browser opens a web address, whatever the app's language.
            guard wide, !refusedApp(s.bundle), let address = step.text, AgentReach.link(address) != nil else { return false }
            return true
        case .read, .readSelection, .describeScreen:
            return !DirectControl.isProtected(s.bundle) && !live.secure
        case .doublePress, .secondaryPress, .hover, .drag, .moveObject, .resizeObject, .nudge, .selectObject:
            // Each goes through core/AgentPointer.swift. Resize is always refused there with its reason.
            guard open, !refusedApp(s.bundle) else { return false }
            return AgentPointer.dispatchable(step, in: s, pack: pack, hold: nil, live: pointer)
        case .readPage:
            // Reads the front Chrome page through its accessibility web area, read only. Chrome pages only.
            return s.bundle.lowercased() == "com.google.chrome" && !refusedApp(s.bundle) && !live.secure
        case .lookupManual:
            // Read only help text from the app's own manual, never a private app and never at a secure field.
            return !refusedApp(s.bundle) && !live.secure
        case .pageZoom, .missionControl, .recallRoutine:
            // No guarded agent path exists for these, so the executor refuses them, key on or off.
            return false
        default:
            return true
        }
    }
}

/// Looking for the live menu item that owns a key, with a fixed budget. The native side supplies two reads; the
/// policy lives here so it can be tested. A walk that hits the item cap or the deadline, or in which any read
/// fails, is incomplete and never counts as an answer.
enum MenuKeyWalk {
    static let maxItems = 1200
    static let maxDepth = 6
    static let deadline: TimeInterval = 0.1

    enum Outcome: Equatable, Sendable {
        /// The whole menu bar was read and exactly one title owns the key.
        case owner(String)
        /// The whole menu bar was read and no item, or items with different titles, own the key.
        case none
        /// The cap or deadline was reached, or a read failed. Nothing can be said about the key.
        case incomplete
    }

    /// What one menu bar node says: its key (character and modifier mask) and title, and its children.
    struct Node: Sendable {
        var char: String
        var mask: Int
        var title: String
        var children: [Int]
    }

    /// `read` gives the node for an index, or nil when the read failed. Index 0 is the menu bar.
    static func owner(stroke: AgentWide.Keystroke, count: Int = maxItems, now: () -> TimeInterval,
                      read: (Int) -> Node?) -> Outcome {
        let start = now()
        var titles = Set<String>()
        var visited = 0
        var incomplete = false
        func walk(_ index: Int, depth: Int) {
            guard !incomplete else { return }
            guard let node = read(index) else { incomplete = true; return }
            if !node.char.isEmpty, AgentWide.menuKeyMatches(char: node.char, mask: node.mask, stroke: stroke) {
                titles.insert(node.title)
            }
            guard depth < maxDepth else { return }
            for child in node.children {
                if visited >= count || now() - start > deadline { incomplete = true; return }
                visited += 1
                walk(child, depth: depth + 1)
                if incomplete { return }
            }
        }
        walk(0, depth: 0)
        if incomplete { return .incomplete }
        return titles.count == 1 ? .owner(titles.first ?? "") : .none
    }
}
