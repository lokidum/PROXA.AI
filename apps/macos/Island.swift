import SwiftUI
import AppKit

@Observable final class Island {
    enum Phase { case idle, listening, thinking, held, working, approval, completed }
    enum Page { case welcome, permission, video, preferences, meeting, writing, drive, compact, inspector, console, words, history, numbers }
    enum Action { case pointer(PointerDriver.Plan), launchPlan(LaunchPlan), switchApp(RunningApps,Int), search(SearchSnapshot,Int), transfer(DraftTransfer,pid_t), plan(PlanReviewState), image(ImageReviewState), window(WindowNumbers,WindowChoice), word(WordProposal), copy(String,Int), desktop(Command,pid_t), clearDraft(DraftClear.Plan), forgetRoutine(String) }
    struct Request: Identifiable {
        let id = UUID()
        let action: Action
        let title, detail, symbol, confirm: String
        var canKeepOriginal:Bool {
            if case .word(.append) = action { return true }
            return false
        }
        var isTransfer:Bool { if case .transfer = action { return true }; return false }
        var imageSession:UUID? {
            if case .image(let review) = action { return review.session }
            return nil
        }
        var isImage:Bool { imageSession != nil }
        // Specialist review surfaces opt in when their reading surfaces support both appearances.
        var adaptiveReview: Bool {
            switch action {
            case .plan, .search, .image, .transfer: false
            case .pointer, .launchPlan, .switchApp, .window, .word, .copy, .desktop, .clearDraft, .forgetRoutine: true
            }
        }
        var isLaunch:Bool { if case .launchPlan = action { return true }; return false }
        var isClearDraft:Bool { if case .clearDraft = action { return true }; return false }
        var isForgetRoutine:Bool { if case .forgetRoutine = action { return true }; return false }
        /// Cards that listen for the spoken "Proxa, confirm ..." while Drive is on.
        var spokenApproval:Bool { isLaunch || isClearDraft || isForgetRoutine }
        var isWord:Bool { if case .word = action { return true }; return false }
    }
    var results: DriveResults?
    var phase = Phase.idle
    var page = Page.compact
    /// Lost permissions waiting for a recovery page, first lost first. Shown on `.permission`.
    var recovery: PermissionRecoveryQueue?
    /// The non-blocking "Proxa can listen but cannot act in other apps yet" card, shown while Drive runs.
    var accessNotice = false
    /// The line for the Keyboard settings card ("Turn on Switch to Desktop 3 ..."). Nil when no card shows.
    var keyboardNotice: String?
    var expanded = false
    var planRun: PlanRun?
    var imageImport: ImageImport?
    var scan: SwitchScan?
    var numbersID: UUID?
    var launchPlan: LaunchPlan?
    var route: AppRoute?
    var routeStep = 0
    var routeStatus: String? {
        guard let route else { return nil }
        return "Step \(routeStep+1) of \(route.names.count)"
    }
    var apps: RunningApps?
    var destination: AppIdentity?
    var searchPID: pid_t?
    var windowNumbers: WindowNumbers?
    var numbersDeadline: TimeInterval = 0
    var deadline: TimeInterval = 0
    var request: Request?
    enum Outcome { case notice, verified, failed }
    var outcome = Outcome.notice
    var result = ""
    var undo: Command?
    var paused = false
    var reading = false
    var progress = 0.0
    var queued: (() -> Void)?
    var timer = UUID()
    var canPause: Bool { reading || queued != nil || planRun != nil }
    var exclusive: Bool { page == .video || page == .meeting || page == .writing }
    var hasCard: Bool { phase != .idle || page != .compact || accessNotice || keyboardNotice != nil }
    func showsKeyboardNotice(_ model: ConsoleState) -> Bool {
        keyboardNotice != nil && page == .compact && results == nil && model.wordings?.shown != true &&
            [.idle, .listening, .thinking, .held].contains(phase)
    }
    func showsAccessNotice(_ model: ConsoleState) -> Bool {
        accessNotice && page == .compact && results == nil && model.wordings?.shown != true &&
            [.idle, .listening, .thinking, .held].contains(phase)
    }
    func size(_ model: ConsoleState) -> CGSize {
        switch page {
        case .welcome: return .init(width:440,height:600)
        case .permission: return .init(width:400,height:460)
        case .preferences: return .init(width:400,height:530)
        case .numbers:
            if let apps { return .init(width:344,height:CGFloat(min(5,apps.choices.count)*54+160)) }
            if scan != nil { return .init(width:340,height:windowNumbers == nil && scan?.numbersID == nil ? 462 : 300) }
            return .init(width:310,height:windowNumbers == nil ? 414 : 254)
        case .words, .history: return .init(width:460,height:490)
        case .video: return .init(width:460,height:644)
        case .meeting:
            let size = UserDefaults.standard.integer(forKey: MeetingLayout.readingKey)
            let reviewing = model.meetingLive || !model.meetingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return .init(width: 460, height: MeetingLayout.height(compact: model.compactMeeting,
                                                                  readingSize: size, reviewing: reviewing))
        case .writing: return .init(width:460,height:530)
        case .drive: return .init(width:460,height:model.mode == .learn ? 626 : 530)
        case .console:
            if model.wordings != nil && model.drawer == .draft { return .init(width:420,height:392) }
            return .init(width: 460, height: ConsoleLayout.height(size: model.size, guided: model.guided,
                                                                 drawer: model.drawer != nil, shortcutWarning: !model.failed.isEmpty))
        case .inspector: return .init(width:256,height:278)
        case .compact:
            switch phase {
            case .approval:
                if request?.isLaunch == true { return .init(width:400,height:model.continuous ? 300 : 272) }
                if let route { return .init(width:380,height:CGFloat(192 + route.names.count * 48)) }
                if case .search = request?.action { return .init(width:440,height:390) }
                if case .plan = request?.action { return .init(width:460,height:520) }
                if case .image(let review) = request?.action, !review.confirming { return .init(width:480,height:580) }
                if request?.isImage == true || request?.isTransfer == true { return .init(width:440,height:410) }
                // Reserve reading space for multi-line proposals without stretching short decisions.
                let word = request?.isWord == true
                let long = (request?.detail.count ?? 0) > 100 || (request?.title.count ?? 0) > 36
                return .init(width:word ? 410 : 352,height:long ? 368 : word ? 288 : 268)
            case .working: return planRun == nil ? .init(width:264,height:118) : .init(width:300,height:170)
            case .completed:
                // A long line, such as a refusal that explains itself, gets a wider and taller card.
                if result.count > 44 && model.wordings == nil { return .init(width:340,height:undo == nil ? 96 : 104) }
                return .init(width:model.wordings != nil && !model.continuous ? 414 : undo == nil ? 280 : 310,height:72)
            default:
                if showsAccessNotice(model) || showsKeyboardNotice(model) { return .init(width:380,height:176) }
                if model.wordings?.shown == true { return .init(width:420,height:420) }
                if results != nil && model.continuous { return .init(width:410,height:366) }
                if !model.pointHint.isEmpty && model.continuous { return .init(width:380,height:206) }
                if model.mode == .learn && model.continuous { return .init(width:400,height:350) }
                if model.continuous && !model.editorPrompt.isEmpty { return .init(width:380,height:148) }
                if model.continuous && model.recording && !model.driveTopic.isEmpty &&
                    (!model.pointerVisible || UserDefaults.standard.object(forKey:"proxa.coach.enabled") as? Bool == false) {
                    return .init(width:355,height:148)
                }
                return .init(width:348,height:88)
            }
        }
    }
}

