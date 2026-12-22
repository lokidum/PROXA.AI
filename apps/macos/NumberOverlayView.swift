import AppKit
import Carbon.HIToolbox

/// The numbered badges for the front window of any app Proxa may read (core/NumberOverlay.swift decides
/// everything; this file only draws and watches). One click-through panel per display, hidden from screen
/// sharing and recording, never in the accessibility tree, and gone on any change, on Stop and after 30 seconds
/// of quiet. A number is never acted on from here: a press goes through AgentExecutor like any other step.
@MainActor final class NumberOverlayController {
    private(set) var session:NumberOverlay.Session?
    private var panels:[NumberPanel] = []
    private var timer:Timer?
    private var scrollMonitor:Any?
    private var focus:AXUIElement?
    private var announce:(String) -> Void = { _ in }
    private var observer:AXObserver?
    private var notices:[NSObjectProtocol] = []
    private static var listeners = [ObjectIdentifier:@MainActor (CFString,AXUIElement) -> Void]()

    var live:Bool { session?.live == true }

    /// A clock that keeps counting while the Mac sleeps. A step backwards is caught by the session itself.
    static func now() -> TimeInterval { Date().timeIntervalSinceReferenceDate }

    /// The size the badges are laid out for: the "Larger number badges" choice in Settings. macOS gives the app no
    /// larger text size to read (the body font stays 13 points), so the person chooses 1x, 1.5x or 2x there.
    static var scale:CGFloat { NumberOverlay.BadgeSize.stored(UserDefaults.standard.string(forKey:NumberOverlay.BadgeSize.key)).scale }

    /// Draws the first page of a fresh snapshot. Returns the session, or nil when there is nothing to number.
    @discardableResult
    func show(_ snapshot:ScreenSnapshot,origin:AppIdentity,announce:@escaping (String) -> Void) -> NumberOverlay.Session? {
        end(.focus,told:true)
        self.announce = announce
        let items = NumberOverlay.select(snapshot,occluders:Self.occluders(over:snapshot))
        let made = NumberOverlay.Session(snapshot:snapshot,items:items,scale:Self.scale,now:Self.now())
        guard made.live else { return nil }
        session = made
        focus = Self.focusedElement(origin.pid)
        draw()
        watch(pid:origin.pid)
        // The app reported too little to be watched, or something ended the numbers already.
        guard session != nil else { return nil }
        say(page:made)
        return made
    }

    func turn(forward:Bool) -> Bool {
        guard var current = session, current.turn(forward:forward,now:Self.now()) else { return false }
        session = current
        draw()
        say(page:current)
        return true
    }

    func touch() {
        session?.touch(now:Self.now())
    }

