import AppKit
import Carbon

/// Read-only discovery. Paths identify child slots, never action targets.
protocol SnapshotTree: BrowserManual.ToolbarTree where Node: Hashable {
    func standardZoom(_ node:Node,window:Node) throws -> Bool
    func childCount(_ node: Node) throws -> Int
    func page(_ node: Node, offset: Int, count: Int) throws -> [Node]
}

extension SnapshotTree {
    func standardZoom(_ node:Node,window:Node) throws -> Bool { false }
}

extension BrowserManual.LiveTree: SnapshotTree {
    func standardZoom(_ node:Node,window:Node) throws -> Bool {
        try related(window,"AXZoomButton") == node || related(window,"AXFullScreenButton") == node
    }

    func childCount(_ node: Node) throws -> Int {
        try prepare(node)
        var count = 0
        switch AXUIElementGetAttributeValueCount(node, "AXChildren" as CFString, &count) {
        case .success: return count
        case .attributeUnsupported, .noValue: return 0
        case .cannotComplete: throw BrowserManual.ReadTimeout()
        default: throw BrowserManual.Failure.rejected
        }
    }

    func page(_ node: Node, offset: Int, count: Int) throws -> [Node] {
        guard offset >= 0, (1...32).contains(count) else { throw BrowserManual.Failure.rejected }
        try prepare(node)
        var children: CFArray?
        let status = AXUIElementCopyAttributeValues(node, "AXChildren" as CFString, offset, count, &children)
        if status == .cannotComplete { throw BrowserManual.ReadTimeout() }
        guard status == .success, let children, CFArrayGetCount(children) == count else { return [] }
        return try (children as [AnyObject]).map { value in
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { throw BrowserManual.Failure.rejected }
            return value as! Node
        }
    }
}

enum SnapshotReader {
    private static let roles: [String:ScreenSnapshot.Role] = [
        "AXButton":.button, "AXMenuButton":.menuButton, "AXCheckBox":.checkbox,
        "AXRadioButton":.radio, "AXTab":.tab, "AXPopUpButton":.popup, "AXSlider":.slider,
        "AXTextField":.field, "AXTextArea":.field, "AXComboBox":.field, "AXSearchField":.field,
        "AXLink":.link, "AXRow":.row, "AXScrollArea":.scrollArea
    ]
    private static let containers: Set<String> = [
        "AXGroup", "AXToolbar", "AXSplitGroup", "AXRadioGroup", "AXTabGroup", "AXLayoutArea",
        "AXScrollArea", "AXList", "AXTable", "AXOutline", "AXGrid", "AXBrowser"
    ]
    /// Every app in the private-window browser table, by bundle or prefix (core/PrivateWindow.swift): Chrome and its
    /// channels, Safari and its web apps, Firefox, Edge, Brave, Arc, the privacy browsers and the AI browsers. The
    /// native snapshot never reads them; any other app showing a web area is refused by the shared gate in `scope`.
    private static func browser(_ bundle: String) -> Bool { PrivateWindow.isBrowser(bundle) }

    private static func native<T:SnapshotTree>(_ tree:T, _ node:T.Node) throws -> String? {
        guard try tree.owned(node), let role = try tree.text(node,"AXRole"), !role.isEmpty,
              !role.contains("Secure"), !role.contains("Web"), !role.contains("Dialog"),
              role != "AXSheet", role != "AXDocument", role != "AXHTMLContent",
              try tree.text(node,"AXDOMTag") == nil, try !tree.flag(node,"AXModal") else { return nil }
        let subrole = try tree.text(node,"AXSubrole") ?? ""
        guard !subrole.contains("Secure"), !subrole.contains("Web"), !subrole.contains("Dialog") else { return nil }
        return role
    }

