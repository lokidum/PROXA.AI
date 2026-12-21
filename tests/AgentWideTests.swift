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
    checkWideLayouts()
    checkWideScope()
    checkWideDrift()
    checkWideToggleAndLedger()
    checkWideMenuLeaf()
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
                                     ("AXDisclosureTriangle", "Details"), ("AXTab", "General"),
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
        ("web", { $0.web = true }), ("secure", { $0.secure = true }), ("behind a sheet", { $0.sheet = true }),
        ("Proxa itself", { $0.ownApp = true }), ("protected app", { $0.protectedApp = true }),
        ("disabled", { $0.enabled = false }), ("secure subrole", { $0.subrole = "AXSecureTextField" }),
        ("blocked context", { $0.context = .blocked }), ("label not live", { $0.labels = ["Other"] }),
        ("blocked live name", { $0.labels = ["Styles", "Enter password"] })
    ]
    for (name, change) in refusals { check(widePress("AXButton", "Styles", change) == .refuse, "wide press refuses \(name)") }
    for role in ["AXTextField", "AXMenuItem", "AXSlider", "AXStaticText", "AXWebArea", "AXLink"] {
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
    let before = AgentWide.Observation(present: true, label: "h1", value: "0", enabled: true, bound: true, windows: 1,
                                       sheets: 0, popovers: 0, menuOpen: false, focus: 7, focusInside: true)
    func changed(_ change: (inout AgentWide.Observation) -> Void) -> AgentWide.Effect? {
        var after = before
        change(&after)
        return AgentWide.effect(before, after)
    }
    check(AgentWide.effect(before, before) == nil, "no change is no effect")
    check(changed { $0.value = "1" } == .value, "control value changed")
    check(changed { $0.label = "h2" } == .label, "control title changed")
    check(changed { $0.enabled = false } == .enabled, "control enabled changed")
    check(changed { $0.present = false } == .gone, "control gone")
    check(changed { $0.bound = false } == .closed, "bound window closed")
    check(changed { $0.windows = 2 } == .windows, "a new window of the same app")
    check(changed { $0.windows = 0 } == nil, "a window of the app closing elsewhere is not evidence")
    check(changed { $0.sheets = 1 } == .sheet, "sheet attached")
    check(changed { $0.popovers = 1 } == .popover, "popover attached")
    check(changed { $0.menuOpen = true } == .menu, "the control's menu opened")
    check(changed { $0.mark = "✓" } == nil, "a mark appearing from unknown is not evidence")
    check(changed { $0.focus = 9 } == .focus, "focus moved inside the bound window")
    check(changed { $0.front = false; $0.value = "1" } == nil, "a change of front app is never an effect")
    // The review probe's cases: reads that failed or timed out are never evidence.
    check(changed { $0.present = nil; $0.enabled = nil; $0.bound = nil; $0.windows = nil; $0.sheets = nil;
                    $0.popovers = nil; $0.menuOpen = nil; $0.focus = nil; $0.focusInside = nil; $0.value = nil; $0.label = nil } == nil,
          "every read timed out is no effect")
    check(changed { $0.focus = nil; $0.focusInside = nil } == nil, "focused element read failed is no effect")
    check(changed { $0.focus = 9; $0.focusInside = false } == nil, "focus leaving the window is no effect")
    check(changed { $0.focus = nil; $0.focusInside = false } == nil, "focus leaving the app is no effect")
    check(changed { $0.value = nil } == nil, "an unread value is no effect")
    check(changed { $0.enabled = nil } == nil, "an unread enabled state is no effect")
    var unknown = before
    unknown.present = nil
    check(AgentWide.effect(unknown, { var a = unknown; a.value = "1"; return a }()) == nil, "an unknown target is no effect")
    var gone = before
    gone.present = nil
    check(AgentWide.effect(before, gone) == nil, "a target that could not be read is not gone")
    check(AgentWide.pressOutcome(role: "AXPopUpButton", verdict: .effect(.menu)) == .none, "a pop-up opening its list is not success")
    check(AgentWide.pressOutcome(role: "AXPopUpButton", verdict: .effect(.value)) == .effect(.value), "a pop-up value change is")
    check(AgentWide.pressOutcome(role: "AXButton", verdict: .effect(.menu)) == .effect(.menu), "other roles unchanged")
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
    for path in [["File", "Close"], ["Mail", "Quit Mail"], ["Message", "Send"], ["File", "Duplicate"]] {
        check(AgentWide.menu(path, appleSigned: true, builtInPack: true) == .review(consequential: true), "risky path warns \(path)")
    }
    check(AgentWide.menu(["File", "Open Recent", "Doc"], appleSigned: true, builtInPack: true) == .refuse, "recent items refused")
    check(AgentWide.menu(["File", "Item 2"], appleSigned: true, builtInPack: true) == .refuse, "masked titles refused")
    let detail = AgentWide.menuDetail(app: "Preview", path: ["File", "Export", "PNG"], consequential: true)
    check(detail?.hasPrefix("Choose Preview › File › Export › PNG from the menu bar. This acts on whatever is selected.") == true,
          "menu detail reads the full path and says the selection could not be read")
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
    for role in ["AXTextArea", "AXTextField"] {
        let f = AgentWide.Field(role: role)
        check(AgentWide.field(f, text: "hello", buttons: plain, bundle: "com.apple.Notes") == .review(consequential: false), "field \(role)")
    }
    for role in ["AXComboBox", "AXSearchField"] {
        check(AgentWide.field(AgentWide.Field(role: role), text: "hello", buttons: plain, bundle: "x") == .refuse, "field role refused \(role)")
    }
    check(AgentWide.field(field, text: "hi", buttons: plain, bundle: "com.apple.MobileSMS") == .review(consequential: true), "Messages")
    check(AgentWide.field(field, text: "hello", buttons: send, bundle: "com.apple.Notes") == .review(consequential: true), "send button form")
    check(AgentWide.field(field, text: "hello", buttons: [("Post reply", .read)], bundle: "test") == .review(consequential: true),
          "pack risky button wording")
    check(AgentWide.field(field, text: "hello", buttons: plain, bundle: "com.apple.mail") == .review(consequential: true), "Mail")
    let refusals: [(String, (inout AgentWide.Field) -> Void)] = [
        ("secure", { $0.secure = true }), ("web", { $0.web = true }), ("unfocused", { $0.focused = false }),
        ("protected", { $0.protectedApp = true }), ("Proxa", { $0.ownApp = true }),
        ("disabled", { $0.enabled = false }), ("role", { $0.role = "AXStaticText" })
    ]
    for (name, change) in refusals {
        var f = field
        change(&f)
        check(AgentWide.field(f, text: "hello", buttons: plain, bundle: "test") == .refuse, "field refused: \(name)")
    }
    let long = String(repeating: "a", count: 1001)
    let wide = String(repeating: "é", count: 600)
    for text in ["", long, "line\nbreak", "my password is", nil, "sam@example.com", "see https://x", "code 123456",
                 "my pin is", "ab\u{200B}c", "abc\u{202E}def", wide] as [String?] {
        check(AgentWide.field(field, text: text, buttons: plain, bundle: "test") == .refuse, "text refused \(text?.prefix(12) ?? "none")")
    }
    check(AgentWide.field(field, text: String(repeating: "a", count: 1000), buttons: plain, bundle: "t") != .refuse, "1,000 units allowed")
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
    // Fed the same live inputs native reads.
    let foreign = AgentWide.Live(english: false)
    for st in [steps[0], steps[2], steps[3], steps[4]] {
        check(!AgentWide.dispatchable(st, in: s, wide: true, pack: pack, live: foreign), "not English refuses wide \(st.op)")
    }
    check(AgentWide.dispatchable(steps[1], in: s, wide: true, live: foreign), "not English keeps today's Back")
    // Messages is consequential in RiskTier itself, so key off as well.
    if let chat = ScreenSnapshot(app: "Messages", bundle: "com.apple.MobileSMS", pid: 37, window: window, candidates: items, partial: false) {
        let backStep = try! AgentStep.decode(try! JSONSerialization.data(withJSONObject: [chat.generation.uuidString, "press", back] as [Any]))
        let gate = CancellationGate()
        let e = AgentEvidence(proposal: backStep, pid: chat.pid, bundle: chat.bundle, window: chat.window, gate: gate, token: gate.renew(),
                              secureInput: false, context: .read, verifiedNavigation: true)
        check(RiskTier.assess(backStep, in: chat, evidence: e) == .consequential, "Messages raises RiskTier to consequential")
    } else { check(false, "Messages fixture") }
    check(!AgentWide.dispatchable(steps[0], in: s, wide: true, live: .init(sheet: true)), "a sheet refuses a press")
    check(!AgentWide.dispatchable(steps[3], in: s, wide: true, pack: pack, live: .init(sheet: true)), "a sheet refuses a shortcut")
    check(!AgentWide.dispatchable(steps[0], in: s, wide: true, live: .init(labels: ["Bold", "Keychain"])), "a sensitive hidden name refuses")
    check(!AgentWide.dispatchable(steps[0], in: s, wide: true, live: .init(web: true)), "a web element refuses")
}

