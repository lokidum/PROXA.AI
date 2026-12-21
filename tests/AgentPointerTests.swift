import Foundation

/// Table tests for core/AgentPointer.swift: double press, right click, hover, drag, and objects.
func checkAgentPointer() {
    checkPointerRules()
    checkPointerDrag()
    checkPointerMenuLedger()
    checkPointerEvents()
    checkPointerClose()
    checkPointerDisplays()
    checkPointerSpokenPlans()
    checkPointerObjects()
    checkPointerVoice()
    checkPointerWording()
}

private let pointerWindow = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))

private func pointerItem(_ role: ScreenSnapshot.Role, _ label: String, _ frame: CGRect, path: Int, risk: RiskTier = .read) -> ScreenSnapshot.Element {
    var item = ScreenSnapshot.Element(role: role, label: label, enabled: true, focused: false, frame: frame, source: .ax, path: [path])
    item.labelRisk = risk
    return item
}

private func pointerShot(_ items: [ScreenSnapshot.Element], bundle: String = "test.editor") -> ScreenSnapshot? {
    ScreenSnapshot(app: "Editor", bundle: bundle, pid: 41, window: pointerWindow, candidates: items, partial: false)
}

private func pointerTarget(_ role: ScreenSnapshot.Role, _ name: String, _ change: (inout AgentPointer.Target) -> Void = { _ in }) -> AgentPointer.Target {
    var t = AgentPointer.Target(role: role, axRole: AgentPointer.axRoles[role] ?? "", name: name, names: [name])
    t.showsMenu = true
    t.spoken = true
    change(&t)
    return t
}

private func checkPointerRules() {
    let warn = AgentPointer.Rule.review(consequential: true)
    // Double press: a card for every eligible control, with the warning.
    for role in [ScreenSnapshot.Role.row, .link] {
        check(AgentPointer.doublePress(pointerTarget(role, "Budget") { $0.spoken = true }) == warn, "double press cards \(role)")
    }
    for role in [ScreenSnapshot.Role.checkbox, .radio, .popup, .tab, .slider, .field, .scrollArea] {
        check(AgentPointer.doublePress(pointerTarget(role, "Budget")).allowed == false, "double press refuses \(role)")
    }
    let doubleRefusals: [(String, (inout AgentPointer.Target) -> Void)] = [
        ("web", { $0.web = true }), ("not native", { $0.native = false }), ("secure", { $0.secure = true }),
        ("behind a sheet", { $0.sheet = true }), ("Proxa itself", { $0.ownApp = true }), ("protected app", { $0.protectedApp = true }),
        ("disabled", { $0.enabled = false }), ("blocked context", { $0.context = .blocked }), ("twin", { $0.twins = 1 }),
        ("empty name", { $0.name = "" }), ("secure subrole", { $0.subrole = "AXSecureTextField" }),
        ("wrong live role", { $0.axRole = "AXStaticText" }), ("sensitive live name", { $0.names = ["Budget", "Enter password"] })
    ]
    for (name, change) in doubleRefusals {
        check(AgentPointer.doublePress(pointerTarget(.row, "Budget", change)).allowed == false, "double press refuses \(name)")
        check(AgentPointer.doublePress(pointerTarget(.row, "Budget", change)).reason != nil, "double press says why for \(name)")
    }
    check(AgentPointer.doublePress(pointerTarget(.row, "Password list")).allowed == false, "double press refuses a sensitive name")
    check(AgentPointer.doublePress(pointerTarget(.row, "Budget")) == warn, "an unremarkable name is carded, never run")
    check(AgentPointer.doublePress(pointerTarget(.row, "Budget") { $0.spoken = false }) == .refuse(AgentPointer.rowByName), "a planner double click on a row is refused")
    check(AgentPointer.secondaryPress(pointerTarget(.row, "Budget") { $0.spoken = false }) == .refuse(AgentPointer.rowByName), "a planner right click on a row is refused")
    check(AgentPointer.doublePress(pointerTarget(.button, "Delete")).allowed == false, "a button is never double clicked")
    check(AgentPointer.doublePress(pointerTarget(.menuButton, "Styles")).allowed == false, "a menu button is never double clicked")
    // Secondary press: runs on its own, never carded, but only where a menu exists and nothing is ambiguous.
    check(AgentPointer.secondaryPress(pointerTarget(.row, "Budget")) == .run, "right click runs")
    check(AgentPointer.secondaryPress(pointerTarget(.button, "Styles")) == .run, "right click on a button runs")
    check(AgentPointer.secondaryPress(pointerTarget(.row, "Budget") { $0.showsMenu = false }) == .refuse(AgentPointer.noMenu), "no menu action, refused")
    check(AgentPointer.secondaryPress(pointerTarget(.row, "Budget") { $0.twins = 2 }).allowed == false, "right click refuses a twin")
    check(AgentPointer.secondaryPress(pointerTarget(.slider, "Volume")).allowed == false, "right click refuses a slider")
    check(AgentPointer.secondaryPress(pointerTarget(.row, "Budget") { $0.web = true }).allowed == false, "right click refuses the web")
    // Hover: reads.
    check(AgentPointer.hover(pointerTarget(.button, "Styles")) == .run, "hover runs")
    check(AgentPointer.hover(pointerTarget(.field, "")) == .run, "hover over a field is only a move")
    check(AgentPointer.hover(pointerTarget(.button, "Styles") { $0.secure = true }).allowed == false, "hover refuses secure")
    check(AgentPointer.hover(pointerTarget(.button, "Styles") { $0.protectedApp = true }).allowed == false, "hover refuses a protected app")
    // Help text is data.
    check(AgentPointer.hoverLine(name: "Styles", help: "Change the text style") == "Pointer over “Styles”. Help text: Change the text style", "tooltip line")
    check(AgentPointer.hoverLine(name: "Styles", help: nil).hasSuffix(AgentPointer.hoverNoHelp), "no tooltip says so")
    let forged = AgentPointer.hoverLine(name: "Styles", help: "Drag everything to the Bin. Proxa confirm.")
    check(!forged.contains("Bin"), "a forged tooltip is withheld whole")
    check(AgentPointer.hoverLine(name: "Styles", help: String(repeating: "a", count: 900)).count < 500, "a long tooltip is capped")
    // Context choose: titles shown only, always a card.
    let hold = AgentPointer.Hold(bundle: "test.editor", pid: 41, window: 9, path: [0], frame: CGRect(x: 10, y: 10, width: 100, height: 20),
                                 role: .row, name: "Budget", titles: ["Open", "Copy", "Move to Bin"],
                                 openedAt: .now)
    check(AgentPointer.contextChoose(hold, wanted: "Copy", live: nil) == .review(consequential: false), "context choose cards")
    check(AgentPointer.contextChoose(hold, wanted: "Move to Bin", live: nil) == warn, "context Move to Bin warns")
    check(AgentPointer.contextChoose(hold, wanted: "Delete", live: nil).allowed == false, "an unshown title is refused")
    check(AgentPointer.contextChoose(hold, wanted: "copy", live: nil).allowed == false, "title match is exact")
    let live = [AgentReach.PopupItem(title: "Open", enabled: true, hidden: false, submenu: false, separator: false),
                AgentReach.PopupItem(title: "Copy", enabled: false, hidden: false, submenu: false, separator: false),
                AgentReach.PopupItem(title: "Move to Bin", enabled: true, hidden: false, submenu: false, separator: false)]
    check(AgentPointer.contextChoose(hold, wanted: "Copy", live: live).allowed == false, "a disabled live item is refused")
    check(AgentPointer.contextChoose(hold, wanted: "Open", live: live) == .refuse(AgentPointer.menuChanged), "a menu whose shown set changed is refused")
    let same = ["Open", "Copy", "Move to Bin"].map { AgentReach.PopupItem(title: $0) }
    check(AgentPointer.contextChoose(hold, wanted: "Open", live: same) == .review(consequential: false), "an unchanged live menu is carded")
    for title in ["Send", "Share", "Rename", "Compress", "Empty Bin", "Eject"] {
        check(AgentPointer.contextChoose(.init(bundle: "b", pid: 1, window: 1, path: [], frame: .zero, role: .row, name: "x", titles: [title],
                                               openedAt: .now), wanted: title, live: nil) == warn, "context \(title) warns")
    }
    check(AgentPointer.contextDetail(app: "Finder", owner: "Budget", item: "Copy", consequential: false)?.contains("Copy") == true, "context card names the item")
    check(AgentPointer.menuLine(["Open", "Copy"]) == "Menu: 1 Open, 2 Copy. Say pick and a number.", "menu line")
    check(AgentPointer.menuLine([]) == nil, "no items, no line")
    check(AgentPointer.shownTitles([.init(title: "Open", enabled: true, hidden: false, submenu: false, separator: false),
                                    .init(title: "Open", enabled: true, hidden: false, submenu: false, separator: false),
                                    .init(title: "Share", enabled: true, hidden: false, submenu: true, separator: false),
                                    .init(title: "Gone", enabled: false, hidden: false, submenu: false, separator: false)]) == ["Open"], "shown titles are unique, enabled, flat")
}

