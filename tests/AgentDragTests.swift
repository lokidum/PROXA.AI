import Foundation

/// Table tests for core/AgentDrag.swift: general drag and drop behind `proxa.pointer.drag`. Pure values and a
/// recording poster only. No real mouse event is ever posted here.
func checkAgentDrag() {
    checkDragRulesFromSnapshot()
    checkDragProblems()
    checkDragTiers()
    checkDragRechecks()
    checkDragGrip()
    checkDragVerify()
    checkDragRelease()
    checkDragDropWindow()
    checkDragWording()
}

private let dragWindow = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))

private func dragItem(_ role: ScreenSnapshot.Role, _ label: String, _ frame: CGRect, path: Int,
                      source: ScreenSnapshot.Source = .ax, enabled: Bool = true) -> ScreenSnapshot.Element {
    ScreenSnapshot.Element(role: role, label: label, enabled: enabled, focused: false, frame: frame, source: source, path: [path])
}

private func dragShot(_ items: [ScreenSnapshot.Element], host: String? = nil,
                      takenAt: ContinuousClock.Instant = .now) -> ScreenSnapshot? {
    ScreenSnapshot(app: "Files", bundle: "test.files", pid: 41, window: dragWindow, host: host, candidates: items,
                   partial: false, takenAt: takenAt)
}

private func dragStep(_ s: ScreenSnapshot, _ args: [Any]) -> AgentStep? {
    guard let data = try? JSONSerialization.data(withJSONObject: [s.generation.uuidString, "drag"] + args) else { return nil }
    return try? AgentStep.decode(data)
}

private let rowA = CGRect(x: 20, y: 80, width: 200, height: 20)
private let rowB = CGRect(x: 20, y: 120, width: 200, height: 20)

/// What the snapshot reader really produces: rows with empty names (core/ScreenSnapshot.swift never names a row),
/// lists, buttons and tabs with names, and a vision guess. Accessibility never gives `.item`.
private func dragFixture() -> [ScreenSnapshot.Element] {
    [dragItem(.row, "", rowA, path: 0),
     dragItem(.row, "", rowB, path: 1),
     dragItem(.scrollArea, "Projects", CGRect(x: 0, y: 200, width: 800, height: 300), path: 2),
     dragItem(.button, "Delete", CGRect(x: 600, y: 20, width: 80, height: 24), path: 3),
     dragItem(.tab, "Drafts", CGRect(x: 400, y: 20, width: 80, height: 24), path: 4),
     dragItem(.link, "Help", CGRect(x: 700, y: 560, width: 60, height: 20), path: 5),
     dragItem(.item, "Bin", CGRect(x: 300, y: 80, width: 40, height: 40), path: 6, source: .vision),
     dragItem(.row, "", CGRect(x: 600, y: 120, width: 120, height: 20), path: 7, enabled: false),
     dragItem(.slider, "Volume", CGRect(x: 400, y: 160, width: 300, height: 20), path: 8)]
}

