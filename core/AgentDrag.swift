import Foundation

/// General drag and drop for the plan loop, behind `proxa.pointer.drag` (off by default, and a child of the Agent and
/// Wider actions switches). A slider along its own track keeps its own path in core/AgentPointer.swift and never
/// comes here.
///
/// Card only, for this release: every general drag that is not refused is a review card naming both live ends. The
/// snapshot reader gives rows no name (core/ScreenSnapshot.swift), so the model always picks a row blind, and there is
/// no plain path to fall back to. Nothing a drag does is undone by Proxa.
///
/// Both ends are snapshot IDs. The model never gives a coordinate: an offset drag gives a bounded distance from the
/// source, and the point it lands on must still be inside the source window and over a control the native code can
/// read back. Every decision is a value here. Native code (apps/macos/AgentPointerNative.swift) reads the live tree
/// into `End` and `Scene`, asks these rules, and posts only what they allow, through a `Grip` that always lets go.
enum AgentDrag {
    static let key = "proxa.pointer.drag"

    // MARK: Fixed wording (local, never model or screen text)

    static let sourceKind = "I only drag a row or an item, never a button, link, field or menu."
    static let dropKind = "I only drop onto a row, an item, a list, a button or a tab."
    static let nativeOnly = "I only drag between controls in an app on this Mac, never on a web page."
    static let needNames = "I can’t read a safe name for both ends of that drag, so I left it."
    static let needUnder = "I can’t read what is under the place that drag would end, so I left it."
    static let sameEnd = "That drag would start and end on the same control."
    static let distance = "That drag is too short, too long or leaves its window."
    static let privateWindow = "That window may be private, so I don’t drag in it."
    static let protectedApp = "I don’t drag in that app, to keep what is in it safe."
    static let secureInput = "A secure field is active, so I did not drag."
    static let notFront = "That app is no longer in front, so I did not drag."
    static let unsafeEnd = "One end of that drag is not safe to use, so I left it."
    static let changed = "Something changed, so I tried to cancel the drag and let go where it started."
    static let cancelledQuiet = "I let go where the drag started and saw no change in this window."
    static let cancelledMoved = "I tried to cancel the drag, but something in this window changed. Check it."
    static let cancelledUnknown = "I tried to cancel the drag, but I could not check what changed. Check the screen."
    static let stoppedQuiet = "Stopped. I let go where the drag started and saw no change in this window."
    static let stoppedMoved = "Stopped. I tried to cancel the drag, but something in this window changed. Check it."
    static let stoppedUnknown = "Stopped. I let go where the drag started, but I could not check what changed. Check the screen."
    static let noChange = "I let go over the target but saw nothing change."
    static let unconfirmed = "I let go over the target but could not confirm the result. Check the screen."
    static let notStarted = "Something changed before I pressed, so I did not drag."
    static let needTarget = "That drag has no target or distance I can use, so I left it."

    static let all: [String] = [sourceKind, dropKind, nativeOnly, needNames, needUnder, sameEnd, distance, privateWindow,
                                protectedApp, secureInput, notFront, unsafeEnd, changed, cancelledQuiet, cancelledMoved,
                                cancelledUnknown, stoppedQuiet, stoppedMoved, stoppedUnknown, noChange, unconfirmed, notStarted,
                                needTarget]

    /// The line for a drag step whose target and offset are missing or malformed. With the drag switch off the old
    /// slider-only line is still true; with it on, saying Proxa never drags anything else would be false.
    static func malformed(dragOn: Bool) -> String {
        dragOn ? needTarget : AgentPointer.dragKinds
    }

    /// The step carries a whole offset: a number across and a number down after the word.
    static func hasOffset(_ step: AgentStep) -> Bool {
        guard case .number? = step.arguments.dropFirst(2).first, case .number? = step.arguments.dropFirst(3).first else {
            return false
        }
        return true
    }

    // MARK: Ends

