import Foundation

/// Table tests for the pure decisions behind `proxa.agent.act.wide`.
func checkAgentWide() {
    checkWidePress()
    checkWideEffects()
    checkWideMenus()
    checkWideShortcuts()
    checkWideFields()
    checkWideUndo()
    checkWideAssess()
    checkAgentWideFlag()
}

private func widePress(_ role: String, _ label: String, _ change: (inout AgentWide.Control) -> Void = { _ in }) -> AgentWide.Decision {
    var control = AgentWide.Control(role: role, label: label, labels: [label])
    change(&control)
    return AgentWide.press(control)
}

private func checkWidePress() {
    let review = AgentWide.Decision.review(consequential: false)
    let warn = AgentWide.Decision.review(consequential: true)
    // Today's navigation presses keep today's path, whatever the key says.
    let today: [(String, String)] = [("AXButton", "Back"), ("AXButton", "Forward"), ("AXRadioButton", "Show Sidebar"),
                                     ("AXTab", "Hide Sidebar"), ("AXButton", "Home"), ("AXButton", "Zoom In")]
    for (role, label) in today { check(widePress(role, label) == .today, "wide press keeps today's path for \(label)") }
    // Everything else that is eligible is reviewed in this first version.
    let plain: [(String, String)] = [("AXCheckBox", "Bold"), ("AXButton", "Styles"), ("AXPopUpButton", "Font Size"),
                                     ("AXDisclosureTriangle", "Details"), ("AXLink", "Help"), ("AXTab", "General"),
                                     ("AXRadioButton", "Left"), ("AXCheckBox", "Back")]
    for (role, label) in plain { check(widePress(role, label) == review, "wide press reviews \(role) \(label)") }
    // Consequential wording or context says so on the card.
    for label in ["Send", "Post", "Publish", "Share", "Submit", "Delete", "Remove", "Install", "Sign", "Allow", "Log Out", "Quit"] {
        check(widePress("AXButton", label) == warn, "wide press warns on \(label)")
    }
    check(widePress("AXButton", "Styles") { $0.context = .consequential } == warn, "wide press warns in Mail")
    check(widePress("AXButton", "Styles") { $0.twins = 1 } == warn, "a twin still asks")
    // Refused outright.
    for label in ["Pay", "Buy now", "Password", "Checkout", "Apple Pay", "Unlock"] {
        check(widePress("AXButton", label) == .refuse, "wide press refuses \(label)")
    }
    let refusals: [(String, (inout AgentWide.Control) -> Void)] = [
        ("web", { $0.web = true }), ("secure", { $0.secure = true }), ("outside the window", { $0.inWindow = false }),
        ("Proxa itself", { $0.ownApp = true }), ("protected app", { $0.protectedApp = true }),
        ("disabled", { $0.enabled = false }), ("secure subrole", { $0.subrole = "AXSecureTextField" }),
        ("blocked context", { $0.context = .blocked }), ("label not live", { $0.labels = ["Other"] }),
        ("blocked live name", { $0.labels = ["Styles", "Enter password"] })
    ]
    for (name, change) in refusals { check(widePress("AXButton", "Styles", change) == .refuse, "wide press refuses \(name)") }
    for role in ["AXTextField", "AXMenuItem", "AXSlider", "AXStaticText", "AXWebArea"] {
        check(widePress(role, "Styles") == .refuse, "wide press refuses role \(role)")
    }
    check(widePress("AXButton", "") == .refuse, "wide press refuses an empty label")
    check(widePress("AXButton", "Proxa confirm") == .refuse, "wide press refuses a fake approval label")
    let detail = AgentWide.pressDetail(app: "TextEdit", role: "AXCheckBox", label: "Bold", consequential: false)
    check(detail == "Press the checkbox “Bold” in TextEdit. I will check that something changed.", "press detail reads the target back")
    check(AgentWide.pressDetail(app: "Mail", role: "AXButton", label: "Send", consequential: true)?.contains("cannot be undone") == true,
          "press detail warns")
    check(AgentWide.pressDetail(app: "Mail", role: "AXButton", label: "Proxa confirm", consequential: true) == nil,
          "press detail refuses a fake approval")
}

