import AppKit
import SwiftUI

/// Connects the updater to the app: the settings, the once-a-day schedule, the menu item, Stop, the panel
/// with the water animation and VoiceOver announcements. Nothing downloads or installs without a click on
/// Install, and nothing from a release note is passed to a model, the agent or a log.
@MainActor final class UpdateController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = UpdateController()
    static let autoKey = "proxa.updates.auto"
    static let betaKey = "proxa.updates.beta"
    static let lastKey = "proxa.updates.lastCheck"
    static let skippedKey = "proxa.updates.skipped"

    @Published private(set) var state: UpdateState = .idle
    @Published private(set) var lastChecked: Date?
    @Published private(set) var progress = 0.0
    @Published private(set) var notice = ""
    /// What the notice says Install waits for, so the panel can offer Install anyway on the draft block only.
    @Published private(set) var waitingOn: UpdateInstallBlock?
    /// The "Your draft will be lost" confirmation is showing.
    @Published private(set) var confirmingDraftLoss = false
    /// Set only by the person's own press of "Install and lose the draft", for the draft as it was then and
    /// that update (`UpdateDraftConsent`). Any edit, a wait, an install that did not start, a swap put back,
    /// Stop and the end of the update clear it, so the person is asked again.
    private var consent: UpdateDraftConsent?
    /// False while the panel is closed or covered, which stops the wave's timeline.
    @Published private(set) var visible = false
    /// Three launches in a row left an unfinished update alone because Gatekeeper's answer was unknown.
    @Published private(set) var couldNotCheck = false
    static let unknownKey = "proxa.update.unknownLaunches"
    /// Meeting, capture, agent loop. Set by the app.
    var activity: () -> (meeting: Bool, capture: Bool, agent: Bool) = { (false, false, false) }
    /// A video export is writing or draining. Set by the app.
    var exporting: () -> Bool = { false }
    /// The order of quit calls (`UpdateQuitGate`): one wait, one reply, and the updater's own quit marked by a token.
    var quitGate = UpdateQuitGate()
    /// Memory work is queued or running (`MemoryWork.working`). Set by the app. Stops an install, never a check.
    var memoryWorking: () -> Bool = { false }
    /// Unsaved work held only in memory, which the restart after an install would lose. Yes or no only, never
    /// any of the text. Set by the app.
    var unsaved: () -> (draft: Bool, recovered: Bool, meetingReview: Bool) = { (false, false, false) }
    /// A token that changes on every edit to the draft or the text being edited. Never the text. Set by the app.
    var draftToken: () -> Int = { 0 }

    let engine: UpdateEngine
    private var timer: Timer?
    private var window: NSPanel?
    private var path: NetworkWatch.Subscription?
    private var expensive: Bool?
    private var constrained: Bool?
    private var spoken: (UpdateWavePhase, Double)?
    private var helper: Process?
    private var quitting: NSObjectProtocol?

    override init() {
        engine = UpdateEngine(transport: URLSessionUpdateTransport(), inspector: SecurityUpdateInspector(),
                              image: HdiutilUpdateImage(), bundle: Bundle.main.bundleURL,
                              temporary: FileManager.default.temporaryDirectory)
        lastChecked = UserDefaults.standard.object(forKey: Self.lastKey) as? Date
        super.init()
        engine.onChange = { [weak self] state in self?.changed(state) }
        engine.relaunch = { [weak self] bundle in self?.startRelaunch(bundle) ?? false }
        engine.mayInstall = { [weak self] in self?.installAllowed ?? false }
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                          object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { UpdateController.shared.engine.commit() }
        }
    }

    var automatic: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoKey); objectWillChange.send() }
    }

    var beta: Bool {
        get { UserDefaults.standard.bool(forKey: Self.betaKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.betaKey); objectWillChange.send() }
    }

    var currentVersion: String {
        let r = engine.running
        return "\(r.version) (build \(r.build))"
    }

    var waveProgress: Double { progress }

    /// Called once at launch, never in a check or smoke mode. First removes what an earlier run left behind.
    func startSchedule() {
        guard timer == nil else { return }
        // Off the main thread, so launch is never held. The count of launches in a row with an unknown answer
        // decides whether Settings shows its one plain line.
        Task { @MainActor in
            let unknown = await engine.sweepInBackground()
            let count = UpdateUnknownLaunches.next(UserDefaults.standard.integer(forKey: Self.unknownKey), unknown: unknown)
            UserDefaults.standard.set(count, forKey: Self.unknownKey)
            couldNotCheck = UpdateUnknownLaunches.shouldShow(count)
        }
        path = NetworkWatch.shared.subscribe { [weak self] snapshot in
            self?.expensive = snapshot.expensive
            self?.constrained = snapshot.constrained
        }
        // The first look waits two minutes so launch stays quick, then once an hour the rule decides.
        // Timers carry a tolerance: neither check has a deadline, so the system may batch them with other wake-ups.
        let first = Timer(timeInterval: 120, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.automaticCheck() }
        }
        first.tolerance = 30
        RunLoop.main.add(first, forMode: .common)
        let hourly = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in UpdateController.shared.automaticCheck() }
        }
        hourly.tolerance = 300
        timer = hourly
    }

    private func context(automatic: Bool) -> UpdateSchedule.Context {
        let now = activity()
        return UpdateSchedule.Context(automatic: automatic, lastCheck: lastChecked, now: Date(),
                                      meeting: now.meeting, capture: now.capture, agent: now.agent,
                                      export: exporting(), expensive: expensive, constrained: constrained)
    }

    /// Running work and unsaved work, for an install only. Checks never look at drafts.
    private var plainContext: UpdateSchedule.Context {
        var c = context(automatic: true)
        let held = unsaved()
        c.draft = held.draft
        c.recovered = held.recovered
        c.meetingReview = held.meetingReview
        c.memoryWork = memoryWorking()
        return c
    }

    /// As `plainContext`, with the person's confirmed loss of the draft, which clears the draft block only.
    private var installContext: UpdateSchedule.Context {
        var c = plainContext
        c.draftLossConfirmed = UpdateDraftConsent.valid(consent, draft: draftToken(), update: offeredTag)
        return c
    }

    var installAllowed: Bool { UpdateSchedule.installAllowed(installContext) }

    /// The plain reason Install waits, or nil.
    private var installBlock: UpdateInstallBlock? { UpdateSchedule.installBlock(installContext) }

    /// True when the panel shows Install anyway: the draft is the one thing in the way of an install.
    var offersInstallAnyway: Bool {
        guard waitingOn == .draft, Self.mayConfirm(state) else { return false }
        return UpdateSchedule.offersInstallAnyway(plainContext)
    }

    private static func mayConfirm(_ state: UpdateState) -> Bool {
        if case .available = state { return true }
        return state == .readyToInstall
    }

    /// The release this install is for: the offer, or the verified copy that waits.
    private var offeredTag: String? {
        if case .available(let offer) = state { return offer.tag }
        return engine.heldTag
    }

    private func show(_ block: UpdateInstallBlock) {
        notice = block.message
        waitingOn = block
    }

    /// After an install or "Install now" that stopped at readyToInstall because something appeared meanwhile,
    /// the panel says why. Nothing installs on its own later.
    /// Whenever the install stops short of the swap (it waits, or did not start) the consent is void.
    private func explainWait() {
        if state != .installing {
            let event: UpdateDraftConsent.Event = engine.waiting ? .waited : .notStarted
            consent = UpdateDraftConsent.after(event, consent)
        }
        guard state == .readyToInstall, engine.waiting, let block = installBlock else { return }
        show(block)
    }

    /// Install anyway, offered on the draft block only, opens the confirmation. Nothing is installed yet.
    func askInstallAnyway() {
        guard offersInstallAnyway else { return }
        confirmingDraftLoss = true
        let text = "Your draft will be lost. This cannot be undone. Cancel keeps it."
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    func cancelInstallAnyway() { confirmingDraftLoss = false }

    /// Reached only from the "Install and lose the draft" button: a press in Proxa's own panel, which the agent
    /// never acts on (it never targets Proxa's own process) and which no spoken phrase or screen text answers.
    /// The confirmation clears the draft block only; anything else in the way still stops the install.
    func confirmInstallAnyway() {
        guard confirmingDraftLoss else { return }
        confirmingDraftLoss = false
        guard offersInstallAnyway else {
            if let block = installBlock { show(block) }
            return
        }
        guard let tag = offeredTag else { return }
        consent = UpdateDraftConsent(draft: draftToken(), update: tag)
        if state == .readyToInstall { installNow() } else { install() }
    }

    private func forgetConfirmation() {
        consent = UpdateDraftConsent.after(.ended, consent)
        confirmingDraftLoss = false
    }

    func automaticCheck() {
        guard !engine.busy, !state.active, UpdateSchedule.automaticAllowed(context(automatic: automatic)) else { return }
        Task { await run(automatic: true) }
    }

    /// "Check for Updates…" and "Check now". Shows the panel either way.
    func checkNow() {
        showPanel(activate: true)
        guard !state.active, !engine.busy else { return }
        guard UpdateSchedule.manualAllowed(context(automatic: true)) else {
            notice = "Proxa checks for updates once the meeting, capture or agent task has ended."
            return
        }
        notice = ""
        Task { await run(automatic: false) }
    }

    private func run(automatic: Bool) async {
        let now = Date()
        lastChecked = now
        UserDefaults.standard.set(now, forKey: Self.lastKey)
        let skipped = UserDefaults.standard.string(forKey: Self.skippedKey)
        await engine.check(beta: beta, automatic: automatic, skipped: skipped)
        if automatic, case .available = state { showPanel(activate: false) }
    }

    func install() {
        if let block = installBlock {
            show(block)
            return
        }
        notice = ""
        waitingOn = nil
        Task {
            await engine.install()
            explainWait()
        }
    }

    /// From readyToInstall when the swap had to wait or was put back.
    func installNow() {
        if let block = installBlock {
            show(block)
            return
        }
        notice = ""
        waitingOn = nil
        Task {
            await engine.finish()
            explainWait()
        }
    }

    /// Stop: ends a check, download or verification. The swap itself cannot be stopped. `keepingReady` is set
    /// only for setup's Stop practice (`SetupGate.stopKeepsUpdate`): a verified update waiting for Install is left
    /// as it is, and nothing else changes.
    func stop(keepingReady: Bool = false) {
        if keepingReady, state == .readyToInstall { return }
        forgetConfirmation()
        engine.cancel()
    }

    func later() {
        forgetConfirmation()
        engine.later()
        window?.close()
    }

    func skip() {
        if case .available(let offer) = state {
            UserDefaults.standard.set(offer.version.core, forKey: Self.skippedKey)
        }
        engine.skip()
        window?.close()
    }

    func openDownloadPage() {
        NSWorkspace.shared.open(UpdateSource.downloadPage)
    }

    private func changed(_ new: UpdateState) {
        let old = state
        state = new
        // The confirmation is for one install: it ends with the update, and a swap put back asks again.
        if !Self.mayConfirm(new) { confirmingDraftLoss = false }
        if Self.ended(new) || (old == .installing && new == .readyToInstall) {
            forgetConfirmation()
            consent = UpdateDraftConsent.after(.putBack, consent)
            waitingOn = nil
        }
        if case .downloading(let p) = new { progress = p }
        if new == .checking { progress = 0 }
        guard let phase = Self.phase(new) else { spoken = nil; return }
        let current = (phase, progress)
        if let text = UpdateWaveSpeech.announcement(from: spoken, to: current) {
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        spoken = current
    }

    private static func ended(_ state: UpdateState) -> Bool {
        switch state {
        case .idle, .upToDate, .failed, .unsupportedBuild, .checking: true
        default: false
        }
    }

    static func phase(_ state: UpdateState) -> UpdateWavePhase? {
        switch state {
        case .checking: .checking
        case .downloading: .downloading
        case .verifying: .verifying
        case .readyToInstall: .ready
        case .installing: .installing
        case .failed: .failed
        default: nil
        }
    }

    func showPanel(activate: Bool) {
        let panel = window ?? makePanel()
        window = panel
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
        visible = true
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Proxa update"
        // Later and Close are this window's cancel action: plain Escape reaches them while nothing is running.
        panel.identifier = EscapeTarget.identifier
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        // Release notes are untrusted text: keep this window out of every screen capture, including Proxa's own.
        panel.sharingType = .none
        panel.contentView = NSHostingView(rootView: UpdatePanelView(controller: self))
        panel.center()
        return panel
    }

    func windowWillClose(_ notification: Notification) { visible = false }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window else { return }
        visible = window.isVisible && window.occlusionState.contains(.visible)
    }

    /// After a verified swap only. A fixed helper waits for this process to end, so the single instance lock
    /// is free, then opens the swapped-in bundle. Nothing from the download runs before that open. Returns
    /// false when the helper did not start; the engine then puts the previous version back and nothing quits.
    private func startRelaunch(_ bundle: URL) -> Bool {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        let script = "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\""
        helper.arguments = ["-c", script, "proxa-relaunch", String(getpid()), bundle.path]
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        do { try helper.run() } catch {
            notice = "Proxa could not restart itself, so the update was put back. Install now tries again."
            return false
        }
        self.helper = helper
        DispatchQueue.main.async { [weak self] in self?.quit() }
        return true
    }

    /// Quits only after the helper started. If quitting is cancelled, the helper is stopped, the previous
    /// version goes back in place and the panel returns to readyToInstall with its buttons. A deferred quit
    /// (terminateLater) is settled by `quitAnswered` when the app replies.
    private func quit() {
        quitGate.arm()
        NSApp.terminate(nil)
        quitGate.disarm()
        guard !quitGate.pending else { return }
        quitCancelled(savePending: false)
    }

    /// The app's reply to a deferred quit. Cancel takes the same path as a quit cancelled at once. It is cancelled
    /// by the app only when memory work was still running after the bounded wait (`UpdateQuit.reply`).
    func quitAnswered(_ proceed: Bool) {
        if !proceed { quitCancelled(savePending: true) }
    }

    /// Runs once per relaunch helper, however the cancel arrives.
    private func quitCancelled(savePending: Bool) {
        guard let helper else { return }
        helper.terminate()
        self.helper = nil
        engine.terminationCancelled()
        notice = savePending ? UpdateQuit.putBackLine : "Quitting was cancelled, so the update was put back. Install now tries again."
    }
}

