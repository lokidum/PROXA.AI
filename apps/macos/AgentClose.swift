import AppKit
import Carbon

/// Only the close button of the reviewed Finder folder may be pressed.
/// There is no shortcut fallback and no dismissal of a subsequent dialog.
@MainActor enum AgentClose {
    fileprivate struct Evidence:Equatable {
        let button:AXUIElement
        let frame:CGRect
        let windows:Set<AXUIElement>
        let folder:Data?
    }

    @MainActor final class Proof {
        fileprivate let origin:AppIdentity
        fileprivate let binding:ScreenBinding
        fileprivate let onset:GuideOnset
        fileprivate let evidence:Evidence
        fileprivate let deadline = ContinuousClock.now.advanced(by:.seconds(8))
        fileprivate var consumed = false
        var detail:String {
            evidence.folder == nil ? "The disposable Proxa test window" :
                "The front Finder folder window. Closing it does not delete files."
        }
        fileprivate init(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset,_ evidence:Evidence) {
            self.origin = origin
            self.binding = binding
            self.onset = onset
            self.evidence = evidence
        }
    }

    private static func fixture(_ origin:AppIdentity) -> Bool {
        #if DEBUG
        let args = CommandLine.arguments
        guard args.count == 4, args[1] == "--agent-action-check", Int32(args[2]) == origin.pid,
              origin.bundle == "co.nunik.proxa.controlfixture", origin.path == args[3],
              origin.path.range(of:#"^/private/tmp/proxa-controls\.[A-Za-z0-9]{6}/ControlFixture\.app$"#,
                                options:.regularExpression) == origin.path.startIndex..<origin.path.endIndex else { return false }
        return URL(fileURLWithPath:origin.path).resolvingSymlinksInPath().path == origin.path
        #else
        return false
        #endif
    }

    /// File URL evidence stays in memory. Never resolve links, read the
    /// directory or disclose a window title to the planner.
    private static func folder(_ value:String) -> Data? {
        guard value.utf8.count <= 4096, let parts = URLComponents(string:value,encodingInvalidCharacters:false),
              parts.scheme == "file", ["","localhost"].contains(parts.host ?? ""),
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.fragment == nil, parts.query == nil, parts.path.hasPrefix("/"),
              !parts.path.hasPrefix("//"), parts.path.hasSuffix("/"),
              !parts.path.split(separator:"/").contains(where:{ $0 == "." || $0 == ".." }),
              let decoded = parts.percentEncodedPath.removingPercentEncoding, decoded.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        return Data(value.utf8)
    }

    private static func active(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset) -> Bool {
        !Task.isCancelled && onset.pid == origin.pid && origin.pid > 0 && origin.pid != getpid() &&
        onset.focus.area == nil && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
        MacWorkspace().active == origin && binding.isCurrent(for:origin.pid) &&
        NSEvent.pressedMouseButtons == 0 &&
        NSEvent.modifierFlags.intersection([.option,.command,.control,.shift]).isEmpty
    }

    /// A missing AXWindows value is not proof of an empty list after close.
    private static func windows(_ tree:BrowserManual.LiveTree) throws -> Set<AXUIElement>? {
        let app = AXUIElementCreateApplication(tree.pid)
        try tree.prepare(app)
        var count = 0
        guard AXUIElementGetAttributeValueCount(app,kAXWindowsAttribute as CFString,&count) == .success,
              (0...32).contains(count) else { return nil }
        let nodes = try tree.elements(app,key:"AXWindows",limit:32)
        guard nodes.count == count, Set(nodes).count == count else { return nil }
        for node in nodes {
            guard try tree.owned(node), try tree.text(node,"AXRole") == "AXWindow",
                  try !tree.flag(node,"AXModal"), try tree.sheetFree(node) else { return nil }
        }
        try tree.prepare(app)
        var end = 0
        guard AXUIElementGetAttributeValueCount(app,kAXWindowsAttribute as CFString,&end) == .success,
              end == count else { return nil }
        return Set(nodes)
    }

    private static func singleTab(_ tree:BrowserManual.LiveTree,_ window:AXUIElement) throws -> Bool {
        let children = try tree.elements(window,key:"AXChildren",limit:64)
        let groups = try children.filter { try tree.text($0,"AXRole") == "AXTabGroup" }
        guard groups.count == 1, let group = groups.first, try tree.owned(group),
              try tree.parent(group) == window else { return false }
        let tabs = try tree.elements(group,key:"AXTabs",limit:1)
        return try tabs.count == 1 && tree.owned(tabs[0]) && tree.parent(tabs[0]) == group
    }

