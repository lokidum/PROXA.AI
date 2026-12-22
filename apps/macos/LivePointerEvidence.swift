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

/// Worker threads compare immutable AX handles. Never use them to dispatch actions.
struct GuideOnset: @unchecked Sendable, Equatable {
    let pid:pid_t
    let focus:BrowserManual.GuideFocus<AXUIElement>
    // Process-local change detector only. Do not retain addresses or send them to a model.
    let pageStamp:Int?

    static func stamp(_ tree:BrowserManual.LiveTree,focus:BrowserManual.GuideFocus<AXUIElement>) throws -> Int? {
        guard let area = focus.area else { return nil }
        // Only a window confirmed not private by the layered rule in core/PrivateWindow.swift: the false flag and
        // Safari's toolbar address field together, and a complete read. One false flag alone is not enough.
        let bundle = NSRunningApplication(processIdentifier:tree.pid)?.bundleIdentifier
        let reading = BrowserManual.TreeReading(tree)
        let verdict = PrivateWindow.verdict(reading,window:focus.window,bundle:bundle,language:PrivateWindow.appLanguage)
        guard verdict.confirmed, !reading.failed else { return nil }
        guard let url = try tree.text(area,"AXURL"), BrowserManual.host(url) != nil else { return nil }
        return url.hashValue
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
        return Task.detached(priority:.userInitiated) {
            guard !Task.isCancelled, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return }
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(150)),timeout:0.12)
            _ = try? tree.text(AXUIElementCreateApplication(pid),"AXRole")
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