private func checkDragRulesFromSnapshot() {
    guard let s = dragShot(dragFixture()) else { check(false, "drag fixture"); return }
    func at(_ path: Int) -> Int { s.elements.firstIndex { $0.path == [path] } ?? 0 }
    let on = AgentPointer.Gates(wide: true, loop: true, spoken: false, objects: true, drag: true)
    let off = AgentPointer.Gates(wide: true, loop: true, spoken: false, objects: true)
    func rule(_ args: [Any], _ gates: AgentPointer.Gates = on) -> AgentPointer.Rule? {
        guard let step = dragStep(s, args) else { return nil }
        return AgentPointer.rule(step, in: s, gates: gates)
    }
    let card = AgentPointer.Rule.review(consequential: true)
    let table: [([Any], AgentPointer.Rule, String)] = [
        ([at(0), at(1)], card, "a row onto another row in one window is a card"),
        ([at(0), at(2)], card, "a row onto a list is a card"),
        ([at(0), at(3)], card, "onto a Delete button is a card"),
        ([at(0), at(4)], card, "onto a tab is a card"),
        ([at(0), at(6)], card, "onto a vision guess is a card"),
        ([at(3), at(1)], .refuse(AgentDrag.sourceKind), "a button is never picked up"),
        ([at(4), at(1)], .refuse(AgentDrag.sourceKind), "a tab is never picked up"),
        ([at(5), at(1)], .refuse(AgentDrag.sourceKind), "a link is never picked up"),
        ([at(6), at(1)], .refuse(AgentDrag.nativeOnly), "a vision guess is never picked up"),
        ([at(0), at(5)], .refuse(AgentDrag.dropKind), "a link is not a drop target"),
        ([at(0), at(7)], .refuse(AgentDrag.unsafeEnd), "a disabled target is refused"),
        ([at(0), "offset", 0, 40], card, "an offset onto the next row is a card"),
        ([at(0), "offset", 0, 140], card, "an offset into a list is a card"),
        ([at(0), "offset", 1, 1], .refuse(AgentDrag.distance), "a tiny offset is refused"),
        ([at(0), "offset", 900, 0], .refuse(AgentDrag.distance), "an offset out of the window is refused"),
        ([at(0), "offset", 300, 0], .refuse(AgentDrag.needUnder), "an offset onto nothing readable is refused"),
        ([at(0), "offset", 30, 0], .refuse(AgentDrag.sameEnd), "an offset inside itself is refused"),
        ([at(8), "offset", 100, 0], .run, "a slider keeps its own path with the switch on")
    ]
    for (args, wanted, name) in table {
        check(rule(args) == wanted, "drag rule: " + name)
    }
    // Card only: with the switch on, no general drag between any two controls, or by any offset, ever runs.
    for a in 0..<s.elements.count {
        for b in 0..<s.elements.count where a != b {
            if let r = rule([a, b]) { check(r != .run, "card only: \(a) onto \(b) never runs") }
        }
        for (dx, dy) in [(0, 40), (0, -40), (40, 0), (0, 140), (100, 100)] where s.elements[a].role != .slider {
            if let r = rule([a, "offset", dx, dy]) { check(r != .run, "card only: \(a) by \(dx),\(dy) never runs") }
        }
    }
    // The stand-in names an unnamed row with a fixed local placeholder, so tools see the card the app would show.
    if let step = dragStep(s, [at(0), at(1)]), let ends = AgentDrag.standIn(step, in: s) {
        check(ends.source.name == AgentDrag.unnamedRow && !ends.source.seen, "stand-in: an unnamed row is a placeholder, unseen")
        check(AgentDrag.rule(ends) == card, "stand-in: the same card the executor shows")
    } else { check(false, "stand-in fixture") }
    // With the switch off every general drag is refused exactly as before.
    for args in [[at(0), at(1)], [at(0), at(2)], [at(0), "offset", 0, 40], [at(3), at(1)]] as [[Any]] {
        check(rule(args, off) == .refuse(AgentPointer.dragKinds), "switch off: refused as before")
    }
    check(rule([at(8), "offset", 100, 0], off) == .run, "switch off: a slider still moves")
    // A drag step with no usable target or offset. The decoder never builds one, but the native guards and the rule
    // still answer it: with the switch on the line must not claim Proxa never drags anything else.
    check(AgentDrag.malformed(dragOn: false) == AgentPointer.dragKinds, "malformed, switch off: the slider line, as before")
    check(AgentDrag.malformed(dragOn: true) == AgentDrag.needTarget, "malformed, switch on: the drag line")
    check(AgentDrag.malformed(dragOn: true) != AgentPointer.dragKinds && !AgentDrag.needTarget.contains("never drag"),
          "malformed, switch on: no false claim")
    check(AgentDrag.all.contains(AgentDrag.needTarget), "malformed: the line is in the fixed list")
    if let offset = dragStep(s, [at(0), "offset", 0, 40]), let onto = dragStep(s, [at(0), at(1)]) {
        check(AgentDrag.hasOffset(offset) && !AgentDrag.hasOffset(onto), "a whole offset is told apart from a target")
    } else { check(false, "offset fixture") }
    // The switch never works without the Agent and Wider actions keys.
    for gates in [AgentPointer.Gates(wide: false, loop: true, spoken: false, objects: true, drag: true),
                  AgentPointer.Gates(wide: true, loop: false, spoken: false, objects: true, drag: true),
                  AgentPointer.Gates(wide: false, loop: false, spoken: true, objects: true, drag: true)] {
        check(rule([at(0), at(1)], gates)?.allowed == false, "no Agent or Wider key, no drag")
    }
    // A web page is never dragged on.
    if let web = dragShot(dragFixture(), host: "example.com"), let step = dragStep(web, [at(0), at(1)]) {
        check(AgentPointer.rule(step, in: web, gates: on) == .refuse(AgentDrag.nativeOnly), "drag rule: never on a web page")
    } else { check(false, "web drag fixture") }
    // The risk tier: a general drag is always a card; a slider is unchanged.
    guard let plain = dragStep(s, [at(0), at(1)]), let slider = dragStep(s, [at(8), "offset", 100, 0]) else {
        check(false, "drag steps"); return
    }
    func evidence(_ step: AgentStep, general: Bool) -> AgentEvidence {
        let gate = CancellationGate()
        let token = gate.renew()
        var e = AgentEvidence(proposal: step, pid: s.pid, bundle: s.bundle, window: s.window, gate: gate, token: token,
                              secureInput: false, context: .read, verifiedNavigation: false)
        e.dragGeneral = general
        return e
    }
    check(RiskTier.assess(plain, in: s, evidence: evidence(plain, general: true), now: s.takenAt) == .consequential, "tier: a general drag is a card")
    check(RiskTier.assess(plain, in: s, evidence: evidence(plain, general: false), now: s.takenAt) == .consequential, "tier: no general evidence is a card")
    check(RiskTier.assess(slider, in: s, evidence: evidence(slider, general: false), now: s.takenAt) <= .reversible, "tier: a slider is unchanged")
    // Wide assessment: a vision guess may be the drop end of a general drag only, never the source.
    func wide(_ step: AgentStep, general: Bool) -> RiskTier {
        AgentWide.assess(step, in: s, evidence: evidence(step, general: general), wide: true)
    }
    if let toVision = dragStep(s, [at(0), at(6)]), let fromVision = dragStep(s, [at(6), at(1)]) {
        check(wide(toVision, general: true) == .consequential, "wide: a vision drop end is a card")
        check(wide(toVision, general: false) == .blocked, "wide: a vision drop end needs the general drag")
        check(wide(fromVision, general: true) == .blocked, "wide: a vision source is blocked")
        check(wide(plain, general: true) == .consequential, "wide: a general drag is a card")
    } else { check(false, "vision drag steps") }
}

private func end(_ role: ScreenSnapshot.Role = .item, _ name: String, frame: CGRect = rowA, pid: Int32 = 41,
                 bundle: String = "test.files", window: UInt32 = 9, source: ScreenSnapshot.Source = .ax) -> AgentDrag.End {
    AgentDrag.End(role: role, source: source, name: name, names: [name], frame: frame, pid: pid, bundle: bundle, window: window)
}

private func scene(front: Int32 = 41, bundle: String = "test.files") -> AgentDrag.Scene {
    AgentDrag.Scene(frontPID: front, frontBundle: bundle, windowBounds: dragWindow.bounds)
}

