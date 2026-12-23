import AppKit
import Carbon

@MainActor extension App {
    func cancelPair(_ message:String? = nil) {
        pairReceipt = nil
        guard pairRun != nil else { return }
        pairRun = nil
        pairTask?.cancel()
        pairTask = nil
        if let message, model.continuous { bubble.showRetryCue(message) }
    }

    var pairAllowed:Bool {
        model.continuous && model.mode == .selfDrive && !model.practice && !model.guided &&
        !model.recovered && !model.checking && !model.meetingLive && model.input.isEmpty &&
        !island.paused && !island.reading && island.request == nil && island.numbersID == nil &&
        island.imageImport == nil && !pointerDriver.active && !island.exclusive && island.undo == nil &&
        island.page == .compact && !IsSecureEventInputEnabled()
    }

    func runPair(_ request:DrivePair) {
        cancelPair()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        pointLesson.cancel()
        model.editorPrompt = ""
        guard pairAllowed, !voice.active else { waitForDrive(); return }
        guard case .request(let name,let browser) = request else {
            waitForDrive()
            bubble.showRetryCue("Try “Proxa open Notes then browse news”")
            return
        }
        beginPair(name,.browser(browser))
    }

    func beginPair(_ name:String,_ destination:DrivePairRun.Destination,transfer:SearchOffer? = nil) {
        #if DEBUG
        guard driveSequence == nil else { waitForDrive(); return }
        #endif
        guard let origin = appWorkspace.active, origin == speechOrigin, origin.pid == voiceTarget else {
            waitForDrive()
            bubble.showRetryCue("App changed. Please repeat")
            return
        }
        let run = DrivePairRun(origin:origin,name:name,destination:destination,
                               deadline:ProcessInfo.processInfo.systemUptime+12)
        let onsetScreen = speechScreen
        pairRun = run
        // Rearm before either workspace request. The listener has its own ticket.
        waitForDrive()
        bubble.showRetryCue("1 of 2 · Checking " + name,told:.progress)
        pairTask = Task { [weak self] in
            guard !Task.isCancelled, let self, self.pairRun?.id == run.id else { return }
            await self.performPair(run,transfer:transfer,onsetScreen:onsetScreen)
            if self.pairRun?.id == run.id {
                self.cancelPair("Sequence ended. Check the apps")
            }
        }
    }

    private func pairReady(_ run:DrivePairRun) -> Bool {
        !Task.isCancelled && pairRun?.id == run.id && pairAllowed &&
        ProcessInfo.processInfo.systemUptime < run.deadline
    }

