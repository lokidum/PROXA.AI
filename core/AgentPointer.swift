import Foundation

/// Pointer and object steps for the plan loop: double press, secondary press (a context menu), hover and drag,
/// plus select, nudge and move for objects. For the planner they stay behind `proxa.agent.loop` and
/// `proxa.agent.act.wide`. Two of them (double click and right click by name) also have fixed spoken phrases
/// that work with every switch off, because the person named the target and a card or a closing menu covers the risk.
///
/// Every decision is a value here. Nothing here acts, reads the screen or turns model output into authority.
/// The native code (apps/macos/AgentPointerNative.swift) only reads the live control into a `Target`, asks
/// these rules, and performs what they allowed.
enum AgentPointer {
    // MARK: Fixed wording (local, never model or screen text)

    static let unsafeHere = "I don’t use the pointer there, to keep that app and control safe."
    static let disabled = "That control is switched off."
    static let notThatKind = "I don’t use the pointer on that kind of control."
    static let needName = "I can’t read a safe name for that, so I left it."
    static let ambiguous = "More than one control has that name, so I left it."
    static let noMenu = "That control has no context menu I can open."
    static let menuUnread = "I opened a menu but could not read it, so I closed it."
    static let menuNone = "I asked for the menu but none opened."
    static let menuStuck = "I could not close the menu. Press Escape to close it."
    static let menuChanged = "That menu changed. Say right click again."
    static let notInMenu = "That item is not in the menu I opened."
    static let switchedOff = "That step needs the Agent and wide switches."
    static let rowByName = "I only do that to a row when you name it yourself."
    static let mailRefusal = "I don’t right click, select or hover in Mail or Messages."
    static let dragKinds = "I only move sliders along their own track. I never drag anything else."
    static let dragLength = "That slider move is too long, too short or off the slider."
    static let dragAxis = "A slider only moves along its own track."
    static let dragUnmoved = "I moved the slider but could not see it change."
    static let doubleUnseen = "I double clicked it but could not see a change."
    static let selectUnseen = "I selected it but could not confirm that."
    static let nudgeOff = "No app pack says arrow keys move the selected object here."
    static let nudgeSelect = "Select the object first, then I can move it."
    static let nudgeAmount = "I move by 1 to 10 points, or by tens up to 200."
    static let nudgeFocus = "The keyboard focus is in a text box or list, so I left the arrow keys alone."
    static let nudgeUnseen = "I pressed the arrow keys but could not see the object move."
    static let objectsOff = "Moving and resizing objects is off. Turn on Move and resize objects in Settings."
    static let resizeOff = "I can only resize objects in apps whose notes name the size fields."
    static let resizeAmount = "I resize by 1 to 200 points."
    static let resizeUnit = "The size field is not in points, so I left it alone."
    static let resizeField = "I couldn’t find that size field exactly once, or it can’t be set."
    static let resizeUnseen = "I set the size but the object did not change, so I put the old size back."
    static let resizeNoObject = "I set the size field but can’t confirm the object changed."
    static let hoverNoHelp = "It shows no help text."

    /// Every fixed sentence above, for the table test.
    static let all: [String] = [unsafeHere, disabled, notThatKind, needName, ambiguous, noMenu, menuUnread, menuNone, menuStuck,
                                menuChanged, notInMenu, switchedOff, rowByName, mailRefusal, dragKinds, dragLength, dragAxis,
                                dragUnmoved, doubleUnseen, selectUnseen, nudgeOff, nudgeSelect, nudgeAmount, nudgeFocus,
                                nudgeUnseen, objectsOff, resizeOff, resizeAmount, resizeUnit, resizeField, resizeUnseen, resizeNoObject, hoverNoHelp, PointerVoice.pickHint, PointerVoice.pickLost]

    // MARK: Rules

    /// What a pointer step may do. A refusal carries its plain reason, said to the person.
    enum Rule: Equatable, Sendable {
        case refuse(String)
        /// Reversible by itself: no card.
        case run
        /// A card first. `consequential` adds the warning line.
        case review(consequential: Bool)
        var allowed: Bool {
            if case .refuse = self { return false }
            return true
        }
        var reason: String? {
            if case .refuse(let why) = self { return why }
            return nil
        }
    }

    static let axRoles: [ScreenSnapshot.Role: String] = [
        .button: "AXButton", .menuButton: "AXMenuButton", .checkbox: "AXCheckBox", .radio: "AXRadioButton",
        .tab: "AXTab", .popup: "AXPopUpButton", .slider: "AXSlider", .link: "AXLink", .row: "AXRow"
    ]
    /// Controls that can be double clicked: things that open or start when double clicked.
    static let doubleRoles: Set<ScreenSnapshot.Role> = [.row, .link]
    /// Controls that can own a context menu.
    static let menuRoles: Set<ScreenSnapshot.Role> = [.row, .link, .button, .menuButton, .tab, .radio, .checkbox, .popup]
    /// What this file moves along a track: a slider, through its own value, never by a synthesized drag. With
    /// `proxa.pointer.drag` off no other drag is ever posted. With it on, a row or item may be dragged by a real
    /// pointer drag under core/AgentDrag.swift, which never picks up a button (a mouse up inside it is a click).
    static let dragRoles: Set<ScreenSnapshot.Role> = [.slider]