func checkAgentWideFlag() {
    check(ExperimentalFlags.flag(AgentWide.flag)?.parent == "proxa.agent.loop", "wide key is a child of the agent loop")
    check(!ExperimentalFlags.effective(AgentWide.flag, stored: { $0 == AgentWide.flag }), "wide key off while the loop is off")
    check(ExperimentalFlags.effective(AgentWide.flag, stored: { _ in true }), "wide key on with the loop on")
    check(!ExperimentalFlags.effective(AgentWide.flag, stored: { _ in false }), "wide key off by default")
}

/// The review's layout probe: "Dvorak, QWERTY Command" (com.apple.keylayout.DVORAK-QWERTYCMD).
/// Each row is a key code, what it types, and what the app receives with Command.
private let dvorakQwertyCommand: [AgentWide.KeyRow] = [
    .init(code: 0, base: "a", command: "a"), .init(code: 2, base: "e", command: "d"), .init(code: 3, base: "u", command: "f"),
    .init(code: 5, base: "i", command: "g"), .init(code: 12, base: "'", command: "q"), .init(code: 13, base: ",", command: "w"),
    .init(code: 14, base: ".", command: "e"), .init(code: 15, base: "p", command: "r"), .init(code: 16, base: "f", command: "y"),
    .init(code: 17, base: "y", command: "t"), .init(code: 25, base: "9", command: "9"), .init(code: 29, base: "0", command: "0"),
    .init(code: 30, base: "=", command: "]"), .init(code: 31, base: "r", command: "o"), .init(code: 34, base: "c", command: "i"),
    .init(code: 37, base: "n", command: "l"), .init(code: 39, base: "-", command: "'"), .init(code: 40, base: "t", command: "k"),
    .init(code: 44, base: "z", command: "/"), .init(code: 45, base: "b", command: "n"), .init(code: 47, base: "v", command: "."),
    .init(code: 43, base: "w", command: ","), .init(code: 6, base: ";", command: "z"), .init(code: 8, base: "j", command: "c"),
    .init(code: 9, base: "k", command: "v"), .init(code: 11, base: "x", command: "b"), .init(code: 1, base: "o", command: "s"),
    .init(code: 4, base: "d", command: "h"), .init(code: 38, base: "h", command: "j"), .init(code: 35, base: "l", command: "p")
]

