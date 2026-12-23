import SwiftUI

struct DrivePreference:View {
    @AppStorage("proxa.compact") private var compact = false
    var body:some View {
        Toggle("Start with just the logo",isOn:$compact).toggleStyle(.switch)
            .accessibilityHint("Keep Drive available in the menu bar without opening its guide on launch.")
    }
}

@MainActor extension App {
    func reformat(_ style:DriveWriting) {
        model.viewingMeetingSource = false
        model.viewingMeetingRecord = false
        model.viewingSavedMeetings = false
        savedMeetings.clear()
        model.writingError = ""
        model.writingKind = style.rawValue
        let template = style.format(model.writingSource,signature:model.signature)
        if model.meetingDraft && (style == .meeting || style == .followUp) {
            model.writing = meetingEdits.select(style, current:model.writing, template:template)
        } else {
            model.writing = template
        }
    }

    func keepWriting() {
        guard island.page == .writing, !model.viewingMeetingSource, !model.viewingMeetingRecord, writingRevision == model.revision, !model.practice, !model.guided else { return }
        let text = model.writing.trimmingCharacters(in:.whitespacesAndNewlines)
        var candidate = draft
        guard candidate.append(text) else {
            model.writingError = "Draft full. Shorten the text or copy it before closing."
            return
        }
        meetingEdits = MeetingEdits()
        meetingRecords.discard()
        model.meetingDraft = false
        model.writingSource = ""
        model.writing = ""
        writingRevision = nil
        appendPhrase(text)
    }

    func approvalOriginChanged(_ identity:AppIdentity?) {
        // From when the card shows, so an app changed while the card is read aloud ends it too.
        let reading = (island.turn?.state == .describing || cardStop.open) && island.request?.spokenApproval == true && model.continuous
        guard approvalVoice != nil || approvalRetry != nil || reading else { return }
        guard let origin = approvalOrigin, identity == origin, appWorkspace.active == origin else {
            stop()
            return
        }
    }

    func closeApprovalVoice(reportClosure:Bool = true) {
        approvalOrigin = nil
        approvalRetry?.cancel()
        approvalRetry = nil
        let capture = approvalVoice
        approvalVoice = nil
        model.approvalListening = false
        model.approvalStatus = ""
        capture?.cancel()
        if reportClosure && capture != nil { report("Microphone off") }
    }

    /// `origin` is the app in front when the card showed. A card that was not read out in full never listens.
    func listenForApproval(_ request:Island.Request,origin shown:AppIdentity?) {
        guard request.spokenApproval, model.continuous else { return }
        closeApprovalVoice()
        guard appWorkspace.active == shown else { stop(); return }
        guard let origin = shown, island.turn?.listens == true, !NSWorkspace.shared.isVoiceOverEnabled, !CardVoice.locked else {
            // Stop is still heard on a card that could not be read out.
            if CardVoice.locked { cardStop.end() } else { approvalOrigin = shown }
            showStopEar()
            return
        }
        let scope = ApprovalScope(ticket:ticket, requestID:request.id, origin:origin, deadline:island.deadline)
        beginApproval(scope, failures:0)
    }

    /// What the card says about its microphone while only Stop is heard, or nothing is.
    func showStopEar() {
        guard island.request?.spokenApproval == true, let state = island.turn?.state, approvalVoice == nil else { return }
        var ear = "Mic off. "
        if cardStop.recording { ear = "Only Stop is heard. " } else if cardStop.down { ear = "Stop key only. " }
        switch state {
        case .describing: model.approvalStatus = ear + "Reading this card aloud."
        case .described: model.approvalStatus = ear + "Listening in a moment…"
        case .unspoken where CardVoice.shared.soundOff: model.approvalStatus = SoundOutput.offLine
        case .announced, .unspoken: model.approvalStatus = ear + "Choose a button."
        }
        reportCaptureStatus(model.status,voice:.silent)
    }

    /// A card that was read, or was listening, when the screen locked takes no spoken answer afterwards.
    func cardScreenLocked() {
        CardVoice.shared.screenLocked()
        guard island.request?.spokenApproval == true, model.continuous else { return }
        island.turn?.locked()
        closeApprovalVoice()
        cardStop.end()
        model.approvalStatus = "Mic off. Choose a button."
    }

    private struct ApprovalScope {
        let ticket: UUID
        let requestID: UUID
        let origin: AppIdentity
        let deadline: TimeInterval
    }

