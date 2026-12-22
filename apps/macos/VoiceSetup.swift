import AppKit

extension Island.Page {
    /// Setup opens on a first launch even when a global shortcut failed: it explains the permissions and names the
    /// shortcut that failed, with the ways that still work. After setup, a failed shortcut opens the console.
    static func launch(shortcutsAvailable: Bool, compact: Bool, setupSeen: Bool) -> Self {
        guard shortcutsAvailable else { return setupSeen ? .console : .welcome }
        if compact { return .compact }
        return setupSeen ? .drive : .welcome
    }
}

@MainActor extension App: NSMenuItemValidation {
    private static let setupKey = "proxa.voiceSetup.seen"

    func launchPage(defaults: UserDefaults = .standard) -> Island.Page {
        .launch(shortcutsAvailable: model.failed.isEmpty,
                compact: defaults.bool(forKey: "proxa.compact"),
                setupSeen: defaults.bool(forKey: Self.setupKey))
    }

    /// Whether setup may open now, and why not (core/VoiceReportRoute.swift, `SetupGate`). Setup takes the keyboard
    /// and Return presses its primary button, so it never opens over anything Stop counts as work, except setup's
    /// own capture and demo (`workBesidesSetup`, apps/macos/EscapeState.swift), nor over the older conditions below.
    var setupGate: SetupGate {
        if let cause = setupBlocker { return SetupGate.decide(cause) }
        let other = !(island.phase == .idle && !island.exclusive && island.imageImport == nil &&
            island.numbersID == nil && !model.active &&
            !model.guided && !model.checking && !model.continuous && !voice.active &&
            !model.recovered && model.input.isEmpty && subtitles.phase == .off &&
            !pointerDriver.active && !tutor.library.busy && !tutor.speaking && !tutor.reading && !tutor.thinking)
        if !other { return .open }
        if tutor.speaking { return SetupGate.decide(.readingAloud) }
        return SetupGate.decide(.other)
    }

    private var setupAvailable: Bool { setupGate.allowed }