private func checkDragProblems() {
    let source = end(.item, "Budget")
    let target = AgentDrag.Drop.onto(end(.item, "Holiday photos", frame: rowB))
    check(AgentDrag.problem(source, target, scene: scene()) == nil, "problem: a plain drag has none")
    var s = scene()
    s.secureInput = true
    check(AgentDrag.problem(source, target, scene: s) == AgentDrag.secureInput, "problem: secure input")
    check(AgentDrag.problem(source, target, scene: scene(front: 50)) == AgentDrag.notFront, "problem: not in front")
    s = scene()
    s.ownPID = 41
    check(AgentDrag.problem(source, target, scene: s) == AgentDrag.protectedApp, "problem: never in Proxa itself")
    s = scene()
    s.web = true
    check(AgentDrag.problem(source, target, scene: s) == AgentDrag.nativeOnly, "problem: never on a web page")
    // A browser window counts only when it says it is not private.
    let browser = end(.item, "Bookmarks", bundle: "com.apple.Safari")
    let browserTarget = AgentDrag.Drop.onto(end(.item, "Reading list", frame: rowB, bundle: "com.apple.Safari"))
    for (privacy, ok) in [(BrowserPrivacy.unknown, false), (.privateWindow, false), (.normal, true)] {
        var b = scene(bundle: "com.apple.Safari")
        b.privacy = privacy
        let why = AgentDrag.problem(browser, browserTarget, scene: b)
        check(ok ? why == nil : why == AgentDrag.privateWindow, "problem: browser privacy \(privacy)")
    }
    var p = scene()
    p.privacy = .privateWindow
    check(AgentDrag.problem(source, target, scene: p) == AgentDrag.privateWindow, "problem: a window that says it is private")
    // Each unsafe end.
    let changes: [(String, (inout AgentDrag.End) -> Void, String)] = [
        ("disabled", { $0.enabled = false }, AgentDrag.unsafeEnd), ("not hit", { $0.hit = false }, AgentDrag.unsafeEnd),
        ("secure", { $0.secure = true }, AgentDrag.unsafeEnd), ("behind a sheet", { $0.sheet = true }, AgentDrag.unsafeEnd),
        ("blocked label", { $0.labelRisk = .blocked }, AgentDrag.unsafeEnd), ("no name", { $0.name = "" }, AgentDrag.needNames),
        ("a sensitive live name", { $0.names = ["Budget", "Enter password"] }, AgentDrag.unsafeEnd),
        ("a menu end", { $0.source = .menu }, AgentDrag.nativeOnly)
    ]
    for (name, change, wanted) in changes {
        var bad = source
        change(&bad)
        check(AgentDrag.problem(bad, target, scene: scene()) == wanted, "problem: source " + name)
        var drop = end(.item, "Holiday photos", frame: rowB)
        change(&drop)
        check(AgentDrag.problem(source, .onto(drop), scene: scene()) == wanted, "problem: target " + name)
    }
    check(AgentDrag.problem(source, .onto(source), scene: scene()) == AgentDrag.sameEnd, "problem: the same control")
    check(AgentDrag.problem(source, .offset(dx: 0, dy: 40, under: nil), scene: scene()) == AgentDrag.needUnder, "problem: nothing under")
    check(AgentDrag.landing(rowA, dx: 0, dy: 40, window: dragWindow.bounds) == CGPoint(x: 120, y: 130), "landing point")
    check(AgentDrag.landing(rowA, dx: 1300, dy: 0, window: CGRect(x: 0, y: 0, width: 4000, height: 4000)) == nil, "landing: too far")
    check(AgentDrag.landing(rowA, dx: 0, dy: -100, window: dragWindow.bounds) == nil, "landing: leaves the window")
}

private func checkDragTiers() {
    let source = end(.item, "Budget")
    func risky(_ drop: AgentDrag.End) -> Bool { AgentDrag.risky(source, .onto(drop)) }
    check(!risky(end(.item, "Holiday photos", frame: rowB)), "risky: one window, item onto item is not")
    check(!risky(end(.scrollArea, "Projects", frame: rowB)), "risky: onto a list is not")
    check(risky(end(.button, "Folders", frame: rowB)), "risky: onto a button")
    check(risky(end(.tab, "Inbox", frame: rowB)), "risky: onto a tab")
    check(risky(end(.item, "Holiday", frame: rowB, window: 10)), "risky: another window")
    check(risky(end(.item, "Holiday", frame: rowB, pid: 42)), "risky: another app")
    check(risky(end(.item, "Holiday", frame: rowB, bundle: "test.other")), "risky: another bundle")
    check(risky(end(.item, "Holiday", frame: rowB, source: .vision)), "risky: a vision end")
    var trash = end(.item, "Documents", frame: rowB)
    trash.trash = true
    check(risky(trash), "risky: the Dock's Trash")
    var costly = end(.item, "Documents", frame: rowB)
    costly.labelRisk = .consequential
    check(risky(costly), "risky: a consequential label")
    check(AgentDrag.risky(source, .offset(dx: 0, dy: 40, under: nil)), "risky: nothing under")
    var blindRow = end(.row, "Budget")
    blindRow.seen = false
    check(AgentDrag.risky(blindRow, .onto(end(.item, "Holiday photos", frame: rowB))), "risky: a row picked blind")
    for name in ["Bin", "Trash", "Move to Rubbish", "Send", "Shared", "Upload", "Delete", "Mail", "AirDrop", "Messages",
                 "Archive", "Print", "Outbox", "Junk", "iCloud Drive", "Backups"] {
        check(AgentDrag.riskyDropName(name), "risky drop name: " + name)
        check(risky(end(.item, name, frame: rowB)), "risky: onto " + name)
    }
    for name in ["Holiday photos", "Projects", "Budget 2026", "Notes", "Recipes"] {
        check(!AgentDrag.riskyDropName(name), "plain drop name: " + name)
    }
    // Card only, whatever the words say: the reviewer's drop names, in other languages too, and neutral ones.
    let card = AgentPointer.Rule.review(consequential: true)
    let names = ["Papierkorb", "Corbeille", "Papelera", "Cestino", "Prullenbak", "ゴミ箱", "Lixo", "Kosz", "Bin", "Trash",
                 "AirDrop", "iCloud Drive", "Network", "office-nas", "Macintosh HD", "USB STICK", "Shared", "Shared with You",
                 "Junk", "Junk E-mail", "Spam", "Archive", "Archives", "Sent", "Sent Messages", "Drafts", "Deleted Items",
                 "Recently Deleted", "Family", "Public", "Drop Box", "Dropbox", "Google Drive", "OneDrive", "Desktop",
                 "Applications", "Uploads", "Outgoing", "To Print", "Mum", "Team chat", "Inbox", "Work", "Gmail",
                 "Calendar", "Home", "Terminal", "Photos", "Printers", "Fax", "Instagram", "Slack", "Projects"]
    let finder = AgentDrag.Scene(frontPID: 500, frontBundle: "com.apple.finder", windowBounds: dragWindow.bounds)
    for sourceName in ["Report.pdf", "notes.txt", "Holiday", "budget.xlsx", "IMG_0042.jpg"] {
        for seen in [true, false] {
            var from = end(.row, sourceName, pid: 500, bundle: "com.apple.finder")
            from.seen = seen
            for name in names {
                let onto = end(.row, name, frame: rowB, pid: 500, bundle: "com.apple.finder")
                let r = AgentDrag.rule(AgentDrag.Ends(source: from, drop: .onto(onto), scene: finder))
                check(r != .run, "never a plain drop: " + sourceName + " onto " + name)
                if AgentDrag.problem(from, .onto(onto), scene: finder) == nil { check(r == card, "a card: " + sourceName + " onto " + name) }
            }
            var under = end(.row, "Family", frame: rowB, pid: 500, bundle: "com.apple.finder")
            under.seen = false
            let offset = AgentDrag.rule(AgentDrag.Ends(source: from, drop: .offset(dx: 0, dy: 40, under: under), scene: finder))
            check(offset == card, "an offset onto a row the model never saw is a card: " + sourceName)
        }
    }
    for bundle in ["com.apple.mail", "com.apple.iCal", "com.apple.Notes"] {
        let sc = AgentDrag.Scene(frontPID: 500, frontBundle: bundle, windowBounds: dragWindow.bounds)
        let r = AgentDrag.rule(AgentDrag.Ends(source: end(.row, "Plans", pid: 500, bundle: bundle),
                                              drop: .onto(end(.row, "Family", frame: rowB, pid: 500, bundle: bundle)), scene: sc))
        check(r != .run, "never a plain drop in " + bundle)
    }
    let plain = AgentDrag.Ends(source: source, drop: .onto(end(.item, "Holiday photos", frame: rowB)), scene: scene())
    check(AgentDrag.rule(plain) == card, "rule: even the plainest drag is a card")
}