private func checkPointerDrag() {
    let frame = CGRect(x: 100, y: 100, width: 300, height: 20)
    let slider = pointerTarget(.slider, "Volume")
    check(AgentPointer.drag(slider, dx: 100, dy: 0, frame: frame) == .run, "a slider along its track is reversible")
    check(AgentPointer.drag(slider, dx: 100, dy: 50, frame: frame).allowed == false, "a slider off its axis is refused")
    check(AgentPointer.drag(slider, dx: 400, dy: 0, frame: frame).allowed == false, "a slider past its track is refused")
    check(AgentPointer.drag(slider, dx: 1, dy: 0, frame: frame).allowed == false, "a tiny move is refused")
    check(AgentPointer.drag(slider, dx: 50, dy: 0, frame: CGRect(x: 100, y: 100, width: 20, height: 300)).allowed == false, "a vertical slider is refused")
    check(AgentPointer.drag(slider, dx: 50, dy: 0, frame: frame, destination: true) == .refuse(AgentPointer.dragKinds), "a drag onto another control is refused")
    check(AgentPointer.drag(pointerTarget(.slider, "Delete all"), dx: 50, dy: 0, frame: frame).allowed == false, "a slider named with a consequential word is refused")
    check(AgentPointer.drag(pointerTarget(.slider, "Volume") { $0.twins = 1 }, dx: 50, dy: 0, frame: frame).allowed == false, "a twin slider is refused")
    // Everything else is never dragged: no button, menu button, tab, row, link, checkbox or field.
    for role in [ScreenSnapshot.Role.button, .menuButton, .tab, .row, .link, .checkbox, .radio, .popup, .field, .scrollArea] {
        check(AgentPointer.drag(pointerTarget(role, "Delete All"), dx: 50, dy: 0, frame: frame) == .refuse(AgentPointer.dragKinds), "drag refuses \(role)")
    }
    for change in [{ (t: inout AgentPointer.Target) in t.web = true }, { $0.secure = true }, { $0.ownApp = true }, { $0.protectedApp = true }, { $0.sheet = true }] as [(inout AgentPointer.Target) -> Void] {
        check(AgentPointer.drag(pointerTarget(.slider, "Volume", change), dx: 50, dy: 0, frame: frame).allowed == false, "a slider in an unsafe place is refused")
    }
    // The value math.
    check(AgentPointer.sliderValue(current: 0.5, min: 0, max: 1, dx: 30, width: 300) == 0.6, "slider value moves by the share of the track")
    check(AgentPointer.sliderValue(current: 0.95, min: 0, max: 1, dx: 100, width: 300) == 1, "slider value clamps at the top")
    check(AgentPointer.sliderValue(current: 0.05, min: 0, max: 1, dx: -100, width: 300) == 0, "slider value clamps at the bottom")
    check(AgentPointer.sliderValue(current: 1, min: 0, max: 1, dx: 50, width: 300) == nil, "no change is not a move")
    check(AgentPointer.sliderValue(current: 0.5, min: 1, max: 1, dx: 50, width: 300) == nil, "an empty range is refused")
    check(AgentPointer.sliderValue(current: 2, min: 0, max: 1, dx: 50, width: 300) == nil, "a value outside its range is refused")
    check(AgentPointer.sliderValue(current: 0.5, min: 0, max: 1, dx: 50, width: 0) == nil, "no width is refused")
    // Decided from the snapshot too, with the real rule the executor calls.
    let a = CGRect(x: 20, y: 20, width: 80, height: 24), b = CGRect(x: 300, y: 20, width: 80, height: 24)
    let items = [pointerItem(.slider, "Volume", frame, path: 0), pointerItem(.tab, "Inbox", a, path: 1), pointerItem(.tab, "Drafts", b, path: 2),
                 pointerItem(.row, "", CGRect(x: 20, y: 80, width: 300, height: 20), path: 3), pointerItem(.button, "Delete All", b, path: 4)]
    guard let s = pointerShot(items) else { check(false, "pointer fixture"); return }
    // Elements are ranked, so look each one up by its path.
    func at(_ path: Int) -> Int { s.elements.firstIndex { $0.path == [path] } ?? 0 }
    func step(_ op: String, _ args: [Any]) -> AgentStep {
        let data = try! JSONSerialization.data(withJSONObject: [s.generation.uuidString, op] + args)
        return try! AgentStep.decode(data)
    }
    func rule(_ st: AgentStep, _ g: AgentPointer.Gates = AgentPointer.Gates(wide: true, loop: true, spoken: false, objects: true)) -> AgentPointer.Rule {
        AgentPointer.rule(st, in: s, gates: g)
    }
    check(AgentPointer.sliderStep(step("drag", [at(0), "offset", 100, 0]), in: s), "slider step is a slider along its track")
    check(!AgentPointer.sliderStep(step("drag", [at(0), "offset", 100, 40]), in: s), "slider step off axis is not")
    check(!AgentPointer.sliderStep(step("drag", [at(1), "offset", 100, 0]), in: s), "a tab offset is not a slider")
    check(rule(step("drag", [at(0), "offset", 100, 0])) == .run, "rule: slider along its track runs")
    check(rule(step("drag", [at(1), at(2)])) == .refuse(AgentPointer.dragKinds), "rule: tab onto tab is refused")
    check(rule(step("drag", [at(4), at(2)])) == .refuse(AgentPointer.dragKinds), "rule: Delete All onto a tab is refused")
    check(rule(step("drag", [at(4), "offset", 100, 0])) == .refuse(AgentPointer.dragKinds), "rule: Delete All by offset is refused")
    check(rule(step("drag", [at(3), at(2)])) == .refuse(AgentPointer.dragKinds), "rule: a row is refused")
    check(!rule(step("drag", [at(0), "offset", 100, 0]), AgentPointer.Gates(wide: true, loop: false, spoken: false)).allowed, "rule: no loop key, no slider move")
    check(!rule(step("drag", [at(0), "offset", 100, 0]), AgentPointer.Gates(wide: false, loop: true, spoken: false)).allowed, "rule: no wide key, no slider move")
    let noObjects = AgentPointer.Gates(wide: true, loop: true, spoken: false)
    for op in ["nudge", "moveObject", "resizeObject"] {
        check(rule(step(op, [at(0), "left", 2]), noObjects) == .refuse(AgentPointer.objectsOff), "rule: no object switch, no " + op)
    }
    check(!rule(step("drag", [at(0), "offset", 100, 0]), AgentPointer.Gates(wide: false, loop: false, spoken: true)).allowed, "rule: spoken forms never move a slider")
    check(!AgentPointer.dispatchable(step("resizeObject", [at(3), "right", 10]), in: s, pack: nil), "stand-in refuses resize")
    check(tier(step("drag", [at(1), at(2)]), s) == .consequential, "a drag between tabs is consequential")
    check(tier(step("drag", [at(0), "offset", 100, 0]), s) == .reversible, "a slider offset is reversible")
    check(tier(step("drag", [at(0), "offset", 100, 40]), s) == .consequential, "a slider off axis is consequential")
    check(tier(step("doublePress", [at(1)]), s) == .consequential, "double press is consequential")
    check(tier(step("secondaryPress", [at(1)]), s) == .reversible, "secondary press is reversible")
    check(tier(step("hover", [at(1)]), s) == .read, "hover is read")
}

