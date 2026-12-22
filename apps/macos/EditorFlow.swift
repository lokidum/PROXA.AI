import Cocoa
import Carbon

/// Speech rearming changes App.ticket. An editor press survives that change
/// only until another utterance, interruption or focus change.
@MainActor final class EditorSession {
    private var receipt: BrowserManual.CanvaUndo?
    private var expiry: Task<Void,Never>?

    func remember(_ edit: BrowserManual.CanvaUndo) {
        forgetEdit()
        receipt = edit
        let deadline = edit.expiry
        expiry = Task { [weak self] in
            do { try await Task.sleep(until:deadline,clock:.continuous) } catch { return }
            guard self?.receipt?.expiry == deadline else { return }
            self?.forgetEdit()
        }
    }

    func forgetEdit() {
        receipt = nil
        expiry?.cancel()
        expiry = nil
    }

    func takeEdit() -> BrowserManual.CanvaUndo? {
        defer { forgetEdit() }
        guard let receipt, ContinuousClock.now < receipt.expiry else { return nil }
        return receipt
    }

    var captureID: UUID?
    var lookup: Task<Void,Never>?
    var binding: BrowserManual.CanvaPageBinding?
    var resultSource:ResultSource?
    var origin: AppIdentity?
    var token: UUID?
    var press: Task<Void,Never>?

    func permits(_ id: UUID, origin: AppIdentity, active: AppIdentity?, window: CGWindowID,
                 current: CGWindowID?, deadline: TimeInterval) -> Bool {
        token == id && active == origin && current == window &&
            !Task.isCancelled && ProcessInfo.processInfo.systemUptime < deadline
    }

    func clearCapture() {
        captureID = nil
        lookup?.cancel()
        lookup = nil
        resultSource = nil
        binding = nil
        origin = nil
    }

    /// True while a Canva lookup, capture or press is under way. Read by plain Escape (apps/macos/EscapeState.swift).
    var busy:Bool { lookup != nil || press != nil || token != nil || captureID != nil }

    func cancel(keepingEdit:Bool = false) {
        if !keepingEdit { forgetEdit() }
        clearCapture()
        token = nil
        press?.cancel()
        press = nil
    }
}

@MainActor extension App {
    private var canResumeAfterPlayback: Bool {
        model.continuous && !model.practice && !model.guided &&
        !model.recovered && !model.checking && !model.meetingLive && model.input.isEmpty &&
        !island.paused && !island.reading && island.request == nil && island.numbersID == nil &&
        island.imageImport == nil && !pointerDriver.active && !island.exclusive && island.undo == nil &&
        [.listening,.thinking,.held,.idle,.completed].contains(island.phase)
    }

    private var editorEnabled: Bool {
        canResumeAfterPlayback && model.mode == .selfDrive && island.page == .compact
    }

    /// The same gate the older editor path uses (no approval card showing, not paused, nothing else in flight),
    /// for a recipe that starts from an editor phrase.
    var recipeMayStart: Bool { editorEnabled }

    func bindEditorOrigin(onset:BrowserManual.ChromeOnset?) {
        guard editorEnabled, speechWindowID != nil, let app = appWorkspace.active,
              app.pid == voiceTarget else { return }
        if EditorTransport.editor(bundle:app.bundle) != nil {
            editorSession.origin = app
            return
        }
        guard app.bundle == "com.google.Chrome", app.path == "/Applications/Google Chrome.app",
              let window = speechWindowID, let screen = speechScreen, speechOrigin == app,
              let onset else { return }
        let id = UUID()
        editorSession.captureID = id
        let deadline = ProcessInfo.processInfo.systemUptime + 0.65
        editorSession.lookup = Task { [weak self] in
            guard let binding = await BrowserManual.bindChrome(pid:app.pid,onset:onset), let self, editorEnabled,
                  !Task.isCancelled, editorSession.captureID == id, appWorkspace.active == app,
                  screen.window.id == window, screen.isCurrent(for:app.pid),
                  ProcessInfo.processInfo.systemUptime < deadline else { return }
            switch binding {
            case .editor(let page):
                editorSession.origin = app
                editorSession.binding = page
            case .results(let page):
                editorSession.resultSource = ResultSource(chrome:app,screen:screen,binding:page)
            }
        }
    }

    private enum CanvaOperation {
        case control(CanvaControl,String?)
        case revision(CanvaRevision)
        case export(CanvaExport)
    }

    func runCanvaControl(_ action: CanvaControl, text: String? = nil) {
        runCanva(.control(action,text))
    }

    func runCanvaExport(_ format: CanvaExport) { runCanva(.export(format)) }

    func runCanvaRevision(_ request: CanvaRevision) {
        runCanva(.revision(request))
    }

