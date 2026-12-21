import AppKit
import Carbon

/// Records the names of structural notifications from one process while a
/// wide step is being verified. Names only: payloads and elements are ignored.
/// Separate from SnapshotWatch so the existing invalidation is unchanged.
@MainActor final class EffectWatch {
    private static var listeners = [ObjectIdentifier:@MainActor (String) -> Void]()
    private var observer:AXObserver?
    private(set) var seen = Set<String>()

    func start(_ pid:pid_t) -> Bool {
        stop()
        guard pid > 0, pid != getpid(), AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return false }
        var created:AXObserver?
        guard AXObserverCreate(pid,{ observer,_,name,_ in
            let text = name as String
            MainActor.assumeIsolated { EffectWatch.listeners[ObjectIdentifier(observer)]?(text) }
        },&created) == .success, let created else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard AXUIElementSetMessagingTimeout(app,0.006) == .success else { return false }
        for name in AgentWide.structural.sorted() {
            AXObserverAddNotification(created,app,name as CFString,nil)
        }
        seen = []
        observer = created
        Self.listeners[ObjectIdentifier(created)] = { [weak self] name in self?.seen.insert(name) }
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(created),.commonModes)
        return true
    }

    func stop() {
        if let observer {
            Self.listeners[ObjectIdentifier(observer)] = nil
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
        observer = nil
    }
}

/// Native glue for `proxa.agent.act.wide`. Every decision is in core/AgentWide.
/// Nothing here runs unless the executor read the key as on for this step.
@MainActor enum AgentWideMac {
    /// Read only through the flag table, so it is off whenever the agent loop is off.
    static var enabled:Bool { ExperimentalFlags.effective(AgentWide.flag) }

    /// Today's ControlLookup.describe, widened to the core press roles only.
    /// For today's four roles the result is identical.
    static func describe(_ element:AXUIElement) -> ControlLookup.Match? {
        AXUIElementSetMessagingTimeout(element,0.025)
        guard let role:String = attribute(element,"AXRole"), AgentWide.pressRoles.contains(role),
              attribute(element,"AXEnabled") as Bool? == true,
              attribute(element,"AXHidden") as Bool? != true,
              let frame = ControlLookup.frame(element) else { return nil }
        let labels = ["AXTitle","AXDescription","AXHelp"].compactMap { attribute(element,$0) as String? }
            .filter { !$0.isEmpty }
        return ControlLookup.Match(element:element,frame:frame,role:role,labels:labels)
    }