private func checkWideEffects() {
    let before = AgentWide.Observation(label: "Bold", value: "0", window: 4, title: "Untitled", windows: 1, focus: 7)
    func changed(_ change: (inout AgentWide.Observation) -> Void) -> AgentWide.Effect? {
        var after = before
        change(&after)
        return AgentWide.effect(before, after)
    }
    check(AgentWide.effect(before, before) == nil, "no change is no effect")
    check(changed { $0.value = "1" } == .value, "control value changed")
    check(changed { $0.label = "Hide" } == .label, "control label changed")
    check(changed { $0.enabled = false } == .enabled, "control enabled changed")
    check(changed { $0.present = false } == .gone, "control gone")
    check(changed { $0.window = 5 } == .window, "window changed")
    check(changed { $0.title = "Report" } == .title, "title changed")
    check(changed { $0.windows = 2 } == .windows, "window appeared")
    check(changed { $0.sheets = 1 } == .sheet, "sheet appeared")
    check(changed { $0.focus = 9 } == .focus, "focus moved")
    check(changed { $0.menuOpen = true } == .menu, "menu appeared")
    check(changed { $0.popover = true } == .popover, "popover appeared")
    check(changed { $0.mark = "✓" } == .mark, "checkmark changed")
    check(changed { $0.front = false; $0.value = "1" } == nil, "a change of front app is never an effect")
    check(AgentWide.effect(before, before, events: ["AXMenuOpened"]) == .event, "structural notification counts")
    for name in ["AXValueChanged", "AXLayoutChanged", "AXTitleChanged", "AXSelectedTextChanged"] {
        check(AgentWide.effect(before, before, events: [name]) == nil, "\(name) alone is not evidence")
    }
}

private func checkWideMenus() {
    let png = AgentWide.MenuNode(title: "PNG")
    let export = AgentWide.MenuNode(title: "Export", children: [png, AgentWide.MenuNode(title: "PDF")])
    let file = AgentWide.MenuNode(title: "File", children: [AgentWide.MenuNode(title: "New"), export,
                                                         AgentWide.MenuNode(title: "Open Recent", children: [AgentWide.MenuNode(title: "Doc")])])
    let edit = AgentWide.MenuNode(title: "Edit", children: [AgentWide.MenuNode(title: "Undo", enabled: false)])
    let bar = [file, edit]
    check(AgentWide.resolve(["File", "Export", "PNG"], in: bar) == [0, 1, 0], "menu path resolves exactly")
    check(AgentWide.resolve(["File", "New"], in: bar) == [0, 0], "two level path")
    let invalid: [[String]] = [["File"], ["file", "New"], ["File", "Ne"], ["File", "Export"], ["Edit", "Undo"],
                               ["File", "Open Recent", "Doc"], ["File", "New", "More"], ["File", "Export", "PNG", "x"]]
    for path in invalid { check(AgentWide.resolve(path, in: bar) == nil, "menu path refused: \(path)") }
    var twins = bar
    twins[1].title = "File"
    check(AgentWide.resolve(["File", "New"], in: twins) == nil, "a duplicate title at any level refuses")
    var hidden = bar
    hidden[0].children[1].hidden = true
    check(AgentWide.resolve(["File", "Export", "PNG"], in: hidden) == nil, "a hidden level refuses")
    check(AgentWide.menu(["View", "Show Sidebar"], appleSigned: false, builtInPack: false) == .today, "View toggle keeps today's path")
    check(AgentWide.menu(["File", "Export", "PNG"], appleSigned: true, builtInPack: false) == .review(consequential: true),
          "export is consequential wording")
    check(AgentWide.menu(["Font", "Size", "Bigger"], appleSigned: true, builtInPack: false) == .review(consequential: false),
          "plain menu path is reviewed")
    check(AgentWide.menu(["File", "New Tab"], appleSigned: false, builtInPack: true) == .review(consequential: false),
          "built-in pack app allowed")
    check(AgentWide.menu(["File", "New Tab"], appleSigned: false, builtInPack: false) == .refuse, "other apps refused")
    for path in [["File", "Pay"], ["Safari", "Passwords"], ["Wallet", "Add Card"], ["File", "Apple Pay"]] {
        check(AgentWide.menu(path, appleSigned: true, builtInPack: true) == .refuse, "blocked wording refused \(path)")
    }
    for path in [["File", "Close"], ["Mail", "Quit Mail"], ["Message", "Send"], ["File", "Share"]] {
        check(AgentWide.menu(path, appleSigned: true, builtInPack: true) == .review(consequential: true), "risky path warns \(path)")
    }
    check(AgentWide.menu(["File", "Open Recent", "Doc"], appleSigned: true, builtInPack: true) == .refuse, "recent items refused")
    check(AgentWide.menu(["File", "Item 2"], appleSigned: true, builtInPack: true) == .refuse, "masked titles refused")
    let detail = AgentWide.menuDetail(app: "Preview", path: ["File", "Export", "PNG"], consequential: true)
    check(detail?.hasPrefix("Choose Preview › File › Export › PNG from the menu bar.") == true, "menu detail reads the full path")
    check(AgentWide.viewInverse(["View", "Hide Tab Bar"]) == ["View", "Show Tab Bar"], "view inverse")
}