private func checkDragRechecks() {
    let source = end(.item, "Budget")
    let drop = end(.item, "Holiday photos", frame: rowB)
    let planned = AgentDrag.Ends(source: source, drop: .onto(drop), scene: scene())
    check(AgentDrag.beforePress(planned, source: source, drop: drop, scene: scene()), "press: unchanged")
    check(!AgentDrag.beforePress(planned, source: nil, drop: drop, scene: scene()), "press: source gone")
    check(!AgentDrag.beforePress(planned, source: source, drop: nil, scene: scene()), "press: target gone")
    var moved = source
    moved.frame = rowB
    check(!AgentDrag.beforePress(planned, source: moved, drop: drop, scene: scene()), "press: source moved")
    var renamed = drop
    renamed.name = "Bin"
    check(!AgentDrag.beforePress(planned, source: source, drop: renamed, scene: scene()), "press: target renamed")
    var secure = scene()
    secure.secureInput = true
    check(!AgentDrag.beforePress(planned, source: source, drop: drop, scene: secure), "press: secure input")
    check(!AgentDrag.beforePress(planned, source: source, drop: drop, scene: scene(front: 50)), "press: app left the front")
    var own = scene()
    own.ownPID = 41
    check(!AgentDrag.beforePress(planned, source: source, drop: drop, scene: own), "press: Proxa itself")
    var privateWindow = scene()
    privateWindow.privacy = .privateWindow
    check(!AgentDrag.beforePress(planned, source: source, drop: drop, scene: privateWindow), "press: private window")
    check(AgentDrag.beforeRelease(planned, drop: drop, scene: scene()), "release: unchanged")
    check(!AgentDrag.beforeRelease(planned, drop: nil, scene: scene()), "release: nothing under")
    var sheet = drop
    sheet.sheet = true
    check(!AgentDrag.beforeRelease(planned, drop: sheet, scene: scene()), "release: a sheet came up")
    var other = drop
    other.window = 10
    check(!AgentDrag.beforeRelease(planned, drop: other, scene: scene()), "release: another window")
    var riskier = drop
    riskier.labelRisk = .consequential
    check(!AgentDrag.beforeRelease(planned, drop: riskier, scene: scene()), "release: never riskier than approved")
    var trash = drop
    trash.trash = true
    check(!AgentDrag.beforeRelease(planned, drop: trash, scene: scene()), "release: the target became the Trash")
    // A card already approved a consequential drop, so the same consequential end may still be let go over.
    let bin = end(.item, "Bin", frame: rowB)
    let approved = AgentDrag.Ends(source: source, drop: .onto(bin), scene: scene())
    check(AgentDrag.beforeRelease(approved, drop: bin, scene: scene()), "release: the approved end")
}

/// Records every event. Nothing is posted.
private final class DragRecorder: AgentDrag.Poster {
    enum Event: Equatable { case move(CGPoint), down(CGPoint), dragged(CGPoint), up(CGPoint), escape }
    var events: [Event] = []
    func escape() { events.append(.escape) }
    /// True once a dragged event went at least four points from `origin`: only then may Escape be sent.
    func moved(from origin: CGPoint) -> Bool {
        events.contains { event in
            guard case .dragged(let p) = event else { return false }
            return hypot(p.x - origin.x, p.y - origin.y) >= 4
        }
    }
    /// The tail of a release at the start: Escape and back only when the drag had begun, else just the release.
    func cancelledTail(_ origin: CGPoint) -> Bool {
        if moved(from: origin) { return Array(events.suffix(3)) == [.escape, .dragged(origin), .up(origin)] }
        return events.last == .up(origin) && !events.contains(.escape)
    }
    func move(to point: CGPoint) { events.append(.move(point)) }
    func down(at point: CGPoint) { events.append(.down(point)) }
    func dragged(to point: CGPoint) { events.append(.dragged(point)) }
    func up(at point: CGPoint) { events.append(.up(point)) }
    var downs: Int { events.filter { if case .down = $0 { return true }; return false }.count }
    var ups: [CGPoint] { events.compactMap { if case .up(let p) = $0 { return p }; return nil } }
}

private final class DragBox<T> { var value: T; init(_ v: T) { value = v } }

private func dragSync(_ work: @escaping @MainActor () async -> Void) {
    let done = DispatchSemaphore(value: 0)
    Task.detached { @MainActor in await work(); done.signal() }
    while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001)) }
}

