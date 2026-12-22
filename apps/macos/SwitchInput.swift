import Cocoa
import Carbon

@MainActor extension App {
    func installSwitchInput() {
        guard scanMonitor == nil else { return }
        scanMonitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp]) { [weak self] event in
            guard event.keyCode == kVK_Space else { return event }
            let consumed = MainActor.assumeIsolated { self?.handleSwitch(event) == true }
            return consumed ? nil : event
        }
    }

    func handleSwitch(_ event:NSEvent) -> Bool {
        // A number chosen in a switch scan: every edge of the switch stays with Proxa until that press ends, and only
        // its card's own scan can use one (core/CardSwitch.swift).
        if scanChoiceHold != nil {
            guard event.keyCode == kVK_Space, event.type == .keyDown || event.type == .keyUp else { return false }
            // Every Space edge is kept. Only a bare press can answer, the same test as the scan (core/CardSwitch.swift).
            let bare = event.modifierFlags.intersection([.command,.option,.control,.shift,.function]).isEmpty
            agentExecutor.cardSwitchKey(down:event.type == .keyDown,repeating:event.isARepeat,bare:bare,timestamp:event.timestamp)
            return true
        }
        if island.page == .welcome { return firstRun.handleSwitch(event) }
        guard event.keyCode == kVK_Space, event.type == .keyDown || event.type == .keyUp else { return false }
        let id = island.numbersID
        let bare = event.modifierFlags.intersection([.command,.option,.control,.shift,.function]).isEmpty
        let eligible = bare && event.window === panel && panel.isKeyWindow && panel.isVisible &&
            panel.attachedSheet == nil && NSApp.modalWindow == nil && !(panel.firstResponder is NSTextView) &&
            island.scan != nil && id.map(canScan) == true
        switch switchKey.handle(down:event.type == .keyDown,repeating:event.isARepeat,eligible:eligible) {
        case .pass: return false
        case .consume: return true
        case .select:
            // An event queued before the current row appeared belongs to an
            // earlier highlight. Drain its release without choosing anything.
            guard event.timestamp >= highlightedSince else { return true }
            if let id, let scan = island.scan { pickSwitch(scan.paused ? .pause : scan.target,id:id) }
            return true
        }
    }

    private func canScan(_ id:UUID) -> Bool {
        guard validNumbers(id), let scan = island.scan, island.request == nil,
              numberVoice == nil, !model.active else { return false }
        if let apps = island.apps { return scan.appID == id && apps.id == id && appWorkspace.active == apps.origin }
        guard scan.appID == nil else { return false }
        // A numbers scan walks the numbers showing on another app's window, and only while they are exactly those.
        if scan.numbersID != nil {
            return scan.numbersID == id && island.windowNumbers == nil && scan.walks(numberOverlay.session) &&
                numberOverlay.session?.pid == front
        }
        guard let snapshot = island.windowNumbers else { return scan.windowID == nil }
        return scan.windowID == id && snapshot.id == id && snapshot.pid == front &&
            snapshot.hasValidGeometry && Set(scan.windowChoices) == Set(snapshot.frames.keys) &&
            ProcessInfo.processInfo.systemUptime < snapshot.deadline - 1.6
    }

    func windowDidResignKey(_ notification:Notification) {
        guard let window = notification.object as? NSWindow, window === panel, island.scan != nil else { return }
        dismissScan()
    }

    func dismissScan() {
        guard island.scan != nil else { return }
        endNumbers()
        present(.idle)
    }

    func endScan() {
        scanTick = UUID()
        island.scan = nil
    }

    func scheduleScan(_ id:UUID) {
        guard canScan(id), let scan = island.scan else {
            // Numbers that changed or ended end their scan at once, rather than leave a highlight on nothing.
            if island.scan?.numbersID == id { dismissScan(); report(NumberOverlay.scanNoChoice) }
            return
        }
        // Each highlight is activity, so the numbers do not end for quiet while a scan walks them.
        if scan.numbersID != nil { numberOverlay.touch() }
        let tick = UUID()
        scanTick = tick
        highlightedSince = ProcessInfo.processInfo.systemUptime
        let label:String
        switch scan.paused ? .pause : scan.target {
        case .app(let index):
            guard let apps = island.apps, apps.choices.indices.contains(index), let name = apps.choices[index].name else { return }
            label = "Review switch to " + name
        case .window(let choice): label = "Review \(choice.title) in TextEdit"
        case .panel(let panel): label = panel.title
        case .control(let number): label = scan.announcement(forNumber:number)
        case .speed: label = "Change speed, \(scan.speed) seconds"
        case .pause: label = scan.paused ? "Resume scanning" : "Pause scanning"
        case .exit: label = "Exit switch scan"
        case .row(let index): label = "Row \(index + 1)"
        }
        NSAccessibility.post(element:panel,notification:.announcementRequested,
                             userInfo:[.announcement:label,.priority:NSAccessibilityPriorityLevel.medium.rawValue])
        guard !scan.paused else { return }
        // Advance just one row after a delayed tick. Never skip visible choices.
        DispatchQueue.main.asyncAfter(deadline:.now()+Double(scan.speed)) { [weak self] in
            self?.advanceScan(id,tick:tick)
        }
    }

    func advanceScan(_ id:UUID,tick:UUID) {
        guard tick == scanTick else { return }
        if island.scan?.numbersID == id, !canScan(id) { dismissScan(); report(NumberOverlay.scanNoChoice); return }
        guard canScan(id), island.scan?.paused == false else { return }
        guard panel.isKeyWindow && panel.isVisible else { dismissScan(); return }
        island.scan?.advance()
        scheduleScan(id)
    }

    func pickSwitch(_ target:SwitchTarget,id:UUID) {
        guard canScan(id), var scan = island.scan else { return }
        if scan.windowID != nil || scan.appID != nil || scan.numbersID != nil {
            guard panel.isKeyWindow, panel.isVisible else { dismissScan(); return }
            guard target == scan.target || target == .exit else { return }
        }
        switch target {
        case .app(let index):
            guard scan.appID == id else { return }
            chooseApp(index,id:id)
            return
        case .window(let choice):
            guard scan.windowID == id else { return }
            chooseWindow(choice,id:id)
            return
        case .panel(let choice): choose(choice,id:id); return
        // A numbers scan stop asks for that one number, the way "click N" does: the scan closes first, then the press
        // takes the guarded path with its card (apps/macos/NumberOverlayView.swift, `pressScannedNumber`).
        case .control:
            guard scan.numbersID == id, panel.isKeyWindow, panel.isVisible, scanPressAllowed,
                  let number = scan.numberChosen(target,session:numberOverlay.session) else { return }
            // Proxa keeps the switch from here until the press ends, so no edge of it reaches the app behind.
            let hold = UUID()
            scanChoiceHold = hold
            dismissScan()
            panel.makeKeyAndOrderFront(nil)
            pressScannedNumber(number,showing:id,hold:hold)
            return
        case .exit: dismissScan(); return
        case .speed: scan.changeSpeed(); scanSpeed = scan.speed
        case .pause: scan.togglePause()
        case .row: return // First run rows are owned by the first run page, never by a window scan.
        }
        island.scan = scan
        scheduleScan(id)
    }

    /// "Proxa, scan numbers" with numbers showing on the front window of another app. The scan walks the numbers on
    /// the page showing now, in the order the bundled pack's `scan` notes give for that app (core/PackScan.swift), or
    /// as drawn when there are none. A stop only moves the highlight. Choosing a stop with Space asks for that number,
    /// always behind its card. Exit, Stop and any change to the numbers end the scan. Returns false when it cannot start.
    func startNumbersScan(_ session:NumberOverlay.Session) -> Bool {
        guard scanPressAllowed, island.numbersID == nil, island.apps == nil, island.windowNumbers == nil,
              scanChoiceHold == nil, agentWork == nil,
              island.phase != .approval, island.phase != .working,
              session.live, session.pid == front, session.pid != getpid() else { return false }
        // Bundled notes only: a person's own file never orders a scan.
        let pack = PackScan.pack(bundle:session.bundle,host:session.host,in:AppPacks.trusted)
        guard let scan = SwitchScan(numbers:session,pack:pack,speed:scanSpeed) else { return false }
        // As "scan panels" does, listening ends while Space drives the scan. The Stop button and shortcut still work.
        voice.cancel()
        model.active = voice.active
        model.recording = voice.recording
        model.finishing = voice.finishing
        guard !model.active else { return false }
        let id = session.id
        let duration:TimeInterval = 300
        island.numbersID = id
        island.numbersDeadline = ProcessInfo.processInfo.systemUptime + duration
        island.scan = scan
        report("Number scan")
        present(.idle,page:.numbers)
        panel.makeKeyAndOrderFront(nil)
        scheduleScan(id)
        DispatchQueue.main.asyncAfter(deadline:.now()+duration) { [weak self] in
            guard let self, self.island.numbersID == id, self.island.scan?.numbersID == id else { return }
            self.dismissScan()
        }
        return true
    }
}