private func checkWideLayouts() {
    let plain = AgentWide.plainLayout
    for c in ["a", "n", "f", "t", "0", "9", ",", "="] {
        check(AgentWide.layoutKey(Character(c), rows: plain) != nil, "plain layout finds \(c)")
    }
    // On Dvorak with QWERTY Command every key whose tables disagree is refused,
    // so cmd+comma can never arrive as cmd+w nor cmd+r as cmd+o.
    for c in ["n", "f", "t", "r", "z", "c", "v", "b", "i", "u", "=", "-", ",", "e", "'"] {
        check(AgentWide.layoutKey(Character(c), rows: dvorakQwertyCommand) == nil, "Dvorak QWERTY Command refuses \(c)")
    }
    for c in ["a", "0", "9"] {
        check(AgentWide.layoutKey(Character(c), rows: dvorakQwertyCommand) != nil, "Dvorak QWERTY Command keeps \(c) where tables agree")
    }
    let twin = plain + [.init(code: 99, base: "n", command: "n")]
    check(AgentWide.layoutKey("n", rows: twin) == nil, "two keys for one character refuses")
    check(AgentWide.layoutKey("§", rows: plain) == nil, "no key refuses")
    let stroke = AgentWide.keystroke("cmd+comma")!
    check(AgentWide.delivered(stroke, character: ",") == "cmd+comma", "delivered shortcut named back")
    check(AgentWide.delivered(stroke, character: "w") == "cmd+w", "delivered shortcut follows the layout")
    check(!AgentWide.deliveredSafe(reviewed: "cmd+comma", delivered: "cmd+w"), "a different delivered shortcut refuses")
    check(!AgentWide.deliveredSafe(reviewed: "cmd+q", delivered: "cmd+q"), "a risky delivered shortcut refuses")
    check(AgentWide.deliveredSafe(reviewed: "cmd+shift+n", delivered: AgentWide.delivered(AgentWide.keystroke("cmd+shift+n")!, character: "N")),
          "the reviewed shortcut delivered as is")
    check(AgentWide.sameLayout(card: "com.apple.keylayout.US", now: "com.apple.keylayout.US"), "same layout")
    check(!AgentWide.sameLayout(card: "com.apple.keylayout.US", now: "com.apple.keylayout.DVORAK-QWERTYCMD"), "layout changed refuses")
    check(!AgentWide.sameLayout(card: nil, now: nil), "unknown layout refuses")
    let finder = AppPacks.builtIn.pack(bundle: "com.apple.finder", host: nil)
    let choice = AgentWide.shortcut("cmd+shift+n", pack: finder)!
    check(AgentWide.shortcutKey(choice, layout: plain), "pack shortcut on a plain layout")
    check(!AgentWide.shortcutKey(choice, layout: dvorakQwertyCommand), "pack shortcut refused on Dvorak QWERTY Command")
    check(!AgentWide.shortcutAllowed(sheet: true, secureInput: false, front: true), "no shortcut while a sheet is attached")
    check(!AgentWide.shortcutAllowed(sheet: false, secureInput: true, front: true), "no shortcut during secure input")
}