private func checkDragGrip() {
    let origin = CGPoint(x: 120, y: 90)
    let target = CGPoint(x: 120, y: 130)
    struct Case {
        let name: String
        let live: (Int) -> Bool
        let press: Bool
        let release: Bool
        let sleep: (Int) -> Bool
        let stopAt: Int?
        let outcome: AgentDrag.Outcome
        let ups: [CGPoint]
    }
    let cases: [Case] = [
        Case(name: "clean", live: { _ in true }, press: true, release: true, sleep: { _ in true }, stopAt: nil,
             outcome: .dropped, ups: [target]),
        Case(name: "not live at the start", live: { _ in false }, press: true, release: true, sleep: { _ in true }, stopAt: nil,
             outcome: .refused, ups: []),
        Case(name: "changed before press", live: { _ in true }, press: false, release: true, sleep: { _ in true }, stopAt: nil,
             outcome: .refused, ups: []),
        Case(name: "live check fails midway", live: { $0 < 4 }, press: true, release: true, sleep: { _ in true }, stopAt: nil,
             outcome: .returned(AgentDrag.changed), ups: [origin]),
        Case(name: "target changed before release", live: { _ in true }, press: true, release: false, sleep: { _ in true },
             stopAt: nil, outcome: .returned(AgentDrag.changed), ups: [origin]),
        Case(name: "sleep cut short", live: { _ in true }, press: true, release: true, sleep: { $0 < 3 }, stopAt: nil,
             outcome: .returned(AgentDrag.changed), ups: [origin]),
        Case(name: "Stop midway", live: { _ in true }, press: true, release: true, sleep: { _ in true }, stopAt: 3,
             outcome: .stopped, ups: [origin]),
        Case(name: "Stop during the rest", live: { _ in true }, press: true, release: true, sleep: { _ in true }, stopAt: 9,
             outcome: .stopped, ups: [origin]),
        Case(name: "Stop on the first wait", live: { _ in true }, press: true, release: true, sleep: { _ in true }, stopAt: 1,
             outcome: .stopped, ups: [origin])
    ]
    for c in cases {
        let recorder = DragRecorder()
        let result = DragBox<AgentDrag.Outcome>(.refused)
        let releases = DragBox<[CGPoint]>([])
        dragSync {
            let grip = AgentDrag.Grip(poster: recorder, origin: origin)
            let lives = DragBox(0)
            let sleeps = DragBox(0)
            result.value = await AgentDrag.run(grip, to: target, live: {
                lives.value += 1
                return c.live(lives.value)
            }, beforePress: { c.press }, beforeRelease: { c.release }, sleep: { _ in
                sleeps.value += 1
                if sleeps.value == c.stopAt { grip.abandon() }
                return c.sleep(sleeps.value)
            })
            // Stop again after the end, and twice: still nothing more is let go.
            grip.abandon()
            grip.abandon()
            releases.value = grip.releases
        }
        check(result.value == c.outcome, "drag " + c.name + ": outcome")
        check(recorder.ups == c.ups, "drag " + c.name + ": let go exactly where wanted")
        check(releases.value == c.ups, "drag " + c.name + ": the grip's record agrees")
        check(recorder.downs == (c.ups.isEmpty ? 0 : 1), "drag " + c.name + ": pressed at most once")
        check(recorder.downs == recorder.ups.count, "drag " + c.name + ": every press is let go exactly once")
        if recorder.downs == 1 {
            check(recorder.events.first == .move(origin) && recorder.events.dropFirst().first == .down(origin), "drag " + c.name + ": pressed at the start")
        }
        if c.ups == [origin] {
            check(recorder.cancelledTail(origin), "drag " + c.name + ": Escape only once moved, then back to the start and let go")
        } else {
            check(!recorder.events.contains(.escape), "drag " + c.name + ": no Escape when nothing was cancelled")
        }
    }
    // The release check has a time budget: slow, and the drag is cancelled. Stop during the check wins.
    for (name, cost, stopInside, wanted) in [("a quick release check", 40, false, AgentDrag.Outcome.dropped),
                                             ("a release check over budget", 400, false, .returned(AgentDrag.changed)),
                                             ("Stop during the release check", 40, true, .stopped)] {
        let recorder = DragRecorder()
        let result = DragBox<AgentDrag.Outcome>(.refused)
        dragSync {
            let grip = AgentDrag.Grip(poster: recorder, origin: origin)
            let base = ContinuousClock.now
            let now = DragBox(base)
            result.value = await AgentDrag.run(grip, to: target, live: { true }, beforePress: { true }, beforeRelease: {
                now.value = now.value.advanced(by: .milliseconds(cost))
                if stopInside { grip.abandon() }
                return true
            }, sleep: { _ in true }, clock: { now.value })
        }
        check(result.value == wanted, "drag " + name + ": outcome")
        check(recorder.downs == 1 && recorder.ups.count == 1, "drag " + name + ": let go exactly once")
        if wanted != .dropped {
            check(Array(recorder.events.suffix(3)) == [.escape, .dragged(origin), .up(origin)], "drag " + name + ": moved, so Escape first")
        }
    }
    // A grip never presses twice and never lets go when not held.
    let recorder = DragRecorder()
    let answers = DragBox<[Bool]>([])
    dragSync {
        let grip = AgentDrag.Grip(poster: recorder, origin: origin)
        grip.abandon()
        answers.value.append(grip.letGo(at: target))
        grip.press()
        grip.press()
        grip.drag(to: target)
        answers.value.append(grip.letGo(at: target))
        answers.value.append(grip.letGo(at: target))
        grip.press()
        grip.drag(to: origin)
    }
    check(answers.value == [false, true, false], "an unpressed grip lets nothing go, then once, never twice")
    check(recorder.downs == 1 && recorder.ups == [target], "one press, one release, no drag after it")
    check(recorder.events.last == .up(target), "nothing is posted after the release")
}

private func checkDragVerify() {
    let start = ContinuousClock.now
    let items = [dragItem(.item, "Budget", rowA, path: 0), dragItem(.item, "Holiday photos", rowB, path: 1)]
    guard let before = dragShot(items, takenAt: start),
          let same = dragShot(items, takenAt: start.advanced(by: .milliseconds(300))),
          let moved = dragShot([dragItem(.item, "Budget", rowB, path: 0), dragItem(.item, "Holiday photos", rowA, path: 1)],
                               takenAt: start.advanced(by: .milliseconds(300))) else { check(false, "verify fixtures"); return }
    check(AgentDrag.verify(before: before, after: moved) == .changed, "verify: a change seen")
    check(AgentDrag.verify(before: before, after: same) == .unchanged, "verify: nothing changed")
    check(AgentDrag.verify(before: before, after: nil) == .unknown, "verify: no second reading")
    let other = ScreenSnapshot(app: "Files", bundle: "test.files", pid: 41,
                               window: ScreenBinding.Window(id: 10, bounds: dragWindow.bounds), candidates: items, partial: false,
                               takenAt: start.advanced(by: .milliseconds(300)))
    check(AgentDrag.verify(before: before, after: other) == .unknown, "verify: another window cannot be compared")
    let partial = ScreenSnapshot(app: "Files", bundle: "test.files", pid: 41, window: dragWindow, candidates: items, partial: true,
                                 takenAt: start.advanced(by: .milliseconds(300)))
    check(AgentDrag.verify(before: before, after: partial) == .unknown, "verify: a partial reading cannot be compared")
}