    /// A control state for comparison only. Text is kept as a process-local
    /// hash, never as content, and is never logged.
    private static func state(_ element:AXUIElement) -> String? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,"AXValue" as CFString,&value) == .success, let value else { return nil }
        if let number = value as? NSNumber { return number.stringValue }
        if let text = value as? String { return "text:" + String(text.hashValue) }
        return nil
    }

    /// One bounded reading of what a press, menu choice or shortcut can change.
    static func observe(_ origin:AppIdentity,control:AXUIElement?,mark:AXUIElement? = nil) -> AgentWide.Observation {
        var o = AgentWide.Observation()
        o.front = MacWorkspace().active == origin
        let app = AXUIElementCreateApplication(origin.pid)
        AXUIElementSetMessagingTimeout(app,0.05)
        if let control {
            AXUIElementSetMessagingTimeout(control,0.05)
            o.present = (attribute(control,"AXRole") as String?) != nil
            o.label = (attribute(control,"AXTitle") as String?).map { String($0.hashValue) } ?? ""
            o.value = state(control)
            o.enabled = attribute(control,"AXEnabled") as Bool? ?? false
        }
        if let mark {
            AXUIElementSetMessagingTimeout(mark,0.05)
            o.mark = attribute(mark,"AXMenuItemMarkChar") as String?
        }
        if let window:AXUIElement = attribute(app,"AXFocusedWindow") {
            AXUIElementSetMessagingTimeout(window,0.05)
            o.window = Int(bitPattern:CFHash(window))
            o.title = (attribute(window,"AXTitle") as String?).map { String($0.hashValue) }
            o.sheets = (attribute(window,"AXSheets") as [AXUIElement]?)?.count ?? 0
        }
        o.windows = (attribute(app,"AXWindows") as [AXUIElement]?)?.count ?? 0
        if let focus:AXUIElement = attribute(app,"AXFocusedUIElement") { o.focus = Int(bitPattern:CFHash(focus)) }
        return o
    }

    static func sleep(_ delay:Duration) async -> Bool {
        do { try await Task.sleep(for:delay); return true } catch { return false }
    }

    // MARK: Press

    @MainActor final class PressProof {
        let node:AXUIElement
        let item:ScreenSnapshot.Element
        let role:String
        let detail:String
        fileprivate var consumed = false
        fileprivate init(node:AXUIElement,item:ScreenSnapshot.Element,role:String,detail:String) {
            self.node = node
            self.item = item
            self.role = role
            self.detail = detail
        }
    }

    /// `node` is the element the executor already re-resolved by slot, frame
    /// and hit test in the bound window. Only a reviewed decision qualifies.
    static func pressProof(_ node:AXUIElement,item:ScreenSnapshot.Element,screen:ScreenSnapshot,
                           origin:AppIdentity) -> PressProof? {
        guard let match = describe(node), match.frame == item.frame else { return nil }
        let subrole = attribute(node,"AXSubrole") as String? ?? ""
        let tag = attribute(node,"AXDOMTag") as String?
        let context:RiskTier = AgentWide.consequentialBundles.contains(origin.bundle.lowercased()) ||
            item.source == .vision ? .consequential : .read
        let twins = screen.elements.filter { $0.path != item.path && $0.role == item.role && $0.label == item.label }.count
        let control = AgentWide.Control(role:match.role,subrole:subrole,label:item.label,labels:match.labels,
                                        enabled:item.enabled,web:item.source != .ax || tag != nil,
                                        secure:IsSecureEventInputEnabled(),inWindow:true,ownApp:origin.pid == getpid(),
                                        protectedApp:DirectControl.isProtected(origin.bundle),twins:twins,context:context)
        guard case .review(let consequential) = AgentWide.press(control),
              let detail = AgentWide.pressDetail(app:origin.name ?? screen.app,role:match.role,label:item.label,
                                                 consequential:consequential) else { return nil }
        return PressProof(node:node,item:item,role:match.role,detail:detail)
    }

    /// One AXPress, then observation only. Nil means nothing was dispatched.
    static func press(_ proof:PressProof,origin:AppIdentity,current:@MainActor () -> Bool)
        async -> (verdict:AgentWide.Verdict,undo:AgentWide.Undo)? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        guard current(), let match = describe(proof.node), match.role == proof.role,
              match.labels.contains(proof.item.label), match.frame == proof.item.frame else { return nil }
        let before = observe(origin,control:proof.node)
        let watch = EffectWatch()
        guard before.front, watch.start(origin.pid) else { return nil }
        defer { watch.stop() }
        guard current() else { return nil }
        let status = AXUIElementPerformAction(proof.node,kAXPressAction as CFString)
        guard status == .success || status == .cannotComplete else { return nil }
        let verdict = await AgentWide.verify(before:before,live:current,sleep:sleep,
                                             sample:{ observe(origin,control:proof.node) },events:{ watch.seen })
        var undo = AgentWide.Undo.none
        if case .effect = verdict {
            let after = observe(origin,control:proof.node)
            undo = AgentWide.undo(pressed:proof.role,label:proof.item.label,before:before.value,after:after.value)
        }
        return (verdict,undo)
    }

    // MARK: Undo a checkbox

    @MainActor final class ToggleUndo {
        let node:AXUIElement
        let label:String
        let frame:CGRect
        let window:UInt32
        let undo:AgentWide.Undo
        init(node:AXUIElement,label:String,frame:CGRect,window:UInt32,undo:AgentWide.Undo) {
            self.node = node
            self.label = label
            self.frame = frame
            self.window = window
            self.undo = undo
        }
    }

    /// The same checkbox, same label, frame and window, still hit tested at its
    /// centre and still in the state the recorded step left it in.
    static func valid(_ toggle:ToggleUndo,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) -> Bool {
        guard binding.window.id == toggle.window, onset.focus.area == nil,
              let match = describe(toggle.node), match.role == "AXCheckBox",
              match.labels.contains(toggle.label), match.frame == toggle.frame,
              binding.window.bounds.contains(CGPoint(x:toggle.frame.midX,y:toggle.frame.midY)),
              AgentWide.toggleStill(toggle.undo,now:state(toggle.node)),
              let hit = ControlLookup.hit(CGPoint(x:toggle.frame.midX,y:toggle.frame.midY),
                                          app:AXUIElementCreateApplication(origin.pid),window:onset.focus.window),
              CFEqual(hit,toggle.node) else { return false }
        return true
    }

    static func undoToggle(_ toggle:ToggleUndo,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                           current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard case .toggle(_,let wanted,_) = toggle.undo, current(),
              valid(toggle,origin:origin,binding:binding,onset:onset), current() else { return nil }
        let status = AXUIElementPerformAction(toggle.node,kAXPressAction as CFString)
        guard status == .success || status == .cannotComplete else { return nil }
        for delay in AgentWide.delays {
            guard current(), await sleep(delay), current() else { return .cancelled }
            if state(toggle.node) == wanted { return .effect(.value) }
        }
        return AgentWide.Verdict.none
    }

    // MARK: Shortcuts

    @MainActor final class ShortcutProof {
        let code:CGKeyCode
        let flags:CGEventFlags
        let detail:String
        fileprivate var consumed = false
        fileprivate init(code:CGKeyCode,flags:CGEventFlags,detail:String) {
            self.code = code
            self.flags = flags
            self.detail = detail
        }
    }

    private static let namedCodes:[String:Int] = [
        "up":kVK_UpArrow,"down":kVK_DownArrow,"left":kVK_LeftArrow,"right":kVK_RightArrow,"tab":kVK_Tab,"space":kVK_Space,
        "f1":kVK_F1,"f2":kVK_F2,"f3":kVK_F3,"f4":kVK_F4,"f5":kVK_F5,"f6":kVK_F6,
        "f7":kVK_F7,"f8":kVK_F8,"f9":kVK_F9,"f10":kVK_F10,"f11":kVK_F11,"f12":kVK_F12
    ]

    /// The one non-keypad key that types this character in the current layout,
    /// so a shortcut never lands on a different key on another layout.
    private static func code(for character:Character) -> CGKeyCode? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source,kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let wanted = String(character).lowercased()
        var found = [CGKeyCode]()
        bytes.withMemoryRebound(to:UCKeyboardLayout.self,capacity:1) { layout in
            for key in 0..<128 where !(65...92).contains(key) {
                var dead:UInt32 = 0
                var length = 0
                var units = [UniChar](repeating:0,count:4)
                let status = UCKeyTranslate(layout,UInt16(key),UInt16(kUCKeyActionDown),0,UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysBit),&dead,4,&length,&units)
                guard status == noErr, length == 1,
                      String(utf16CodeUnits:units,count:length).lowercased() == wanted else { continue }
                found.append(CGKeyCode(key))
            }
        }
        return found.count == 1 ? found[0] : nil
    }

    static func shortcutProof(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity) -> ShortcutProof? {
        guard step.op == .key, screen.host == nil, origin.pid != getpid(), !DirectControl.isProtected(origin.bundle),
              let pack = AppPacks.builtIn.pack(bundle:origin.bundle,host:nil),
              let choice = AgentWide.shortcut(step.text,pack:pack),
              let stroke = AgentWide.keystroke(choice.canonical),
              let detail = AgentWide.shortcutDetail(app:origin.name ?? screen.app,pack:pack.name,choice:choice) else { return nil }
        let key:CGKeyCode?
        if let named = stroke.named { key = namedCodes[named].map { CGKeyCode($0) } }
        else if let character = stroke.character { key = code(for:character) }
        else { key = nil }
        guard let key else { return nil }
        var flags = CGEventFlags()
        if stroke.modifiers.contains("cmd") { flags.insert(.maskCommand) }
        if stroke.modifiers.contains("ctrl") { flags.insert(.maskControl) }
        if stroke.modifiers.contains("opt") { flags.insert(.maskAlternate) }
        if stroke.modifiers.contains("shift") { flags.insert(.maskShift) }
        return ShortcutProof(code:key,flags:flags,detail:detail)
    }

    /// Posted to the bound process only, never globally, only while it is
    /// frontmost and secure input is off. Nil means nothing was posted.
    static func post(_ proof:ShortcutProof,origin:AppIdentity,current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let source = CGEventSource(stateID:.privateState)
        guard current(), let down = CGEvent(keyboardEventSource:source,virtualKey:proof.code,keyDown:true),
              let up = CGEvent(keyboardEventSource:source,virtualKey:proof.code,keyDown:false) else { return nil }
        down.flags = proof.flags
        up.flags = proof.flags
        let before = observe(origin,control:nil)
        let watch = EffectWatch()
        guard before.front, watch.start(origin.pid) else { return nil }
        defer { watch.stop() }
        guard current(), !IsSecureEventInputEnabled(), MacWorkspace().active == origin,
              NSRunningApplication(processIdentifier:origin.pid)?.isActive == true else { return nil }
        down.postToPid(origin.pid)
        up.postToPid(origin.pid)
        return await AgentWide.verify(before:before,live:current,sleep:sleep,
                                      sample:{ observe(origin,control:nil) },events:{ watch.seen })
    }
}