    private func currentApproval(_ scope:ApprovalScope) -> Island.Request? {
        guard ticket == scope.ticket, model.continuous, !voice.active, !model.guided, !model.practice,
              island.phase == .approval, let request = island.request, request.id == scope.requestID,
              request.spokenApproval, island.deadline == scope.deadline, island.turn?.listens == true else { return nil }
        if case .launchPlan(let plan) = request.action {
            guard island.launchPlan == plan, plan.deadline == scope.deadline else { return nil }
        }
        guard ProcessInfo.processInfo.systemUptime < scope.deadline else { expireRequest(); return nil }
        guard appWorkspace.active == scope.origin else { stop(); return nil }
        guard !NSWorkspace.shared.isVoiceOverEnabled else { closeApprovalVoice(); return nil }
        return request
    }

    private func beginApproval(_ scope:ApprovalScope, failures:Int) {
        guard approvalVoice == nil, currentApproval(scope) != nil else { return }
        // Proxa's own voice must never answer a card. Every reading ends first, and the microphone waits for the
        // echo to pass. Something that speaks again meanwhile is ended too, and the wait starts again.
        silenceForApproval()
        let quiet = ReadAloud.ownSpeech.wait(at:ProcessInfo.processInfo.systemUptime)
        guard quiet == 0 else {
            if cardStop.open { showStopEar() } else { model.approvalStatus = "Mic off. Listening in a moment…" }
            approvalOrigin = scope.origin
            approvalRetry = Task { @MainActor [weak self] in
                do { try await Task.sleep(for:.seconds(quiet ?? 0.2)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.approvalRetry = nil
                self.beginApproval(scope,failures:failures)
            }
            return
        }
        cardStop.end()
        let capture = Voice()
        configureApproval(capture,scope:scope,failures:failures)
        // The smoke check answers this capture itself. No microphone is opened, for a first capture or a retry.
        if let standIn = DriveCaptureStandIn.current {
            standIn.approval = capture
            return
        }
        // Healthy quiet sessions roll over at eleven seconds. Never extend the request deadline.
        capture.begin(handsFree:true,limit:15)
    }

    /// Ends a page reading, the draft or a notice being read, and a lesson's voice.
    func silenceForApproval() {
        guard ReadAloud.speaking || pageReader.active || tutor.speaking else { return }
        pageReader.stop()
        speech.stop()
        if tutor.speaking { tutor.silence() }
        island.reading = false
        island.paused = false
    }

    private var approvalUnavailableMessage: String {
        model.failed.contains(2) ? "Mic unavailable. Choose a button." : "Mic unavailable. Choose a button or press ⌥ Esc."
    }

    private func retryApproval(_ scope:ApprovalScope, failures:Int, message:String) {
        closeApprovalVoice()
        guard currentApproval(scope) != nil else { return }
        guard failures <= 2 else {
            model.approvalStatus = approvalUnavailableMessage
            report(model.approvalStatus)
            return
        }
        model.approvalStatus = message
        let delay = failures == 0 ? 160 : failures == 1 ? 500 : 1_500
        approvalOrigin = scope.origin
        approvalRetry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.approvalRetry = nil
            self.beginApproval(scope,failures:failures)
        }
    }

    private func configureApproval(_ capture:Voice, scope:ApprovalScope, failures:Int) {
        approvalOrigin = scope.origin
        approvalVoice = capture
        let opened = ProcessInfo.processInfo.systemUptime
        capture.installed = voice.installed
        capture.report = { [weak self, weak capture] _ in
            guard let self, let capture, self.approvalVoice === capture else { return }
            guard capture.active else {
                self.closeApprovalVoice()
                self.model.approvalStatus = self.approvalUnavailableMessage
                return
            }
            self.model.approvalListening = capture.recording
            self.model.approvalStatus = capture.recording ? "Listening for confirmation" : "Mic off. Checking confirmation…"
            self.report(self.model.approvalStatus)
        }
        capture.spokenStop = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.stop()
        }
        capture.renewSilence = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.retryApproval(scope,failures:0,message:"Mic off. Listening again shortly…")
        }
        capture.recoverEmptyDrive = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return false }
            self.retryApproval(scope,failures:failures+1,message:"Mic off. Retrying the microphone…")
            return true
        }
        capture.review = { [weak self, weak capture] text in
            guard let self, let capture, self.approvalVoice === capture else { return }
            // Speech that Proxa talked over may never end cleanly. Cancel still counts in it.
            let overlapped = ReadAloud.ownSpeech.overlaps(captureFrom:opened)
            if overlapped, let request = self.currentApproval(scope),
               ApprovalAnswer.decide(text,action:request.confirm,overlapped:true) == .cancel {
                self.dismissDriveRequest()
                return
            }
            self.retryApproval(scope,failures:0,message:"Incomplete phrase. Please try again.")
        }
        capture.execute = { [weak self, weak capture] text in
            guard let self, let capture, self.approvalVoice === capture else { return }
            guard let request = self.currentApproval(scope), capture.isClosed else {
                if self.approvalVoice === capture { self.closeApprovalVoice() }
                return
            }
            let overlapped = ReadAloud.ownSpeech.overlaps(captureFrom:opened)
            switch ApprovalAnswer.decide(text,action:request.confirm,overlapped:overlapped) {
            case .cancel: self.dismissDriveRequest()
            case .confirm: self.approve(request.id)
            case .ownVoice: self.retryApproval(scope,failures:0,message:"Proxa was speaking. Please say it again.")
            case .noMatch: self.retryApproval(scope,failures:0,message:"No match. Please try again.")
            }
        }
    }

    // Exercise real callbacks without starting an audio engine or dispatching a launch.
    func checkApprovalRenewal() {
        let previous = appWorkspace
        let fake = SampleWorkspace()
        appWorkspace = fake
        defer { stop(); appWorkspace = previous }
        guard let target = LaunchTarget.resolve("TextEdit") else { preconditionFailure("Missing TextEdit") }
        func stage(failures:Int = 0) -> Voice {
            stop()
            let plan = LaunchPlan(target:target,browser:nil,deadline:ProcessInfo.processInfo.systemUptime+60,previousChrome:nil)
            reviewLaunch(plan)
            model.continuous = true
            let scope = ApprovalScope(ticket:ticket,requestID:island.request!.id,origin:fake.origin,deadline:plan.deadline)
            let capture = Voice()
            configureApproval(capture,scope:scope,failures:failures)
            return capture
        }
        guard !NSWorkspace.shared.isVoiceOverEnabled else { return }
        let duplicate = stage()
        approvalOriginChanged(fake.origin)
        precondition(approvalVoice === duplicate && model.continuous)
        duplicate.renewSilence?()
        approvalOriginChanged(fake.origin)
        precondition(approvalRetry != nil && model.continuous)
        approvalOriginChanged(fake.candidates[0])
        duplicate.execute("Proxa confirm open")
        precondition(approvalRetry == nil && approvalOrigin == nil && !model.continuous && island.queued == nil)
        let unknown = stage()
        approvalOriginChanged(nil)
        unknown.execute("Proxa confirm open")
        precondition(!model.continuous && island.request == nil && island.queued == nil)
        _ = stage()
        fake.active = fake.candidates[0]
        approvalOriginChanged(fake.origin)
        precondition(!model.continuous && approvalVoice == nil)
        fake.active = fake.origin
        let quiet = stage()
        let deadline = island.deadline
        quiet.renewSilence?()
        precondition(approvalRetry != nil && approvalVoice == nil && island.deadline == deadline)
        quiet.execute("Proxa confirm open")
        precondition(island.queued == nil)
        stop()
        precondition(approvalRetry == nil && !model.continuous)
        stage().review("Proxa confirm open")
        precondition(approvalRetry != nil && island.queued == nil)
        stage().execute("Proxa confirm search")
        precondition(approvalRetry != nil && island.queued == nil)
        let shortcuts = model.failed
        model.failed = [2]
        let failure = stage(failures:2)
        precondition(failure.recoverEmptyDrive?() == true && approvalRetry == nil && approvalVoice == nil)
        precondition(island.request?.adaptiveReview == true && model.approvalStatus == "Mic unavailable. Choose a button.")
        model.failed = []
        precondition(approvalUnavailableMessage.contains("⌥ Esc"))
        model.failed = shortcuts
        stage().execute("Proxa cancel")
        precondition(island.request == nil && model.continuous && driveTask != nil)
        let changed = stage()
        fake.active = fake.candidates[0]
        changed.execute("Proxa confirm open")
        precondition(island.queued == nil && !model.continuous)
        fake.active = fake.origin
        let stale = stage()
        expireRequest()
        stale.execute("Proxa confirm open")
        precondition(island.request == nil && island.queued == nil && driveTask != nil)
        stage().spokenStop?()
        precondition(approvalVoice == nil && !model.continuous && driveTask == nil)
        stage().execute("Confirm search now")
        precondition(approvalRetry != nil && island.queued == nil)
        stage().execute("Confirm open now.")
        precondition(island.phase == .working && island.queued != nil && approvalVoice == nil)
        stage().execute("Proxa confirm open")
        precondition(island.phase == .working && island.queued != nil && approvalVoice == nil)
        stop()
        precondition(island.queued == nil && fake.attempts == 0)
        checkApprovalEcho(fake)
        ReadAloud.forgetForCheck()
        let read = checkCardVoice()
        print("Approval silence, retries, exact confirmation, cancellation, origin and expiry passed" +
              (read ? "" : ". SKIPPED: the order of a card read aloud, because VoiceOver is on or TextEdit is missing"))
    }

    /// Proxa's own voice never answers a card: the Open and Search, Clear and Forget cards, with speech marked the way a reading
    /// marks it and no sound made. No microphone is opened.
    private func checkApprovalEcho(_ fake:SampleWorkspace) {
        let savedDraft = draft
        defer {
            stop()
            DriveCaptureStandIn.current = nil
            RoutineFlow.removeForCheck = nil
            draft = savedDraft
        }
        var stand = DriveCaptureStandIn()
        var removed = 0
        RoutineFlow.removeForCheck = { _ in removed += 1; return true }
        func card(_ kind:String) {
            stop()
            stand = DriveCaptureStandIn()
            DriveCaptureStandIn.current = stand
            model.continuous = true
            switch kind {
            case "open", "search":
                guard let target = LaunchTarget.resolve("TextEdit") else { preconditionFailure("Missing TextEdit") }
                let plan = LaunchPlan(target:target,browser:nil,deadline:ProcessInfo.processInfo.systemUptime+60,previousChrome:nil)
                island.launchPlan = plan
                ask(.init(action:.launchPlan(plan),title:plan.title+"?",detail:plan.detail,symbol:"trash",
                          confirm:kind == "open" ? "Open" : "Search"))
            case "clear":
                var words = Draft()
                _ = words.append("sample words")
                draft = words
                precondition(askClearDraft("Proxa, clear the draft"),"the clear card shows")
            default:
                ask(.init(action:.forgetRoutine("Tidy"),title:RoutineWords.cardTitle("Tidy"),detail:RoutineWords.cardDetail,
                          symbol:"trash",confirm:RoutineWords.confirm))
            }
            precondition(island.phase == .approval && island.request?.spokenApproval == true,"a card that listens: " + kind)
        }
        func waiting() -> Bool { island.phase == .approval && island.request != nil && island.queued == nil && removed == 0 }
        for kind in ["open","search","clear","forget"] {
            let yes = "Proxa, confirm " + kind + "."
            // A reading that is still going when the card opens: the microphone stays shut for it and its echo.
            stop()
            ReadAloud.markForCheck(true)
            card(kind)
            SmokeWait.pass(0.5)
            precondition(stand.approval == nil && approvalVoice == nil && waiting(),"no microphone while Proxa speaks: " + kind)
            let ended = ProcessInfo.processInfo.systemUptime
            ReadAloud.markForCheck(false)
            SmokeWait.until { stand.approval != nil }
            precondition(stand.approval != nil && ProcessInfo.processInfo.systemUptime - ended >= ReadAloud.ownSpeech.tail,"the echo passes first: " + kind)
            // Speech during the capture: the words are Proxa's own, and the card listens again after the echo.
            let first = stand.approval
            ReadAloud.markForCheck(true)
            first?.execute(yes)
            precondition(waiting() && approvalVoice == nil,"a confirmation over Proxa's voice is refused: " + kind)
            ReadAloud.markForCheck(false)
            SmokeWait.until { stand.approval !== first }
            // Speech that began and ended inside the capture.
            let second = stand.approval
            precondition(second !== first && waiting(),"the card listens again: " + kind)
            ReadAloud.markForCheck(true)
            ReadAloud.markForCheck(false)
            second?.execute(yes)
            precondition(waiting(),"a confirmation just after Proxa's voice is refused: " + kind)
            SmokeWait.until { stand.approval !== second }
            precondition(stand.approval !== second && waiting(),"the card listens once more: " + kind)
            stand.approval?.execute(yes)
            precondition(kind == "clear" ? !draft.hasText : kind == "forget" ? removed == 1 : island.queued != nil,
                         "a clean confirmation is accepted: " + kind)
            removed = 0
            // Cancel and Stop work while Proxa speaks.
            for stopping in [false,true] {
                card(kind)
                SmokeWait.until { stand.approval != nil }
                let capture = stand.approval
                precondition(capture != nil,"the card listens: " + kind)
                ReadAloud.markForCheck(true)
                if stopping { capture?.spokenStop?() } else { capture?.execute("Proxa cancel") }
                precondition(island.request == nil && island.queued == nil && removed == 0 && model.continuous == !stopping,
                             "Stop and cancel work over Proxa's voice: " + kind)
                ReadAloud.markForCheck(false)
            }
        }
        // A meeting that is on keeps the routine, and the reason is said.
        stop()
        RoutineFlow.removeForCheck = { _ in removed += 1; return true }
        model.meetingLive = true
        forgetRoutineConfirmed("Tidy")
        model.meetingLive = false
        precondition(removed == 0 && model.status == RoutineWords.meetingOn,"a meeting keeps the routine and says so")
    }
}
