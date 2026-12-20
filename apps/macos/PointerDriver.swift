import Cocoa
import Carbon

/// Only an approved, short-lived plan can hold the shared Mac mouse button.
/// All public points use AppKit screen coordinates. Quartz flips the Y axis.
@MainActor final class PointerDriver {
    struct SpeechTargets {
        let pointer:PointerProof?
        let scroll:PointerProof?
    }

    enum Source {
        case spoken(PointerProof?)
        case resolved
    }

    struct Plan {
        let start: CGPoint
        let end: CGPoint?
        let name: String
        let pid: pid_t
        let deadline: TimeInterval
        fileprivate let id = UUID()
        fileprivate let app: AppIdentity
        fileprivate let window: Window
        fileprivate let top: CGFloat
        fileprivate let displays:[ScreenBinding.Display]
        fileprivate let source: AXUIElement
        fileprivate let destination: AXUIElement?
        fileprivate let highlight: HighlightedButton?
        fileprivate let proof:PointerProof?

        func matches(_ origin:AppIdentity, binding:ScreenBinding?, hit:AXUIElement?) -> Bool {
            app == origin && binding?.matches(window:.init(id:window.id,bounds:window.bounds),displays:displays) == true &&
                (hit.map { CFEqual(source,$0) } ?? true)
        }
    }

