import AppKit
import Carbon

typealias PointerProof = BrowserManual.PointerEvidence<AXUIElement>

extension BrowserManual.PointerEvidence where Node == AXUIElement {
    @MainActor static func read(pid:pid_t,point:CGPoint,deadline:ContinuousClock.Instant) -> Self? {
        guard ContinuousClock.now < deadline, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return nil }
        let tree = BrowserManual.LiveTree(pid:pid,deadline:deadline,timeout:0.003)
        let app = AXUIElementCreateApplication(pid)
        do {
            try tree.prepare(app)
            var hit:AXUIElement?
            guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success,
                  let hit, let proof = try BrowserManual.pointerEvidence(tree,hit:hit,point:point) else { return nil }
            try tree.prepare(app)
            var finalHit:AXUIElement?
            guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&finalHit) == .success,
                  finalHit == proof.hit, !Task.isCancelled, !IsSecureEventInputEnabled(), AXIsProcessTrusted(),
                  ContinuousClock.now < deadline else { return nil }
            return proof
        } catch { return nil }
    }

    @MainActor func current(pid:pid_t) -> Bool {
        Self.read(pid:pid,point:point,deadline:.now.advanced(by:.milliseconds(24))) == self
    }
}

/// The page stamp's kept window verdicts (core/WindowPrivacyCache.swift), main actor only. Taken by one full read
/// with its own budget (`AXBudget.windowPrivacySeconds`) off the main thread at the start of a spoken request, an
/// agent step or a guide, never on a tight capture path. Cleared on Stop and when another app comes forward. A kept
/// verdict is used only for the very window it was taken from: the Accessibility element is compared whole.
@MainActor enum WindowPrivacyMemo {
    private static var cache = WindowPrivacyCache()
    private static var windows = [WindowPrivacyCache.Key:AXUIElement]()

    private static var now:TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func key(_ pid:pid_t,_ window:AXUIElement) -> WindowPrivacyCache.Key {
        .init(pid:pid,window:Int(bitPattern:UInt(CFHash(window))))
    }

    private static var judging = Set<pid_t>()

    static func entry(pid:pid_t,window:AXUIElement) -> WindowPrivacyCache.Entry? {
        let key = key(pid,window)
        guard let held = windows[key], CFEqual(held,window), let bundle = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier,
              let found = cache.lookup(key,bundle:bundle,at:now) else { return nil }
        // Past half its life, a new full read is started in the background for the next look. Never waited for here.
        if now - found.at > WindowPrivacyCache.lifetime / 2 { start(pid) }
        return found
    }

    /// Starts the full read for the front window of a browser, off the main thread, at the start of a spoken
    /// request, an agent loop or a guide. Not awaited: the next capture uses what it keeps.
    static func prime(_ origin:AppIdentity) {
        prime(pid:origin.pid,bundle:origin.bundle)
    }

    /// The same, by process and bundle. Dwell (apps/macos/GazeFlow.swift) primes the window it reads this way.
    static func prime(pid:pid_t,bundle:String) {
        guard PrivateWindow.isBrowser(bundle), pid != getpid() else { return }
        start(pid)
    }

    private static func start(_ pid:pid_t) {
        guard !judging.contains(pid), AXIsProcessTrusted() else { return }
        judging.insert(pid)
        Task.detached(priority:.userInitiated) {
            await judge(pid:pid)
            await MainActor.run { _ = judging.remove(pid) }
        }
    }

    /// Stop and a change of app clear every kept verdict.
    static func clear() {
        cache.clear()
        windows.removeAll()
        generation &+= 1
    }

    /// Bumped by every clear, so a read that started before Stop or a change of app keeps nothing.
    private static var generation = 0

    private struct Judged:@unchecked Sendable {
        let window:AXUIElement
        let bundle:String
        let verdict:PrivateWindow.Verdict
        let install:PrivateWindow.Install
        let read:Bool
    }

    /// The full read of the focused window of a browser, off the main thread, then kept on the main actor.
    nonisolated static func judge(pid:pid_t) async {
        let started = await MainActor.run { generation }
        let judged:Judged? = {
            let deadline = ContinuousClock.now.advanced(by:.milliseconds(Int(AXBudget.windowPrivacySeconds * 1000)))
            let tree = BrowserManual.LiveTree(pid:pid,deadline:deadline,timeout:Float(AXBudget.windowPrivacyCallSeconds))
            guard let bundle = tree.bundle, PrivateWindow.isBrowser(bundle), let pair = try? tree.focused() else { return nil }
            let window = pair.window
            let seen = BrowserManual.windowPrivacy(tree,window:window,scanPage:true)
            let done:Bool = seen.read && ContinuousClock.now < deadline
            return Judged(window:window,bundle:bundle,verdict:seen.verdict,install:BrowserManual.install(tree),read:done)
        }()
        guard let judged, !Task.isCancelled else { return }
        await MainActor.run {
            guard generation == started else { return }
            let key = key(pid,judged.window)
            if cache.store(key,bundle:judged.bundle,verdict:judged.verdict,install:judged.install,read:judged.read,at:now) {
                windows = windows.filter { entry in cache.entries.contains { $0.key == entry.key } }
                windows[key] = judged.window
            }
        }
    }
}

