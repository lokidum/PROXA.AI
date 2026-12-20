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
        fileprivate let inverse:[String]
        fileprivate let branch:Branch
        fileprivate let deadline:ContinuousClock.Instant
        fileprivate var consumed = false

        fileprivate init(step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                         inverse:[String],branch:Branch,deadline:ContinuousClock.Instant) {
            self.step = step
            self.origin = origin
            self.binding = binding
            self.onset = onset
            self.inverse = inverse
            self.branch = branch
            self.deadline = deadline
            detail = ([origin.name ?? "Current app"] + step.path).joined(separator:" › ")
        }
    }

    private static func inverse(of path:[String]) -> [String]? {
        guard path.count == 2, path.first == "View" else { return nil }
        for name in ["Sidebar","Toolbar","Status Bar","Path Bar","Tab Bar"] {
            if path[1] == "Show " + name { return ["View","Hide " + name] }
            if path[1] == "Hide " + name { return ["View","Show " + name] }
        }
        return nil
    }

    private static func active(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset) -> Bool {
        !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
        origin.pid > 0 && origin.pid != getpid() && origin.pid == onset.pid &&
        onset.focus.area == nil && origin.name != nil && origin.name != "Safari" &&
        LearningScreen.allowed(origin) && MacWorkspace().active == origin &&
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

    private static func resolve(_ path:[String],origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                                until deadline:ContinuousClock.Instant) async -> Branch? {
        guard active(origin,binding,onset), ContinuousClock.now < deadline else { return nil }
        let end = min(deadline,ContinuousClock.now.advanced(by:.milliseconds(480)))
        let worker = Task.detached(priority:.userInitiated) { () throws -> Branch? in
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:end,timeout:0.008)
            guard !Task.isCancelled, EditorControls.signedSystemApp(origin), try onset.matches(tree),
                  let item = try SnapshotMenu.resolve(tree,path:path) else { return nil }
            return try branch(tree,item:item,onset:onset,bounds:binding.window.bounds,path:path)
        }
        let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        guard active(origin,binding,onset), ContinuousClock.now < end else { return nil }
        return result
    }

    static func prepare(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) async -> Proof? {
        let expiry = ContinuousClock.now.advanced(by:.seconds(8))
        guard step.op == .menu, let inverse = inverse(of:step.path),
              let branch = await resolve(step.path,origin:origin,binding:binding,onset:onset,until:expiry) else { return nil }
        return Proof(step:step,origin:origin,binding:binding,onset:onset,inverse:inverse,branch:branch,deadline:expiry)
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
