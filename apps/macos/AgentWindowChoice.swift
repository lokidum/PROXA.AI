import AppKit
import Carbon

/// The window ordinal is one-based, front to back within the current app.
/// A complete one-to-one match is required. No window titles are read.
@MainActor enum AgentWindowChoice {
    fileprivate struct Entry:Equatable {
        let window:ScreenBinding.Window
        let handle:AXUIElement
    }

    @MainActor final class Proof {
        fileprivate let origin:AppIdentity
        fileprivate let binding:ScreenBinding
        fileprivate let onset:GuideOnset
        fileprivate let entries:[Entry]
        fileprivate let index:Int
        fileprivate let deadline = ContinuousClock.now.advanced(by:.seconds(8))
        fileprivate var consumed = false

        fileprivate init(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset,
                         _ entries:[Entry],_ index:Int) {
            self.origin = origin
            self.binding = binding
            self.onset = onset
            self.entries = entries
            self.index = index
        }
    }

    private static let limit = 12

    private static func ordinal(_ op:AgentStep.Op,_ args:[AgentStep.Argument],count:Int) -> Int? {
        guard (2...limit).contains(count) else { return nil }
        if op == .nextWindow && args.isEmpty { return 1 }
        guard op == .chooseWindow, args.count == 1, case .number(let n) = args.first,
              (2...count).contains(n) else { return nil }
        return n - 1
    }

    /// AXWindows has no reliable stacking order. Require unique, exact bounds
    /// for every window instead of guessing when windows overlap perfectly.
    private static func mapping(_ frames:[CGRect],_ stack:[ScreenBinding.Window]) -> [Int]? {
        guard (2...limit).contains(stack.count), stack.count == frames.count,
              Set(stack.map(\.id)).count == stack.count else { return nil }
        var order = [Int]()
        for item in stack {
            guard item.id != 0, let position = frames.firstIndex(of:item.bounds),
                  !order.contains(position) else { return nil }
            order.append(position)
        }
        return order
    }

