import Cocoa

/// Set only by the smoke check: stands in for Drive's microphone, so the real re-arm path can be followed without
/// opening it. `opened` counts the re-arms that got as far as opening.
@MainActor final class DriveCaptureStandIn {
    static var current: DriveCaptureStandIn?
    var open = false
    var opened = 0
    /// The card's own capture, which would listen for "Proxa cancel", a Stop or the confirmation.
    var approval: Voice?
    /// The capture that hears only Stop while a card is read aloud.
    var stopOnly: Voice?
}

@MainActor extension App {
    func prepareDriveAccess() {
        guidePreparation?.cancel()
        guidePreparation = nil
        guard model.continuous, !model.practice, !model.guided, !model.checking, !model.recovered,
              !model.meetingLive, !island.paused, !island.reading, island.request == nil,
              !island.exclusive, let origin = appWorkspace.active else { return }
        guidePreparation = GuideOnset.prepare(origin)
    }

    func endDrive(reportClosure:Bool = true) {
        cancelAgentWork(clear:true)
        guideLoop.cancel()
        guidePreparation?.cancel()
        guidePreparation = nil
        browserGuide = nil
        canvaArrival.cancel()
        cancelObservation()
        speechOrigin = nil
        dictationCapture.cancelAll()
        clearSearchOffer()
        cancelPair()
        editorSession.cancel()
        if model.continuous { model.wordings = nil }
        wordingCapture = nil
        wordingOnly = false
        clearResults()
        draftCapture = nil
        driveDraftHistory = nil
        bubble.clearRetryCue()
        if model.continuous {
            bubble.clearConfirmation()
            canvaFollowUp = nil
        }
        pendingDriveLaunch = nil
        driveTask?.cancel()
        driveTask = nil
        model.continuous = false
        island.accessNotice = false
        island.keyboardNotice = nil
        pointLesson.cancel()
        voice.directSpeech = false
        voice.renewSilence = nil
        voice.inputLost = nil
        voice.recoverEmptyDrive = nil
        driveRecovery = DriveRecovery()
        closeApprovalVoice(reportClosure:reportClosure)
        cardStop.end()
    }

    @objc func openDrive() {
        guard !island.exclusive, !model.guided, !model.checking, island.phase != .approval, island.phase != .working,
              island.imageImport == nil, island.numbersID == nil else { return }
        if model.continuous || subtitles.phase != .off { stop() }
        guard !voice.active else { return }
        model.refresh()
        present(.idle,page:.drive)
        panel.makeKeyAndOrderFront(nil)
    }

    func chooseLessonDocument() {
        guard !model.practice, !model.guided, !model.checking, !model.recovered,
              !island.exclusive, island.phase != .approval,
              island.phase != .working, island.numbersID == nil, island.imageImport == nil else { return }
        stop()
        model.mode = .learn
        openDrive()
        tutor.library.choose(self)
    }

    private var driveReady:Bool {
        #if DEBUG
        if driveSequence != nil { return true }
        #endif
        model.refreshVoiceAccess()
        return model.ready
    }

    func beginDrive() {
        guard !tutor.library.busy else { return }
        guard !model.practice, !model.guided, !model.checking, !voice.active, !model.recovered,
              model.input.isEmpty, island.phase == .idle, island.page == .drive else { return }
        guard driveReady else { enable(); return }
        endDrive()
        model.continuous = true
        prepareDriveAccess()
        if !model.pointerVisible { showPointerAtLaunch() }
        voice.directSpeech = model.mode != .learn
        voice.renewSilence = { [weak self] in
            self?.driveRecovery = DriveRecovery()
            self?.waitForDrive()
        }
        voice.inputLost = { [weak self] in self?.discardDriveTargets() }
        voice.recoverEmptyDrive = { [weak self] in self?.recoverDrive() ?? false }
        listenAgain(first:true)
        noteDriveStart()
    }

    /// `first` is true only for Drive's first capture. Every later one is a re-arm after a turn, whose
    /// "Listening" line is queued after the turn's reason rather than cutting it short (`StatusVoice.capture`).
    func listenAgain(first:Bool = false) {
        if model.continuous, driveCaptureOpen, !voice.dictatingNote {
            // A second re-arm met a capture that is already open. Drive ends, so its microphone closes with it and
            // the person is told; an open capture with Drive off would take the next words as a command.
            endDrive()
            closeDriveCapture()
            present(.idle)
            report("Drive stopped. The microphone is off")
            return
        }
        guard model.continuous, !voice.active, !model.practice, !model.guided, !model.recovered,
              model.input.isEmpty, !model.checking, island.numbersID == nil, island.imageImport == nil,
              !island.paused, !island.reading, island.undo == nil,
              island.phase == .idle || island.phase == .completed else { endDrive(); return }
        if let standIn = DriveCaptureStandIn.current {
            standIn.open = true
            standIn.opened += 1
            speechOrigin = nil
            return
        }
        guard driveReady else { endDrive(); report("Check voice access"); show(); return }
        openDriveCapture(rearm: !first) { start(handsFree:true) }
    }

