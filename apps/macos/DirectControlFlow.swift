import Cocoa
import Carbon

/// The worker hands off an immutable AX handle for identity comparison only.
/// A fresh hit test is mandatory before any effect.
enum ControlLookup {
    struct Match: @unchecked Sendable {
        let element: AXUIElement
        let frame: CGRect
        let role: String
        let labels: [String]
        var centre: CGPoint { CGPoint(x:frame.midX,y:frame.midY) }
    }
    static func frame(_ element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let p:AXValue = attribute(element,"AXPosition"), let s:AXValue = attribute(element,"AXSize"),
              AXValueGetValue(p,.cgPoint,&origin), AXValueGetValue(s,.cgSize,&size),
              origin.x.isFinite, origin.y.isFinite, (1...100_000).contains(size.width),
              (1...100_000).contains(size.height) else { return nil }
        return CGRect(origin:origin,size:size)
    }
    static func window(_ app:AXUIElement) -> AXUIElement? {
        AXUIElementSetMessagingTimeout(app,0.025)
        guard let window:AXUIElement = attribute(app,"AXFocusedWindow") else { return nil }
        AXUIElementSetMessagingTimeout(window,0.025)
        guard attribute(window,"AXSubrole") as String? == "AXStandardWindow",
              attribute(window,"AXModal") as Bool? != true else { return nil }
        var value:CFTypeRef?
        switch AXUIElementCopyAttributeValue(window,"AXSheets" as CFString,&value) {
        case .success: guard (value as? [AXUIElement])?.isEmpty == true else { return nil }
        case .attributeUnsupported,.noValue: break
        default: return nil
        }
        return window
    }
    static func hit(_ point:CGPoint, app:AXUIElement, window:AXUIElement, allowWindow:Bool = false) -> AXUIElement? {
        var target:AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&target) == .success,
              let target else { return nil }
        AXUIElementSetMessagingTimeout(target,0.025)
        if allowWindow, CFEqual(target,window) { return target }
        guard let owner:AXUIElement = attribute(target,"AXWindow"), CFEqual(owner,window),
              SecureSubrole.allows(subroleRead(target)) else { return nil }
        return target
    }
    static func describe(_ element: AXUIElement) -> Match? {
        guard let role:String = attribute(element,"AXRole"),
              ["AXButton","AXRadioButton","AXTab","AXCheckBox"].contains(role),
              attribute(element,"AXEnabled") as Bool? == true,
              attribute(element,"AXHidden") as Bool? != true,
              let frame = frame(element) else { return nil }
        let labels = ["AXTitle","AXDescription","AXHelp"].compactMap { attribute(element,$0) as String? }
            .filter { !$0.isEmpty }
        return Match(element:element,frame:frame,role:role,labels:labels)
    }
    // A page can describe an arbitrary button as "Back". Only native chrome
    // can qualify for a direct AX press based on its navigation label alone.
    static func nativeContainer(_ element:AXUIElement, window:AXUIElement) -> Bool {
        var node = element
        for _ in 0..<12 {
            guard let parent:AXUIElement = attribute(node,"AXParent") else { return false }
            if CFEqual(parent,window) { return true }
            AXUIElementSetMessagingTimeout(parent,0.015)
            guard let role:String = attribute(parent,"AXRole"),
                  !["AXWebArea","AXDialog","AXSheet","AXMenu","AXSystemDialog"].contains(role) else { return false }
            node = parent
        }
        return false
    }
    static func find(_ target:DirectControl.Target, pid:pid_t) -> Match? {
        let app = AXUIElementCreateApplication(pid)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.65
        guard let window = window(app), let bounds = frame(window) else { return nil }
        var nodes = [window], index = 0
        var found:Match?
        while index < nodes.count {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            let node = nodes[index]
            index += 1
            AXUIElementSetMessagingTimeout(node,0.025)
            if let info = describe(node), bounds.contains(info.centre) {
                let matches = switch target {
                case .square: DirectControl.isSquare(info.frame.size)
                case .named(let name): info.labels.contains { $0.lowercased() == name }
                case .here: false
                }
                if matches, let visible = hit(info.centre,app:app,window:window), CFEqual(visible,node) {
                    guard found == nil else { return nil }
                    found = info
                }
            }
            var count = 0
            switch AXUIElementGetAttributeValueCount(node,"AXChildren" as CFString,&count) {
            case .success: break
            case .attributeUnsupported,.noValue: continue
            default: return nil
            }
            guard count > 0 else { continue }
            guard count <= 600 - nodes.count else { return nil }
            var result:CFArray?
            guard AXUIElementCopyAttributeValues(node,"AXChildren" as CFString,0,count,&result) == .success,
                  let children = result as? [AXUIElement], children.count == count else { return nil }
            nodes += children
        }
        return found
    }
}