    private static func stack(_ origin:AppIdentity,_ binding:ScreenBinding) -> [ScreenBinding.Window]? {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]] else { return nil }
        var result = [ScreenBinding.Window]()
        for row in rows {
            guard let pid = row[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            if pid != origin.pid { continue }
            guard let layer = row[kCGWindowLayer as String] as? Int else { return nil }
            if layer != 0 { continue }
            guard result.count < limit, let alpha = row[kCGWindowAlpha as String] as? Double,
                  alpha > 0, alpha <= 1, let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let raw = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation:raw) else { return nil }
            let window = ScreenBinding.Window(id:id,bounds:bounds)
            guard ScreenBinding(window:window,displays:binding.displays,pointer:.zero,visible:false) != nil
            else { return nil }
            result.append(window)
        }
        return result
    }

    private static func ready(_ origin:AppIdentity,_ binding:ScreenBinding) -> Bool {
        !Task.isCancelled && origin.pid > 0 && origin.pid != getpid() &&
        LearningScreen.allowed(origin) && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
        MacWorkspace().active == origin && ScreenBinding.currentDisplays() == binding.displays &&
        NSEvent.pressedMouseButtons == 0 &&
        NSEvent.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty
    }

    private static func sample(_ origin:AppIdentity,_ binding:ScreenBinding) -> [Entry]? {
        guard ready(origin,binding), let windows = stack(origin,binding),
              (2...limit).contains(windows.count) else { return nil }
        let app = AXUIElementCreateApplication(origin.pid)
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(60)),timeout:0.006)
        do {
            let pair = try tree.focused()
            let nodes = try tree.elements(app,key:"AXWindows",limit:limit)
            guard nodes.count == windows.count, Set(nodes).count == nodes.count,
                  try tree.owned(pair.focus), let role = try tree.text(pair.focus,"AXRole"),
                  !role.contains("Secure"), try tree.text(pair.focus,"AXSubrole")?.contains("Secure") != true,
                  try tree.related(app,"AXMainWindow") == pair.window else { return nil }
            var frames = [CGRect]()
            for node in nodes {
                guard try tree.owned(node), try tree.parent(node) == app,
                      try tree.text(node,"AXRole") == "AXWindow",
                      try tree.text(node,"AXSubrole") == "AXStandardWindow",
                      try tree.containerEnabled(node), try tree.sheetFree(node),
                      try !tree.flag(node,"AXPrivateBrowsing"), try !tree.flag(node,"AXIncognito"),
                      try !tree.flag(node,"AXModal"), try !tree.flag(node,"AXBusy"),
                      try !tree.flag(node,"AXMinimized"), try !tree.flag(node,"AXHidden"),
                      try !tree.flag(node,"AXFullScreen"), let frame = try tree.frame(node) else { return nil }
                frames.append(frame)
            }
            guard let order = mapping(frames,windows), nodes[order[0]] == pair.window,
                  try tree.elements(app,key:"AXWindows",limit:limit) == nodes,
                  try tree.focused() == pair, stack(origin,binding) == windows,
                  ContinuousClock.now < tree.deadline, ready(origin,binding) else { return nil }
            return windows.indices.map { Entry(window:windows[$0],handle:nodes[order[$0]]) }
        } catch { return nil }
    }

    static func prepare(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) -> Proof? {
        guard step.op == .nextWindow || step.op == .chooseWindow,
              onset.pid == origin.pid, onset.focus.area == nil, onset.current(origin),
              let entries = sample(origin,binding), entries.first?.window == binding.window,
              entries.first?.handle == onset.focus.window,
              let index = ordinal(step.op,step.arguments,count:entries.count),
              binding.isCurrent(for:origin.pid), onset.current(origin) else { return nil }
        return Proof(origin,binding,onset,entries,index)
    }

    /// The window this step would raise, read from the same window list and
    /// ordinal that `prepare` uses. Used only to name the plan loop's transit
    /// target: it grants nothing, and a list that changes before `prepare`
    /// gives a different window, so the transit check then fails closed.
    static func expected(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding) -> ScreenBinding.Window? {
        guard step.op == .nextWindow || step.op == .chooseWindow, ready(origin,binding),
              let windows = stack(origin,binding), windows.first == binding.window,
              let index = ordinal(step.op,step.arguments,count:windows.count) else { return nil }
        return windows[index]
    }

    /// nil means no dispatch. A timeout may be a late success, so never
    /// issue a second raise or send a generic window-switch shortcut.
    static func perform(_ proof:Proof,current:@MainActor () -> Bool) async -> Bool? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let origin = proof.origin, binding = proof.binding
        let target = proof.entries[proof.index]
        func valid() -> Bool {
            current() && ready(origin,binding) && ContinuousClock.now < proof.deadline
        }
        var actions:CFArray?
        guard valid(), AXUIElementSetMessagingTimeout(target.handle,0.008) == .success,
              AXUIElementCopyActionNames(target.handle,&actions) == .success,
              (actions as? [String])?.contains(kAXRaiseAction as String) == true,
              sample(origin,binding) == proof.entries, proof.onset.current(origin),
              binding.isCurrent(for:origin.pid), valid() else { return nil }
        let status = AXUIElementPerformAction(target.handle,kAXRaiseAction as CFString)
        guard status == .success || status == .cannotComplete else { return false }
        var expected = proof.entries
        expected.remove(at:proof.index)
        expected.insert(target,at:0)
        for delay in [140,100] {
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return false }
            guard valid(), sample(origin,binding) == expected, valid() else { return false }
        }
        return true
    }

    static func check() {
        precondition(ordinal(.nextWindow,[],count:2) == 1)
        precondition(ordinal(.chooseWindow,[.number(3)],count:3) == 2)
        for n in [0,1,4] { precondition(ordinal(.chooseWindow,[.number(n)],count:3) == nil) }
        for n in [0,1,limit+1] { precondition(ordinal(.nextWindow,[],count:n) == nil) }
        let a = ScreenBinding.Window(id:3,bounds:CGRect(x:-650,y:100,width:600,height:300))
        let b = ScreenBinding.Window(id:4,bounds:CGRect(x:60,y:80,width:400,height:300))
        precondition(mapping([b.bounds,a.bounds],[a,b]) == [1,0])
        precondition(mapping([a.bounds,b.bounds],[a,a]) == nil)
        precondition(mapping([a.bounds,a.bounds],[a,b]) == nil)
        precondition(mapping([a.bounds,b.bounds],[a]) == nil)
    }
}
