import AppKit
import Carbon

/// A reviewed native View toggle. No menu is opened for discovery, and no
/// keyboard shortcut or coordinate is substituted for a missing menu leaf.
@MainActor enum AgentMenu {
    // The worker passes immutable AX identities back for equality checks.
    fileprivate struct Branch: @unchecked Sendable, Equatable {
        let item:AXUIElement
        let menu:AXUIElement
        let heading:AXUIElement
        let bar:AXUIElement
    }

    @MainActor final class Proof {
        let step:AgentStep
        let origin:AppIdentity
        let binding:ScreenBinding
        let onset:GuideOnset
        let detail:String
        /// Set only for a path that `proxa.agent.act.wide` allowed. Empty inverse.
        let wide:Bool
        /// The selection the wide card showed, compared again before the press.
        fileprivate var selection:AgentWide.Selection?
        fileprivate let inverse:[String]
        fileprivate let branch:Branch
        fileprivate let deadline:ContinuousClock.Instant
        fileprivate var consumed = false

        fileprivate init(step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                         inverse:[String],branch:Branch,deadline:ContinuousClock.Instant,wideDetail:String? = nil) {
            self.step = step
            self.origin = origin
            self.binding = binding
            self.onset = onset
            self.inverse = inverse
            self.branch = branch
            self.deadline = deadline
            wide = wideDetail != nil
            detail = wideDetail ?? ([origin.name ?? "Current app"] + step.path).joined(separator:" › ")
        }
    }

    private static func inverse(of path:[String]) -> [String]? { AgentWide.viewInverse(path) }

    /// True only while a fixed spoken zoom is choosing its one View menu item (set and cleared by the executor).
    static var viewOnly = false

    private static func active(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset) -> Bool {
        !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
        origin.pid > 0 && origin.pid != getpid() && origin.pid == onset.pid &&
        onset.focus.area == nil && origin.name != nil && origin.name != "Safari" &&
        LearningScreen.allowed(origin,viewOnly:viewOnly) && MacWorkspace().active == origin &&
        binding.isCurrent(for:origin.pid) && NSEvent.pressedMouseButtons == 0 &&
        NSEvent.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty
    }

    /// Check the exact branch once more immediately before pressing. The worker
    /// has already rejected incomplete sibling lists and duplicate titles.
    private nonisolated static func branch(_ tree:BrowserManual.LiveTree,item:AXUIElement,
                                           onset:GuideOnset,bounds:CGRect,path:[String]) throws -> Branch? {
        guard try tree.owned(item), try tree.text(item,"AXRole") == "AXMenuItem",
              try tree.text(item,"AXTitle") == path[1], try tree.flag(item,"AXEnabled"),
              try !tree.flag(item,"AXHidden"), try !tree.flag(item,"AXBusy"),
              try tree.childCount(item) == 0,
              let menu = try tree.parent(item), try tree.owned(menu), try tree.text(menu,"AXRole") == "AXMenu",
              let heading = try tree.parent(menu), try tree.owned(heading),
              try tree.text(heading,"AXRole") == "AXMenuBarItem", try tree.text(heading,"AXTitle") == path[0],
              try tree.flag(heading,"AXEnabled"), try !tree.flag(heading,"AXHidden"),
              let bar = try tree.parent(heading), try tree.owned(bar), try tree.menuRoot()?.bar == bar,
              try tree.sheetFree(onset.focus.window), try tree.frame(onset.focus.window)?.integral == bounds.integral,
              try onset.matches(tree), !Task.isCancelled, ContinuousClock.now < tree.deadline else { return nil }
        return Branch(item:item,menu:menu,heading:heading,bar:bar)
    }

    /// Any depth: the leaf, then each parent menu and titled item up to the
    /// menu bar, every title exact, enabled and visible. Used only for wide paths.
    private nonisolated static func wideBranch(_ tree:BrowserManual.LiveTree,item:AXUIElement,
                                               onset:GuideOnset,bounds:CGRect,path:[String]) throws -> Branch? {
        guard (2...6).contains(path.count), try tree.owned(item), try tree.text(item,"AXRole") == "AXMenuItem",
              try tree.text(item,"AXTitle") == path[path.count-1], try tree.flag(item,"AXEnabled"),
              try !tree.flag(item,"AXHidden"), try !tree.flag(item,"AXBusy"), try tree.childCount(item) == 0,
              leaf(item,title:path[path.count-1]), let first = try tree.parent(item) else { return nil }
        var node = item
        for level in stride(from:path.count-2,through:0,by:-1) {
            let role = level == 0 ? "AXMenuBarItem" : "AXMenuItem"
            guard let menu = try tree.parent(node), try tree.owned(menu), try tree.text(menu,"AXRole") == "AXMenu",
                  let owner = try tree.parent(menu), try tree.owned(owner), try tree.text(owner,"AXRole") == role,
                  try tree.text(owner,"AXTitle") == path[level], try tree.flag(owner,"AXEnabled"),
                  try !tree.flag(owner,"AXHidden") else { return nil }
            node = owner
        }
        guard let bar = try tree.parent(node), try tree.owned(bar), try tree.menuRoot()?.bar == bar,
              try tree.sheetFree(onset.focus.window), try tree.frame(onset.focus.window)?.integral == bounds.integral,
              try onset.matches(tree), !Task.isCancelled, ContinuousClock.now < tree.deadline else { return nil }
        return Branch(item:item,menu:first,heading:node,bar:bar)
    }

