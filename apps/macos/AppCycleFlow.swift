import AppKit
import Carbon
import Security
import SwiftUI

/// Public notices only: which app came to the front, when a Space changed, and whether Proxa believes Mission
/// Control is showing. It reads nothing from any app and holds process numbers only. Never logged or saved.
@MainActor final class AppCycleWatch {
    static let shared = AppCycleWatch()
    private(set) var recency = AppRecency()
    private var mission = MissionControl.Watch()
    private(set) var lastSpaceChange: TimeInterval = 0
    private var opening: TimeInterval = 0
    private var started = false
    private var clickMonitor: Any?

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var missionShowing: Bool { mission.showing(at: now) }

    func start() {
        guard !started else { return }
        started = true
        let centre = NSWorkspace.shared.notificationCenter
        centre.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier ?? 0
            let bundle = app?.bundleIdentifier ?? ""
            MainActor.assumeIsolated { self?.activated(pid, bundle) }
        }
        centre.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier ?? 0
            MainActor.assumeIsolated { self?.recency.quit(pid) }
        }
        centre.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
        // A click anywhere ends the belief. Mouse events need no permission. Key presses cannot be seen without
        // Input Monitoring, which Proxa never asks for, so a key press does not clear it: the 60 second cap does.
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            MainActor.assumeIsolated { self?.clicked() }
        }
    }

    private func activated(_ pid: pid_t, _ bundle: String) {
        if pid != getpid() {
            recency.activated(pid)
            // Another app in front: no kept private-window verdict carries over.
            WindowPrivacyMemo.clear()
        }
        // The launcher of Mission Control is not a change of app. Any other app coming forward means the person
        // chose a window in it, which ends Mission Control.
        if bundle == MissionControl.bundleID || now - opening < 1.5 { return }
        mission.cleared()
    }

    private func spaceChanged() {
        lastSpaceChange = now
        if now - opening >= 1.5 { mission.cleared() }
    }

    private func clicked() {
        if now - opening >= 1.0 { mission.stopped() }
    }

    func missionOpened() {
        opening = now
        mission.opened(at: now)
    }

    func missionEnded() { mission.stopped() }
}

/// What the three commands read from the Mac. Each read is of a public notice, a window list or the person's own
/// preferences, and nothing here writes any of them.
@MainActor enum AppCycleFlow {
    /// Process numbers with an ordinary window on screen. Owner, layer and size only: no title, no pixels.
    static func windowPIDs() -> Set<pid_t> {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        var found = Set<pid_t>()
        for row in rows {
            guard let layer = row[kCGWindowLayer as String] as? Int, layer == 0,
                  let owner = row[kCGWindowOwnerPID as String] as? Int,
                  let box = row[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: box as CFDictionary), rect.width >= 40, rect.height >= 40 else { continue }
            let alpha = row[kCGWindowAlpha as String] as? Double ?? 1
            if alpha > 0.01 { found.insert(pid_t(owner)) }
        }
        return found
    }