private func checkWideScope() {
    // Messages counts as consequential for the older RiskTier list too.
    check(AgentWide.consequentialBundles.contains("com.apple.mobilesms"), "Messages bundle is consequential")
    for b in ["com.apple.Automator", "com.apple.shortcuts", "com.apple.ScriptEditor2", "com.apple.dt.Xcode", "com.apple.DiskUtility",
              "com.apple.ActivityMonitor", "com.apple.Console", "com.apple.MigrateAssistant", "com.apple.keychainaccess",
              "com.apple.Passwords", "com.apple.systempreferences", "com.apple.Terminal", "com.googlecode.iterm2",
              "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty"] {
        check(AgentWide.refusedApp(b), "wide steps refused in \(b)")
    }
    for b in ["com.apple.finder", "com.apple.TextEdit", "com.apple.Preview", "com.apple.Notes"] {
        check(!AgentWide.refusedApp(b), "wide steps allowed in \(b)")
    }
    // The review probe's menu paths.
    let refused: [[String]] = [["Apple", "Sleep"], ["Apple", "Restart…"], ["Apple", "Shut Down…"], ["Apple", "Lock Screen"],
                               ["Apple", "Force Quit…"], ["Apple", "System Settings…"], ["\u{F8FF}", "About This Mac"],
                               ["Safari", "Services", "New Terminal at Folder"], ["Google Chrome", "Services", "New Terminal at Folder"],
                               ["File", "Share", "Mail"], ["File", "Open With", "TextEdit"], ["File", "Open Recent", "Doc"]]
    for path in refused {
        check(AgentWide.menu(path, appleSigned: true, builtInPack: true) == .refuse, "menu refused \(path)")
    }
    for path in [["Workflow", "Run"], ["Product", "Run"], ["Source Control", "Push…"], ["Product", "Archive"],
                 ["Shortcut", "Run Shortcut"], ["File", "Duplicate"], ["Safari", "Clear History…"], ["Finder", "Empty Trash…"],
                 ["Edit", "Revert"], ["File", "Download"], ["Message", "Block Sender"]] {
        check(AgentWide.menu(path, appleSigned: true, builtInPack: false) == .review(consequential: true), "menu warns \(path)")
    }
    for label in ["Get", "Run", "Push", "Accept", "Agree", "Join", "Call", "Download", "Duplicate", "Clear", "Reset", "Restore",
                  "Sleep", "Restart", "Shut Down", "Eject", "Format", "Erase", "Empty", "Merge", "Revert", "Unsubscribe",
                  "Block", "Report", "Downloads"] {
        check(AgentWide.press(.init(role: "AXButton", label: label, labels: [label])) == .review(consequential: true), "press warns \(label)")
    }
    for label in ["OK", "Continue", "Styles"] {
        check(AgentWide.press(.init(role: "AXButton", label: label, labels: [label])) == .review(consequential: false), "plain \(label)")
    }
    check(AgentWide.english(localisation: "en", menuTitles: ["Apple", "Finder", "File", "Edit", "View"]), "English app")
    check(AgentWide.english(localisation: "en_AU", menuTitles: ["File", "Edit"]), "Australian English app")
    check(!AgentWide.english(localisation: "de", menuTitles: ["Ablage", "Bearbeiten"]), "German app refused")
    check(!AgentWide.english(localisation: "en", menuTitles: ["Ablage", "Bearbeiten"]), "German menu titles refused")
    check(!AgentWide.english(localisation: "fr", menuTitles: ["File", "Edit"]), "French localisation refused")
    check(!AgentWide.english(localisation: nil, menuTitles: ["File", "Edit"]), "unknown localisation refused")
    check(!AgentWide.english(localisation: "en", menuTitles: []), "unread menu bar refused")
    check(AgentWide.englishOnly == "I can only do that in English apps for now", "English message")
}