    /// Prove native focus even when the budget runs out before reaching the focused node.
    private static func scope<T:SnapshotTree>(_ tree:T, bounds:CGRect) throws -> (window:T.Node, focus:T.Node)? {
        try Task.checkCancellation()
        let pair = try tree.focused()
        guard try native(tree,pair.window) == "AXWindow",
              try tree.text(pair.window,"AXSubrole") == "AXStandardWindow",
              try tree.frame(pair.window)?.integral == bounds.integral,
              try !tree.flag(pair.window,"AXMinimized"), try !tree.flag(pair.window,"AXHidden"),
              BrowserManual.mayRead(tree,window:pair.window)
        else { return nil }
        var cursor = pair.focus
        var seen = Set<T.Node>()
        while cursor != pair.window {
            guard seen.count < 32, seen.insert(cursor).inserted,
                  let role = try native(tree,cursor), role != "AXWindow",
                  try !tree.flag(cursor,"AXHidden"), let parent = try tree.parent(cursor) else { return nil }
            cursor = parent
        }
        return pair
    }

    /// `role` lets a tab named Archive read as a place, not the Archive action (`RiskTier.label(_:role:)`).
    static func controlName<T:SnapshotTree>(_ tree:T,_ node:T.Node,role:String? = nil) throws -> (String,RiskTier) {
        let names = try ["AXTitle","AXDescription","AXHelp"].map { try tree.text(node,$0) ?? "" }
        let preferred = names[0].isEmpty ? names[1] : names[0]
        return (ScreenSnapshot.mask(preferred),names.map { RiskTier.label($0,role:role) }.max() ?? .blocked)
    }

    private static func label<T:SnapshotTree>(_ tree:T, _ node:T.Node, role:ScreenSnapshot.Role) throws -> (String,RiskTier) {
        switch role {
        case .button, .menuButton, .checkbox, .radio, .tab, .popup:
            guard try !tree.flag(node,"AXEditable") else { return ("",.consequential) }
            return try controlName(tree,node,role:role.rawValue)
        case .slider where ExperimentalFlags.effective(AgentWide.flag):
            // A slider's name only matters to a drag (core/AgentPointer.swift), so it is read only with the agent loop and wide keys both on (the wide key needs the loop).
            return try controlName(tree,node)
        default: return ("",.read)
        }
    }

