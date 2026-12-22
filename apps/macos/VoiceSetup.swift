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

    private var setupAvailable: Bool {
        island.phase == .idle && !island.exclusive && island.imageImport == nil &&
        island.numbersID == nil && !model.active &&
        !model.guided && !model.checking && !model.continuous && !voice.active &&
        !model.recovered && model.input.isEmpty && subtitles.phase == .off &&
        !pointerDriver.active && !tutor.library.busy && !tutor.speaking && !tutor.reading && !tutor.thinking
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(showVoiceSetup) || setupAvailable
    }

    @objc func showVoiceSetup() {
        guard setupAvailable else { return }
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
}