    /// Hides the badges and makes every number unusable at once. `told` is true when the caller says its own line
    /// about it. Otherwise, when badges were showing and the person did not choose a number, say hide or press Stop,
    /// "Numbers hidden" is announced for VoiceOver (core/NumberOverlay.swift, `announcesEnd`).
    func end(_ reason:NumberOverlay.Change,told:Bool = false) {
        let showing = !panels.isEmpty
        defer {
            if NumberOverlay.announcesEnd(reason,showing:showing,told:told) {
                NSAccessibility.post(element:NSApp as Any,notification:.announcementRequested,
                                     userInfo:[.announcement:NumberOverlay.endedLine,
                                               .priority:NSAccessibilityPriorityLevel.medium.rawValue])
            }
        }
        if var current = session { current.note(reason); session = nil }
        timer?.invalidate()
        timer = nil
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        for notice in notices {
            NSWorkspace.shared.notificationCenter.removeObserver(notice)
            NotificationCenter.default.removeObserver(notice)
        }
        notices.removeAll()
        if let observer {
            Self.listeners[ObjectIdentifier(observer)] = nil
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
        observer = nil
        focus = nil
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
    }

    // MARK: Watching

    private func watch(pid:pid_t) {
        // Common modes, so the check still runs while a menu is open or a scroll is tracking.
        let tick = Timer(timeInterval:0.25,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        tick.tolerance = 0.1
        RunLoop.main.add(tick,forMode:.common)
        timer = tick
        // Any wheel or trackpad scroll anywhere ends the numbers, because every frame is then out of date.
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching:.scrollWheel) { [weak self] _ in
            Task { @MainActor in self?.end(.scroll) }
        }
        // Keyboard and app-driven scrolling, layout changes and a destroyed element end them too.
        watchTree(pid:pid)
        let work = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.screensDidSleepNotification] {
            notices.append(work.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated { self?.end(.focus) }
            })
        }
        notices.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,
                                                              object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.end(.window(nil)) }
        })
    }

    private func watchTree(pid:pid_t) {
        var created:AXObserver?
        guard AXObserverCreate(pid,{ observer,element,name,_ in
            MainActor.assumeIsolated { NumberOverlayController.listeners[ObjectIdentifier(observer)]?(name,element) }
        },&created) == .success, let created else { return end(.focus,told:true) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.05)
        var added = 0
        for name in [kAXValueChangedNotification,kAXLayoutChangedNotification,kAXUIElementDestroyedNotification,
                     kAXWindowMovedNotification,kAXWindowResizedNotification,kAXSelectedChildrenChangedNotification,
                     kAXFocusedUIElementChangedNotification,kAXFocusedWindowChangedNotification] {
            if AXObserverAddNotification(created,app,name as CFString,nil) == .success { added += 1 }
        }
        // An app that reports nothing cannot be trusted to say when it scrolled, so the numbers do not show.
        guard added >= 3 else { return end(.focus,told:true) }
        Self.listeners[ObjectIdentifier(created)] = { [weak self] name,element in
            guard let self else { return }
            if (name as String) == kAXValueChangedNotification {
                // Only a scroll bar. Typing in a field changes values all the time and ends nothing by itself.
                var role:CFTypeRef?
                AXUIElementSetMessagingTimeout(element,0.02)
                let status = AXUIElementCopyAttributeValue(element,kAXRoleAttribute as CFString,&role)
                guard status != .success || (role as? String) == kAXScrollBarRole else { return }
            }
            self.end(.scroll)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(created),.commonModes)
        observer = created
    }

    private func check() {
        guard var current = session else { return end(.focus) }
        let now = Self.now()
        if IsSecureEventInputEnabled() { return end(.focus) }
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier == current.pid else {
            return end(.app(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1))
        }
        let window = ScreenBinding.frontWindow(current.pid)
        if window != current.window { return end(.window(window)) }
        let element = Self.focusedElement(current.pid)
        if !Self.same(element,focus) { return end(.focus) }
        current.tick(now:now)
        if !current.live { session = nil; return end(.focus) }
        session = current
    }

    private static func focusedElement(_ pid:pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.05)
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,kAXFocusedUIElementAttribute as CFString,&value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func same(_ a:AXUIElement?,_ b:AXUIElement?) -> Bool {
        switch (a,b) {
        case (nil,nil): return true
        case (let x?,let y?): return CFEqual(x,y)
        default: return false
        }
    }

    /// Windows drawn above the numbered window, in the screen's top left coordinates.
    static func occluders(over snapshot:ScreenSnapshot) -> [CGRect] {
        var found:[CGRect] = []
        for window in PointerOcclusion.current().windows {
            if window.id == snapshot.window.id { break }
            if window.visible, window.bounds.intersects(snapshot.window.bounds) { found.append(window.bounds) }
        }
        return found
    }

    // MARK: Drawing

    private func say(page current:NumberOverlay.Session) {
        announce(NumberOverlay.announcement(count:current.shown,page:current.page,pages:current.pages,partial:current.partial,
                                            unnumbered:current.dropped))
    }

    private func draw() {
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        guard let current = session, current.live,
              let top = ScreenBinding.currentDisplays().first?.frame.maxY else { return }
        for screen in NSScreen.screens {
            let local = current.badges.compactMap { badge -> NumberBadgeView.Mark? in
                // Top left screen coordinates to this display's own bottom left ones.
                let box = CGRect(x:badge.rect.minX,y:top-badge.rect.maxY,width:badge.rect.width,height:badge.rect.height)
                guard box.intersects(screen.frame) else { return nil }
                return NumberBadgeView.Mark(number:badge.number,rect:box.offsetBy(dx:-screen.frame.minX,dy:-screen.frame.minY))
            }
            guard !local.isEmpty else { continue }
            let panel = NumberPanel(frame:screen.frame)
            panel.contentView = NumberBadgeView(frame:CGRect(origin:.zero,size:screen.frame.size),marks:local,scale:current.scale)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }
}

private final class NumberPanel: NSPanel {
    init(frame:CGRect) {
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .floating
        // Never in a screen recording or a shared screen.
        sharingType = .none
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        // The count is announced once instead. Forty badges must not become forty things to swipe through.
        setAccessibilityElement(false)
        setFrame(frame,display:false)
    }

    override var canBecomeKey:Bool { false }
    override var canBecomeMain:Bool { false }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect { frameRect }
}

private final class NumberBadgeView: NSView {
    struct Mark { let number:Int; let rect:CGRect }
    private let marks:[Mark]
    /// The session's badge size, so the number fits the badge it was laid out for.
    private let scale:CGFloat

    init(frame:CGRect,marks:[Mark],scale:CGFloat) {
        self.marks = marks
        self.scale = scale.isFinite ? min(2.5,max(1,scale)) : 1
        super.init(frame:frame)
        setAccessibilityElement(false)
    }