    /// What may be picked up: a list row or an item. A mouse down and up on a button, link, tab, checkbox or pop-up
    /// is a click, so letting go where the drag started would press it. Those are never sources.
    static let sourceRoles: Set<ScreenSnapshot.Role> = [.row, .item]
    /// What may be dropped onto. A mouse up over a button that was not pressed down there is not a click.
    static let dropRoles: Set<ScreenSnapshot.Role> = [.row, .item, .scrollArea, .button, .tab]
    /// Drop targets that hold things. A drop onto anything else (a button or a tab) does whatever that control does
    /// with what it is given, which Proxa cannot know, so it is always a card.
    static let holderRoles: Set<ScreenSnapshot.Role> = [.row, .item, .scrollArea]
    /// Longest offset on either axis, in points.
    static let maxOffset = 1200
    static let minDistance: CGFloat = 4

    /// One end, as native code read it live. `name` is the live name, masked like every label, never the model's text.
    /// The source is always a native control found by its path. Only the drop end may be `.vision`: native code then
    /// reads whatever the live tree holds at the centre of that guess, and the drop is always a card.
    struct End: Equatable, Sendable {
        var role: ScreenSnapshot.Role
        var source: ScreenSnapshot.Source
        var name: String
        var names: [String] = []
        var frame: CGRect
        var pid: Int32
        var bundle: String
        var window: UInt32
        var enabled = true
        /// The hit test at the frame's centre found this element, or something inside it.
        var hit = true
        var secure = false
        var sheet = false
        /// The Dock's Trash, or a control that is the Bin or Trash.
        var trash = false
        var labelRisk: RiskTier = .read
        /// The snapshot the model saw carried this end's name. A row's name is never put in the snapshot, and an
        /// offset landing is never named by the model, so those are false. Kept for the card's honesty: every general
        /// drag is a card whatever this says.
        var seen = true
    }

    enum Drop: Equatable, Sendable {
        case onto(End)
        /// `under` is the control the hit test found at the landing point. An offset drag needs one.
        case offset(dx: Int, dy: Int, under: End?)

        /// The end the button comes up over, wherever it came from.
        var end: End? {
            switch self {
            case .onto(let end): return end
            case .offset(_, _, let under): return under
            }
        }

        /// The drop end is a vision guess, read live at its centre.
        var vision: Bool { end?.source == .vision }
    }

    /// The moment around the drag.
    struct Scene: Equatable, Sendable {
        var frontPID: Int32
        var frontBundle: String
        var secureInput = false
        var privacy: BrowserPrivacy = .unknown
        /// The source window, in the snapshot's space.
        var windowBounds: CGRect
        var ownPID: Int32 = -1
        /// The snapshot is of a web page. Nothing on a web page is dragged.
        var web = false
    }

    struct Ends: Equatable, Sendable {
        var source: End
        var drop: Drop
        var scene: Scene
    }

    /// A browser, by the one definition in core/PrivateWindow.swift (its table, by bundle or prefix), so the two lists
    /// can never drift apart.
    static func browser(_ bundle: String) -> Bool {
        PrivateWindow.isBrowser(bundle)
    }

    /// A browser window counts only when it says outright it is not private. Any other window only needs not to say it is.
    static func privacyOK(_ privacy: BrowserPrivacy, bundle: String) -> Bool {
        if browser(bundle) { return privacy == .normal }
        return privacy != .privateWindow
    }

    // MARK: The drop end's own window

    /// The window a drop end found at a point sits in, judged with that end's own app, before any name is read from
    /// it. Native code fills this at planning from the live tree and reuses it at press and at release, so the release
    /// check stays within `releaseBudget`.
    struct DropWindow: Equatable, Sendable {
        var pid: Int32
        var window: UInt32
        /// The bundle of the process that owns the end, never merely the front app's.
        var bundle: String
        /// `PrivateWindow.windowVerdict` on the end's own window with its own bundle, marked incomplete when a read
        /// failed. Nil when the end sits in no window at all (a Dock item), or when it is in the source's own window.
        var verdict: PrivateWindow.Verdict?
        var install = PrivateWindow.Install(version: nil, locales: nil)
        /// What the owner's Info.plist says about web links, for an end in no window.
        var handler: PrivateWindow.URLHandler?
        /// For a Dock item: what it opens, read from its AXURL. The Dock process itself offers no web links, so
        /// judging the Dock alone would let a drop onto a browser's icon through.
        var dock: DockTarget?
        /// The end's own window (its AXWindow, by position and size) is the top window listed at the drop point.
        /// False refuses: what is drawn there is not the window that was judged.
        var windowMatches = true
    }