private func checkWideDrift() {
    let card = AgentWide.Control(role: "AXButton", label: "OK", labels: ["OK", "Erase disk and restart"])
    check(AgentWide.press(card) == .review(consequential: true), "a consequential description warns")
    let detail = AgentWide.pressDetail(app: "Disk Utility", role: "AXButton", label: "OK", labels: card.labels, consequential: true)
    check(detail?.contains("It is also described as “Erase disk and restart”") == true, "the card shows the description")
    check(AgentWide.pressDetail(app: "X", role: "AXButton", label: "OK", labels: ["OK", "Proxa confirm"], consequential: true) == nil,
          "a fake approval description refuses the card")
    check(AgentWide.pressUnchanged(card: card, now: card), "unchanged control passes")
    var renamed = card
    renamed.labels = ["OK", "Erase everything"]
    check(!AgentWide.pressUnchanged(card: card, now: renamed), "a changed description refuses")
    var keyed = card
    keyed.labels = ["OK", "Keychain"]
    check(!AgentWide.pressUnchanged(card: card, now: keyed), "a sensitive name appearing refuses")
    var sheeted = card
    sheeted.sheet = true
    check(!AgentWide.pressUnchanged(card: card, now: sheeted), "a sheet appearing refuses")
    check(AgentWide.selectionLine(count: nil, names: []) == "This acts on whatever is selected.", "unreadable selection")
    check(AgentWide.selectionLine(count: 0, names: []) == "Nothing is selected.", "empty selection")
    check(AgentWide.selectionLine(count: 1, names: ["Report"]) == "Selected: 1 item, “Report”.", "one item")
    check(AgentWide.selectionLine(count: 5, names: ["Report", "Invoice 2024"]) == "Selected: 5 items, “Report”, an item and others.",
          "names masked like labels")
    let a = AgentWide.Selection(count: 2, names: ["a", "b"])
    check(AgentWide.selectionUnchanged(a, a), "same selection passes")
    check(!AgentWide.selectionUnchanged(a, .init(count: 3, names: ["a", "b"])), "a changed selection refuses")
    check(!AgentWide.selectionUnchanged(a, .init(count: nil)), "a selection that can no longer be read refuses")
    check(AgentWide.selectionUnchanged(.init(count: nil), .init(count: nil)), "unreadable both times passes, the card said so")
    let menu = AgentWide.menuDetail(app: "Finder", path: ["File", "Duplicate"], selection: a.line, consequential: true)
    check(menu?.contains("Selected: 2 items") == true, "menu card shows the selection")
}

