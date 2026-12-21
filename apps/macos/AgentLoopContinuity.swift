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
    /// `arrived` is the process the executor verified for open or switchTo.
    func end(verified ok:Bool,arrived:AppIdentity?) {
        verified = ok ? LoopTransit.pin(transit,arrived:arrived,origin:origin) : nil
        transit = nil
    }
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
    /// `original` is the loop's own live check.
    static func authorised(_ context:AgentLoopContext,original:Bool,valid:@MainActor () -> Bool) -> Bool {
        if original { return true }
        let front = front()
        return LoopTransit.authorise(original:false,target:context.transit,origin:context.origin,front:front,
                                     guards:guards(origin:context.origin,front:front,valid:valid),
                                     displaysUnchanged:ScreenBinding.currentDisplays() == context.binding.displays)
    }

    /// Worked out before the step runs, from the same sources the executor uses.
    /// A desktop step has no target, so the loop ends after it as it always did.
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
        default: return nil
        }
    }

    /// Re-capture origin, binding and onset for the new front. The facts are
    /// read here and the decision is `LoopTransit.rebind`; anything uncertain
    /// leaves the context unchanged and returns false, which ends the loop.
    static func rebind(_ context:AgentLoopContext,valid:@MainActor () -> Bool) async -> Bool {
        guard enabled, let target = context.takeVerified() else { return false }
        let old = context.origin
        func sample() -> LoopTransit.Sample {
            let front = front()
            return LoopTransit.Sample(front:front,guards:guards(origin:old,front:front,valid:valid))
        }
        let first = sample()
        do { try await Task.sleep(for:.milliseconds(150)) } catch { return false }
        let second = sample()
        guard let next = second.front, AXIsProcessTrusted(), LearningScreen.allowed(next.app) else { return false }
        let window = ScreenBinding.frontWindow(next.app.pid)
        let binding = window.flatMap {
            ScreenBinding(window:$0,displays:ScreenBinding.currentDisplays(),pointer:context.binding.pointer,visible:false)
        }
        let onset = GuideOnset.capture(next.app,deadline:.now.advanced(by:.milliseconds(40)))
        var focusFrame:CGRect?
        if let onset {
            let tree = BrowserManual.LiveTree(pid:onset.pid,deadline:.now.advanced(by:.milliseconds(40)),timeout:0.006)
            focusFrame = (try? tree.frame(onset.focus.window)) ?? nil
        }
        let capture = LoopTransit.Capture(window:binding?.window.id,bounds:binding?.window.bounds,
                                          focusPID:onset?.pid,focusFrame:focusFrame,
                                          displaysUnchanged:ScreenBinding.currentDisplays() == context.binding.displays,
                                          bindingCurrent:binding?.isCurrent(for:next.app.pid) ?? false,
                                          onsetCurrent:onset?.current(next.app) ?? false)
        let third = sample()
        guard LoopTransit.rebind(target,origin:old,samples:[first,second,third],capture:capture),
              let binding, let onset, !Task.isCancelled, valid() else { return false }
        context.replace(origin:next.app,binding:binding,onset:onset)
        return true
    }
}