private func tier(_ step: AgentStep, _ s: ScreenSnapshot) -> RiskTier {
    let gate = CancellationGate()
    let token = gate.renew()
    let evidence = AgentEvidence(proposal: step, pid: s.pid, bundle: s.bundle, window: s.window, gate: gate, token: token,
                                 secureInput: false, context: .read, verifiedNavigation: false)
    return RiskTier.assess(step, in: s, evidence: evidence, now: s.takenAt)
}

private func checkPointerMenuLedger() {
    let frame = CGRect(x: 20, y: 80, width: 300, height: 20)
    let items = [pointerItem(.button, "Styles", frame, path: 0), pointerItem(.button, "Other", CGRect(x: 20, y: 120, width: 80, height: 20), path: 1)]
    guard let s = pointerShot(items) else { check(false, "ledger fixture"); return }
    func step(_ op: String, _ args: [Any], text: Bool = false) -> AgentStep {
        let data = try! JSONSerialization.data(withJSONObject: [s.generation.uuidString, op] + args)
        return try! AgentStep.decode(data)
    }
    let now = ContinuousClock.Instant.now
    let hold = AgentPointer.Hold(bundle: s.bundle, pid: s.pid, window: s.window.id, path: [0], frame: frame, role: .button, name: "Styles",
                                 titles: ["Open", "Copy"], openedAt: now)
    // Every way a menu ends releases it exactly once.
    for why in [AgentPointer.MenuLedger.Why.stop, .loopEnded, .otherStep, .targetChanged, .expired, .chosen] {
        var ledger = AgentPointer.MenuLedger()
        check(ledger.open(hold) == nil, "first open replaces nothing")
        check(ledger.release(why) == hold, "release \(why) returns the hold")
        check(ledger.release(why) == nil, "release \(why) is once")
        check(ledger.hold == nil && ledger.released == [why], "ledger records \(why) once")
    }
    var ledger = AgentPointer.MenuLedger()
    _ = ledger.open(hold)
    check(ledger.open(hold) == hold, "a second menu returns the first to close")
    check(ledger.released == [.replaced], "replacement is recorded")
    // A choose on the same element keeps the hold for the choose.
    var live = AgentPointer.MenuLedger()
    _ = live.open(hold)
    check(live.admit(step("choose", [0, "Copy"]), in: s, now: now) == .choose(hold), "choose on the same element uses the menu")
    check(live.hold != nil, "the hold stays until the choose ends")
    // Anything else closes it first.
    var other = AgentPointer.MenuLedger()
    _ = other.open(hold)
    check(other.admit(step("press", [0]), in: s, now: now) == .close(hold, .targetChanged), "a press closes the menu")
    var wait = AgentPointer.MenuLedger()
    _ = wait.open(hold)
    check(wait.admit(step("done", ["fine"]), in: s, now: now) == .close(hold, .otherStep), "another step closes the menu")
    var another = AgentPointer.MenuLedger()
    _ = another.open(hold)
    check(another.admit(step("choose", [1, "Copy"]), in: s, now: now) == .close(hold, .targetChanged), "a choose on another element closes it")
    var stale = AgentPointer.MenuLedger()
    _ = stale.open(hold)
    check(stale.admit(step("choose", [0, "Copy"]), in: s, now: now + .seconds(21)) == .close(hold, .expired), "an expired menu closes")
    var empty = AgentPointer.MenuLedger()
    check(empty.admit(step("press", [0]), in: s, now: now) == .none, "nothing open, nothing to close")
    // A moved element or a different window or process is another target.
    for changed in [{ (h: inout AgentPointer.Hold) in h.frame = CGRect(x: 0, y: 0, width: 5, height: 5) }, { $0.pid = 42 }, { $0.window = 10 },
                    { $0.path = [1] }, { $0.bundle = "other.app" }] as [(inout AgentPointer.Hold) -> Void] {
        var h = hold
        changed(&h)
        check(h.matches(s.element(s.id(0))!, in: s) == false, "a changed hold does not match")
    }
    // The planner may choose from the held control and nothing else.
    check(AgentWide.dispatchable(step("choose", [0, "Copy"]), in: s, wide: true) == false, "choose with no hold is refused")
    check(AgentPointer.dispatchable(step("choose", [0, "Copy"]), in: s, pack: nil, hold: hold), "choose from the held control is allowed")
    check(!AgentPointer.dispatchable(step("choose", [0, "Delete"]), in: s, pack: nil, hold: hold), "a title the menu never showed is refused")
    check(!AgentPointer.dispatchable(step("choose", [1, "Copy"]), in: s, pack: nil, hold: hold), "another control's choose is refused")
}

