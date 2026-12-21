import AppKit
import Carbon

/// What one plan loop is bound to. Created from the speech onset and replaced
/// only by a successful rebind (`proxa.agent.loop.continue`, off by default).
/// With the flag off nothing ever replaces it, so the loop sees exactly the
/// origin, binding and onset it always did.
@MainActor final class AgentLoopContext {
    private(set) var origin:AppIdentity
    private(set) var binding:ScreenBinding
    private(set) var onset:GuideOnset
    /// Set only while the loop is performing one front-changing step, and
    /// cleared as soon as the executor returns.
    private(set) var transit:LoopTransit.Target?
    /// The target of the last front-changing step the executor verified. Read once by the rebind.
    private var verified:LoopTransit.Target?

    init(origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) {
        self.origin = origin
        self.binding = binding
        self.onset = onset
    }

    func begin(_ target:LoopTransit.Target?) { transit = target; verified = nil }
    func end(verified ok:Bool) { verified = ok ? transit : nil; transit = nil }
    func takeVerified() -> LoopTransit.Target? { defer { verified = nil }; return verified }

    fileprivate func replace(origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) {
        self.origin = origin
        self.binding = binding
        self.onset = onset
        transit = nil
        verified = nil
    }
}

@MainActor enum AgentContinuity {
    static let flag = "proxa.agent.loop.continue"
    static var enabled:Bool { UserDefaults.standard.bool(forKey:flag) }

    /// The front app and its front window (0 when it has none on screen), or nil when the app is unknown.
    static func front() -> LoopTransit.Front? {
        guard let app = MacWorkspace().active else { return nil }
        return LoopTransit.Front(app:app,window:LearningScreen.frontWindowSnapshot(app.pid)?.id ?? 0)
    }

    /// `valid` is the caller's original check and must already include Stop,
    /// `agentLoopAllowed`, the plan loop flag and task cancellation.
    static func guards(origin:AppIdentity,front:LoopTransit.Front?,valid:@MainActor () -> Bool) -> LoopTransit.Guards {
        LoopTransit.Guards(enabled:enabled,valid:valid(),cancelled:Task.isCancelled,
                           secureInput:IsSecureEventInputEnabled(),
                           protected:DirectControl.isProtected(origin.bundle) || front.map { DirectControl.isProtected($0.app.bundle) } ?? true,
                           ownProcess:front?.app.pid == getpid())
    }

    /// The narrow allowance: true only while a front-changing step is in
    /// flight and the front is exactly the app or window that step targeted.
    static func transitAllows(_ context:AgentLoopContext,valid:@MainActor () -> Bool) -> Bool {
        guard let target = context.transit else { return false }
        let front = front()
        return LoopTransit.allows(target,origin:context.origin,front:front,
                                  guards:guards(origin:context.origin,front:front,valid:valid)) &&
            ScreenBinding.currentDisplays() == context.binding.displays
    }

    /// Worked out before the step runs, from the same sources the executor uses.
    static func target(_ step:AgentStep,context:AgentLoopContext) async -> LoopTransit.Target? {
        let origin = context.origin, binding = context.binding
        switch step.op {
        case .open,.switchTo:
            guard let text = step.text else { return nil }
            let resolved = await Task.detached(priority:.userInitiated) { LaunchTarget.resolve(text)?.bundle }.value
            return LoopTransit.target(step.op,origin:origin,window:binding.window.id,bundle:resolved)
        case .nextWindow,.chooseWindow:
            let chosen = AgentWindowChoice.expected(step,origin:origin,binding:binding)
            return LoopTransit.target(step.op,origin:origin,window:binding.window.id,chosen:chosen?.id)
        case .desktop:
            return LoopTransit.target(step.op,origin:origin,window:binding.window.id)
        default: return nil
        }
    }

    /// Re-capture origin, binding and onset for the new front. Every check is
    /// made again here; anything uncertain leaves the context unchanged and
    /// returns false, which ends the loop as it always did.
    static func rebind(_ context:AgentLoopContext,valid:@MainActor () -> Bool) async -> Bool {
        guard enabled, let target = context.takeVerified() else { return false }
        let old = context.origin
        let first = front()
        let firstGuards = guards(origin:old,front:first,valid:valid)
        do { try await Task.sleep(for:.milliseconds(150)) } catch { return false }
        let second = front()
        guard LoopTransit.rebind(target,origin:old,first:first,firstGuards:firstGuards,
                                 second:second,secondGuards:guards(origin:old,front:second,valid:valid)),
              let next = second, AXIsProcessTrusted(), LearningScreen.allowed(next.app),
              let window = ScreenBinding.frontWindow(next.app.pid), window.id == next.window,
              ScreenBinding.currentDisplays() == context.binding.displays,
              let binding = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),
                                          pointer:context.binding.pointer,visible:false),
              let onset = GuideOnset.capture(next.app,deadline:.now.advanced(by:.milliseconds(40))),
              onset.pid == next.app.pid else { return false }
        // Sample once more after the captures: still the target, still every guard.
        let last = front()
        guard last == next, LoopTransit.allows(target,origin:old,front:last,guards:guards(origin:old,front:last,valid:valid)),
              binding.isCurrent(for:next.app.pid), onset.current(next.app), MacWorkspace().active == next.app,
              !Task.isCancelled, valid() else { return false }
        context.replace(origin:next.app,binding:binding,onset:onset)
        return true
    }
}
