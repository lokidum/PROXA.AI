import AppKit
import SwiftUI

/// The screen lock, display sleep and Low Power Mode, read from notifications only. No permission, no polling.
/// The mark (`ProxaMarkView`) stops moving while nobody can see it, and the dwell timer (apps/macos/GazeFlow.swift)
/// slows to once a second. The lock notifications are undocumented, so a lock is also read once at launch from the
/// session dictionary; both are best effort and only ever make Proxa do less.
@MainActor final class ScreenPower: ObservableObject {
    static let shared = ScreenPower()

    @Published private(set) var screenLocked = false
    @Published private(set) var displaysAsleep = false
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var tokens: [NSObjectProtocol] = []

    private init() {
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any],
           let locked = session["CGSSessionScreenIsLocked"] as? Bool {
            screenLocked = locked
        }
        let distributed = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            tokens.append(distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked = locked }
            })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let asleep: [(Notification.Name, Bool)] = [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false),
                                                   (NSWorkspace.willSleepNotification, true), (NSWorkspace.didWakeNotification, false)]
        for (name, value) in asleep {
            tokens.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displaysAsleep = value }
            })
        }
        // Fast user switching away from this session counts as locked: nothing of Proxa's is on screen.
        for (name, locked) in [(NSWorkspace.sessionDidResignActiveNotification, true), (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            tokens.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked = locked }
            })
        }
        tokens.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        })
    }
}

/// What the mark knows when it decides how often to redraw.
struct MarkPaceFacts: Equatable {
    enum Activity: Equatable { case idle, moving, settled }
    var activity: Activity
    var still: Bool
    var visible: Bool
    var screenLocked: Bool
    var displaysAsleep: Bool
    var lowPower: Bool
}

/// How the mark's timeline runs: paused, or at most one frame every `interval` seconds.
struct MarkPace: Equatable {
    var paused: Bool
    var interval: Double
}

@MainActor enum MarkPacing {
    /// The rule. The app installs core/MarkFrameRate.swift at launch (`App.installMarkPacing`). Until then, and in
    /// the component checks that build this folder alone, the mark moves as it always did.
    static var rule: (MarkPaceFacts) -> MarkPace = { facts in
        MarkPace(paused: facts.still || facts.activity == .settled, interval: 1.0 / 60)
    }
}

/// Reports whether the window holding a view is on screen and not fully covered. Follows the window's occlusion
/// notifications only, so it costs nothing between changes.
struct WindowShownReader: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.changed = changed
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) { view.changed = changed }

    final class ReaderView: NSView {
        var changed: ((Bool) -> Void)?
        /// Written only on the main thread; read once more in `deinit`, when nothing else can reach the view.
        nonisolated(unsafe) private var token: NSObjectProtocol?
        private var last: Bool?

        deinit {
            if let token { NotificationCenter.default.removeObserver(token) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let token { NotificationCenter.default.removeObserver(token) }
            token = nil
            guard let window else { report(false); return }
            token = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window,
                                                           queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportWindow() }
            }
            reportWindow()
        }

        private func reportWindow() {
            guard let window else { report(false); return }
            report(window.isVisible && window.occlusionState.contains(.visible))
        }

        private func report(_ shown: Bool) {
            guard shown != last else { return }
            last = shown
            // Never during a view update: the change lands on the next turn of the main queue.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.changed?(shown) }
            }
        }
    }
}
