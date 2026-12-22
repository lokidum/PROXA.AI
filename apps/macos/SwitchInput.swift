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
        guard canScan(id), let scan = island.scan else { return }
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
        guard tick == scanTick, canScan(id), island.scan?.paused == false else { return }
        guard panel.isKeyWindow && panel.isVisible else { dismissScan(); return }
        island.scan?.advance()
        scheduleScan(id)
    }

    func pickSwitch(_ target:SwitchTarget,id:UUID) {
        guard canScan(id), var scan = island.scan else { return }
        if scan.windowID != nil || scan.appID != nil {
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
        // A numbers scan is not started from here: a switch cannot press a control in another app.
        case .control: return
        case .exit: dismissScan(); return
        case .speed: scan.changeSpeed(); scanSpeed = scan.speed
        case .pause: scan.togglePause()
        case .row: return // First run rows are owned by the first run page, never by a window scan.
        }
        island.scan = scan
        scheduleScan(id)
    }
}