    /// What the native code read live about one control, for the rules. The defaults are the most permissive
    /// reading, for stand-ins. `name` is the control's own live name where the snapshot holds none (a row).
    struct Live: Sendable {
        var axRole: String? = nil
        var subrole = ""
        var name: String? = nil
        var names: [String]? = nil
        var web = false
        var secure = false
        var sheet = false
        var ownApp = false
        var showsMenu = true
        var selected: Bool? = true
        var vision = false
        /// The person named this control themselves in a fixed spoken phrase.
        var spoken = false
    }

    struct Target: Equatable, Sendable {
        var role: ScreenSnapshot.Role
        var axRole: String
        var subrole = ""
        /// The name the card and the rules use. Empty when nothing safe could be read.
        var name: String
        var names: [String] = []
        var enabled = true
        var native = true
        var web = false
        var secure = false
        var sheet = false
        var ownApp = false
        var protectedApp = false
        /// Other controls with the same role and name.
        var twins = 0
        var context: RiskTier = .read
        var showsMenu = false
        var selected: Bool? = nil
        var spoken = false
    }

    /// The one place a snapshot element becomes a Target, for native and stand-ins. `live.name` is a live name
    /// the caller already cleaned (a row has no name in the snapshot).
    static func target(item: ScreenSnapshot.Element, in s: ScreenSnapshot, live: Live = Live()) -> Target {
        let shown = live.name ?? item.label
        let twins = shown.isEmpty ? 0 : s.elements.filter { $0.path != item.path && $0.role == item.role && $0.label == shown }.count
        var context = item.labelRisk
        if AgentWide.consequentialBundles.contains(s.bundle.lowercased()) || live.vision { context = max(context, .consequential) }
        return Target(role: item.role, axRole: live.axRole ?? axRoles[item.role] ?? "", subrole: live.subrole, name: shown,
                      names: live.names ?? [item.label], enabled: item.enabled, native: item.source == .ax && s.host == nil,
                      web: live.web || s.host != nil, secure: live.secure, sheet: live.sheet, ownApp: live.ownApp,
                      protectedApp: AgentWide.refusedApp(s.bundle), twins: twins, context: context,
                      showsMenu: live.showsMenu, selected: live.selected, spoken: live.spoken)
    }

    private static func basic(_ t: Target) -> String? {
        guard t.native, !t.web else { return unsafeHere }
        guard t.enabled else { return disabled }
        guard !t.secure, !t.sheet, !t.ownApp, !t.protectedApp, t.context != .blocked, !t.subrole.contains("Secure"),
              axRoles[t.role].map({ $0 == t.axRole }) ?? true else { return unsafeHere }
        guard !t.names.contains(where: AgentWide.sensitive), !AgentWide.sensitive(t.name) else { return unsafeHere }
        return nil
    }

    private static func named(_ t: Target) -> Bool {
        !t.name.isEmpty && AgentPlan.clean(t.name, limit: 60) == t.name
    }

    /// Double click: the same checks as a press, and always a card, because a double click opens or starts
    /// things (a file, a document, a link, a row). Never a toggle, pop-up or slider.
    static func doublePress(_ t: Target) -> Rule {
        if let why = basic(t) { return .refuse(why) }
        guard doubleRoles.contains(t.role) else { return .refuse(notThatKind) }
        // A row has no name in the snapshot, so only a row the person named themselves is ever double clicked.
        if t.role == .row, !t.spoken { return .refuse(rowByName) }
        guard named(t) else { return .refuse(needName) }
        guard t.twins == 0 else { return .refuse(ambiguous) }
        return .review(consequential: true)
    }

    /// Right click: it only opens the control's own menu, which is closed again unless the very next step
    /// chooses an item from it. No card for opening it.
    static func secondaryPress(_ t: Target) -> Rule {
        if let why = basic(t) { return .refuse(why) }
        guard menuRoles.contains(t.role) else { return .refuse(notThatKind) }
        if t.role == .row, !t.spoken { return .refuse(rowByName) }
        guard t.showsMenu else { return .refuse(noMenu) }
        guard t.twins == 0 else { return .refuse(ambiguous) }
        return .run
    }

    /// Hover: moves the pointer over the control and reads its help text. Never clicks.
    static func hover(_ t: Target) -> Rule {
        if let why = basic(t) { return .refuse(why) }
        guard t.role != .scrollArea else { return .refuse(notThatKind) }
        return .run
    }

