import AppKit
import Carbon

/// Native glue for the pointer and object steps (double press, secondary press, hover, drag, select, nudge,
/// move). Every decision is in core/AgentPointer.swift. Nothing here reads or sends screen text anywhere, logs
/// it, or runs for a planner step unless `proxa.agent.act.wide` is on. Two spoken phrases (double click and
/// right click by name) reach it with every switch off, and take a card or a closing menu as the rules say.
///
/// Untested against a live Accessibility tree. See docs/ManualTests.md.
@MainActor final class AgentPointerMac {
    /// The name the person said, for a fixed spoken double click or right click. It must match the control's
    /// own live name exactly (PointerVoice.matches).
    @TaskLocal static var spokenName:String?

    static func handles(_ op:AgentStep.Op) -> Bool {
        [.doublePress,.secondaryPress,.hover,.drag,.selectObject,.nudge,.moveObject,.resizeObject].contains(op)
    }

    // MARK: Resolving

    struct Resolved {
        let node:AXUIElement
        let live:AgentPointer.Live
        let name:String
    }

    /// Like the executor's press resolver, but a hit inside the control counts (a row's cell is not the row),
    /// and a row or link is named from its own live text, which a snapshot never holds.
    static func resolve(_ item:ScreenSnapshot.Element,screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset,
                        binding:ScreenBinding,planning:Bool = false) -> Resolved? {
        guard item.source == .ax, item.enabled, onset.focus.area == nil, screen.host == nil else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(60)),timeout:0.005)
        var node = onset.focus.window
        do {
            for slot in item.path {
                guard let next = try tree.page(node,offset:slot,count:1).first,
                      try tree.owned(next), try tree.parent(next) == node,
                      try !tree.flag(next,"AXHidden"), try !tree.flag(next,"AXBusy") else { return nil }
                node = next
            }
            let p = CGPoint(x:item.frame.midX,y:item.frame.midY)
            guard try tree.frame(node) == item.frame, try tree.flag(node,"AXEnabled"),
                  binding.window.bounds.contains(p),
                  (planning ? PointerOcclusion.planning() : PointerOcclusion.current()).target(p,pid:origin.pid)?.id == binding.window.id,
                  let hit = ControlLookup.hit(p,app:AXUIElementCreateApplication(origin.pid),window:onset.focus.window)
            else { return nil }
            var ancestor = hit
            var inside = false
            for _ in 0..<6 {
                if CFEqual(ancestor,node) { inside = true; break }
                guard let parent = try tree.parent(ancestor) else { break }
                ancestor = parent
            }
            guard inside, ControlLookup.nativeContainer(node,window:onset.focus.window) else { return nil }
            return read(node,item:item,origin:origin,window:onset.focus.window)
        } catch { return nil }
    }

    private static func firstText(_ node:AXUIElement) -> String {
        for key in ["AXTitle","AXDescription"] { if let t = AgentWideMac.text(node,key), !t.isEmpty { return t } }
        return ""
    }

    private static func read(_ node:AXUIElement,item:ScreenSnapshot.Element,origin:AppIdentity,window:AXUIElement) -> Resolved? {
        guard let axRole = AgentWideMac.text(node,"AXRole"), let subrole = AgentWideMac.text(node,"AXSubrole"),
              let names = AgentWideMac.names(node) else { return nil }
        var live = AgentPointer.Live()
        live.axRole = axRole
        live.subrole = subrole
        var raw = item.label
        switch item.role {
        case .row: raw = AgentWideMac.rowName(node)
        case .link, .slider: raw = item.label.isEmpty ? firstText(node) : item.label
        default:
            // A labelled control must still carry the label the snapshot read.
            guard names.contains(item.label) else { return nil }
        }
        let name = ScreenSnapshot.mask(raw)
        live.name = name
        live.names = names + [raw]
        var actions:CFArray?
        if AXUIElementCopyActionNames(node,&actions) == .success {
            live.showsMenu = (actions as? [String])?.contains("AXShowMenu") == true
        } else { live.showsMenu = false }
        live.secure = subrole.contains("Secure")
        live.sheet = AgentWideMac.sheet(window) != false
        live.ownApp = origin.pid == getpid()
        live.selected = AgentWideMac.flag(node,"AXSelected")
        return Resolved(node:node,live:live,name:name)
    }

    /// The live name of a row or link, read through the same path walk the resolver uses, at most 60 reads.
    /// Names with digits, addresses or slashes come back empty (the same masking as every other label).
    static func liveNames(in screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset) -> (ScreenSnapshot.Element) -> String? {
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(400)),timeout:0.005)
        var reads = 0
        return { item in
            guard screen.host == nil else { return nil }
            reads += 1
            guard reads <= 60, let node = try? walk(item,tree:tree,onset:onset) else { return nil }
            return AgentWideMac.rowName(node)
        }
    }

    private static func walk(_ item:ScreenSnapshot.Element,tree:BrowserManual.LiveTree,onset:GuideOnset) throws -> AXUIElement? {
        var node = onset.focus.window
        for slot in item.path {
            guard let next = try tree.page(node,offset:slot,count:1).first, try tree.parent(next) == node else { return nil }
            node = next
        }
        return try tree.frame(node) == item.frame ? node : nil
    }

    // MARK: Proofs

    final class Proof {
        let op:AgentStep.Op
        let node:AXUIElement
        let item:ScreenSnapshot.Element
        let name:String
        let rule:AgentPointer.Rule
        let detail:String?
        let destination:(node:AXUIElement,item:ScreenSnapshot.Element)?
        let offset:(dx:Int,dy:Int)?
        let hold:AgentPointer.Hold?
        let presses:AgentPointer.Presses?
        let wanted:String?
        /// The inspector size field and the change for a resize, decided from the pack before dispatch.
        var resize:AgentPointer.ResizePlan?
        /// A general drag (core/AgentDrag.swift), both ends read live before the rules ran.
        var drag:DragPlan?
        fileprivate var consumed = false
        init(op:AgentStep.Op,node:AXUIElement,item:ScreenSnapshot.Element,name:String,rule:AgentPointer.Rule,detail:String?,
             destination:(node:AXUIElement,item:ScreenSnapshot.Element)? = nil,offset:(dx:Int,dy:Int)? = nil,
             hold:AgentPointer.Hold? = nil,presses:AgentPointer.Presses? = nil,wanted:String? = nil) {
            self.op = op
            self.node = node
            self.item = item
            self.name = name
            self.rule = rule
            self.detail = detail
            self.destination = destination
            self.offset = offset
            self.hold = hold
            self.presses = presses
            self.wanted = wanted
        }
    }

    enum Prepared {
        case refuse(String)
        case ready(Proof)
    }

    /// The rule for this step, decided from what native read live, never from the model.
    func prepare(_ step:AgentStep,screen:ScreenSnapshot,item:ScreenSnapshot.Element,origin:AppIdentity,onset:GuideOnset,
                 binding:ScreenBinding,pack:AppPack?,hold:AgentPointer.Hold?) -> Prepared {
        // Planning, before the card: the rechecks (`same`, the drag's own) read the window list fresh.
        guard let found = Self.resolve(item,screen:screen,origin:origin,onset:onset,binding:binding,planning:true) else {
            return .refuse(AgentPointer.unsafeHere)
        }
        let app = origin.name ?? screen.app
        if let spoken = Self.spokenName, !PointerVoice.matches(spoken,found.name) { return .refuse(PointerVoice.notFound(spoken)) }
        // One decision for every pointer step, shared with the injection check: AgentPointer.rule.
        var menuItems:[AgentReach.PopupItem]?
        if step.op == .choose {
            // Only the menu Proxa opened, exactly as it was listed. A different menu is refused before the rules run.
            guard hold != nil, let menu = Self.menu(found.node), let opened = holdMenu, CFEqual(menu,opened),
                  CFEqual(found.node,holdNode ?? found.node), let list = AgentWideMac.listed(menu) else {
                return .refuse(AgentPointer.menuChanged)
            }
            guard item.role != .row || Self.onlySelected(found.node) else { return .refuse(AgentPointer.menuChanged) }
            menuItems = list.items
        }
        var gates = AgentPointer.Gates(wide:AgentWideMac.enabled,loop:AgentLoop.enabled,
                                       spoken:Self.spokenName != nil || hold?.spoken == true,
                                       objects:ExperimentalFlags.effective("proxa.canvas.objects"))
        gates.drag = ExperimentalFlags.effective(AgentDrag.key)
        // A drag of anything but a slider along its own track, with the drag switch on: both ends are read live
        // here, and the rules decide from that reading, never from the step's own words.
        var dragPlan:DragPlan?
        let slider = item.role == .slider && step.destination == nil
        if step.op == .drag, gates.drag, !slider, gates.wide, gates.loop {
            switch Self.planDrag(step,screen:screen,item:item,found:found,origin:origin,onset:onset,binding:binding) {
            case .refuse(let why): return .refuse(why)
            case .plan(let plan): dragPlan = plan
            }
        }
        let rule = AgentPointer.rule(step,in:screen,gates:gates,pack:pack,hold:hold,live:found.live,menu:menuItems,ends:dragPlan?.ends)
        if case .refuse(let why) = rule { return .refuse(why) }
        var detail:String?
        var presses:AgentPointer.Presses?
        var offset:(dx:Int,dy:Int)?
        var wanted:String?
        var resizing:AgentPointer.ResizePlan?
        switch step.op {
        case .doublePress: detail = AgentPointer.doubleDetail(app:app,role:item.role,name:found.name)
        case .secondaryPress: detail = AgentPointer.rightDetail(app:app,role:item.role,name:found.name)
        case .hover: break
        case .selectObject: detail = AgentPointer.selectDetail(app:app)
        case .nudge,.moveObject:
            var direction = "", amount = 0
            if case .word(let word)? = step.arguments.dropFirst().first { direction = word }
            if case .number(let n)? = step.arguments.dropFirst(2).first { amount = n }
            detail = AgentPointer.moveDetail(app:app,name:found.name,direction:direction,points:amount)
            presses = AgentPointer.arrows(step.op,direction:direction,amount:amount)
        case .resizeObject:
            var direction = "", amount = 0
            if case .word(let word)? = step.arguments.dropFirst().first { direction = word }
            if case .number(let n)? = step.arguments.dropFirst(2).first { amount = n }
            guard let plan = AgentPointer.resizePlan(pack,direction:direction,amount:amount) else { return .refuse(AgentPointer.resizeOff) }
            guard let line = AgentPointer.resizeDetail(app:app,name:found.name,plan:plan) else { return .refuse(AgentPointer.needName) }
            detail = line
            resizing = plan
        case .drag where dragPlan != nil:
            // Card only: a general drag never runs without one, and the card names both live ends.
            guard case .review = rule else { return .refuse(AgentDrag.needNames) }
            detail = dragPlan.flatMap { AgentDrag.detail(app:app,$0.ends) }
        case .drag:
            // With the drag switch off, only a slider along its own track reaches here: it moves through its value.
            // With it on, a slider whose offset is missing or malformed gets the drag line, not "I never drag anything else".
            guard step.destination == nil, case .number(let dx)? = step.arguments.dropFirst(2).first,
                  case .number(let dy)? = step.arguments.dropFirst(3).first else {
                return .refuse(AgentDrag.malformed(dragOn:gates.drag))
            }
            offset = (dx,dy)
        case .choose:
            guard let title = step.text, case .review(let consequential) = rule else { return .refuse(AgentPointer.notInMenu) }
            detail = AgentPointer.contextDetail(app:app,owner:found.name,item:title,consequential:consequential)
            wanted = title
        default: return .refuse(AgentPointer.notThatKind)
        }
        if case .review = rule, detail == nil { return .refuse(AgentPointer.needName) }
        let proof = Proof(op:step.op,node:found.node,item:item,name:found.name,rule:rule,detail:detail,offset:offset,
                          hold:step.op == .choose ? hold : nil,presses:presses,wanted:wanted)
        proof.resize = resizing
        proof.drag = dragPlan
        return .ready(proof)
    }

    /// Whether the proof's controls still resolve to the same nodes. Run again just before dispatch.
    static func same(_ proof:Proof,screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset,binding:ScreenBinding) -> Bool {
        guard let again = resolve(proof.item,screen:screen,origin:origin,onset:onset,binding:binding),
              CFEqual(again.node,proof.node), again.name == proof.name else { return false }
        if let drop = proof.destination {
            guard let other = resolve(drop.item,screen:screen,origin:origin,onset:onset,binding:binding),
                  CFEqual(other.node,drop.node) else { return false }
        }
        return true
    }

    // MARK: Context menu hold

    private var ledger = AgentPointer.MenuLedger()
    private var holdNode:AXUIElement?
    private var holdMenu:AXUIElement?
    private var timer:Task<Void,Never>?
    private var closing:Task<Void,Never>?

    var holding:AgentPointer.Hold? { ledger.hold }

    /// What an incoming step does to an open menu: use it, or close it first (and check it is gone) before the
    /// step is read. Always called before the step is looked at.
    func admit(_ step:AgentStep,screen:ScreenSnapshot) async -> AgentPointer.Hold? {
        switch ledger.admit(step,in:screen,now:.now) {
        case .none: return nil
        case .choose(let hold): return hold
        case .close:
            _ = await closeConfirmed()
            return nil
        }
    }

    /// Closes any context menu Proxa opened. Safe to call at any time and more than once. It cannot wait, so it
    /// cancels, sends Escape once if the menu is still there, and leaves a bounded check running behind it.
    func closeHold(_ why:AgentPointer.MenuLedger.Why) {
        guard ledger.release(why) != nil else { return }
        closeNative()
    }

    /// True when no menu is open for the held control or the held app.
    private func gone() -> Bool {
        guard let node = holdNode else { return true }
        return !Self.anyMenu(node,pid:holdPid)
    }
    private var holdPid:pid_t = 0

    private func closeNative() {
        timer?.cancel()
        timer = nil
        let node = holdNode, pid = holdPid
        if let node {
            AgentPointer.closeMenuNow(isOpen:{ Self.anyMenu(node,pid:pid) },
                                      cancel:{ Self.cancelMenus(node,pid:pid) },escape:{ Self.escape(pid) })
        }
        holdMenu = nil
        guard let node, Self.anyMenu(node,pid:pid) else { holdNode = nil; return }
        // Still open: keep checking, bounded, behind this call. Never reported as closed until it is.
        closing?.cancel()
        closing = Task { @MainActor [weak self] in
            _ = await AgentPointer.closeMenu(isOpen:{ Self.anyMenu(node,pid:pid) },cancel:{ Self.cancelMenus(node,pid:pid) },
                                             escape:{ Self.escape(pid) },sleep:{ _ in
                do { try await Task.sleep(for:.milliseconds(60)); return true } catch { return false }
            })
            self?.holdNode = nil
        }
    }

    /// Closes the held menu and waits, bounded, until none remains. False when one is still open.
    private func closeConfirmed() async -> Bool {
        timer?.cancel()
        timer = nil
        guard let node = holdNode else { return true }
        let pid = holdPid
        let result = await AgentPointer.closeMenu(isOpen:{ Self.anyMenu(node,pid:pid) },cancel:{ Self.cancelMenus(node,pid:pid) },
                                                  escape:{ Self.escape(pid) },sleep:AgentWideMac.sleep)
        holdMenu = nil
        if result == .closed { holdNode = nil }
        return result == .closed
    }

    /// Before a card: close the menu and check it is gone, keeping the hold so an approval can reopen it.
    func suspend(origin:AppIdentity) async -> Bool {
        guard ledger.hold != nil else { return true }
        return await closeConfirmed()
    }

    private func keep(_ hold:AgentPointer.Hold,node:AXUIElement,menu:AXUIElement,pid:pid_t) {
        if ledger.open(hold) != nil { closeNative() }
        holdNode = node
        holdMenu = menu
        holdPid = pid
        timer?.cancel()
        timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:AgentPointer.Hold.lifetime) } catch { return }
            self?.closeHold(.expired)
        }
    }

    /// The menu this very control opened: its own AXMenu child. Never another menu of the application.
    static func menu(_ node:AXUIElement) -> AXUIElement? { AgentWideMac.openMenu(node) }

    /// Any menu open for the control or at the top of the application.
    static func anyMenu(_ node:AXUIElement,pid:pid_t) -> Bool {
        if AgentWideMac.openMenu(node) != nil { return true }
        guard pid > 0, let kids = AgentWideMac.elements(AXUIElementCreateApplication(pid),"AXChildren") else { return false }
        return kids.contains { AgentWideMac.text($0,"AXRole") == "AXMenu" }
    }

    private static func cancelMenus(_ node:AXUIElement,pid:pid_t) {
        if let own = AgentWideMac.openMenu(node) { AXUIElementPerformAction(own,kAXCancelAction as CFString) }
        guard pid > 0, let kids = AgentWideMac.elements(AXUIElementCreateApplication(pid),"AXChildren") else { return }
        for kid in kids where AgentWideMac.text(kid,"AXRole") == "AXMenu" { AXUIElementPerformAction(kid,kAXCancelAction as CFString) }
    }

    private static func escape(_ pid:pid_t) {
        guard pid > 0, let down = CGEvent(keyboardEventSource:nil,virtualKey:53,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:53,keyDown:false) else { return }
        down.postToPidTracked(pid)
        up.postToPidTracked(pid)
    }

    /// The row is the only selected row among its siblings.
    static func onlySelected(_ row:AXUIElement) -> Bool {
        guard AgentWideMac.flag(row,"AXSelected") == true else { return false }
        var parent:CFTypeRef?
        guard AXUIElementCopyAttributeValue(row,"AXParent" as CFString,&parent) == .success, let parent,
              CFGetTypeID(parent) == AXUIElementGetTypeID(),
              let siblings = AgentWideMac.elements(parent as! AXUIElement,"AXChildren") else { return false }
        let selected = siblings.filter { AgentWideMac.flag($0,"AXSelected") == true }
        return selected.count == 1 && CFEqual(selected[0],row)
    }

    // MARK: Events

    /// Posts real mouse events, each marked as Proxa's own. A down always has its up built first, so a button
    /// can never be left held because an event could not be made.
    private final class Mouse:AgentPointer.Poster {
        let marker:Int64
        private var pending:CGEvent?
        init(marker:Int64) { self.marker = marker }
        private func make(_ type:CGEventType,_ point:CGPoint,_ clicks:Int) -> CGEvent? {
            guard let event = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left) else { return nil }
            event.setIntegerValueField(.eventSourceUserData,value:marker)
            event.setIntegerValueField(.mouseEventClickState,value:Int64(clicks))
            event.flags = []
            return event
        }
        func move(to point:CGPoint) { make(.mouseMoved,point,1)?.postTracked(tap:.cghidEventTap) }
        func down(at point:CGPoint,clicks:Int) {
            guard let down = make(.leftMouseDown,point,clicks), let up = make(.leftMouseUp,point,clicks) else { pending = nil; return }
            pending = up
            down.postTracked(tap:.cghidEventTap)
        }
        func up(at point:CGPoint,clicks:Int) {
            pending?.postTracked(tap:.cghidEventTap)
            pending = nil
        }
    }

    private let marker = Int64.random(in:1...Int64.max)
    private var operation:UUID?

    var active:Bool { operation != nil }

    /// The one drag holding the button, if any (core/AgentDrag.swift). The Stop matrix drives the same type.
    private let hand = AgentDrag.Hand()

    /// Stop. Idempotent. A drag that holds the button is cancelled with Escape, taken back to where it started and
    /// let go there, at once. No other step ever holds a button between events.
    func cancel() {
        operation = nil
        hand.cancel()
    }

    private func quiet(_ gate:@MainActor () -> Bool) -> Bool {
        NSEvent.pressedMouseButtons == 0 && gate()
    }

    /// The point is on one of the displays, with the AppKit display frames converted to the space the snapshot uses.
    private static func onDisplay(_ point:CGPoint,binding:ScreenBinding) -> Bool {
        guard let top = binding.displays.first?.frame.maxY else { return false }
        return AgentPointer.displayContains(binding.displays.map { $0.frame },top:top,point:point)
    }

    // MARK: Perform

    /// Reads the control's help text. Where the control offers it through Accessibility, the pointer never moves.
    /// Otherwise the pointer moves over the control and is put back where it was. Never clicks.
    func hover(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
               current:@MainActor () -> Bool) async -> String? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let point = CGPoint(x:proof.item.frame.midX,y:proof.item.frame.midY)
        guard quiet(current), !active, Self.onDisplay(point,binding:binding),
              Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding), current() else { return nil }
        let original = CGEvent(source:nil)?.location ?? point
        let id = UUID()
        operation = id
        defer { if operation == id { operation = nil } }
        return await AgentPointer.runHover(name:proof.name,at:point,original:original,poster:Mouse(marker:marker),
                                           live:{ self.operation == id && current() },
                                           recheck:{ Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding) },
                                           help:{ AgentWideMac.text(proof.node,"AXHelp") },sleep:AgentWideMac.sleep)
    }

    /// Two clicks on the verified control, each pair posted together, with the control looked at again between
    /// them. Nil means nothing was dispatched.
    func doubleClick(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
                     current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let point = CGPoint(x:proof.item.frame.midX,y:proof.item.frame.midY)
        let window = onset.focus.window
        let app = AXUIElementCreateApplication(origin.pid)
        guard quiet(current), !active, Self.onDisplay(point,binding:binding),
              Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding),
              let before = AgentWideMac.observe(origin,window:window,control:proof.node,watch:true), before.front,
              current() else { return nil }
        let windows = AgentWideMac.elements(app,"AXWindows")?.count ?? -1
        let sheets = AgentWideMac.sheet(window)
        let id = UUID()
        operation = id
        defer { if operation == id { operation = nil } }
        let outcome = await AgentPointer.runDoubleClick(at:point,poster:Mouse(marker:marker),
            live:{ self.operation == id && current() },
            recheck:{ Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding) },
            changed:{ (AgentWideMac.elements(app,"AXWindows")?.count ?? -1) != windows || AgentWideMac.sheet(window) != sheets },
            sleep:AgentWideMac.sleep)
        switch outcome {
        case .refused: return nil
        case .firstOnly: return .cancelled
        case .done: break
        }
        let verdict = await AgentWide.verify(before:before,live:{ self.operation == id && current() },sleep:AgentWideMac.sleep,
                                             sample:{ AgentWideMac.observe(origin,window:window,control:proof.node,watch:true) })
        if verdict == .none, MacWorkspace().active != origin { return .effect(.windows) }
        return verdict
    }

    /// Opens the control's own menu with its menu action and reads the items. Every path that does not keep the
    /// menu closes it and checks it is gone, and says so honestly if one is still open.
    func openMenu(_ proof:Proof,screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset,binding:ScreenBinding,
                  current:@MainActor () -> Bool) async -> (titles:[String],note:String?)? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        guard quiet(current), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding), current(),
              !Self.anyMenu(proof.node,pid:origin.pid) else { return nil }
        let status = AXUIElementPerformAction(proof.node,"AXShowMenu" as CFString)
        guard status == .success || status == .cannotComplete else { return nil }
        let pid = origin.pid, node = proof.node
        /// After the action succeeded, anything that does not keep the menu ends here.
        func shut(_ note:String) async -> (titles:[String],note:String?) {
            let result = await AgentPointer.closeMenu(isOpen:{ Self.anyMenu(node,pid:pid) },cancel:{ Self.cancelMenus(node,pid:pid) },
                                                      escape:{ Self.escape(pid) },sleep:AgentWideMac.sleep)
            return ([],result == .closed ? note : AgentPointer.menuStuck)
        }
        var found:AXUIElement?
        let verdict = await AgentPointer.verifyMenu(live:current,sleep:AgentWideMac.sleep,sample:{
            found = Self.menu(node)
            return found != nil
        },close:{ Self.cancelMenus(node,pid:pid) })
        switch verdict {
        case .cancelled:
            _ = await shut(AgentPointer.menuNone)
            return nil
        case .none: return await shut(AgentPointer.menuNone)
        case .opened: break
        }
        guard let menu = found, let list = AgentWideMac.listed(menu) else { return await shut(AgentPointer.menuUnread) }
        let titles = AgentPointer.shownTitles(list.items)
        guard !titles.isEmpty else { return await shut(AgentPointer.menuUnread) }
        let hold = AgentPointer.Hold(bundle:screen.bundle,pid:screen.pid,window:screen.window.id,path:proof.item.path,
                                     frame:proof.item.frame,role:proof.item.role,name:proof.name,titles:titles,openedAt:.now,spoken:Self.spokenName != nil)
        keep(hold,node:node,menu:menu,pid:pid)
        return (titles,nil)
    }

    /// After the card was approved: reopen the control's own menu, read it again, require exactly the set that was
    /// listed and the chosen title, then one AXPress. The menu is closed afterwards on every path.
    func chooseHeld(_ proof:Proof,origin:AppIdentity,onset:GuideOnset,current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard !proof.consumed, let wanted = proof.wanted, let hold = proof.hold else { return nil }
        proof.consumed = true
        let window = onset.focus.window
        let node = proof.node, pid = origin.pid
        defer { closeHold(.chosen) }
        guard current(), hold == ledger.hold, CFEqual(node,holdNode ?? node), !Self.anyMenu(node,pid:pid),
              proof.item.role != .row || Self.onlySelected(node),
              let before = AgentWideMac.observe(origin,window:window,control:node,watch:true), before.front else { return nil }
        let status = AXUIElementPerformAction(node,"AXShowMenu" as CFString)
        guard status == .success || status == .cannotComplete else { return nil }
        var found:AXUIElement?
        let verdict = await AgentPointer.verifyMenu(live:current,sleep:AgentWideMac.sleep,sample:{
            found = Self.menu(node)
            return found != nil
        },close:{ Self.cancelMenus(node,pid:pid) })
        guard verdict == .opened, let menu = found, let list = AgentWideMac.listed(menu), current(),
              AgentPointer.shownTitles(list.items) == hold.titles,
              let index = AgentReach.pickItem(wanted,in:list.items), AgentWideMac.text(list.nodes[index],"AXTitle") == wanted
        else { return nil }
        holdMenu = menu
        let pressed = AXUIElementPerformAction(list.nodes[index],kAXPressAction as CFString)
        guard pressed == .success || pressed == .cannotComplete else { return nil }
        return await AgentWide.verify(before:before,live:current,sleep:AgentWideMac.sleep,
                                      sample:{ AgentWideMac.observe(origin,window:window,control:node,watch:true) })
    }

    enum DragResult { case moved, unseen, unconfirmed, refused(String), cancelled }

    /// Moves a slider along its own track by setting its value through Accessibility. No pointer is used. The
    /// value is read back, and the old value is put back if Stop or a failed check comes after the change.
    func slide(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
               current:@MainActor () -> Bool) async -> DragResult? {
        guard !proof.consumed, let offset = proof.offset else { return nil }
        proof.consumed = true
        let node = proof.node
        guard quiet(current), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding), current(),
              let low = Self.number(node,"AXMinValue"), let high = Self.number(node,"AXMaxValue"),
              let old = Self.number(node,"AXValue"),
              let next = AgentPointer.sliderValue(current:old,min:low,max:high,dx:offset.dx,width:proof.item.frame.width)
        else { return .refused(AgentPointer.dragLength) }
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(node,"AXValue" as CFString,&settable) == .success, settable.boolValue else {
            return .refused(AgentPointer.dragKinds)
        }
        guard AXUIElementSetAttributeValue(node,"AXValue" as CFString,NSNumber(value:next)) == .success else { return nil }
        func restore() { _ = AXUIElementSetAttributeValue(node,"AXValue" as CFString,NSNumber(value:old)) }
        // One last look. Stop, or a control that changed under us, puts the old value back.
        guard current(), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding) else { restore(); return .cancelled }
        guard let landed = Self.number(node,"AXValue") else { restore(); return .cancelled }
        return landed == old ? .unseen : .moved
    }

    // MARK: Resize through the inspector

    /// A size as the field shows it: a number, then nothing or a points unit. Anything else is not points.
    static func points(_ raw:String) -> (value:Double,suffix:String)? {
        let text = raw.trimmingCharacters(in:.whitespaces)
        let scanner = Scanner(string:text)
        scanner.locale = Locale(identifier:"en_AU")
        guard let value = scanner.scanDouble(), value.isFinite else { return nil }
        let rest = String(text[scanner.currentIndex...])
        let unit = rest.trimmingCharacters(in:.whitespaces).lowercased()
        guard ["","pt","pts","point","points"].contains(unit) else { return nil }
        return (value,rest)
    }

    private static func fieldText(_ node:AXUIElement) -> String? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(node,"AXValue" as CFString,&value) == .success else { return nil }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    /// The one settable field in the window the app names for this axis, or nil when there are none or several.
    /// The whole search, this walk and the container check after it, has 400 ms (AXBudget), right-hand side first. When that runs out
    /// the answer is nil and the step is refused, so a slow app cannot hold the main thread.
    private static func inspectorField(_ plan:AgentPointer.ResizePlan,in window:AXUIElement) -> AXUIElement? {
        let name = plan.field
        let budget = AXBudget(start:ProcessInfo.processInfo.systemUptime,limit:AXBudget.inspectorWalkSeconds)
        func late() -> Bool { budget.expired(at:ProcessInfo.processInfo.systemUptime) }
        var found = [AXUIElement]()
        var seen = 0
        var timedOut = false
        func visit(_ node:AXUIElement,depth:Int) {
            guard depth <= 14, seen < 2500, found.count < 2, !timedOut else { return }
            if late() { timedOut = true; return }
            seen += 1
            let role = AgentWideMac.text(node,"AXRole") ?? ""
            if ["AXTextField","AXTextArea","AXComboBox","AXIncrementor"].contains(role) {
                var names = [String]()
                for key in ["AXTitle","AXDescription","AXHelp","AXPlaceholderValue"] { if let t = AgentWideMac.text(node,key) { names.append(t) } }
                var linked:CFTypeRef?
                if AXUIElementCopyAttributeValue(node,"AXTitleUIElement" as CFString,&linked) == .success, let linked,
                   CFGetTypeID(linked) == AXUIElementGetTypeID(), let t = AgentWideMac.text(linked as! AXUIElement,"AXValue") {
                    names.append(t)
                }
                if names.contains(where:{ $0.trimmingCharacters(in:.whitespaces).caseInsensitiveCompare(name) == .orderedSame }) {
                    found.append(node)
                }
            }
            let kids = AgentWideMac.elements(node,"AXChildren") ?? []
            // Near the top of the window, the right-hand side goes first: that is where an inspector is. Reading
            // a position costs a call, so it is done for the first two levels only.
            if depth <= 1, kids.count > 1 {
                let xs = kids.map { kid -> Double? in
                    if late() { return nil }
                    guard case .value(let raw) = AgentWideMac.read(kid,"AXPosition"), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
                    var point = CGPoint.zero
                    return AXValueGetValue(raw as! AXValue,.cgPoint,&point) ? Double(point.x) : nil
                }
                for index in AXBudget.rightFirst(xs) { visit(kids[index],depth:depth + 1) }
            } else {
                for kid in kids { visit(kid,depth:depth + 1) }
            }
        }
        visit(window,depth:0)
        guard !timedOut else { return nil }
        // A border or table column also called "Width" is not the inspector: the pack's x, y and paired size
        // fields must sit in the same container as the one that is named.
        let grouped = found.filter { sharesContainer($0,plan:plan,late:late) }
        return grouped.count == 1 && found.count == grouped.count && !late() ? grouped[0] : nil
    }

    private static func sharesContainer(_ field:AXUIElement,plan:AgentPointer.ResizePlan,late:() -> Bool) -> Bool {
        var container = field
        for _ in 0..<4 {
            if late() { return false }
            guard case .value(let parent) = AgentWideMac.read(container,"AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            container = parent as! AXUIElement
            var names = [String]()
            var seen = 0
            func gather(_ node:AXUIElement,depth:Int) {
                guard depth <= 4, seen < 300, !late() else { return }
                seen += 1
                let role = AgentWideMac.text(node,"AXRole") ?? ""
                if ["AXTextField","AXTextArea","AXComboBox","AXIncrementor"].contains(role) {
                    for key in ["AXTitle","AXDescription","AXHelp","AXPlaceholderValue"] { if let t = AgentWideMac.text(node,key), !t.isEmpty { names.append(t) } }
                    if case .value(let linked) = AgentWideMac.read(node,"AXTitleUIElement"), CFGetTypeID(linked) == AXUIElementGetTypeID(),
                       let t = AgentWideMac.text(linked as! AXUIElement,"AXValue") { names.append(t) }
                }
                for kid in AgentWideMac.elements(node,"AXChildren") ?? [] { gather(kid,depth:depth + 1) }
            }
            gather(container,depth:0)
            if AgentPointer.inspectorGroupOK(plan,containerNames:names) { return true }
        }
        return false
    }

    /// Sets one inspector size field named by the app's notes, reads it back, and puts the old text back when it
    /// did not keep the new one, when Stop arrives, or when the object is no longer the selected one. It never
    /// drags a handle. The object must be selected, as for the arrow keys.
    func resize(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
                current:@MainActor () -> Bool) async -> DragResult? {
        guard !proof.consumed, let plan = proof.resize else { return nil }
        proof.consumed = true
        let window = onset.focus.window
        guard quiet(current), !IsSecureEventInputEnabled(), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding),
              AgentWideMac.flag(proof.node,"AXSelected") == true, current() else { return .cancelled }
        guard let field = Self.inspectorField(plan,in:window) else { return .refused(AgentPointer.resizeField) }
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(field,"AXValue" as CFString,&settable) == .success, settable.boolValue,
              let oldText = Self.fieldText(field) else { return .refused(AgentPointer.resizeField) }
        guard let old = Self.points(oldText) else { return .refused(AgentPointer.resizeUnit) }
        let target = old.value + Double(plan.delta)
        guard target >= 1, target <= 20000 else { return .refused(AgentPointer.resizeAmount) }
        let shown = target == target.rounded() ? String(Int(target)) : String(target)
        let newText = shown + old.suffix
        func restore() { _ = AXUIElementSetAttributeValue(field,"AXValue" as CFString,oldText as CFString) }
        let before = Self.size(proof.node)
        guard AXUIElementSetAttributeValue(field,"AXValue" as CFString,newText as CFString) == .success else { return nil }
        // One last look. Stop, a changed selection or a control that changed under us puts the old text back.
        guard current(), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding),
              AgentWideMac.flag(proof.node,"AXSelected") == true else { restore(); return .cancelled }
        // The proof is the object itself, not the field: its own size must move by about the change asked for.
        guard let before else { restore(); return .unconfirmed }
        let wanted = CGFloat(plan.delta)
        var moved = false
        for _ in 0..<6 {
            guard await AgentWideMac.sleep(.milliseconds(100)), current() else { restore(); return .cancelled }
            guard let now = Self.size(proof.node) else { restore(); return .unconfirmed }
            let change = plan.width ? now.width - before.width : now.height - before.height
            if abs(change - wanted) <= max(2, abs(wanted) * 0.1) { moved = true; break }
        }
        if moved { return .moved }
        restore()
        // Read back after the restore: the field must show the old text again.
        if let again = Self.fieldText(field), let was = Self.points(again), abs(was.value - old.value) < 0.5 { return .unseen }
        return .unconfirmed
    }

    private static func size(_ node:AXUIElement) -> CGSize? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(node,"AXSize" as CFString,&value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(value as! AXValue,.cgSize,&size), size.width.isFinite, size.height.isFinite else { return nil }
        return size
    }

    private static func number(_ node:AXUIElement,_ key:String) -> Double? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(node,key as CFString,&value) == .success, let number = value as? NSNumber else { return nil }
        let result = number.doubleValue
        return result.isFinite ? result : nil
    }

    /// Selects the one row by setting its selected state, then reads it back.
    func select(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
                current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let window = onset.focus.window
        guard quiet(current), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding), current(),
              let before = AgentWideMac.observe(origin,window:window,control:proof.node,watch:true), before.front,
              before.picked != "1" else { return AgentWide.Verdict.none }
        guard AXUIElementSetAttributeValue(proof.node,"AXSelected" as CFString,kCFBooleanTrue) == .success else { return nil }
        return await AgentWide.verify(before:before,live:current,sleep:AgentWideMac.sleep,
                                      sample:{ AgentWideMac.observe(origin,window:window,control:proof.node,watch:true) })
    }

    private static let arrowCodes:[String:CGKeyCode] = ["left":123,"right":124,"down":125,"up":126]

    /// Whether the keyboard focus is somewhere an arrow key is safe: not a text box, a list or a menu.
    /// The two reads share a 50 ms timeout (AXBudget), so a hung app cannot hold the main thread; a read that
    /// times out means the focus is not known to be safe.
    private static func focusIsSafe(_ pid:pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,Float(AXBudget.focusCheckSeconds))
        var focused:CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,"AXFocusedUIElement" as CFString,&focused) == .success, let focused,
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        return AgentPointer.focusAllowsArrows(role:AgentWideMac.text(focused as! AXUIElement,"AXRole"))
    }

    /// Arrow key presses on the selected object, each one a key down and up together. Before each key the object
    /// is still selected, the app is in front and the keyboard focus is not a text box or a list.
    /// Needs a pack flag (AppPack.arrowNudge), decided before.
    func arrows(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
                current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard !proof.consumed, let presses = proof.presses, let code = Self.arrowCodes[presses.key] else { return nil }
        proof.consumed = true
        let window = onset.focus.window
        guard quiet(current), !IsSecureEventInputEnabled(), Self.same(proof,screen:screen,origin:origin,onset:onset,binding:binding),
              AgentWideMac.flag(proof.node,"AXSelected") == true, Self.focusIsSafe(origin.pid),
              let before = AgentWideMac.observe(origin,window:window,control:proof.node,watch:true), before.front,
              current() else { return nil }
        let id = UUID()
        operation = id
        defer { if operation == id { operation = nil } }
        let order = Array(repeating:true,count:presses.shifted) + Array(repeating:false,count:presses.plain)
        for shifted in order {
            guard operation == id, current(), MacWorkspace().active == origin, Self.focusIsSafe(origin.pid),
                  AgentWideMac.flag(proof.node,"AXSelected") == true,
                  let down = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:true),
                  let up = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:false) else { return .cancelled }
            for event in [down,up] {
                event.flags = shifted ? .maskShift : []
                event.setIntegerValueField(.eventSourceUserData,value:marker)
                event.postToPidTracked(origin.pid)
            }
            guard await AgentWideMac.sleep(.milliseconds(25)) else { return .cancelled }
        }
        return await AgentWide.verify(before:before,live:current,sleep:AgentWideMac.sleep,
                                      sample:{ AgentWideMac.observe(origin,window:window,control:proof.node,watch:true) })
    }

    // MARK: General drag (core/AgentDrag.swift)

    /// One general drag, read live before the rules ran. Points are in the snapshot's space (top left origin).
    final class DragPlan {
        let ends:AgentDrag.Ends
        let sourceNode:AXUIElement
        let dropNode:AXUIElement
        /// The drop end found by its path in the snapshot. Nil for a vision guess or an offset landing, which are
        /// read again at their point.
        let dropItem:ScreenSnapshot.Element?
        let start:CGPoint
        let target:CGPoint
        /// The private window reading taken just before the press, reused at release so the release check stays
        /// within its budget. A change of window or app in between is already a cancel.
        var pressPrivacy:BrowserPrivacy?
        /// The drop end's own window, judged at planning with its own app's bundle before any name was read from it,
        /// and reused at press and release (AgentDrag.dropWindowStill), never taken again.
        let dropWindow:AgentDrag.DropWindow
        init(ends:AgentDrag.Ends,sourceNode:AXUIElement,dropNode:AXUIElement,dropItem:ScreenSnapshot.Element?,
             start:CGPoint,target:CGPoint,dropWindow:AgentDrag.DropWindow) {
            self.ends = ends
            self.sourceNode = sourceNode
            self.dropNode = dropNode
            self.dropItem = dropItem
            self.start = start
            self.target = target
            self.dropWindow = dropWindow
        }
    }

    enum DragPrep {
        case refuse(String)
        case plan(DragPlan)
    }

    /// Accessibility roles a drop end can be, after walking up from what the hit test found.
    private static let dragRoles:[String:ScreenSnapshot.Role] = [
        "AXRow":.row, "AXButton":.button, "AXTab":.tab, "AXScrollArea":.scrollArea, "AXList":.scrollArea,
        "AXTable":.scrollArea, "AXOutline":.scrollArea, "AXDockItem":.item
    ]
    /// What a hit test often lands on inside a row or a button. Anything else ends the walk.
    private static var dragInside:Set<String> { AgentDrag.insideRoles }

    /// The live risk of an end's names: the highest any of them reads as.
    private static func namesRisk(_ names:[String]) -> RiskTier {
        var risk = RiskTier.read
        for name in names { risk = max(risk,RiskTier.label(name)) }
        return risk
    }

    private static func pid(_ node:AXUIElement) -> pid_t? {
        var found:pid_t = 0
        guard AXUIElementGetPid(node,&found) == .success, found > 0 else { return nil }
        return found
    }

    /// True when a web area sits above the node: nothing on a web page is a drop end.
    private static func onWebPage(_ node:AXUIElement,until:ContinuousClock.Instant) -> Bool? {
        var walk = node
        for _ in 0..<32 {
            guard ContinuousClock.now < until else { return nil }
            AXUIElementSetMessagingTimeout(walk,0.02)
            guard let role = AgentWideMac.text(walk,"AXRole") else { return nil }
            if role == "AXWebArea" { return true }
            if role == "AXWindow" || role == "AXApplication" { return false }
            guard case .value(let parent) = AgentWideMac.read(walk,"AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            walk = parent as! AXUIElement
        }
        return nil
    }

    /// The end as the rules see it, from a node already found. Names are the live ones, masked like every label.
    private static func end(_ node:AXUIElement,role:ScreenSnapshot.Role,source:ScreenSnapshot.Source,pid:pid_t,
                            window:UInt32,frame:CGRect,floor:RiskTier,
                            until:ContinuousClock.Instant = .now.advanced(by:.seconds(1))) -> AgentDrag.End? {
        AXUIElementSetMessagingTimeout(node,0.03)
        guard let names = AgentWideMac.names(node), ContinuousClock.now < until,
              let subrole = AgentWideMac.text(node,"AXSubrole"), ContinuousClock.now < until else { return nil }
        let raw = role == .row ? AgentWideMac.rowName(node) : (names.first ?? "")
        guard ContinuousClock.now < until else { return nil }
        let bundle = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier ?? ""
        var sheet = false
        if case .value(let owner) = AgentWideMac.read(node,"AXWindow"), CFGetTypeID(owner) == AXUIElementGetTypeID() {
            guard ContinuousClock.now < until else { return nil }
            let window = owner as! AXUIElement
            AXUIElementSetMessagingTimeout(window,0.03)
            sheet = AgentWideMac.sheet(window) != false
        }
        guard ContinuousClock.now < until else { return nil }
        var end = AgentDrag.End(role:role,source:source,name:ScreenSnapshot.mask(raw),frame:frame,pid:pid,bundle:bundle,window:window)
        end.names = names + [raw]
        end.enabled = AgentWideMac.flag(node,"AXEnabled") != false
        end.secure = subrole.contains("Secure")
        end.sheet = sheet
        end.trash = subrole == "AXTrashDockItem"
        end.labelRisk = max(floor,namesRisk(end.names))
        return end
    }

    /// The picked up end, from the resolver's own live reading of the snapshot element.
    private static func sourceEnd(_ found:Resolved,item:ScreenSnapshot.Element,origin:AppIdentity,binding:ScreenBinding) -> AgentDrag.End {
        var end = AgentDrag.End(role:item.role,source:.ax,name:found.name,frame:item.frame,pid:origin.pid,bundle:origin.bundle,
                                window:binding.window.id)
        end.names = found.live.names ?? [found.name]
        end.secure = found.live.secure
        end.sheet = found.live.sheet
        end.labelRisk = max(item.labelRisk,namesRisk(end.names))
        end.seen = !item.label.isEmpty
        return end
    }

    /// Where a hit test looks. `.screen` finds the window on top at the point and asks its app, which must own
    /// what is found. `.app` asks one process only, for the check just before the button comes up, when a drag image
    /// can sit over the point (the window list is checked separately then). The system-wide element is never used, so
    /// no timeout set here reaches the rest of Proxa.
    private enum Scope {
        case screen
        case app(pid_t,window:UInt32)
    }

    /// What a hit test found at a point, walked up to a row, an item, a list, a button or a tab, and the process and
    /// window it is in. Only roles and the tree are read here, never a name.
    private struct Hit {
        let node:AXUIElement
        let role:ScreenSnapshot.Role
        let pid:pid_t
        let window:UInt32
        /// The raw Accessibility role of the end (AXDockItem, AXRow and so on).
        var axRole = ""
        /// The bounds of the top window listed at the point, when the hit was found on the whole screen.
        var listed:CGRect?
    }

    /// The drop end under a point, before any name is read. Nil when nothing recognised is there, or it is on a web page.
    private static func hitAt(_ point:CGPoint,scope:Scope,
                              until:ContinuousClock.Instant = .now.advanced(by:.seconds(1))) -> Hit? {
        var owner:pid_t
        var window:UInt32 = 0
        var listed:CGRect?
        switch scope {
        case .screen:
            let rows = PointerOcclusion.current().windows
            guard let top = rows.first(where:{ $0.bounds.contains(point) }), top.visible else { return nil }
            owner = top.pid
            window = top.id
            listed = top.bounds
        case .app(let pid,let id):
            owner = pid
            window = id
        }
        let asked = AXUIElementCreateApplication(owner)
        AXUIElementSetMessagingTimeout(asked,0.06)
        var found:AXUIElement?
        guard AXUIElementCopyElementAtPosition(asked,Float(point.x),Float(point.y),&found) == .success, var node = found,
              let pid = pid(node), pid == owner else { return nil }
        var role:ScreenSnapshot.Role?
        var raw = ""
        for _ in 0..<8 {
            guard ContinuousClock.now < until else { return nil }
            AXUIElementSetMessagingTimeout(node,0.03)
            guard let axRole = AgentWideMac.text(node,"AXRole") else { return nil }
            if let mapped = dragRoles[axRole] { role = mapped; raw = axRole; break }
            guard dragInside.contains(axRole), case .value(let parent) = AgentWideMac.read(node,"AXParent"),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            node = parent as! AXUIElement
        }
        guard let role, onWebPage(node,until:until) == false, ContinuousClock.now < until else { return nil }
        return Hit(node:node,role:role,pid:pid,window:window,axRole:raw,listed:listed)
    }

    /// The end's names, read only after its window passed AgentDrag.dropWindowOK.
    private static func endFrom(_ hit:Hit,source:ScreenSnapshot.Source,
                                until:ContinuousClock.Instant = .now.advanced(by:.seconds(1))) -> AgentDrag.End? {
        guard let frame = ControlLookup.frame(hit.node),
              var read = end(hit.node,role:hit.role,source:source,pid:hit.pid,window:hit.window,frame:frame,floor:.read,until:until),
              ContinuousClock.now < until else { return nil }
        // Found at a point, not named by the model: an offset landing or a vision guess.
        read.seen = false
        return read
    }

    /// The window an element sits in: its AXWindow, or the AXWindow found walking up. `.some(nil)` when it sits in no
    /// window at all (a Dock item under the application), nil when a read failed.
    private static func ownerWindow(_ node:AXUIElement) -> AXUIElement?? {
        switch AgentWideMac.read(node,"AXWindow") {
        case .value(let raw):
            guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
            return .some(raw as! AXUIElement)
        case .gone,.failed: return nil
        case .absent: break
        }
        var walk = node
        for _ in 0..<32 {
            guard let role = AgentWideMac.text(walk,"AXRole") else { return nil }
            if role == "AXWindow" { return .some(walk) }
            if role == "AXApplication" { return .some(nil) }
            switch AgentWideMac.read(walk,"AXParent") {
            case .value(let raw):
                guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
                walk = raw as! AXUIElement
            case .absent: return .some(nil)
            case .gone,.failed: return nil
            }
        }
        return nil
    }

    /// The drop end's own window, judged with its own app's bundle, version and locales by the shared rule
    /// (`PrivateWindow.windowVerdict`), before any name is read from it. The source's own window is left to the scene.
    /// Nil when the window could not be found: the drag is then refused.
    private static func judgeDrop(_ hit:Hit,sourcePID:pid_t,sourceWindow:UInt32) -> AgentDrag.DropWindow? {
        let tree = BrowserManual.LiveTree(pid:hit.pid,deadline:.now.advanced(by:.milliseconds(400)),timeout:0.05)
        let bundle = tree.bundle ?? ""
        var judged = AgentDrag.DropWindow(pid:hit.pid,window:hit.window,bundle:bundle,verdict:nil)
        if hit.pid == sourcePID && hit.window == sourceWindow { return judged }
        judged.install = BrowserManual.install(tree)
        judged.handler = tree.urlHandler
        guard let owner = ownerWindow(hit.node) else { return nil }
        guard let window = owner else {
            // A Dock item is judged by what it opens, not by the Dock: a drop onto a browser's icon refuses.
            if hit.axRole == "AXDockItem" { judged.dock = dockTarget(hit.node) }
            return judged
        }
        // What is drawn at the point must be the window just judged: its position and size against the window
        // listed on top there.
        judged.windowMatches = AgentDrag.sameWindowFrame(ControlLookup.frame(window),listed:hit.listed)
        let seen = BrowserManual.windowPrivacy(tree,window:window)
        var verdict = seen.verdict
        if !seen.read { verdict.complete = false }
        judged.verdict = verdict
        return judged
    }

    /// What a Dock item opens, from its AXURL: an app (with its own Info.plist's answer about web links), a file,
    /// folder or the Bin, a web link, or unreadable.
    private static func dockTarget(_ node:AXUIElement) -> AgentDrag.DockTarget {
        guard case .value(let raw) = AgentWideMac.read(node,"AXURL"), CFGetTypeID(raw) == CFURLGetTypeID() else {
            return .unreadable
        }
        let url = (raw as! CFURL) as URL
        guard url.isFileURL else { return .web }
        guard url.pathExtension.lowercased() == "app" else { return .item }
        let found = PrivateWindow.outermostApp(url)
        let bundle = Bundle(url:found.app)?.bundleIdentifier ?? ""
        let info = NSDictionary(contentsOf:found.info) as? [String:Any]
        return .app(bundle:bundle,handler:PrivateWindow.urlHandler(info))
    }

    /// A drop end named by its snapshot ID in the bound window, found by its path like the source.
    private static func endByPath(_ item:ScreenSnapshot.Element,screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset,
                                  binding:ScreenBinding) -> (node:AXUIElement,end:AgentDrag.End)? {
        guard let found = resolve(item,screen:screen,origin:origin,onset:onset,binding:binding),
              var read = end(found.node,role:item.role,source:.ax,pid:origin.pid,window:binding.window.id,frame:item.frame,
                             floor:item.labelRisk) else { return nil }
        read.name = found.name
        read.seen = !item.label.isEmpty
        return (found.node,read)
    }

    /// The moment: what is in front, secure input, the window's privacy and bounds, and Proxa's own process.
    /// `privacy`, when given, is the reading taken before the press, reused at release instead of walking again.
    private static func dragScene(screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
                                  privacy:BrowserPrivacy? = nil) -> AgentDrag.Scene {
        let front = NSWorkspace.shared.frontmostApplication
        var scene = AgentDrag.Scene(frontPID:front?.processIdentifier ?? -1,frontBundle:front?.bundleIdentifier ?? "",
                                    windowBounds:binding.window.bounds)
        scene.secureInput = IsSecureEventInputEnabled()
        if let privacy {
            scene.privacy = privacy
        } else {
            let reading = PrivacyReading()
            let seen = BrowserPrivacy.of(reading,window:onset.focus.window,bundle:front?.bundleIdentifier,language:PrivateWindow.appLanguage)
            scene.privacy = reading.failed ? .unknown : seen
        }
        scene.ownPID = getpid()
        scene.web = screen.host != nil || onset.focus.area != nil
        return scene
    }

    /// Reads only the window's private flags and title, for BrowserPrivacy. Any failed read makes it unknown.
    private final class PrivacyReading:WebAXReading {
        private(set) var failed = false
        func value<T>(_ node:AXUIElement,_ key:String) -> T? {
            AXUIElementSetMessagingTimeout(node,0.05)
            var value:CFTypeRef?
            switch AXUIElementCopyAttributeValue(node,key as CFString,&value) {
            case .success: return value as? T
            case .noValue,.attributeUnsupported: return nil
            default:
                failed = true
                return nil
            }
        }
        func string(_ node:AXUIElement,_ key:String) -> String? { value(node,key) }
        func bool(_ node:AXUIElement,_ key:String) -> Bool? { value(node,key) }
        func parent(_ node:AXUIElement) -> AXUIElement? { value(node,"AXParent") }
        func children(_ node:AXUIElement) -> [AXUIElement] { [] }
    }

    /// Both ends of a drag step, read live, and the plan the rules will judge. Refused with a reason when an end
    /// cannot be read. The model's step only names snapshot IDs and a bounded offset.
    static func planDrag(_ step:AgentStep,screen:ScreenSnapshot,item:ScreenSnapshot.Element,found:Resolved,origin:AppIdentity,
                         onset:GuideOnset,binding:ScreenBinding) -> DragPrep {
        let source = sourceEnd(found,item:item,origin:origin,binding:binding)
        let scene = dragScene(screen:screen,onset:onset,binding:binding)
        let start = CGPoint(x:item.frame.midX,y:item.frame.midY)
        if let index = step.destination {
            guard let other = screen.element(screen.id(index)) else { return .refuse(AgentDrag.needNames) }
            let point = CGPoint(x:other.frame.midX,y:other.frame.midY)
            if other.source == .vision {
                guard let hit = hitAt(point,scope:.screen) else { return .refuse(AgentDrag.needNames) }
                // The far end may be in another app or window: judge that window with its own bundle first, and
                // refuse with no name read, shown, spoken or kept.
                guard let judged = judgeDrop(hit,sourcePID:origin.pid,sourceWindow:binding.window.id),
                      AgentDrag.dropWindowOK(judged,sourcePID:origin.pid,sourceWindow:binding.window.id) else {
                    return .refuse(AgentDrag.privateWindow)
                }
                guard let read = endFrom(hit,source:.vision) else { return .refuse(AgentDrag.needNames) }
                let ends = AgentDrag.Ends(source:source,drop:.onto(read),scene:scene)
                return .plan(DragPlan(ends:ends,sourceNode:found.node,dropNode:hit.node,dropItem:nil,start:start,target:point,
                                      dropWindow:judged))
            }
            guard other.source == .ax else { return .refuse(AgentDrag.nativeOnly) }
            guard let read = endByPath(other,screen:screen,origin:origin,onset:onset,binding:binding) else {
                return .refuse(AgentDrag.needNames)
            }
            // Found by its path in the bound window: the source's own window, which the scene judges.
            let own = AgentDrag.DropWindow(pid:origin.pid,window:binding.window.id,bundle:origin.bundle,verdict:nil)
            let ends = AgentDrag.Ends(source:source,drop:.onto(read.end),scene:scene)
            return .plan(DragPlan(ends:ends,sourceNode:found.node,dropNode:read.node,dropItem:other,start:start,target:point,
                                  dropWindow:own))
        }
        guard case .number(let dx)? = step.arguments.dropFirst(2).first,
              case .number(let dy)? = step.arguments.dropFirst(3).first else { return .refuse(AgentDrag.malformed(dragOn:true)) }
        guard let point = AgentDrag.landing(item.frame,dx:dx,dy:dy,window:binding.window.bounds) else {
            return .refuse(AgentDrag.distance)
        }
        guard let hit = hitAt(point,scope:.screen) else { return .refuse(AgentDrag.needUnder) }
        // Another window can sit over the landing point inside the source window's bounds: judge it first.
        guard let judged = judgeDrop(hit,sourcePID:origin.pid,sourceWindow:binding.window.id),
              AgentDrag.dropWindowOK(judged,sourcePID:origin.pid,sourceWindow:binding.window.id) else {
            return .refuse(AgentDrag.privateWindow)
        }
        guard let read = endFrom(hit,source:.ax) else { return .refuse(AgentDrag.needUnder) }
        let ends = AgentDrag.Ends(source:source,drop:.offset(dx:dx,dy:dy,under:read),scene:scene)
        return .plan(DragPlan(ends:ends,sourceNode:found.node,dropNode:hit.node,dropItem:nil,start:start,target:point,
                              dropWindow:judged))
    }

    /// Just before the button goes down: both ends read again the way they were first read, the same nodes, and the
    /// scene no riskier than what was judged.
    private static func readyToPress(_ plan:DragPlan,proof:Proof,screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset,
                                     binding:ScreenBinding) -> Bool {
        // What the press lands on must be the row itself or plain content in it, never a checkbox, button or pop-up
        // inside the row, which a Stop in the first moment would click.
        guard AgentDrag.pickUpOK(startChain(plan)) else { return false }
        guard let again = resolve(proof.item,screen:screen,origin:origin,onset:onset,binding:binding),
              CFEqual(again.node,plan.sourceNode) else { return false }
        let source = sourceEnd(again,item:proof.item,origin:origin,binding:binding)
        var drop:(node:AXUIElement,end:AgentDrag.End)?
        if let other = plan.dropItem {
            drop = endByPath(other,screen:screen,origin:origin,onset:onset,binding:binding)
        } else {
            let kind:ScreenSnapshot.Source = plan.ends.drop.vision ? .vision : .ax
            // The same node in the same window as at planning, whose judgement is reused, before any name is read.
            guard let hit = hitAt(plan.target,scope:.screen), CFEqual(hit.node,plan.dropNode),
                  AgentDrag.dropWindowStill(plan.dropWindow,pid:hit.pid,window:hit.window,sourcePID:plan.ends.source.pid,
                                            sourceWindow:plan.ends.source.window),
                  let read = endFrom(hit,source:kind) else { return false }
            drop = (hit.node,read)
        }
        guard let drop, CFEqual(drop.node,plan.dropNode) else { return false }
        let scene = dragScene(screen:screen,onset:onset,binding:binding)
        plan.pressPrivacy = scene.privacy
        return AgentDrag.beforePress(plan.ends,source:source,drop:drop.end,scene:scene)
    }

    /// The roles between what the hit test finds at the start point and the source, nearest first. Nil when the
    /// walk does not reach the source.
    private static func startChain(_ plan:DragPlan) -> [String]? {
        let app = AXUIElementCreateApplication(plan.ends.source.pid)
        AXUIElementSetMessagingTimeout(app,0.06)
        var found:AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(plan.start.x),Float(plan.start.y),&found) == .success,
              var node = found else { return nil }
        var chain:[String] = []
        for _ in 0..<9 {
            if CFEqual(node,plan.sourceNode) { return chain }
            AXUIElementSetMessagingTimeout(node,0.03)
            guard let role = AgentWideMac.text(node,"AXRole"), case .value(let parent) = AgentWideMac.read(node,"AXParent"),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            chain.append(role)
            node = parent as! AXUIElement
        }
        return nil
    }

    /// Just before the button comes up, within AgentDrag.releaseBudget: the top window at the target point must be the
    /// one the drop end was read in (skipping only the source app's own windows above the normal layer, the drag
    /// image), and the drop end there, asked of its own app, must be the same node, read the same, in the same scene.
    /// Anything else, or running out of time, cancels the drag with Escape.
    private static func readyToRelease(_ plan:DragPlan,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding) -> Bool {
        let until = ContinuousClock.now.advanced(by:AgentDrag.releaseBudget)
        guard let planned = plan.ends.drop.end else { return false }
        let listed = PointerOcclusion.current().windows.map {
            AgentDrag.ListedWindow(id:$0.id,pid:$0.pid,layer:$0.layer,bounds:$0.bounds)
        }
        guard AgentDrag.releaseWindowOK(listed,at:plan.target,planned:planned.window,sourcePID:plan.ends.source.pid) else { return false }
        let kind:ScreenSnapshot.Source = plan.ends.drop.vision ? .vision : .ax
        // The window judged at planning is reused here, never walked again, so this stays within the budget. The same
        // node is checked before any name is read.
        guard let hit = hitAt(plan.target,scope:.app(planned.pid,window:planned.window),until:until),
              CFEqual(hit.node,plan.dropNode),
              AgentDrag.dropWindowStill(plan.dropWindow,pid:hit.pid,window:hit.window,sourcePID:plan.ends.source.pid,
                                        sourceWindow:plan.ends.source.window),
              let read = endFrom(hit,source:kind,until:until) else { return false }
        let drop = (node:hit.node,end:read)
        var seen = drop.end
        seen.seen = planned.seen
        // A drop end found by its path was named by the resolver, a different reading from the hit test's. Its
        // live names, read by the same function both times, must match instead.
        if plan.dropItem != nil {
            guard AgentDrag.sameDropNames(planned:planned.names,now:drop.end.names,sameNode:CFEqual(drop.node,plan.dropNode),
                                          sameFrame:drop.end.frame == planned.frame) else { return false }
            seen.name = planned.name
        }
        guard let privacy = plan.pressPrivacy, ContinuousClock.now < until else { return false }
        let scene = dragScene(screen:screen,onset:onset,binding:binding,privacy:privacy)
        return ContinuousClock.now < until && AgentDrag.beforeRelease(plan.ends,drop:seen,scene:scene)
    }

    /// Posts the drag's real mouse events, each marked as Proxa's own. The up is built before the down, so the
    /// button can always be let go without making anything new.
    private final class DragMouse:AgentDrag.Poster {
        let marker:Int64
        /// The source app: Escape goes to its process, never to the key window, which may be Proxa's own panel.
        let pid:pid_t
        private var pending:CGEvent?
        init(marker:Int64,pid:pid_t) {
            self.marker = marker
            self.pid = pid
        }
        private func make(_ type:CGEventType,_ point:CGPoint) -> CGEvent? {
            guard let event = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left) else { return nil }
            event.setIntegerValueField(.eventSourceUserData,value:marker)
            event.setIntegerValueField(.mouseEventClickState,value:1)
            event.flags = []
            return event
        }
        func move(to point:CGPoint) { make(.mouseMoved,point)?.postTracked(tap:.cghidEventTap) }
        func down(at point:CGPoint) {
            guard let down = make(.leftMouseDown,point), let up = make(.leftMouseUp,point) else { pending = nil; return }
            pending = up
            down.postTracked(tap:.cghidEventTap)
        }
        func dragged(to point:CGPoint) { make(.leftMouseDragged,point)?.postTracked(tap:.cghidEventTap) }
        func up(at point:CGPoint) {
            guard let up = pending else { return }
            pending = nil
            up.location = point
            up.postTracked(tap:.cghidEventTap)
        }
        /// Escape (key code 53), down and up, no modifiers, sent to the source app's process and marked with
        /// AgentDrag.escapeMarker so Proxa's Stop monitor ignores it. Sent while the button is held, it asks the app to
        /// cancel its drag session.
        func escape() {
            guard pid > 0 else { return }
            for down in [true,false] {
                guard let key = CGEvent(keyboardEventSource:nil,virtualKey:53,keyDown:down) else { continue }
                key.setIntegerValueField(.eventSourceUserData,value:AgentDrag.escapeMarker)
                key.flags = []
                key.postToPidTracked(pid)
            }
        }
    }

    private final class Flag { var value = false }

    /// The drag itself: AgentDrag.run with the native rechecks, through a Grip that lets go exactly once. Stop
    /// (`cancel`), any mouse event that is not Proxa's own (in another app or in Proxa's own windows), a failed live
    /// check or a changed end cancels with Escape and lets go where the drag started. `steady` is the executor's live check without the "no button held" test, which Proxa's own
    /// press would fail. Nil means nothing was dispatched.
    func drag(_ proof:Proof,origin:AppIdentity,screen:ScreenSnapshot,onset:GuideOnset,binding:ScreenBinding,
              current:@MainActor () -> Bool,steady:@escaping @MainActor () -> Bool) async -> AgentDrag.Outcome? {
        guard !proof.consumed, let plan = proof.drag else { return nil }
        proof.consumed = true
        guard quiet(current), !active, self.hand.grip == nil, Self.onDisplay(plan.start,binding:binding),
              Self.onDisplay(plan.target,binding:binding), current() else { return nil }
        let id = UUID()
        let hand = AgentDrag.Grip(poster:DragMouse(marker:marker,pid:plan.ends.source.pid),origin:plan.start)
        guard self.hand.take(hand) else { return nil }
        operation = id
        let interrupted = Flag()
        let own = marker
        let watched:NSEvent.EventTypeMask = [.mouseMoved,.leftMouseDown,.leftMouseDragged,.leftMouseUp,.rightMouseDown,
                                              .otherMouseDown,.scrollWheel]
        let moving:Set<NSEvent.EventType> = [.mouseMoved,.leftMouseDragged,.rightMouseDragged,.otherMouseDragged]
        let monitor = NSEvent.addGlobalMonitorForEvents(matching:watched) { [weak self] event in
            let mark = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
            let type = event.type
            MainActor.assumeIsolated {
                guard let self, self.operation == id, mark != own else { return }
                interrupted.value = true
                // The person's own mouse moved or dragged: a session may be under way, so Escape is sent.
                if moving.contains(type) { hand.markMoved() }
                hand.abandon()
            }
        }
        // A click in Proxa's own windows (its panel, a card) counts too: global monitors never see those.
        let local = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown,.scrollWheel]) { [weak self] event in
            let mark = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
            MainActor.assumeIsolated {
                guard let self, self.operation == id, mark != own else { return }
                interrupted.value = true
                // A click in Proxa's own window means the pointer left where Proxa put it: Escape is sent.
                hand.markMoved()
                hand.abandon()
            }
            return event
        }
        defer {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let local { NSEvent.removeMonitor(local) }
            // Whatever ended the drag, nothing is left held. After a release this does nothing.
            self.hand.done(hand)
            if operation == id { operation = nil }
        }
        guard monitor != nil, local != nil else { return .refused }
        let outcome = await AgentDrag.run(hand,to:plan.target,live:{ self.operation == id && !interrupted.value && steady() },
            beforePress:{ Self.readyToPress(plan,proof:proof,screen:screen,origin:origin,onset:onset,binding:binding) },
            beforeRelease:{ Self.readyToRelease(plan,screen:screen,onset:onset,binding:binding) },
            sleep:AgentWideMac.sleep)
        if interrupted.value, outcome == .stopped { return .returned(AgentDrag.changed) }
        return outcome
    }
}