    /// The item stays enabled, so it can always be chosen and then says why setup cannot open yet.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard item.action == #selector(showVoiceSetup) else { return true }
        item.toolTip = setupGate.reason
        return true
    }

    @objc func showVoiceSetup() {
        guard setupAvailable else {
            // Shown on the status line and announced, the same way Start first run again says it. Nothing running
            // is stopped or moved for it.
            if let reason = setupGate.reason { report(reason) }
            return
        }
        voice.cancel() // Discard a pending permission callback before showing setup.
        present(.idle, page: .welcome)
        panel.makeKeyAndOrderFront(nil)
    }

    func chooseSetup(practise: Bool, defaults: UserDefaults = .standard) {
        guard island.page == .welcome, setupAvailable else { return }
        if practise {
            guard !model.probing else { return }
            model.refreshVoiceAccess()
            openRehearsal()
            guard model.guided else { return }
        } else {
            openDrive()
            guard island.page == .drive else { return }
        }
        // This records a choice, never a successful speech test or permission.
        defaults.set(true, forKey: Self.setupKey)
    }

    func checkVoiceSetup() {
        let suite = "proxa.setup.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let probing = model.probing
        let practice = model.practice
        let failed = model.failed
        let available = setupAvailable
        model.failed = [2]
        defaults.set(true, forKey: "proxa.compact")
        // A failed shortcut no longer hides setup: before setup it opens, after setup the console says what failed.
        precondition(launchPage(defaults: defaults) == .welcome)
        precondition(Island.Page.launch(shortcutsAvailable: false, compact: true, setupSeen: true) == .console)
        precondition(setupAvailable == available, "Voice setup stays in the menu with a failed shortcut")
        model.failed = []
        precondition(launchPage(defaults: defaults) == .compact)
        defaults.set(false, forKey: "proxa.compact")
        precondition(launchPage(defaults: defaults) == .welcome)
        present(.idle, page: .welcome)
        start()
        beginDrive()
        model.probing = true
        chooseSetup(practise: true, defaults: defaults)
        precondition(!voice.active && !model.guided && island.page == .welcome)
        stop()
        chooseSetup(practise: false, defaults: defaults)
        precondition(launchPage(defaults: defaults) == .welcome && !model.continuous)
        showVoiceSetup()
        chooseSetup(practise: false, defaults: defaults)
        precondition(island.page == .drive && launchPage(defaults: defaults) == .drive)
        precondition(model.practice == practice && !voice.active)
        defaults.removeObject(forKey: Self.setupKey)
        showVoiceSetup()
        precondition(island.page == .welcome)
        model.input = "Recovered text"
        model.recovered = true
        chooseSetup(practise: true, defaults: defaults)
        chooseSetup(practise: false, defaults: defaults)
        precondition(island.page == .welcome && launchPage(defaults: defaults) == .welcome)
        precondition(model.recovered && model.input == "Recovered text" && !model.guided)
        model.input = ""
        model.recovered = false
        model.probing = false
        chooseSetup(practise: true, defaults: defaults)
        precondition(model.guided && model.practice && !voice.active && rehearsal == nil)
        stop()
        precondition(!model.guided && model.practice && !model.continuous && !voice.active)
        model.practice = practice
        model.probing = probing
        model.failed = failed
        model.refresh()
    }

    /// The smoke check for the setup seams: a line from the main voice never moves the person off setup, a result
    /// that arrives while setup is up keeps setup, and setup refuses, with a reason, while agent work runs.
    func checkSetupSeams() {
        present(.idle, page: .welcome)
        for line in ["Choose Allow in the macOS microphone prompt.", "Microphone allowed", "Speech allowed. Try the sample check.",
                     "Microphone blocked. Choose Enable voice again for Settings."] {
            voice.report(line)
            precondition(island.page == .welcome, "a voice line keeps the setup page")
        }
        finish("A late result", outcome: .failed)
        precondition(island.page == .welcome, "a finishing step never closes setup")
        resetIsland()
        present(.idle)
        precondition(setupGate.allowed, "setup is available when nothing runs")
        agentWork = Task {}
        precondition(setupGate.reason == SetupGate.stepLine && validateMenuItem(menuItemForCheck), "setup refuses over agent work, item still enabled")
        showVoiceSetup()
        precondition(island.page != .welcome && model.status == SetupGate.stepLine, "choosing it says why")
        precondition(startFirstRunAgain() == SetupGate.stepLine && island.page != .welcome, "Start again refuses and says why")
        agentWork = nil
        precondition(setupGate.allowed, "and opens again once the work has gone")
        // Session boundaries: display sleep, system sleep, a switch of user and the way back never close setup.
        let boundaries: [(Notification.Name, Notification.Name)] = [
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)]
        for (away, back) in boundaries {
            present(.idle, page: .welcome)
            sessionBoundary(Notification(name: away))
            precondition(island.page == .welcome, "setup keeps its page while the person is away")
            sessionBoundary(Notification(name: back))
            precondition(island.page == .welcome && panel.isVisible, "setup is back on the same page")
        }
        checkSetupPermissionLoss()
        // A Drive re-arm reaches the announcement at low priority; the first listen stays high.
        var heard: [StatusVoice] = []
        announcedForCheck = { _, priority in heard.append(priority) }
        let continuous = model.continuous
        model.continuous = true
        openDriveCapture(rearm: true) { reportDriveCapture("Listening. Pause to finish.") }
        openDriveCapture(rearm: false) { reportDriveCapture("Listening. Pause to finish.") }
        model.continuous = continuous
        announcedForCheck = nil
        precondition(heard == [.low, .high] && !driveRearming, "a re-arm is queued, the first listen is high")
        checkLearnRearmOrder()
        print("Setup seams: voice lines keep setup, a late result keeps setup, setup refuses over agent work passed")
    }

    private var menuItemForCheck: NSMenuItem {
        NSMenuItem(title: "Voice setup", action: #selector(showVoiceSetup), keyEquivalent: "")
    }
}