private func checkDragRelease() {
    typealias W = AgentDrag.ListedWindow
    let point = CGPoint(x: 100, y: 100)
    let big = CGRect(x: 0, y: 0, width: 800, height: 600)
    let image = W(id: 50, pid: 41, layer: AgentDrag.draggingLayer, bounds: CGRect(x: 80, y: 80, width: 60, height: 40))
    let palette = W(id: 51, pid: 41, layer: 3, bounds: CGRect(x: 0, y: 0, width: 300, height: 300))
    let otherApp = W(id: 9, pid: 77, layer: 0, bounds: big)
    let target = W(id: 9, pid: 41, layer: 0, bounds: big)
    let other = W(id: 12, pid: 77, layer: 0, bounds: big)
    let panel = W(id: 60, pid: 77, layer: 8, bounds: big)
    check(AgentDrag.releaseWindowOK([target], at: point, planned: 9, sourcePID: 41), "release window: the planned window on top")
    check(AgentDrag.releaseWindowOK([image, target], at: point, planned: 9, sourcePID: 41), "release window: the drag image is skipped")
    check(!AgentDrag.releaseWindowOK([other, target], at: point, planned: 9, sourcePID: 41), "release window: another window came on top")
    check(!AgentDrag.releaseWindowOK([panel, target], at: point, planned: 9, sourcePID: 41), "release window: another app's panel is not skipped")
    check(!AgentDrag.releaseWindowOK([], at: point, planned: 9, sourcePID: 41), "release window: nothing there")
    check(!AgentDrag.releaseWindowOK([W(id: 9, pid: 41, layer: 0, bounds: CGRect(x: 300, y: 300, width: 10, height: 10))], at: point,
                                     planned: 9, sourcePID: 41), "release window: the window moved away from the point")
    check(AgentDrag.releaseWindowOK([image, W(id: 70, pid: 99, layer: 20, bounds: big)], at: point, planned: 70, sourcePID: 41),
          "release window: a Dock drop end read in its own window")
    check(!AgentDrag.releaseWindowOK([palette, otherApp], at: point, planned: 9, sourcePID: 41),
          "release window: a source app palette at layer 3 over the planned window is not skipped")
    check(!AgentDrag.releaseWindowOK([W(id: 52, pid: 99, layer: AgentDrag.draggingLayer, bounds: big), target], at: point, planned: 9,
                                     sourcePID: 41), "release window: another process's drag image is not skipped")
    // What is pressed at the start: the row itself or plain content in it, never a control inside the row.
    check(AgentDrag.pickUpOK([]), "pick up: the row itself")
    check(AgentDrag.pickUpOK(["AXStaticText", "AXCell"]), "pick up: text in a cell of the row")
    check(AgentDrag.pickUpOK(["AXImage"]), "pick up: an icon in the row")
    for role in ["AXCheckBox", "AXButton", "AXPopUpButton", "AXTextField", "AXLink", "AXMenuButton", "AXDisclosureTriangle"] {
        check(!AgentDrag.pickUpOK([role]), "pick up: never " + role + " inside the row")
        check(!AgentDrag.pickUpOK(["AXImage", role]), "pick up: never inside " + role)
    }
    check(!AgentDrag.pickUpOK(nil), "pick up: the hit test did not reach the source")
    check(!AgentDrag.pickUpOK(Array(repeating: "AXGroup", count: 9)), "pick up: too deep")
    // After a cancelled drag: "nothing moved" only when seen.
    check(AgentDrag.cancelledLine(.unchanged) == AgentDrag.cancelledQuiet, "cancelled: nothing moved, seen")
    check(AgentDrag.cancelledLine(.changed) == AgentDrag.cancelledMoved, "cancelled: something moved")
    check(AgentDrag.stoppedLine(.unchanged) == AgentDrag.stoppedQuiet, "stopped: no change seen")
    check(AgentDrag.stoppedLine(.changed) == AgentDrag.stoppedMoved, "stopped: something changed")
    check(AgentDrag.stoppedLine(.unknown) == AgentDrag.stoppedUnknown, "stopped: could not check")
    // Never a claim the reading cannot back: no "cancelled the drag" as a fact, nothing about the whole screen.
    for line in AgentDrag.all {
        check(!line.contains("I cancelled") && !line.contains("Nothing on screen"), "drag wording claims no more than it saw: " + line)
    }
    check(AgentDrag.cancelledLine(.unknown) == AgentDrag.cancelledUnknown, "cancelled: could not check")
    // The one drag in hand, as the app's Stop holds it.
    let recorder = DragRecorder()
    let answers = DragBox<[Bool]>([])
    dragSync {
        let hand = AgentDrag.Hand()
        let first = AgentDrag.Grip(poster: recorder, origin: point)
        let second = AgentDrag.Grip(poster: recorder, origin: point)
        answers.value.append(hand.take(first))
        answers.value.append(hand.take(second))
        first.press()
        hand.cancel()
        hand.cancel()
        answers.value.append(hand.grip == nil && !first.held && first.cancelled)
        answers.value.append(hand.take(second))
        hand.done(second)
        answers.value.append(hand.grip == nil)
    }
    check(answers.value == [true, false, true, true, true], "hand: one at a time, Stop cancels and empties it")
    check(recorder.events == [.move(point), .down(point), .up(point)], "hand: Stop before any movement sends no Escape")
    // Stop in the first moment, before the pointer moved: no stray Escape reaches the app.
    let early = DragRecorder()
    let far = CGPoint(x: point.x, y: point.y + 3)
    let farther = CGPoint(x: point.x, y: point.y + 4)
    dragSync {
        let grip = AgentDrag.Grip(poster: early, origin: point)
        grip.press()
        grip.drag(to: far)
        grip.abandon()
        let moved = AgentDrag.Grip(poster: early, origin: point)
        moved.press()
        moved.drag(to: farther)
        moved.abandon()
    }
    check(early.events == [.move(point), .down(point), .dragged(far), .up(point),
                           .move(point), .down(point), .dragged(farther), .escape, .dragged(point), .up(point)],
          "Escape only after the pointer moved four points")
    // The first step is always at least four points out, so any movement sets `moved`.
    let o = CGPoint(x: 10, y: 10)
    let short = CGPoint(x: 10, y: 30)
    let first = AgentDrag.stepPoint(1, of: 8, from: o, to: short)
    check(abs(first.y - 14) < 0.001 && first.x == 10, "step: the first of eight on a 20 point drag is 4 points out")
    check(AgentDrag.stepPoint(8, of: 8, from: o, to: short) == short, "step: the last lands on the target")
    check(abs(AgentDrag.stepPoint(2, of: 8, from: o, to: short).y - 15) < 0.001, "step: later steps are even shares")
    let longFirst = AgentDrag.stepPoint(1, of: 8, from: o, to: CGPoint(x: 10, y: 170))
    check(abs(longFirst.y - 30) < 0.001, "step: a long drag keeps its even first share")
    let tiny = CGPoint(x: 10, y: 13)
    check(AgentDrag.stepPoint(1, of: 8, from: o, to: tiny) == tiny, "step: never past the target")
    let shortStop = DragRecorder()
    let shortOutcome = DragBox<[AgentDrag.Outcome]>([])
    dragSync {
        let grip = AgentDrag.Grip(poster: shortStop, origin: o)
        let sleeps = DragBox(0)
        shortOutcome.value.append(await AgentDrag.run(grip, to: short, live: { true }, beforePress: { true }, beforeRelease: { true },
                                                      sleep: { _ in
            sleeps.value += 1
            if sleeps.value == 2 { grip.abandon() }
            return true
        }))
        let refusedGrip = AgentDrag.Grip(poster: DragRecorder(), origin: o)
        shortOutcome.value.append(await AgentDrag.run(refusedGrip, to: tiny, live: { true }, beforePress: { true }, beforeRelease: { true },
                                                      sleep: { _ in true }))
    }
    check(shortOutcome.value == [.stopped, .refused], "step: Stop after one step, and a drag under 4 points is refused")
    check(shortStop.events == [.move(o), .down(o), .dragged(CGPoint(x: 10, y: 14)), .escape, .dragged(o), .up(o)],
          "step: a 20 point drag stopped after one step sends Escape")
    // The person's own mouse moved mid drag: Escape even before Proxa moved the pointer.
    let theirs = DragRecorder()
    dragSync {
        let idle = AgentDrag.Grip(poster: theirs, origin: o)
        idle.markMoved()
        idle.abandon()
        let grip = AgentDrag.Grip(poster: theirs, origin: o)
        grip.press()
        grip.markMoved()
        grip.abandon()
    }
    check(theirs.events == [.move(o), .down(o), .escape, .dragged(o), .up(o)], "the person's own movement means Escape; nothing when not held")
    // The line after Stop never replaces a newer request or cue.
    check(AgentDrag.mayReportAfterStop(gateStill: true, cuesBefore: 3, cuesNow: 3), "after Stop: shown when nothing newer")
    check(!AgentDrag.mayReportAfterStop(gateStill: false, cuesBefore: 3, cuesNow: 3), "after Stop: dropped after a newer request")
    check(!AgentDrag.mayReportAfterStop(gateStill: true, cuesBefore: 3, cuesNow: 4), "after Stop: dropped after a newer cue")
    let gate = CancellationGate()
    gate.renew()
    let stopToken = gate.peek()
    check(gate.accepts(stopToken), "gate: peek is the current token")
    gate.renew()
    check(!gate.accepts(stopToken), "gate: a newer request ends the peeked token")
    // Proxa's own marked Escape never Stops; any other Escape does.
    check(!AgentDrag.personsEscape(mark: AgentDrag.escapeMarker), "Proxa's own Escape is not a Stop")
    for mark in [nil, 0, 1, AgentDrag.escapeMarker &+ 1] as [Int64?] {
        check(AgentDrag.personsEscape(mark: mark), "a person's Escape still Stops")
    }
    // The drop end's live names at release.
    check(AgentDrag.sameDropNames(planned: ["Work"], now: ["Work"], sameNode: true, sameFrame: true), "names: same names")
    check(!AgentDrag.sameDropNames(planned: ["Work"], now: ["Home"], sameNode: true, sameFrame: true), "names: changed")
    check(!AgentDrag.sameDropNames(planned: [], now: [], sameNode: false, sameFrame: true), "names: none and another node")
    check(!AgentDrag.sameDropNames(planned: ["", ""], now: ["", ""], sameNode: true, sameFrame: false), "names: none and moved")
    check(AgentDrag.sameDropNames(planned: [""], now: [""], sameNode: true, sameFrame: true), "names: none, same node and frame")
}