    private func searchWindow(_ run:DrivePairRun,identity:AppIdentity) async -> ScreenBinding.Window? {
        var gate = SearchWindowGate(now:ProcessInfo.processInfo.systemUptime,limit:run.deadline)
        while pairReady(run) {
            guard voice.recording, voice.inputRunning, AXIsProcessTrusted(),
                  appWorkspace.active == identity, NSEvent.pressedMouseButtons == 0,
                  NSEvent.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return nil }
            let sample = LearningScreen.frontWindowSnapshot(identity.pid)
            switch gate.observe(sample,permitted:pairReady(run),now:ProcessInfo.processInfo.systemUptime) {
            case .reject: return nil
            case .ready(let window): return window
            case .wait:
                do { try await Task.sleep(for:.milliseconds(80)) } catch { return nil }
            }
        }
        return nil
    }

    private func performPair(_ run:DrivePairRun,transfer:SearchOffer?,onsetScreen:ScreenBinding?) async {
        let targets = await Task.detached(priority:.userInitiated) {
            let first = LaunchTarget.resolve(run.name)
            if case .browser = run.destination { return (first,LaunchTarget.resolve("Chrome")) }
            return (first,nil)
        }.value
        guard pairReady(run), let app = targets.0,
              app.url.path == AppIdentity.systemPath(run.name), app.name == run.name else { return }
        if case .browser = run.destination, targets.1?.isChrome != true { return }
        if let transfer {
            guard run.origin == transfer.origin, case .local(let query,nil) = run.destination,
                  query.utf16.elementsEqual(transfer.query.utf16),
                  await NativeSearch.stillEmpty(transfer), pairReady(run) else {
                if pairRun?.id == run.id { cancelPair("Search changed. Please repeat the full search") }
                return
            }
        }
        if case .local = run.destination, !AXIsProcessTrusted() {
            cancelPair("Allow Accessibility for Proxa to search")
            return
        }
        guard voice.recording, voice.inputRunning,
              pairRun?.open(id:run.id,active:appWorkspace.active,now:ProcessInfo.processInfo.systemUptime) == true else { return }
        if case .local(_,let window?) = run.destination {
            guard let onsetScreen, onsetScreen.window.id == window, onsetScreen.isCurrent(for:run.origin.pid),
                  run.origin.name == run.name, appWorkspace.active == run.origin,
                  pairRun?.validate(id:run.id,callback:run.origin,active:run.origin,now:ProcessInfo.processInfo.systemUptime) == true else { return }
            await searchInApp(run,identity:run.origin,pinned:onsetScreen.window)
            return
        }
        let (events,callback) = AsyncStream<AppIdentity?>.makeStream(bufferingPolicy:.bufferingOldest(1))
        defer { callback.finish() }
        let limit = Task {
            do { try await Task.sleep(for:.seconds(max(0,run.deadline-ProcessInfo.processInfo.systemUptime))) }
            catch { return }
            callback.finish()
        }
        defer { limit.cancel() }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if let transfer {
            guard transfer.permitsTransfer() else {
                cancelPair("Search changed. Please repeat the full search")
                return
            }
            // Expected activation will move focus away from the source.
            transfer.watch.detach()
        }
        NSWorkspace.shared.openApplication(at:app.url,configuration:config) { result,error in
            DispatchQueue.main.async {
                guard error == nil, let result, app.matches(result) else { callback.finish(); return }
                callback.yield(MacWorkspace.identity(result))
                callback.finish()
            }
        }
        for await event in events {
            guard let identity = event, pairReady(run) else { return }
            // A callback may arrive just before the first activation.
            while appWorkspace.active != identity {
                guard appWorkspace.active == run.origin, pairReady(run) else { return }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
            guard pairRun?.validate(id:run.id,callback:identity,active:appWorkspace.active,
                                    now:ProcessInfo.processInfo.systemUptime) == true else { return }
            if case .local = run.destination {
                bubble.showRetryCue("2 of 2 · Waiting for " + run.name,told:.progress)
                guard let window = await searchWindow(run,identity:identity) else {
                    if pairRun?.id == run.id { cancelPair("Check the window and repeat your search") }
                    return
                }
                guard await Task.detached(priority:.userInitiated,operation:{ app.valid() }).value,
                      pairReady(run), appWorkspace.active == identity,
                      LearningScreen.frontWindowSnapshot(identity.pid) == window else { return }
                await searchInApp(run,identity:identity,pinned:window,transfer:transfer)
                return
            }
            guard let chrome = targets.1 else { return }
            bubble.showRetryCue("2 of 2 · Checking Chrome",told:.progress)
            let valid = await Task.detached(priority:.userInitiated) { chrome.valid() && app.valid() }.value
            guard valid, pairReady(run), voice.recording, voice.inputRunning,
                  case .browser(let browser) = pairRun?.consume(id:run.id,active:appWorkspace.active,
                                                now:ProcessInfo.processInfo.systemUptime) else { return }
            pairRun = nil
            pairTask = nil
            pairReceipt = run.id
            let receipt = run.id
            NSWorkspace.shared.open([browser.destination],withApplicationAt:chrome.url,
                                    configuration:config) { [weak self] result,error in
                DispatchQueue.main.async {
                    self?.finishPairReceipt(receipt,accepted:error == nil && result.map(chrome.matches) == true)
                }
            }
            bubble.showRetryCue("Request sent to Chrome",told:.progress)
            DispatchQueue.main.asyncAfter(deadline:.now()+8) { [weak self] in
                self?.finishPairReceipt(receipt,accepted:false)
            }
            return
        }
    }

    private func finishPairReceipt(_ id:UUID,accepted:Bool) {
        guard pairReceipt == id else { return }
        pairReceipt = nil
        if !accepted && pairAllowed { bubble.showRetryCue("Check Chrome. No retry sent") }
    }

    func checkDrivePairFlow() {
        let workspace = appWorkspace
        let savedPID = voiceTarget
        let fake = SampleWorkspace()
        appWorkspace = fake
        defer { stop(); appWorkspace = workspace; voiceTarget = savedPID }
        func stage() {
            stop()
            model.continuous = true
            model.mode = .selfDrive
            voiceTarget = fake.origin.pid
            speechOrigin = fake.origin
            routeVoiceFinal("Proxa open Notes then search Google for coastal walks")
            precondition(pairRun?.name == "Notes" && pairTask != nil && driveTask != nil)
        }
        // An activation invalidates the speech target even if the same PID is back.
        for stale in [nil, AppIdentity(pid:fake.origin.pid,path:fake.origin.path,bundle:fake.origin.bundle,
                                       launched:fake.origin.launched.addingTimeInterval(1))] {
            stop()
            model.continuous = true
            model.mode = .selfDrive
            voiceTarget = fake.origin.pid
            speechOrigin = stale
            routeVoiceFinal("Proxa open Preview then open Canva poster templates")
            precondition(pairRun == nil && pairTask == nil && bubble.retryCue == "App changed. Please repeat")
        }
        speechOrigin = fake.origin
        routeVoiceFinal("Proxa preview then open Canva post templates")
        precondition(pairRun == nil && pairTask == nil && model.continuous &&
                     driveTask != nil && bubble.retryCue == "Say the two commands separately")
        // All tasks are cancelled synchronously before yielding to the workspace.
        stage()
        let first = pairTask!
        routeVoiceFinal("Proxa stop")
        precondition(first.isCancelled && pairRun == nil && pairTask == nil && !model.continuous)
        stage()
        driveLaunchActivation(fake.candidates.first)
        precondition(pairRun == nil && pairTask == nil && model.continuous)
        stage()
        routeVoiceFinal("Proxa open Notes then open the link")
        precondition(pairRun == nil && pairTask == nil && model.continuous)
        stage()
        cancelPair("Sequence interrupted")
        precondition(bubble.retryCue == "Sequence interrupted" && pairRun == nil)
        for error:AXError in [.success, .cannotComplete, .noValue, .failure, .invalidUIElement,
                              .attributeUnsupported, .actionUnsupported, .apiDisabled] {
            precondition(NativeSearch.shouldVerify(error) == (error == .success || error == .cannotComplete))
        }
        let stub = AXUIElementCreateApplication(fake.origin.pid)
        let field = NativeSearch.Field(node:stub,window:stub,frame:.zero,windowFrame:.zero,kind:.field)
        let offer = SearchOffer(origin:fake.origin,window:44,field:field,query:"test",deadline:.now.advanced(by:.seconds(2)))
        precondition(offer.matches(fake.origin,window:44))
        precondition(!offer.matches(fake.origin,window:45) && !offer.matches(fake.candidates.first,window:44))
        precondition(!offer.matches(fake.origin,window:44,now:offer.deadline))
        let pending = SearchOffer(origin:fake.origin,window:44,field:field,query:"test",deadline:offer.deadline)
        let consumed = pending
        precondition(consumed.permitsTransfer())
        pending.watch.revoke()
        precondition(!consumed.permitsTransfer() && !consumed.matches(fake.origin,window:44))
        precondition(offer.permitsTransfer() && !offer.permitsTransfer(now:offer.deadline))
        searchOffer = offer
        routeVoiceFinal("Proxa try Finder")
        precondition(searchOffer == nil && pairRun == nil && bubble.retryCue == "Please repeat the full search")
        searchOffer = offer
        routeVoiceFinal("Proxa undo Canva edit")
        precondition(searchOffer == nil && pairRun == nil)
        searchOffer = offer
        stop()
        precondition(searchOffer == nil && offerTimeout == nil)
        model.continuous = true
        let current = UUID()
        pairReceipt = current
        finishPairReceipt(UUID(),accepted:false)
        precondition(pairReceipt == current)
        finishPairReceipt(current,accepted:false)
        precondition(pairReceipt == nil && bubble.retryCue == "Check Chrome. No retry sent")
        stop()
        precondition(fake.attempts == 0)
        checkRoutineFallback()
        print("App pair routing, Stop, activation, new command, late callback isolation and the routine fallback passed")
    }
}
