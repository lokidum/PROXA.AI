import AppKit
import Carbon

/// Native glue for `proxa.agent.act.wide`. Every decision is in core/AgentWide.
/// Nothing here runs unless the executor read the key as on for this step.
@MainActor enum AgentWideMac {
    /// Read only through the flag table, so it is off whenever the agent loop is off.
    static var enabled:Bool { ExperimentalFlags.effective(AgentWide.flag) }

    // MARK: Reading

    enum Read { case value(CFTypeRef), absent, gone, failed }

    /// One bounded read that keeps "no such attribute" apart from a failed or
    /// timed-out read, so a failure is never mistaken for a change.
    static func read(_ element:AXUIElement,_ key:String) -> Read {
        AXUIElementSetMessagingTimeout(element,0.05)
        var value:CFTypeRef?
        switch AXUIElementCopyAttributeValue(element,key as CFString,&value) {
        case .success: return value.map { .value($0) } ?? .absent
        case .noValue,.attributeUnsupported: return .absent
        case .invalidUIElement: return .gone
        default: return .failed
        }
    }

    /// A known text, "" when absent, nil when the read failed.
    static func text(_ element:AXUIElement,_ key:String) -> String? {
        switch read(element,key) {
        case .value(let v): return (v as? String) ?? ""
        case .absent: return ""
        case .gone,.failed: return nil
        }
    }

    static func elements(_ element:AXUIElement,_ key:String) -> [AXUIElement]? {
        switch read(element,key) {
        case .value(let v): return v as? [AXUIElement]
        case .absent: return []
        case .gone,.failed: return nil
        }
    }

    /// Every name a control carries: title, description, help and a text value.
    static func names(_ element:AXUIElement) -> [String]? {
        var found = [String]()
        for key in ["AXTitle","AXDescription","AXHelp"] {
            guard let value = text(element,key) else { return nil }
            if !value.isEmpty { found.append(value) }
        }
        if case .value(let v) = read(element,"AXValue"), let value = v as? String, !value.isEmpty { found.append(value) }
        return found
    }

    /// Today's ControlLookup.describe, widened to the core press roles only.
    /// For today's four roles the result is identical.
    static func describe(_ element:AXUIElement,numbered:Bool = false) -> ControlLookup.Match? {
        AXUIElementSetMessagingTimeout(element,0.025)
        let roles = numbered ? AgentWide.numberedRoles : AgentWide.pressRoles
        guard let role:String = attribute(element,"AXRole"), roles.contains(role),
              attribute(element,"AXEnabled") as Bool? == true,
              attribute(element,"AXHidden") as Bool? != true,
              let frame = ControlLookup.frame(element) else { return nil }
        let labels = ["AXTitle","AXDescription","AXHelp"].compactMap { attribute(element,$0) as String? }
            .filter { !$0.isEmpty }
        return ControlLookup.Match(element:element,frame:frame,role:role,labels:labels)
    }

    /// A control state for comparison only. Text is kept as a process-local
    /// hash, never as content, and is never logged. "" when it has no value.
    private static func state(_ element:AXUIElement) -> String? {
        switch read(element,"AXValue") {
        case .value(let value):
            if let number = value as? NSNumber { return number.stringValue }
            if let text = value as? String { return "text:" + String(text.hashValue) }
            return ""
        case .absent: return ""
        case .gone,.failed: return nil
        }
    }

    /// Whether a sheet is attached to the bound window. Nil when it cannot be read.
    static func sheet(_ window:AXUIElement) -> Bool? {
        elements(window,"AXSheets").map { !$0.isEmpty }
    }

    /// A menu attached to the control (a pop-up's open list).
    static func openMenu(_ control:AXUIElement) -> AXUIElement? {
        guard let children = elements(control,"AXChildren") else { return nil }
        return children.first { text($0,"AXRole") == "AXMenu" }
    }

    /// Closes a list the control opened. Never opens one.
    static func closeMenu(_ control:AXUIElement) {
        if let menu = openMenu(control) { AXUIElementPerformAction(menu,kAXCancelAction as CFString) }
    }