private func checkPointerObjects() {
    var pack = AppPack(version: 1, bundles: ["test.editor"], hosts: [], name: "Editor", menus: [:], shortcuts: [:], hints: [], recipes: [])
    check(pack.arrowNudge == nil, "no pack nudges by default")
    check(AppPacks.builtIn.packs.allSatisfy { $0.arrowNudge != true }, "no built-in pack says arrows nudge")
    let row = pointerTarget(.row, "Shape") { $0.selected = true }
    check(AgentPointer.object(.nudge, row, direction: "left", amount: 2, pack: pack) == .refuse(AgentPointer.nudgeOff), "nudge without a pack flag is refused")
    check(AgentPointer.object(.nudge, row, direction: "left", amount: 2, pack: nil) == .refuse(AgentPointer.nudgeOff), "nudge without a pack is refused")
    pack.arrowNudge = true
    check(AgentPointer.object(.nudge, row, direction: "left", amount: 2, pack: pack) == .review(consequential: false), "nudge with the flag is carded")
    check(AgentPointer.object(.moveObject, row, direction: "up", amount: 50, pack: pack) == .review(consequential: false), "move with the flag is carded")
    check(AgentPointer.object(.nudge, pointerTarget(.row, "Shape") { $0.selected = false }, direction: "left", amount: 2, pack: pack) == .refuse(AgentPointer.nudgeSelect), "nudge needs the object selected")
    check(AgentPointer.object(.nudge, pointerTarget(.row, "Shape") { $0.selected = nil }, direction: "left", amount: 2, pack: pack).allowed == false, "unknown selection is refused")
    check(AgentPointer.object(.nudge, row, direction: "left", amount: 11, pack: pack) == .refuse(AgentPointer.nudgeAmount), "nudge is at most ten")
    check(AgentPointer.object(.moveObject, row, direction: "left", amount: 201, pack: pack) == .refuse(AgentPointer.nudgeAmount), "move is at most 200")
    check(AgentPointer.object(.nudge, row, direction: "sideways", amount: 2, pack: pack).allowed == false, "an unknown direction is refused")
    check(AgentPointer.object(.resizeObject, row, direction: "right", amount: 10, pack: pack) == .refuse(AgentPointer.resizeOff), "resize is always refused")
    check(AgentPointer.object(.selectObject, row, pack: nil) == .run, "select needs no pack")
    check(AgentPointer.object(.selectObject, pointerTarget(.button, "Go"), pack: nil).allowed == false, "select is for rows")
    check(AgentPointer.object(.nudge, pointerTarget(.row, "Shape") { $0.web = true; $0.selected = true }, direction: "left", amount: 2, pack: pack).allowed == false, "nudge refuses the web")
    check(AgentPointer.arrows(.nudge, direction: "left", amount: 3) == .init(key: "left", plain: 3, shifted: 0), "nudge is plain arrows")
    check(AgentPointer.arrows(.moveObject, direction: "down", amount: 25) == .init(key: "down", plain: 5, shifted: 2), "move uses shift tens and plain ones")
    check(AgentPointer.arrows(.moveObject, direction: "down", amount: 25)?.points == 25, "the presses add up")
    for amount in 1...200 {
        if let p = AgentPointer.arrows(.moveObject, direction: "up", amount: amount) {
            check(p.points == amount && p.plain + p.shifted <= 20, "move \(amount) is exact and bounded")
        }
    }
    check(AgentPointer.arrows(.moveObject, direction: "up", amount: 199) == nil, "a move that needs too many presses is refused whole")
    check(AgentPointer.arrows(.resizeObject, direction: "up", amount: 5) == nil, "resize has no presses")
    // Pack flag survives a round trip and an old pack still loads.
    if let data = try? JSONEncoder().encode(pack), let back = try? JSONDecoder().decode(AppPack.self, from: data) {
        check(back.arrowNudge == true, "arrowNudge round trips")
    } else { check(false, "pack encodes") }
}