/// Worker threads compare immutable AX handles. Never use them to dispatch actions.
struct GuideOnset: @unchecked Sendable, Equatable {
    let pid:pid_t
    let focus:BrowserManual.GuideFocus<AXUIElement>
    // Process-local change detector only. Do not retain addresses or send them to a model.
    // Issued on the shared gate (`PrivateWindow.stamp`): Chrome and Brave after a complete read with no private
    // signal where their generated strings cover the running copy, Safari only when confirmed. Every consumer today
    // needs only that gate; a feature that needs a confirmed window must not rely on this stamp (dictation insert
    // keeps its own confirmed-only stamp in apps/macos/Desktop.swift).
    // On the tight capture paths the verdict comes from `WindowPrivacyMemo` (one full read kept for 5 seconds) plus a
    // fresh read of the window's flags, title and identifier; with nothing kept there is no stamp.
    let pageStamp:Int?

    /// The tight path: the window's verdict kept by `WindowPrivacyMemo` (taken once by a full read off this path),
    /// a fresh cheap read of its own flags, title and identifier, and the pure rule in core/WindowPrivacyCache.swift.
    /// No kept verdict issues no stamp. Any private signal in the fresh read refuses whatever was kept.
    static func stamp(_ tree:BrowserManual.LiveTree,focus:BrowserManual.GuideFocus<AXUIElement>,
                      kept:WindowPrivacyCache.Entry?) throws -> Int? {
        guard let area = focus.area, let kept, kept.key.pid == tree.pid, kept.bundle == (tree.bundle ?? "") else { return nil }
        let reading = BrowserManual.TreeReading(tree)
        let fresh = WindowPrivacyCache.Fresh(privateFlag:reading.bool(focus.window,"AXPrivateBrowsing"),
                                             incognitoFlag:reading.bool(focus.window,"AXIncognito"),
                                             title:reading.string(focus.window,"AXTitle") ?? "",
                                             identifier:reading.string(focus.window,"AXIdentifier") ?? "",
                                             read:!reading.failed)
        guard WindowPrivacyCache.stamp(kept,fresh:fresh).issued else { return nil }
        guard let url = try tree.text(area,"AXURL"), BrowserManual.host(url) != nil else { return nil }
        return url.hashValue
    }

    /// The same, looking the window up in the main actor's memo.
    @MainActor static func stamp(_ tree:BrowserManual.LiveTree,focus:BrowserManual.GuideFocus<AXUIElement>) throws -> Int? {
        try stamp(tree,focus:focus,kept:WindowPrivacyMemo.entry(pid:tree.pid,window:focus.window))
    }

    var chrome:BrowserManual.ChromeOnset? {
        guard let area = focus.area else { return nil }
        return .init(window:focus.window,focus:focus.focus,area:area)
    }

    /// Start the AX connection off the audio path. This sample has no target
    /// authority and is never stored. The speech onset must still succeed.
    @MainActor static func prepare(_ origin:AppIdentity) -> Task<Void,Never>? {
        guard LearningScreen.allowed(origin), origin.pid != getpid(), AXIsProcessTrusted(),
              !IsSecureEventInputEnabled(), MacWorkspace().active == origin else { return nil }
        let pid = origin.pid
        let browser = PrivateWindow.isBrowser(origin.bundle)
        return Task.detached(priority:.userInitiated) {
            guard !Task.isCancelled, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return }
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(150)),timeout:0.12)
            _ = try? tree.text(AXUIElementCreateApplication(pid),"AXRole")
            // A browser's window verdict is taken here, once, off the capture path, for the page stamp.
            if browser { await WindowPrivacyMemo.judge(pid:pid) }
        }
    }

    @MainActor static func capture(_ origin:AppIdentity,deadline:ContinuousClock.Instant) -> Self? {
        guard ContinuousClock.now < deadline, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              LearningScreen.allowed(origin), MacWorkspace().active == origin else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:deadline,timeout:0.003)
        // Safari binds its web area (the tab) the Chrome way only with proxa.browser.safari on.
        let web = origin.bundle == "com.google.Chrome" || (origin.bundle == SafariWeb.bundle && SafariWeb.on)
        guard let evidence = try? BrowserManual.guideFocus(tree,chrome:web),
              ContinuousClock.now < deadline, !IsSecureEventInputEnabled(), AXIsProcessTrusted() else { return nil }
        let stamp = try? Self.stamp(tree,focus:evidence)
        guard ContinuousClock.now < deadline else { return nil }
        return Self(pid:origin.pid,focus:evidence,pageStamp:stamp)
    }

    func matches(_ tree:BrowserManual.LiveTree) throws -> Bool {
        guard pid == tree.pid else { return false }
        return try BrowserManual.guideFocus(tree,chrome:focus.area != nil) == focus
    }

    @MainActor func current(_ origin:AppIdentity) -> Bool {
        Self.capture(origin,deadline:.now.advanced(by:.milliseconds(16))) == self
    }
}
