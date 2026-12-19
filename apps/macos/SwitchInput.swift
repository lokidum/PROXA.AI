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
        validNumbers(id) && island.scan != nil && island.windowNumbers == nil &&
            island.request == nil && numberVoice == nil && !model.active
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
        case .panel(let panel): label = panel.title
        case .speed: label = "Change speed, \(scan.speed) seconds"
        case .pause: label = scan.paused ? "Resume scanning" : "Pause scanning"
        case .exit: label = "Exit switch scan"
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
        switch target {
        case .panel(let choice): choose(choice,id:id); return
        case .exit: dismissScan(); return
        case .speed: scan.changeSpeed(); scanSpeed = scan.speed
        case .pause: scan.togglePause()
        }
        island.scan = scan
        scheduleScan(id)
    }
}