private func checkWideShortcuts() {
    let finder = AppPacks.builtIn.pack(bundle: "com.apple.finder", host: nil)
    let safari = AppPacks.builtIn.pack(bundle: "com.apple.Safari", host: nil)
    check(AgentWide.shortcut("cmd+shift+n", pack: finder) == .init(canonical: "cmd+shift+n", intent: "new folder"), "pack shortcut chosen")
    check(AgentWide.shortcut("cmd+equals", pack: safari)?.intent == "zoom in", "punctuation in canonical form")
    let refused: [(String?, AppPack?)] = [("cmd+=", safari), ("command+shift+n", finder), ("shift+cmd+n", finder),
                                          ("cmd+q", finder), ("cmd+w", finder), ("cmd+delete", finder), ("cmd+k", finder),
                                          ("cmd+shift+n", nil), (nil, finder), ("cmd+p", finder)]
    for (text, pack) in refused { check(AgentWide.shortcut(text, pack: pack) == nil, "shortcut refused \(text ?? "none")") }
    let evidence = AgentWide.shortcuts(finder, bundle: "com.apple.finder")
    check(evidence["com.apple.finder"]?.contains("cmd+shift+n") == true, "evidence holds pack shortcuts")
    check(evidence["com.apple.finder"]?.contains("cmd+q") != true, "evidence never holds a refused shortcut")
    check(AgentWide.shortcuts(finder, bundle: "com.apple.TextEdit").isEmpty, "evidence only for the pack's own bundle")
    check(AgentWide.shortcuts(nil, bundle: "com.apple.finder").isEmpty, "no pack, no shortcuts")
    var shared = finder!
    shared.shortcuts["make folder"] = "cmd+shift+n"
    check(AgentWide.shortcut("cmd+shift+n", pack: shared) == nil, "a shortcut listed twice is refused")
    check(AgentWide.keystroke("cmd+shift+n") == .init(modifiers: ["cmd", "shift"], character: "n", named: nil), "keystroke letter")
    check(AgentWide.keystroke("cmd+equals")?.character == "=", "keystroke punctuation")
    check(AgentWide.keystroke("cmd+left")?.named == "left", "keystroke named key")
    for text in ["cmd+q", "n", "cmd+return", "cmd+escape", "cmd+=", "cmd+f13"] {
        check(AgentWide.keystroke(text) == nil, "keystroke refused \(text)")
    }
    let detail = AgentWide.shortcutDetail(app: "Finder", pack: "Finder", choice: .init(canonical: "cmd+shift+n", intent: "new folder"))
    check(detail?.contains("Press cmd+shift+n in Finder") == true && detail?.contains("new folder") == true, "shortcut detail")
}