    /// What a Dock item opens.
    enum DockTarget: Equatable, Sendable {
        /// The AXURL could not be read.
        case unreadable
        /// A link that is not a file: a web address kept in the Dock.
        case web
        /// An app, with its bundle identifier ("" when unreadable) and what its Info.plist says about web links.
        case app(bundle: String, handler: PrivateWindow.URLHandler)
        /// A file, a folder or the Bin.
        case item
    }

    /// Whether a drop onto a Dock item may go ahead: never onto an app in the browser table or one that declares
    /// itself a web handler or whose Info.plist could not be read, never onto a web link, never when the item could
    /// not be read. A file, a folder or the Bin may.
    static func dockOK(_ target: DockTarget) -> Bool {
        switch target {
        case .unreadable, .web: return false
        case .item: return true
        case .app(let bundle, let handler):
            if bundle.isEmpty || browser(bundle) { return false }
            return handler == .notWeb
        }
    }

    /// The end's own window and the window listed on top at the drop point are the same: equal frames, within two
    /// points. Nil on either side (the frame could not be read) is a mismatch.
    static func sameWindowFrame(_ own: CGRect?, listed: CGRect?) -> Bool {
        guard let own, let listed else { return false }
        let close: (CGFloat, CGFloat) -> Bool = { abs($0 - $1) <= 2 }
        return close(own.minX, listed.minX) && close(own.minY, listed.minY) && close(own.width, listed.width)
            && close(own.height, listed.height)
    }

    /// Whether names may be read from a drop end in this window and the drop made there. The source's own window is
    /// judged by the scene as before. Any other window (another app, or another window of the same app) is judged by
    /// its own verdict: a private signal, a failed or unfinished read, or an unknown browser refuses; a browser window
    /// only where a drag is allowed today, a window confirmed ordinary (Safari alone); any other app by the shared gate
    /// (`PrivateWindow.mayRead`). An end in no window is allowed only in an app that is not a browser and whose
    /// Info.plist was read and offers no web links.
    static func dropWindowOK(_ drop: DropWindow, sourcePID: Int32, sourceWindow: UInt32) -> Bool {
        if drop.pid == sourcePID && drop.window == sourceWindow { return true }
        guard drop.windowMatches else { return false }
        guard let verdict = drop.verdict else {
            if browser(drop.bundle) { return false }
            if let dock = drop.dock, !dockOK(dock) { return false }
            return drop.handler == .notWeb
        }
        if verdict.signal == .privateWindow || verdict.unknownBrowser || !verdict.complete { return false }
        if browser(drop.bundle) { return verdict.confirmed }
        return PrivateWindow.mayRead(verdict, bundle: drop.bundle, install: drop.install)
    }

    /// At press and at release: the end found now is in the same process and window as the one judged at planning,
    /// and that judgement is reused, never taken again. No judgement at all refuses.
    static func dropWindowStill(_ judged: DropWindow?, pid: Int32, window: UInt32, sourcePID: Int32,
                                sourceWindow: UInt32) -> Bool {
        guard let judged, judged.pid == pid, judged.window == window else { return false }
        return dropWindowOK(judged, sourcePID: sourcePID, sourceWindow: sourceWindow)
    }

    private static func protected(_ bundle: String, pid: Int32, scene: Scene) -> Bool {
        if pid == scene.ownPID { return true }
        return AgentWide.refusedApp(bundle)
    }

    private static func clean(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        return AgentPlan.clean(name, limit: 60) == name
    }