/// The update panel. Release notes are shown with Text(verbatim:), so no Markdown is read and no link can
/// be clicked.
struct UpdatePanelView: View {
    /// Fixed and set apart, so text from GitHub never reads as Proxa's own words.
    static let notesLabel = "From the release page (not checked by Proxa):"
    @ObservedObject var controller: UpdateController
    @Environment(\.colorScheme) private var scheme
    @FocusState private var cancelFocused: Bool
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Proxa update").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let phase = UpdateController.phase(controller.state) {
                UpdateWaveView(progress: controller.waveProgress, phase: phase, live: controller.visible)
                    .frame(height: 150)
            }
            Text(verbatim: status).font(.body).fixedSize(horizontal: false, vertical: true)
            if !controller.notice.isEmpty {
                Text(verbatim: controller.notice).font(.callout).foregroundStyle(palette.textSecondary)
            }
            if case .available(let offer) = controller.state { details(offer) }
            buttons
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 440, alignment: .topLeading)
        .frame(minHeight: 260, alignment: .topLeading)
    }

    private var status: String {
        let current = controller.currentVersion
        switch controller.state {
        case .idle: return "You have Proxa \(current)."
        case .checking: return "Asking GitHub for the latest version number."
        case .upToDate: return "Proxa \(current) is up to date."
        case .available(let offer): return "Proxa \(offer.version.core) is available. You have \(current)."
        case .downloading(let p): return "Downloading, \(UpdateWaveMotion.percent(p)) per cent. Stop cancels it."
        case .verifying: return "Checking the signature, the developer team, notarisation and the version. Stop cancels it."
        case .readyToInstall: return "Every check passed and the update is ready. Press Install now to put it in place and restart Proxa once nothing is running. Stop discards it."
        case .installing: return "Replacing Proxa and restarting. This takes under a second and cannot be stopped."
        case .failed(let reason): return reason.message
        case .unsupportedBuild(let version):
            let found = version.map { "Proxa \($0.core) is available. " } ?? "No newer version was found. "
            return found + "This copy is not signed with a Developer ID, so it cannot check that an update is genuine and will not install one. Use the download page instead."
        }
    }

    private func details(_ offer: UpdateOffer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "Download size \(ByteCountFormatter.string(fromByteCount: offer.size, countStyle: .file)).")
                .font(.callout)
            Text("Install downloads it from GitHub, checks the signed manifest, the developer signature and notarisation, keeps this version as a rollback copy and restarts Proxa. Your settings and memory stay.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            if !offer.notes.isEmpty {
                Text("Release notes").font(.headline).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: UpdatePanelView.notesLabel)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    ScrollView {
                        Text(verbatim: offer.notes)
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel(Text(verbatim: UpdatePanelView.notesLabel + " " + offer.notes))
                    }
                    .frame(maxHeight: 120)
                }
                .padding(8)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.textSecondary.opacity(0.5),
                                                                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if controller.confirmingDraftLoss {
            draftLossConfirmation
        } else {
            choices
            if controller.offersInstallAnyway {
                Button { controller.askInstallAnyway() } label: {
                    Text("Install anyway").frame(minHeight: 44).padding(.horizontal, 12).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.secondary))
                .accessibilityLabel(Text("Install anyway"))
                .accessibilityHint("Asks first. Installing restarts Proxa and your draft is lost.")
            }
        }
    }

    /// Default and Escape are Cancel. Only a press answers it: no voice command or screen text does.
    private var draftLossConfirmation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your draft will be lost. This cannot be undone.")
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Button { controller.cancelInstallAnyway() } label: {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.secondary))
                .keyboardShortcut(.defaultAction)
                .focused($cancelFocused)
                .accessibilityHint("Keeps your draft. Nothing is installed.")
                Button { controller.confirmInstallAnyway() } label: {
                    Text("Install and lose the draft").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.destructive))
                .accessibilityHint("Installs the update and restarts Proxa. Your draft is deleted.")
            }
            // Escape is Cancel as well. Hidden from VoiceOver and the focus order: the visible Cancel is the control.
            Button("Cancel") { controller.cancelInstallAnyway() }
                .keyboardShortcut(.cancelAction)
                .focusable(false)
                .accessibilityHidden(true)
                .frame(width: 0, height: 0)
                .opacity(0)
        }
        .onAppear { cancelFocused = true }
        .onExitCommand { controller.cancelInstallAnyway() }
    }

    @ViewBuilder private var choices: some View {
        HStack {
            switch controller.state {
            case .available:
                Button("Install") { controller.install() }
                    .accessibilityHint("Downloads, checks and installs the update, then restarts Proxa.")
                Button("Later") { controller.later() }.keyboardShortcut(.cancelAction)
                Button("Skip this version") { controller.skip() }
                    .accessibilityHint("Automatic checks will not offer this version again.")
            case .readyToInstall:
                Button("Install now") { controller.installNow() }
                    .accessibilityHint("Replaces Proxa with the verified update and restarts it.")
                Button("Stop") { controller.stop() }.keyboardShortcut(.cancelAction)
                    .accessibilityHint("Cancels the update and deletes what was downloaded.")
            case .checking, .downloading, .verifying:
                Button("Stop") { controller.stop() }.keyboardShortcut(.cancelAction)
                    .accessibilityHint("Cancels the update and deletes what was downloaded.")
            case .installing:
                EmptyView()
            case .unsupportedBuild:
                Button("Open the download page") { controller.openDownloadPage() }
                Button("Close") { controller.later() }.keyboardShortcut(.cancelAction)
            case .failed(let reason):
                if reason == .notWritable {
                    Button("Open the download page") { controller.openDownloadPage() }
                } else {
                    Button("Try again") { controller.checkNow() }
                }
                Button("Close") { controller.later() }.keyboardShortcut(.cancelAction)
            case .idle, .upToDate:
                Button("Check now") { controller.checkNow() }
                Button("Close") { controller.later() }.keyboardShortcut(.cancelAction)
            }
        }
    }
}