    /// Drive's own capture is open, whatever stage it is at.
    var driveCaptureOpen:Bool {
        if let standIn = DriveCaptureStandIn.current { return standIn.open }
        return voice.active
    }

    /// Drive's capture is open and hears the person now.
    var driveCaptureLive:Bool {
        if let standIn = DriveCaptureStandIn.current { return standIn.open }
        return voice.recording && voice.inputRunning
    }

    func closeDriveCapture() {
        if let standIn = DriveCaptureStandIn.current {
            standIn.open = false
            return
        }
        voice.cancel()
        model.active = voice.active
        model.recording = voice.recording
        model.finishing = voice.finishing
    }

    /// The re-arm after a turn that waited, such as for a store lookup. The capture opened before the wait is kept
    /// as it is: a second one would end Drive (`listenAgain`). A re-arm still waiting is replaced, so it opens once.
    func waitForDriveAfterLookup() {
        if driveCaptureOpen { return }
        waitForDrive()
    }

    /// Runs `work` after the current turn's own announcements, which are queued the same way (BubbleState), so
    /// a reason said in this turn is always posted before anything `work` says.
    func afterTurn(_ work: @escaping @MainActor () -> Void) {
        if let afterTurnForCheck { afterTurnForCheck(work); return }
        DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
    }

    /// Opens Drive's capture. While `rearm` holds, the capture's own "Listening" line is reported at low priority,
    /// queued behind the turn's reason (`StatusVoice.capture`). Split out so the smoke check can follow the real
    /// path without opening the microphone.
    func openDriveCapture(rearm: Bool, open: () -> Void) {
        driveRearming = rearm
        open()
        driveRearming = false
    }

    func dismissDriveRequest() {
        guard model.continuous, island.phase == .approval, let request = island.request else { stop(); return }
        switch request.action {
        case .launchPlan, .pointer, .clearDraft, .forgetRoutine:
            ticket = UUID()
            resetIsland()
            report("Cancelled")
            finish("Cancelled · Drive on")
        default: stop()
        }
    }

    func waitForDrive() {
        guard model.continuous else { return }
        desktop.cancel()
        model.heard = ""
        // "Drive ready" is said at the end of this turn: on its own as before, or after a reason shown in the same
        // turn, at low priority, so the reason is heard first (core/CueTurn.swift).
        bubble.readyAtTurnEnd()
        if model.mode == .learn {
            island.phase = .idle
            // After the turn's own announcement (queued just above on the main queue), so the reason is posted
            // first and the low priority "Listening" line queues behind it.
            let session = ticket
            afterTurn { [weak self] in
                guard let self, self.ticket == session, self.model.continuous else { return }
                if let listenAgainForCheck = self.listenAgainForCheck { listenAgainForCheck() } else { self.listenAgain() }
            }
        } else {
            present(.idle)
            rearmDrive()
        }
    }

    func retryDriveSpeech(_ raw:String, incomplete:Bool) {
        pointLesson.invalidateFollowUp()
        clearSearchOffer()
        editorSession.cancel()
        if incomplete { discardDriveTargets() }
        guard model.continuous, !voice.active, !model.practice, !model.guided,
              !island.exclusive, island.request == nil else { return }
        // A possible missed wake word can prompt a retry, never authorise an action.
        func resemblesCommand(_ text:String) -> Bool {
            ResultCommand.parse(text) != nil || Command.parse(text) != nil || PointerCommand.parse(text) != nil ||
            InstalledAppRequest.name(text) != nil || DriveWriting.parse(text,bundle:nil) != nil ||
            ["next","repeat","back","dismiss","proxa"].contains(Command.normal(text))
        }
        let addressed = Drive.addressed(raw) != nil
        guard addressed || resemblesCommand(raw) ||
                resemblesCommand(raw.split(maxSplits:1,whereSeparator: \.isWhitespace).dropFirst().joined()) else {
            waitForDrive()
            return
        }
        desktop.cancel()
        model.heard = ""
        model.plan = ""
        let cue = incomplete && (addressed || !model.requireWake) ? "Unclear. Please repeat" : "Start with “Proxa”"
        reportCaptureStatus(cue)
        // Keep the prompt visible while the next command is already being heard. Announced above already.
        bubble.showRetryCue(cue,told:nil)
        present(.idle)
        rearmDrive()
    }

    private func discardDriveTargets() {
        browserGuide = nil
        canvaArrival.cancel()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        spokenCanvaPlan = nil
        speechOrigin = nil
        clearResults()
        pointLesson.invalidateFollowUp()
        cancelObservation()
        clearSearchOffer()
        cancelPair()
        editorSession.cancel()
        model.wordings = nil
        wordingCapture = nil
    }