    /// The help text a hover found, as data: cleaned, capped and withheld whole when it could pass for an approval.
    static func hoverLine(name: String, help: String?) -> String {
        let shown = AgentPlan.clean(name, limit: 60).map { "“" + $0 + "”" } ?? "that control"
        guard let help, let text = AgentReach.safeText(help) else { return "Pointer over " + shown + ". " + hoverNoHelp }
        return "Pointer over " + shown + ". Help text: " + text
    }

    // MARK: Cards

    private static func kind(_ role: ScreenSnapshot.Role) -> String {
        switch role {
        case .row: return "row"
        case .link: return "link"
        case .menuButton: return "menu button"
        case .tab: return "tab"
        case .radio: return "option"
        case .checkbox: return "checkbox"
        case .popup: return "pop-up menu"
        case .slider: return "slider"
        default: return "button"
        }
    }

    private static func finish(_ text: String) -> String? {
        text.count <= 600 && !AgentPlan.impersonates(text) ? text : nil
    }

    static func doubleDetail(app: String, role: ScreenSnapshot.Role, name: String) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), let shown = AgentPlan.clean(name, limit: 60), shown == name else { return nil }
        return finish("Double click the \(kind(role)) “\(shown)” in \(owner). This usually opens a file, a link or an app." +
                      " It may start something that cannot be undone. I will check that something changed.")
    }

    static func rightDetail(app: String, role: ScreenSnapshot.Role, name: String) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        let shown = AgentPlan.clean(name, limit: 60).map { " “" + $0 + "”" } ?? ""
        return finish("Right click the \(kind(role))\(shown) in \(owner) to open its menu. I will read the items and close the menu if you stop.")
    }

    static func contextDetail(app: String, owner name: String, item: String, consequential: Bool) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), AgentReach.itemTitleValid(item) else { return nil }
        let target = AgentPlan.clean(name, limit: 60).map { " of “" + $0 + "”" } ?? ""
        var text = "Choose “\(item)” from the context menu\(target) in \(owner)."
        text += consequential ? " This may send, delete or change something that cannot be undone." : " I will check that something changed."
        return finish(text)
    }

    /// The card for a drag names both ends. An offset drag names where the drop lands.
    static func dragDetail(app: String, source: String, destination: String?, dx: Int, dy: Int) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), let from = AgentPlan.clean(source, limit: 60), from == source else { return nil }
        var text = "Drag “\(from)” "
        if let destination {
            guard let to = AgentPlan.clean(destination, limit: 60), to == destination else { return nil }
            text += "onto “\(to)”"
        } else {
            text += offsetWords(dx: dx, dy: dy) + " inside its window"
        }
        text += " in \(owner). This may move or change things and cannot always be undone. I will check that something moved."
        return finish(text)
    }

    static func offsetWords(dx: Int, dy: Int) -> String {
        var parts = [String]()
        if dx != 0 { parts.append("\(abs(dx)) points " + (dx > 0 ? "right" : "left")) }
        if dy != 0 { parts.append("\(abs(dy)) points " + (dy > 0 ? "down" : "up")) }
        return parts.joined(separator: " and ")
    }

    static func selectDetail(app: String) -> String? {
        AgentPlan.clean(app, limit: 40).map { "Select the object in \($0)." }
    }

    /// Resize goes through the inspector's own size fields, never a drag on a handle. Right and down make the
    /// object bigger, left and up smaller. The field the pack names is the width for left and right, the
    /// height for up and down.
    struct ResizePlan: Equatable, Sendable {
        var field: String
        var width: Bool
        /// Signed change in points.
        var delta: Int
        /// The other inspector fields the pack names (x, y and the paired size). The field is only the right one
        /// when all of them sit in the same container.
        var others: [String] = []
    }

    /// True when every other inspector field is among the field names found together in one container.
    static func inspectorGroupOK(_ plan: ResizePlan, containerNames: [String]) -> Bool {
        let have = Set(containerNames.map { PackText.normalised($0) })
        return !plan.others.isEmpty && plan.others.allSatisfy { have.contains(PackText.normalised($0)) }
    }

    static func resizePlan(_ pack: AppPack?, direction: String, amount: Int) -> ResizePlan? {
        guard let pack, pack.isValid, (1...200).contains(amount), let inspector = pack.canvas?.inspector else { return nil }
        let widthOthers = [inspector.x, inspector.y, inspector.height].compactMap { $0 }
        let heightOthers = [inspector.x, inspector.y, inspector.width].compactMap { $0 }
        switch direction {
        case "right": return inspector.width.map { ResizePlan(field: $0, width: true, delta: amount, others: widthOthers) }
        case "left": return inspector.width.map { ResizePlan(field: $0, width: true, delta: -amount, others: widthOthers) }
        case "down": return inspector.height.map { ResizePlan(field: $0, width: false, delta: amount, others: heightOthers) }
        case "up": return inspector.height.map { ResizePlan(field: $0, width: false, delta: -amount, others: heightOthers) }
        default: return nil
        }
    }

    static func resizeDetail(app: String, name: String, plan: ResizePlan) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), let field = AgentPlan.clean(plan.field, limit: 40) else { return nil }
        let shown = AgentPlan.clean(name, limit: 60).map { " “" + $0 + "”" } ?? ""
        let how = plan.delta > 0 ? "bigger" : "smaller"
        return finish("Make the selected object\(shown) \(abs(plan.delta)) points \(how) in \(owner) by changing its \(field) field. I will check that the object's size changed, and put the old size back if not.")
    }

    static func moveDetail(app: String, name: String, direction: String, points: Int) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40) else { return nil }
        let shown = AgentPlan.clean(name, limit: 60).map { " “" + $0 + "”" } ?? ""
        return finish("Move the selected object\(shown) \(points) points \(direction) in \(owner) with the arrow keys. I will check that it moved.")
    }

    // MARK: Slider

    /// A slider moves along its own horizontal track by setting its value, never by a synthesized drag. The offset
    /// is only a distance along the track, inside the slider's own frame.
    static func sliderDrag(_ source: Target, dx: Int, dy: Int, frame: CGRect) -> Bool {
        guard source.role == .slider, !source.name.isEmpty, dy == 0, dx != 0, abs(dx) >= 2, frame.width >= frame.height,
              frame.width > 0 else { return false }
        let to = CGPoint(x: frame.midX + CGFloat(dx), y: frame.midY)
        return frame.insetBy(dx: -1, dy: -1).contains(to)
    }

    /// The new value for a slider moved by `dx` points of its `width`, clamped to its range. Nil when the range is
    /// unusable or nothing would change.
    static func sliderValue(current: Double, min low: Double, max high: Double, dx: Int, width: CGFloat) -> Double? {
        guard low.isFinite, high.isFinite, current.isFinite, high > low, width > 0, current >= low, current <= high else { return nil }
        let next = Swift.min(high, Swift.max(low, current + Double(dx) / Double(width) * (high - low)))
        return next == current ? nil : next
    }

    /// The drag rule. Only a named slider on its own track is ever moved, and it is reversible by itself.
    static func drag(_ source: Target, dx: Int, dy: Int, frame: CGRect, destination: Bool = false) -> Rule {
        if let why = basic(source) { return .refuse(why) }
        guard source.role == .slider, !destination else { return .refuse(dragKinds) }
        guard named(source), source.twins == 0, !AgentWide.consequentialWording(source.name) else { return .refuse(needName) }
        guard dy == 0 else { return .refuse(dragAxis) }
        guard sliderDrag(source, dx: dx, dy: dy, frame: frame) else { return .refuse(dragLength) }
        return .run
    }

    /// Whether a drag step is a slider along its own track, from the snapshot alone (the tier, before native reads).
    static func sliderStep(_ step: AgentStep, in s: ScreenSnapshot) -> Bool {
        guard step.op == .drag, let index = step.target, let item = s.element(s.id(index)), item.role == .slider, item.source == .ax,
              item.enabled, item.labelRisk == .read, !item.label.isEmpty, step.destination == nil,
              !AgentWide.consequentialWording(item.label),
              case .number(let dx)? = step.arguments.dropFirst(2).first, case .number(let dy)? = step.arguments.dropFirst(3).first
        else { return false }
        return sliderDrag(Target(role: .slider, axRole: "AXSlider", name: item.label), dx: dx, dy: dy, frame: item.frame)
    }

    // MARK: Display space

    /// An AppKit screen frame (origin bottom left, y up) in the Accessibility and Quartz space the snapshot uses
    /// (origin top left, y down). `top` is the main display's maximum y.
    static func cgRect(_ appKit: CGRect, top: CGFloat) -> CGRect {
        CGRect(x: appKit.minX, y: top - appKit.maxY, width: appKit.width, height: appKit.height)
    }

    /// Whether a Quartz point lies inside exactly one of the AppKit display frames.
    static func displayContains(_ frames: [CGRect], top: CGFloat, point: CGPoint) -> Bool {
        frames.filter { cgRect($0, top: top).contains(point) }.count == 1
    }

    // MARK: Events

    /// Posts events. The native one uses CGEvent. A test records them.
    protocol Poster {
        func move(to point: CGPoint)
        func down(at point: CGPoint, clicks: Int)
        func up(at point: CGPoint, clicks: Int)
    }

    enum ClickOutcome: Equatable, Sendable { case done, firstOnly, refused }

    /// Two clicks. Each click posts its down and up together, so no button is ever held across a wait. Before the
    /// second click the target is looked at again, and nothing changed (a window or sheet appeared) is checked.
    /// Stop, a failed live check, a thrown or false recheck or a changed screen leaves just the first click.
    @MainActor static func runDoubleClick(at point: CGPoint, poster: Poster, live: () -> Bool, recheck: () throws -> Bool,
                                          changed: () -> Bool, sleep: (Duration) async -> Bool) async -> ClickOutcome {
        guard live(), (try? recheck()) == true else { return .refused }
        poster.move(to: point)
        poster.down(at: point, clicks: 1)
        poster.up(at: point, clicks: 1)
        guard await sleep(.milliseconds(60)), live(), (try? recheck()) == true, !changed() else { return .firstOnly }
        poster.down(at: point, clicks: 2)
        poster.up(at: point, clicks: 2)
        return .done
    }

    /// Hover. The help text is read without moving the pointer where the control offers it. Only when it does not
    /// is the pointer moved over the control, and it is always put back where it was.
    @MainActor static func runHover(name: String, at point: CGPoint, original: CGPoint, poster: Poster, live: () -> Bool,
                                    recheck: () throws -> Bool, help: () -> String?,
                                    sleep: (Duration) async -> Bool) async -> String? {
        if let text = help(), !text.isEmpty { return hoverLine(name: name, help: text) }
        guard live(), (try? recheck()) == true else { return nil }
        poster.move(to: point)
        var proceed = true
        for _ in 0..<2 where proceed { proceed = await sleep(.milliseconds(450)) && live() }
        let found = proceed ? help() : nil
        poster.move(to: original)
        return proceed ? hoverLine(name: name, help: found) : nil
    }

    enum CloseResult: Equatable, Sendable { case closed, stuck }

    /// Closes a menu Proxa opened and checks it is gone. Nothing is sent when no menu is open. Otherwise the menu's
    /// own cancel action first, then Escape to the app, looking again after each, at most `tries` times.
    @MainActor static func closeMenu(isOpen: () -> Bool, cancel: () -> Void, escape: () -> Void,
                                     sleep: (Duration) async -> Bool, tries: Int = 4) async -> CloseResult {
        guard isOpen() else { return .closed }
        cancel()
        for _ in 0..<tries {
            _ = await sleep(.milliseconds(60))
            if !isOpen() { return .closed }
            escape()
        }
        _ = await sleep(.milliseconds(60))
        return isOpen() ? .stuck : .closed
    }

    /// The same without waiting, for Stop: it cannot sleep, so it tries the cancel action and then Escape once.
    static func closeMenuNow(isOpen: () -> Bool, cancel: () -> Void, escape: () -> Void) {
        guard isOpen() else { return }
        cancel()
        if isOpen() { escape() }
    }

    /// Keys that may be pressed as arrows only while the keyboard focus is on something that is not text or a list.
    static func focusAllowsArrows(role: String?) -> Bool {
        guard let role else { return false }
        return !["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXList", "AXTable", "AXOutline", "AXBrowser",
                 "AXMenu", "AXMenuItem", "AXPopUpButton", "AXSlider", "AXScrollArea", "AXWebArea"].contains(role)
    }

    /// Mail and Messages: acting on their rows and menus can send, so a right click, select or hover is refused
    /// with a sentence, never left to a card that has no title.
    static func appRefusal(_ op: AgentStep.Op, bundle: String) -> String? {
        guard [.secondaryPress, .selectObject, .hover].contains(op),
              AgentWide.consequentialBundles.contains(bundle.lowercased()) else { return nil }
        return mailRefusal
    }

    // MARK: Context menu hold

    /// The one context menu a right click opened, until the next step uses it or it is closed.
    struct Hold: Equatable, Sendable {
        var bundle: String
        var pid: Int32
        var window: UInt32
        var path: [Int]
        var frame: CGRect
        var role: ScreenSnapshot.Role
        var name: String
        /// The titles the person and the planner were shown, exactly.
        var titles: [String]
        var openedAt: ContinuousClock.Instant
        /// Set when a spoken right click opened it. It is chosen from by number, not by a snapshot element.
        var spoken = false
        static let lifetime: Duration = .seconds(20)

        func fresh(_ now: ContinuousClock.Instant) -> Bool { now >= openedAt && now - openedAt <= Self.lifetime }

        /// The same element, in the same window of the same process: the planner's `choose` must name this one.
        func matches(_ item: ScreenSnapshot.Element, in s: ScreenSnapshot) -> Bool {
            item.source == .ax && item.path == path && item.frame == frame && item.role == role && s.pid == pid &&
                s.window.id == window && s.bundle == bundle
        }
    }

    /// Records every release, so a test can prove an opened menu is closed exactly once whatever ends it.
    struct MenuLedger: Equatable, Sendable {
        private(set) var hold: Hold?
        private(set) var released = [Why]()
        init() {}
        enum Why: Equatable, Sendable { case stop, loopEnded, otherStep, targetChanged, expired, chosen, replaced }
        enum Admission: Equatable, Sendable { case none, choose(Hold), close(Hold, Why) }

        /// A new menu replaces an older one. The older one must be closed by the caller.
        mutating func open(_ next: Hold) -> Hold? {
            let old = hold
            if old != nil { released.append(.replaced) }
            hold = next
            return old
        }
        /// Returns the hold that needs closing, once. Nil when nothing is open.
        mutating func release(_ why: Why) -> Hold? {
            guard let old = hold else { return nil }
            hold = nil
            released.append(why)
            return old
        }
        /// What a step does to an open menu. A `choose` on the same element keeps it for the choose. Any other
        /// step, another element, or a menu that outlived its time closes it first.
        mutating func admit(_ step: AgentStep, in s: ScreenSnapshot, now: ContinuousClock.Instant) -> Admission {
            guard let current = hold else { return .none }
            guard current.fresh(now) else {
                guard let old = release(.expired) else { return Admission.none }
                return Admission.close(old, .expired)
            }
            if step.op == .choose, let index = step.target, let item = s.element(s.id(index)), current.matches(item, in: s) {
                return Admission.choose(current)
            }
            let why: Why = step.op == .choose || step.target != nil ? .targetChanged : .otherStep
            guard let old = release(why) else { return Admission.none }
            return Admission.close(old, why)
        }
    }

    /// Title cleaning for what a menu shows. Titles that could carry an address, a long number or a secret are dropped.
    static func shownTitles(_ raw: [AgentReach.PopupItem]) -> [String] {
        var seen = Set<String>()
        var titles = [String]()
        for item in raw where item.enabled && !item.hidden && !item.separator && !item.submenu {
            guard AgentReach.itemTitleValid(item.title), seen.insert(item.title).inserted else { continue }
            titles.append(item.title)
            if titles.count == 12 { break }
        }
        return titles
    }

    /// What the planner and the person are told after a menu opened. Titles are untrusted data.
    static func menuLine(_ titles: [String]) -> String? {
        guard !titles.isEmpty else { return nil }
        let numbered = titles.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: ", ")
        let line = "Menu: " + numbered + ". " + PointerVoice.pickHint
        return line.count <= 400 ? line : nil
    }

    /// An item chosen from an open context menu. The title must be one that was shown, and must match exactly
    /// one live item that is enabled, visible and not a submenu. Always a card.
    static func contextChoose(_ hold: Hold, wanted: String, live: [AgentReach.PopupItem]?) -> Rule {
        guard AgentReach.itemTitleValid(wanted), hold.titles.contains(wanted) else { return .refuse(notInMenu) }
        // The menu on screen must be exactly the one that was listed, never a different one with the same item.
        if let live {
            guard shownTitles(live) == hold.titles else { return .refuse(menuChanged) }
            if AgentReach.pickItem(wanted, in: live) == nil { return .refuse(AgentReach.choiceNotFound) }
        }
        return .review(consequential: AgentWide.consequentialWording(wanted) || riskyItem(wanted))
    }

    private static let riskyItems: Set<String> = ["bin", "trash", "rubbish", "remove", "rename", "compress", "share", "send",
                                                  "airdrop", "mail", "move", "empty", "eject", "format", "replace", "overwrite"]

    static func riskyItem(_ title: String) -> Bool {
        PackText.normalised(title).split(separator: " ").contains { riskyItems.contains(String($0)) }
    }

    enum MenuVerdict: Equatable, Sendable { case opened, none, cancelled }

    /// The bounded wait for a menu to open after a right click. `close` runs exactly once on every outcome
    /// except `opened`, where the hold takes over and the ledger closes it later. Stop at any live check, sleep
    /// or sample ends the wait as cancelled with no later sample.
    @MainActor static func verifyMenu(delays: [Duration] = AgentWide.delays, live: () -> Bool, sleep: (Duration) async -> Bool,
                                      sample: () async -> Bool?, close: () -> Void) async -> MenuVerdict {
        var verdict = MenuVerdict.none
        for delay in delays {
            guard live(), await sleep(delay), live() else { verdict = .cancelled; break }
            let seen = await sample()
            guard live() else { verdict = .cancelled; break }
            if seen == true { verdict = .opened; break }
        }
        if verdict != .opened { close() }
        return verdict
    }

    // MARK: Objects

    /// Arrow key presses for a nudge or a move. Plain presses move one point, shifted presses ten.
    struct Presses: Equatable, Sendable {
        var key: String
        var plain: Int
        var shifted: Int
        var points: Int { plain + shifted * 10 }
    }

    /// Nudge: 1 to 10 points, plain presses only. Move: up to 200 points, in tens with shift and ones without,
    /// at most 20 presses. Anything else is refused whole.
    static func arrows(_ op: AgentStep.Op, direction: String, amount: Int) -> Presses? {
        guard ["up", "down", "left", "right"].contains(direction) else { return nil }
        switch op {
        case .nudge:
            guard (1...10).contains(amount) else { return nil }
            return Presses(key: direction, plain: amount, shifted: 0)
        case .moveObject:
            guard (1...200).contains(amount) else { return nil }
            let tens = amount / 10, ones = amount % 10
            guard tens + ones <= 20 else { return nil }
            return Presses(key: direction, plain: ones, shifted: tens)
        default: return nil
        }
    }

    /// Select, nudge, move and resize act on an object the snapshot lists as a row. Nudge and move need a pack that says
    /// arrow keys move the selected object, the object already selected, and the app in front. Resize needs a pack
    /// that names the inspector's size fields, and the object already selected.
    static func object(_ op: AgentStep.Op, _ t: Target, direction: String = "", amount: Int = 0, pack: AppPack?) -> Rule {
        if let why = basic(t) { return .refuse(why) }
        guard t.role == .row else { return .refuse(notThatKind) }
        switch op {
        case .selectObject: return .run
        case .resizeObject:
            guard resizePlan(pack, direction: direction, amount: max(amount, 1)) != nil else { return .refuse(resizeOff) }
            guard t.selected == true else { return .refuse(nudgeSelect) }
            guard (1...200).contains(amount) else { return .refuse(resizeAmount) }
            return .review(consequential: false)
        case .nudge, .moveObject:
            guard let pack, pack.isValid, pack.nudgeEnabled else { return .refuse(nudgeOff) }
            guard t.selected == true else { return .refuse(nudgeSelect) }
            guard arrows(op, direction: direction, amount: amount) != nil else { return .refuse(nudgeAmount) }
            return .review(consequential: false)
        default: return .refuse(notThatKind)
        }
    }

    // MARK: One decision for the executor and the stand-ins

    /// Which switches and source a pointer step arrives with. A planner step needs the loop and the wide key. A
    /// fixed spoken phrase (double click or right click by name, then a pick) needs neither.
    struct Gates: Sendable {
        var wide = false
        var loop = false
        var spoken = false
        /// `proxa.canvas.objects`: moving and resizing objects needs its own switch on top of the agent switches.
        var objects = false
        /// `proxa.pointer.drag`: a drag of anything but a slider (core/AgentDrag.swift). Off, every such drag is refused as before.
        var drag = false
    }

    /// The whole decision for one pointer or object step, from the snapshot and what native read live. The executor
    /// and the injection check both call this, so they cannot disagree.
    static func rule(_ step: AgentStep, in s: ScreenSnapshot, gates: Gates, pack: AppPack? = nil, hold: Hold? = nil,
                     live: Live = Live(), menu: [AgentReach.PopupItem]? = nil, ends: AgentDrag.Ends? = nil) -> Rule {
        let spokenOps: [AgentStep.Op] = [.doublePress, .secondaryPress, .choose]
        guard (gates.spoken && spokenOps.contains(step.op)) || (gates.wide && gates.loop) else { return .refuse(switchedOff) }
        if let why = appRefusal(step.op, bundle: s.bundle) { return .refuse(why) }
        guard let item = step.target.flatMap({ s.element(s.id($0)) }) else { return .refuse(unsafeHere) }
        var live = live
        live.spoken = gates.spoken
        let t = target(item: item, in: s, live: live)
        switch step.op {
        case .doublePress: return doublePress(t)
        case .secondaryPress: return secondaryPress(t)
        case .hover: return hover(t)
        case .drag:
            // A slider along its own track keeps its own path whatever the drag switch says. Any other drag needs the
            // drag switch, and then the decision is AgentDrag's, from the live ends when native code read them.
            let slider = item.role == .slider && step.destination == nil
            if gates.drag && !slider {
                guard let found = ends ?? AgentDrag.standIn(step, in: s) else {
                    // No target and no whole offset is a malformed step, not a pair of unreadable names.
                    let malformed: Bool = step.destination == nil && !AgentDrag.hasOffset(step)
                    return .refuse(malformed ? AgentDrag.malformed(dragOn: true) : AgentDrag.needNames)
                }
                return AgentDrag.rule(found)
            }
            guard case .number(let dx)? = step.arguments.dropFirst(2).first, case .number(let dy)? = step.arguments.dropFirst(3).first
            else { return .refuse(AgentDrag.malformed(dragOn: gates.drag)) }
            return drag(t, dx: dx, dy: dy, frame: item.frame, destination: step.destination != nil)
        case .selectObject: return object(.selectObject, t, pack: pack)
        case .nudge, .moveObject, .resizeObject:
            guard gates.objects else { return .refuse(objectsOff) }
            var direction = "", amount = 0
            if case .word(let word)? = step.arguments.dropFirst().first { direction = word }
            if case .number(let n)? = step.arguments.dropFirst(2).first { amount = n }
            return object(step.op, t, direction: direction, amount: amount, pack: pack)
        case .choose:
            guard let hold, hold.matches(item, in: s), let wanted = step.text else { return .refuse(menuChanged) }
            if let why = basic(t) { return .refuse(why) }
            return contextChoose(hold, wanted: wanted, live: menu)
        default: return .refuse(switchedOff)
        }
    }

    /// The planner stand-in used by tests and tools: both keys on, not spoken.
    static func dispatchable(_ step: AgentStep, in s: ScreenSnapshot, pack: AppPack?, hold: Hold? = nil,
                             live: Live = Live()) -> Bool {
        rule(step, in: s, gates: Gates(wide: true, loop: true, spoken: false, objects: true), pack: pack, hold: hold, live: live).allowed
    }
}