    /// Regular, finished launching, not quit, in launch order. Names are masked like every other label.
    static func candidates() -> [AppCycle.Candidate] {
        let shown = windowPIDs()
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.isFinishedLaunching && $0.bundleIdentifier != nil
        }
        let launched = apps.sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        return launched.compactMap { app in
            guard let bundle = app.bundleIdentifier else { return nil }
            let name = ScreenSnapshot.mask(app.localizedName ?? bundle)
            let seen = !app.isHidden && shown.contains(app.processIdentifier)
            return AppCycle.Candidate(bundle: bundle, name: name, pid: app.processIdentifier, visible: seen, switchable: true)
        }
    }

    /// The name the verified switch route resolves: the file name of the app's bundle.
    static func fileName(_ pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleURL?.deletingPathExtension().lastPathComponent
    }

    static func resolves(_ name: String, bundle: String) async -> Bool {
        await Task.detached(priority: .userInitiated) { LaunchTarget.resolve(name)?.bundle == bundle }.value
    }

    static func spaces() -> [String: Any]? {
        CFPreferencesCopyAppValue("SpacesDisplayConfiguration" as CFString, "com.apple.spaces" as CFString) as? [String: Any]
    }

    static func hotkey(_ id: Int) -> [String: Any]? {
        let table = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)
        return (table as? [String: Any])?[String(id)] as? [String: Any]
    }

    /// The person's own App Windows or Show Desktop shortcut, read only. Core decides what may be sent.
    static func missionShortcut(_ kind: MissionControl.Kind) -> MissionControl.Shortcut {
        let table = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)
        return MissionControl.shortcut(table: table, kind: kind)
    }

    /// Ordinary windows on screen, as rectangles only (no titles, no owners' names), and the displays, both in
    /// the window server's top left space. Proxa's own windows are left out.
    static func windowRects() -> [CGRect] {
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let me = getpid()
        var rects: [CGRect] = []
        for row in rows {
            guard (row[kCGWindowLayer as String] as? Int) == 0, (row[kCGWindowOwnerPID as String] as? pid_t) != me,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let raw = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: raw), bounds.width >= 80, bounds.height >= 60 else { continue }
            rects.append(bounds)
        }
        return rects
    }

    static func displayRects() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    /// The Mission Control launcher, checked before it is opened: the path, the identifier and an Apple signature.
    nonisolated static func missionBundleOK() -> Bool {
        let url = URL(fileURLWithPath: MissionControl.bundlePath, isDirectory: true)
        guard let info = Bundle(url: url)?.infoDictionary,
              info["CFBundleIdentifier"] as? String == MissionControl.bundleID,
              info["CFBundlePackageType"] as? String == "APPL" else { return false }
        var code: SecStaticCode?
        var rule: SecRequirement?
        let text = "anchor apple and identifier \"" + MissionControl.bundleID + "\""
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, [], rule) == errSecSuccess
    }

    /// Positive evidence that Mission Control is showing. There is none. On this Mac the window list holds no
    /// on-screen window owned by the Dock when it is closed (one off-screen Dock window at layer 20), and what the
    /// Dock lists while Mission Control shows was not observed, because nothing here may open it. A guess must
    /// never toggle the view, so this says no until a hands-on run shows a reliable signal.
    static func missionEvidence() -> Bool { false }

    /// Opens the launcher with no argument. It does not activate it and never asks the person anything.
    static func openMission() async -> Bool {
        guard await Task.detached(priority: .userInitiated, operation: { missionBundleOK() }).value else { return false }
        let url = URL(fileURLWithPath: MissionControl.bundlePath, isDirectory: true)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.promptsUserIfNeeded = false
        config.createsNewApplicationInstance = false
        return await withCheckedContinuation { reply in
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                reply.resume(returning: error == nil)
            }
        }
    }

    @MainActor final class Counter { var count = 0 }
}

@MainActor extension App {
    /// Claims the spoken app, Mission Control and desktop phrases. False for everything else, so the caller
    /// carries on exactly as before.
    func handleSpaceCommand(_ found: DefaultCommand) -> Bool {
        switch found {
        case .cycleApp(let direction): runCycle(direction)
        case .missionControl(let kind): runMission(kind)
        case .desktop(let number): runDesktop(number)
        case .readPage(let voice) where voice != .read:
            // Pause, resume, skip ahead and back a paragraph act on the reading in progress only. With nothing
            // being read they are not claimed, so the words fall through exactly as they did before.
            guard pageReader.active else { return false }
            waitForDrive()
            pageReader.apply(voice)
        default: return false
        }
        return true
    }

    /// Stop only forgets that Proxa believed Mission Control was showing. It never launches anything.
    func dismissMissionForStop() { AppCycleWatch.shared.missionEnded() }

    private func spaceCue(_ text: String) {
        waitForDrive()
        bubble.showRetryCue(text, duration: .seconds(4))
        report(text)
    }

    /// The named refusals every fixed command already has, said before anything is read or sent.
    private func spaceRefusal(_ origin: AppIdentity) -> String? {
        AppCycle.refusal(secureInput: IsSecureEventInputEnabled(), origin: origin.bundle)
    }