    private func runCanva(_ operation:CanvaOperation) {
        let undo = editorSession.takeEdit()
        let origin = editorSession.origin
        let binding = editorSession.binding
        let screen = speechScreen
        let window = speechWindowID
        editorSession.cancel()
        guard canResumeAfterPlayback else { endDrive(); return }
        let enabled = editorEnabled
        draftCapture = nil
        driveRecovery = DriveRecovery()
        clearResults()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        pointLesson.cancel()
        model.editorPrompt = ""
        bubble.clearRetryCue()
        waitForDrive()
        var timeout = 3.0
        if case .export(let format) = operation {
            guard format != .invalid else {
                bubble.showRetryCue("Say “Proxa download Canva as PNG”")
                return
            }
            timeout = 12
        }
        if case .revision(.invalid) = operation {
            bubble.showRetryCue("Say “Proxa, change Canva text from Red to Blue”")
            return
        }
        if case .revision(.undo) = operation, undo == nil {
            bubble.showRetryCue(BrowserManual.CanvaOutcome.expired.rawValue)
            return
        }
        guard enabled, let origin, let window, let binding, let screen, screen.window.id == window, origin.pid == voiceTarget,
              origin.bundle == "com.google.Chrome", appWorkspace.active == origin else {
            bubble.showRetryCue("Focus Canva in Chrome and try again")
            return
        }
        let id = UUID()
        editorSession.token = id
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let authorised: @MainActor (CGPoint,CGRect) -> Bool = { [weak self] point,frame in
            guard let self, editorEnabled, screen.isCurrent(for:origin.pid), AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  NSEvent.pressedMouseButtons == 0,
                  NSEvent.modifierFlags.intersection([.command,.option,.shift,.control]).isEmpty,
                  EditorControls.windowFrame(pid:origin.pid,id:window,point:point) == frame else { return false }
            return editorSession.permits(id,origin:origin,active:appWorkspace.active,window:window,
                                         current:LearningScreen.frontWindowID(origin.pid),deadline:deadline)
        }
        editorSession.press = Task { [weak self] in
            let outcome: BrowserManual.CanvaOutcome
            var receipt: BrowserManual.CanvaUndo?
            switch operation {
            case .control(let action,let literal):
                outcome = await BrowserManual.pressCanva(action,binding:binding,pid:origin.pid,text:literal,authorised:authorised)
            case .export(let format):
                outcome = await BrowserManual.exportCanva(format,binding:binding,pid:origin.pid,authorised:authorised)
            case .revision(let request):
                (outcome,receipt) = await BrowserManual.reviseCanva(request,undo:undo,binding:binding,pid:origin.pid,authorised:authorised)
            }
            guard let self, editorSession.token == id, !Task.isCancelled else { return }
            editorSession.cancel()
            if editorEnabled {
                if let receipt { editorSession.remember(receipt) }
                bubble.showRetryCue(outcome.rawValue)
            }
        }
    }

    func runEditorTransport(_ action:EditorTransport) {
        let origin = editorSession.origin
        editorSession.cancel()
        guard canResumeAfterPlayback else {
            // Never cover an approval, resume a paused operation or reopen capture.
            if model.continuous { endDrive() }
            return
        }
        let enabled = editorEnabled
        draftCapture = nil
        driveRecovery = DriveRecovery()
        clearResults()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        pointLesson.cancel()
        model.editorPrompt = ""
        bubble.clearRetryCue()
        let window = speechWindowID
        waitForDrive()
        guard enabled else {
            bubble.showRetryCue("Use Self-drive for playback")
            return
        }
        if action.isTimelineNavigation, origin.map({ EditorApp.premiere.matches(bundle:$0.bundle) }) != true {
            bubble.showRetryCue("Focus Premiere Pro first")
            return
        }
        guard let origin, let window, origin.pid == voiceTarget, appWorkspace.active == origin,
              LearningScreen.frontWindowID(origin.pid) == window else {
            bubble.showRetryCue("Focus the editor and try again")
            return
        }
        let token = UUID()
        editorSession.token = token
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        let authorised: @MainActor () -> Bool = { [weak self] in
            guard let self, !Task.isCancelled, self.editorSession.token == token, self.editorEnabled else { return false }
            return self.editorSession.permits(token, origin:origin, active:self.appWorkspace.active, window:window,
                                              current:LearningScreen.frontWindowID(origin.pid), deadline:deadline)
        }
        editorSession.press = Task { [weak self] in
            defer {
                if self?.editorSession.token == token { self?.editorSession.cancel() }
            }
            guard authorised() else { return }
            let pressed = await EditorControls.press(action:action,origin:origin,windowID:window,authorised:authorised)
            guard let self, editorSession.token == token, !Task.isCancelled, editorEnabled else { return }
            if !pressed {
                bubble.showRetryCue(action.isTimelineNavigation ? "Check the Program Monitor" : "Check playback before repeating")
            }
        }
    }