    private static func inspect(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset) -> Evidence? {
        guard active(origin,binding,onset) else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(80)),timeout:0.006)
        let window = onset.focus.window
        let app = AXUIElementCreateApplication(origin.pid)
        do {
            guard try onset.matches(tree), try tree.related(app,"AXMainWindow") == window,
                  let list = try windows(tree), list.contains(window), try tree.parent(window) == app,
                  try tree.frame(window) == binding.window.bounds, try tree.text(window,"AXSubrole") == "AXStandardWindow",
                  try !tree.flag(window,"AXHidden"), try !tree.flag(window,"AXBusy"),
                  try !tree.flag(window,"AXFullScreen"), try !tree.flag(window,"AXEdited"),
                  try tree.containerEnabled(window), try tree.elements(window,key:"AXTabs",limit:1).count <= 1
            else { return nil }
            let stamp:Data?
            if origin.name == "Finder" {
                guard try singleTab(tree,window), let raw = try tree.text(window,"AXDocument"), let folder = folder(raw) else { return nil }
                #if DEBUG
                // Live checks must never close a personal Finder window.
                guard let path = URL(string:raw)?.path,
                      path.range(of:#"^/(private/)?tmp/proxa-finder\.[A-Za-z0-9]{6}$"#,
                                 options:.regularExpression) == path.startIndex..<path.endIndex else { return nil }
                #endif
                stamp = folder
            } else {
                guard fixture(origin), list.count == 1, try tree.attribute(window,"AXDocument") == nil,
                      try tree.text(window,"AXTitle") == "Proxa control test" else { return nil }
                stamp = nil
            }
            guard let button = try tree.related(window,"AXCloseButton"), try tree.owned(button),
                  try tree.parent(button) == window, try tree.text(button,"AXRole") == "AXButton",
                  try tree.text(button,"AXSubrole") == "AXCloseButton", try tree.flag(button,"AXEnabled"),
                  try !tree.flag(button,"AXHidden"), try !tree.flag(button,"AXBusy"),
                  let rect = try tree.frame(button), WindowNumbers.validFrame(rect),
                  binding.window.bounds.contains(rect) else { return nil }
            let centre = CGPoint(x:rect.midX,y:rect.midY)
            var actions:CFArray?
            try tree.prepare(button)
            guard AXUIElementCopyActionNames(button,&actions) == .success,
                  (actions as? [String])?.contains(kAXPressAction as String) == true,
                  PointerOcclusion.current().target(centre,pid:origin.pid)?.id == binding.window.id,
                  try onset.matches(tree), try tree.sheetFree(window),
                  try tree.related(window,"AXCloseButton") == button, try tree.frame(button) == rect else { return nil }
            if let stamp {
                guard try singleTab(tree,window), let final = try tree.text(window,"AXDocument"), folder(final) == stamp else { return nil }
            }
            var hit:AXUIElement?
            try tree.prepare(app)
            guard AXUIElementCopyElementAtPosition(app,Float(centre.x),Float(centre.y),&hit) == .success,
                  hit == button, active(origin,binding,onset), ContinuousClock.now < tree.deadline else { return nil }
            return Evidence(button:button,frame:rect,windows:list,folder:stamp)
        } catch { return nil }
    }

    static func prepare(_ step:AgentStep,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) async -> Proof? {
        guard step.op == .closeWindow, step.arguments.isEmpty, active(origin,binding,onset) else { return nil }
        if origin.name == "Finder" {
            guard await Task.detached(priority:.userInitiated,operation:{ EditorControls.signedSystemApp(origin) }).value
            else { return nil }
        } else if !fixture(origin) { return nil }
        guard let evidence = inspect(origin,binding,onset) else { return nil }
        return Proof(origin,binding,onset,evidence)
    }

    private static func disappeared<T:Hashable>(_ original:Set<T>,_ target:T,_ remaining:Set<T>,
                                                 serverContains:Bool) -> Bool {
        original.contains(target) && !serverContains && original.subtracting([target]) == remaining
    }

    private static func closed(_ proof:Proof) -> Bool {
        let pid = proof.origin.pid
        guard let app = NSRunningApplication(processIdentifier:pid), MacWorkspace.identity(app) == proof.origin,
              let rows = CGWindowListCopyWindowInfo(.optionAll,kCGNullWindowID) as? [[String:Any]],
              !rows.isEmpty, rows.allSatisfy({ $0[kCGWindowNumber as String] is CGWindowID }) else { return false }
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(60)),timeout:0.006)
        guard let remaining = try? windows(tree), ContinuousClock.now < tree.deadline else { return false }
        return disappeared(proof.evidence.windows,proof.onset.focus.window,remaining,
            serverContains:rows.contains { ($0[kCGWindowNumber as String] as? CGWindowID) == proof.binding.window.id })
    }

    static func perform(_ proof:Proof,reviewed:Bool,current:@MainActor () -> Bool,
                        live:@MainActor () -> Bool) async -> Bool? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        func allowed() -> Bool {
            !Task.isCancelled && live() && ContinuousClock.now < proof.deadline &&
            AXIsProcessTrusted() && !IsSecureEventInputEnabled() && ScreenBinding.currentDisplays() == proof.binding.displays
        }
        guard reviewed, current(), allowed(), inspect(proof.origin,proof.binding,proof.onset) == proof.evidence,
              current(), allowed(), active(proof.origin,proof.binding,proof.onset) else { return nil }
        let result = AXUIElementPerformAction(proof.evidence.button,kAXPressAction as CFString)
        guard result == .success || result == .cannotComplete else { return false }
        var consecutive = 0
        for delay in [120,160,240,320] {
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return false }
            guard allowed() else { return false }
            consecutive = closed(proof) ? consecutive+1 : 0
            if consecutive == 2 { return allowed() }
        }
        return false
    }

    static func check() {
        precondition(folder("file:///Users/Example/Documents/") != nil)
        for value in ["file:///Users/Example/report.txt","file://server/share/","https://example.org/",
                      "file:///Users/../","file:///Users/?token=secret","file:///Users/%00/"] {
            precondition(folder(value) == nil)
        }
        let original:Set<Int> = [2,3]
        precondition(disappeared(original,2,[3],serverContains:false))
        precondition(!disappeared(original,2,[3],serverContains:true))
        precondition(!disappeared(original,2,[2],serverContains:false))
        precondition(!disappeared(original,2,[],serverContains:false))
        precondition(!disappeared(original,2,[3,4],serverContains:false))
        precondition(!disappeared(original,4,original,serverContains:false))
    }
}