    /// The checks one end must pass, whichever end it is. Nil when it may be used.
    private static func endProblem(_ end: End, roles: Set<ScreenSnapshot.Role>, kind: String, scene: Scene,
                                   vision: Bool) -> String? {
        let seen = end.source == .vision && vision
        guard end.source == .ax || seen else { return nativeOnly }
        guard roles.contains(end.role) else { return kind }
        if protected(end.bundle, pid: end.pid, scene: scene) { return protectedApp }
        guard end.enabled, end.hit, !end.secure, !end.sheet else { return unsafeEnd }
        guard end.labelRisk != .blocked else { return unsafeEnd }
        guard clean(end.name) else { return needNames }
        let risky = end.names.contains(where: AgentWide.sensitive)
        if risky || AgentWide.sensitive(end.name) { return unsafeEnd }
        return nil
    }

    /// The point an offset drag lands on, or nil when it is out of bounds.
    static func landing(_ source: CGRect, dx: Int, dy: Int, window: CGRect) -> CGPoint? {
        guard abs(dx) <= maxOffset, abs(dy) <= maxOffset else { return nil }
        let length: CGFloat = hypot(CGFloat(dx), CGFloat(dy))
        guard length >= minDistance else { return nil }
        let point = CGPoint(x: source.midX + CGFloat(dx), y: source.midY + CGFloat(dy))
        guard window.insetBy(dx: 2, dy: 2).contains(point) else { return nil }
        return point
    }

    /// The reason a drag may not run, or nil.
    static func problem(_ source: End, _ drop: Drop, scene: Scene) -> String? {
        if scene.web { return nativeOnly }
        if scene.secureInput { return secureInput }
        if protected(source.bundle, pid: source.pid, scene: scene) { return protectedApp }
        guard scene.frontPID == source.pid, scene.frontBundle == source.bundle else { return notFront }
        guard privacyOK(scene.privacy, bundle: source.bundle) else { return privateWindow }
        if let why = endProblem(source, roles: sourceRoles, kind: sourceKind, scene: scene, vision: false) { return why }
        switch drop {
        case .onto(let end):
            if let why = endProblem(end, roles: dropRoles, kind: dropKind, scene: scene, vision: true) { return why }
            let sameFrame = end.frame == source.frame && end.window == source.window && end.pid == source.pid
            if sameFrame { return sameEnd }
            let gap: CGFloat = hypot(end.frame.midX - source.frame.midX, end.frame.midY - source.frame.midY)
            if gap < minDistance { return sameEnd }
        case .offset(let dx, let dy, let under):
            guard landing(source.frame, dx: dx, dy: dy, window: scene.windowBounds) != nil else { return distance }
            guard let under else { return needUnder }
            if let why = endProblem(under, roles: dropRoles, kind: dropKind, scene: scene, vision: false) { return why }
            // A short offset that lands inside the very control it picked up drops it onto itself.
            let itself: Bool = under.frame == source.frame && under.window == source.window && under.pid == source.pid
            if itself { return sameEnd }
        }
        return nil
    }

    // MARK: Risk

    /// Words on a drop target that make the drop consequential: it may send, share, upload or delete.
    private static let dropWords: Set<String> = ["bin", "trash", "rubbish", "delete", "remove", "send", "share", "upload",
                                                 "airdrop", "mail", "message", "messages", "print", "publish", "post",
                                                 "export", "attach", "eject", "erase", "burn", "outbox", "junk", "spam",
                                                 "archive", "forward", "reply", "airplay", "cloud", "icloud", "sync", "backup"]

    static func riskyDropName(_ name: String) -> Bool {
        if AgentWide.consequentialWording(name) { return true }
        let words: [String] = PackText.normalised(name).split(separator: " ").map(String.init)
        for word in words {
            if dropWords.contains(word) { return true }
            let last: Character? = word.last
            let plural: Bool = last == "s" || last == "d"
            if plural, dropWords.contains(String(word.dropLast())) { return true }
        }
        return false
    }

    private static func endRisky(_ end: End) -> Bool {
        if end.source == .vision || end.trash || !end.seen { return true }
        if end.labelRisk >= .consequential { return true }
        if AgentWide.consequentialBundles.contains(end.bundle.lowercased()) { return true }
        return riskyDropName(end.name)
    }