    /// One bounded reading tied to the target and the bound window. Nil when
    /// any required read failed or timed out, so it is skipped, never evidence.
    /// `watch` adds the control's frame and selection, for the pointer steps only (core/AgentPointer.swift).
    static func observe(_ origin:AppIdentity,window:AXUIElement,control:AXUIElement?,mark:AXUIElement? = nil,
                        watch:Bool = false) -> AgentWide.Observation? {
        var o = AgentWide.Observation()
        o.front = MacWorkspace().active == origin
        let app = AXUIElementCreateApplication(origin.pid)
        switch read(window,"AXRole") {
        case .value: o.bound = true
        case .gone: o.bound = false
        case .absent,.failed: return nil
        }
        if o.bound == true {
            guard let sheets = elements(window,"AXSheets"), let children = elements(window,"AXChildren") else { return nil }
            o.sheets = sheets.count
            var popovers = 0
            for child in children.prefix(200) {
                guard let role = text(child,"AXRole") else { return nil }
                if role == "AXPopover" { popovers += 1 }
            }
            o.popovers = popovers
        }
        guard let windows = elements(app,"AXWindows") else { return nil }
        o.windows = windows.count
        if case .value(let v) = read(app,"AXFocusedUIElement"), CFGetTypeID(v) == AXUIElementGetTypeID() {
            let focus = v as! AXUIElement
            o.focus = Int(bitPattern:CFHash(focus))
            if case .value(let w) = read(focus,"AXWindow"), CFGetTypeID(w) == AXUIElementGetTypeID() {
                o.focusInside = CFEqual(w,window)
            } else { o.focusInside = false }
        }
        if let control {
            switch read(control,"AXRole") {
            case .value(let role):
                o.present = true
                guard let title = text(control,"AXTitle"), let value = state(control),
                      case .value(let enabled) = read(control,"AXEnabled") else { return nil }
                o.label = String(title.hashValue)
                o.value = value
                o.enabled = (enabled as? Bool) ?? false
                if watch {
                    o.picked = flag(control,"AXSelected").map { $0 ? "1" : "0" }
                    var point:CFTypeRef?, size:CFTypeRef?
                    if AXUIElementCopyAttributeValue(control,kAXPositionAttribute as CFString,&point) == .success,
                       AXUIElementCopyAttributeValue(control,kAXSizeAttribute as CFString,&size) == .success {
                        o.moved = String(describing:point) + String(describing:size)
                    }
                }
                if (role as? String) == "AXPopUpButton" {
                    guard elements(control,"AXChildren") != nil else { return nil }
                    o.menuOpen = openMenu(control) != nil
                }
            case .gone: o.present = false
            case .absent,.failed: return nil
            }
        }
        if let mark {
            switch read(mark,"AXMenuItemMarkChar") {
            case .value(let v): o.mark = (v as? String) ?? ""
            case .absent: o.mark = ""
            case .gone,.failed: return nil
            }
        }
        return o
    }

    static func sleep(_ delay:Duration) async -> Bool {
        do { try await Task.sleep(for:delay); return true } catch { return false }
    }

    // MARK: Language and selection