    static func read<T:SnapshotTree>(_ tree:T, origin:AppIdentity, window:ScreenBinding.Window,
                                     limit:Int = 1024, menus:[ScreenSnapshot.Element]? = [],
                                     deadline:ContinuousClock.Instant = .now.advanced(by:.milliseconds(650)),
                                     expected:BrowserManual.GuideFocus<T.Node>? = nil) throws -> ScreenSnapshot? {
        let started = ContinuousClock.now
        let end = min(deadline,started.advanced(by:.milliseconds(650)))
        let cutoff = end.advanced(by:.milliseconds(-85))
        let wideRoles = ExperimentalFlags.effective(AgentWide.flag)
        guard origin.pid > 0, !DirectControl.isProtected(origin.bundle),
              !browser(origin.bundle), window.id != 0,
              !window.bounds.isEmpty, !window.bounds.isInfinite, started < end,
              let root = try scope(tree,bounds:window.bounds) else { return nil }
        if let expected {
            guard expected.window == root.window, expected.focus == root.focus, expected.area == nil else { return nil }
        }
        let enabled = try tree.containerEnabled(root.window) && !tree.flag(root.window,"AXBusy")
        var pending = [(root.window,[Int](),window.bounds,enabled)]
        var cursor = 0
        var seen: Set<T.Node> = [root.window]
        var remaining = min(4096,max(0,limit))
        var entries = menus ?? []
        var partial = menus == nil
        do {
            traversal: while cursor < pending.count {
                try Task.checkCancellation()
                guard ContinuousClock.now < cutoff else { partial = true; break }
                let (parent,path,clip,parentEnabled) = pending[cursor]
                cursor += 1
                let count = try tree.childCount(parent)
                guard count >= 0 else { return nil }
                if path.count >= 32 {
                    if count > 0 { partial = true }
                    continue
                }
                var offset = 0
                while offset < count {
                    try Task.checkCancellation()
                    guard remaining > 0, ContinuousClock.now < cutoff else { partial = true; break traversal }
                    let size = min(32,count-offset,remaining)
                    let page = try tree.page(parent,offset:offset,count:size)
                    guard page.count == size else { partial = true; break traversal }
                    remaining -= size
                    for (index,child) in page.enumerated() {
                        try Task.checkCancellation()
                        guard ContinuousClock.now < cutoff else { partial = true; break traversal }
                        guard seen.insert(child).inserted else { partial = true; continue }
                        guard let name = try native(tree,child), name != "AXWindow",
                              try tree.parent(child) == parent else { return nil }
                        if try tree.flag(child,"AXHidden") { continue }
                        // The green title-bar control owns a system tiling menu.
                        // Leave it to the dedicated window adapter. Do not infer
                        // this from a label or a claimed subrole alone.
                        if parent == root.window, name == "AXButton",
                           try tree.text(child,"AXSubrole") == "AXFullScreenButton",
                           try tree.standardZoom(child,window:root.window) { continue }
                        let branch = containers.contains(name)
                        // A disclosure triangle enters the inventory only with proxa.agent.act.wide on.
                        let role = roles[name] ?? (name == "AXDisclosureTriangle" && wideRoles ? .button : nil)
                        guard branch || role != nil else {
                            if try tree.childCount(child) > 0 { partial = true }
                            continue
                        }
                        guard let frame = try tree.frame(child), frame.width > 0, frame.height > 0,
                              frame.minX.isFinite, frame.minY.isFinite, frame.maxX.isFinite, frame.maxY.isFinite,
                              frame.intersects(clip) else { partial = true; continue }
                        let location = path + [offset + index]
                        let enabled = try parentEnabled && !tree.flag(child,"AXBusy")
                        if let role {
                            let active = try enabled && tree.flag(child,"AXEnabled")
                            let name = try label(tree,child,role:role)
                            entries.append(.init(role:role,label:name.0,enabled:active,
                                focused:child == root.focus,frame:frame,source:.ax,path:location,labelRisk:name.1))
                        }
                        if !branch, try tree.childCount(child) > 0 { partial = true }
                        if branch {
                            let childEnabled = try enabled && tree.containerEnabled(child)
                            pending.append((child,location,clip.intersection(frame),childEnabled))
                        }
                    }
                    offset += size
                }
            }
        } catch is BrowserManual.UnavailableAttribute {
            // Finder may return kAXErrorFailure for a child attribute. Stop the
            // walk and retain only completed entries. Root and focus must still
            // be proven below. An incomplete inventory cannot authorise writes.
            partial = true
        } catch is BrowserManual.ReadTimeout {
            partial = true
        }
        try Task.checkCancellation()
        guard ContinuousClock.now < end, let last = try scope(tree,bounds:window.bounds),
              last.window == root.window, last.focus == root.focus else { return nil }
        let result = ScreenSnapshot(app:origin.name ?? "Application",bundle:origin.bundle,pid:origin.pid,
                                    window:window,candidates:entries,partial:partial,takenAt:started)
        try Task.checkCancellation()
        return ContinuousClock.now < end ? result : nil
    }