    /// True when the drop could send, share, upload, delete, leave the window or app, or was picked blind. It no
    /// longer chooses between a card and none (every drag is a card); it only keeps the target at release from
    /// becoming riskier than the one the card named.
    static func risky(_ source: End, _ drop: Drop) -> Bool {
        if endRisky(source) { return true }
        guard let end = drop.end else { return true }
        if endRisky(end) { return true }
        if !holderRoles.contains(end.role) { return true }
        if end.pid != source.pid || end.bundle != source.bundle { return true }
        return end.window != source.window
    }

    /// Card only: refused with a reason, or a card. Never run without one.
    static func rule(_ ends: Ends) -> AgentPointer.Rule {
        if let why = problem(ends.source, ends.drop, scene: ends.scene) { return .refuse(why) }
        return .review(consequential: true)
    }

    // MARK: Snapshot stand-in

    /// The ends from the snapshot alone, for tools and tests that have no live tree. The live reading replaces this
    /// in the app. Rows carry no name in a snapshot, so a row end here takes the fixed name `unnamedRow`: the app
    /// reads the live name instead and refuses when it cannot, and either way the answer is a card, never a run.
    static let unnamedRow = "the row"
    static func standIn(_ step: AgentStep, in s: ScreenSnapshot) -> Ends? {
        guard step.op == .drag, let index = step.target, let item = s.element(s.id(index)) else { return nil }
        let scene = Scene(frontPID: s.pid, frontBundle: s.bundle, privacy: .unknown, windowBounds: s.window.bounds,
                          web: s.host != nil)
        let source = end(item, in: s)
        if let other = step.destination, let target = s.element(s.id(other)) {
            return Ends(source: source, drop: .onto(end(target, in: s)), scene: scene)
        }
        guard case .number(let dx)? = step.arguments.dropFirst(2).first,
              case .number(let dy)? = step.arguments.dropFirst(3).first else { return nil }
        var under: End?
        if let point = landing(item.frame, dx: dx, dy: dy, window: s.window.bounds) {
            // The source itself counts: a short offset that stays inside it is a drop onto itself.
            let hits = s.elements.filter { $0.source != .menu && $0.frame.contains(point) }
            let smallest = hits.min { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }
            under = smallest.map { end($0, in: s) }
        }
        return Ends(source: source, drop: .offset(dx: dx, dy: dy, under: under), scene: scene)
    }

    static func end(_ item: ScreenSnapshot.Element, in s: ScreenSnapshot) -> End {
        let blind: Bool = item.label.isEmpty && item.role == .row
        let name: String = blind ? unnamedRow : item.label
        var end = End(role: item.role, source: item.source, name: name, names: [name], frame: item.frame, pid: s.pid,
                      bundle: s.bundle, window: s.window.id, enabled: item.enabled, labelRisk: item.labelRisk)
        end.seen = !item.label.isEmpty
        return end
    }

    // MARK: Rechecks

    /// The same end read twice: same place, same name and role, same window and app, still hit, still usable.
    static func stillSame(_ before: End, _ now: End?) -> Bool {
        guard let now else { return false }
        guard now.frame == before.frame, now.name == before.name, now.role == before.role, now.source == before.source else { return false }
        guard now.pid == before.pid, now.bundle == before.bundle, now.window == before.window else { return false }
        return now.hit && now.enabled && !now.secure && !now.sheet && now.trash == before.trash
    }

    /// Just before the button goes down: both ends and the scene, and the risk no higher than what was approved.
    static func beforePress(_ planned: Ends, source: End?, drop: End?, scene: Scene) -> Bool {
        guard let source, stillSame(planned.source, source), let wanted = planned.drop.end, stillSame(wanted, drop) else { return false }
        return dropAllowed(planned, now: drop, scene: scene)
    }

    /// Just before the button comes up: the drop target and the scene. The source may be moving with the drag, so it
    /// is not read again here. Anything changed means let go where the drag started.
    static func beforeRelease(_ planned: Ends, drop: End?, scene: Scene) -> Bool {
        guard let wanted = planned.drop.end, stillSame(wanted, drop) else { return false }
        return dropAllowed(planned, now: drop, scene: scene)
    }

