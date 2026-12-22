import AppKit
import Network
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
    /// False while the panel is closed or covered, which stops the wave's timeline.
    @Published private(set) var visible = false
    /// Three launches in a row left an unfinished update alone because Gatekeeper's answer was unknown.
    @Published private(set) var couldNotCheck = false
    static let unknownKey = "proxa.update.unknownLaunches"
    /// Meeting, capture, agent loop. Set by the app.
    var activity: () -> (meeting: Bool, capture: Bool, agent: Bool) = { (false, false, false) }
    /// A video export is writing or draining. Set by the app.
    var exporting: () -> Bool = { false }
    /// True when quitting was deferred (terminateLater), not cancelled. Set by the app.
    var quitPending: () -> Bool = { false }

    let engine: UpdateEngine
    private var timer: Timer?
    private var window: NSPanel?
    private var monitor: NWPathMonitor?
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
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let costly = path.isExpensive
            let low = path.isConstrained
            Task { @MainActor in self?.expensive = costly; self?.constrained = low }
        }
        monitor.start(queue: .main)
        self.monitor = monitor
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

    var installAllowed: Bool { UpdateSchedule.installAllowed(context(automatic: true)) }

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
        guard installAllowed else {
            notice = "Proxa installs once the meeting, capture, agent task or video export has ended."
            return
        }
        notice = ""
        Task { await engine.install() }
    }

    /// From readyToInstall when the swap had to wait or was put back.
    func installNow() {
        guard installAllowed else {
            notice = "Proxa installs once the meeting, capture, agent task or video export has ended."
            return
        }
        notice = ""
        Task { await engine.finish() }
    }

    /// Stop: ends a check, download or verification. The swap itself cannot be stopped.
    func stop() { engine.cancel() }

    func later() {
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
        state = new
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
        NSApp.terminate(nil)
        guard !quitPending() else { return }
        quitCancelled()
    }

    /// The app's reply to a deferred quit. Cancel takes the same path as a quit cancelled at once.
    func quitAnswered(_ proceed: Bool) {
        if !proceed { quitCancelled() }
    }

    /// Runs once per relaunch helper, however the cancel arrives.
    private func quitCancelled() {
        guard let helper else { return }
        helper.terminate()
        self.helper = nil
        engine.terminationCancelled()
        notice = "Quitting was cancelled, so the update was put back. Install now tries again."
    }
}

/// The update panel. Release notes are shown with Text(verbatim:), so no Markdown is read and no link can
/// be clicked.
struct UpdatePanelView: View {
    /// Fixed and set apart, so text from GitHub never reads as Proxa's own words.
    static let notesLabel = "From the release page (not checked by Proxa):"
    @ObservedObject var controller: UpdateController
    @Environment(\.colorScheme) private var scheme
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
        case .readyToInstall: return "Every check passed. Proxa replaces itself and restarts as soon as no meeting, capture, agent task or export is running. Install now does it at once, Stop discards it."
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
