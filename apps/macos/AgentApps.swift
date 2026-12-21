import AppKit
import Carbon
import Security

/// A signed installation is not a process lease. Pin both before review and
/// compare both again before dispatch. An uncertain result never triggers a retry.
@MainActor enum AgentApps {
    @MainActor final class Proof {
        fileprivate let step: AgentStep
        fileprivate let origin: AppIdentity
        fileprivate let target: LaunchTarget?
        fileprivate let running: AppIdentity?
        fileprivate let listed: [AppIdentity]
        fileprivate let expiry = ContinuousClock.now.advanced(by:.seconds(8))
        fileprivate var spent = false
        /// The exact process verified in front after open or switchTo. Set only on success.
        fileprivate(set) var arrived: AppIdentity?
        var bundle: String? { target?.bundle }
        var detail: String { target?.name ?? "" }

        fileprivate init(_ step:AgentStep,origin:AppIdentity,target:LaunchTarget? = nil,
                         running:AppIdentity? = nil,listed:[AppIdentity] = []) {
            self.step = step
            self.origin = origin
            self.target = target
            self.running = running
            self.listed = listed
        }
    }

    private static func allowed(_ origin:AppIdentity) -> Bool {
        origin.pid > 0 && origin.pid != getpid() && !DirectControl.isProtected(origin.bundle) &&
        !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() && MacWorkspace().active == origin
    }