private func checkDragWording() {
    let source = end(.item, "Budget")
    let plain = AgentDrag.Ends(source: source, drop: .onto(end(.item, "Holiday photos", frame: rowB)), scene: scene())
    let offset = AgentDrag.Ends(source: source, drop: .offset(dx: 0, dy: 40, under: end(.scrollArea, "Projects", frame: rowB)),
                                scene: scene())
    var lines = AgentDrag.all
    lines += [AgentDrag.done(plain), AgentDrag.done(offset),
              AgentDrag.detail(app: "Files", plain), AgentDrag.detail(app: "Files", offset)].compactMap { $0 }
    check(lines.count == AgentDrag.all.count + 4, "every line is built")
    for line in lines {
        check(!line.contains("\u{2013}") && !line.contains("\u{2014}"), "no long dashes: " + line)
        check(!line.isEmpty && line.utf16.count < 400, "short enough: " + line)
    }
    check(AgentDrag.detail(app: "Files", plain)?.contains("Holiday photos") == true, "the card names both live ends")
    check(AgentDrag.detail(app: "Files", offset)?.contains("Projects") == true, "the card names what it lands on")
    var unnamed = offset
    unnamed.drop = .offset(dx: 0, dy: 40, under: nil)
    check(AgentDrag.detail(app: "Files", unnamed) == nil, "no card without a named landing")
    check(Set(AgentDrag.all).count == AgentDrag.all.count, "every refusal is distinct")
}