    private static func dropAllowed(_ planned: Ends, now: End?, scene: Scene) -> Bool {
        guard let now else { return false }
        if scene.secureInput { return false }
        guard scene.frontPID == planned.source.pid, scene.frontBundle == planned.source.bundle else { return false }
        guard privacyOK(scene.privacy, bundle: planned.source.bundle) else { return false }
        if protected(now.bundle, pid: now.pid, scene: scene) { return false }
        let nowDrop: Drop
        if case .offset(let dx, let dy, _) = planned.drop { nowDrop = .offset(dx: dx, dy: dy, under: now) } else { nowDrop = .onto(now) }
        return !risky(planned.source, nowDrop) || risky(planned.source, planned.drop)
    }

    /// The window the button would come up over, judged at release from the window list, front to back, at the
    /// target point. Only the source app's windows at the dragging layer or above are skipped (the drag image); a
    /// palette or panel of the source app at a lower layer is not. The first one left must be the window the drop end
    /// was read in. Anything else, and the drag is cancelled.
    struct ListedWindow: Equatable, Sendable {
        var id: UInt32
        var pid: Int32
        var layer: Int
        var bounds: CGRect
    }

    /// The window server's dragging level (kCGDraggingWindowLevel), where a drag image sits.
    static let draggingLayer = 500

    /// The live names of a drop end found by its path, read at planning and again at release by the same function.
    /// They must match, and two lists with no name in them match only when the node and its exact frame are the same
    /// (the card then says "the row").
    static func sameDropNames(planned: [String], now: [String], sameNode: Bool, sameFrame: Bool) -> Bool {
        guard planned == now else { return false }
        let named: Bool = now.contains { !$0.isEmpty }
        return named || (sameNode && sameFrame)
    }

    /// Proxa's own Escape, marked so Proxa's Stop key monitor never takes it for the person's. One value per run.
    static let escapeMarker: Int64 = Int64.random(in: 1...Int64.max)

    /// True when an Escape key event is the person's, so it must Stop. Proxa's own marked Escape is not.
    static func personsEscape(mark: Int64?) -> Bool {
        mark != escapeMarker
    }

    static func releaseWindowOK(_ windows: [ListedWindow], at point: CGPoint, planned: UInt32, sourcePID: Int32) -> Bool {
        for window in windows where window.bounds.contains(point) {
            if window.pid == sourcePID && window.layer >= draggingLayer { continue }
            return window.id == planned
        }
        return false
    }

    /// Roles a hit test may land on inside a row or a list without being a control of its own. Pressing on anything
    /// else inside a row (a checkbox, a button, a pop-up) would press it when the drag is let go where it started.
    static let insideRoles: Set<String> = ["AXCell", "AXStaticText", "AXImage", "AXGroup", "AXLayoutItem"]

    /// What the hit test found at the start point, walked up to the source. `chain` is the roles passed on the way,
    /// nearest first, or nil when the walk never reached the source. Only the source itself or plain content inside
    /// it may be pressed.
    static func pickUpOK(_ chain: [String]?) -> Bool {
        guard let chain, chain.count <= 8 else { return false }
        return chain.allSatisfy { insideRoles.contains($0) }
    }

    // MARK: Cards and lines

    /// The card names both ends from the live reading.
    static func detail(app: String, _ ends: Ends) -> String? {
        switch ends.drop {
        case .onto(let end):
            return AgentPointer.dragDetail(app: app, source: ends.source.name, destination: end.name, dx: 0, dy: 0)
        case .offset(let dx, let dy, let under):
            guard let base = AgentPointer.dragDetail(app: app, source: ends.source.name, destination: nil, dx: dx, dy: dy),
                  let under, let shown = AgentPlan.clean(under.name, limit: 60), shown == under.name else { return nil }
            let text = base + " It lands on “" + shown + "”."
            return text.count <= 600 ? text : nil
        }
    }

    static func done(_ ends: Ends) -> String {
        let from = AgentPlan.clean(ends.source.name, limit: 60) ?? "it"
        switch ends.drop {
        case .onto(let end):
            let to = AgentPlan.clean(end.name, limit: 60) ?? "the target"
            return "Dragged “" + from + "” onto “" + to + "”."
        case .offset(let dx, let dy, _):
            return "Dragged “" + from + "” " + AgentPointer.offsetWords(dx: dx, dy: dy) + "."
        }
    }