    /// English localisation the app will use, and File and Edit in its menu bar.
    static func english(_ origin:AppIdentity) -> Bool {
        guard let running = NSRunningApplication(processIdentifier:origin.pid), let url = running.bundleURL,
              let bundle = Bundle(url:url) else { return false }
        let own = CFPreferencesCopyAppValue("AppleLanguages" as CFString,origin.bundle as CFString) as? [String]
        let preferences = own ?? Locale.preferredLanguages
        let localisation = bundle.localizations.isEmpty ? bundle.developmentLocalization :
            Bundle.preferredLocalizations(from:bundle.localizations,forPreferences:preferences).first
        let app = AXUIElementCreateApplication(origin.pid)
        var titles = [String]()
        if case .value(let bar) = read(app,"AXMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID(),
           let items = elements(bar as! AXUIElement,"AXChildren") {
            titles = items.prefix(20).compactMap { text($0,"AXTitle") }
        }
        return AgentWide.english(localisation:localisation,menuTitles:titles)
    }

    static func rowName(_ row:AXUIElement) -> String {
        for key in ["AXTitle","AXDescription"] { if let t = text(row,key), !t.isEmpty { return t } }
        for child in elements(row,"AXChildren")?.prefix(4) ?? [] {
            if let t = text(child,"AXTitle"), !t.isEmpty { return t }
            if case .value(let v) = read(child,"AXValue"), let t = v as? String, !t.isEmpty { return t }
            for cell in elements(child,"AXChildren")?.prefix(4) ?? [] {
                if case .value(let v) = read(cell,"AXValue"), let t = v as? String, !t.isEmpty { return t }
            }
        }
        return ""
    }

    /// The selected rows or items of the focused list in the bound window:
    /// a count and the first two names, kept in memory only. Unreadable when
    /// the focus is elsewhere or holds no row selection.
    static func selection(_ origin:AppIdentity,window:AXUIElement) -> AgentWide.Selection {
        let app = AXUIElementCreateApplication(origin.pid)
        guard case .value(let f) = read(app,"AXFocusedUIElement"), CFGetTypeID(f) == AXUIElementGetTypeID() else { return .init() }
        let focus = f as! AXUIElement
        guard case .value(let w) = read(focus,"AXWindow"), CFGetTypeID(w) == AXUIElementGetTypeID(), CFEqual(w,window) else { return .init() }
        for key in ["AXSelectedRows","AXSelectedChildren"] {
            if case .value(let v) = read(focus,key), let rows = v as? [AXUIElement] {
                return .init(count:rows.count,names:rows.prefix(2).map(rowName))
            }
        }
        return .init()
    }

    /// Finder, or a control inside a toolbar, acts on the selection.
    private static func selectionPress(_ node:AXUIElement,bundle:String) -> Bool {
        if bundle.lowercased() == "com.apple.finder" { return true }
        var current = node
        for _ in 0..<5 {
            guard case .value(let p) = read(current,"AXParent"), CFGetTypeID(p) == AXUIElementGetTypeID() else { return false }
            current = p as! AXUIElement
            if text(current,"AXRole") == "AXToolbar" { return true }
        }
        return false
    }

    // MARK: Press

    @MainActor final class PressProof {
        let node:AXUIElement
        let item:ScreenSnapshot.Element
        let control:AgentWide.Control
        let selection:AgentWide.Selection?
        let detail:String
        /// A press the person named by number (core/NumberOverlay.swift), and whether web content may be pressed.
        let numbered:Bool
        let web:Bool
        /// A press from a bundled pack's recipe on that pack's own web page (core/PackWeb.swift).
        let packWeb:Bool
        /// The decision said a card is needed, whatever else is true.
        let consequential:Bool
        fileprivate var consumed = false
        fileprivate init(node:AXUIElement,item:ScreenSnapshot.Element,control:AgentWide.Control,
                         selection:AgentWide.Selection?,detail:String,numbered:Bool = false,web:Bool = false,
                         packWeb:Bool = false,consequential:Bool = true) {
            self.node = node
            self.item = item
            self.control = control
            self.selection = selection
            self.detail = detail
            self.numbered = numbered
            self.web = web
            self.packWeb = packWeb
            self.consequential = consequential
        }
    }

    /// The live Control for a node, built by the same core function the stand-ins use.
    private static func control(_ node:AXUIElement,item:ScreenSnapshot.Element,screen:ScreenSnapshot,
                                origin:AppIdentity,window:AXUIElement,numbered:Bool = false) -> AgentWide.Control? {
        guard let match = describe(node,numbered:numbered), match.frame == item.frame, let labels = names(node),
              let subrole = text(node,"AXSubrole"), let tag = text(node,"AXDOMTag"), let sheet = sheet(window) else { return nil }
        let live = AgentWide.Live(labels:labels,subrole:subrole,web:!tag.isEmpty,secure:IsSecureEventInputEnabled(),
                                  sheet:sheet,vision:item.source == .vision)
        return AgentWide.control(role:match.role,item:item,in:screen,live:live,ownApp:origin.pid == getpid())
    }

    /// `node` is the element the executor already re-resolved by slot, frame
    /// and hit test in the bound window. Only a reviewed decision qualifies.
    static func pressProof(_ node:AXUIElement,item:ScreenSnapshot.Element,screen:ScreenSnapshot,
                           origin:AppIdentity,window:AXUIElement,number:Int? = nil,web:Bool = false,
                           review:Bool = false,packWeb:Bool = false) -> PressProof? {
        let numbered = number != nil
        guard let control = control(node,item:item,screen:screen,origin:origin,window:window,numbered:numbered || packWeb),
              case .review(let decided) = AgentWide.press(control,numbered:numbered,web:web,packWeb:packWeb) else { return nil }
        // A language Proxa cannot read for risky words is always reviewed.
        let consequential = decided || review
        let selection = selectionPress(node,bundle:origin.bundle) ? selection(origin,window:window) : nil
        guard let detail = AgentWide.pressDetail(app:origin.name ?? screen.app,role:control.role,label:item.label,
                                                 labels:control.labels,selection:selection?.line,
                                                 consequential:consequential,number:number,
                                                 host:packWeb ? screen.host : nil,
                                                 savesFile:packWeb && PackWeb.savesFile(item.label)) else { return nil }
        return PressProof(node:node,item:item,control:control,selection:selection,detail:detail,
                          numbered:numbered,web:web,packWeb:packWeb,consequential:consequential)
    }

    /// One AXPress after the card's decision holds again on a fresh read, then
    /// observation only. Nil means nothing was dispatched. A list the press
    /// opened is always closed; opening it is told as such, not as success.
    static func press(_ proof:PressProof,origin:AppIdentity,screen:ScreenSnapshot,window:AXUIElement,
                      current:@MainActor () -> Bool) async -> (verdict:AgentWide.Verdict,undo:AgentWide.Undo,note:String?)? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        guard current(), let now = control(proof.node,item:proof.item,screen:screen,origin:origin,window:window,
                                           numbered:proof.numbered || proof.packWeb),
              AgentWide.pressUnchanged(card:proof.control,now:now,numbered:proof.numbered,web:proof.web,packWeb:proof.packWeb),
              proof.selection.map({ AgentWide.selectionUnchanged($0,selection(origin,window:window)) }) ?? true,
              let before = observe(origin,window:window,control:proof.node), before.front, before.present == true,
              current() else { return nil }
        let status = AXUIElementPerformAction(proof.node,kAXPressAction as CFString)
        guard status == .success || status == .cannotComplete else { return nil }
        let raw = await AgentWide.verify(before:before,live:current,sleep:sleep,
                                         sample:{ observe(origin,window:window,control:proof.node) },
                                         close:{ closeMenu(proof.node) })
        let verdict = AgentWide.pressOutcome(role:proof.control.role,verdict:raw)
        let note = verdict != raw ? AgentWide.openedMenu : nil
        var undo = AgentWide.Undo.none
        if case .effect = verdict, let after = observe(origin,window:window,control:proof.node) {
            undo = AgentWide.undo(pressed:proof.control.role,label:proof.item.label,before:before.value,after:after.value)
        }
        return (verdict,undo,note)
    }