extension ScreenBinding {
    @MainActor func isCurrent(for pid:pid_t) -> Bool {
        matches(window:LearningScreen.frontWindowSnapshot(pid),displays:Self.currentDisplays())
    }
}

@MainActor extension App {
    func speechScreenMatches(_ origin:AppIdentity, checkPointer:Bool = false) -> Bool {
        guard speechOrigin == origin, voiceTarget == origin.pid, let binding = speechScreen,
              binding.window.id == speechWindowID,
              !checkPointer || binding.matchesPointer(pointerPoint,visible:model.pointerVisible) else { return false }
        return binding.isCurrent(for:origin.pid)
    }
    private func canDirect(_ origin: AppIdentity, desktopOnly:Bool = false) -> Bool {
        guard speechOrigin == origin else { return false }
        if !desktopOnly {
            guard speechScreenMatches(origin) else { return false }
        }
        guard model.continuous, !model.guided, !model.practice, !model.recovered, !model.checking,
              island.request == nil, !island.paused, !island.exclusive,
              !pointerDriver.active, voiceTarget == origin.pid, origin.pid == front, origin.pid != getpid(),
              appWorkspace.active == origin, !DirectControl.isProtected(origin.bundle),
              NSRunningApplication(processIdentifier:origin.pid)?.activationPolicy == .regular,
              !IsSecureEventInputEnabled(), NSEvent.pressedMouseButtons == 0,
              NSEvent.modifierFlags.intersection([.control,.command,.shift,.option]).isEmpty else { return false }
        return AXIsProcessTrusted() && CGPreflightPostEventAccess()
    }