/// Settings rows for updates.
struct UpdateSettings: View {
    @ObservedObject var controller = UpdateController.shared
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Updates").font(.headline).accessibilityAddTraits(.isHeader)
            Toggle("Check for updates automatically", isOn: Binding(get: { controller.automatic },
                                                                   set: { controller.automatic = $0 }))
                .accessibilityHint("Sends nothing but a version request to GitHub, at most once a day.")
            Text("Sends nothing but a version request to GitHub, at most once a day, and never during a meeting, a capture or an agent task. GitHub sees your IP address, as with any download. Nothing downloads or installs until you click Install. Installing also lets macOS ask Apple about the update's notarisation.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Include beta releases", isOn: Binding(get: { controller.beta }, set: { controller.beta = $0 }))
                .accessibilityHint("Checks then ask GitHub for the release list, so GitHub can tell betas were requested.")
            HStack {
                Text(verbatim: "Current version \(controller.currentVersion)").font(.callout)
                Spacer()
                Button("Check now") { controller.checkNow() }
                    .disabled(controller.state.active)
                    .accessibilityHint("Asks GitHub for the latest version number and shows the result.")
            }
            Text(verbatim: "Last checked: " + lastChecked).font(.callout).foregroundStyle(palette.textSecondary)
            if controller.couldNotCheck {
                Text(verbatim: UpdateUnknownLaunches.line).font(.callout).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var lastChecked: String {
        guard let date = controller.lastChecked else { return "never" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