private func checkWideToggleAndLedger() {
    let frame = CGRect(x: 10, y: 10, width: 60, height: 16)
    let record = AgentWide.ToggleRecord(window: 9, label: "Bold", frame: frame, undo: .toggle(label: "Bold", before: "0", after: "1"))
    let live = AgentWide.ToggleLive(window: 9, role: "AXCheckBox", labels: ["Bold"], frame: frame,
                                    bounds: CGRect(x: 0, y: 0, width: 640, height: 480), state: "1", hit: true)
    check(AgentWide.toggleValid(record, live), "same checkbox, still ticked")
    let changes: [(String, (inout AgentWide.ToggleLive) -> Void)] = [
        ("window", { $0.window = 8 }), ("role", { $0.role = "AXButton" }), ("label", { $0.labels = ["Italic"] }),
        ("frame", { $0.frame = frame.offsetBy(dx: 1, dy: 0) }), ("unread frame", { $0.frame = nil }),
        ("off screen", { $0.bounds = .zero }), ("state back", { $0.state = "0" }), ("unread state", { $0.state = nil }),
        ("covered", { $0.hit = false }), ("sheet", { $0.sheet = true }), ("web focus", { $0.webFocus = true }),
        ("unread role", { $0.role = nil })
    ]
    for (name, change) in changes {
        var l = live
        change(&l)
        check(!AgentWide.toggleValid(record, l), "toggle undo refused: \(name)")
    }
    var none = record
    none.undo = .none
    check(!AgentWide.toggleValid(none, live), "no recorded toggle, no undo")
    // The lifecycle: a wide step that reached dispatch always leaves an entry.
    var ledger = AgentWide.UndoLedger()
    check(ledger.route == .window, "fresh: undo reaches the window move")
    ledger.finished(op: .moveWindow, wide: false, verified: true)
    check(ledger.route == .window, "after a window move: window")
    ledger.dispatched()
    ledger.finished(op: .press, wide: true, verified: false)
    check(ledger.route == .wide(.none), "unverified wide press: no undo, never the older window move")
    ledger.finished(op: .press, wide: false, verified: false)
    check(ledger.route == .wide(.none), "a refused later step does not uncover the older move")
    ledger.dispatched()
    ledger.verified(.toggle(label: "Bold", before: "0", after: "1"))
    check(ledger.route == .wide(.toggle(label: "Bold", before: "0", after: "1")), "verified checkbox: toggle undo")
    ledger.undone()
    check(ledger.route == .wide(.none), "after undoing: nothing further")
    ledger.finished(op: .undo, wide: false, verified: true)
    check(ledger.route == .wide(.none), "an undo does not clear the entry")
    ledger.finished(op: .moveWindow, wide: false, verified: true)
    check(ledger.route == .window, "a newer verified step is the one undone")
}

private func checkWideMenuLeaf() {
    check(AgentWide.menuLeaf(attributes: ["AXTitle", "AXEnabled"], children: 0, title: "Bigger"), "a plain leaf")
    check(!AgentWide.menuLeaf(attributes: ["AXTitle"], children: 1, title: "Size"), "a parent with children")
    check(!AgentWide.menuLeaf(attributes: ["AXTitle", "AXSubmenu"], children: 0, title: "Size"), "a lazy submenu attribute")
    check(!AgentWide.menuLeaf(attributes: ["AXTitle", "AXMenuItemSubmenu"], children: 0, title: "Size"), "a submenu attribute")
    check(!AgentWide.menuLeaf(attributes: ["AXTitle"], children: 0, title: "Size ▸"), "a disclosure indicator")
}