    /// Must only be called for a fresh, complete Drive command.
    func handleDirectControl(_ raw:String) -> Bool {
        guard let action = DirectControl.parse(raw) else { return false }
        guard model.continuous, !model.practice, !model.guided, !model.recovered, island.request == nil,
              !island.exclusive else { return true }
        desktop.cancel()
        let switchingSpace:Bool
        if case .desktop = action { switchingSpace = true } else { switchingSpace = false }
        guard let origin = appWorkspace.active, canDirect(origin,desktopOnly:switchingSpace) else {
            finish(AXIsProcessTrusted() ? "Check the front app" : "Allow Accessibility in Settings")
            return true
        }
        switch action {
        case .scroll, .press(.here), .drag:
            guard speechScreen?.matchesPointer(pointerPoint,visible:model.pointerVisible) == true else {
                finish("Pointer changed. Please repeat")
                return true
            }
        default: break
        }
        switch action {
        case .desktop(let right):
            sendDesktopShortcut(right:right,origin:origin)
        case .scroll(let down):
            guard speechTargets?.scroll != nil else { finish("Check the scroll area and repeat"); return true }
            sendScroll(horizontal:0,vertical:down ? -360 : 360,origin:origin)
        case .press(.here), .drag:
            guard model.pointerVisible else { finish("Show the pointer first"); return true }
            guard speechTargets?.pointer != nil else { finish("Point to a control and repeat"); return true }
            directPointer(action,at:pointerPoint,origin:origin,expected:nil)
        case .press(let target):
            guard let onset = guideOnset else { finish("Focus the window and repeat"); return true }
            let session = ticket
            present(.thinking)
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let match = ControlLookup.find(target,pid:origin.pid)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.ticket == session, self.model.continuous, self.island.phase == .thinking else { return }
                    guard self.canDirect(origin), self.guideOnset == onset, onset.current(origin), let match, let top = NSScreen.screens.first?.frame.maxY else {
                        self.finish("Choose a target with Show grid")
                        return
                    }
                    let point = CGPoint(x:match.centre.x,y:top-match.centre.y)
                    self.directPointer(action,at:point,origin:origin,expected:match)
                }
            }
        }
        return true
    }

    private func sendDesktopShortcut(right:Bool, origin:AppIdentity) {
        // Never replace a customised or disabled Mission Control shortcut.
        let key = CGKeyCode(right ? kVK_RightArrow : kVK_LeftArrow)
        let settings = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
                                                "com.apple.symbolichotkeys" as CFString) as? [String:Any]
        if let entry = settings?[right ? "81" : "79"] as? [String:Any] {
            guard entry["enabled"] as? Bool == true,
                  let value = entry["value"] as? [String:Any], let parameters = value["parameters"] as? [Int],
                  parameters.count == 3, parameters[1] == Int(key), parameters[2] == Int(CGEventFlags.maskControl.rawValue) else {
                finish("Check Mission Control shortcuts")
                return
            }
        }
        guard let down = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:key,keyDown:false), canDirect(origin,desktopOnly:true) else {
            finish("Desktop unchanged")
            return
        }
        down.flags = .maskControl
        up.flags = .maskControl
        down.postTracked(tap:.cghidEventTap)
        up.postTracked(tap:.cghidEventTap)
        finish("Desktop shortcut sent")
    }

    /// A fixed default scroll phrase for a web page or an app Proxa does not read. Exactly the gates and the wheel
    /// event of "scroll up" and "scroll down": the pointer must be on the bound window, a scroll area must have
    /// been found there (private browser windows give none), and the app must be one Drive may direct.
    func wheelScroll(horizontal:Int,vertical:Int,origin:AppIdentity) {
        desktop.cancel()
        guard canDirect(origin) else { finish(AXIsProcessTrusted() ? "Check the front app" : "Allow Accessibility in Settings"); return }
        guard speechScreen?.matchesPointer(pointerPoint,visible:model.pointerVisible) == true else {
            finish("Pointer changed. Please repeat")
            return
        }
        guard speechTargets?.scroll != nil else { finish("Check the scroll area and repeat"); return }
        sendScroll(horizontal:horizontal,vertical:vertical,origin:origin)
    }

    private func sendScroll(horizontal:Int,vertical:Int,origin:AppIdentity) {
        let down = vertical < 0
        let app = AXUIElementCreateApplication(origin.pid)
        guard let window = ControlLookup.window(app), let rect = ControlLookup.frame(window),
              let top = NSScreen.screens.first?.frame.maxY else { finish("Choose a window"); return }
        guard let screen = speechScreen, rect.integral == screen.window.bounds.integral else {
            finish("Window changed. Please repeat")
            return
        }
        let location = screen.scrollLocation
        let point = CGPoint(x:location.x,y:top-location.y)
        defer { pointerDriver.cancel() }
        guard !(rail.isVisible && rail.frame.contains(point)), !(panel.isVisible && panel.frame.contains(point)),
              let event = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:horizontal == 0 ? 1 : 2,
                                  wheel1:Int32(vertical),wheel2:Int32(horizontal),wheel3:0),
              let hit = ControlLookup.hit(location,app:app,window:window,allowWindow:true),
              let plan = pointerDriver.prepare(start:point,end:nil,pid:origin.pid,source:.spoken(speechTargets?.scroll)),
              plan.matches(origin,binding:speechScreen,hit:hit) else {
            finish("Choose a visible scroll area")
            return
        }
        let observation = DriveObservation.capture(origin:origin,id:speechWindowID,window:window,
                                                    hit:hit,point:location,down:down)
        guard let fresh = ControlLookup.hit(location,app:app,window:window,allowWindow:true), CFEqual(fresh,hit),
              let current = ControlLookup.window(app), CFEqual(window,current), canDirect(origin),
              pointerDriver.isCurrent(plan) else {
            finish("Choose a visible scroll area")
            return
        }
        event.location = location
        event.flags = []
        event.postToPidTracked(origin.pid)
        finish("Scroll sent")
        // The position check is for a vertical move only.
        if horizontal == 0 { observeAction(observation) }
    }

    /// "Scroll to the top" and "scroll to the bottom" for a web page or an app Proxa does not read. The same gates
    /// as the one wheel step, then a bounded run of wheel events, one at a time, with the position read after each and
    /// the run ended by core/ScrollEnd.swift. A scroll bar is never written. Stop ends it between events, and so does
    /// a control under the pointer that a wheel could change, or a different scroll area or tab. It never sends a key.
    func wheelScrollToEdge(_ edge:ScrollEnd.Edge,origin:AppIdentity) {
        desktop.cancel()
        guard canDirect(origin) else { finish(AXIsProcessTrusted() ? "Check the front app" : "Allow Accessibility in Settings"); return }
        if case .refuse(let line) = ScrollEnd.route(bundle:origin.bundle,secureInput:IsSecureEventInputEnabled()) { finish(line); return }
        guard speechScreen?.matchesPointer(pointerPoint,visible:model.pointerVisible) == true else {
            finish("Pointer changed. Please repeat")
            return
        }
        guard speechTargets?.scroll != nil else { finish("Check the scroll area and repeat"); return }
        let app = AXUIElementCreateApplication(origin.pid)
        guard let window = ControlLookup.window(app), let rect = ControlLookup.frame(window),
              let top = NSScreen.screens.first?.frame.maxY else { finish("Choose a window"); return }
        guard let screen = speechScreen, rect.integral == screen.window.bounds.integral else {
            finish("Window changed. Please repeat")
            return
        }
        let location = screen.scrollLocation
        let point = CGPoint(x:location.x,y:top-location.y)
        guard !(rail.isVisible && rail.frame.contains(point)), !(panel.isVisible && panel.frame.contains(point)),
              let hit = ControlLookup.hit(location,app:app,window:window,allowWindow:true),
              let plan = pointerDriver.prepare(start:point,end:nil,pid:origin.pid,source:.spoken(speechTargets?.scroll)),
              plan.matches(origin,binding:speechScreen,hit:hit) else {
            pointerDriver.cancel()
            finish("Choose a visible scroll area")
            return
        }
        pointerDriver.cancel()
        let chrome = origin.bundle == "com.google.Chrome"
        // The scroll area or web area the run began in. A run that cannot name one does not start.
        func ax(_ element:AXUIElement,_ key:String) -> CFTypeRef? {
            var value:CFTypeRef?
            AXUIElementSetMessagingTimeout(element,0.025)
            return AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success ? value : nil
        }
        /// The roles from an element up to the first scroll area or web area, and that area if there was one.
        func chain(_ element:AXUIElement) -> (roles:[String],area:AXUIElement?) {
            var roles = [String]()
            var current = element
            for _ in 0..<24 {
                let role = ax(current,"AXRole") as? String ?? ""
                roles.append(role)
                if role == "AXScrollArea" || role == "AXWebArea" { return (roles,current) }
                guard let parent = ax(current,"AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
                current = parent as! AXUIElement
            }
            return (roles,nil)
        }
        guard let original = chain(hit).area else { pointerDriver.cancel(); finish("Choose a visible scroll area"); return }
        // Listed apps (Notes, Mail, Calendar, Reminders, Messages) are scrolled by wheel only: Proxa never writes
        // their scroll bars. The bar is read, not set, to know where the view is.
        let observation = chrome ? nil : DriveObservation.capture(origin:origin,id:speechWindowID,window:window,hit:hit,
                                                                  point:location,down:edge == .bottom)
        present(.working)
        agentWork?.cancel()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let started = ContinuousClock.now
            var stamp:String?
            var tabChanged = false
            // Privacy is judged once, before the run. Only a Chrome window confirmed not private has its page read
            // for a position; a private or unknown one is scrolled blind, with no text, title or address read.
            var reads = false
            if chrome {
                let judged = await BrowserManual.readPage(pid:origin.pid,chromeOnly:true) { try BrowserManual.frontPrivacy($0) }
                guard !Task.isCancelled else { return }
                reads = ScrollEnd.readsWebPosition(judged ?? .unknown)
            }
            /// Everything that must still hold before each event and each read. Any change ends the run quietly.
            @MainActor func steady() -> Bool {
                guard !Task.isCancelled, !tabChanged, self.canDirect(origin), !IsSecureEventInputEnabled(),
                      let current = ControlLookup.window(app), CFEqual(current,window),
                      let frame = ControlLookup.frame(current), frame.integral == screen.window.bounds.integral,
                      !(self.rail.isVisible && self.rail.frame.contains(point)),
                      !(self.panel.isVisible && self.panel.frame.contains(point)),
                      let under = ControlLookup.hit(location,app:app,window:current,allowWindow:true) else { return false }
                // The element under the pointer must still be plain content of the same scroll area or web area.
                let now = chain(under)
                let inside = now.area.map { CFEqual($0,original) } ?? false
                return ScrollEnd.wheelMayContinue(roles:now.roles,web:chrome,insideOriginal:inside)
            }
            @MainActor func read() async -> ScrollEnd.Reading {
                if chrome {
                    guard reads else { return .none }
                    let found = await BrowserManual.readPage(pid:origin.pid,chromeOnly:true) { try BrowserManual.viewFingerprint($0) }
                    guard let seen = found.flatMap({ $0 }) else { return .none }
                    if let first = stamp, first != seen.address { tabChanged = true } else { stamp = seen.address }
                    return .view(seen.print)
                }
                if let observation, case .scroll(let value)? = await observation.read() { return .bar(value) }
                return .none
            }
            @MainActor func end(_ outcome:ScrollEnd.Outcome) {
                guard !Task.isCancelled, self.model.continuous else { return }
                // A change of window, pointer or tab ends the run with fixed wording and never claims an edge.
                var line = outcome == .cancelled ? "Window changed. Scrolling stopped" : ScrollEnd.say(outcome,edge)
                if chrome, !reads, outcome == .unconfirmed { line = ScrollEnd.unreadWindow(edge) }
                self.report(line)
                self.finish(line,outcome:outcome.confirmed ? .verified : .notice)
            }
            /// A web map under the pointer, checked before the first wheel event and before each later one
            /// (core/WebMap.swift), in every Chrome run, blind or not. Roles, subroles, DOM tags, map library class
            /// names and frames always (none of them needs a confirmed window, and a class name can only refuse);
            /// labels and the address only in a window confirmed not private.
            @MainActor func mapAhead() -> WebMap.Refusal? {
                guard chrome, let current = ControlLookup.window(app),
                      let under = ControlLookup.hit(location,app:app,window:current,allowWindow:true) else { return nil }
                var chain = [WebMap.Element]()
                var areaFrame:CGRect?
                var node = under
                for _ in 0..<24 {
                    let role = ax(node,"AXRole") as? String ?? ""
                    if role == "AXWebArea" { areaFrame = ControlLookup.frame(node); break }
                    var element = WebMap.Element(role:role,subrole:ax(node,"AXSubrole") as? String ?? "",
                                                 tag:ax(node,"AXDOMTag") as? String ?? "",frame:ControlLookup.frame(node))
                    element.classes = (ax(node,"AXDOMClassList") as? [String] ?? []).prefix(32).map { String($0.prefix(80)) }
                    if reads {
                        let keys = ["AXRoleDescription","AXDescription","AXTitle"]
                        element.labels = keys.compactMap { ax(node,$0) as? String }
                    }
                    chain.append(element)
                    guard let parent = ax(node,"AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
                    node = parent as! AXUIElement
                }
                return WebMap.refusal(chain:chain,area:areaFrame,address:reads ? stamp : nil,confirmedOrdinary:reads)
            }
            /// The sentence says what was seen: a map, or a canvas-dominant page such as Sheets, Figma or Canva.
            @MainActor func refuseMap(_ reason:WebMap.Refusal) {
                guard !Task.isCancelled, self.model.continuous else { return }
                self.report(reason.sentence)
                self.finish(reason.sentence,outcome:.notice)
            }
            var run = ScrollEnd.Run(edge:edge)
            let first = await read()
            /// Any change of window, pointer, tab or control, and Stop, end the run through the same state object
            /// that the tests drive, so that it asks for nothing more.
            @MainActor func halt() {
                run.cancel()
                if case .done(let outcome) = run.after(.none,elapsed:0) { end(outcome) }
            }
            guard steady() else { return halt() }
            var step = run.start(first)
            while case .again = step {
                if let reason = mapAhead() { return refuseMap(reason) }
                guard steady(), let event = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,
                                                    wheel1:Int32(edge.wheel),wheel2:0,wheel3:0) else { return halt() }
                event.location = location
                event.flags = []
                event.postToPidTracked(origin.pid)
                do { try await Task.sleep(for:.milliseconds(140)) } catch { run.cancel(); return }
                let elapsed = started.duration(to:.now)
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                let reading = await read()
                guard steady() else { return halt() }
                step = run.after(reading,elapsed:seconds)
            }
            if case .done(let outcome) = step { end(outcome) }
        }
    }

    func requestVisibleButton(_ label:String,origin:AppIdentity,screen:ScreenBinding) {
        guard canDirect(origin) else { finish("Check the front window and Accessibility access"); return }
        guard let onset = guideOnset else { finish("Focus the control and repeat"); return }
        let session = ticket
        present(.thinking)
        Task { @MainActor [weak self] in
            let match = await PromptField.locate(origin,binding:screen,onset:onset,named:label,nativeOnly:true)
            guard let self, ticket == session, island.phase == .thinking, model.continuous else { return }
            guard let match, let node = match.match.path.last,
                  canDirect(origin), let button = HighlightedButton.capture(node,name:label,origin:origin,
                      window:screen.window.id,frame:match.frame),
                  button.binding.focus == match.match.focus, button.binding.window == match.match.window,
                  guideOnset == onset, onset.current(origin) else {
                finish("I couldn’t verify one native button. Try Show grid.")
                return
            }
            clickHighlight(button)
        }
    }

    func clickHighlight(_ button:HighlightedButton) {
        guard speechWindowID == button.window, canDirect(button.origin) else {
            finish("Target changed")
            return
        }
        desktop.cancel()
        let centre = CGPoint(x:button.frame.midX,y:button.frame.midY)
        directPointer(.press(.named(button.binding.name)),at:centre,origin:button.origin,expected:nil,highlight:button)
    }

    private func directPointer(_ action:DirectControl,at point:CGPoint,origin:AppIdentity,
                               expected:ControlLookup.Match?,highlight:HighlightedButton? = nil) {
        let app = AXUIElementCreateApplication(origin.pid)
        guard let top = NSScreen.screens.first?.frame.maxY, let window = ControlLookup.window(app),
              !(rail.isVisible && rail.frame.contains(point)), !(panel.isVisible && panel.frame.contains(point)), canDirect(origin) else {
            finish("Target obscured or changed")
            return
        }
        let location = CGPoint(x:point.x,y:top-point.y)
        guard let current = ControlLookup.hit(location,app:app,window:window) else {
            finish("Choose a visible control")
            return
        }
        if case .drag(let dx,let dy) = action {
            // Only a scroll thumb moving along its own track is a known
            // reversible drag. Files, selections and canvas objects need review.
            let end = CGPoint(x:point.x+CGFloat(dx),y:point.y+CGFloat(dy))
            if attribute(current,"AXRole") as String? == "AXValueIndicator",
               let bar:AXUIElement = attribute(current,"AXParent"), attribute(bar,"AXRole") as String? == "AXScrollBar",
               let bounds = ControlLookup.frame(bar), bounds.contains(CGPoint(x:end.x,y:top-end.y)),
               (bounds.width > bounds.height ? dy == 0 : dx == 0),
               let plan = pointerDriver.prepare(start:point,end:end,pid:origin.pid,source:.spoken(speechTargets?.pointer)) {
                guard plan.matches(origin,binding:speechScreen,hit:current), canDirect(origin) else {
                    pointerDriver.cancel()
                    finish("Target changed")
                    return
                }
                performPointer(plan)
            } else {
                pointerCommand(.drag(dx,dy),pid:origin.pid,fromVoice:true,expectedSource:current)
            }
            return
        }
        guard highlight?.current(current) != false else { finish("Target changed"); return }
        let info = ControlLookup.describe(current)
        if let expected {
            guard let info, CFEqual(expected.element,current), expected.frame == info.frame, expected.labels == info.labels,
                  expected.role == info.role else { finish("Target changed"); return }
        }
        let source:PointerDriver.Source = action == .press(.here) ? .spoken(speechTargets?.pointer) : .resolved
        let bound = action == .press(.here) ? nil : guideOnset
        guard action == .press(.here) || bound != nil,
              let plan = pointerDriver.prepare(start:point,end:nil,pid:origin.pid,source:source,highlight:highlight,onset:bound),
              plan.matches(origin,binding:speechScreen,hit:current), canDirect(origin),
              let fresh = ControlLookup.hit(location,app:app,window:window), CFEqual(fresh,current) else {
            pointerDriver.cancel()
            finish("Target changed")
            return
        }
        pointerPoint = point
        model.pointerVisible = true
        pointer.hideGrid()
        pointer.show(at:point,animated:false)
        let ordinary = info.map { DirectControl.canPress(role:$0.role,labels:$0.labels) } == true &&
            ControlLookup.nativeContainer(fresh,window:window)
        guard canDirect(origin), let activeWindow = ControlLookup.window(app), CFEqual(window,activeWindow) else {
            pointerDriver.cancel()
            finish("Target changed")
            return
        }
        guard ordinary, let info else {
            let title = highlight.map { "Click “" + $0.binding.name + "”?" } ?? "Click in "+plan.name+"?"
            let detail = highlight == nil ? "At the blue pointer" : "In "+plan.name
            ask(.init(action:.pointer(plan),title:title,detail:detail,
                      symbol:"cursorarrow",confirm:"Click"))
            return
        }
        defer { pointerDriver.cancel() }
        let sidebar = info.labels.contains { ["show sidebar","hide sidebar"].contains($0.lowercased()) }
        let observation = sidebar ? DriveObservation.capture(origin:origin,id:speechWindowID,window:window,
                                                             hit:fresh,point:location,down:nil,
                                                             sidebarShowing:info.labels.first?.lowercased() == "hide sidebar") : nil
        guard let latest = ControlLookup.describe(fresh), latest.labels == info.labels, latest.role == info.role,
              latest.frame == info.frame, canDirect(origin),
              let lastHit = ControlLookup.hit(location,app:app,window:window), CFEqual(lastHit,fresh),
              ControlLookup.nativeContainer(lastHit,window:window), highlight?.current(lastHit) != false,
              canDirect(origin),
              pointerDriver.isCurrent(plan) else { finish("Target changed"); return }
        let result = AXUIElementPerformAction(fresh,"AXPress" as CFString)
        finish(result == .success ? "Press sent" : "Check the control")
        if result == .success { observeAction(observation) }
    }

    func checkDirectControl() {
        precondition(DirectControl.parse("Scroll down.") == .scroll(down:true))
        precondition(DirectControl.parse("Go to my other desktop") == .desktop(right:true))
        precondition(DirectControl.parse("Previous desktop") == .desktop(right:false))
        precondition(DirectControl.parse("Click on that square you see on the screen") == .press(.square))
        precondition(DirectControl.parse("Click the back button") == .press(.named("back")))
        precondition(DirectControl.parse("Drag right 30") == .drag(30,0))
        for phrase in ["click send","click confirm","click back and pay","drag left","draft scroll up","click here now"] {
            precondition(DirectControl.parse(phrase) == nil)
        }
        precondition(DirectControl.canPress(role:"AXButton",labels:["Back"]))
        precondition(!DirectControl.canPress(role:"AXButton",labels:["Back","Send"]))
        precondition(!DirectControl.canPress(role:"AXCheckBox",labels:["Back"]))
        precondition(!DirectControl.canPress(role:"AXButton",labels:[]))
        precondition(DirectControl.isSquare(CGSize(width:25,height:26)))
        precondition(!DirectControl.isSquare(CGSize(width:24,height:28)))
        precondition(DirectControl.isProtected("com.apple.Passwords"))
        precondition(!DirectControl.isProtected("com.google.Chrome"))
        precondition(!model.continuous)
        let before = ticket
        precondition(handleDirectControl("click") && ticket == before && !pointerDriver.active && island.request == nil)
        print("Direct controls, protected targets, gesture grammar and idle isolation passed")
    }
}