    private func spaceValid() -> Bool {
        !Task.isCancelled && pairAllowed && voice.recording && voice.inputRunning
    }

    // MARK: Next app and previous app

    private func runCycle(_ direction: AppCycle.Direction) {
        island.keyboardNotice = nil
        guard let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed else {
            if holdForAccessibility() { return }
            spaceCue("Focus a supported window and repeat")
            return
        }
        if let line = spaceRefusal(origin) { spaceCue(line); return }
        if case .refuse(let line) = SafariWeb.route(bundle: origin.bundle, enabled: SafariWeb.on) { spaceCue(line); return }
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            for _ in 0..<20 {
                if self.spaceValid() { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard self.spaceValid() else { return }
            guard let pick = await self.pickApp(direction, origin: origin) else { return }
            let name = pick.name
            let presence = await AgentApps.presence(name, origin: origin)
            guard self.spaceValid() else { return }
            switch presence {
            case .notOpen(let shown)?: return self.spaceCue(DefaultCommand.notOpen(shown))
            case .front(let shown)?: return self.spaceCue(DefaultCommand.alreadyFront(shown))
            case .blocked(let why)?: return self.spaceCue(DriveSentences.switchBlocked(why))
            case nil: return self.spaceCue(DefaultCommand.noSuchApp)
            case .open?: break
            }
            guard let snapshot = await SnapshotReader.forAction(.switchTo, origin: origin, binding: binding,
                                                                onset: onset, viewOnly: true),
                  self.spaceValid(), let step = try? AgentStep.local(.switchTo, [name], in: snapshot) else {
                if !Task.isCancelled { self.bubble.showRetryCue("I couldn’t verify this window") }
                return
            }
            let outcome = await self.agentExecutor.perform(step, screen: snapshot, origin: origin, binding: binding,
                                                           onset: onset, app: self, authorised: { self.spaceValid() },
                                                           source: .spoken)
            guard self.spaceValid(), outcome != .cancelled else { return }
            guard case .verified = outcome else { return self.spaceCue(outcome.message) }
            self.spaceCue(AppCycle.line(arrived: pick.shown, skipped: pick.skipped, order: pick.order))
        }
    }

    private struct Pick {
        let name: String
        let shown: String
        let skipped: [String]
        let order: AppCycle.Order
    }

    /// Core chooses. Native code only answers whether the verified switch route can name the choice, and asks
    /// core again, without that app, when it cannot. It says why and returns nil when there is no target.
    private func pickApp(_ direction: AppCycle.Direction, origin: AppIdentity) async -> Pick? {
        let seen = AppCycleWatch.shared.recency.pids
        let sorted = AppCycle.ordered(AppCycleFlow.candidates(), recent: seen)
        var list = sorted.list
        for _ in 0..<8 {
            let choice = AppCycle.decide(direction, front: origin.pid, list: list, order: sorted.order, me: getpid(),
                                         isProtected: DirectControl.isProtected)
            guard case .go(let app, let skipped, let order) = choice else {
                if case .none(let line) = choice { spaceCue(line) }
                return nil
            }
            if let file = AppCycleFlow.fileName(app.pid), await AppCycleFlow.resolves(file, bundle: app.bundle) {
                return Pick(name: file, shown: app.name, skipped: skipped, order: order)
            }
            list = list.map { $0.pid == app.pid ? $0.unswitchable : $0 }
        }
        spaceCue(AppCycle.nobody)
        return nil
    }

    // MARK: Mission Control

    private func runMission(_ kind: MissionControl.Kind) {
        island.keyboardNotice = nil
        guard let origin = appWorkspace.active else { spaceCue("Check the front app"); return }
        if let line = spaceRefusal(origin) { spaceCue(line); return }
        var shortcut = MissionControl.Shortcut.unread
        if kind == .appWindows || kind == .desktop { shortcut = AppCycleFlow.missionShortcut(kind) }
        switch MissionControl.route(kind, evidence: AppCycleFlow.missionEvidence(), shortcut: shortcut) {
        case .refused(let line, let button):
            if button { waitForDrive(); showKeyboardNotice(line) } else { spaceCue(line) }
        case .send(let keys):
            runMissionShortcut(kind, keys: keys)
        case .dismiss:
            AppCycleWatch.shared.missionEnded()
            spaceCue(MissionControl.closed)
            Task { _ = await AppCycleFlow.openMission() }
        case .open:
            guard !AppCycleWatch.shared.missionShowing else { spaceCue(MissionControl.alreadyShowing); return }
            waitForDrive()
            agentWork = Task { @MainActor [weak self] in
                guard let self else { return }
                defer { if !Task.isCancelled { self.agentWork = nil } }
                guard self.spaceValid() else { return }
                let ok = await AppCycleFlow.openMission()
                guard !Task.isCancelled else { return }
                if ok { AppCycleWatch.shared.missionOpened() }
                self.spaceCue(ok ? MissionControl.opened : MissionControl.unavailable)
            }
        }
    }

    /// App Windows or Show Desktop through the person's own shortcut, on the same guarded path as Desktop N: the
    /// spoken app still in front, nothing private or secure, nothing held, and the key posted once.
    private func runMissionShortcut(_ kind: MissionControl.Kind, keys: MissionControl.Keys) {
        guard let origin = speechOrigin, appWorkspace.active == origin, voiceTarget == origin.pid, pairAllowed else {
            if holdForAccessibility() { return }
            spaceCue("Check the front app")
            return
        }
        guard MissionControl.sendable(keys) else { spaceCue(MissionControl.shortcutUnsent); return }
        if kind == .appWindows, AppCycleWatch.shared.missionShowing { spaceCue(MissionControl.alreadyShowing); return }
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { spaceCue(DriveRefusal.accessibilityMissing.sentence); return }
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            for _ in 0..<20 {
                if self.spaceValid() { break }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard self.spaceValid() else { return }
            if let line = self.stepSafe(origin) { self.spaceCue(line); return }
            let displays = AppCycleFlow.displayRects()
            let before = AppCycleFlow.windowRects()
            guard self.spaceValid(), self.stepSafe(origin) == nil, App.postKeys(keys) else {
                if !Task.isCancelled { self.spaceCue(MissionControl.shortcutUnsent) }
                return
            }
            if kind == .appWindows {
                // Nothing on screen says App Windows opened, so it is told as sent and not confirmed. Proxa then
                // treats Mission Control as showing, so it waits for Escape like after "mission control".
                AppCycleWatch.shared.missionOpened()
                self.spaceCue(MissionControl.appWindowsSent)
                return
            }
            var moved = MissionControl.Moved.unknown
            for _ in 0..<6 {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                guard self.spaceValid() else { return }
                moved = MissionControl.desktopMoved(before: before, after: AppCycleFlow.windowRects(), displays: displays)
                if moved != .unknown { break }
            }
            self.spaceCue(MissionControl.desktopLine(moved))
        }
    }

    // MARK: Desktop N

    func openKeyboardSettings() {
        island.keyboardNotice = nil
        if let url = URL(string: DesktopJump.settingsURL) { NSWorkspace.shared.open(url) }
        position()
    }

    func dismissKeyboardNotice() {
        island.keyboardNotice = nil
        position()
    }

    private func showKeyboardNotice(_ line: String) {
        island.keyboardNotice = line
        report(line)
        position()
    }

    private func runDesktop(_ number: Int) {
        island.keyboardNotice = nil
        guard let origin = speechOrigin, appWorkspace.active == origin, voiceTarget == origin.pid, pairAllowed else {
            if holdForAccessibility() { return }
            spaceCue("Check the front app")
            return
        }
        if let line = spaceRefusal(origin) { spaceCue(line); return }
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { spaceCue(DriveRefusal.accessibilityMissing.sentence); return }
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            await self.jump(number, origin: origin)
        }
    }