    // MARK: The drag itself

    /// Posts drag events. The native one uses CGEvent. A test records them.
    protocol Poster: AnyObject {
        func move(to point: CGPoint)
        func down(at point: CGPoint)
        func dragged(to point: CGPoint)
        func up(at point: CGPoint)
        /// Escape down and up, marked as Proxa's own, sent while the button is still held: the app's drag session
        /// is cancelled, so the release that follows drops nothing.
        func escape()
    }

    /// Holds the button for one drag and lets go exactly once. Stop calls `abandon`, which, once the pointer has
    /// moved, tries to cancel the drag session with Escape while the button is still down, then lets go at the origin,
    /// at once, whatever the drag was doing. The origin may show something else by then (a list scrolled, a folder
    /// sprang open), which is why Escape comes first. Not every app honours Escape mid drag, so the result is checked.
    @MainActor final class Grip {
        private let poster: Poster
        let origin: CGPoint
        private(set) var held = false
        private(set) var pressed = false
        private(set) var releases: [CGPoint] = []

        init(poster: Poster, origin: CGPoint) {
            self.poster = poster
            self.origin = origin
        }

        /// One press per grip. A second call does nothing.
        func press() {
            guard !pressed else { return }
            pressed = true
            poster.move(to: origin)
            poster.down(at: origin)
            held = true
        }

        /// Set once a dragged event went at least `startDistance` points from the start: only then can an app have
        /// begun a drag session, and only then does a cancel send Escape.
        private(set) var moved = false

        func drag(to point: CGPoint) {
            guard held else { return }
            poster.dragged(to: point)
            let dx: CGFloat = point.x - origin.x
            let dy: CGFloat = point.y - origin.y
            if (dx * dx + dy * dy).squareRoot() >= Grip.startDistance { moved = true }
        }

        nonisolated static let startDistance: CGFloat = 4

        /// The person's own mouse moved or dragged while the button was held: the pointer is no longer where Proxa
        /// put it, so a drag session may have begun and a cancel must send Escape.
        func markMoved() {
            guard held else { return }
            moved = true
        }

        @discardableResult
        func letGo(at point: CGPoint) -> Bool {
            guard held else { return false }
            held = false
            poster.up(at: point)
            releases.append(point)
            return true
        }

        private(set) var cancelled = false

        /// Back to where it started, then up there. Escape first only when the pointer has moved far enough for a
        /// drag session to have begun: before that a stray Escape would reach the app as a real key press (leaving
        /// full screen, closing Quick Look, ending an edit), and letting go at the start presses only the row's plain
        /// content, which the pick up check proved. Safe to call any number of times.
        func abandon() {
            guard held else { return }
            cancelled = true
            if moved {
                poster.escape()
                poster.dragged(to: origin)
            }
            letGo(at: origin)
        }
    }

    enum Outcome: Equatable, Sendable {
        /// Let go over the target.
        case dropped
        /// Something changed or a check failed: Escape tried if the drag had begun, and let go at the origin.
        case returned(String)
        /// Stop: Escape tried if the drag had begun, and already let go at the origin.
        case stopped
        /// Nothing was posted.
        case refused
    }

    /// The whole drag. `beforePress` and `beforeRelease` are the native rechecks. Every path that pressed the button
    /// lets it go exactly once: over the target only after `beforeRelease`, otherwise at the origin.
    /// The release check must answer within `releaseBudget`, or the drag is cancelled: Stop must never wait long while
    /// the button is held. `clock` is the test seam.
    static let releaseBudget: Duration = .milliseconds(150)

