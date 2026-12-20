import AppKit

/// One handoff, one callback and at most one visible outcome. No retry can
/// dispatch another URL. The workspace completion retains only a receipt ID.
@MainActor final class CanvaArrival {
    struct Receipt {
        let id = UUID()
        let source: ResultSource
        let page: CanvaPage
        let deadline: TimeInterval
        let drive: Bool
    }

    private(set) var pending: Receipt?
    private(set) var accepted = false
    var expiry: Task<Void,Never>?
    var observation: Task<Void,Never>?

    func begin(_ receipt:Receipt) {
        cancel()
        pending = receipt
    }

    func accept(_ id:UUID) -> Receipt? {
        guard let pending, pending.id == id, !accepted else { return nil }
        accepted = true
        return pending
    }

    func cancel() {
        pending = nil
        accepted = false
        expiry?.cancel()
        observation?.cancel()
        expiry = nil
        observation = nil
    }
}

@MainActor extension App {
    func sendCanvaHit(_ hit:CanvaSearchHit, target:LaunchTarget, deadline:TimeInterval, resume:Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        let receipt = CanvaArrival.Receipt(source:hit.source,page:hit.page,
            deadline:min(deadline,now + 6),drive:model.continuous)
        let id = receipt.id
        // Retire the approval timer before dispatch. Only this receipt can expire now.
        island.launchPlan = nil
        canvaArrival.begin(receipt)
        let delay = max(0,receipt.deadline - now)
        canvaArrival.expiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(delay)) } catch { return }
            self?.finishArrival(id,verified:false)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([BrowserCommand.canva(hit.page).destination],withApplicationAt:target.url,
                                configuration:configuration) { [weak self] app,error in
            DispatchQueue.main.async {
                guard let self, let receipt = self.canvaArrival.accept(id) else { return }
                guard error == nil, let app, !app.isTerminated,
                      MacWorkspace.identity(app) == receipt.source.chrome else {
                    self.finishArrival(id,verified:false)
                    return
                }
                self.canvaArrival.observation = Task { [weak self] in
                    guard let self else { return }
                    let verified = await self.checkArrival(receipt)
                    guard !Task.isCancelled else { return }
                    self.finishArrival(id,verified:verified)
                }
            }
        }
        if resume {
            finish("Canva sent to Chrome")
        }
    }

    private func arrivalCurrent(_ receipt:CanvaArrival.Receipt) -> Bool {
        canvaArrival.pending?.id == receipt.id && receipt.drive == model.continuous &&
        !model.practice && !model.guided && !model.checking && !model.meetingLive &&
        !island.paused && !island.exclusive && island.request == nil &&
        appWorkspace.active == receipt.source.chrome &&
        ProcessInfo.processInfo.systemUptime < receipt.deadline &&
        receipt.source.screen.isCurrent(for:receipt.source.chrome.pid)
    }

    private func checkArrival(_ receipt:CanvaArrival.Receipt) async -> Bool {
        let pid = receipt.source.chrome.pid
        let source = receipt.source.binding
        var candidate: BrowserManual.ChromeOnset?
        var sample: BrowserManual.ArrivalSample?
        for attempt in 0..<24 {
            if attempt > 0 {
                do { try await Task.sleep(for:.milliseconds(200)) } catch { return false }
            }
            guard !Task.isCancelled, arrivalCurrent(receipt), AXIsProcessTrusted() else { return false }
            guard let onset = BrowserManual.chromeOnset(pid:pid) else {
                if candidate != nil { return false }
                continue
            }
            guard onset.window == source.focus.window else { return false }
            if let candidate {
                guard candidate.area == onset.area, candidate.focus == onset.focus else { return false }
            } else {
                if onset.area == source.focus.area { continue }
                candidate = onset
            }
            let result = await BrowserManual.canvaArrival(pid:pid,from:source,page:receipt.page)
            guard !Task.isCancelled, arrivalCurrent(receipt) else { return false }
            guard let result else {
                if sample != nil { return false }
                continue
            }
            guard result.binding.focus.area == onset.area, result.binding.focus.focus == onset.focus,
                  BrowserManual.resultStillCurrent(pid:pid,binding:result.binding) else { return false }
            if let sample { return sample == result }
            sample = result
        }
        return false
    }

    func interruptArrival() {
        guard let receipt = canvaArrival.pending else { return }
        if receipt.drive { canvaArrival.cancel() }
        else { finishArrival(receipt.id,verified:false) }
    }

    private func finishArrival(_ id:UUID, verified:Bool) {
        guard let receipt = canvaArrival.pending, receipt.id == id else { return }
        let visible = verified && arrivalCurrent(receipt)
        canvaArrival.cancel()
        guard receipt.drive == model.continuous, !island.exclusive, !island.paused,
              island.request == nil, !model.meetingLive, !model.practice, !model.guided else { return }
        let message = visible ? receipt.page.rawValue + " visible" : "Couldn’t verify Canva. Check Chrome."
        if visible { note(.opened) }
        if receipt.drive {
            // Do not finish or rearm the new listening session from an old callback.
            if visible { bubble.showObservedChange(message) }
            else { bubble.showRetryCue(message) }
        } else {
            island.launchPlan = nil
            report(message)
            finish(message,outcome:visible ? .verified : .notice)
        }
    }
}