    private static func names(_ candidates:[AppIdentity]) -> [AppIdentity] {
        let byPID = Dictionary(grouping:candidates,by:\.pid)
        let byBundle = Dictionary(grouping:candidates,by:\.bundle)
        return candidates.filter {
            $0.name != nil && !DirectControl.isProtected($0.bundle) && $0.pid != getpid() &&
            byPID[$0.pid]?.count == 1 && byBundle[$0.bundle]?.count == 1
        }.sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    private static func instances(_ target:LaunchTarget) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier:target.bundle).filter { !$0.isTerminated }
    }

    /// Compare the actual running slice with the hash of the approved
    /// installation. Matching bundle names and executable paths alone cannot
    /// establish that the guest is still running the approved code.
    private nonisolated static func signedGuest(_ identity:AppIdentity,target:LaunchTarget) -> Bool {
        var guest:SecCode?
        var code:SecStaticCode?
        var details:CFDictionary?
        let attributes = [kSecGuestAttributePid as String:NSNumber(value:identity.pid)] as CFDictionary
        guard identity.pid > 0, identity.bundle == target.bundle,
              SecCodeCopyGuestWithAttributes(nil,attributes,[],&guest) == errSecSuccess, let guest,
              SecCodeCheckValidity(guest,[],nil) == errSecSuccess,
              SecCodeCopyStaticCode(guest,[],&code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&details) == errSecSuccess,
              let info = details as? [String:Any],
              info[kSecCodeInfoIdentifier as String] as? String == target.bundle,
              let hash = info[kSecCodeInfoUnique as String] as? Data,
              !hash.isEmpty, hash == target.expectedCodeHash else { return false }
        return true
    }

    private struct Arrival:Equatable {
        let identity:AppIdentity
        let handle:AXUIElement
        let window:ScreenBinding.Window
    }

    /// A running app with only closed or minimised windows cannot reliably
    /// produce a visible switch. Activation must not create a fresh document.
    private static func availableWindow(_ pid:pid_t) -> Bool {
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.006)
        let app = AXUIElementCreateApplication(pid)
        do {
            for window in try tree.elements(app,key:"AXWindows",limit:32) {
                if try tree.owned(window), try tree.text(window,"AXRole") == "AXWindow",
                   try tree.text(window,"AXSubrole") == "AXStandardWindow",
                   try !tree.flag(window,"AXMinimized"), try !tree.flag(window,"AXModal"),
                   try tree.sheetFree(window), let frame = try tree.frame(window), !frame.isEmpty { return true }
            }
        } catch { return false }
        return false
    }

    private static func arrival(_ identity:AppIdentity) -> Arrival? {
        let pid = identity.pid
        guard MacWorkspace().active == identity, let window = ScreenBinding.frontWindow(pid),
              ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),pointer:.zero,visible:false) != nil
        else { return nil }
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.006)
        let app = AXUIElementCreateApplication(pid)
        do {
            guard try tree.flag(app,"AXFrontmost"), let handle = try tree.related(app,"AXFocusedWindow"),
                  try tree.owned(handle), try tree.related(app,"AXMainWindow") == handle,
                  try tree.text(handle,"AXRole") == "AXWindow",
                  try tree.text(handle,"AXSubrole") == "AXStandardWindow",
                  try !tree.flag(handle,"AXMinimized"), try !tree.flag(handle,"AXHidden"),
                  try !tree.flag(handle,"AXModal"), try !tree.flag(handle,"AXBusy"),
                  try tree.sheetFree(handle), try tree.frame(handle) == window.bounds,
                  try tree.related(app,"AXFocusedWindow") == handle,
                  ScreenBinding.frontWindow(pid) == window, MacWorkspace().active == identity else { return nil }
            return Arrival(identity:identity,handle:handle,window:window)
        } catch { return nil }
    }

    private static func known(_ input:String) -> Bool {
        let key = input.lowercased()
        return Command.apps[key] != nil || ["text edit","chrome","google chrome"].contains(key) ||
            EditorApp.named(key) != nil
    }

    private static func accepts(_ op:AgentStep.Op,origin:AppIdentity,running:AppIdentity?) -> Bool {
        switch op {
        case .open: return running == nil || running != origin
        case .switchTo: return running != nil && running != origin
        case .hide: return running == origin
        case .quit: return running == origin && origin.bundle != "com.apple.finder"
        default: return false
        }
    }

    /// What a spoken "switch to <app>" should say before anything is dispatched. Reads names and running
    /// processes only. Nil when the name matches no installed app that Proxa may switch to.
    enum Presence:Equatable { case notOpen(String), front(String), open(String), blocked(DriveSentences.SwitchBlock) }

    static func presence(_ text:String,origin:AppIdentity) async -> Presence? {
        // Safety reasons are named, not hidden behind "I can’t find that app".
        if IsSecureEventInputEnabled() { return .blocked(.secureInput) }
        if DirectControl.isProtected(origin.bundle) { return .blocked(.originProtected) }
        guard allowed(origin), let target = await Task.detached(priority:.userInitiated,operation:{
            LaunchTarget.resolve(text)
        }).value else { return nil }
        if DirectControl.isProtected(target.bundle) { return .blocked(.targetProtected) }
        guard target.name.utf8.count <= 100, ScreenSnapshot.mask(target.name) == target.name else { return nil }
        let matches = instances(target)
        if matches.isEmpty { return .notOpen(target.name) }
        guard matches.count == 1, let app = matches.first, target.matches(app),
              let identity = MacWorkspace.identity(app) else { return nil }
        return identity == origin ? .front(target.name) : .open(target.name)
    }

    static func prepare(_ step:AgentStep,origin:AppIdentity,anyApp:Bool = false) async -> Proof? {
        guard allowed(origin) else { return nil }
        if step.op == .listApps {
            return Proof(step,origin:origin,listed:names(MacWorkspace().candidates))
        }
        guard [.open,.switchTo,.hide,.quit].contains(step.op), let text = step.text, anyApp ? step.op == .switchTo : known(text),
              let target = await Task.detached(priority:.userInitiated,operation:{
                  LaunchTarget.resolve(text)
              }).value, allowed(origin), !DirectControl.isProtected(target.bundle),
              target.name.utf8.count <= 100, ScreenSnapshot.mask(target.name) == target.name ||
                EditorApp.named(target.name) == .premiere else { return nil }
        let matches = instances(target)
        var running:AppIdentity?
        if !matches.isEmpty {
            guard matches.count == 1, let app = matches.first, target.matches(app),
                  let identity = MacWorkspace.identity(app), identity.pid != getpid() else { return nil }
            running = identity
        }
        guard accepts(step.op,origin:origin,running:running),
              running != nil || target.bundle != origin.bundle else { return nil }
        let expected = running
        guard await Task.detached(priority:.userInitiated,operation:{
            target.valid() && (expected.map { signedGuest($0,target:target) } ?? true)
        }).value, allowed(origin), instances(target).map(MacWorkspace.identity) == (expected.map { [$0] } ?? [])
        else { return nil }
        if let expected, step.op == .open || step.op == .switchTo {
            guard availableWindow(expected.pid) else { return nil }
        }
        return Proof(step,origin:origin,target:target,running:running)
    }

    /// The executor owns approval, snapshot revalidation and cancellation.
    /// 'current' includes the original focus. 'live' omits it only after the
    /// intentional change of front app. Neither predicate can grant approval.
    static func perform(_ proof:Proof,origin:AppIdentity,reviewed:Bool,
                        current:@MainActor () -> Bool,live:@MainActor () -> Bool) async -> AgentExecutor.Result {
        func alive() -> Bool {
            !Task.isCancelled && ContinuousClock.now < proof.expiry && AXIsProcessTrusted() &&
                !IsSecureEventInputEnabled() && live()
        }
        guard !proof.spent, proof.origin == origin, alive(), allowed(origin), current() else { return .refused }
        proof.spent = true
        let op = proof.step.op
        if op == .listApps {
            guard names(MacWorkspace().candidates) == proof.listed, current(), alive() else { return .refused }
            let list = proof.listed.compactMap(\.name)
            return .verified(list.isEmpty ? "No supported system apps are running" :
                "Running system apps include " + list.joined(separator:", "))
        }
        guard let target = proof.target, op != .quit || reviewed,
              accepts(op,origin:origin,running:proof.running),
              alive(), allowed(origin), current() else { return .refused }

        let matches = instances(target)
        let receipt = LaunchReceipt()
        if let pinned = proof.running {
            guard matches.count == 1, let app = matches.first, target.matches(app),
                  MacWorkspace.identity(app) == pinned, signedGuest(pinned,target:target),
                  MacWorkspace.identity(app) == pinned, allowed(origin), alive(), current() else { return .refused }
            receipt.app = app
            switch op {
            case .open,.switchTo:
                guard availableWindow(pinned.pid), MacWorkspace.identity(app) == pinned, alive(), current() else { return .refused }
                guard app.activate(options:[]) else { return .uncertain }
            case .hide:
                guard app.isActive, !app.isHidden else { return .refused }
                guard app.hide() else { return .uncertain }
            case .quit:
                // Let the app present its own save questions. Never dismiss
                // them, send keystrokes, force termination or try again.
                guard reviewed, app.isActive, !app.isHidden else { return .refused }
                guard app.terminate() else { return .uncertain }
            default: return .refused
            }
        } else {
            guard op == .open, matches.isEmpty, current(), allowed(origin), alive() else { return .refused }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.createsNewApplicationInstance = false
            config.promptsUserIfNeeded = false
            NSWorkspace.shared.openApplication(at:target.url,configuration:config) { app,error in
                let failed = error != nil || app == nil
                Task { @MainActor in
                    receipt.failed = failed
                    receipt.app = app
                }
            }
        }

        var confirmed:AppIdentity?
        var firstWindow:Arrival?
        while alive() {
            do { try await Task.sleep(for:.milliseconds(75)) } catch { return .cancelled }
            guard alive() else { break }
            if receipt.failed { return .uncertain }
            guard let app = receipt.app else { continue }
            if op == .quit {
                guard let pinned = proof.running else { return .uncertain }
                if app.isTerminated {
                    guard NSRunningApplication(processIdentifier:pinned.pid) == nil,
                          MacWorkspace.processStart(pinned.pid) == nil, instances(target).isEmpty,
                          MacWorkspace().active != pinned, alive() else { return .uncertain }
                    return .verified(target.name + " quit")
                }
                guard MacWorkspace.identity(app) == pinned else { return .uncertain }
                continue
            }
            guard !app.isTerminated else { return .uncertain }
            if !app.isFinishedLaunching { continue }
            guard target.matches(app), let identity = MacWorkspace.identity(app),
                  proof.running == nil || proof.running == identity,
                  instances(target).map(MacWorkspace.identity) == [identity] else { return .uncertain }
            let active = MacWorkspace().active
            let success = op == .hide ? (app.isHidden && active != nil && active != identity) :
                (app.isActive && !app.isHidden && active == identity)
            if !success {
                if confirmed != nil || (op != .hide && active != nil && active != origin && active != identity) {
                    return .uncertain
                }
                continue
            }
            if op != .hide {
                guard let sample = arrival(identity) else {
                    if firstWindow != nil { return .uncertain }
                    continue
                }
                if let firstWindow, firstWindow != sample { return .uncertain }
                firstWindow = sample
            }
            if confirmed == identity, alive() {
                guard signedGuest(identity,target:target), MacWorkspace.identity(app) == identity,
                      op == .hide ? app.isHidden : arrival(identity) == firstWindow, alive() else { return .uncertain }
                if op != .hide { proof.arrived = identity }
                return .verified(target.name + (op == .hide ? " is hidden" : " is in front"))
            }
            confirmed = identity
        }
        return Task.isCancelled || !live() ? .cancelled : .uncertain
    }

    @MainActor private final class LaunchReceipt {
        var app:NSRunningApplication?
        var failed = false
    }

    static func check() {
        let editor = AppIdentity(pid:123,path:AppIdentity.systemPath("TextEdit"),bundle:"com.apple.TextEdit",launched:Date())
        let finder = AppIdentity(pid:234,path:AppIdentity.systemPath("Finder"),bundle:"com.apple.finder",launched:Date())
        let replaced = AppIdentity(pid:123,path:editor.path,bundle:editor.bundle,launched:editor.launched.addingTimeInterval(1))
        precondition(names([finder,editor]).compactMap(\.name) == ["Finder","TextEdit"])
        precondition(names([finder,editor,replaced]) == [finder])
        precondition(known("Text Edit") && known("Google Chrome") && !known("Terminal") && !known("../Finder"))
        precondition(accepts(.open,origin:editor,running:nil))
        precondition(!accepts(.switchTo,origin:editor,running:nil))
        precondition(accepts(.switchTo,origin:editor,running:finder))
        precondition(!accepts(.hide,origin:editor,running:finder))
        precondition(!accepts(.quit,origin:editor,running:replaced))
        precondition(!accepts(.quit,origin:finder,running:finder))
        precondition(accepts(.quit,origin:editor,running:editor))
    }
}