    func recoverDrive() -> Bool {
        discardDriveTargets()
        guard model.continuous, !voice.active, !model.practice, !model.guided,
              !model.recovered, model.input.isEmpty, !model.checking,
              island.phase == .idle || island.phase == .listening || island.phase == .thinking || island.phase == .completed,
              !island.exclusive, island.request == nil,
              let delay = driveRecovery.nextDelay() else { return false }
        desktop.cancel()
        model.heard = ""
        bubble.clearRetryCue()
        report("Mic off. Retrying Drive…")
        island.result = "Mic off. Retrying Drive…"
        present(.completed)
        rearmDrive(after: delay)
        return true
    }

    func rearmDrive(after retryDelay: Int? = nil) {
        guard model.continuous else { return }
        driveTask?.cancel()
        let session = ticket
        // Queue a fresh turn so the previous transcript callback can unwind.
        // Only failed captures need backoff. Same-ticket replacements must
        // observe cancellation even if the task never entered a sleep.
        driveTask = Task { @MainActor [weak self] in
            if let retryDelay {
                do { try await Task.sleep(for:.milliseconds(retryDelay)) } catch { return }
            }
            guard !Task.isCancelled, let self, self.ticket == session, self.model.continuous else { return }
            self.listenAgain()
        }
    }

    func driveHeard(_ raw:String,resultSource:ResultSource? = nil) {
        // Taken first and handed only to the plan loop. Every other path drops it.
        let heldQuestion = agentLoop.followUp.take()
        let heldSave = agentLoop.saveOffer.take()
        cancelAgentWork(clear:false)
        cancelObservation()
        cancelPair()
        driveRecovery = DriveRecovery()
        let capture = draftCapture
        draftCapture = nil
        // The meeting record sits on the exclusive review page, so this must come before the guard below.
        // It answers only the exact meeting phrases. Anything else falls through unchanged.
        if model.continuous, !model.practice, !model.guided, !model.recovered, island.request == nil,
           handleMeetingVoice(raw) { return }
        guard model.continuous, !model.practice, !model.guided, !model.recovered,
              island.request == nil, !island.exclusive else { return }
        bubble.clearRetryCue()
        let addressed = Drive.addressed(raw)
        guard let command = addressed ?? (model.requireWake ? nil : raw) else {
            retryDriveSpeech(raw,incomplete:false)
            return
        }
        let parsed = Command.parse(command)
        if parsed == .stop { stop(); return }
        // Mission Control cannot be read. Only Stop and "close mission control" pass while it is showing.
        if case .refuse(let line) = MissionControl.gate(command,showing:AppCycleWatch.shared.missionShowing) {
            waitForDrive()
            if addressed != nil { bubble.showRetryCue(line,duration:.seconds(4)); report(line) }
            return
        }
        // Presence voice (off by default): only the wake phrase and Stop act while asleep.
        if presence.consumes(raw) { bubble.showRetryCue(presence.cue); waitForDrive(); return }
        if askForgetEverything(raw) { return }
        // "Proxa, clear the draft": a reviewed action, never in a meeting. Needs the wake name, so room talk never asks.
        if addressed != nil, askClearDraft(raw) { return }
        // A choice or address said while the email card is up, then a new email request. Off by default: with the
        // key off an email phrase gets a hint naming the switch, and everything else behaves as it always did.
        if model.mode == .selfDrive, emailFlow.active, emailFlow.handleSpeech(command) { waitForDrive(); return }
        if model.mode == .selfDrive, handleEmailCommand(command) { return }
        // Off by default. With the key off, "insert it" is not claimed here and falls through as it always did.
        if dictationInsertOn, model.mode == .selfDrive, let phrase = DictationInsert.parse(command),
           DictationInsert.claims(phrase, held: dictationInsertion) {
            startDictationInsert(phrase)
            return
        }
        if let addressed, Drive.validWake(raw), raw.rangeOfCharacter(from:.controlCharacters) == nil,
           model.mode == .selfDrive,
           handleGazeCommand(raw,questionPending:heldQuestion != nil || heldSave != nil) { return }
        if let addressed, Drive.validWake(raw), raw.rangeOfCharacter(from:.controlCharacters) == nil,
           model.mode == .selfDrive, handleAgentCommand(addressed) { return }
        if model.mode == .selfDrive, guideLoop.handle(raw,app:self) { waitForDrive(); return }
        if let addressed, Drive.validWake(raw), explainGuideMode(addressed:addressed,raw:raw) { return }
        // With the Guide loop switch off, say so once. The request then goes on to the built-in lessons as before.
        if let addressed, Drive.validWake(raw) { hintGuideSwitch(addressed:addressed) }
        let label = PointLesson.orientation(command,raw:raw)
        let goal = label == nil && !tutor.library.attached ? ScreenGoal.parse(command,raw:raw) : nil
        if label != nil || goal != nil {
            clearSearchOffer()
            clearResults()
            canvaFollowUp = nil
            pendingDriveLaunch = nil
            let origin = speechOrigin, window = speechWindowID, binding = speechScreen
            let sourcePID = voiceTarget, onset = guideOnset
            waitForDrive()
            guard let origin, let window, let binding, origin == appWorkspace.active,
                  origin.pid == sourcePID,
                  binding.window.id == window, binding.isCurrent(for:origin.pid) else {
                bubble.showRetryCue("Focus a window and ask again")
                return
            }
            pointLesson.orient(self,origin:origin,window:window,label:label ?? "",binding:binding,onset:onset,goal:goal,
                               overview:ScreenSnapshot.requestsOverview(command))
            return
        }
        if model.mode == .selfDrive && handleContextSearch(raw) { return }
        clearSearchOffer()
        if model.mode == .selfDrive, ActionPolicy.previewRetry(raw) {
            clearResults()
            pendingDriveLaunch = nil
            canvaFollowUp = nil
            pointLesson.cancel()
            model.editorPrompt = ""
            waitForDrive()
            bubble.showRetryCue("Say the two commands separately")
            return
        }
        if let pair = DrivePair.parse(raw) {
            guard !VoiceSession.interrupts(raw,driveInput:true) else { stop(); return }
            runPair(pair)
            return
        }
        if model.mode == .selfDrive, ActionPolicy.premiereRetry(raw),
           let active = appWorkspace.active, active == speechOrigin, active.pid == voiceTarget,
           EditorTransport.editor(bundle:active.bundle) == .premiere,
           let speechWindowID, LearningScreen.frontWindowID(active.pid) == speechWindowID {
            clearResults()
            pendingDriveLaunch = nil
            canvaFollowUp = nil
            pointLesson.cancel()
            model.editorPrompt = ""
            waitForDrive()
            bubble.showRetryCue("Say “Proxa go to mark in” or “Proxa go to mark out”")
            return
        }
        if handleResults(command, raw:raw, addressed:addressed != nil, source:resultSource) { return }
        clearResults()
        let phrase = Command.normal(command)
        let navigation = ActionPolicy.navigation(command)
        // Ignore room conversation without losing a pending search.
        func supersedeSearch() {
            pendingDriveLaunch = nil
            canvaFollowUp = nil
        }
        if model.mode.teaching || (navigation != .followCanva && (navigation != nil || addressed != nil)) {
            supersedeSearch()
        }
        pointLesson.cancel()
        model.editorPrompt = ""
        if model.mode == .selfDrive, DriveDraftEdit.parse(command) != nil {
            guard addressed != nil else { waitForDrive(); return }
            guard !VoiceSession.interrupts(raw,driveInput:true) else { stop(); return }
            // Drive.addressed normalises whitespace for command matching. Keep
            // original spacing in a draft and reject controls before stripping.
            let original = raw.drop(while: \.isWhitespace).drop(while: { !$0.isWhitespace })
            let unsafe = raw.rangeOfCharacter(from:.controlCharacters.union(.newlines)) != nil
            let edit = unsafe ? .invalid : DriveDraftEdit.parse(String(original)) ?? .invalid
            applyDriveDraft(edit,capture:capture)
            return
        }
        if PointQuestion.matches(command), !tutor.library.attached {
            supersedeSearch()
            let position = speechPoint
            let pid = voiceTarget
            let binding = speechScreen, origin = speechOrigin
            waitForDrive()
            guard let position, let binding, let origin, origin.pid == pid, origin == appWorkspace.active,
                  binding.isCurrent(for:pid) else {
                bubble.showRetryCue("Window changed. Please point and ask again")
                return
            }
            pointLesson.begin(self,at:position,pid:pid,windowID:binding.window.id,binding:binding)
            return
        }
        if !model.mode.teaching, LiveCaptions.requested(command) { supersedeSearch(); openCaptions(); return }
        if !model.mode.teaching, routeEditor(command) { return }
        if LessonLibrary.wantsFile(command) { supersedeSearch(); chooseLessonDocument(); return }
        if model.mode == .learn || ManualRequest.parse(command) != nil || LearningSession.request(command) != nil {
            supersedeSearch()
            model.driveTopic = ""
            model.driveStep = 0
            pointer.hideCoach()
            if ["exit learning","dismiss","dismiss lesson","stop lesson"].contains(phrase) && !(phrase == "dismiss" && tutor.chapterPrompt != nil) {
                stop()
                model.mode = .selfDrive
                return
            }
            model.mode = .learn
            voice.directSpeech = false
            tutor.respond(command,owner:self,manualPID:voiceTarget)
            waitForDrive()
            return
        }
        if model.mode.teaching && phrase == "do it for me" {
            guard let topic = DrivePanel.Topic(rawValue:model.driveTopic) else { finish("Choose a lesson"); return }
            model.mode = .assisted
            if model.driveStep == 0, let action = ActionPolicy.navigation(topic == .chrome || topic == .youtube ? "Open Chrome" : topic.launch) {
                executeNavigation(action)
            } else { finish("Drive on. Say a command") }
            return
        }
        if navigateCoach(phrase) {
            supersedeSearch()
            if let topic = DrivePanel.Topic(rawValue:model.driveTopic) {
                let feedback = model.coachHelp ? "Next, back, repeat or dismiss" : topic.title + " · Step " + String(model.driveStep + 1)
                finish(feedback)
            } else { finish("Guide closed") }
            return
        }
        if model.mode.teaching {
            finish("Next, back or repeat")
            return
        }
        if model.mode == .assisted, let topic = DrivePanel.Topic.goal(phrase) {
            supersedeSearch()
            model.driveTopic = topic.rawValue
            model.driveStep = 0
            model.coachHelp = false
            if let action = ActionPolicy.navigation(topic == .chrome || topic == .youtube ? "Open Chrome" : topic.launch) {
                executeNavigation(action)
            } else { finish(topic.title) }
            return
        }
        if let navigation {
            if navigation == .followCanva {
                if let pending = pendingDriveLaunch, let page = pending.page {
                    guard let resultSource, resultSource.chrome == appWorkspace.active,
                          BrowserManual.canvaQuery(resultSource.binding.page.address,page:page),
                          earlyCanvaSource == nil || resultSource.matches(earlyCanvaSource),
                          pendingDriveLaunch?.requestFollow(now:ProcessInfo.processInfo.systemUptime) == true else {
                        supersedeSearch()
                        finish("Focus the Canva search and try again")
                        return
                    }
                    earlyCanvaSource = resultSource
                    finish("Checking the Canva result")
                    return
                }
                guard let plan = canvaFollowUp, let hit = plan.hit,
                      spokenCanvaPlan == plan.id || hit.source.matches(resultSource) else {
                    supersedeSearch()
                    finish("Search Canva first or say “Open Canva”")
                    return
                }
            }
            executeNavigation(navigation)
            return
        }
        if case .browser(let rejected) = parsed, rejected.query != nil {
            waitForDrive()
            bubble.showRetryCue("Check the search wording. Nothing sent.")
            return
        }
        if DirectControl.parse(command) != nil {
            supersedeSearch()
            if holdForAccessibility() { return }
            if handleDirectControl(command) { return }
        }
        if model.mode == .selfDrive, let label = SpokenLabel.buttonRequest(raw),
           let origin = speechOrigin, let screen = speechScreen, speechScreenMatches(origin) {
            supersedeSearch()
            if holdForAccessibility() { return }
            requestVisibleButton(label,origin:origin,screen:screen)
            return
        }
        // Skip unrelated conversation and never treat a fuzzy correction as direct authority.
        if addressed == nil, PointerCommand.parse(command) == nil,
           DriveWriting.parse(command,bundle:nil) == nil, parsed != .time, parsed != .front {
            waitForDrive()
            return
        }
        supersedeSearch()
        if Command.normal(command).hasPrefix("switch to ") {
            // One app is handled earlier in Self-drive. What reaches here is an ordered switch, or another mode.
            let ordered = Command.normal(command).contains(" then ")
            let line = model.mode != .selfDrive ? DriveSentences.orderedSwitchOutsideDrive :
                ordered ? DriveSentences.orderedSwitchInDrive : DriveSentences.checkAppName
            report(line)
            finish(line)
            return
        }
        if case .launch = parsed { finish("Check the app name"); return }
        let allowed:Bool
        switch parsed {
        case .browser, .time, .front: allowed = true
        case nil: allowed = DriveWriting.parse(command,bundle:nil) != nil || PointerCommand.parse(command) != nil || InstalledAppRequest.name(command) != nil ||
            ["open link","open the link","open first link","open the first link"].contains(Command.normal(command))
        default: allowed = false
        }
        guard allowed else {
            if addressed != nil, DriveSentences.isTalkOnly(parsed) {
                report(DriveSentences.talkOnly)
                finish(DriveSentences.talkOnly)
                return
            }
            // Off by default. Only speech that starts with exactly “Proxa” reaches here.
            if let addressed, Drive.validWake(raw), raw.rangeOfCharacter(from:.controlCharacters) == nil,
               model.mode == .selfDrive, startGuideLoop(addressed,raw:raw) || startAgentRequest(addressed,raw:raw,held:heldQuestion,save:heldSave) { return }
            if let addressed, explainRefusal(addressed:addressed,raw:raw) { return }
            report("Try a Drive command")
            finish("Try “Proxa, show grid”")
            return
        }
        run(command,pid:voiceTarget,fromVoice:true)
    }