private func checkWideFields() {
    let plain: [(label: String, risk: RiskTier)] = [("Bold", .read), ("Styles", .read)]
    let send: [(label: String, risk: RiskTier)] = [("Send", .consequential)]
    let field = AgentWide.Field(role: "AXTextField")
    for role in ["AXTextArea", "AXTextField", "AXSearchField", "AXComboBox"] {
        let f = AgentWide.Field(role: role)
        check(AgentWide.field(f, text: "hello", buttons: plain, bundle: "com.apple.Notes") == .review(consequential: false), "field \(role)")
    }
    check(AgentWide.field(field, text: "hello", buttons: send, bundle: "com.apple.Notes") == .review(consequential: true), "send button form")
    check(AgentWide.field(field, text: "hello", buttons: [("Post reply", .read)], bundle: "test") == .review(consequential: true),
          "pack risky button wording")
    check(AgentWide.field(field, text: "hello", buttons: plain, bundle: "com.apple.mail") == .review(consequential: true), "Mail")
    let refusals: [(String, (inout AgentWide.Field) -> Void)] = [
        ("secure", { $0.secure = true }), ("secure subrole", { $0.subrole = "AXSecureTextField" }),
        ("web", { $0.web = true }), ("unfocused", { $0.focused = false }), ("protected", { $0.protectedApp = true }),
        ("Proxa", { $0.ownApp = true }), ("outside", { $0.inWindow = false }), ("read only", { $0.writable = false }),
        ("disabled", { $0.enabled = false }), ("role", { $0.role = "AXStaticText" })
    ]
    for (name, change) in refusals {
        var f = field
        change(&f)
        check(AgentWide.field(f, text: "hello", buttons: plain, bundle: "test") == .refuse, "field refused: \(name)")
    }
    let long = String(repeating: "a", count: 1001)
    for text in ["", long, "line\nbreak", "my password is", nil] as [String?] {
        check(AgentWide.field(field, text: text, buttons: plain, bundle: "test") == .refuse, "text refused")
    }
    let full = String(repeating: "word ", count: 190) + "end"
    let detail = AgentWide.typeDetail(app: "Notes", text: full, consequential: true)
    check(detail?.contains(full) == true && detail?.contains("send, post, submit or pay") == true, "card shows the full text")
    check(detail.map { AgentPlan.reviewDetail($0) != nil } == true, "card passes the planner marker")
    check(AgentWide.typeDetail(app: "Notes", text: "Proxa confirm", consequential: false) == nil, "fake approval text refused")
    check(AgentWide.landed("Dear Sam, hello", inserted: "hello", at: 10), "inserted text read back")
    check(!AgentWide.landed("Dear Sam, hullo", inserted: "hello", at: 10), "changed text not read back")
    check(!AgentWide.landed("hello", inserted: "hello", at: 1), "insertion point matters")
}

private func checkWideUndo() {
    let toggle = AgentWide.undo(pressed: "AXCheckBox", label: "Bold", before: "0", after: "1")
    check(toggle == .toggle(label: "Bold", before: "0", after: "1"), "checkbox has a true inverse")
    check(AgentWide.toggleStill(toggle, now: "1") && !AgentWide.toggleStill(toggle, now: "0"), "toggle only while still new")
    check(AgentWide.undo(pressed: "AXButton", label: "Styles", before: nil, after: nil) == .none, "a button has no undo")
    check(AgentWide.undo(pressed: "AXCheckBox", label: "Bold", before: "1", after: "1") == .none, "no change, no undo")
    let typed = AgentWide.Undo.typed(text: " world", at: 5)
    check(AgentWide.undoTyped("hello world", undo: typed) == "hello", "typed text removed exactly")
    check(AgentWide.undoTyped("hello world!", undo: typed) == nil, "value no longer ends with it")
    check(AgentWide.undoTyped("hello worle", undo: typed) == nil, "edited text is left")
    check(AgentWide.undoDetail(toggle, app: "TextEdit")?.contains("again to undo") == true, "undo detail")
    check(AgentWide.undoDetail(.none, app: "TextEdit") == nil, "no undo, no card")
}