    // MARK: Choosing in a pop-up

    @MainActor final class ChoiceProof {
        let node:AXUIElement
        let item:ScreenSnapshot.Element
        let control:AgentWide.Control
        let wanted:String
        let before:String
        let detail:String
        fileprivate var consumed = false
        fileprivate init(node:AXUIElement,item:ScreenSnapshot.Element,control:AgentWide.Control,wanted:String,
                         before:String,detail:String) {
            self.node = node
            self.item = item
            self.control = control
            self.wanted = wanted
            self.before = before
            self.detail = detail
        }
    }

    /// What a pop-up button shows now (its AXValue), or nil when unreadable or empty.
    static func shown(_ node:AXUIElement) -> String? {
        guard case .value(let v) = read(node,"AXValue"), let value = v as? String, !value.isEmpty else { return nil }
        return value
    }

    /// The decision is AgentReach.choose, on the same Control the press path builds.
    static func choiceProof(_ node:AXUIElement,item:ScreenSnapshot.Element,screen:ScreenSnapshot,wanted:String,
                            origin:AppIdentity,window:AXUIElement) -> ChoiceProof? {
        guard let control = control(node,item:item,screen:screen,origin:origin,window:window),
              control.role == "AXPopUpButton", let before = shown(node),
              case .review(let consequential) = AgentReach.choose(control,wanted:wanted,current:before),
              let detail = AgentReach.chooseDetail(app:origin.name ?? screen.app,popup:item.label,item:wanted,
                                                   current:before,consequential:consequential) else { return nil }
        return ChoiceProof(node:node,item:item,control:control,wanted:wanted,before:before,detail:detail)
    }

