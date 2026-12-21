import Foundation

/// Pure decisions for the plan loop following its own change of front app or
/// window (`proxa.agent.loop.continue`, off by default). Nothing here can
/// authorise a step: the executor still checks, reviews and verifies it. These
/// functions only say whether a front that is no longer the loop's original
/// one is exactly the one the step aimed for, so the step's verified result can
/// stand and the loop may bind to it. Anything uncertain answers false.
enum LoopTransit {
    /// What the step aimed for, worked out before it runs.
    enum Target: Equatable {
        /// open or switchTo: a different app with this bundle.
        case app(bundle: String)
        /// nextWindow or chooseWindow: this window of the same process.
        case window(AppIdentity, id: UInt32)
        /// desktop: the same process with a front window other than the one left behind.
        case otherWindow(AppIdentity, leaving: UInt32)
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
        case .desktop:
            return .otherWindow(origin, leaving: window)
        default:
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
        case .window(let app, let id):
            return id != 0 && app == origin && front.app == app && front.window == id
        case .otherWindow(let app, let leaving):
            return front.window != 0 && app == origin && front.app == app && front.window != leaving
        }
    }

    /// While the loop is performing the step that set `target`, the step's
    /// authorisation may hold for the targeted front as well as the original
    /// one. Every guard must still hold. No target means no allowance.
    static func allows(_ target: Target?, origin: AppIdentity, front: Front?, guards: Guards) -> Bool {
        guard let target, let front, guards.hold else { return false }
        return matches(target, origin: origin, front: front, needsWindow: false)
    }

    /// After the step was verified: the new front must be the target, the
    /// same in two samples taken a short interval apart, with every guard
    /// holding at both. Only then may the loop replace its origin.
    static func rebind(_ target: Target?, origin: AppIdentity,
                       first: Front?, firstGuards: Guards, second: Front?, secondGuards: Guards) -> Bool {
        guard let target, let first, let second, first == second,
              firstGuards.hold, secondGuards.hold else { return false }
        return matches(target, origin: origin, front: first) && matches(target, origin: origin, front: second)
    }
}