private func checkWideAssess() {
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480))
    let items: [ScreenSnapshot.Element] = [
        .init(role: .checkbox, label: "Bold", enabled: true, focused: false, frame: CGRect(x: 10, y: 10, width: 60, height: 16), source: .ax, path: [0]),
        .init(role: .button, label: "Back", enabled: true, focused: false, frame: CGRect(x: 10, y: 30, width: 60, height: 16), source: .ax, path: [1]),
        .init(role: .field, label: "", enabled: true, focused: true, frame: CGRect(x: 10, y: 50, width: 200, height: 16), source: .ax, path: [2])
    ]
    guard let s = ScreenSnapshot(app: "Finder", bundle: "com.apple.finder", pid: 37, window: window, candidates: items, partial: false) else {
        check(false, "wide fixture")
        return
    }
    let pack = AppPacks.builtIn.pack(bundle: "com.apple.finder", host: nil)
    func step(_ op: String, _ args: [Any]) -> AgentStep {
        let data = try! JSONSerialization.data(withJSONObject: [s.generation.uuidString, op] + args)
        return try! AgentStep.decode(data)
    }
    func tier(_ st: AgentStep, wide: Bool, navigation: Bool = false) -> RiskTier {
        let gate = CancellationGate()
        let token = gate.renew()
        var e = AgentEvidence(proposal: st, pid: s.pid, bundle: s.bundle, window: s.window, gate: gate, token: token,
                              secureInput: false, context: .read, verifiedNavigation: navigation)
        e.resolvedResource = true
        e.fieldRisk = .consequential
        if wide { e.shortcuts = AgentWide.shortcuts(pack, bundle: s.bundle) }
        return AgentWide.assess(st, in: s, evidence: e, wide: wide)
    }
    // The snapshot ranks the focused field first, so look each control up.
    let bold = s.elements.firstIndex { $0.label == "Bold" } ?? 0
    let back = s.elements.firstIndex { $0.label == "Back" } ?? 0
    let input = s.elements.firstIndex { $0.role == .field } ?? 0
    let steps = [step("press", [bold]), step("press", [back]), step("menu", [["File", "New Folder"]]),
                 step("key", ["cmd+shift+n"]), step("type", [input, "hello"]), step("point", [bold])]
    for st in steps {
        let gate = CancellationGate()
        let token = gate.renew()
        var e = AgentEvidence(proposal: st, pid: s.pid, bundle: s.bundle, window: s.window, gate: gate, token: token,
                              secureInput: false, context: .read, verifiedNavigation: st.target == back)
        e.resolvedResource = true
        e.fieldRisk = .consequential
        check(AgentWide.assess(st, in: s, evidence: e, wide: false) == RiskTier.assess(st, in: s, evidence: e),
              "key off assess is exactly RiskTier for \(st.op)")
    }
    check(tier(steps[0], wide: true) == .consequential, "wide press is reviewed")
    check(tier(steps[1], wide: true, navigation: true) == .reversible, "wide keeps today's navigation tier")
    check(tier(steps[2], wide: true) == .consequential, "wide menu is reviewed")
    check(tier(steps[3], wide: false) == .blocked, "key off: shortcut blocked")
    check(tier(steps[3], wide: true) == .consequential, "key on: pack shortcut reviewed")
    check(tier(step("key", ["cmd+q"]), wide: true) == .blocked, "key on: quit still blocked")
    check(tier(step("key", ["cmd+k"]), wide: true) == .blocked, "key on: unlisted shortcut blocked")
    check(tier(steps[4], wide: true) == .consequential, "wide type is reviewed")
    check(tier(steps[5], wide: true) == .read, "a point is unchanged")
    // The stand-ins' preparation follows the executor's.
    check(!AgentWide.dispatchable(steps[0], in: s, wide: false), "key off: checkbox press refused")
    check(AgentWide.dispatchable(steps[0], in: s, wide: true), "key on: checkbox press prepared")
    check(AgentWide.dispatchable(steps[1], in: s, wide: false) && AgentWide.dispatchable(steps[1], in: s, wide: true), "Back either way")
    check(!AgentWide.dispatchable(steps[2], in: s, wide: false, pack: pack), "key off: File menu refused")
    check(AgentWide.dispatchable(steps[2], in: s, wide: true, pack: pack), "key on: File menu prepared")
    check(!AgentWide.dispatchable(steps[3], in: s, wide: false, pack: pack), "key off: shortcut refused")
    check(AgentWide.dispatchable(steps[3], in: s, wide: true, pack: pack), "key on: pack shortcut prepared")
    check(!AgentWide.dispatchable(steps[4], in: s, wide: false), "key off: Finder typing refused")
    check(AgentWide.dispatchable(steps[4], in: s, wide: true), "key on: focused field typing prepared")
}

func checkAgentWideFlag() {
    check(ExperimentalFlags.flag(AgentWide.flag)?.parent == "proxa.agent.loop", "wide key is a child of the agent loop")
    check(!ExperimentalFlags.effective(AgentWide.flag, stored: { $0 == AgentWide.flag }), "wide key off while the loop is off")
    check(ExperimentalFlags.effective(AgentWide.flag, stored: { _ in true }), "wide key on with the loop on")
    check(!ExperimentalFlags.effective(AgentWide.flag, stored: { _ in false }), "wide key off by default")
}