extension App {
    /// Learn mode's re-arm runs after the turn: the failure reason is posted (high) before the low priority
    /// "Listening" line, and a Drive ended in between is not re-armed. No microphone is opened.
    func checkLearnRearmOrder() {
        let listening = "Listening. Pause to finish."
        let reason = "I could not find Save"
        var said: [(String, StatusVoice)] = []
        var queue: [@MainActor () -> Void] = []
        announcedForCheck = { said.append(($0, $1)) }
        afterTurnForCheck = { queue.append($0) }
        listenAgainForCheck = { [unowned self] in
            self.openDriveCapture(rearm: true) { self.reportDriveCapture(listening) }
        }
        let mode = model.mode
        let continuous = model.continuous
        model.continuous = true
        model.mode = .learn
        bubble.showRetryCue(reason)
        waitForDrive()
        precondition(said.isEmpty, "nothing is posted before the turn ends")
        while !queue.isEmpty { queue.removeFirst()() }
        let reasonAt = said.firstIndex { $0.0 == reason }
        let listeningAt = said.firstIndex { $0.0 == listening }
        precondition(reasonAt != nil && listeningAt != nil, "both lines are posted")
        precondition(reasonAt! < listeningAt! && said[reasonAt!].1 == .high && said[listeningAt!].1 == .low,
                     "the reason first and high, then Listening low")
        // Drive ended after the turn was queued: no re-arm.
        said = []
        bubble.showRetryCue(reason)
        waitForDrive()
        model.continuous = false
        while !queue.isEmpty { queue.removeFirst()() }
        precondition(!said.contains { $0.0 == listening }, "no re-arm once Drive has ended")
        announcedForCheck = nil
        afterTurnForCheck = nil
        listenAgainForCheck = nil
        model.mode = mode
        model.continuous = continuous
        resetIsland()
        present(.idle)
    }
}

extension App {
    /// Accessibility lost while setup shows a page about something else: setup says it, the recovery page does not
    /// cover setup, and the loss stays pending, so once setup has gone the recovery page shows it. The permission
    /// readings are injected; macOS is never asked.
    func checkSetupPermissionLoss() {
        let saved = permissions.baseline
        let all = PermissionSnapshot(microphone: true, speech: true, accessibility: true, screenRecording: true)
        let lost = PermissionSnapshot(microphone: true, speech: true, accessibility: false, screenRecording: true)
        // Setup on the Stop practice page, a page about something else, with every permission allowed.
        let realRun = firstRun.replaceRunForCheck(FirstRun(permissions: all, resuming: FirstRunSaved(page: "stopPractice", outcomes: [:])))
        permissions.baseline = all
        present(.idle, page: .welcome)
        permissionsMayHaveChanged(injected: lost)
        precondition(island.page == .welcome, "a lost permission keeps setup on screen")
        precondition(permissions.baseline == all, "the loss stays pending while setup shows")
        precondition(permissions.setupLossPending, "and is marked as setup's, so a Drive start does not forget it")
        precondition(firstRun.run.message == FirstRun.lossLine([.accessibility]), "setup says the loss")
        // A second reading of the same loss says nothing new and still leaves it pending.
        permissionsMayHaveChanged(injected: lost)
        precondition(permissions.baseline == all && island.page == .welcome, "still pending, still setup")
        // Setup has gone: the next reading shows the recovery page for Accessibility.
        firstRun.disappear()
        resetIsland()
        present(.idle)
        permissionsMayHaveChanged(injected: lost)
        precondition(island.page == .permission && island.recovery?.current == .accessibility, "the recovery page shows after setup")
        // Showing the page makes the panel key, which reads this Mac's real permissions again, so only the old
        // baseline is checked here: the loss is no longer pending.
        precondition(permissions.baseline != all, "the loss is handled, no longer pending")
        // A permission that comes back during setup is simply the new baseline.
        permissions.baseline = lost
        present(.idle, page: .welcome)
        permissionsMayHaveChanged(injected: all)
        precondition(permissions.baseline == all, "a regained permission is taken as it is")
        island.recovery = nil
        permissions.baseline = saved
        firstRun.replaceRunForCheck(realRun)
        resetIsland()
        present(.idle)
    }
}