    /// True while a Space step may be sent: nothing private or secure is in front and nothing is held down.
    private func stepSafe(_ origin: AppIdentity) -> String? {
        if IsSecureEventInputEnabled() { return DesktopJump.secureInput }
        let front = NSWorkspace.shared.frontmostApplication
        let bundle = front?.bundleIdentifier ?? ""
        if front?.processIdentifier != origin.pid, DirectControl.isProtected(bundle) { return DesktopJump.privateInFront }
        if front?.processIdentifier == origin.pid, DirectControl.isProtected(origin.bundle) { return DesktopJump.privateInFront }
        let held = NSEvent.modifierFlags.intersection([.control, .command, .shift, .option])
        guard NSEvent.pressedMouseButtons == 0, held.isEmpty, AXIsProcessTrusted(), CGPreflightPostEventAccess(),
              model.continuous, !model.guided, !model.practice, island.request == nil, !pointerDriver.active else {
            return "Check the front app"
        }
        return nil
    }

    /// Posts one key press with exactly the modifiers the person's shortcut stores, never Command. Core already
    /// refused anything that is not a function key or an arrow with Control.
    private static func postKeys(_ keys: MissionControl.Keys) -> Bool {
        guard MissionControl.sendable(keys) else { return false }
        var flags = CGEventFlags()
        if keys.flags & MissionControl.shiftFlag != 0 { flags.insert(.maskShift) }
        if keys.flags & MissionControl.controlFlag != 0 { flags.insert(.maskControl) }
        if keys.flags & MissionControl.optionFlag != 0 { flags.insert(.maskAlternate) }
        if keys.flags & MissionControl.keypadFlag != 0 { flags.insert(.maskNumericPad) }
        if keys.flags & MissionControl.functionFlag != 0 { flags.insert(.maskSecondaryFn) }
        let code = CGKeyCode(keys.code)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return false }
        down.flags = flags
        up.flags = flags
        down.postTracked(tap:.cghidEventTap)
        up.postTracked(tap:.cghidEventTap)
        return true
    }

    private func post(_ key: Int) -> Bool {
        let code = CGKeyCode(key)
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return false }
        down.flags = .maskControl
        up.flags = .maskControl
        down.postTracked(tap:.cghidEventTap)
        up.postTracked(tap:.cghidEventTap)
        return true
    }

    private func jump(_ number: Int, origin: AppIdentity) async {
        // A Space change in the last moment may not be in the preferences yet. Wait for it, up to a second and a half.
        for _ in 0..<15 {
            let quiet = ProcessInfo.processInfo.systemUptime - AppCycleWatch.shared.lastSpaceChange
            if quiet >= 1.5 { break }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard spaceValid() else { return }
        let map = DesktopJump.map(from: AppCycleFlow.spaces())
        let single = ScreenBinding.currentDisplays().count == 1
        let state = DesktopJump.shortcut(entry: DesktopJump.hotkeyID(number).flatMap(AppCycleFlow.hotkey), number: number)
        let plan = DesktopJump.route(map: map, target: number, canStep: single, shortcut: state)
        switch plan {
        case .already(let here): spaceCue(DesktopJump.already(here))
        case .refuse(let line, let button):
            if button { waitForDrive(); showKeyboardNotice(line) } else { spaceCue(line) }
        case .shortcut(let wanted):
            await sendShortcut(wanted, origin: origin, map: map)
        case .steps(let right, let count, let target):
            await step(right: right, count: count, target: target, origin: origin, map: map)
        }
    }

    /// Waits for the Space change notice that this send should cause, up to about a second.
    private func changed(since before: Int, _ counter: AppCycleFlow.Counter) async -> Bool {
        for _ in 0..<12 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
            if counter.count > before { return true }
        }
        return false
    }

    private func observeSpaces(_ counter: AppCycleFlow.Counter) -> NSObjectProtocol {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { counter.count += 1 }
        }
    }

    /// After the last send, the preferences must agree that the wanted desktop is in view. Any other result is
    /// told as unconfirmed, never as success.
    private func confirm(_ number: Int, id: Int?) async -> Bool {
        guard let id else { return false }
        for _ in 0..<15 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
            if DesktopJump.map(from: AppCycleFlow.spaces())?.current == id { return true }
        }
        return false
    }

    private func step(right: Bool, count: Int, target: Int, origin: AppIdentity, map: DesktopJump.Map?) async {
        let key = right ? kVK_RightArrow : kVK_LeftArrow
        let entry = AppCycleFlow.hotkey(right ? 81 : 79)
        guard DesktopJump.stepShortcut(entry: entry, right: right) == .on else {
            spaceCue("Check Mission Control shortcuts")
            return
        }
        let counter = AppCycleFlow.Counter()
        let observer = observeSpaces(counter)
        defer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        var run = DesktopJump.Run(total: count)
        let displays = ScreenBinding.currentDisplays()
        var why: String?
        while true {
            why = stepSafe(origin) ?? (ScreenBinding.currentDisplays() == displays ? nil : "Check the front app")
            let verdict = run.beforeSend(cancelled: Task.isCancelled || !spaceValid(), safe: why == nil)
            if case .stopped(let done) = verdict {
                guard !Task.isCancelled, spaceValid() else { return }
                spaceCue((why ?? "") + (why == nil ? "" : " ") + DesktopJump.stopped(done: done, of: count))
                return
            }
            if verdict == .finished { break }
            let before = counter.count
            guard post(key) else { run.afterSend(changed: false); continue }
            let moved = await changed(since: before, counter)
            run.afterSend(changed: moved)
            if moved {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            }
        }
        guard spaceValid() else { return }
        let id = map?.spaceID(ofDesktop: target)
        let ok = await confirm(target, id: id)
        guard spaceValid() else { return }
        spaceCue(ok ? DesktopJump.arrived(target) : DesktopJump.unconfirmed(target))
    }

    private func sendShortcut(_ number: Int, origin: AppIdentity, map: DesktopJump.Map?) async {
        guard let key = DesktopJump.keyCode(number) else { return }
        if let line = stepSafe(origin) { spaceCue(line); return }
        let counter = AppCycleFlow.Counter()
        let observer = observeSpaces(counter)
        defer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        guard spaceValid(), post(key) else { spaceCue("Desktop unchanged"); return }
        let moved = await changed(since: 0, counter)
        guard spaceValid() else { return }
        guard moved else { spaceCue("Desktop unchanged"); return }
        let id = map?.spaceID(ofDesktop: number)
        let ok = await confirm(number, id: id)
        guard spaceValid() else { return }
        spaceCue(ok ? DesktopJump.arrived(number) : DesktopJump.unconfirmed(number))
    }
}