    /// Moving a native window does not require inspecting its document,
    /// overflowing lists or child controls. Never use this for a target ID.
    /// `viewOnly` is set only for a fixed spoken command that changes nothing. It asks for the window frame alone,
    /// never the controls, so an app Proxa will not read (Mail, Notes) is never read for it.
    @MainActor static func forAction(_ op:AgentStep.Op,origin:AppIdentity,binding:ScreenBinding,
                                     onset:GuideOnset,viewOnly:Bool = false,webDialog:Bool = false) async -> ScreenSnapshot? {
        // A dialog step is a press on a Chrome page and nothing else.
        if webDialog { return op == .press && !viewOnly ? await read(origin,binding:binding,onset:onset,webDialog:true) : nil }
        guard op.usesWindowFrame || viewOnly, onset.focus.area == nil,
              !browser(origin.bundle) else {
            return await read(origin,binding:binding,onset:onset)
        }
        let start = ContinuousClock.now
        guard origin.pid != getpid(), onset.pid == origin.pid, !Task.isCancelled,
              LearningScreen.allowed(origin,viewOnly:viewOnly),
              LearningScreen.resourceApp(origin.pid,viewOnly:viewOnly) != nil,
              binding.isCurrent(for:origin.pid), onset.current(origin) else { return nil }
        let worker = Task.detached(priority:.userInitiated) {
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:start.advanced(by:.milliseconds(220)),timeout:0.012)
            guard try onset.matches(tree),let pair = try scope(tree,bounds:binding.window.bounds),
                  pair.window == onset.focus.window, pair.focus == onset.focus.focus,
                  try tree.sheetFree(pair.window),try tree.containerEnabled(pair.window),
                  try !tree.flag(pair.window,"AXBusy"),try onset.matches(tree) else { return false }
            return true
        }
        let verified = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        guard verified == true, !Task.isCancelled, binding.isCurrent(for:origin.pid),onset.current(origin),
              ContinuousClock.now < start.advanced(by:.milliseconds(250)) else { return nil }
        return ScreenSnapshot(app:origin.name ?? "Application",bundle:origin.bundle,pid:origin.pid,
                              window:binding.window,candidates:[],partial:false,takenAt:start,windowOnly:true)
    }

    /// `webDialog` reads only the controls inside the one dialog of a Chrome page, for a bundled recipe's dialog step
    /// (core/PackWebDialog.swift). Every other caller leaves it off, so a dialog refuses as it always did.
    @MainActor static func read(_ origin:AppIdentity, binding:ScreenBinding, onset:GuideOnset,
                                webDialog:Bool = false) async -> ScreenSnapshot? {
        if webDialog {
            guard origin.bundle == SafariWeb.chromeBundle else { return nil }
            return await SnapshotWeb.read(origin,binding:binding,onset:onset,dialogs:true)
        }
        if origin.bundle == "com.google.Chrome" || (origin.bundle == SafariWeb.bundle && SafariWeb.on) {
            return await SnapshotWeb.read(origin,binding:binding,onset:onset)
        }
        let end = ContinuousClock.now.advanced(by:.milliseconds(650))
        func current() -> Bool {
            !Task.isCancelled && origin.pid != getpid() && onset.pid == origin.pid && onset.focus.area == nil &&
            LearningScreen.allowed(origin) && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
            MacWorkspace().active == origin && LearningScreen.resourceApp(origin.pid) != nil &&
            binding.isCurrent(for:origin.pid) && ContinuousClock.now < end
        }
        guard current(), !browser(origin.bundle) else { return nil }
        let worker = Task.detached(priority:.userInitiated) { () throws -> ScreenSnapshot? in
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:end,timeout:0.009,classifyTimeouts:true)
            guard try onset.matches(tree), try tree.sheetFree(onset.focus.window) else { return nil }
            let menus:[ScreenSnapshot.Element]?
            do { menus = try SnapshotMenu.top(tree) }
            catch is BrowserManual.UnavailableAttribute { menus = nil }
            catch is BrowserManual.ReadTimeout { menus = nil }
            guard
                  let snapshot = try read(tree,origin:origin,window:binding.window,menus:menus,deadline:end,expected:onset.focus),
                  try tree.sheetFree(onset.focus.window), try onset.matches(tree),
                  ContinuousClock.now < end else { return nil }
            return snapshot
        }
        let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        return current() ? result : nil
    }
}
