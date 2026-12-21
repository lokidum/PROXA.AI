import Foundation

/// Pure decisions for the plan loop following its own change of front app or
/// window (`proxa.agent.loop.continue`, off by default). Nothing here can
/// authorise a step: the executor still checks, reviews and verifies it. These
/// functions only say whether a front that is no longer the loop's original
/// one is exactly the one the step aimed for, so the step's verified result can
/// stand and the loop may bind to it. Anything uncertain answers false.
/// A desktop change never qualifies: the app in front on another desktop is
/// not something the step chose.
enum LoopTransit {
    /// What the step aimed for.
    enum Target: Equatable {
        /// open or switchTo while in flight: a different app with this bundle.
        /// Never enough for a rebind on its own.
        case app(bundle: String)
        /// open or switchTo after the executor verified this exact process
        /// (pid, path, bundle and launch time, as `AgentApps` checks them).
        case arrived(AppIdentity)
        /// nextWindow or chooseWindow: this window of the same process.
        case window(AppIdentity, id: UInt32)
    }

    /// The front app and its front window, as sampled. Window 0 means the
    /// app has no window on screen yet, as while a launched app starts.
    struct Front: Equatable {
        let app: AppIdentity
        let window: UInt32
    }

    /// Every guard the loop already respects. None of them is relaxed by transit.
    struct Guards: Equatable {
        /// `proxa.agent.loop.continue`, read when the check runs.
        var enabled: Bool
        /// The caller's original `valid()` (Stop, Self Drive, meeting, reading
        /// and the rest of `agentLoopAllowed`) and the plan loop flag.
        var valid: Bool
        /// Task cancellation or the loop's latched Stop.
        var cancelled: Bool
        var secureInput: Bool
        /// The original app or the front app is protected, or the front is unknown.
        var protected: Bool
        /// The front app is Proxa itself.
        var ownProcess: Bool

        var hold: Bool { enabled && valid && !cancelled && !secureInput && !protected && !ownProcess }
        static let clear = Guards(enabled: true, valid: true, cancelled: false, secureInput: false,
                                  protected: false, ownProcess: false)
    }

    /// One sample of the front with the guards read at the same moment.
    struct Sample: Equatable {
        let front: Front?
        let guards: Guards
    }

    /// What the rebind captured for the new front, read natively.
    struct Capture: Equatable {
        /// The window `ScreenBinding.frontWindow` gave and its bounds.
        var window: UInt32?
        var bounds: CGRect?
        /// The pid and Accessibility frame of the window `GuideOnset.capture` found focused.
        var focusPID: Int32?
        var focusFrame: CGRect?
        /// The displays are the ones the loop started with.
        var displaysUnchanged: Bool
        /// The new binding and onset still describe the screen after capture.
        var bindingCurrent: Bool
        var onsetCurrent: Bool
    }

    /// The target for a front-changing step, or nil when there is none that
    /// can be checked. `bundle` is the resolved app for open and switchTo.
    /// `chosen` is the window the step will raise for nextWindow and chooseWindow.
    static func target(_ op: AgentStep.Op, origin: AppIdentity, window: UInt32,
                       bundle: String? = nil, chosen: UInt32? = nil) -> Target? {
        guard origin.pid > 0, !origin.bundle.isEmpty, !DirectControl.isProtected(origin.bundle), window != 0 else { return nil }
        switch op {
        case .open, .switchTo:
            guard let bundle, !bundle.isEmpty, bundle != origin.bundle, !DirectControl.isProtected(bundle) else { return nil }
            return .app(bundle: bundle)
        case .nextWindow, .chooseWindow:
            guard let chosen, chosen != 0, chosen != window else { return nil }
            return .window(origin, id: chosen)
        default:
            return nil
        }
    }

    /// After the executor verified the step. An app target becomes the exact
    /// process the executor verified, or nothing. A window target already names its process.
    static func pin(_ target: Target?, arrived: AppIdentity?, origin: AppIdentity) -> Target? {
        switch target {
        case .app(let bundle)?:
            guard let arrived, arrived.pid > 0, arrived.bundle == bundle, arrived != origin, arrived.pid != origin.pid,
                  !DirectControl.isProtected(arrived.bundle) else { return nil }
            return .arrived(arrived)
        case .window(let app, _)?:
            return app == origin && arrived == nil ? target : nil
        case .arrived?, nil:
            return nil
        }
    }

    /// True only when the front is exactly what the target names. A launched
    /// app may be in front before its first window, so only an app target in
    /// flight may lack one; a rebind always needs the window.
    static func matches(_ target: Target, origin: AppIdentity, front: Front, needsWindow: Bool = true) -> Bool {
        guard front.app.pid > 0, !DirectControl.isProtected(front.app.bundle) else { return false }
        switch target {
        case .app(let bundle):
            return (front.window != 0 || !needsWindow) &&
                front.app.bundle == bundle && front.app != origin && front.app.pid != origin.pid
        case .arrived(let app):
            return front.window != 0 && app != origin && front.app == app
        case .window(let app, let id):
            return id != 0 && app == origin && front.app == app && front.window == id
        }
    }

    /// While the loop is performing the step that set `target`, the step's
    /// authorisation may hold for the targeted front as well as the original
    /// one. Every guard must still hold. No target means no allowance.
    static func allows(_ target: Target?, origin: AppIdentity, front: Front?, guards: Guards) -> Bool {
        guard let target, let front, guards.hold else { return false }
        return matches(target, origin: origin, front: front, needsWindow: false)
    }

    /// The native `authorised` closure: the loop's original check, or the
    /// transit allowance on unchanged displays.
    static func authorise(original: Bool, target: Target?, origin: AppIdentity, front: Front?,
                          guards: Guards, displaysUnchanged: Bool) -> Bool {
        original || (displaysUnchanged && allows(target, origin: origin, front: front, guards: guards))
    }

    /// After the step was verified and pinned: three samples (before, a short
    /// interval later, and after the captures) must show the same front, the
    /// pinned target, with every guard holding; the captured binding window
    /// must be that front window and the same window the onset found focused.
    /// Only then may the loop replace its origin.
    static func rebind(_ target: Target?, origin: AppIdentity, samples: [Sample], capture: Capture) -> Bool {
        guard let target, samples.count == 3 else { return false }
        switch target {
        case .arrived, .window: break
        case .app: return false
        }
        guard let front = samples[0].front,
              samples.allSatisfy({ $0.front == front && $0.guards.hold }),
              matches(target, origin: origin, front: front) else { return false }
        guard let window = capture.window, window == front.window, let bounds = capture.bounds,
              let focus = capture.focusFrame, capture.focusPID == front.app.pid, focus == bounds,
              capture.displaysUnchanged, capture.bindingCurrent, capture.onsetCurrent else { return false }
        return true
    }
}