    fileprivate struct Window: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let bounds: CGRect
        let layer: Int
    }

    private var pending: UUID?
    private var operation: UUID?
    private var monitor: Any?
    private var release: (() -> Void)?
    private let marker = Int64.random(in: 1...Int64.max)
    var active: Bool { operation != nil }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func quartz(_ point: CGPoint, _ top: CGFloat) -> CGPoint {
        CGPoint(x:point.x,y:top - point.y)
    }

    private static func standardProcess(_ pid:pid_t) -> NSRunningApplication? {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              pid != getpid(), app.activationPolicy == .regular, app.isFinishedLaunching,
              let bundle = app.bundleIdentifier?.lowercased(),
              !["securityagent","systempreferences","passwords","keychain","loginwindow",
                "authorizationhost","coreauth","installer","systemsettings"].contains(where:bundle.contains),
              NSEvent.modifierFlags.intersection([.shift,.control,.option,.command]).isEmpty
        else { return nil }
        return app
    }

    /// Window metadata only. Ignore our click-through pointer, but never aim
    /// through another app's floating panel or a window from a different PID.
    private static func windows() -> [Window] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String:Any]] else { return [] }
        return list.compactMap { row in
            guard let pid = row[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let rect = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation:rect),
                  let layer = row[kCGWindowLayer as String] as? Int,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return Window(id:id,pid:pid,bounds:bounds,layer:layer)
        }
    }

    private static func target(_ point:CGPoint, in windows:[Window], pid:pid_t) -> Window? {
        guard let first = windows.first(where:{ $0.bounds.contains(point) }),
              first.pid == pid, first.layer == 0 else { return nil }
        return first
    }

    // Restrict both endpoints to ordinary controls in the focused standard window.
    private static func element(_ point:CGPoint, pid:pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.06)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success,
              let hit else { return nil }
        AXUIElementSetMessagingTimeout(hit,0.06)
        guard let role:String = attribute(hit,"AXRole"),
              !["AXSheet","AXDialog","AXSystemDialog","AXMenu","AXMenuItem"].contains(role),
              attribute(hit,"AXSubrole") as String? != "AXSecureTextField",
              let focused:AXUIElement = attribute(app,"AXFocusedWindow") else { return nil }
        AXUIElementSetMessagingTimeout(focused,0.06)
        let window: AXUIElement? = role == "AXWindow" ? hit : attribute(hit,"AXWindow")
        guard let window, CFEqual(window,focused),
              attribute(focused,"AXSubrole") as String? == "AXStandardWindow",
              attribute(focused,"AXModal") as Bool? != true,
              (attribute(focused,"AXSheets") as [AXUIElement]? ?? []).isEmpty else { return nil }
        return hit
    }

    /// A single deadline covers both possible points. No second chance
    /// to acquire a replacement control after the words arrive.
    func capture(_ screen:ScreenBinding, origin:AppIdentity, deadline:ContinuousClock.Instant) -> SpeechTargets? {
        guard !active, !DirectControl.isProtected(origin.bundle),
              ContinuousClock.now < deadline, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              NSEvent.pressedMouseButtons == 0 else { return nil }
        let windows = Self.windows()
        func read(_ point:CGPoint) -> PointerProof? {
            guard let window = Self.target(point,in:windows,pid:origin.pid),
                  window.id == screen.window.id, window.bounds == screen.window.bounds,
                  let proof = PointerProof.read(pid:origin.pid,point:point,deadline:deadline),
                  proof.bounds.integral == window.bounds.integral else { return nil }
            return proof
        }
        let pointer = screen.clickLocation.flatMap(read)
        let scroll = screen.clickLocation == screen.scrollLocation ? pointer : read(screen.scrollLocation)
        if let pointer, let scroll, !pointer.sameFocus(as:scroll) { return nil }
        return SpeechTargets(pointer:pointer,scroll:scroll)
    }

    func prepare(start:CGPoint,end:CGPoint?,pid:pid_t,source:Source,highlight:HighlightedButton? = nil) -> Plan? {
        pending = nil
        if case .spoken(nil) = source { return nil }
        let displays = ScreenBinding.currentDisplays()
        guard ScreenBinding.valid(displays), !active, NSEvent.pressedMouseButtons == 0, let app = Self.standardProcess(pid),
              let identity = MacWorkspace.identity(app), let name = app.localizedName,
              let top = displays.first?.frame.maxY,
              displays.contains(where:{ $0.visible.contains(start) && $0.visible.contains(end ?? start) })
        else { return nil }
        let a = Self.quartz(start,top), b = Self.quartz(end ?? start,top)
        let windows = Self.windows()
        guard let window = Self.target(a,in:windows,pid:pid),
              Self.target(b,in:windows,pid:pid) == window,
              let hit = Self.element(a,pid:pid) else { return nil }
        let proof:PointerProof?
        switch source {
        case .spoken(let original):
            guard let original, original.point == a, original.hit == hit,
                  original.bounds.integral == window.bounds.integral, original.current(pid:pid) else { return nil }
            proof = original
        case .resolved: proof = nil
        }
        if let highlight {
            guard end == nil, highlight.origin == identity, highlight.window == window.id,
                  CFEqual(highlight.binding.node,hit) else { return nil }
        }
        let destination = end == nil ? nil : Self.element(b,pid:pid)
        guard end == nil || (destination != nil && hypot(a.x-b.x,a.y-b.y) >= 4) else { return nil }
        let plan = Plan(start:start,end:end,name:name,pid:pid,deadline:now+15,app:identity,
                        window:window,top:top,displays:displays,source:hit,destination:destination,highlight:highlight,proof:proof)
        pending = plan.id
        return plan
    }

    private func valid(_ plan:Plan, point:CGPoint) -> Bool {
        guard now < plan.deadline, let app = Self.standardProcess(plan.pid),
              MacWorkspace.identity(app) == plan.app, ScreenBinding.currentDisplays() == plan.displays else { return false }
        let windows = Self.windows()
        return Self.target(point,in:windows,pid:plan.pid) == plan.window &&
            Self.target(Self.quartz(plan.end ?? plan.start,plan.top),in:windows,pid:plan.pid) == plan.window
    }

    /// Repeat the occlusion check after the final, potentially slow AX calls.
    func isCurrent(_ plan:Plan) -> Bool {
        pending == plan.id && !active && NSEvent.pressedMouseButtons == 0 &&
            plan.proof?.current(pid:plan.pid) != false && valid(plan,point:Self.quartz(plan.start,plan.top))
    }

    private func event(_ type:CGEventType, at point:CGPoint) -> CGEvent? {
        guard let event = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left) else { return nil }
        event.setIntegerValueField(.eventSourceUserData,value:marker)
        event.setIntegerValueField(.mouseEventClickState,value:1)
        event.flags = []
        return event
    }

    func perform(_ plan:Plan, completion:@escaping (Bool)->Void) {
        guard pending == plan.id, !active else { completion(false); return }
        pending = nil
        let a = Self.quartz(plan.start,plan.top), b = Self.quartz(plan.end ?? plan.start,plan.top)
        guard NSEvent.pressedMouseButtons == 0, valid(plan,point:a),
              let hit = Self.element(a,pid:plan.pid), CFEqual(hit,plan.source),
              let down = event(.leftMouseDown,at:a), let up = event(.leftMouseUp,at:a)
        else { completion(false); return }
        if let destination = plan.destination {
            guard let current = Self.element(b,pid:plan.pid), CFEqual(current,destination)
            else { completion(false); return }
        }
        // Approval can outlive a toolbar update, even when its AX handle is reused.
        guard plan.highlight?.current(hit) != false, plan.proof?.current(pid:plan.pid) != false,
              valid(plan,point:a), NSEvent.pressedMouseButtons == 0 else { completion(false); return }
        operation = plan.id
        if plan.end != nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching:[.mouseMoved,.leftMouseDown,.leftMouseDragged,
                .rightMouseDown,.otherMouseDown,.scrollWheel,.leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, self.operation == plan.id,
                          event.cgEvent?.getIntegerValueField(.eventSourceUserData) != self.marker else { return }
                    self.cancel()
                    completion(false)
                }
            }
            guard monitor != nil else { cancel(); completion(false); return }
        }
        // Allocate the matching up event before down. Cancellation never has to
        // allocate or wait on the target application to release the button.
        release = { up.post(tap:.cghidEventTap) }
        down.post(tap:.cghidEventTap)
        guard plan.end != nil else { cancel(); completion(true); return }
        let limit = min(now+1.2, plan.deadline)
        Task { @MainActor [weak self] in
            for step in 1...20 {
                try? await Task.sleep(for:.milliseconds(16))
                guard let self, self.operation == plan.id else { return }
                let t = CGFloat(step)/20
                let point = CGPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t)
                guard self.now < limit, self.valid(plan,point:point),
                      let move = self.event(.leftMouseDragged,at:point) else {
                    self.cancel()
                    completion(false)
                    return
                }
                up.location = point
                move.post(tap:.cghidEventTap)
            }
            guard let self, self.operation == plan.id else { return }
            self.cancel()
            completion(true)
        }
    }

    func cancel() {
        pending = nil
        operation = nil
        let finish = release
        release = nil
        finish?()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }

    func checkSafety() {
        let driver = PointerDriver()
        let window = Window(id:22,pid:100,bounds:CGRect(x:0,y:0,width:300,height:200),layer:0)
        let overlay = Window(id:23,pid:101,bounds:window.bounds,layer:1)
        let point = Self.quartz(CGPoint(x:20,y:750),800)
        precondition(point == CGPoint(x:20,y:50))
        precondition(Self.target(point,in:[window],pid:100) == window)
        precondition(Self.target(point,in:[overlay,window],pid:100) == nil)
        precondition(Self.target(point,in:[window],pid:101) == nil)
        precondition(Self.target(CGPoint(x:310,y:10),in:[window],pid:100) == nil)
        let origin = AppIdentity(pid:100,path:"/Fixture",bundle:"test.fixture",launched:.distantPast)
        let source = AXUIElementCreateApplication(getpid())
        let frame = CGRect(x:0,y:0,width:1200,height:800)
        let display = ScreenBinding.Display(id:1,frame:frame,visible:frame,scale:2,rotation:0)
        func binding(_ id:UInt32, _ bounds:CGRect, _ display:ScreenBinding.Display) -> ScreenBinding? {
            ScreenBinding(window:.init(id:id,bounds:bounds),displays:[display],pointer:point,visible:true)
        }
        let original = binding(22,window.bounds,display)
        let plan = Plan(start:point,end:nil,name:"Fixture",pid:100,deadline:now+1,app:origin,
                        window:window,top:800,displays:[display],source:source,destination:nil,highlight:nil,proof:nil)
        precondition(!driver.isCurrent(plan))
        precondition(plan.matches(origin,binding:original,hit:source))
        let other = ScreenBinding.Display(id:1,frame:frame,visible:frame,scale:1,rotation:0)
        precondition(!plan.matches(origin,binding:binding(23,window.bounds,display),hit:source))
        precondition(!plan.matches(origin,binding:binding(22,window.bounds.offsetBy(dx:5,dy:0),display),hit:source))
        precondition(!plan.matches(origin,binding:binding(22,window.bounds,other),hit:source))
        precondition(!plan.matches(origin,binding:nil,hit:source))
        precondition(!plan.matches(origin,binding:original,hit:AXUIElementCreateSystemWide()))
        let relaunched = AppIdentity(pid:100,path:"/Fixture",bundle:"test.fixture",launched:.distantFuture)
        precondition(!plan.matches(relaunched,binding:original,hit:source))
        var releases = 0
        let token = UUID()
        driver.pending = token
        driver.operation = token
        driver.release = { releases += 1 }
        driver.cancel()
        driver.cancel()
        precondition(!driver.active && driver.pending == nil && releases == 1)
        print("Pointer geometry, occlusion, identity, revocation and single release passed")
    }
}