/// The far end of a drag in another app or window: its own window is judged with its own bundle before any name is
/// read from it, and that judgement is reused at press and release.
private func checkDragDropWindow() {
    // The two browser lists are one: every listed browser by bundle or prefix is a drag browser, and nothing else.
    for bundle in ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.apple.Safari.WebApp.1", "com.google.Chrome",
                   "com.google.Chrome.canary", "org.chromium.Chromium", "com.brave.Browser", "com.brave.Browser.beta",
                   "com.microsoft.edgemac", "org.mozilla.firefox", "org.mozilla.nightly", "company.thebrowser.Browser",
                   "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "org.torproject.torbrowser", "com.openai.atlas",
                   "ai.perplexity.comet"] {
        check(AgentDrag.browser(bundle) == PrivateWindow.isBrowser(bundle) && AgentDrag.browser(bundle),
              "drag browsers are PrivateWindow's: " + bundle)
    }
    for bundle in ["com.apple.finder", "com.apple.dock", "com.apple.reminders", "com.tinyspeck.slackmacgap", ""] {
        check(!AgentDrag.browser(bundle) && !PrivateWindow.isBrowser(bundle), "not a drag browser: " + bundle)
    }

    func verdict(_ signal: PrivateWindow.Signal, complete: Bool = true, unknownBrowser: Bool = false) -> PrivateWindow.Verdict {
        var v = PrivateWindow.Verdict(signal: signal, sources: [:], complete: complete)
        v.unknownBrowser = unknownBrowser
        return v
    }
    let chromeInstall = PrivateWindow.Install(version: PrivateWindow.chromium["chrome"]?.version,
                                              locales: PrivateWindow.chromiumLocales("chrome"))
    func drop(_ bundle: String, _ v: PrivateWindow.Verdict?, pid: Int32 = 77, window: UInt32 = 12,
              handler: PrivateWindow.URLHandler? = nil) -> AgentDrag.DropWindow {
        AgentDrag.DropWindow(pid: pid, window: window, bundle: bundle, verdict: v, install: chromeInstall, handler: handler)
    }
    let rows: [(String, AgentDrag.DropWindow, Bool)] = [
        ("the source's own window", drop("test.files", nil, pid: 41, window: 9), true),
        ("another window of the source app, read and plain", drop("test.files", verdict(.unknown), pid: 41, window: 10), true),
        ("another window of the source app that says private", drop("test.files", verdict(.privateWindow), pid: 41, window: 10), false),
        ("another window of the source app, no verdict", drop("test.files", nil, pid: 41, window: 10), false),
        ("Finder, read and plain", drop("com.apple.finder", verdict(.unknown)), true),
        ("Finder, a failed or unfinished read", drop("com.apple.finder", verdict(.unknown, complete: false)), false),
        ("Finder, a private signal", drop("com.apple.finder", verdict(.privateWindow)), false),
        ("the Dock, no window, no web links", drop("com.apple.dock", nil, handler: .notWeb), true),
        ("no window, web links declared", drop("com.example.tool", nil, handler: .declaresWeb), false),
        ("no window, Info.plist unreadable", drop("com.example.tool", nil, handler: .unreadable), false),
        ("no window, handler not looked up", drop("com.example.tool", nil), false),
        ("a browser with no window", drop("com.apple.Safari", nil, handler: .notWeb), false),
        ("Safari confirmed ordinary", drop("com.apple.Safari", verdict(.notPrivate)), true),
        ("Safari unknown", drop("com.apple.Safari", verdict(.unknown)), false),
        ("Safari private", drop("com.apple.Safari", verdict(.privateWindow)), false),
        ("Chrome on the shared gate is still not enough for a drop", drop("com.google.Chrome", verdict(.unknown)), false),
        ("Chrome private", drop("com.google.Chrome", verdict(.privateWindow)), false),
        ("Brave", drop("com.brave.Browser", verdict(.unknown)), false),
        ("Edge", drop("com.microsoft.edgemac", verdict(.unknown)), false),
        ("Firefox", drop("org.mozilla.firefox", verdict(.unknown)), false),
        ("an unknown browser", drop("com.example.newbrowser", verdict(.unknown, unknownBrowser: true)), false),
    ]
    for (name, judged, wanted) in rows {
        check(AgentDrag.dropWindowOK(judged, sourcePID: 41, sourceWindow: 9) == wanted, "drop window: " + name)
    }
    // Reused at press and release: the same process and window as judged, never another.
    let finder = drop("com.apple.finder", verdict(.unknown))
    check(AgentDrag.dropWindowStill(finder, pid: 77, window: 12, sourcePID: 41, sourceWindow: 9), "drop window still: same window")
    check(!AgentDrag.dropWindowStill(finder, pid: 77, window: 13, sourcePID: 41, sourceWindow: 9), "drop window still: another window")
    check(!AgentDrag.dropWindowStill(finder, pid: 78, window: 12, sourcePID: 41, sourceWindow: 9), "drop window still: another app")
    check(!AgentDrag.dropWindowStill(nil, pid: 77, window: 12, sourcePID: 41, sourceWindow: 9), "drop window still: never judged")
    let privateSafari = drop("com.apple.Safari", verdict(.privateWindow))
    check(!AgentDrag.dropWindowStill(privateSafari, pid: 77, window: 12, sourcePID: 41, sourceWindow: 9),
          "drop window still: a refused judgement stays refused")
    // A Dock item is judged by what it opens, not by the Dock process.
    func dock(_ target: AgentDrag.DockTarget) -> AgentDrag.DropWindow {
        var d = drop("com.apple.dock", nil, handler: .notWeb)
        d.dock = target
        return d
    }
    let dockRows: [(String, AgentDrag.DockTarget, Bool)] = [
        ("Chrome's Dock icon", .app(bundle: "com.google.Chrome", handler: .declaresWeb), false),
        ("Safari's Dock icon", .app(bundle: "com.apple.Safari", handler: .declaresWeb), false),
        ("a listed browser whose Info.plist says no web", .app(bundle: "com.brave.Browser", handler: .notWeb), false),
        ("an unlisted app that declares web links", .app(bundle: "com.example.newbrowser", handler: .declaresWeb), false),
        ("an app whose Info.plist could not be read", .app(bundle: "com.example.tool", handler: .unreadable), false),
        ("an app with no bundle identifier", .app(bundle: "", handler: .notWeb), false),
        ("a web link kept in the Dock", .web, false),
        ("an unreadable AXURL", .unreadable, false),
        ("TextEdit's Dock icon", .app(bundle: "com.apple.TextEdit", handler: .notWeb), true),
        ("the Bin, a folder or a file", .item, true),
    ]
    for (name, target, wanted) in dockRows {
        check(AgentDrag.dropWindowOK(dock(target), sourcePID: 41, sourceWindow: 9) == wanted, "drop onto the Dock: " + name)
    }
    // The end's own window must be the one drawn on top at the point.
    var covered = drop("com.apple.finder", verdict(.unknown))
    covered.windowMatches = false
    check(!AgentDrag.dropWindowOK(covered, sourcePID: 41, sourceWindow: 9), "drop window: another window drawn on top")
    let frame = CGRect(x: 100, y: 80, width: 600, height: 400)
    check(AgentDrag.sameWindowFrame(frame, listed: CGRect(x: 101, y: 79, width: 600, height: 401)), "window frame: within two points")
    check(!AgentDrag.sameWindowFrame(frame, listed: CGRect(x: 100, y: 80, width: 300, height: 400)), "window frame: another size")
    check(!AgentDrag.sameWindowFrame(nil, listed: frame) && !AgentDrag.sameWindowFrame(frame, listed: nil),
          "window frame: unreadable is a mismatch")
    // The refusal names nothing: it is the fixed private window line.
    check(AgentDrag.privateWindow == "That window may be private, so I don’t drag in it.", "drop window: the fixed refusal")
}