    static func flag(_ element:AXUIElement,_ key:String) -> Bool? {
        if case .value(let v) = read(element,key) { return v as? Bool }
        return nil
    }

    /// The items of the list the pop-up opened, with their nodes from the same single read, so the item
    /// AgentReach.pickItem chose is the node that is pressed.
    static func listed(_ menu:AXUIElement) -> (items:[AgentReach.PopupItem],nodes:[AXUIElement])? {
        guard let children = elements(menu,"AXChildren") else { return nil }
        var items = [AgentReach.PopupItem]()
        var nodes = [AXUIElement]()
        for child in children.prefix(200) {
            guard let role = text(child,"AXRole"), role == "AXMenuItem", let title = text(child,"AXTitle"),
                  let kids = elements(child,"AXChildren") else { return nil }
            var item = AgentReach.PopupItem(title:title)
            item.enabled = flag(child,"AXEnabled") ?? false
            item.hidden = flag(child,"AXHidden") ?? false
            item.submenu = !kids.isEmpty
            item.separator = title.isEmpty
            items.append(item)
            nodes.append(child)
        }
        return (items,nodes)
    }

    /// One press to open the list, one press on the single exact item, then a read of the pop-up's own
    /// value. The list is closed on every outcome that leaves it open. Nil means nothing was pressed.
    static func choose(_ proof:ChoiceProof,origin:AppIdentity,screen:ScreenSnapshot,window:AXUIElement,
                       current:@MainActor () -> Bool) async -> (verdict:AgentWide.Verdict,note:String)? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        guard current(), let now = control(proof.node,item:proof.item,screen:screen,origin:origin,window:window),
              AgentWide.pressUnchanged(card:proof.control,now:now), shown(proof.node) == proof.before,
              let start = observe(origin,window:window,control:proof.node), start.front, start.present == true,
              start.menuOpen != true, current() else { return nil }
        let opened = AXUIElementPerformAction(proof.node,kAXPressAction as CFString)
        guard opened == .success || opened == .cannotComplete else { return nil }
        defer { closeMenu(proof.node) }
        var menu:AXUIElement?
        for delay in [Duration.milliseconds(60),.milliseconds(90),.milliseconds(140),.milliseconds(200)] {
            guard current(), await sleep(delay), current() else { return (.cancelled,AgentWide.pressedNoChange) }
            if let found = openMenu(proof.node) { menu = found; break }
        }
        guard let menu, let list = listed(menu), let index = AgentReach.pickItem(proof.wanted,in:list.items),
              text(list.nodes[index],"AXTitle") == proof.wanted, current() else { return (.none,AgentReach.choiceNotFound) }
        let pressed = AXUIElementPerformAction(list.nodes[index],kAXPressAction as CFString)
        guard pressed == .success || pressed == .cannotComplete else { return (.none,AgentWide.chosenNoChange) }
        for delay in AgentWide.delays {
            guard current(), await sleep(delay), current() else { return (.cancelled,AgentWide.chosenNoChange) }
            if AgentReach.chosen(before:proof.before,after:shown(proof.node),wanted:proof.wanted) {
                return (.effect(.value),AgentWide.chosenNoChange)
            }
        }
        return (.none,AgentWide.chosenNoChange)
    }

    // MARK: Reading

    /// The window title, for describeScreen. Masked by the caller's rule, never logged.
    static func windowTitle(_ window:AXUIElement) -> String? {
        guard let title = text(window,"AXTitle"), !title.isEmpty else { return nil }
        return title
    }

    /// A pinned control's own AXValue as text. Nil for a secure field, a secure subrole or an unreadable value.
    static func valueText(_ node:AXUIElement) -> (raw:String?,secure:Bool)? {
        guard let role = text(node,"AXRole"), let subrole = text(node,"AXSubrole") else { return nil }
        let secure = IsSecureEventInputEnabled() || subrole.contains("Secure") || role.contains("Secure")
        guard !secure else { return (nil,true) }
        switch read(node,"AXValue") {
        case .value(let v):
            if let t = v as? String { return (t,false) }
            if let n = v as? NSNumber { return (n.stringValue,false) }
            return (nil,false)
        case .absent: return (nil,false)
        case .gone,.failed: return nil
        }
    }

    /// The selected text of the focused native field in the bound window. Never from a secure field.
    static func selectedText(_ origin:AppIdentity,window:AXUIElement) -> (raw:String?,secure:Bool)? {
        let app = AXUIElementCreateApplication(origin.pid)
        guard case .value(let f) = read(app,"AXFocusedUIElement"), CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        let focus = f as! AXUIElement
        guard case .value(let w) = read(focus,"AXWindow"), CFGetTypeID(w) == AXUIElementGetTypeID(), CFEqual(w,window),
              let role = text(focus,"AXRole"), let subrole = text(focus,"AXSubrole"), let tag = text(focus,"AXDOMTag"),
              tag.isEmpty, ["AXTextArea","AXTextField","AXComboBox"].contains(role) else { return nil }
        guard !IsSecureEventInputEnabled(), !subrole.contains("Secure") else { return (nil,true) }
        guard case .value(let v) = read(focus,"AXSelectedText"), let selected = v as? String else { return ("",false) }
        return (String(selected.prefix(AgentReach.readLimit * 2)),false)
    }

    // MARK: Opening a link

    /// The default browser for this address through the same launch checks every app open uses: an
    /// installed, signed, regular app that is not on the prohibited list. Nil means refuse.
    static func defaultBrowser(for url:URL) -> LaunchTarget? {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen:url) else { return nil }
        let name = app.deletingPathExtension().lastPathComponent
        guard let target = LaunchTarget.resolve(name), target.url.path == app.path else { return nil }
        return target
    }

    /// The one Launch Services handoff. The page is not inspected, so the caller reports it unverified.
    static func open(_ url:URL,in browser:LaunchTarget) -> Bool {
        guard browser.valid() else { return false }
        NSWorkspace.shared.open([url],withApplicationAt:browser.url,configuration:NSWorkspace.OpenConfiguration(),
                                completionHandler:nil)
        return true
    }

    // MARK: Undo a checkbox

    @MainActor final class ToggleUndo {
        let node:AXUIElement
        let record:AgentWide.ToggleRecord
        init(node:AXUIElement,record:AgentWide.ToggleRecord) {
            self.node = node
            self.record = record
        }
    }

    /// The decision is AgentWide.toggleValid on a fresh reading.
    static func valid(_ toggle:ToggleUndo,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) -> Bool {
        let r = toggle.record
        let centre = CGPoint(x:r.frame.midX,y:r.frame.midY)
        let match = describe(toggle.node)
        let hit = ControlLookup.hit(centre,app:AXUIElementCreateApplication(origin.pid),window:onset.focus.window)
        let live = AgentWide.ToggleLive(window:binding.window.id,role:match?.role,labels:match?.labels ?? [],
                                        frame:match?.frame,bounds:binding.window.bounds,state:state(toggle.node),
                                        hit:hit.map { CFEqual($0,toggle.node) } ?? false,
                                        sheet:sheet(onset.focus.window) ?? true,webFocus:onset.focus.area != nil)
        return AgentWide.toggleValid(r,live)
    }

    static func undoToggle(_ toggle:ToggleUndo,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                           current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard case .toggle(_,let wanted,_) = toggle.record.undo, current(),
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
        let canonical:String
        let code:CGKeyCode
        let flags:CGEventFlags
        let layout:String?
        let selection:AgentWide.Selection
        let detail:String
        fileprivate var consumed = false
        fileprivate init(canonical:String,code:CGKeyCode,flags:CGEventFlags,layout:String?,
                         selection:AgentWide.Selection,detail:String) {
            self.canonical = canonical
            self.code = code
            self.flags = flags
            self.layout = layout
            self.selection = selection
            self.detail = detail
        }
    }

    private static let namedCodes:[String:Int] = [
        "up":kVK_UpArrow,"down":kVK_DownArrow,"left":kVK_LeftArrow,"right":kVK_RightArrow,"tab":kVK_Tab,"space":kVK_Space,
        "f1":kVK_F1,"f2":kVK_F2,"f3":kVK_F3,"f4":kVK_F4,"f5":kVK_F5,"f6":kVK_F6,
        "f7":kVK_F7,"f8":kVK_F8,"f9":kVK_F9,"f10":kVK_F10,"f11":kVK_F11,"f12":kVK_F12
    ]

    /// The current layout's identifier and, for these modifiers, what each
    /// non-keypad key types without Command and what the app receives with
    /// every modifier the shortcut posts.
    private static func layout(_ modifiers:Set<String>) -> (id:String?,rows:[AgentWide.KeyRow])? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source,kTISPropertyUnicodeKeyLayoutData) else { return nil }
        var id:String?
        if let pointer = TISGetInputSourceProperty(source,kTISPropertyInputSourceID) {
            id = Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
        }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var other:UInt32 = 0
        if modifiers.contains("shift") { other |= UInt32(shiftKey >> 8) }
        if modifiers.contains("opt") { other |= UInt32(optionKey >> 8) }
        if modifiers.contains("ctrl") { other |= UInt32(controlKey >> 8) }
        let all = other | (modifiers.contains("cmd") ? UInt32(cmdKey >> 8) : 0)
        var rows = [AgentWide.KeyRow]()
        // The layout bytes belong to `data`, which belongs to `source`. An optimised build may release both after
        // their last visible use, so they are held until the whole translation loop is done.
        withExtendedLifetime((source,data)) {
        bytes.withMemoryRebound(to:UCKeyboardLayout.self,capacity:1) { layout in
            func type(_ key:Int,_ state:UInt32) -> String {
                var dead:UInt32 = 0
                var length = 0
                var units = [UniChar](repeating:0,count:4)
                let status = UCKeyTranslate(layout,UInt16(key),UInt16(kUCKeyActionDown),state,UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysBit),&dead,4,&length,&units)
                guard status == noErr, length == 1 else { return "" }
                return String(utf16CodeUnits:units,count:length)
            }
            for key in 0..<128 where !(65...92).contains(key) {
                rows.append(AgentWide.KeyRow(code:key,base:type(key,other),command:type(key,all)))
            }
        }
        }
        return (id,rows)
    }

    /// The key code for a keystroke on the current layout, decided by
    /// AgentWide.layoutKey and re-checked as the delivered shortcut.
    private static func key(_ stroke:AgentWide.Keystroke,canonical:String) -> (code:CGKeyCode,layout:String?)? {
        guard let current = layout(stroke.modifiers) else { return nil }
        if let named = stroke.named { return namedCodes[named].map { (CGKeyCode($0),current.id) } }
        guard let character = stroke.character, let code = AgentWide.layoutKey(character,rows:current.rows),
              let row = current.rows.first(where:{ $0.code == code }),
              AgentWide.deliveredSafe(reviewed:canonical,delivered:AgentWide.delivered(stroke,character:row.command))
        else { return nil }
        return (CGKeyCode(code),current.id)
    }

    /// The live menu item that owns this key in the app's menu bar, read from AXMenuItemCmdChar and
    /// AXMenuItemCmdModifiers with the bounded 0.05 second reads, under the walk budget in `MenuKeyWalk` (item cap,
    /// depth and an overall deadline of about 100 ms). A failed read, the cap or the deadline is `.incomplete`.
    static func menuOwner(pid:pid_t,stroke:AgentWide.Keystroke) -> MenuKeyWalk.Outcome {
        let app = AXUIElementCreateApplication(pid)
        guard case .value(let bar) = read(app,"AXMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return .incomplete }
        var elements = [bar as! AXUIElement]
        return MenuKeyWalk.owner(stroke:stroke,now:{ ProcessInfo.processInfo.systemUptime },read:{ index in
            guard elements.indices.contains(index) else { return nil }
            let node = elements[index]
            guard let char = text(node,"AXMenuItemCmdChar"), let title = text(node,"AXTitle"),
                  let kids = Self.elements(node,"AXChildren") else { return nil }
            var mask = 0
            switch read(node,"AXMenuItemCmdModifiers") {
            case .value(let raw): mask = (raw as? NSNumber)?.intValue ?? 0
            case .absent: mask = 0
            case .gone,.failed: return nil
            }
            var indexes = [Int]()
            for kid in kids {
                elements.append(kid)
                indexes.append(elements.count - 1)
            }
            return MenuKeyWalk.Node(char:char,mask:mask,title:title,children:indexes)
        })
    }

    /// `ownerAccepts`: when set, the live menu item that owns the key must exist and its title must pass, which is
    /// how a zoom shortcut proves that the key really is Zoom In, Zoom Out or Actual Size in this app.
    static func shortcutProof(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,window:AXUIElement,
                              ownerAccepts:((String) -> Bool)? = nil) -> ShortcutProof? {
        guard step.op == .key, screen.host == nil, origin.pid != getpid(), !AgentWide.refusedApp(origin.bundle),
              let sheet = sheet(window),
              AgentWide.shortcutAllowed(sheet:sheet,secureInput:IsSecureEventInputEnabled(),front:MacWorkspace().active == origin),
              let pack = AppPacks.trusted.pack(bundle:origin.bundle,host:nil),
              let choice = AgentWide.shortcut(step.text,pack:pack),
              let stroke = AgentWide.keystroke(choice.canonical),
              let found = key(stroke,canonical:choice.canonical) else { return nil }
        let walk = menuOwner(pid:origin.pid,stroke:stroke)
        // A walk that ran out of budget or failed a read says nothing, so the key is refused.
        guard walk != .incomplete else { return nil }
        var owner:String?
        if case .owner(let title) = walk { owner = title }
        if let ownerAccepts { guard let owner, ownerAccepts(owner) else { return nil } }
        // A key whose live menu item has risky wording (Eject, Delete, Send and so on) is never sent from notes.
        if let owner, PackRisk.risky(owner) { return nil }
        let selected = selection(origin,window:window)
        guard let detail = AgentWide.shortcutDetail(app:origin.name ?? screen.app,pack:pack.name,choice:choice,
                                                    selection:selected.line,menuTitle:owner) else { return nil }
        var flags = CGEventFlags()
        if stroke.modifiers.contains("cmd") { flags.insert(.maskCommand) }
        if stroke.modifiers.contains("ctrl") { flags.insert(.maskControl) }
        if stroke.modifiers.contains("opt") { flags.insert(.maskAlternate) }
        if stroke.modifiers.contains("shift") { flags.insert(.maskShift) }
        return ShortcutProof(canonical:choice.canonical,code:found.code,flags:flags,layout:found.layout,
                             selection:selected,detail:detail)
    }

    /// Posted to the bound process only, never globally, only while it is
    /// frontmost, secure input is off, no sheet is attached, and the layout and
    /// selection are the ones the card showed. Nil means nothing was posted.
    static func post(_ proof:ShortcutProof,origin:AppIdentity,window:AXUIElement,
                     current:@MainActor () -> Bool) async -> AgentWide.Verdict? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        guard let stroke = AgentWide.keystroke(proof.canonical), let again = key(stroke,canonical:proof.canonical),
              again.code == proof.code, AgentWide.sameLayout(card:proof.layout,now:again.layout),
              AgentWide.selectionUnchanged(proof.selection,selection(origin,window:window)),
              let sheet = sheet(window) else { return nil }
        let source = CGEventSource(stateID:.privateState)
        guard current(), let down = CGEvent(keyboardEventSource:source,virtualKey:proof.code,keyDown:true),
              let up = CGEvent(keyboardEventSource:source,virtualKey:proof.code,keyDown:false) else { return nil }
        down.flags = proof.flags
        up.flags = proof.flags
        guard let before = observe(origin,window:window,control:nil), current(),
              AgentWide.shortcutAllowed(sheet:sheet,secureInput:IsSecureEventInputEnabled(),
                                        front:before.front && MacWorkspace().active == origin &&
                                            NSRunningApplication(processIdentifier:origin.pid)?.isActive == true)
        else { return nil }
        down.postToPidTracked(origin.pid)
        up.postToPidTracked(origin.pid)
        return await AgentWide.verify(before:before,live:current,sleep:sleep,
                                      sample:{ observe(origin,window:window,control:nil) })
    }
}