    func showPointerAtLaunch() {
        guard !UserDefaults.standard.bool(forKey:"proxa.pointer.hidden"), let area = NSScreen.main?.visibleFrame else { return }
        pointerPoint = CGPoint(x:area.midX,y:max(area.minY,area.maxY-36))
        pointer.show(at:pointerPoint,animated:false)
        model.pointerVisible = true
    }

    func pointerCommand(_ action:PointerCommand,pid:pid_t,fromVoice:Bool,expectedSource:AXUIElement? = nil) {
        desktop.cancel()
        let screens = NSScreen.screens
        guard let screen = screens.first(where:{ $0.frame.contains(pointerPoint) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        var point = Drive.clamp(pointerPoint,in:area)
        var result = "Pointer moved"
        if action != .grid { pointer.hideGrid() }
        switch action {
        case .hide:
            pointer.hide()
            model.pointerVisible = false
            UserDefaults.standard.set(true,forKey:"proxa.pointer.hidden")
            finish("Pointer hidden")
            return
        case .show: result = "Pointer on"
        case .centre: point = CGPoint(x:area.midX,y:area.midY)
        case .here: point = gazePoint()
        case .screen:
            // No displays at all (all asleep or unplugged) leaves the pointer where it is.
            guard let index = Drive.nextScreenIndex(after:screens.firstIndex(of:screen),count:screens.count) else {
                finish("No screen found")
                return
            }
            let next = screens[index].visibleFrame
            point = CGPoint(x:next.midX,y:next.midY)
        case .grid: pointer.showGrid(in:area); result = "Say “Proxa, grid five”"
        case .dismissGrid: result = "Grid hidden"
        case .cell(let n): point = Drive.point(n,in:area)
        case .move(let dx,let dy): point = Drive.clamp(CGPoint(x:point.x+CGFloat(dx),y:point.y+CGFloat(dy)),in:area)
        case .click, .drag:
            if fromVoice {
                guard speechTargets?.pointer != nil, let origin = speechOrigin, speechScreenMatches(origin,checkPointer:true) else {
                    finish("Target changed. Please repeat")
                    return
                }
            }
            guard model.pointerVisible, point == pointerPoint else { finish("Show the pointer first"); return }
            var end:CGPoint?
            var detail = "At the blue pointer"
            if case .drag(let x,let y) = action {
                end = CGPoint(x:point.x+CGFloat(x),y:point.y+CGFloat(y))
                guard let end, area.contains(end) else { finish("Outside the screen"); return }
                detail = "From the pointer " + String(abs(x+y)) + " points " + (x == 0 ? (y > 0 ? "up" : "down") : (x > 0 ? "right" : "left"))
            }
            if holdForAccessibility() { return }
            let source:PointerDriver.Source = fromVoice ? .spoken(speechTargets?.pointer) : .resolved
            guard pid == front, let plan = pointerDriver.prepare(start:point,end:end,pid:pid,source:source) else {
                finish("Choose a front window")
                return
            }
            if fromVoice {
                guard let origin = speechOrigin, appWorkspace.active == origin,
                      speechScreenMatches(origin,checkPointer:true),
                      plan.matches(origin,binding:speechScreen,hit:expectedSource) else {
                    pointerDriver.cancel()
                    finish("Target changed")
                    return
                }
            }
            let verb = end == nil ? "Click" : "Drag"
            ask(.init(action:.pointer(plan),title:verb+" in "+plan.name+"?",detail:detail,symbol:"cursorarrow",confirm:verb))
            return
        }
        if !model.pointerVisible { UserDefaults.standard.set(false,forKey:"proxa.pointer.hidden") }
        model.pointerVisible = true
        pointerPoint = point
        pointer.show(at:point)
        report(result)
        finish(result)
    }

    func performPointer(_ plan:PointerDriver.Plan) {
        let session = ticket
        let end = plan.end ?? plan.start
        // Account for pending AppKit changes before the next Window Server snapshot.
        guard front == plan.pid,
              pointerPoint == plan.start, model.pointerVisible else { finish("Target obscured or changed"); return }
        model.plan = plan.end == nil ? "Click" : "Drag"
        report("At the pointer")
        present(.working)
        for surface in [rail, panel] where surface.isVisible && !surface.ignoresMouseEvents {
            guard !PointerOcclusion.crosses(surface.frame,from:plan.start,to:end) else {
                pointerDriver.cancel()
                finish("Target obscured")
                return
            }
        }
        pointerDriver.perform(plan) { [weak self] ok in
            guard let self, self.ticket == session, self.island.phase == .working else { return }
            if ok { self.pointerPoint = end; self.pointer.show(at:end,animated:false) }
            self.finish(ok ? (plan.end == nil ? "Click sent" : "Drag sent") : "Pointer action stopped")
        }
    }
}

@MainActor extension App {
    func checkDrive() {
        VoiceInputBoundary.check()
        checkApprovalRenewal()
        checkDriveDraft()
        stop()
        ExamplePlayer.check()
        if let area = NSScreen.main?.visibleFrame { pointer.checkOverlay(in:area); gaze.ring.check(in:area) }
        openDrive()
        precondition(island.page == .drive && panel.frame.width == 460 && !voice.active)
        model.continuous = true
        waitForDrive()
        precondition(island.phase == .idle && island.expanded && !model.recording && !voice.active)
        let pending = driveTask
        rearmDrive()
        precondition(pending?.isCancelled == true && driveTask?.isCancelled == false)
        let replacement = driveTask
        stop()
        precondition(replacement?.isCancelled == true && driveTask == nil && !island.expanded)
        model.continuous = true
        pendingDriveLaunch = DriveLaunch(id:UUID(),browser:.searchCanva(.home,follow:true),
                                         deadline:ProcessInfo.processInfo.systemUptime + 30)
        resultSession.token = UUID()
        retryDriveSpeech("Proxa open",incomplete:true)
        precondition(pendingDriveLaunch == nil && resultSession.token == nil && model.continuous)
        precondition(recoverDrive() && driveTask != nil)
        precondition(island.phase == .completed && recoverDrive() && driveTask != nil)
        stop()
        precondition(!model.continuous && driveTask == nil && voice.recoverEmptyDrive == nil)
        precondition(!recoverDrive())
        model.continuous = true
        let before = draft.text
        var noisy = VoiceSession()
        let id = noisy.start(handsFree:true,now:0)
        let query = "Proxa search for coastal walks"
        _ = noisy.receive(query,final:false,failed:false,id:id,now:1)
        for n in 1...70 {
            _ = noisy.audio(n.isMultiple(of:2) ? 0.012 : 0.020,duration:0.1,id:id,now:1+Double(n)/10)
        }
        guard case .review(let incomplete) = noisy.receive(query,final:true,failed:false,id:id,now:8.1) else {
            preconditionFailure("Noisy search must not run")
        }
        voice.review(incomplete)
        precondition(island.phase == .idle && bubble.retryCue == "Unclear. Please repeat")
        precondition(listeningRetryCue == nil)
        model.recording = true
        present(.listening)
        precondition(listeningRetryCue == "Unclear. Please repeat" && bubbleState == .listening)
        bubble.partial = true
        precondition(bubble.retryCue == nil && listeningRetryCue == nil)
        bubble.partial = false
        model.recording = false
        present(.idle)
        precondition(model.continuous && driveTask != nil && model.input.isEmpty && !model.recovered)
        precondition(model.heard.isEmpty && island.request == nil && island.launchPlan == nil && draft.text == before)
        // The recogniser must not acquire a destination from a final alone.
        voice.execute("Proxa guide me through Chrome")
        precondition(model.driveTopic.isEmpty && island.request == nil)
        voice.audioSample(0.02,0.1)
        voice.caption("Proxa guide me")
        voice.execute("Proxa guide me through Chrome")
        precondition(model.driveTopic == "chrome" && model.driveStep == 0)
        driveHeard("Proxa next")
        precondition(model.driveStep == 1 && island.request == nil)
        driveHeard("Proxa repeat")
        driveHeard("Proxa help")
        precondition(model.driveStep == 1)
        driveHeard("Proxa back")
        precondition(model.driveStep == 0)
        driveHeard("Proxa dismiss")
        precondition(model.driveTopic.isEmpty && !pointer.coaching)
        // With the Guide loop switch off the hint was said once, and the request still reached the lessons.
        precondition(GuideLoop.enabled || permissions.guideSwitchHinted)
        driveHeard("Proxa guide me through Chrome")
        precondition(model.driveTopic == "chrome")
        stop()
        precondition(!pointer.coaching && model.driveTopic.isEmpty && driveTask == nil)
        model.continuous = true
        let savedWake = model.requireWake
        model.requireWake = true
        driveHeard("Open Mail")
        model.requireWake = savedWake
        precondition(island.launchPlan == nil && island.request == nil && driveTask != nil)
        precondition(island.phase == .idle && bubble.retryCue == "Start with “Proxa”")
        stop()
        precondition(bubble.retryCue == nil)
        precondition(!model.continuous && driveTask == nil && !voice.active)
        model.continuous = true
        driveHeard("Proxa open link")
        precondition(driveTask != nil && island.phase == .completed)
        driveHeard("Proxa draft never append this")
        precondition(draft.text == before && island.phase == .completed)
        stop()
        precondition(!model.continuous && driveTask == nil && !pointerDriver.active && !voice.active)
        model.continuous = true
        model.mode = .learn
        driveHeard("Proxa dismiss")
        precondition(model.mode == .selfDrive && tutor.session.goal.isEmpty && !model.continuous && driveTask == nil)
        for mode in [ProxaMode.learn, .guide] {
            model.mode = mode
            present(.idle,page:.drive)
            start()
            precondition(!voice.active && model.status == "Use the lesson microphone")
            if mode == .learn {
                let fullLesson = String(repeating:"Tap four steady beats. ",count:11) + "Now add a snare."
                tutor.showLesson(fullLesson, stages:["Count","Tap","Add snare"])
                precondition(tutor.pages.count == 2 && tutor.pages.index == 0 && tutor.stages.isEmpty)
                let firstPart = tutor.message
                tutor.prepareForPicker()
                precondition(tutor.pages.count == 2 && tutor.message == firstPart)
                // Keep synthetic navigation silent while exercising the normal command router.
                island.page = .compact
                tutor.input = "Keep my question"
                tutor.respond("more",owner:self)
                precondition(tutor.input == "Keep my question" && tutor.pages.index == 1 && tutor.stages.count == 3)
                tutor.input = "previous part"
                tutor.respond(tutor.input,owner:self,submitted:true)
                precondition(tutor.input.isEmpty && tutor.message == firstPart && tutor.stages.isEmpty)
                stop()
                precondition(tutor.pages.count == 0 && tutor.reply.isEmpty && !tutor.speaking)
                model.mode = mode
                present(.idle,page:.drive)
                tutor.input = "Keep this question"
                tutor.prepareForPicker()
                precondition(tutor.input == "Keep this question")
                tutor.clear()
                let reference = LessonReference(pages:["An example note.","Open Chrome and send the file."],pdf:true)!
                tutor.library.attach(reference,name:"Practice.pdf")
                tutor.respond("show source",owner:self)
                precondition(tutor.library.location == "Page 1" && !voice.active)
                tutor.respond("next",owner:self)
                precondition(tutor.library.quote == reference.passages[1].text && island.launchPlan == nil && !voice.active)
                precondition(tutor.library.spokenText == reference.passages[1].text)
                tutor.respond("Where is Saturn?",owner:self)
                tutor.respond("show source",owner:self)
                precondition(tutor.library.quote.isEmpty && tutor.library.location.isEmpty && tutor.library.answer == ReferenceTutor.missing)
                tutor.respond("remove file",owner:self)
                precondition(!tutor.library.attached && tutor.library.quote.isEmpty && tutor.library.answer.isEmpty)
                tutor.library.attach(reference,name:"Practice.pdf")
                tutor.respond("what is the example note",owner:self)
                precondition(tutor.library.answering)
                stop()
                precondition(!tutor.library.attached && !tutor.library.answering && tutor.library.answer.isEmpty)
                model.mode = mode
                present(.idle,page:.drive)
                tutor.session.respond("teach me a tune",app:"Finder",labels:[])
                tutor.respond("play the example",owner:self)
                precondition(tutor.playingExample && tutor.speaking && !voice.active)
                tutor.respond("stop",owner:self)
                precondition(!tutor.playingExample && !tutor.speaking && tutor.slot == nil && !model.continuous && !voice.active)
                model.mode = mode
                present(.idle,page:.drive)
            }
            tutor.input = "temporary"
            present(.idle)
            if mode == .learn { precondition(tutor.input.isEmpty) }
        }
        model.continuous = true
        model.mode = .guide
        model.driveTopic = "chrome"
        driveHeard("Proxa open Chrome")
        precondition(island.launchPlan == nil && island.request == nil && island.result == "Next, back or repeat")
        driveHeard("Proxa next")
        precondition(model.driveStep == 1 && model.mode.teaching)
        driveHeard("Proxa dismiss")
        precondition(model.driveTopic.isEmpty && !model.mode.teaching)
        precondition(DrivePanel.Topic.goal("help me edit a photo") == .photos)
        for topic in DrivePanel.Topic.allCases { precondition(topic.lessons.count == topic.steps.count) }
        model.mode = .selfDrive
        driveHeard("Proxa stop")
        precondition(!model.continuous && model.status == "Stopped")
        model.practice = true
        model.driveTopic = "mail"
        precondition(navigateCoach("next") && model.driveStep == 1 && island.request == nil)
        precondition(navigateCoach("dismiss") && model.driveTopic.isEmpty)
        let origin = pointerPoint
        run("move left",pid:front)
        precondition(pointerPoint == origin && island.request == nil)
        model.practice = false
        stop()
        let original = draft
        let oldVocabulary = model.vocabulary
        model.vocabulary = Vocabulary()
        precondition(model.vocabulary.put(.init(heard:"new nick",spelling:"Nunik",saved:false)!))
        run("write a message new nick",pid:front,fromVoice:true)
        precondition(island.page == .writing && model.writing.contains("Nunik") && !model.writingError.isEmpty)
        precondition(model.writingSource == "new nick")
        reformat(.meeting)
        precondition(model.writing.contains("new nick") && !model.writing.contains("Nunik"))
        stop()
        run("draft Nunik Nunik Nunik",pid:front,fromVoice:true)
        precondition(model.recovered && draft.text == original.text && island.request == nil)
        stop()
        model.vocabulary = oldVocabulary
        run("write an email the meeting starts at nine",pid:front)
        precondition(island.page == .writing && model.writing.hasPrefix("Hi,"))
        reformat(.canva)
        precondition(model.writing.contains("Canva"))
        keepWriting()
        precondition(draft.text.contains("Canva") && model.writing.isEmpty)
        draft.undo()
        precondition(draft.text == original.text)
        draft = original
        stop()
        print("Drive, wake prefix, action isolation, Stop, practice and pending restart cancellation passed")
    }
}
