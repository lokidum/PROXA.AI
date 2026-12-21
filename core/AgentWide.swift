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
    /// The longest text a wide typing step may insert.
    static let textLimit = 1024
    /// A wide review card shows the full text, so it may be longer than 240.
    static let reviewLimit = 1400

    /// Fixed local wording for outcomes. Never model or screen text.
    static let pressedNoChange = "I pressed it but could not see a change"
    static let chosenNoChange = "I chose it but could not see a change"
    static let shortcutNoChange = "I used the shortcut but could not see a change"
    static let typedNoChange = "I typed it but could not read it back"
    static let noUndo = "That step has no undo I can check, so I left it as it is"
    static let typedUndoUnavailable = "I can’t safely remove typed text yet, so I left it as it is"

    enum Decision: Equatable, Sendable {
        case refuse
        /// Today's path, unchanged by the key.
        case today
        /// Runs only after the person clicks Continue. `consequential` is said on the card.
        case review(consequential: Bool)
    }

    static let consequentialBundles: Set<String> = ["com.apple.mail", "com.apple.ichat", "com.apple.messages"]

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
    static let pressRoles: Set<String> = ["AXButton", "AXRadioButton", "AXCheckBox", "AXTab", "AXPopUpButton",
                                          "AXDisclosureTriangle", "AXLink"]

    /// What the native resolver read live for the control the planner chose.
    struct Control: Equatable, Sendable {
        var role: String
        var subrole = ""
        /// The masked label the snapshot holds for the chosen element.
        var label: String
        /// Every live name (title, description, help), unmasked.
        var labels: [String]
        var enabled = true
        var web = false
        var secure = false
        /// Owned by the bound window and the frame hit test found it there.
        var inWindow = true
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

    static func press(_ c: Control) -> Decision {
        // Today's eligibility first, so the key never changes a press that runs today.
        if DirectControl.canPress(role: c.role, labels: c.labels) { return .today }
        guard pressRoles.contains(c.role), c.enabled, !c.web, !c.secure, c.inWindow, !c.ownApp, !c.protectedApp,
              !c.subrole.contains("Secure"), c.context != .blocked, !c.label.isEmpty,
              AgentPlan.clean(c.label, limit: 96) == c.label, c.labels.contains(c.label),
              !c.labels.contains(where: sensitive) else { return .refuse }
        let wording = c.labels.contains { RiskTier.label($0) >= .consequential || PackRisk.risky($0) }
        return .review(consequential: wording || c.context >= .consequential || c.twins > 0)
    }

    static func roleName(_ role: String) -> String {
        switch role {
        case "AXRadioButton": return "option"
        case "AXCheckBox": return "checkbox"
        case "AXTab": return "tab"
        case "AXPopUpButton": return "pop-up menu"
        case "AXDisclosureTriangle": return "disclosure triangle"
        case "AXLink": return "link"
        default: return "button"
        }
    }

    private static let warning = " This may send, delete or change something that cannot be undone."

    /// The exact target read back on the card. Nil when it cannot be shown safely.
    static func pressDetail(app: String, role: String, label: String, consequential: Bool) -> String? {
        guard let name = AgentPlan.clean(label, limit: 60), name == label,
              let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        var text = "Press the \(roleName(role)) “\(name)” in \(owner)."
        text += consequential ? warning : " I will check that something changed."
        return text.count <= 240 && !AgentPlan.impersonates(text) ? text : nil
    }

    // MARK: Observed effects

    /// One reading of the things a press, menu choice or shortcut can change.
    /// Field contents are never part of it.
    struct Observation: Equatable, Sendable {
        var present = true
        var label = ""
        /// The control's own state, such as a checkbox's 0 or 1 or a pop-up's title.
        var value: String?
        var enabled = true
        /// A menu item's checkmark.
        var mark: String?
        var window = 0
        var title: String?
        var windows = 0
        var sheets = 0
        var focus: Int?
        var menuOpen = false
        var popover = false
        /// The bound app is still frontmost. When it is not, nothing counts.
        var front = true
    }

    enum Effect: String, Sendable {
        case gone, value, label, enabled, mark, window, title, windows, sheet, focus, menu, popover, event
    }

    /// Structural notifications that count on their own. A value or layout
    /// notification can come from anything in the app, so it never does.
    static let structural: Set<String> = ["AXMenuOpened", "AXFocusedWindowChanged", "AXWindowCreated",
                                          "AXSheetCreated", "AXDrawerCreated"]

    /// Evidence of an effect between two readings plus the notifications seen.
    static func effect(_ before: Observation, _ after: Observation, events: Set<String> = []) -> Effect? {
        guard before.front, after.front else { return nil }
        if before.present != after.present { return .gone }
        if before.present {
            if before.value != after.value { return .value }
            if before.label != after.label { return .label }
            if before.enabled != after.enabled { return .enabled }
            if before.mark != after.mark { return .mark }
        }
        if before.window != after.window { return .window }
        if before.title != after.title { return .title }
        if before.windows != after.windows { return .windows }
        if before.sheets != after.sheets { return .sheet }
        if before.focus != after.focus { return .focus }
        if before.menuOpen != after.menuOpen { return .menu }
        if before.popover != after.popover { return .popover }
        return events.isDisjoint(with: structural) ? nil : .event
    }

    enum Verdict: Equatable, Sendable { case effect(Effect), none, cancelled }

    /// About 1.2 seconds in all. Observation only: nothing is retried.
    static let delays: [Duration] = [.milliseconds(90), .milliseconds(160), .milliseconds(240),
                                     .milliseconds(320), .milliseconds(400)]

    /// The bounded wait after one dispatch. Stops sampling as soon as `live`
    /// fails or the sleep is cancelled. `close`, when given (a menu step), runs
    /// once on any outcome but an effect, so no menu is left open after a
    /// failure or Stop.
    @MainActor static func verify(before: Observation, delays: [Duration] = delays,
                                  live: () -> Bool, sleep: (Duration) async -> Bool,
                                  sample: () async -> Observation?, events: () -> Set<String>,
                                  close: (() -> Void)? = nil) async -> Verdict {
        var verdict = Verdict.none
        for delay in delays {
            guard live(), await sleep(delay), live() else { verdict = .cancelled; break }
            let after = await sample()
            guard live() else { verdict = .cancelled; break }
            guard let after else { continue }
            if let found = effect(before, after, events: events()) { verdict = .effect(found); break }
        }
        if case .effect = verdict { return verdict }
        close?()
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

    /// 2 to 6 plain, unmasked titles, never a recent items list.
    static func menuTitlesValid(_ path: [String]) -> Bool {
        (2...6).contains(path.count) && path.allSatisfy { title in
            !title.isEmpty && title.utf8.count <= 96 && ScreenSnapshot.mask(title) == title &&
                PackText.plain(title, limit: 96) && !title.lowercased().contains("recent")
        }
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
        let risky = path.contains { RiskTier.label($0) >= .consequential || PackRisk.risky($0) }
        return .review(consequential: risky)
    }

    static func menuDetail(app: String, path: [String], consequential: Bool) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        let titles = path.compactMap { AgentPlan.clean($0, limit: 96) }
        guard titles == path else { return nil }
        let text = "Choose " + ([owner] + titles).joined(separator: " › ") + " from the menu bar." +
            (consequential ? warning : " I will check that something changed.")
        return text.count <= 240 && !AgentPlan.impersonates(text) ? text : nil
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

    static func shortcutDetail(app: String, pack: String, choice: ShortcutChoice) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), let notes = AgentPlan.clean(pack, limit: 40),
              let intent = AgentPlan.clean(choice.intent, limit: 40) else { return nil }
        let text = "Press \(choice.canonical) in \(owner). The \(notes) notes say it does: \(intent). I will check that something changed."
        return text.count <= 240 && !AgentPlan.impersonates(text) ? text : nil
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

    static let fieldRoles: Set<String> = ["AXTextArea", "AXTextField", "AXSearchField", "AXComboBox"]

    struct Field: Equatable, Sendable {
        var role: String
        var subrole = ""
        var focused = true
        var enabled = true
        var writable = true
        var web = false
        var secure = false
        var protectedApp = false
        var ownApp = false
        var inWindow = true
    }

    /// Any native focused text field in the bound window. A window holding a
    /// send, post, submit or pay button, or Mail or Messages, makes it consequential.
    static func field(_ f: Field, text: String?, buttons: [(label: String, risk: RiskTier)], bundle: String) -> Decision {
        guard let text, !text.isEmpty, text.count <= textLimit, text.utf16.count <= 1_000,
              fieldRoles.contains(f.role), ["", "AXSearchField"].contains(f.subrole),
              f.focused, f.enabled, f.writable, !f.web, !f.secure, !f.protectedApp, !f.ownApp, f.inWindow,
              text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !sensitive(text) else { return .refuse }
        let form = buttons.contains { $0.risk >= .consequential || PackRisk.risky($0.label) }
        return .review(consequential: form || consequentialBundles.contains(bundle.lowercased()))
    }

    /// The full text on one line. The card never wraps it in a fake approval.
    static func typeDetail(app: String, text: String, consequential: Bool) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), !text.isEmpty, text.count <= textLimit,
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
        default: return base
        }
    }

    private static func axRole(_ role: ScreenSnapshot.Role) -> String {
        switch role {
        case .button: return "AXButton"
        case .radio: return "AXRadioButton"
        case .checkbox: return "AXCheckBox"
        case .tab: return "AXTab"
        case .popup: return "AXPopUpButton"
        case .link: return "AXLink"
        case .field: return "AXTextArea"
        default: return "AX" + role.rawValue
        }
    }

    /// Today's native preparation (key off) or the wide one (key on), judged
    /// from the snapshot alone with the most permissive live reading. Stand-ins
    /// use it so they follow the executor's order: prepare, assess, review, permit.
    static func dispatchable(_ step: AgentStep, in s: ScreenSnapshot, wide: Bool, pack: AppPack? = nil,
                             appleSigned: Bool = false) -> Bool {
        let item = step.target.flatMap { s.element(s.id($0)) }
        switch step.op {
        case .press:
            guard let item, item.source == .ax else { return false }
            let control = Control(role: axRole(item.role), label: item.label, labels: [item.label],
                                  enabled: item.enabled, web: s.host != nil && item.source != .ax,
                                  twins: s.elements.filter { $0.path != item.path && $0.role == item.role && $0.label == item.label }.count,
                                  context: consequentialBundles.contains(s.bundle.lowercased()) ? .consequential : .read)
            let decision = press(control)
            if decision == .today { return navigationOpposite[item.label.lowercased()] != nil }
            guard wide, case .review = decision else { return false }
            return true
        case .menu:
            let decision = menu(step.path, appleSigned: appleSigned, builtInPack: pack != nil)
            if decision == .today { return true }
            guard wide, case .review = decision else { return false }
            return true
        case .key:
            return wide && s.host == nil && shortcut(step.text, pack: pack) != nil
        case .type:
            guard let item else { return false }
            if !wide { return s.bundle == "com.apple.TextEdit" && item.role == .field && item.focused }
            let buttons = s.elements.filter { $0.role == .button }.map { (label: $0.label, risk: $0.labelRisk) }
            let f = Field(role: axRole(item.role), focused: item.focused, enabled: item.enabled, web: item.source != .ax)
            return field(f, text: step.text, buttons: buttons, bundle: s.bundle) != .refuse
        default:
            return true
        }
    }
}