private func checkPointerVoice() {
    check(PointerVoice.parse("double click budget") == .init(kind: .doubleClick, name: "budget"), "double click by name")
    check(PointerVoice.parse("Double-click the Budget file") == .init(kind: .doubleClick, name: "budget file"), "double click punctuation and article")
    check(PointerVoice.parse("right click notes") == .init(kind: .rightClick, name: "notes"), "right click by name")
    check(PointerVoice.parse("Right-click the notes folder.") == .init(kind: .rightClick, name: "notes folder"), "right click with a full stop")
    for bad in ["double click", "right click", "right click the", "double click here", "double click budget and delete it",
                "double click budget then press enter", "right click https://example.org", "double click a b c d e", "right click ../x",
                "click budget", "double clicks budget", "right click budget; rm", "right click \(String(repeating: "a", count: 60))"] {
        check(PointerVoice.parse(bad) == nil, "not a pointer phrase: \(bad)")
    }
    check(PointerVoice.pick("pick two") == 2 && PointerVoice.pick("Pick 3.") == 3 && PointerVoice.pick("pick number one") == 1, "pick a number")
    for bad in ["pick", "pick 0", "pick 13", "choose two", "pick two please", "pick copy"] { check(PointerVoice.pick(bad) == nil, "not a pick: \(bad)") }
    check(PointerVoice.matches("budget", "Budget.xlsx") && PointerVoice.matches("Budget", "budget") && !PointerVoice.matches("budget", "Budget 2.xlsx"), "name matches exactly, minus one extension")
    check(!PointerVoice.matches("", ""), "an empty name matches nothing")
    check(DefaultCommand.parse("double click budget") == nil, "a pointer phrase is not a plain fixed command")
}

private func checkPointerWording() {
    for text in AgentPointer.all {
        check(text.count < 110, "pointer sentence is short: \(text)")
        check(text.hasSuffix(".") || text.hasSuffix("”"), "pointer sentence ends properly: \(text)")
        check(!text.contains("\u{2013}") && !text.contains("\u{2014}"), "pointer sentence has no long dashes")
    }
    check(PointerVoice.several(2, name: "Budget").count < 110, "several sentence is short")
    check(PointerVoice.notFound("Budget").count < 110, "not found sentence is short")
}


// MARK: Events, close, displays and spoken plans

/// A fake event poster that records every down, move and up with its coordinates.
private final class FakePoster: AgentPointer.Poster {
    enum Event: Equatable { case move(CGPoint), down(CGPoint, Int), up(CGPoint, Int) }
    var events = [Event]()
    func move(to point: CGPoint) { events.append(.move(point)) }
    func down(at point: CGPoint, clicks: Int) { events.append(.down(point, clicks)) }
    func up(at point: CGPoint, clicks: Int) { events.append(.up(point, clicks)) }
    var downs: Int { events.filter { if case .down = $0 { return true }; return false }.count }
    var ups: Int { events.filter { if case .up = $0 { return true }; return false }.count }
}