extension AgentStep.Op {
    /// Steps whose result text is data from the screen (a tooltip, a menu's items). It is cleaned and capped before
    /// anyone hears it, recorded as data for the next prompt, and never parsed as a step.
    var returnsData: Bool { self == .hover || self == .secondaryPress || self == .readPage || self == .lookupManual }
}

/// Fixed spoken forms for the two pointer steps the person can name themselves.
enum PointerVoice {
    enum Kind: Equatable, Sendable { case doubleClick, rightClick }
    struct Request: Equatable, Sendable {
        let kind: Kind
        let name: String
    }

    static let pickHint = "Say pick and a number."
    static let pickLost = "That menu is closed. Right click again."

    static func several(_ count: Int, name: String) -> String { "I can see \(count) called “\(name)”. Say which one." }
    static func notFound(_ name: String) -> String { "I can’t find “" + name + "” here." }

    /// "double click budget", "right click the notes folder". The name is plain words, up to four, never a
    /// compound request. Hyphens and a leading "the" are dropped.
    static func parse(_ raw: String) -> Request? {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        let words = Command.normal(raw.replacingOccurrences(of: "-", with: " "))
        for (prefix, kind) in [("double click ", Kind.doubleClick), ("right click ", Kind.rightClick)] where words.hasPrefix(prefix) {
            var name = String(words.dropFirst(prefix.count))
            if name.hasPrefix("the ") { name = String(name.dropFirst(4)) }
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " '&."))
            let parts = name.split(separator: " ").map(String.init)
            guard (1...40).contains(name.utf8.count), name.unicodeScalars.allSatisfy(allowed.contains), (1...4).contains(parts.count),
                  !parts.contains("then"), !parts.contains("and"), name.first != ".", !["here", "the", "this", "that", "it"].contains(name) else { return nil }
            return Request(kind: kind, name: name)
        }
        return nil
    }

    private static let numberWords = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
                                      "nine": 9, "ten": 10, "eleven": 11, "twelve": 12]

    /// "pick two", "pick 2", "pick number two". "Choose" is the numbered panel's word, so it is not used here.
    static func pick(_ raw: String) -> Int? {
        var words = Command.normal(raw)
        for lead in ["pick number ", "pick "] where words.hasPrefix(lead) {
            words = String(words.dropFirst(lead.count))
            return Int(words).flatMap { (1...12).contains($0) ? $0 : nil } ?? numberWords[words]
        }
        return nil
    }

    enum Plan: Equatable {
        case none
        case say(String)
        case step(AgentStep)
    }

    /// From a spoken phrase to the step it means, or the sentence to say instead. `names` gives the live name of a
    /// row or link, which a snapshot never holds. A pick needs the menu a spoken right click left open. Nothing
    /// here acts: the step then goes through the executor, which decides again.
    static func plan(_ command: String, in s: ScreenSnapshot, names: (ScreenSnapshot.Element) -> String?,
                     hold: AgentPointer.Hold?) -> Plan {
        if let said = parse(command) {
            let roles = said.kind == .doubleClick ? AgentPointer.doubleRoles : AgentPointer.menuRoles
            var found = [Int]()
            for (index, item) in s.elements.enumerated() where item.source == .ax && item.enabled && roles.contains(item.role) {
                let name = [.row, .link].contains(item.role) ? (names(item) ?? "") : item.label
                if matches(said.name, ScreenSnapshot.mask(name)) { found.append(index) }
            }
            guard !found.isEmpty else { return .say(notFound(said.name)) }
            guard found.count == 1 else { return .say(several(found.count, name: said.name)) }
            let op: AgentStep.Op = said.kind == .doubleClick ? .doublePress : .secondaryPress
            guard let step = try? AgentStep.local(op, [found[0]], in: s) else { return .say(notFound(said.name)) }
            return .step(step)
        }
        if let number = pick(command) {
            guard let hold, hold.spoken else { return .none }
            guard hold.titles.indices.contains(number - 1),
                  let index = s.elements.indices.first(where: { hold.matches(s.elements[$0], in: s) }),
                  let step = try? AgentStep.local(.choose, [index, hold.titles[number - 1]], in: s) else { return .say(pickLost) }
            return .step(step)
        }
        return .none
    }

    private static func squash(_ text: String) -> String {
        PackText.normalised(text)
    }

    /// The spoken name matches a control's name exactly, or the name without one file extension.
    static func matches(_ spoken: String, _ candidate: String) -> Bool {
        let want = squash(spoken)
        guard !want.isEmpty else { return false }
        if squash(candidate) == want { return true }
        if let dot = candidate.lastIndex(of: "."), candidate.distance(from: dot, to: candidate.endIndex) <= 6, dot != candidate.startIndex {
            return squash(String(candidate[..<dot])) == want
        }
        return false
    }
}