    func checkEditorSession() {
        stop()
        let saved = appWorkspace
        appWorkspace = SampleWorkspace()
        defer { stop(); appWorkspace = saved }
        model.continuous = true
        present(.listening)
        island.results = Self.sampleResults()
        resultSession.token = UUID()
        routeVoiceFinal("Proxa undo Canva edit")
        precondition(editorSession.press == nil && bubble.retryCue == BrowserManual.CanvaOutcome.expired.rawValue)
        for phrase in ["Proxa download Canva as PNG","Proxa download Canva as PDF standard","Proxa change Canva text from coastal walks to ocean views","Proxa add a heading saying Coastal walks", "Proxa add a text box saying Open on Sunday", "Proxa customise this template", "Proxa show Canva text", "Proxa add a heading", "Proxa add a text box"] {
            routeVoiceFinal(phrase)
            precondition(model.continuous && driveTask != nil && editorSession.token == nil &&
                         editorSession.press == nil && bubble.retryCue == "Focus Canva in Chrome and try again")
        }
        island.results = Self.sampleResults()
        resultSession.token = UUID()
        routeVoiceFinal("Proxa next frame")
        precondition(model.continuous && driveTask != nil && island.results == nil && resultSession.token == nil)
        precondition(editorSession.press == nil && bubble.retryCue == "Focus the editor and try again")
        for phrase in ["Proxa next cut","Proxa previous cut","Proxa go to the in point","Proxa go to the out point"] {
            editorSession.origin = AppIdentity(pid:123,path:"/test",bundle:"com.apple.FinalCut",launched:Date())
            routeVoiceFinal(phrase)
            precondition(model.continuous && driveTask != nil && editorSession.token == nil &&
                         editorSession.press == nil && bubble.retryCue == "Focus Premiere Pro first")
        }
        model.mode = .assisted
        routeVoiceFinal("Proxa toggle playback")
        precondition(model.continuous && driveTask != nil && bubble.retryCue == "Use Self-drive for playback")
        model.mode = .selfDrive
        present(.listening,page:.inspector)
        routeVoiceFinal("Proxa next frame")
        precondition(model.continuous && driveTask != nil && editorSession.token == nil)
        let session = editorSession
        // Inert identities only. The smoke test never sends an AX action.
        let handle = AXUIElementCreateApplication(getpid())
        let field = BrowserManual.EditingTarget(node:handle,frame:.zero,selection:NSRange(location:0,length:0))
        func binding(_ path:String) -> BrowserManual.CanvaPageBinding {
            .init(window:handle,area:handle,address:path,viewport:.zero,editing:field)
        }
        let receipt = BrowserManual.CanvaUndo(binding:binding("A"),page:handle,before:"Red",after:"Blue",expiry:.now.advanced(by:.seconds(30)))
        precondition(receipt.matches(binding("A")) && !receipt.matches(binding("B")))
        session.remember(receipt)
        session.cancel(keepingEdit:true)
        session.clearCapture()
        precondition(session.takeEdit()?.before == "Red" && session.takeEdit() == nil)
        session.remember(.init(binding:binding("A"),page:handle,before:"A",after:"B",expiry:.now))
        precondition(session.takeEdit() == nil)
        session.remember(receipt)
        session.cancel()
        precondition(session.takeEdit() == nil)
        session.remember(receipt)
        session.origin = AppIdentity(pid:123,path:"/test",bundle:"com.apple.FinalCut",launched:Date())
        let id = UUID()
        session.token = id
        let origin = session.origin!
        func canPress(_ window:CGWindowID = 33, _ deadline:TimeInterval = .infinity) -> Bool {
            session.permits(id,origin:origin,active:origin,window:33,current:window,deadline:deadline)
        }
        precondition(canPress() && !canPress(32) && !canPress(33,0))
        precondition(!session.permits(id,origin:origin,active:nil,window:33,current:33,deadline:.infinity))
        let pending = Task { @MainActor in precondition(Task.isCancelled) }
        session.press = pending
        let lookup = Task { @MainActor in precondition(Task.isCancelled) }
        session.lookup = lookup
        session.captureID = UUID()
        session.clearCapture()
        precondition(lookup.isCancelled && session.captureID == nil && session.lookup == nil &&
                     !pending.isCancelled && session.token == id)
        routeVoiceFinal("Proxa stop")
        precondition(!canPress() && !model.continuous && driveTask == nil && session.takeEdit() == nil)
        precondition(session.token == nil && session.origin == nil && session.press == nil && pending.isCancelled)
    }
}