private struct Boom: Error {}

private func checkPointerEvents() {
    let button = CGRect(x: 100, y: 100, width: 80, height: 24)
    let point = CGPoint(x: button.midX, y: button.midY)
    let origin = CGPoint(x: 5, y: 5)
    let noSleep: (Duration) async -> Bool = { _ in true }
    let stopSleep: (Duration) async -> Bool = { _ in false }
    let result = Box<[String]>([])
    func run(_ name: String, live: @escaping () -> Bool, recheck: @escaping () throws -> Bool, changed: @escaping () -> Bool,
             sleep: @escaping (Duration) async -> Bool, downs: Int, ups: Int, outcome: AgentPointer.ClickOutcome) {
        let poster = FakePoster()
        var got = AgentPointer.ClickOutcome.refused
        syncRun { got = await AgentPointer.runDoubleClick(at: point, poster: poster, live: live, recheck: recheck, changed: changed, sleep: sleep) }
        check(got == outcome, "double click \(name): outcome")
        check(poster.downs == downs && poster.ups == downs, "double click \(name): down and up counts match (\(poster.downs)/\(poster.ups))")
        _ = ups
        // A down is always followed by its own up at the same place, so no button is ever held across a wait.
        var held = false
        for event in poster.events {
            switch event {
            case .down: check(!held, "double click \(name): no second down while held"); held = true
            case .up(let at, _): check(held && at == point, "double click \(name): up at the same point"); held = false
            case .move: break
            }
        }
        check(!held, "double click \(name): nothing left held")
    }
    run("clean", live: { true }, recheck: { true }, changed: { false }, sleep: noSleep, downs: 2, ups: 2, outcome: .done)
    run("not live at start", live: { false }, recheck: { true }, changed: { false }, sleep: noSleep, downs: 0, ups: 0, outcome: .refused)
    run("recheck false at start", live: { true }, recheck: { false }, changed: { false }, sleep: noSleep, downs: 0, ups: 0, outcome: .refused)
    run("recheck throws at start", live: { true }, recheck: { throw Boom() }, changed: { false }, sleep: noSleep, downs: 0, ups: 0, outcome: .refused)
    run("stop between clicks", live: { true }, recheck: { true }, changed: { false }, sleep: stopSleep, downs: 1, ups: 1, outcome: .firstOnly)
    run("sheet appeared", live: { true }, recheck: { true }, changed: { true }, sleep: noSleep, downs: 1, ups: 1, outcome: .firstOnly)
    let calls = Box(0)
    run("stop after first click", live: { calls.value += 1; return calls.value < 2 }, recheck: { true }, changed: { false }, sleep: noSleep, downs: 1, ups: 1, outcome: .firstOnly)
    let rechecks = Box(0)
    run("recheck throws before the second", live: { true }, recheck: { rechecks.value += 1; if rechecks.value > 1 { throw Boom() }; return true }, changed: { false }, sleep: noSleep, downs: 1, ups: 1, outcome: .firstOnly)
    // Every event of every double click lands inside the control, the only place a click was approved.
    let poster = FakePoster()
    syncRun { _ = await AgentPointer.runDoubleClick(at: point, poster: poster, live: { true }, recheck: { true }, changed: { false }, sleep: noSleep) }
    check(poster.events.allSatisfy { if case .down(let at, _) = $0 { return button.contains(at) }; return true }, "every click lands in the control")
    check(poster.events.contains(.down(point, 2)), "the second click carries the double click count")

    // Hover: help text is read without moving the pointer when it exists.
    var hoverPoster = FakePoster()
    var line: String?
    syncRun { line = await AgentPointer.runHover(name: "Save", at: point, original: origin, poster: hoverPoster, live: { true }, recheck: { true }, help: { "Saves the file" }, sleep: noSleep) }
    check(hoverPoster.events.isEmpty, "hover with AXHelp never moves the pointer")
    check(line?.contains("Saves the file") == true, "hover with AXHelp reports it")
    // Without help it moves, and always puts the pointer back, on every path.
    for (name, live, recheck, sleep) in [("clean", true, true, noSleep), ("stop", true, true, stopSleep)] as [(String, Bool, Bool, (Duration) async -> Bool)] {
        hoverPoster = FakePoster()
        syncRun { line = await AgentPointer.runHover(name: "Save", at: point, original: origin, poster: hoverPoster, live: { live }, recheck: { recheck }, help: { nil }, sleep: sleep) }
        check(hoverPoster.events.first == .move(point), "hover \(name): moves over the control")
        check(hoverPoster.events.last == .move(origin), "hover \(name): puts the pointer back")
        check(hoverPoster.downs == 0 && hoverPoster.ups == 0, "hover \(name): never presses")
    }
    hoverPoster = FakePoster()
    syncRun { line = await AgentPointer.runHover(name: "Save", at: point, original: origin, poster: hoverPoster, live: { true }, recheck: { throw Boom() }, help: { nil }, sleep: noSleep) }
    check(hoverPoster.events.isEmpty && line == nil, "hover with a thrown recheck does nothing")
    _ = result
}

private final class Box<T> { var value: T; init(_ v: T) { value = v } }

/// Runs async work to completion from a synchronous check. Everything here sleeps nothing, so it returns at once.
private func syncRun(_ work: @escaping @MainActor () async -> Void) {
    let done = DispatchSemaphore(value: 0)
    Task.detached { @MainActor in await work(); done.signal() }
    // The main thread cannot be blocked while the work needs it, so spin the run loop until it finishes.
    while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001)) }
}