    /// A lazily built submenu or a disclosure indicator means it is not a leaf.
    private nonisolated static func leaf(_ item:AXUIElement,title:String) -> Bool {
        var names:CFArray?
        guard AXUIElementCopyAttributeNames(item,&names) == .success, let list = names as? [String] else { return false }
        return AgentWide.menuLeaf(attributes:list,children:0,title:title)
    }

    private static func resolve(_ path:[String],origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                                until deadline:ContinuousClock.Instant,wide:Bool = false,
                                packed:Bool = false) async -> Branch? {
        guard active(origin,binding,onset), ContinuousClock.now < deadline else { return nil }
        let end = min(deadline,ContinuousClock.now.advanced(by:.milliseconds(480)))
        let worker = Task.detached(priority:.userInitiated) { () throws -> Branch? in
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:end,timeout:0.008)
            guard !Task.isCancelled, (wide && packed) || EditorControls.signedSystemApp(origin), try onset.matches(tree),
                  let item = try SnapshotMenu.resolve(tree,path:path) else { return nil }
            if wide { return try wideBranch(tree,item:item,onset:onset,bounds:binding.window.bounds,path:path) }
            return try branch(tree,item:item,onset:onset,bounds:binding.window.bounds,path:path)
        }
        let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        guard active(origin,binding,onset), ContinuousClock.now < end else { return nil }
        return result
    }

    static func prepare(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                        wide:Bool = false) async -> Proof? {
        let expiry = ContinuousClock.now.advanced(by:.seconds(8))
        if wide, step.op == .menu, inverse(of:step.path) == nil {
            return await widePrepare(step,origin:origin,binding:binding,onset:onset,until:expiry)
        }
        guard step.op == .menu, let inverse = inverse(of:step.path),
              let branch = await resolve(step.path,origin:origin,binding:binding,onset:onset,until:expiry) else { return nil }
        return Proof(step:step,origin:origin,binding:binding,onset:onset,inverse:inverse,branch:branch,deadline:expiry)
    }

    /// Apple-signed apps and apps with a built-in pack only, always reviewed
    /// with the full path read back. The decision is AgentWide.menu.
    private static func widePrepare(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                                    until expiry:ContinuousClock.Instant) async -> Proof? {
        let packed = AppPacks.trusted.pack(bundle:origin.bundle,host:nil)?.vouches == true
        guard !AgentWide.refusedApp(origin.bundle) else { return nil }
        let signed = await Task.detached(priority:.userInitiated) { EditorControls.signedSystemApp(origin) }.value
        let selected = AgentWideMac.selection(origin,window:onset.focus.window)
        guard case .review(let consequential) = AgentWide.menu(step.path,appleSigned:signed,builtInPack:packed),
              let detail = AgentWide.menuDetail(app:origin.name ?? "Current app",path:step.path,selection:selected.line,
                                                consequential:consequential),
              let branch = await resolve(step.path,origin:origin,binding:binding,onset:onset,until:expiry,
                                         wide:true,packed:packed) else { return nil }
        let proof = Proof(step:step,origin:origin,binding:binding,onset:onset,inverse:[],branch:branch,deadline:expiry,
                          wideDetail:detail)
        proof.selection = selected
        return proof
    }

    /// Closes any menu the press left open. Never opens one.
    private static func close(_ branch:Branch) {
        AXUIElementSetMessagingTimeout(branch.heading,0.05)
        if attribute(branch.heading,"AXSelected") as Bool? == true {
            AXUIElementPerformAction(branch.heading,kAXCancelAction as CFString)
        }
        AXUIElementSetMessagingTimeout(branch.menu,0.05)
        if attribute(branch.menu,"AXVisible") as Bool? == true || attribute(branch.menu,"AXSelected") as Bool? == true {
            AXUIElementPerformAction(branch.menu,kAXCancelAction as CFString)
        }
    }

    /// A reviewed wide path: one AXPress on the leaf, then observation only.
    /// Nil means nothing was pressed. Any outcome but an effect closes the menu.
    static func performWide(_ proof:Proof,reviewed:Bool,current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard proof.wide, !proof.consumed else { return nil }
        proof.consumed = true
        let origin = proof.origin, binding = proof.binding, onset = proof.onset
        let packed = AppPacks.trusted.pack(bundle:origin.bundle,host:nil)?.vouches == true
        guard reviewed, current(), active(origin,binding,onset),
              await resolve(proof.step.path,origin:origin,binding:binding,onset:onset,until:proof.deadline,
                            wide:true,packed:packed) == proof.branch,
              current(), active(origin,binding,onset) else { close(proof.branch); return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,
            deadline:min(proof.deadline,ContinuousClock.now.advanced(by:.milliseconds(40))),timeout:0.005)
        let item = proof.branch.item
        let window = onset.focus.window
        guard (try? wideBranch(tree,item:item,onset:onset,bounds:binding.window.bounds,path:proof.step.path)) == proof.branch,
              proof.selection.map({ AgentWide.selectionUnchanged($0,AgentWideMac.selection(origin,window:window)) }) ?? false,
              active(origin,binding,onset), current(), ContinuousClock.now < tree.deadline,
              let before = AgentWideMac.observe(origin,window:window,control:nil,mark:item), before.front
        else { close(proof.branch); return nil }
        let status = AXUIElementPerformAction(item,kAXPressAction as CFString)
        guard status == .success || status == .cannotComplete else { close(proof.branch); return nil }
        let live:@MainActor () -> Bool = { current() && active(origin,binding,onset) }
        return await AgentWide.verify(before:before,live:live,sleep:AgentWideMac.sleep,
                                      sample:{ AgentWideMac.observe(origin,window:window,control:nil,mark:item) },
                                      close:{ close(proof.branch) })
    }

    /// The caller retains the turn gate and binds approval to this proof.
    /// Do not retry an uncertain press.
    static func perform(_ proof:Proof,reviewed:Bool,current:@MainActor () -> Bool) async -> Bool? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let origin = proof.origin, binding = proof.binding, onset = proof.onset
        let changes = SnapshotWatch()
        guard reviewed, current(), active(origin,binding,onset),
              changes.start(onset,invalidate:{},onSettled:{}) else { return nil }
        defer { changes.stop() }
        guard await resolve(proof.step.path,origin:origin,binding:binding,onset:onset,until:proof.deadline) == proof.branch,
              !changes.dirty, current(), active(origin,binding,onset) else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,
            deadline:min(proof.deadline,ContinuousClock.now.advanced(by:.milliseconds(40))),timeout:0.005)
        let item = proof.branch.item
        guard (try? branch(tree,item:item,onset:onset,bounds:binding.window.bounds,path:proof.step.path)) == proof.branch,
              !changes.dirty, active(origin,binding,onset), current(), ContinuousClock.now < tree.deadline else { return nil }
        let status = AXUIElementPerformAction(item,kAXPressAction as CFString)
        guard status == .success || status == .cannotComplete else { return false }

        // Some apps rebuild their menus on demand. A new identity is not proof
        // of this toggle even when the replacement has the expected title.
        let until = min(proof.deadline,ContinuousClock.now.advanced(by:.seconds(2)))
        var stable = 0
        for delay in [100,160,240,320] {
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return false }
            guard current(), active(origin,binding,onset), ContinuousClock.now < until else { return false }
            let result = await resolve(proof.inverse,origin:origin,binding:binding,onset:onset,until:until)
            guard current(), active(origin,binding,onset), ContinuousClock.now < until else { return false }
            guard let result else { stable = 0; continue }
            guard result == proof.branch else { return false }
            stable += 1
            if stable == 2 { return true }
        }
        return false
    }

    static func check() {
        for name in ["Sidebar","Toolbar","Status Bar","Path Bar","Tab Bar"] {
            let show = ["View","Show " + name], hide = ["View","Hide " + name]
            precondition(inverse(of:show) == hide && inverse(of:hide) == show)
        }
        for path in [[],["View"],["File","Show Sidebar"],["View","Show Sidebar","Send"],
                     ["View","Show Sidebar…"],["View","Zoom In"],["File","Export"],["View","Hide Tab Bar "]] {
            precondition(inverse(of:path) == nil)
        }
    }
}