    @MainActor static func run(_ grip: Grip, to target: CGPoint, steps: Int = 8, live: () -> Bool,
                               beforePress: () -> Bool, beforeRelease: () -> Bool,
                               sleep: (Duration) async -> Bool,
                               clock: () -> ContinuousClock.Instant = { ContinuousClock.now }) async -> Outcome {
        // Too short to be a drag at all: the same control, refused before anything is pressed.
        let total: CGFloat = hypot(target.x - grip.origin.x, target.y - grip.origin.y)
        guard total >= Grip.startDistance else { return .refused }
        guard live(), beforePress() else { return .refused }
        grip.press()
        let count = max(steps, 1)
        for index in 1...count {
            let wait: Duration = index == 1 ? .milliseconds(90) : .milliseconds(16)
            let slept = await sleep(wait)
            if !grip.held { return .stopped }
            guard slept, live() else { grip.abandon(); return .returned(changed) }
            grip.drag(to: stepPoint(index, of: count, from: grip.origin, to: target))
        }
        let rested = await sleep(.milliseconds(180))
        if !grip.held { return .stopped }
        guard rested, live() else { grip.abandon(); return .returned(changed) }
        let asked: ContinuousClock.Instant = clock()
        let ready: Bool = beforeRelease()
        let took: Duration = clock() - asked
        if !grip.held { return .stopped }
        guard ready, took <= releaseBudget, live() else { grip.abandon(); return .returned(changed) }
        return grip.letGo(at: target) ? .dropped : .stopped
    }

    /// Where the drag is after `index` of `count` steps. Even shares of the way, except that the first step is
    /// always at least `Grip.startDistance` out, so any movement at all sets `Grip.moved` and a cancel sends Escape.
    static func stepPoint(_ index: Int, of count: Int, from origin: CGPoint, to target: CGPoint) -> CGPoint {
        let dx: CGFloat = target.x - origin.x
        let dy: CGFloat = target.y - origin.y
        let total: CGFloat = hypot(dx, dy)
        guard total > 0 else { return origin }
        let even: CGFloat = total * CGFloat(index) / CGFloat(max(count, 1))
        let along: CGFloat = min(total, max(even, Grip.startDistance))
        let share: CGFloat = along / total
        return CGPoint(x: origin.x + dx * share, y: origin.y + dy * share)
    }

    /// The outcome line after Stop is shown only while nothing newer has started: the same run still the latest
    /// (`gateStill`) and no other cue shown since (`cuesBefore`, `cuesNow`).
    static func mayReportAfterStop(gateStill: Bool, cuesBefore: Int, cuesNow: Int) -> Bool {
        gateStill && cuesBefore == cuesNow
    }

    // MARK: After the drop

    enum Verdict: Equatable, Sendable { case changed, unchanged, unknown }

    /// What is said after a cancelled drag, from a snapshot read after it. Never "nothing moved" unless seen.
    static func stoppedLine(_ verdict: Verdict) -> String {
        switch verdict {
        case .unchanged: return stoppedQuiet
        case .changed: return stoppedMoved
        case .unknown: return stoppedUnknown
        }
    }

    static func cancelledLine(_ verdict: Verdict) -> String {
        switch verdict {
        case .unchanged: return cancelledQuiet
        case .changed: return cancelledMoved
        case .unknown: return cancelledUnknown
        }
    }

    /// The snapshot before and after. A partial view, another window or no second reading cannot be compared.
    static func verify(before: ScreenSnapshot, after: ScreenSnapshot?) -> Verdict {
        guard let after, let diff = after.difference(from: before) else { return .unknown }
        let quiet = diff.added.isEmpty && diff.removed.isEmpty && diff.changed.isEmpty
        return quiet ? .unchanged : .changed
    }

    // MARK: The one drag in hand

    /// The drag holding the button, if any, for Stop. The app's pointer code keeps one; Stop calls `cancel`, which
    /// cancels and lets go of whatever is held. The Stop matrix drives this same object.
    @MainActor final class Hand {
        private(set) var grip: Grip?

        /// False when a drag already holds the button: never two at once.
        func take(_ grip: Grip) -> Bool {
            guard self.grip == nil else { return false }
            self.grip = grip
            return true
        }

        func done(_ grip: Grip) {
            grip.abandon()
            if self.grip === grip { self.grip = nil }
        }

        func cancel() {
            let held = grip
            grip = nil
            held?.abandon()
        }
    }
}