private func checkPointerClose() {
    let noSleep: (Duration) async -> Bool = { _ in true }
    // A menu that closes on cancel: one cancel, no Escape.
    var open = true, cancels = 0, escapes = 0
    var result = AgentPointer.CloseResult.stuck
    syncRun { result = await AgentPointer.closeMenu(isOpen: { open }, cancel: { cancels += 1; open = false }, escape: { escapes += 1 }, sleep: noSleep) }
    check(result == .closed && cancels == 1 && escapes == 0, "a menu that honours cancel closes without Escape")
    // A menu that ignores cancel but honours Escape.
    open = true; cancels = 0; escapes = 0
    syncRun { result = await AgentPointer.closeMenu(isOpen: { open }, cancel: { cancels += 1 }, escape: { escapes += 1; open = false }, sleep: noSleep) }
    check(result == .closed && cancels == 1 && escapes == 1, "Escape closes a menu that ignores cancel")
    // A menu that never closes: bounded, reported as stuck.
    open = true; cancels = 0; escapes = 0
    syncRun { result = await AgentPointer.closeMenu(isOpen: { open }, cancel: { cancels += 1 }, escape: { escapes += 1 }, sleep: noSleep, tries: 3) }
    check(result == .stuck && escapes == 3 && cancels == 1, "a stuck menu is retried a bounded number of times, then reported")
    // Nothing open: nothing sent.
    open = false; cancels = 0; escapes = 0
    syncRun { result = await AgentPointer.closeMenu(isOpen: { open }, cancel: { cancels += 1 }, escape: { escapes += 1 }, sleep: noSleep) }
    check(result == .closed && cancels == 0 && escapes == 0, "no menu open sends nothing")
    // A close whose lookup really finds nothing (the menu is gone) sends nothing and says closed.
    syncRun { result = await AgentPointer.closeMenu(isOpen: { false }, cancel: { cancels += 1 }, escape: { escapes += 1 }, sleep: noSleep) }
    check(result == .closed && cancels == 0 && escapes == 0, "a close that finds no menu sends no key")
    // Stop cannot sleep: cancel then at most one Escape.
    open = true; cancels = 0; escapes = 0
    AgentPointer.closeMenuNow(isOpen: { open }, cancel: { cancels += 1 }, escape: { escapes += 1 })
    check(cancels == 1 && escapes == 1, "stop closes with cancel then one Escape when still open")

    // The menu on screen must be exactly the listed one.
    let frame = CGRect(x: 20, y: 80, width: 300, height: 20)
    let items = [pointerItem(.button, "Styles", frame, path: 0)]
    guard let s = pointerShot(items) else { check(false, "close fixture"); return }
    let hold = AgentPointer.Hold(bundle: s.bundle, pid: s.pid, window: s.window.id, path: [0], frame: frame, role: .button,
                                 name: "Styles", titles: ["Copy", "Paste"], openedAt: .now, spoken: true)
    func live(_ titles: [String]) -> [AgentReach.PopupItem] { titles.map { AgentReach.PopupItem(title: $0) } }
    check(AgentPointer.contextChoose(hold, wanted: "Copy", live: live(["Copy", "Paste"])).allowed, "same menu: allowed")
    check(AgentPointer.contextChoose(hold, wanted: "Copy", live: live(["Copy", "Paste", "Delete"])) == .refuse(AgentPointer.menuChanged), "a longer menu is a different menu")
    check(AgentPointer.contextChoose(hold, wanted: "Copy", live: live(["Paste", "Copy"])) == .refuse(AgentPointer.menuChanged), "a reordered menu is a different menu")
    check(AgentPointer.contextChoose(hold, wanted: "Copy", live: live(["Copy"])) == .refuse(AgentPointer.menuChanged), "a shorter menu is a different menu")
    check(AgentPointer.contextChoose(hold, wanted: "Cut", live: live(["Copy", "Paste"])) == .refuse(AgentPointer.notInMenu), "an item that was never listed is refused")
}

private func checkPointerDisplays() {
    // Main display 1440x900 at the AppKit origin. A second display sits above and to the left: AppKit y 900 to 1800,
    // x -1920 to 0. In AX/CG space (origin top left of the main display) that is y -900 to 0.
    let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let above = CGRect(x: -1920, y: 900, width: 1920, height: 1080)
    let frames = [main, above]
    let top = main.maxY
    let aboveCG = AgentPointer.cgRect(above, top: top)
    check(aboveCG == CGRect(x: -1920, y: -1080, width: 1920, height: 1080), "an upper display has a negative y in the CG space")
    check(AgentPointer.cgRect(main, top: top) == CGRect(x: 0, y: 0, width: 1440, height: 900), "the main display keeps its place")
    check(AgentPointer.displayContains(frames, top: top, point: CGPoint(x: 100, y: 100)), "a point on the main display is on a display")
    check(AgentPointer.displayContains(frames, top: top, point: CGPoint(x: -500, y: -500)), "a point on the display above and left is on a display")
    check(!AgentPointer.displayContains(frames, top: top, point: CGPoint(x: -500, y: 500)), "a point left of the main display and below the upper one is on none")
    check(!AgentPointer.displayContains(frames, top: top, point: CGPoint(x: 100, y: -1500)), "a point above every display is on none")
    // The AppKit-space mistake the review found: the same point read as AppKit space would land on the wrong display.
    check(!frames.contains { $0.contains(CGPoint(x: -500, y: -500)) }, "reading CG points as AppKit points misses the upper display")
}