    @available(*,unavailable) required init?(coder:NSCoder) { nil }
    override var isFlipped:Bool { false }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect:NSRect) {
        // Black on white is 21 to 1, far above the 7 to 1 aimed for, with or without Increase Contrast.
        // The badge is opaque, so Reduce Transparency changes nothing. Increase Contrast thickens the outline.
        let thick = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let font = NSFont.systemFont(ofSize:NumberOverlay.minimumFont * scale,weight:.bold)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let text:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor.white,.paragraphStyle:style]
        for mark in marks where mark.rect.intersects(dirtyRect) {
            let path = NSBezierPath(roundedRect:mark.rect,xRadius:mark.rect.height / 4,yRadius:mark.rect.height / 4)
            NSColor.black.setFill()
            path.fill()
            NSColor.white.setStroke()
            path.lineWidth = thick ? 2.5 : 1.5
            path.stroke()
            let label = String(mark.number) as NSString
            let size = label.size(withAttributes:text)
            let line = CGRect(x:mark.rect.minX,y:mark.rect.midY - size.height / 2,width:mark.rect.width,height:size.height)
            label.draw(in:line,withAttributes:text)
        }
    }
}

// MARK: Spoken numbers

@MainActor extension App {
    /// "Show numbers", "click 14", "next numbers" and "hide numbers" for the front window of another app.
    /// Returns false when this is not a numbers command for the front app, so the caller carries on.
    func handleNumbers(_ spoken:NumberOverlay.Spoken,clean:Bool = false) -> Bool {
        func say(_ text:String) {
            waitForDrive()
            bubble.showRetryCue(text,duration:.seconds(4))
            report(text)
        }
        if case .hide = spoken {
            guard numberOverlay.live else { say(NumberOverlay.notShowing); return true }
            numberOverlay.end(.focus,told:true)
            say(NumberOverlay.hidden)
            return true
        }
        if case .next = spoken {
            guard numberOverlay.live else { say(NumberOverlay.notShowing); return true }
            if !numberOverlay.turn(forward:true) { say(NumberOverlay.lastPage) }
            return true
        }
        if case .previous = spoken {
            guard numberOverlay.live else { say(NumberOverlay.notShowing); return true }
            if !numberOverlay.turn(forward:false) { say(NumberOverlay.firstPage) }
            return true
        }
        if case .scan = spoken {
            // Only walks the numbers already showing. Nothing is read or pressed here.
            guard numberOverlay.live, let session = numberOverlay.session else { say(NumberOverlay.notShowing); return true }
            if !startNumbersScan(session) { say(NumberOverlay.scanNotNow) }
            return true
        }
        guard let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed else {
            if holdForAccessibility() { return true }
            numberOverlay.end(.focus,told:true)
            say(spoken == .show ? "Focus a supported window and repeat" : NumberOverlay.notShowing)
            return true
        }
        // Proxa's own panels keep their own numbers.
        if origin.pid == getpid() {
            if spoken == .show { openNumbers(); return true }
            say(NumberOverlay.notShowing)
            return true
        }
        if let why = NumberOverlay.refusal(bundle:origin.bundle,safari:SafariWeb.on) {
            // Said before any snapshot is read, so a protected app is never looked into to explain the refusal.
            numberOverlay.end(.focus,told:true)
            say(NumberOverlay.sentence(why))
            return true
        }
        let valid:@MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return !Task.isCancelled && self.pairAllowed && self.voice.recording && self.voice.inputRunning
        }
        pointLesson.cancel()
        clearSearchOffer()
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
            guard valid(), let snapshot = await SnapshotReader.read(origin,binding:binding,onset:onset), valid() else {
                self.numberOverlay.end(.focus,told:true)
                if !Task.isCancelled { say(NumberOverlay.couldNotRead) }
                return
            }
            switch spoken {
            case .show:
                let made = self.numberOverlay.show(snapshot,origin:origin) { say($0) }
                if made == nil { say(NumberOverlay.nothingToNumber) }
            case .choose(let number):
                await self.pressNumber(number,clean:clean,fresh:snapshot,origin:origin,binding:binding,onset:onset,valid:valid,say:say)
            case .hide,.next,.previous,.scan: break
            }
        }
        return true
    }

    /// A stop chosen in a numbers scan (apps/macos/SwitchInput.swift). It is "click N" for that number, never a clean
    /// one, so the card always shows: the window and the page are read again now, `NumberOverlay.decide` checks the
    /// number against the badges still showing, and the press goes through the executor like any numbered press.
    /// Stop ends it at any point (`revokeWork` changes the ticket and the work is cancelled).
    func pressScannedNumber(_ number:Int,showing id:UUID,hold:UUID) {
        func say(_ text:String) {
            waitForDrive()
            bubble.showRetryCue(text,duration:.seconds(4))
            report(text)
        }
        guard scanChoiceHold == hold else { return }
        // Until the press ends, its card is scanned by the switch, Cancel first, with the keyboard kept in Proxa.
        agentExecutor.switchCards(speed:TimeInterval(scanSpeed),returnTo:panel)
        guard scanPressAllowed, agentWork == nil, let session = numberOverlay.session, session.id == id, session.live,
              let origin = appWorkspace.active, origin.pid == session.pid, origin.pid != getpid(), origin.bundle == session.bundle,
              !IsSecureEventInputEnabled() else {
            say(NumberOverlay.outOfDate)
            releaseScanChoice(hold)
            return
        }
        if let why = NumberOverlay.refusal(bundle:origin.bundle,safari:SafariWeb.on) {
            numberOverlay.end(.focus,told:true)
            say(NumberOverlay.sentence(why))
            releaseScanChoice(hold)
            return
        }
        guard let window = LearningScreen.frontWindowSnapshot(origin.pid), window == session.window,
              let binding = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),
                                          pointer:pointerPoint,visible:model.pointerVisible),
              let onset = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(16))) else {
            numberOverlay.end(.focus,told:true)
            say(NumberOverlay.outOfDate)
            releaseScanChoice(hold)
            return
        }
        ticket = UUID()
        let mine = ticket
        // The same standing gates as a spoken number, checked now and again before the press.
        let valid:@MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return !Task.isCancelled && self.ticket == mine && self.appWorkspace.active == origin &&
                self.scanPressAllowed && self.scanChoiceHold == hold
        }
        pointLesson.cancel()
        clearSearchOffer()
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled { self.agentWork = nil }
                self.releaseScanChoice(hold)
            }
            guard valid(), let snapshot = await SnapshotReader.read(origin,binding:binding,onset:onset), valid() else {
                self.numberOverlay.end(.focus,told:true)
                if !Task.isCancelled { say(NumberOverlay.couldNotRead) }
                return
            }
            await self.pressNumber(number,clean:false,fresh:snapshot,origin:origin,binding:binding,onset:onset,valid:valid,say:say)
        }
    }

    /// The standing gates a spoken number keeps (`pairAllowed`), less the ones a switch scan changes on purpose:
    /// listening ends while Space drives the scan, and the scan's own panel page shows. Checked when a scan starts, when a
    /// number is chosen and again before the press.
    var scanPressAllowed:Bool {
        model.mode == .selfDrive && !model.recovered && !island.paused && !pointerDriver.active &&
        !model.practice && !model.guided && !model.checking && !model.meetingLive && !island.reading &&
        island.request == nil && island.imageImport == nil && !island.exclusive && island.undo == nil &&
        !IsSecureEventInputEnabled()
    }

    /// Ends what a scan choice held: cards go back to how they were, and a moment later the switch key is no longer
    /// kept, so the release of the press that answered the card lands in Proxa too.
    func releaseScanChoice(_ hold:UUID) {
        guard scanChoiceHold == hold else { return }
        agentExecutor.switchCards(speed:nil,returnTo:nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
            guard let self, self.scanChoiceHold == hold else { return }
            self.scanChoiceHold = nil
        }
    }

    private func pressNumber(_ number:Int,clean:Bool,fresh:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                             valid:@escaping @MainActor () -> Bool,say:(String) -> Void) async {
        let session = numberOverlay.session
        switch NumberOverlay.decide(number:number,session:session,fresh:fresh,occluders:NumberOverlayController.occluders(over:fresh)) {
        case .notShowing:
            say(NumberOverlay.notShowing)
        case .noSuchNumber(let asked,let count):
            numberOverlay.touch()
            say(NumberOverlay.noSuchNumber(asked,count:count))
        case .stale:
            numberOverlay.end(.focus,told:true)
            say(NumberOverlay.outOfDate)
        case .press(let item):
            let web = item.source == .web
            if web, !ExperimentalFlags.effective("proxa.numbers.web") {
                numberOverlay.touch()
                say(NumberOverlay.webSwitchOff)
                return
            }
            guard NumberOverlay.tier(item,bundle:origin.bundle) != .blocked,
                  fresh.elements.indices.contains(item.index),
                  let step = try? AgentStep.local(.press,[item.index],in:fresh) else {
                numberOverlay.end(.focus,told:true)
                say(NumberOverlay.outOfDate)
                return
            }
            // The numbers end before the press, so nothing can be pressed twice by a repeated number.
            numberOverlay.end(.pressed)
            let outcome = await agentExecutor.perform(step,screen:fresh,origin:origin,binding:binding,onset:onset,app:self,
                                                      authorised:valid,source:.numbered(number,clean:clean))
            guard valid(), outcome != .cancelled else { return }
            // A late approval that found the screen changed says so (core/ReRead.swift).
            say(outcome == .refused ? (ReRead.told(agentExecutor.refusal) ?? outcome.message) : outcome.message)
        }
    }
}
