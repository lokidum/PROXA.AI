import AppKit
import Carbon

/// Immutable handles are handed to a bounded read-only worker after dispatch.
struct DriveObservation: @unchecked Sendable {
    let origin:AppIdentity
    let id:CGWindowID
    let point:CGPoint
    let anchor:BrowserManual.Anchor<AXUIElement>
    let evidence:ActionEvidence

    @MainActor static func capture(origin:AppIdentity,id:CGWindowID?,window:AXUIElement,
                                   hit:AXUIElement,point:CGPoint,down:Bool?,sidebarShowing:Bool? = nil) -> Self? {
        guard let id, !IsSecureEventInputEnabled() else { return nil }
        // Optional evidence must not stall the action if the app is slow.
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(16)),timeout:0.003)
        defer {
            AXUIElementSetMessagingTimeout(hit,0.025)
            AXUIElementSetMessagingTimeout(window,0.025)
        }
        guard let (anchor,sample) = try? BrowserManual.observation(tree,window:window,hit:hit,point:point,
                                                                   scrolling:down != nil),
              down != nil || sidebarShowing.map({ sample == .sidebar(showing:$0) }) == true,
              let evidence = ActionEvidence(baseline:sample,down:down) else { return nil }
        return Self(origin:origin,id:id,point:point,anchor:anchor,evidence:evidence)
    }

    @MainActor func visible() -> Bool {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return false }
        return LearningScreen.guideFrame(origin:origin,id:id,bounds:anchor.bounds,
            rect:CGRect(x:point.x-0.5,y:point.y-0.5,width:1,height:1)) != nil
    }

    func read() async -> ActionEvidence.Sample? {
        let worker = Task.detached(priority:.utility) { () throws -> ActionEvidence.Sample? in
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(80)),timeout:0.008)
            let app = AXUIElementCreateApplication(origin.pid)
            try tree.prepare(app)
            var hit:AXUIElement?
            guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success,
                  let hit else { return nil }
            return try BrowserManual.observation(tree,window:anchor.window,hit:hit,point:point,
                                                 scrolling:anchor.bar != nil,expected:anchor)?.1
        }
        return await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
    }
}

@MainActor extension App {
    func cancelObservation() {
        bubble.clearObservedChange()
        observationID = nil
        observationTask?.cancel()
        observationTask = nil
    }

    func observeAction(_ observation:DriveObservation?) {
        cancelObservation()
        guard let observation, model.continuous else { return }
        let receipt = UUID(), mode = model.mode
        observationID = receipt
        let expiry = ContinuousClock.now.advanced(by:.milliseconds(900))
        observationTask = Task { @MainActor [weak self] in
            var evidence = observation.evidence
            defer {
                if self?.observationID == receipt {
                    self?.observationID = nil
                    self?.observationTask = nil
                }
            }
            for _ in 0..<6 {
                do { try await Task.sleep(for:.milliseconds(85)) } catch { return }
                guard let self else { return }
                @MainActor func current() -> Bool {
                    !Task.isCancelled && self.observationID == receipt && ContinuousClock.now < expiry &&
                    self.model.continuous && self.model.mode == mode && !self.bubble.partial &&
                    self.bubble.retryCue == nil && !self.island.paused && !self.island.exclusive &&
                    self.island.request == nil && [.idle,.completed,.listening].contains(self.island.phase) &&
                    self.appWorkspace.active == observation.origin && observation.visible()
                }
                guard current(), let sample = await observation.read(), current() else { return }
                if let message = evidence.observe(sample) {
                    self.bubble.showObservedChange(message)
                    return
                }
                if evidence.finished { return }
            }
        }
    }

    func checkObservationCancellation() {
        bubble.showObservedChange("Scrolled up")
        cancelObservation()
        precondition(!bubble.verified && bubble.retryCue == nil)
        bubble.showObservedChange("Sidebar shown")
        bubble.showRetryCue("Please repeat")
        bubble.confirm(.failed)
        cancelObservation()
        precondition(bubble.recent == .failed && bubble.retryCue == "Please repeat")
        let first = UUID()
        observationID = first
        let pending = Task<Void,Never> { try? await Task.sleep(for:.seconds(1)) }
        observationTask = pending
        stop()
        precondition(pending.isCancelled && observationID == nil && observationTask == nil)
        precondition(!model.continuous && bubble.retryCue == nil)
    }
}