/// One line and one button. The button only opens Keyboard settings. It never turns a shortcut on.
@MainActor struct KeyboardShortcutCard: View {
    let owner: App
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(line, systemImage: "keyboard")
                .font(.headline).foregroundStyle(Ink.accent)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(action: owner.openKeyboardSettings) {
                    Text(DesktopJump.openSettingsButton).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.primary))
                .accessibilityLabel(DesktopJump.openSettingsButton)
                .accessibilityHint("Opens Keyboard settings. You choose the shortcut there. Proxa changes nothing.")
                Button(action: owner.dismissKeyboardNotice) {
                    Text("Dismiss").frame(minHeight: 44).padding(.horizontal, 8).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.quiet))
                .accessibilityLabel("Dismiss")
                .accessibilityHint("Hides this card. Drive keeps listening.")
            }
        }
        .padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).glass(24)
    }
}

extension AppCycleFlow {
    /// Smoke check. Reads the Mission Control bundle and signs nothing, opens nothing and sends nothing.
    static func check() {
        precondition(!AppCycleWatch.shared.missionShowing)
        _ = missionBundleOK()
        precondition(DesktopJump.settingsURL.hasPrefix("x-apple.systempreferences:"))
        precondition(DefaultCommand.parse("next app") == .cycleApp(.next))
    }
}