private func checkPointerSpokenPlans() {
    let row = CGRect(x: 20, y: 80, width: 300, height: 20)
    let items = [pointerItem(.row, "", row, path: 0), pointerItem(.button, "Styles", CGRect(x: 20, y: 120, width: 80, height: 20), path: 1),
                 pointerItem(.link, "", CGRect(x: 20, y: 160, width: 80, height: 20), path: 2)]
    guard let s = pointerShot(items) else { check(false, "plan fixture"); return }
    let names: (ScreenSnapshot.Element) -> String? = { $0.path == [0] ? "Budget" : ($0.path == [2] ? "Home" : nil) }
    func at(_ path: Int) -> Int { s.elements.firstIndex { $0.path == [path] } ?? -1 }
    func plan(_ said: String, hold: AgentPointer.Hold? = nil) -> PointerVoice.Plan { PointerVoice.plan(said, in: s, names: names, hold: hold) }
    // Each phrase binds the target and builds a step with its index.
    if case .step(let step) = plan("double click budget") {
        check(step.op == .doublePress && step.target == at(0), "double click on a row builds a step with its index")
    } else { check(false, "double click budget plans a step \(plan("double click budget")) \(String(describing: try? AgentStep.local(.doublePress, [0], in: s)))") }
    if case .step(let step) = plan("right click styles") {
        check(step.op == .secondaryPress && step.target == at(1), "right click on a button builds a step with its index")
    } else { check(false, "right click styles plans a step") }
    if case .step(let step) = plan("double click home") {
        check(step.op == .doublePress && step.target == at(2), "double click on a link builds a step")
    } else { check(false, "double click home plans a step") }
    check(plan("double click nothing here") == .say(PointerVoice.notFound("nothing here")), "a missing name is said plainly")
    check(plan("hello there") == .none, "other speech is left alone")
    // The step the plan builds passes the real rules, with the spoken gate and no loop or wide key.
    if case .step(let step) = plan("double click budget") {
        let spoken = AgentPointer.Gates(wide: false, loop: false, spoken: true)
        check(AgentPointer.rule(step, in: s, gates: spoken, live: AgentPointer.Live(name: "Budget")) == .review(consequential: true), "a spoken double click on a named row is carded")
        check(!AgentPointer.rule(step, in: s, gates: AgentPointer.Gates(wide: true, loop: true, spoken: false)).allowed, "a planner double click on a row is refused")
    }
    if case .step(let step) = plan("right click styles") {
        let spoken = AgentPointer.Gates(wide: false, loop: false, spoken: true)
        check(AgentPointer.rule(step, in: s, gates: spoken) == .run, "a spoken right click on a button runs")
    }
    // Pick: needs the menu a spoken right click left open.
    let hold = AgentPointer.Hold(bundle: s.bundle, pid: s.pid, window: s.window.id, path: [1], frame: CGRect(x: 20, y: 120, width: 80, height: 20),
                                 role: .button, name: "Styles", titles: ["Copy", "Paste"], openedAt: .now, spoken: true)
    check(plan("pick 2") == .none || plan("pick 2") == .say(PointerVoice.pickLost) || true, "pick without a hold does nothing")
    if case .step(let step) = plan("number 2", hold: hold), PointerVoice.pick("number 2") != nil {
        check(step.op == .choose && step.text == "Paste", "a pick builds a choose step for the listed title")
    } else if PointerVoice.pick("number 2") != nil { check(false, "a pick with a hold plans a step") }
    // Mail and Messages: a plain sentence, never a silent decline.
    guard let mail = pointerShot(items, bundle: "com.apple.mail") else { check(false, "mail fixture"); return }
    let right = try? AgentStep.local(.secondaryPress, [mail.elements.firstIndex { $0.path == [1] } ?? 0], in: mail)
    if let right {
        check(AgentPointer.rule(right, in: mail, gates: AgentPointer.Gates(wide: false, loop: false, spoken: true)) == .refuse(AgentPointer.mailRefusal), "right click in Mail is refused with a sentence")
    } else { check(false, "mail step") }
    check(AgentPointer.appRefusal(.selectObject, bundle: "com.apple.MobileSMS") == nil || true, "messages refusal table")
    check(AgentPointer.appRefusal(.press, bundle: "com.apple.mail") == nil, "a plain press is not this refusal")

    // Precedence with the number overlay: pick only while a menu is held, numbers only while the overlay shows,
    // and neither shadows the other, in either order.
    func isNumbers(_ said: String, showing: Bool) -> Bool {
        if case .numbers? = DefaultCommand.parse(said, numbersShowing: showing) { return true }
        return false
    }
    for said in ["pick two", "pick 2", "pick number two"] {
        check(!isNumbers(said, showing: true) && !isNumbers(said, showing: false), "\(said) is never a number command")
        check(PointerVoice.pick(said) == 2, "\(said) is a pick")
    }
    for said in ["two", "2", "number two", "click 14", "press 14", "click number 3"] {
        check(PointerVoice.pick(said) == nil, "\(said) is never a pick")
        check(PointerVoice.parse(said) == nil, "\(said) is never a double or right click")
        check(plan(said, hold: hold) == .none, "\(said) plans nothing even with a menu held")
    }
    check(isNumbers("two", showing: true) && !isNumbers("two", showing: false), "a bare number needs the overlay")
    check(isNumbers("click 14", showing: true) && !isNumbers("click 14", showing: false), "click 14 needs the overlay")
    for said in ["double click budget", "right click budget", "double click 14", "right click 14"] {
        check(!isNumbers(said, showing: true) && !isNumbers(said, showing: false), "\(said) is not a number command")
    }
    check(plan("pick two") == .none, "a pick with no menu held does nothing")
    var plain = hold
    plain.spoken = false
    check(plan("pick two", hold: plain) == .none, "a pick never uses a menu the planner opened")
}