@MainActor extension App {
    func setupPanels() {
        for window in [rail,panel] {
            window.delegate = self
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.appearance = window === rail ? nil : NSAppearance(named:.aqua)
        }
        rail.setAccessibilityLabel("Proxa controls")
        panel.setAccessibilityLabel("Proxa activity")
        let dock = NSHostingView(rootView:WaveDock(owner:self))
        let card = NSHostingView(rootView:ActivityCard(owner:self))
        dock.sizingOptions = []
        card.sizingOptions = []
        rail.contentView = dock
        panel.contentView = card
    }

    static func railFrame(in area:CGRect, expanded:Bool) -> CGRect {
        let height:CGFloat = expanded ? 356 : 70
        // Rounding both edges outwards adds a point on odd-height displays.
        return CGRect(x:(area.maxX-84).rounded(),y:(area.midY-height/2).rounded(),width:70,height:height)
    }

    func position() {
        if !model.continuous && island.page != .drive && model.mode == .learn {
            tutor.clear()
        }
        defer { refreshCoach() }
        let area = (rail.isVisible ? rail.screen : NSScreen.main)?.visibleFrame ?? NSScreen.main?.visibleFrame ?? rail.frame
        var rect = Self.railFrame(in:area,expanded:island.expanded)
        if model.dockLeft { rect.origin.x = area.minX+14 }
        rect.origin.y = min(area.maxY-rect.height,max(area.minY,area.minY+area.height*model.dockHeight-rect.height/2)).rounded()
        if rail.frame != rect { rail.setFrame(rect,display:true) }
        // Keep the same hosting view and first responder when moving between pages.
        let liveLesson = island.page == .compact && model.continuous &&
            (model.mode == .learn || !model.pointHint.isEmpty || island.results != nil || model.wordings?.shown == true) &&
            [.listening, .thinking, .held].contains(island.phase)
        let adaptiveReview = island.page == .compact && island.phase == .approval &&
            island.request?.adaptiveReview == true
        let adaptive = [.welcome, .permission, .drive, .meeting, .writing, .preferences, .words, .history, .console].contains(island.page) || liveLesson || adaptiveReview
        let appearance = adaptive ? nil : NSAppearance(named: .aqua)
        if panel.appearance?.name != appearance?.name { panel.appearance = appearance }
        guard island.hasCard else { panel.orderOut(nil); return }
        let size = island.size(model)
        let preferredX = model.dockLeft ? rect.maxX+14 : rect.minX-14-size.width
        let frame = NSRect(x:max(area.minX,min(area.maxX-size.width,preferredX)),y:max(area.minY,min(area.maxY-size.height,(rect.midY-size.height/2).rounded())),width:size.width,height:min(area.height,size.height))
        if panel.frame != frame { panel.setFrame(frame,display:true) }
        if rail.isVisible && !panel.isVisible { panel.orderFrontRegardless() }
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        agentExecutor.contextChanged()
        invalidateBrowserScreen()
        tutor.withdrawHint()
        cancelObservation()
        speechOrigin = nil
        clearSearchOffer()
        cancelPair()
        editorSession.cancel()
        clearResults()
        pointer.hideLessonRing()
        pointLesson.cancel()
        // Plain app launches and passive listening can continue.
        if island.windowNumbers != nil || pointerDriver.active { stop() }
        if case .pointer = island.request?.action { stop() }
        pointer.hideGrid()
        if model.pointerVisible { showPointerAtLaunch() }
        position()
    }
    func present(_ phase:Island.Phase, page:Island.Page = .compact) {
        bubble.stopped = false
        if phase != .completed {
            island.outcome = .notice
            if !model.continuous || phase != .listening { bubble.clearConfirmation() }
        }
        island.phase = phase
        island.page = page
        syncPresence()
        // The microphone can be off briefly between utterances. Keep Stop
        // in the same place until the user actually ends Drive.
        island.expanded = model.continuous || phase != .idle || page != .compact
        #if DEBUG
        if driveSequence != nil { return }
        #endif
        position()
        if !rail.isVisible { rail.orderFrontRegardless() }
        if island.hasCard && !panel.isVisible { panel.orderFrontRegardless() }
    }
    func logo() {
        if voice.dictatingNote { stop(); return }
        guard island.imageImport == nil else { return }
        if island.numbersID != nil { stop(); return }
        if island.exclusive { return }
        if !island.expanded { island.expanded = true; position() }
        else if island.phase == .idle && !model.guided && !model.checking { present(.idle) }
        else if island.phase == .completed { resetIsland(); present(.idle) }
        else if island.phase != .approval && !model.guided && !model.checking { island.page = .compact; position() }
    }
    func inspect() {
        if voice.dictatingNote { stop(); return }
        guard !island.exclusive else { return }
        guard island.imageImport == nil else { return }
        endNumbers()
        guard island.phase != .approval, !model.guided else { return }
        island.page = island.page == .inspector ? .compact : .inspector
        position()
    }
    func resetIsland(stopping:Bool = false, resumingDrive:Bool = false) {
        if !resumingDrive || stopping { editorSession.cancel() }
        if !resumingDrive || !model.continuous || island.phase != .completed || stopping {
            bubble.clearConfirmation()
        }
        wordingCapture = nil
        wordingOnly = false
        model.wordings = nil
        bubble.partial = false
        bubble.stopped = false
        island.outcome = .notice
        subtitles.stop()
        if island.page == .video { video.cancel() }
        stopMeeting(discard:true)
        closeApprovalVoice()
        meetingRecords.discard()
        model.viewingMeetingRecord = false
        model.viewingSavedMeetings = false
        savedMeetings.clear()
        model.writing = ""
        model.writingSource = ""
        writingRevision = nil
        pointerDriver.cancel()
        island.launchPlan = nil
        island.route = nil
        island.routeStep = 0
        island.apps = nil
        island.destination = nil
        if island.searchPID != nil { island.searchPID = nil; desktop.cancel() }
        island.planRun = nil
        cancelImage()
        if island.windowNumbers != nil, island.numbersID == nil {
            windowBadges.hide()
            island.windowNumbers = nil
            desktop.cancel()
        }
        endNumbers(reportClosure:!stopping)
        marker.hide()
        island.timer = UUID()
        island.request = nil
        island.queued = nil
        island.reading = false
        island.paused = false
        island.progress = 0
        island.undo = nil
        pageReader.stop()
        speech.stop()
        island.phase = .idle
    }
    func finish(_ text:String, undo:Command? = nil, outcome:Island.Outcome = .notice) {
        island.outcome = outcome
        bubble.confirm(outcome)
        island.result = text
        island.undo = undo
        island.reading = false
        island.paused = false
        let timer = UUID()
        island.timer = timer
        // A result that arrives while setup holds the page is said and kept, and setup stays: a finishing step
        // never closes setup (core/VoiceReportRoute.swift).
        let setupHolds = island.page == .welcome || firstRun.holdsPage
        present(.completed, page:setupHolds ? .welcome : .compact)
        if model.continuous { rearmDrive() }
        if guideAfterLaunch {
            guideAfterLaunch = false
            let screen = browserScreen
            DispatchQueue.main.asyncAfter(deadline:.now()+0.9) { [weak self] in
                guard let self, self.browserScreen == screen, self.island.timer == timer, self.island.phase == .completed,
                      self.island.page == .compact, !self.model.continuous else { return }
                self.openDrive()
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now() + (undo == nil ? 3 : 6)) {
            guard self.island.timer == timer, self.island.phase == .completed else { return }
            self.island.undo = nil
            if self.island.page == .compact { self.present(.idle) }
            else { self.island.phase = .idle }
        }
    }
    func ask(_ request:Island.Request) {
        let now = ProcessInfo.processInfo.systemUptime
        switch request.action {
        case .pointer(let plan): island.deadline = plan.deadline
        case .launchPlan(let plan): island.deadline = plan.deadline
        case .switchApp(let apps,_): island.deadline = apps.deadline - 2
        case .search(let snapshot,_): island.deadline = snapshot.deadline
        case .window(let snapshot,_): island.deadline = snapshot.deadline - 1.6
        case .desktop, .transfer: island.deadline = capturedAt + 23
        case .plan(let review): island.deadline = review.deadline
        case .image(let review): island.deadline = review.deadline
        case .word: island.deadline = now + 60
        case .copy: island.deadline = now + 24
        case .clearDraft: island.deadline = now + 30
        case .forgetRoutine: island.deadline = now + 30
        }
        guard island.deadline > now else { expireRequest(); return }
        let id = request.id
        let session = request.imageSession
        let sameImage = session != nil && session == island.request?.imageSession
        let updatingRows = sameImage && request.title == island.request?.title
        island.request = request
        // Keep focus and VoiceOver feedback on the row that just changed.
        if updatingRows { return }
        report(request.title + " Waiting for you")
        present(.approval)
        panel.makeKeyAndOrderFront(nil)
        if request.spokenApproval, model.continuous { listenForApproval(request) }
        // A single timer covers selection, preview and Back. Capture only IDs.
        guard !sameImage else { return }
        DispatchQueue.main.asyncAfter(deadline:.now() + (island.deadline - now)) { [weak self] in
            guard let self, let current = self.island.request,
                  current.id == id || (session != nil && current.imageSession == session) else { return }
            self.expireRequest()
        }
    }
    func expireRequest() {
        if model.continuous, island.phase == .approval,
           island.request?.spokenApproval == true || island.request?.isForgetRoutine == true {
            let clearing = island.request?.isClearDraft == true
            let forgetting = island.request?.isForgetRoutine == true
            ticket = UUID()
            canvaFollowUp = nil
            resetIsland()
            report(clearing ? DraftClear.expiredLine : forgetting ? "Approval expired. Nothing was forgotten." : "Approval expired. Nothing opened.")
            finish("Expired · Drive on")
            return
        }
        stop()
        report("Approval expired. Repeat your command to try again.")
        present(.idle,page:.inspector)
    }
    func approve(_ id:UUID, original:Bool = false) {
        guard island.phase == .approval, let request = island.request, request.id == id, !model.guided, !model.practice else { return }
        guard ProcessInfo.processInfo.systemUptime < island.deadline else { expireRequest(); return }
        if case .image(let review) = request.action, !review.confirming || review.proposal == nil { return }
        closeApprovalVoice()
        island.request = nil
        switch request.action {
        case .pointer(let plan): performPointer(plan)
        case .launchPlan(let plan): queueLaunch(plan)
        case .switchApp(let apps,let index): queueApp(apps,index:index)
        case .search(let snapshot,let index): queueSearch(snapshot,index:index)
        case .plan(let review): beginPlan(review,id:id)
        case .image(let review):
            if let proposal = review.proposal { addImage(proposal) }
        case let .word(proposal):
            island.phase = .idle
            acceptWord(proposal,keepOriginal:original)
        case let .copy(text,revision):
            let board = NSPasteboard.general
            guard board.changeCount == revision, draft.text.utf16.elementsEqual(text.utf16) else {
                report("Draft or clipboard changed. Try again.")
                present(.idle,page:.inspector)
                return
            }
            board.prepareForNewContents(with:.currentHostOnly)
            // The person asked for this text to be pasted, so it is not marked transient. It is marked concealed, so
            // clipboard history apps that honour the convention do not keep dictated text.
            let copied = board.setString(text,forType:.string)
            if copied { _ = board.setString(ClipboardMarker.concealedValue,forType:NSPasteboard.PasteboardType(ClipboardMarker.concealed)) }
            if copied { note(.copied); report("Copied to system clipboard"); finish("Draft copied",outcome:.verified) }
            else { report("Copy failed"); present(.idle,page:.inspector) }
        case let .window(snapshot,choice): queueWindow(snapshot,choice)
        case let .transfer(transfer,pid):
            guard validateTransfer(transfer) else { return }
            queue(.write(transfer.text),pid:pid,transfer:transfer)
        case let .desktop(command,pid): queue(command,pid:pid)
        case let .clearDraft(plan): clearDraftConfirmed(plan)
        case let .forgetRoutine(name): forgetRoutineConfirmed(name)
        }
    }
    func queue(_ command:Command,pid:pid_t,transfer:DraftTransfer? = nil) {
        let id = ticket
        let launchDeadline = ProcessInfo.processInfo.systemUptime + 60
        if case .launch = command {
            DispatchQueue.main.asyncAfter(deadline:.now()+60) { [weak self] in
                guard let self, self.ticket == id, self.island.phase == .working else { return }
                self.expireRequest()
            }
        }
        island.queued = { [weak self] in
            guard let self, self.ticket == id else { return }
            if let transfer, !self.validateTransfer(transfer) { return }
            if case .launch = command {
                guard ProcessInfo.processInfo.systemUptime < launchDeadline else { self.expireRequest(); return }
            }
            else if ProcessInfo.processInfo.systemUptime - self.capturedAt >= 24.8 {
                self.expireRequest()
                return
            }
            self.island.progress = 0.67
            self.report("Step 2 of 2")
            if case .launch(let name) = command {
                self.resolveLaunch(name,review:false,deadline:launchDeadline)
            } else {
                self.desktop.execute(command,pid:pid) { message in
                    guard id == self.ticket else { return }
                    self.report(message)
                    self.dictationResult(message)
                    if message == "Inserted · text verified" { self.note(.inserted); self.finish("Text added",undo:.undo,outcome:.verified) }
                    else if message == "Restored · text verified" { self.note(.reverted); self.finish("Text restored",outcome:.verified) }
                    else { self.present(.idle,page:.inspector) }
                }
            }
        }
        island.progress = 0.33
        present(.working)
        if case .launch = command { schedule(delay:0.55) } else { schedule() }
    }
    func schedule(delay:TimeInterval = 1.5) {
        let timer = UUID()
        island.timer = timer
        report(island.launchPlan?.progressLabel ?? island.routeStatus ?? "Step 1 of 2")
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) {
            guard timer == self.island.timer, !self.island.paused, let work = self.island.queued else { return }
            self.island.queued = nil
            work()
        }
    }
    func pauseWork() {
        guard island.canPause else { return }
        editorSession.cancel()
        // The shared voice is the draft's now, so a page reading cannot still be waiting to be paused or resumed.
        if island.reading, pageReader.active { pageReader.stop() }
        if island.reading {
            guard island.paused ? speech.resume() : speech.pause() else { return }
            island.paused.toggle()
            report(island.paused ? "Paused" : "Reading aloud")
        } else {
            island.timer = UUID()
            island.paused.toggle()
            if island.paused { report("Paused") }
            else if island.planRun != nil { schedulePlan() }
            else { schedule() }
        }
    }
}
