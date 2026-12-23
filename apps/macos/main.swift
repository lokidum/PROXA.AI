import Cocoa
import SwiftUI
import AVFoundation
import Combine

final class Strip: NSPanel {
    override var canBecomeKey: Bool { true }
}
@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { stop() }
    let voice = Voice(), desktop = Desktop()
    var levelGate = LevelGate()
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let panel = Strip(contentRect:NSRect(x:0,y:0,width:460,height:380),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    let model = ConsoleState()
    let speech = ReadAloud()
    let firstRun = FirstRunHost()
    /// "Read this page": the parts of a page spoken one at a time (apps/macos/PageReader.swift).
    lazy var pageReader: PageReader = {
        let reader = PageReader(speech:speech) { [weak self] line,announce in
            self?.bubble.showRetryCue(line,duration:.seconds(6))
            // A caption of the words being spoken stays on screen only, so VoiceOver does not say it twice.
            if announce { self?.report(line) }
        }
        reader.watchKey()
        return reader
    }()
    let island = Island()
    let bubble = BubbleFeedback()
    let presence = PresenceController()
    let wakeListener = WakeListener(makeArmer: App.makeWakeArmer)
    let meetingRecords = MeetingRecordSession()
    let agentExecutor = AgentExecutor()
    let agentLoop = AgentLoop()
    let guideLoop = GuideLoop()
    var agentWork:Task<Void,Never>?
    let pointer = ProxaPointer()
    let pointerDriver = PointerDriver()
    var pointerPoint = CGPoint.zero
    var meeting:MeetingCapture?
    let meetingAssistant = MeetingAssistant()
    let tutor = LearningCoach()
    let pointLesson = PointLesson()
    let gaze = GazeSession()
    private(set) var speechPoint:CGPoint?
    private(set) var speechWindowID:CGWindowID?
    let video = VideoSession()
    let subtitles = LiveCaptions()
    var meetingRefresh:Task<Void,Never>?
    var meetingUpdated:TimeInterval = 0
    var approvalVoice:Voice?
    /// Hears only Stop while a card is read aloud (apps/macos/CardStopEar.swift).
    let cardStop = CardStopEar()
    private var lockWatch:AnyCancellable?
    var approvalRetry:Task<Void,Never>?
    var approvalOrigin:AppIdentity?
    var writingRevision:UUID?
    var meetingEdits = MeetingEdits()
    let savedMeetings = SavedMeetingsModel()
    var driveTask:Task<Void,Never>?
    var driveRecovery = DriveRecovery()
    var draftCapture: (ticket:UUID, revision:UUID)?
    let dictationCapture = DictationCapture()
    /// "Proxa, email Sam that ..." while `proxa.dictation.email` is on. Stop cancels it at every stage.
    let emailFlow = EmailComposeFlow()
    /// The latest shaped phrase that "Proxa, insert it" may put into the field it was dictated into. Only while
    /// `proxa.dictation.insert` is on, and never held across Stop.
    var dictationInsertion: DictationInsertion?
    var dictationBinding: Desktop.DictationBinding?
    var dictationPending: DictationInsertion.Version?
    var driveDraftHistory: (revision:UUID, redo:Bool)?
    var guideAfterLaunch = false
    let marker = InsertionMarker()
    let windowBadges = WindowBadges()
    let numberOverlay = NumberOverlayController()
    let rail = Strip(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    var spellings: SpellingService?
    var historyStore: ActivityHistory?
    var powerObserver: NSObjectProtocol?
    let stopSequence = StopSequence()
    var draft: Draft {
        get { model.draft }
        set { model.wordings = nil; model.draft = newValue; model.revision = UUID() }
    }
    /// For the updater: whether unsaved work is held in memory. Reads only whether text is there, never the text
    /// itself leaves this function. Any open meeting review counts, saved or not, because edits to its notes or
    /// email made after Save are not tracked; so do a held record not saved as shown and captions from an ended
    /// meeting. Closing the review clears all three.
    /// For the updater's "Install and lose the draft": changes on every draft edit (`model.revision`) and on every
    /// change to the text being edited, which does not move the revision. A hash kept in memory, never the text.
    func draftTokenForUpdate() -> Int {
        var hasher = Hasher()
        hasher.combine(model.revision)
        hasher.combine(model.meetingDraft)
        hasher.combine(model.writing)
        return hasher.finalize()
    }
    func unsavedForUpdate() -> (draft: Bool, recovered: Bool, meetingReview: Bool) {
        func filled(_ text: String) -> Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let retention = meetingRecords.retention
        let savedAsShown = retention.saved && retention.record == retention.savedCopy
        let heldRecord = retention.record != nil && !savedAsShown
        let endedCaptions = !model.meetingLive && filled(model.meetingText)
        let meetingReview = model.meetingDraft || heldRecord || endedCaptions
        let draft = filled(model.draft.text) || (!model.meetingDraft && filled(model.writing))
        let recovered = model.recovered && filled(model.input)
        return (draft, recovered, meetingReview)
    }
    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }
    func drawer(_ value: ConsoleState.Drawer?) {
        if voice.dictatingNote && value != .draft { stop() }
        if value != nil && island.exclusive { return }
        model.refresh()
        if value != .draft { model.wordings = nil }
        model.drawer = value
        if value != nil { island.page = .console }
        DispatchQueue.main.async { self.position() }
    }
    func hide() { stop(); present(.idle) }
    let imageQueue = DispatchQueue(label:"co.nunik.proxa.image",qos:.userInitiated)
    var numberVoice: Voice?
    var scanMonitor: Any?
    var switchKey = SwitchKey()
    var scanSpeed = 2
    var scanTick = UUID()
    var highlightedSince:TimeInterval = 0
    /// From a number chosen in a switch scan until its press ends: Proxa keeps the switch key, and its card is scanned.
    var scanChoiceHold:UUID?
    let editorSession = EditorSession()
    let resultSession = ResultSession()
    var searchOffer: SearchOffer?
    private(set) var spokenSearchID:UUID?
    var offerTimeout: Task<Void,Never>?
    var speechOrigin: AppIdentity? {
        didSet { if speechOrigin == nil { speechScreen = nil; speechTargets = nil; guideOnset = nil; dictationCapture.clear() } }
    }
    private(set) var speechScreen:ScreenBinding?
    var guidePreparation:Task<Void,Never>?
    private(set) var guideOnset:GuideOnset?
    /// The focus read as a Talk once capture started, for the fixed default commands only (apps/macos/TalkOnceDefault.swift).
    /// Kept apart from `guideOnset` so no other Talk once path changes.
    private(set) var talkOnceOnset:GuideOnset?
    /// False for a capture the always listening wake word started. Such a capture never runs a fixed Talk once step.
    private(set) var talkOnceByPerson = false
    /// Renewed by every capture, so a fixed Talk once step ends when a newer capture starts.
    private(set) var talkOnceCapture = UUID()
    private(set) var speechTargets:PointerDriver.SpeechTargets?
    var observationID: UUID?
    var observationTask: Task<Void,Never>?
    var pairReceipt: UUID?
    var pairRun: DrivePairRun?
    var pairTask: Task<Void,Never>?
    var browserGuide: BrowserGuideRun? {
        didSet { if oldValue !== browserGuide { oldValue?.cancel() } }
    }
    let canvaArrival = CanvaArrival()
    var browserScreen = UUID()
    var speechBrowserScreen: UUID?
    var screenLookupTicket: UUID?
    var spokenCanvaPlan: UUID?
    var earlyCanvaSource: ResultSource?
    var driveHitTask: Task<Void,Never>?
    var launchHitTask: Task<Void,Never>?
    var pendingDriveLaunch: DriveLaunch? {
        didSet {
            if oldValue?.id != pendingDriveLaunch?.id {
                earlyCanvaSource = nil
                driveHitTask?.cancel()
                driveHitTask = nil
            }
        }
    }
    var canvaFollowUp: LaunchPlan? {
        didSet {
            guard let id = canvaFollowUp?.id, let deadline = canvaFollowUp?.deadline else { return }
            // Retain only the token in the timer, never the URL, label or AX handles.
            let delay = max(0,deadline - ProcessInfo.processInfo.systemUptime)
            DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
                self?.expireCanvaFollowUp(id)
            }
        }
    }

    func expireCanvaFollowUp(_ id:UUID) {
        if canvaFollowUp?.id == id { canvaFollowUp = nil }
    }
    var rehearsal: Voice?
    var samplePlayer: AVAudioPlayer?
    var sampleStarted: TimeInterval?
    var sampleAdvanced = false
    private var diagnostic: Task<Void,Never>?
    func practiceChanged() {
        endDrive()
        canvaFollowUp = nil
        guard !model.guided else { return }
        ticket = UUID()
        desktop.cancel()
        resetIsland()
        model.heard = ""
        model.plan = ""
        report(model.practice ? "Practice on. Commands stay here." : "Ready")
    }
    func useEngine(_ locale: Locale?) {
        voice.installed = locale
        model.usesAnalyzer = locale != nil
        model.engineName = locale.map { "Offline · " + $0.identifier.replacingOccurrences(of:"_",with:"-") } ?? "Classic speech"
        model.probing = false
        model.refresh()
    }
    func enableMic() { voice.enable(micOnly:true) }
    func enableClassic() { voice.enable(speechOnly:true) }
    func checkSpeech() {
        guard !model.guided, diagnostic == nil, !voice.active else { return }
        guard let url = Bundle.main.url(forResource:"VoiceCheck",withExtension:"aiff") else {
            report("Voice check missing. Reinstall Proxa.")
            return
        }
        ticket = UUID()
        desktop.cancel()
        resetIsland()
        model.heard = ""
        model.plan = ""
        report("Checking a sample phrase on this Mac…")
        model.checking = true
        diagnostic = Task {
            let code = await runSpeechFixture(url,locale:voice.installed)
            guard !Task.isCancelled else { return }
            model.checking = false
            diagnostic = nil
            switch code {
            case 0: report("Speech check passed. Microphone not tested.")
            case 1: report("Speech heard, but the words differed.")
            case 2: report("Choose Allow Speech Recognition in Settings.")
            case 8: report("Speech denied. Open speech settings.")
            case 9: report("Speech access is restricted.")
            case 3: report("Offline English unavailable. Check Dictation.")
            case 4: report("Voice sample unavailable. Reinstall Proxa.")
            case 6: report("No final result for the sample. Check Dictation.")
            default: report("Speech check failed. Check offline English.")
            }
        }
    }
    func cancelCheck() {
        diagnostic?.cancel()
        diagnostic = nil
        model.checking = false
    }
    var appWorkspace: AppWorkspace = MacWorkspace()
    var lastRevocation: UInt64?
    let permissions = PermissionWatch()
    #if DEBUG
    var lastSpeechCancellation: UInt64?
    var driveSequence: DriveSequenceTest?
    private let rehearsalTest = CommandLine.arguments.contains("--rehearsal-test")
    #endif
    private var rearmingArrival = false
    func renewCaptureTicket() {
        rearmingArrival = model.continuous && (canvaArrival.pending?.drive == true || browserGuide?.drive == true)
        defer { rearmingArrival = false }
        ticket = UUID()
    }

    var ticket = UUID() {
        didSet {
            if oldValue != ticket {
                screenLookupTicket = nil
                if !rearmingArrival { canvaArrival.cancel(); browserGuide = nil }
                launchHitTask?.cancel()
                launchHitTask = nil
            }
        }
    }
    var wordingCapture: UUID?
    var wordingOnly = false
    var capturedAt: TimeInterval = 0
    var startedByKey = false
    /// True only while Drive opens its microphone again after a turn (`listenAgain`), so the capture's own
    /// "Listening" line is queued after the turn's reason instead of cutting it short (core/VoiceReportRoute.swift).
    var driveRearming = false
    /// Set only by the smoke check: receives each status announcement and its priority instead of posting it.
    var announcedForCheck: ((String, StatusVoice) -> Void)?
    /// Set only by the smoke check: collects the end-of-turn work in order instead of queueing it on the main queue.
    var afterTurnForCheck: ((@escaping @MainActor () -> Void) -> Void)?
    /// Set only by the smoke check: stands in for opening the microphone when Drive re-arms.
    var listenAgainForCheck: (() -> Void)?
    var voiceTarget: pid_t = 0
    private(set) var spokenChapterID:UUID?
    private var onset = SpeechOnset()
    /// When the words of this Drive capture began (core/SpeechOnset.swift).
    private var phrase = PhraseClock()
    /// Words that began while Proxa was speaking, or in its echo, may be Proxa's own. So may words it spoke over.
    private var heardOwnVoice: Bool {
        ReadAloud.ownSpeech.overlaps(captureFrom:phrase.start(at:ProcessInfo.processInfo.systemUptime))
    }
    var highlightTurn = false
    private var hasSpeechTarget = false
    #if DEBUG
    func bindSampleResult() {
        guard driveSequence?.results == true, !hasSpeechTarget, let sample = island.results else { return }
        hasSpeechTarget = true
        speechOrigin = appWorkspace.active
        resultSpeechBegan()
        voiceTarget = sample.chrome.pid
        speechWindowID = sample.window
    }
    #endif
    func highlightAppeared() {
        // Restrict a clipped command even if the mark expires mid-utterance.
        highlightTurn = true
        if !hasSpeechTarget && !onset.hasText && !voice.hasLessonAudio {
            voice.setHighlight(true)
        }
    }

    private func interruptForSpeech() {
        gaze.cancel(.speech)
        // Proxa's own voice in the room is not the person speaking. Stop is heard elsewhere and never waits here.
        guard ReadAloud.ownSpeech.wait(at:ProcessInfo.processInfo.systemUptime) == 0 else { return }
        cancelAgentWork(clear:false)
        browserGuide = nil
        canvaArrival.cancel()
        cancelObservation()
        cancelPair("Sequence interrupted")
        // A tap can stage a result after the first level but before a caption.
        if resultSession.token != nil { clearResults() }
    }

    private func bindSpeechTarget() {
        guard model.continuous, !hasSpeechTarget else { return }
        browserGuide = nil
        canvaArrival.cancel()
        highlightTurn = highlightTurn || pointLesson.offersClick
        pointLesson.bindSpeech(self)
        editorSession.cancel(keepingEdit:true)
        hasSpeechTarget = true
        speechOrigin = appWorkspace.active
        resultSession.spokenList = island.results?.id
        speechPoint = gazePoint()
        spokenSearchID = searchOffer?.id
        spokenChapterID = tutor.chapterPrompt?.revision
        voiceTarget = front
        captureDictationContext()
        captureSpeechScreen()
    }

    private func captureSpeechScreen() {
        speechBrowserScreen = browserScreen
        let window = LearningScreen.frontWindowSnapshot(voiceTarget)
        speechWindowID = window?.id
        speechScreen = window.flatMap {
            ScreenBinding(window:$0,displays:ScreenBinding.currentDisplays(),
                          pointer:pointerPoint,visible:model.pointerVisible)
        }
        let deadline = ContinuousClock.now.advanced(by:.milliseconds(24))
        spokenCanvaPlan = nil
        if let plan = canvaFollowUp, let hit = plan.hit, hit.current(speechOrigin) {
            spokenCanvaPlan = plan.id
        }
        // Chrome already samples the page before pointer capture for editor binding.
        // Native pointer and scroll commands keep their original deadline.
        guideOnset = nil
        let chrome = speechOrigin?.bundle == "com.google.Chrome"
        if chrome { captureGuideFocus(deadline:deadline) }
        if model.continuous { bindEditorOrigin(onset:guideOnset?.chrome) }
        speechTargets = nil
        if let screen = speechScreen, let origin = speechOrigin, origin.pid == voiceTarget,
           (!model.continuous || !model.mode.teaching), !model.guided, !model.practice, !model.meetingLive,
           !model.checking, !model.recovered, !island.exclusive, island.request == nil,
           !island.paused, !island.reading, (!model.continuous || island.page == .compact) {
            speechTargets = pointerDriver.capture(screen,origin:origin,deadline:deadline)
        }
        if !chrome { captureGuideFocus(deadline:deadline) }
    }

    private func captureGuideFocus(deadline:ContinuousClock.Instant) {
        if model.continuous, speechScreen != nil, let origin = speechOrigin, origin.pid == voiceTarget,
           !model.guided, !model.practice, !model.meetingLive, !model.checking, !model.recovered,
           !island.exclusive, island.request == nil, !island.paused, !island.reading,
           island.page == .compact || island.page == .drive {
            guideOnset = GuideOnset.capture(origin,deadline:min(deadline,.now.advanced(by:.milliseconds(16))))
            // The full window read for the page stamp, off this path, for the captures that follow.
            WindowPrivacyMemo.prime(origin)
        }
    }
    var front: pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1 }
    // The generated-audio trial uses these same onset, caption and final guards.
    func connectDriveSpeech() {
        voice.highlightedControl = { [weak self] in
            guard let self else { return false }
            return self.model.continuous && self.model.mode == .selfDrive && self.pointLesson.offersClick
        }
        voice.teacherSpeaking = { [weak self] in self?.tutor.speaking == true }
        voice.audioSample = { [weak self] rms,duration in
            guard let self, self.model.continuous else { return }
            // Proxa's own short sound is not the start of a phrase.
            if !MissedSound.sounding { self.phrase.sample(rms:rms,duration:duration,at:ProcessInfo.processInfo.systemUptime) }
            switch self.onset.sample(rms:rms,duration:duration) {
            case .began:
                // A later burst shares the same recogniser stream. Never let
                // delayed words from the first burst acquire a new window.
                self.bindSpeechTarget()
                if duration >= 0.08 { self.interruptForSpeech() }
            case .sustained: self.interruptForSpeech()
            case .discard, .none: break
            }
        }
        voice.level = { [weak self] value in
            guard let self else { return }
            // Presentation only. At most about 20 redraws a second, none for an unchanged level or a hidden
            // meter (core/LevelGate.swift). Speech onset and Stop read the audio elsewhere and never wait here.
            let shown = self.rail.isVisible || self.panel.isVisible
            guard let level = self.levelGate.offer(value,at:ProcessInfo.processInfo.systemUptime,visible:shown) else { return }
            self.model.samples.removeFirst()
            self.model.samples.append(level)
        }
        voice.report = { [weak self] message in
            guard let self else { return }
            // One pure decision for every page (core/VoiceReportRoute.swift). Setup keeps its page whatever is said.
            let facts = self.voiceReportFacts
            let route = VoiceReportRoute.decide(facts)
            if route == .setup {
                self.firstRun.voiceReported(message)
                return
            }
            if route == .video {
                self.model.refresh()
                self.video.notice = self.model.ready ? "Voice ready. Select the microphone to speak." : message
                return
            }
            if VoiceReportRoute.endsDrive(facts) {
                if self.wordingCapture != nil { self.model.wordings = nil }
                self.endDrive()
            }
            if route == .dictation {
                self.reportCaptureStatus(self.voice.recording ? "Dictating a local note" : "Finishing your note")
                self.present(self.voice.recording ? .listening : .thinking, page:.console)
                return
            }
            if self.model.continuous && self.voice.active {
                self.reportDriveCapture(message)
            } else {
                self.report(message)
            }
            switch route {
            case .listening(let keepDetails):
                self.present(self.voice.recording ? .listening : self.voice.finishing ? .thinking : .held,
                             page:keepDetails ? .inspector : .compact)
            case .meetingNotice: self.model.meetingNotice = message
            case .idleConsole: self.present(.idle,page:.console)
            default: break
            }
        }
        voice.caption = { [weak self] text in
            guard let self, self.island.page != .video else { return }
            if !text.isEmpty, self.resultSession.opening { self.clearResults() }
            self.bubble.partial = !text.isEmpty
            if self.bubble.partial { self.bubble.clearConfirmation() }
            if self.model.continuous {
                if !text.isEmpty {
                    self.phrase.words(at:ProcessInfo.processInfo.systemUptime)
                    self.onset.caption()
                    self.interruptForSpeech()
                }
            } else { self.model.heard = text }
        }
        voice.review = { [weak self] raw in
            guard let self, self.island.page != .video else { return }
            if self.wordingOnly {
                self.finishWordingReview("Kept your wording")
                return
            }
            if self.model.continuous {
                if self.heardOwnVoice { self.answerOwnVoice(raw); return }
                self.retryDriveSpeech(raw, incomplete:true)
                return
            }
            let text = raw
            self.desktop.cancel()
            self.resetIsland()
            self.present(.idle,page:.console)
            if self.model.practice {
                self.model.heard = text
                self.model.plan = "Practice only"
                self.report("Incomplete speech. Nothing ran.")
                return
            }
            self.model.recovered = true
            self.model.input = text
            self.report("Review the transcript, then press Run")
            self.model.plan = "Check text before running"
            self.show()
        }
        voice.execute = { [weak self] text in
            guard let self else { return }
            if self.model.continuous {
                if Command.parse(text) == .stop || VoiceSession.interrupts(text,driveInput:true) {
                    self.stop()
                    return
                }
                if self.heardOwnVoice { self.answerOwnVoice(text); return }
                guard !self.onset.uncertain, self.hasSpeechTarget,
                      self.voiceTarget == self.front, self.speechOrigin == self.appWorkspace.active,
                      self.speechWindowID == LearningScreen.frontWindowID(self.voiceTarget) else {
                    self.retryDriveSpeech(text,incomplete:true)
                    return
                }
            }
            self.routeVoiceFinal(text)
        }
    }

    /// Words heard over Proxa's own voice. Only Stop, cancel and the reading controls count (core/ApprovalEcho.swift).
    /// Nothing more is done with the rest, and Drive listens again. Words that start with the wake name may have been
    /// a command, so the person is told to say it again.
    private func answerOwnVoice(_ text:String) {
        let answer = DriveEcho.decide(text)
        if answer == .stop { stop(); return }
        // As for any words Drive does not take: a card or a meeting page that is up is left as it is.
        guard !voice.active, !model.practice, !model.guided, !island.exclusive, island.request == nil else { return }
        switch answer {
        case .reading(let voice) where pageReader.active:
            waitForDrive()
            pageReader.apply(voice)
        default:
            waitForDrive()
            if Drive.addressed(text) != nil {
                // The cue is announced for VoiceOver. With it off, a short sound says to look or to say it again.
                bubble.showRetryCue(DriveEcho.missedLine,duration:.seconds(4))
                MissedSound.play()
            }
        }
    }

    /// Cards are read aloud, alone, and nothing else Proxa says starts over one that is being read or is listening.
    private func connectCardVoice() {
        island.cardClosed = { [weak self] in
            CardVoice.shared.stop($0)
            self?.cardStop.end()
        }
        CardVoice.shared.unheard = { [weak self] why in self?.reportCaptureStatus(why) }
        cardStop.stop = { [weak self] in self?.stop() }
        cardStop.changed = { [weak self] in self?.showStopEar() }
        lockWatch = ScreenPower.shared.$screenLocked.sink { [weak self] locked in
            MainActor.assumeIsolated { if locked { self?.cardScreenLocked() } }
        }
        CardVoice.shared.makeQuiet = { [weak self] in self?.silenceForApproval() }
        ReadAloud.mayStart = { [weak self] voice in
            if voice === CardVoice.shared.voice { return true }
            let listening = self?.approvalVoice != nil || self?.approvalRetry != nil
            return !CardVoice.shared.describing && !listening
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // Every Accessibility call without its own per-element timeout gives up after a quarter of a second,
        // not the system default of several seconds, so a hung app cannot hold Stop on the main thread.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(),Float(AXBudget.systemWideSeconds))
        App.installMarkPacing()
        if let i = CommandLine.arguments.firstIndex(of:"--speech-fixture"), CommandLine.arguments.indices.contains(i+1) {
            let url = URL(fileURLWithPath:CommandLine.arguments[i+1])
            Task {
                let locale = await Voice.preferredLocale()
                let wakeStop = CommandLine.arguments.contains("--expect-wake-stop")
                let expected: Command = wakeStop || CommandLine.arguments.contains("--expect-stop") ? .stop :
                    CommandLine.arguments.contains("--expect-editor") ? .launch("TextEdit") : .time
                exit(await runSpeechFixture(url,locale:locale,expected:expected,captions:CommandLine.arguments.contains("--rolling-captions"),wakeStop:wakeStop,practice:CommandLine.arguments.contains("--practice-recognition"),
                    drive:CommandLine.arguments.contains("--drive-recognition"),paced:CommandLine.arguments.contains("--paced")))
            }
            return
        }
        let arguments = CommandLine.arguments
        #if DEBUG
        if arguments.count == 3, arguments[1] == "--agent-finder-trial" {
            item.isVisible = false
            Task { await agentFinderTrial(arguments[2]) }
            return
        }
        if arguments.count == 2, ["--agent-notes-trial","--notes-toolbar-check"].contains(arguments[1]) {
            item.isVisible = false
            Task { await agentNotesTrial() }
            return
        }
        if arguments.count == 2, arguments[1] == "--agent-chrome-trial" {
            item.isVisible = false
            Task { await agentChromeTrial() }
            return
        }
        if (3...4).contains(arguments.count), arguments[1] == "--agent-plan-trial" {
            item.isVisible = false
            Task { await agentPlanTrial(arguments[2]) }
            return
        }
        if arguments.contains("--agent-action-check") {
            item.isVisible = false
            Task { await checkAgentActions(arguments) }
            return
        }
        #endif
        if arguments.contains("--teacher-voice-check") {
            let line = ReadAloud.utterance("Take your time.",teaching:true)
            guard let voice = line.voice else { exit(2) }
            print("Teacher voice",voice.name,voice.language,"quality",voice.quality.rawValue)
            exit(0)
        }
        if arguments.contains("--chrome-access-check") {
            // Report only existing grants. Never request access, inspect a window or start audio.
            item.isVisible = false
            let trusted = AXIsProcessTrusted()
            let mic = AVCaptureDevice.authorizationStatus(for:.audio) == .authorized
            print("Accessibility granted",trusted)
            print("Microphone granted",mic)
            exit(trusted && mic ? 0 : 2)
        }
        if arguments.contains("--control-goal-check") {
            item.isVisible = false
            Task {
                guard let origin = MacWorkspace().active, origin.bundle == "co.nunik.proxa.controlfixture",
                      let window = ScreenBinding.frontWindow(origin.pid),
                      let top = NSScreen.screens.first?.frame.maxY else { print("Focus the test window"); exit(2) }
                // Exercise the shared pointer and focus budget without starting audio.
                model.continuous = true
                model.pointerVisible = true
                pointerPoint = CGPoint(x:window.bounds.midX,y:top-window.bounds.maxY+74)
                await SnapshotWatch.check()
                prepareDriveAccess()
                await guidePreparation?.value
                guard MacWorkspace().active == origin else { exit(2) }
                let start = ContinuousClock.now
                bindSpeechTarget()
                guard let onset = guideOnset, let binding = speechScreen, binding.window == window,
                      onset.focus.selection != nil, let hit = speechTargets?.pointer,
                      hit.focus == onset.focus.focus, hit.selection == onset.focus.selection else {
                    print("No shared pointer and selection evidence"); exit(5)
                }
                print("Speech onset captured pointer and selection",start.duration(to:.now))
                let changes = SnapshotWatch()
                var revoked = false
                guard changes.start(onset,invalidate:{ revoked = true },onSettled:{}) else { exit(9) }
                defer { changes.stop() }
                guard let snapshot = await SnapshotReader.read(origin,binding:binding,onset:onset),
                      snapshot.elements.contains(where:{ $0.role == .field && $0.focused && $0.label.isEmpty }),
                      snapshot.elements.filter({ $0.role == .button && $0.label == "Volume" }).count == 1
                else { print("Native snapshot did not identify the fixture"); exit(8) }
                print("Native snapshot found the button and masked the focused field",snapshot.takenAt.duration(to:.now))
                guard let proof = await PromptField.suggest("make the sound louder",origin:origin,binding:binding,onset:onset),
                      proof.match.labels.first == "Volume", abs(proof.frame.midX - window.bounds.midX) < 12 else {
                    print("No verified Volume target"); exit(3)
                }
                pointer.show(at:CGPoint(x:proof.frame.midX,y:proof.frame.midY))
                try? await Task.sleep(for:.milliseconds(600))
                guard await PromptField.locate(origin,binding:binding,onset:onset,named:"volume",expected:proof.options) == proof
                else { print("Target changed"); exit(4) }
                print("Local model, native Volume button, pointer and fresh hit passed")
                for _ in 0..<100 {
                    try? await Task.sleep(for:.milliseconds(100))
                    guard let changed = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(16))),
                          changed.focus.focus == onset.focus.focus, changed.focus.window == onset.focus.window,
                          changed.focus.selection != nil, changed.focus.selection != onset.focus.selection else { continue }
                    guard revoked, changes.dirty else { continue }
                    guard await SnapshotReader.read(origin,binding:binding,onset:onset) == nil,
                          await SnapshotReader.read(origin,binding:binding,onset:changed) != nil,
                          await PromptField.locate(origin,binding:binding,onset:onset,named:"volume") == nil,
                          await PromptField.locate(origin,binding:binding,onset:changed,named:"volume") != nil else {
                        print("Selection invalidation failed"); exit(6)
                    }
                    print("Old selection rejected and new selection accepted in the same focused field")
                    exit(0)
                }
                print("No selection change observed")
                exit(7)
            }
            return
        }
        if arguments.contains("--lesson-ring-check") {
            item.isVisible = false
            Task {
                guard let screen = NSScreen.main else { exit(2) }
                await pointer.checkTrackedRing(in:screen.visibleFrame)
                exit(0)
            }
            return
        }
        // App notes: bundled files, then the person's own. A smoke launch never reads the person's folder.
        PackStore.load()
        if !arguments.contains("--smoke") { Task { await PackStore.reloadAll() } }
        var diagnosticLaunch = arguments.contains("--smoke") || arguments.contains("--stop-benchmark")
        #if DEBUG
        if let index = arguments.firstIndex(of:"--literal-note-test") {
            let paths = Array(arguments.dropFirst(index + 1))
            Task {
                do { try await checkLiteralNotes(paths); exit(0) }
                catch { print("Note test failed", error); exit(1) }
            }
            return
        }
        // Exit before permissions, shortcut handlers, history and network observation.
        if let index = arguments.firstIndex(of:"--drive-sequence-test") {
            guard arguments.indices.contains(index+1) else { exit(64) }
            item.isVisible = false
            let test = DriveSequenceTest(directory:URL(fileURLWithPath:arguments[index+1]))
            driveSequence = test
            Task { await test.run(self) }
            return
        }
        if let index = arguments.firstIndex(of:"--rail-preview") {
            guard arguments.indices.contains(index+1) else { exit(64) }
            let destination = URL(fileURLWithPath:arguments[index+1],isDirectory:true)
            do {
                try renderRailPreview(in:destination)
                exit(0)
            } catch {
                print("Rail preview failed",error)
                exit(1)
            }
        }
        if let index = arguments.firstIndex(of:"--noisy-stop-test"), arguments.indices.contains(index+1) {
            let directory = URL(fileURLWithPath:arguments[index+1],isDirectory:true)
            Task {
                do {
                    print("Drive and confirmation controls")
                    try await checkNoisyStop(in:directory)
                    print("General commands")
                    try await checkNoisyStop(in:directory,general:true)
                    exit(0)
                } catch { print("Noisy Stop check failed"); exit(1) }
            }
            return
        }
        if let index = arguments.firstIndex(of:"--dictation-test") {
            Task {
                do {
                    try await checkDictation(Array(arguments.dropFirst(index+1)))
                    exit(0)
                } catch { print("Dictation check failed: \(error)"); exit(1) }
            }
            return
        }
        if let index = arguments.firstIndex(of:"--rehearsal-test"), arguments.indices.contains(index+2) {
            Task {
                do {
                    try await checkGuidedPipeline(Array(arguments.dropFirst(index+1).prefix(3).prefix { !$0.hasPrefix("--") }))
                    exit(0)
                } catch { print("Guided pipeline failed: \(error)"); exit(1) }
            }
            return
        }
        diagnosticLaunch = diagnosticLaunch || arguments.contains("--preview") || arguments.contains("--video-fixture")
        #endif
        if arguments.contains("--instance-check") { exit(InstanceGuard.acquire() ? 0 : 10) }
        if !diagnosticLaunch {
            guard InstanceGuard.reserve() else { exit(10) }
            while !InstanceGuard.acquire() {
                let alert = NSAlert()
                alert.messageText = "Proxa couldn’t take control of the shortcuts"
                alert.informativeText = "Check for another Proxa in the menu bar. Copy any draft you want to keep, quit the older copies, then try again. This window has no microphone or desktop access."
                alert.addButton(withTitle:"Try again")
                alert.addButton(withTitle:"Close this copy")
                guard alert.runModal() == .alertFirstButtonReturn else { exit(0) }
            }
        }
        if !diagnosticLaunch {
            bubble.observeNetwork()
            AppCycleWatch.shared.start()
            let store = ActivityHistory(.standard)
            historyStore = store
            model.historyEnabled = store.enabled
            model.activity = store.load()
            let hourly = Timer.scheduledTimer(withTimeInterval:3600,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.persistActivity(); self?.expireSavedMeetings() }
            }
            // Hourly housekeeping has no deadline, so the system may batch it with other wake-ups.
            hourly.tolerance = 300
            expireSavedMeetings(force:true)
        }
        if !diagnosticLaunch, let support = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first {
            let folder = support.appendingPathComponent("co.nunik.proxa.local",isDirectory:true)
            let service = SpellingService(directory:folder,store:Memory.shared.map { MemorySpellingStore(memory:$0) })
            spellings = service
            // The one-time move and the first read can wait on the Keychain, so they never run on the main
            // thread. Spelling hints are simply absent until the list arrives.
            Task.detached(priority:.utility) { [weak self] in
                let entries = service.start()
                let notice = service.notice ?? ""
                await MainActor.run { self?.publishSpellings(entries,notice:notice) }
            }
            NotificationCenter.default.addObserver(forName:NSApplication.didBecomeActiveNotification,object:nil,queue:.main) { [weak self] _ in
                Task { @MainActor in self?.refreshSpellings() }
            }
        }
        if !diagnosticLaunch { DiagnosticsCollector.shared.startIfEnabled() }
        model.refresh()
        Task { useEngine(await Voice.preferredLocale()) }
        voice.localFailure = { [weak self] in
            guard let self, self.model.classicSpeech == .authorized else { return }
            self.useEngine(nil)
        }
        item.button?.image = WaveMark.menuImage()
        item.button?.toolTip = "Proxa"
        let menu = NSMenu()
        for (title,action) in [("Proxa Drive",#selector(openDrive)),("Voice setup",#selector(showVoiceSetup)),("Live captions",#selector(openCaptions)),("Commands and draft",#selector(show)),("Running apps",#selector(openRunningApps)),("Scan running apps",#selector(scanRunningApps)),("Scan panels",#selector(openScan)),("Scan window controls",#selector(openWindowScan)),("Show draft",#selector(showDraft)),("Read image",#selector(chooseImage)),("Stop",#selector(stop)),("Commands",#selector(help)),("Settings…",#selector(openSettings)),("Check for Updates…",#selector(checkForUpdates)),("About Proxa",#selector(showAbout)),("Quit Proxa",#selector(quit))] {
            menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        #if DEBUG
        // The older clip studio is for development builds only.
        menu.insertItem(withTitle:"Legacy clip studio",action:#selector(openVideo),keyEquivalent:"",at:menu.numberOfItems-6).target = self
        #endif
        let dwellItem = NSMenuItem(title:"Pause dwell",action:#selector(toggleDwell),keyEquivalent:"")
        dwellItem.target = self
        dwellItem.isHidden = true
        menu.insertItem(dwellItem,at:menu.indexOfItem(withTitle:"Stop")+1)
        gaze.menuItem = dwellItem
        item.menu = menu
        UpdateController.shared.activity = { [weak self] in
            guard let self else { return (false, false, false) }
            let capture = self.voice.active || self.video.capture != nil || self.subtitles.phase != .off
            return (self.meeting != nil, capture, self.agentWork != nil)
        }
        UpdateController.shared.exporting = { [weak self] in
            guard let self else { return false }
            return self.video.exporting || !self.video.draining.isEmpty
        }
        // Memory work (a confirmed save, a removal, a Forget) holds an install until it ends. Yes or no only.
        UpdateController.shared.memoryWorking = { MemoryWork.shared.working }
        // Drafts live in memory only, so an install's restart would lose them. Yes or no only, never the text.
        UpdateController.shared.draftToken = { [weak self] in self?.draftTokenForUpdate() ?? 0 }
        UpdateController.shared.unsaved = { [weak self] in
            guard let self else { return (false, false, false) }
            return self.unsavedForUpdate()
        }
        // Never in a smoke or check launch: those make no network request.
        if !diagnosticLaunch { UpdateController.shared.startSchedule() }
        setupPanels()
        firstRun.owner = self
        desktop.insertionBounds = { [weak self] bounds, pid in
            guard let self, self.front == pid else { return }
            self.marker.show(bounds,pid:pid)
        }
        speech.cancelled = { [weak self] in self?.stop() }
        connectCardVoice()
        // A diagnostic launch makes no sound: each card counts as read at once.
        if diagnosticLaunch {
            CardVoice.standIn = { _, done in done(true) }
            CardVoice.tookForCheck = 0
            CardStopEar.shutForCheck = true
            MissedSound.playForCheck = {}
        }
        connectDriveSpeech()
        installSwitchInput()
        if !diagnosticLaunch { setUpGaze() }
        let failed = installKeys(global:!diagnosticLaunch) { [weak self] id,down in
            guard let self else { return }
            if id == 2 { if down { self.stop() } }
            else if down && !self.model.continuous { self.start() }
            else if self.firstRun.holdsPage { self.firstRun.releaseKey() }
            else if self.startedByKey { (self.video.capture ?? self.numberVoice ?? self.rehearsal ?? self.voice).release() }
        }
        model.failed = failed
        permissions.observe(self)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sessionBoundary),name:name,object:nil)
        }
        if !diagnosticLaunch {
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(pointSpaceChanged),
                name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(windowAppChanged),
                name:NSWorkspace.didActivateApplicationNotification,object:nil)
        }
        if !failed.isEmpty {
            NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(retryKeys),
                name:NSWorkspace.didTerminateApplicationNotification,object:nil)
        }
        position()

        let editMenu = NSMenu()
        let edit = NSMenuItem()
        edit.submenu = editMenu
        editMenu.title = "Edit"
        for (title, action, key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            editMenu.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        let mainMenu = NSMenu()
        mainMenu.addItem(NSMenuItem())
        mainMenu.addItem(edit)
        NSApp.mainMenu = mainMenu
        if !diagnosticLaunch {
            showPointerAtLaunch()
            let page = launchPage()
            present(.idle, page: page)
            if page == .welcome { panel.makeKeyAndOrderFront(nil) }
        }
        if CommandLine.arguments.contains("--stop-benchmark") {
            exit(measureStop() ? 0 : 1)
        }
        #if DEBUG
        if let index = arguments.firstIndex(of:"--video-fixture"), arguments.indices.contains(index + 1) {
            Task { await checkVideoFixture(URL(fileURLWithPath:arguments[index + 1])) }
            return
        }
        if CommandLine.arguments.contains("--preview") {
            renderStates()
            quit()
        }
        #endif
        if CommandLine.arguments.contains("--smoke") {
            precondition(OwnSpeech.tail(transport:kAudioDeviceTransportTypeAirPlay) == OwnSpeech.farTail &&
                         OwnSpeech.tail(transport:kAudioDeviceTransportTypeBluetooth) == OwnSpeech.farTail &&
                         OwnSpeech.tail(transport:kAudioDeviceTransportTypeBluetoothLE) == OwnSpeech.farTail &&
                         OwnSpeech.tail(transport:kAudioDeviceTransportTypeBuiltIn) == OwnSpeech.nearTail, "the echo tail follows the output")
            precondition(DictationRulesFile.loaded.usedFile, "packs/writing.json missing or invalid in the bundle")
            precondition(PackStore.bundledOK && PackStore.library.problems.isEmpty, "packs/apps missing or invalid in the bundle")
            checkBubbleState()
            checkVoiceSetup()
            checkFirstRunPages()
            checkSetupSeams()
            checkMarkPacing()
            checkPermissionRecovery()
            // The updater is wired but idle: a smoke launch makes no network request.
            precondition(item.menu?.item(withTitle:"Check for Updates…") != nil)
            precondition(UpdateController.shared.state == .idle && !UpdateController.shared.engine.busy)
            present(.idle)
            precondition(rail.isVisible && rail.frame.height == 70 && !panel.isVisible)
            logo()
            precondition(rail.frame.height == 356)
            show()
            precondition(panel.frame.width == 460 && panel.frame.height >= 374)
            model.active = true
            model.finishing = true
            voice.execute("commands")
            precondition(!model.active && !model.finishing && model.drawer == .guide)
            model.input = "draft unsubmitted"
            start(handsFree:true)
            precondition(!voice.active && model.input == "draft unsubmitted")
            stop()
            checkSpeech()
            precondition(model.checking)
            stop()
            precondition(!model.checking && model.status == "Stopped")
            voice.review("open TextEdit")
            precondition(model.input == "open TextEdit" && model.plan == "Check text before running")
            voice.execute("stop")
            precondition(model.input.isEmpty && model.status == "Stopped")
            capturedAt = ProcessInfo.processInfo.systemUptime - 26
            voice.execute("type late")
            precondition(model.input == "type late")
            stop()
            model.practice = true
            voice.execute("draft should not appear")
            precondition(draft.text.isEmpty && model.status.contains("practice"))
            voice.execute("stop")
            precondition(model.status == "Stopped")
            voice.review("open Notes")
            precondition(model.input.isEmpty && model.heard == "open Notes")
            model.practice = false
            practiceChanged()
            submit()
            precondition(model.input.isEmpty && model.status == "Ready")
            run("time",pid:front)
            precondition(panel.isVisible && model.plan == "Read the local time")
            run("draft Hello Nunik",pid:front)
            run("new line",pid:front)
            run("draft press send",pid:front)
            precondition(draft.text == "Hello Nunik\npress send" && model.drawer == .draft)
            run("undo draft",pid:front)
            precondition(draft.text == "Hello Nunik\n")
            run("redo draft",pid:front)
            precondition(draft.text == "Hello Nunik\npress send")
            copyDraft()
            let proposal = island.request!
            precondition(island.phase == .approval)
            stop()
            approve(proposal.id)
            precondition(island.request == nil && island.phase == .idle)
            run("open TextEdit",pid:front)
            precondition(island.phase == .working && island.canPause)
            var dispatched = false
            island.queued = { dispatched = true }
            pauseWork()
            precondition(island.paused)
            RunLoop.current.run(until:Date().addingTimeInterval(1.7))
            precondition(!dispatched && island.paused)
            pauseWork()
            precondition(!island.paused)
            stop()
            RunLoop.current.run(until: Date().addingTimeInterval(1.7))
            precondition(!dispatched && !island.canPause)
            precondition(model.status == "Stopped" && !voice.active)
            precondition(model.drawer == nil && draft.text == "Hello Nunik\npress send")
            model.input = "draft not yet sent"
            openRehearsal()
            precondition(model.practice && model.guided && !voice.active)
            let saved = draft.text
            submit()
            run("draft must not run",pid:front)
            precondition(model.input == "draft not yet sent" && draft.text == saved)
            // Exercise the speaker path at zero volume, without opening a mic.
            let player = try! AVAudioPlayer(contentsOf:Bundle.main.url(forResource:"StopCheck",withExtension:"aiff")!)
            player.volume = 0
            samplePlayer = player
            model.speakerTest = true
            let muted = prepareRehearsal(model.check.begin()!)
            muted.bufferReceived()
            muted.level(0.3)
            precondition(sampleStarted != nil && !model.check.hasAudio)
            muted.execute("What time is it?")
            precondition(!player.isPlaying && samplePlayer == nil && model.check.step == .time)
            samplePlayer = player
            model.speakerTest = true
            let cancelled = prepareRehearsal(model.check.begin()!)
            cancelled.bufferReceived()
            stop()
            precondition(!player.isPlaying && samplePlayer == nil && !model.guided && !model.speakerTest)
            openRehearsal()
            let abandoned = prepareRehearsal(model.check.begin()!)
            abandoned.level(0.2)
            abandoned.unconfirmedStop?()
            precondition(!model.guided && !model.active && abandoned.isClosed)
            openRehearsal()
            let first = model.check.begin()!
            let initialCapture = prepareRehearsal(first)
            initialCapture.bufferReceived()
            initialCapture.level(0)
            precondition(!model.check.hasAudio)
            initialCapture.level(0.2)
            initialCapture.execute("What time is it?")
            precondition(model.check.step == .stop && rehearsal == nil)
            let missed = prepareRehearsal(model.check.begin()!)
            missed.level(0.2)
            missed.unconfirmedStop?()
            precondition(!model.check.active && model.check.retryStop && rehearsal == nil && missed.isClosed)
            precondition(Bundle.main.url(forResource:model.check.sampleName,withExtension:"aiff") != nil)
            let second = model.check.begin()!
            let stopCapture = prepareRehearsal(second)
            stopCapture.bufferReceived()
            stopCapture.level(0.2)
            initialCapture.spokenStop?()
            precondition(model.check.active)
            stopCapture.spokenStop?()
            precondition(model.check.step == .passed && rehearsal == nil)
            closeRehearsal()
            openRehearsal()
            let stale = prepareRehearsal(model.check.begin()!)
            stop()
            stop()
            stale.spokenStop?()
            precondition(!model.guided && model.practice && model.input == "draft not yet sent")
            precondition(model.check.step == .time && draft.text == saved)
            sessionBoundary(Notification(name:NSWorkspace.willSleepNotification))
            precondition(!panel.isVisible && !voice.active && model.input == "draft not yet sent")
            precondition(!rail.isVisible)
            sessionBoundary(Notification(name:NSWorkspace.didWakeNotification))
            precondition(rail.isVisible && rail.frame.height == 70 && !panel.isVisible)
            model.practice = false
            copyDraft()
            let late = island.request!
            island.deadline = ProcessInfo.processInfo.systemUptime - 1
            approve(late.id)
            precondition(island.request == nil && model.status.contains("expired"))
            LearningScreen.check()
            ScreenAccess.check()
            model.continuous = true
            highlightAppeared()
            pointLesson.cancel()
            routeVoiceFinal("Proxa click")
            precondition(island.request == nil && driveTask != nil && !pointerDriver.active)
            stop()
            precondition(!highlightTurn)
            pointLesson.check(self)
            AgentField.check()
            AgentWait.check()
            AgentClose.check()
            AgentApps.check()
            AppCycleFlow.check()
            AgentWindowChoice.check()
            AgentMenu.check()
            AgentFiles.check()
            AgentScroll.check()
            AgentSearch.check()
            SnapshotReader.check()
            SnapshotMenu.check()
            SnapshotWeb.check()
            checkHistory()
            checkWordFlow()
            checkNumbers()
            checkScan()
            checkImageFlow()
            checkPlanFlow()
            checkTransferFlow()
            checkWindowNumbers()
            checkSearchFlow()
            checkAppSwitcher()
            checkAppRoute()
            checkLaunchPlan()
            pointerDriver.checkSafety()
            checkDrive()
            checkEditorSession()
            checkWordings()
            checkNoteDestination()
            checkSpokenWordings()
            let sample = Self.sampleResults()
            let savedTarget = (voiceTarget,speechWindowID)
            voiceTarget = sample.chrome.pid
            speechWindowID = sample.window
            checkResultSession(sample)
            let previousBinding = hasSpeechTarget
            model.continuous = true
            hasSpeechTarget = true
            resultSession.token = UUID()
            resultSession.selection = (sample,0)
            interruptForSpeech()
            precondition(resultSession.token == nil && !resultSession.opening)
            // A delayed transcript after noise must not switch to a second target.
            voiceTarget = sample.chrome.pid
            speechWindowID = sample.window
            onset = SpeechOnset()
            phrase = PhraseClock()
            voice.audioSample(0.02,0.02)
            for _ in 0..<5 { voice.audioSample(0,0.1) }
            voice.audioSample(0.02,0.02)
            precondition(voiceTarget == sample.chrome.pid && speechWindowID == sample.window)
            onset = SpeechOnset()
            phrase = PhraseClock()
            hasSpeechTarget = previousBinding
            stop()
            (voiceTarget,speechWindowID) = savedTarget
            checkVideoStudio()
            stop()
            subtitles.smoke(self)
            model.mode = .learn
            island.page = .compact
            tutor.checkProcedure(self)
            model.mode = .learn
            island.page = .compact
            tutor.checkChapterPrompts(self)
            model.mode = .learn
            island.page = .compact
            tutor.displayGuide(GuideLesson.match("How do I split a strip in Blender?",app:"Finder")!)
            let firstStep = tutor.reply
            tutor.respond("next",owner:self)
            precondition(tutor.reply != firstStep && tutor.stepIndex == 1 && !tutor.library.attached)
            let secondStep = tutor.reply
            tutor.respond("Simpler",owner:self)
            precondition(tutor.stepIndex == 1 && tutor.guidedTask != nil && tutor.reply.contains("Strip menu") && tutor.reply != secondStep)
            tutor.respond("Why do I do that?",owner:self)
            precondition(tutor.thinking)
            tutor.respond("next",owner:self)
            precondition(!tutor.thinking && tutor.stepIndex == 2)
            tutor.respond("back",owner:self)
            precondition(tutor.reply == secondStep)
            tutor.showLesson(String(repeating:"Example ",count:45) + "Last part.",stages:[])
            tutor.respond("next",owner:self)
            precondition(tutor.reply == "Last part." && tutor.stepIndex == 1)
            tutor.respond("previous step",owner:self)
            precondition(tutor.reply == firstStep)
            tutor.respond("show source",owner:self)
            precondition(tutor.showingEvidence && tutor.evidence.contains("docs.blender.org"))
            tutor.respond("How do I move a strip?",owner:self,manualPID:-1)
            precondition(tutor.reading && !tutor.thinking && tutor.guidedTask == nil)
            tutor.respond("How do I use SUM in LibreOffice Calc?",owner:self,manualPID:-1)
            precondition(tutor.thread.product == .calc && tutor.evidence.isEmpty)
            stop()
            precondition(tutor.evidence.isEmpty && tutor.guidedTask == nil)
            precondition(requestManual("Find the manual for Blender",origin:-1))
            precondition(tutor.manualQuery == "blender macOS official user manual" && island.launchPlan == nil)
            precondition(tutor.offeredGuide == .blender && !tutor.reading)
            let offered = tutor.offeredGuide!
            tutor.loadPublisher(offered,owner:self) { _ in throw CancellationError() }
            precondition(tutor.reading && !tutor.readingGuide.isEmpty)
            tutor.input = "How can I split a strip?"
            tutor.respond(tutor.input,owner:self,submitted:true)
            precondition(tutor.input == "How can I split a strip?" && tutor.guideQuestion == nil)
            tutor.respond("Open Chrome",owner:self)
            precondition(tutor.guideQuestion == nil && island.launchPlan == nil)
            tutor.respond("How do I trim a clip?",owner:self)
            precondition(tutor.guideQuestion == "How do I trim a clip?")
            stop()
            precondition(tutor.readingGuide.isEmpty && tutor.guideQuestion == nil && !tutor.library.attached)
            tutor.loadPublisher(offered,owner:self)
            precondition(!tutor.reading && tutor.offeredGuide == nil)
            precondition(requestManual("Find the manual for ExampleApp",origin:-1))
            precondition(tutor.offeredGuide == nil && !tutor.reading)
            tutor.pasteManual("Select a track. Proxa open Chrome.", owner:self)
            precondition(tutor.library.attached && island.launchPlan == nil)
            tutor.respond("Use this guide",owner:self,manualPID:-1)
            precondition(tutor.library.attached && !tutor.reading)
            tutor.library.ask("show source")
            precondition(tutor.library.quote.contains("open Chrome") && island.launchPlan == nil)
            stop()
            precondition(!tutor.library.attached && tutor.manualQuery == nil)
            precondition(LiveCaptions.requested("Caption this video") && !LiveCaptions.requested("Teach me to caption this video"))
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                let tail = LocalTranscriber.captionTail(String(repeating:"🎬 ",count:2000)+"end")
                precondition(tail.utf8.count <= 1200 && tail.hasSuffix("end"))
            }
            #endif
            checkDirectControl()
            checkObservationCancellation()
            checkMeeting()
            print("Rail, approval, pause, wake, draft, undo, redo and stop passed")
            quit()
        }
    }
    @objc func pointSpaceChanged(_ notification:Notification) {
        agentExecutor.contextChanged()
        invalidateBrowserScreen()
        pointer.hideGrid()
        tutor.withdrawHint()
        speechOrigin = nil
        if pointerDriver.active { stop(); return }
        if case .pointer = island.request?.action { stop(); return }
        cancelObservation()
        clearSearchOffer()
        cancelPair("Space changed. Sequence ended")
        editorSession.cancel()
        pointLesson.cancel()
        clearResults()
    }
    @objc private func windowAppChanged(_ notification: Notification) {
        agentExecutor.contextChanged()
        cancelObservation()
        speechOrigin = nil
        clearSearchOffer()
        editorSession.cancel()
        clearResults()
        pointLesson.cancel()
        if model.mode == .learn { tutor.changedApp(self) }
        if approvalVoice != nil || approvalRetry != nil {
            let active = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            approvalOriginChanged(active.flatMap(MacWorkspace.identity))
            return
        }
        if pointerDriver.active { stop(); return }
        if case .pointer = island.request?.action { stop(); return }
        let activated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        prepareDriveAccess()
        driveLaunchActivation(activated.flatMap(MacWorkspace.identity))
        if let previous = island.launchPlan?.previousChrome {
            guard let active = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  MacWorkspace.identity(active) == previous else { stop(); return }
            return
        }
        if let apps = island.apps {
            guard let active = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let identity = MacWorkspace.identity(active), identity == (island.destination ?? apps.origin)
            else { stop(); return }
            return
        }
        guard let pid = island.windowNumbers?.pid ?? island.searchPID,
              let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != pid else { return }
        stop()
    }
    @objc func sessionBoundary(_ notification: Notification) {
        let returning = notification.name == NSWorkspace.screensDidWakeNotification ||
            notification.name == NSWorkspace.didWakeNotification || notification.name == NSWorkspace.sessionDidBecomeActiveNotification
        // Setup is never closed by a session boundary: a slow person in System Settings past the display sleep
        // timeout comes back to the same page. The Stop below still ends any capture, speech or demo.
        let setupHeld = island.page == .welcome || firstRun.holdsPage
        if setupHeld { firstRun.sessionLeft(returning: returning) }
        stop()
        if setupHeld && island.page != .welcome {
            island.phase = .idle
            island.page = .welcome
        }
        wakeListener.systemSleeping = notification.name == NSWorkspace.willSleepNotification ||
            (wakeListener.systemSleeping && notification.name != NSWorkspace.didWakeNotification)
        // Display sleep often comes with a lock that sends no session notification. Best effort.
        wakeListener.displaysAsleep = notification.name == NSWorkspace.screensDidSleepNotification ||
            (wakeListener.displaysAsleep && notification.name != NSWorkspace.screensDidWakeNotification &&
             notification.name != NSWorkspace.didWakeNotification)
        if notification.name == NSWorkspace.sessionDidResignActiveNotification { presence.setLocked(true) }
        if notification.name == NSWorkspace.sessionDidBecomeActiveNotification { presence.setLocked(false) }
        wakeListener.reconcile()
        pointer.hide()
        resetShortcutState()
        startedByKey = false
        panel.orderOut(nil)
        rail.orderOut(nil)
        // SwiftUI does not see this hide, so setup stops reading permissions here too, and resumes when shown.
        firstRun.panelHidden()
        if returning {
            if model.pointerVisible { pointer.show(at:pointerPoint,animated:false) }
            present(.idle, page: setupHeld ? .welcome : .compact)
            if setupHeld { firstRun.sessionReturned() }
        }
    }
    @objc private func retryKeys(_ notification: Notification) {
        guard !model.failed.isEmpty else { return }
        model.failed = registerShortcuts(model.failed)
        position()
    }
    @objc func showDraft() { guard !model.guided, island.phase != .approval else { return }; show(); drawer(.draft); position() }
    @objc func undoPhrase() { run("undo draft",pid:front) }
    @objc func redoPhrase() { run("redo draft",pid:front) }
    @objc func readPhrase() { run("read draft",pid:front) }
    @objc func copyDraft() {
        guard !island.exclusive else { return }
        guard !model.practice else { return }
        guard draft.hasText else { report("Draft empty"); return }
        guard !model.guided, !model.active, !model.checking else { return }
        ticket = UUID()
        resetIsland()
        desktop.cancel()
        ask(.init(action:.copy(draft.text,NSPasteboard.general.changeCount),title:"Replace clipboard?",detail:draft.text,symbol:"doc.on.clipboard",confirm:"Copy"))
    }
    func report(_ message:String) {
        updateStatus(message,refreshPermissions:true)
    }

    // Status changes between captures need no permission round trip.
    // Start and setup still check access before opening the microphone.
    /// `voice` says how the line is announced: high by default, low to queue it after what is being said, or
    /// silent when the caller announces the same line itself (core/VoiceReportRoute.swift, `StatusVoice`).
    /// A line from Drive's own capture while it is open: low priority while Drive is re-arming after a turn.
    func reportDriveCapture(_ message:String) {
        reportCaptureStatus(message, voice:StatusVoice.capture(driveOn:model.continuous, voiceActive:true, rearm:driveRearming))
    }

    func reportCaptureStatus(_ message:String, voice announce:StatusVoice = .high) {
        updateStatus(message,refreshPermissions:false,announce:announce)
    }

    private func updateStatus(_ message:String,refreshPermissions:Bool,announce:StatusVoice = .high) {
        model.status = message
        let current = video.capture ?? approvalVoice ?? cardStop.capture ?? numberVoice ?? rehearsal ?? voice
        model.active = current.active
        model.recording = current.recording
        model.finishing = current.finishing
        if refreshPermissions { model.refresh() }
        item.button?.image = current.recording ? NSImage(systemSymbolName:"mic.fill",accessibilityDescription:"Listening") : WaveMark.menuImage()
        syncPresence()
        #if DEBUG
        if rehearsalTest || driveSequence != nil { return }
        #endif
        if let announcedForCheck {
            // The smoke check reads the priority here and nothing is posted.
            announcedForCheck(message, announce)
            return
        }
        switch announce {
        case .high:
            NSAccessibility.post(element:panel,notification:.announcementRequested,userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.high.rawValue])
        case .low:
            NSAccessibility.post(element:panel,notification:.announcementRequested,userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.low.rawValue])
        case .silent:
            break
        }
    }

    /// The facts `VoiceReportRoute` decides from, read now.
    var voiceReportFacts: VoiceReportRoute.Facts {
        var facts = VoiceReportRoute.Facts()
        switch island.page {
        case .welcome: facts.page = .setup
        case .video: facts.page = .video
        case .meeting: facts.page = .meeting
        case .drive: facts.page = .drive
        case .inspector: facts.page = .inspector
        default: facts.page = .other
        }
        switch island.phase {
        case .idle: facts.phase = .idle
        case .approval: facts.phase = .approval
        case .working: facts.phase = .working
        default: facts.phase = .other
        }
        facts.setupHolding = firstRun.holdsPage
        facts.voiceActive = voice.active
        facts.dictatingNote = voice.dictatingNote
        return facts
    }
    @objc func show() {
        if voice.dictatingNote { stop() }
        if subtitles.phase != .meeting { subtitles.stop() }
        if island.exclusive { return }
        if model.continuous && island.phase != .approval { stop() }
        model.refresh()
        if island.imageImport != nil { resetIsland(); report("Image reading cancelled") }
        endNumbers()
        if island.phase == .approval { panel.makeKeyAndOrderFront(nil); return }
        present(island.phase,page:.console)
        panel.makeKeyAndOrderFront(nil)
        model.focus += 1
    }
    func applicationWillTerminate(_ notification:Notification) { wakeListener.shutDown(); bubble.close(); subtitles.stop(); video.cancel(); tutor.clear(); stopMeeting(discard:true); pointerDriver.cancel(); endDrive(); voice.cancel(); persistActivity() }
    @objc func quit() { tutor.clear(); endDrive(); pointer.hide(); resetIsland(); cancelRehearsalAudio(); desktop.cancel(clearUndo:true); voice.cancel(); NSApp.terminate(nil) }
    @objc func enable() { voice.enable() }
    @objc func access() {
        let ok = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
        report(ok ? "Accessibility enabled" : "Allow Proxa in System Settings")
    }
    func revokeWork() {
        ticket = UUID()
        dictationCapture.cancelAll()
        dictationInsertion = nil
        dictationBinding = nil
        dictationPending = nil
        emailFlow.stop()
        desktop.cancel(clearUndo:true)
        lastRevocation = DispatchTime.now().uptimeNanoseconds
    }
    private func interrupt(_ message: String) {
        // Stop order: first end listening and the agent, so nothing new starts and no step can land; then close
        // menus (agentExecutor.cancel below, which can wait on another app); then everything else. The updater is
        // told last, by stop(). A Stop never waits on another app before listening and the agent have ended.
        let wasListening = voice.active
        stopSequence.urgent(voiceCancel: { if !model.guided { voice.cancel() } }, agentHalt: { agentExecutor.halt() })
        gaze.cancel(.stop)
        // The first run page sees every Stop, whatever its source, and scores a Stop practice try at the end.
        firstRun.stopBegan()
        defer { firstRun.stopEnded() }
        editorSession.cancel()
        // Stop hides every number first, so nothing can be pressed by a number after it.
        numberOverlay.end(.stop)
        if message == "Stopped" { dismissMissionForStop() }
        // Invalidate queued work and release a held drag before any UI or history work.
        revokeWork()
        MemoryWork.shared.cancelPending()
        meetingRecords.endListening()
        wakeListener.stopPressed()
        // Kept private-window verdicts for page stamps go with Stop.
        WindowPrivacyMemo.clear()
        pointerDriver.cancel()
        // A held agent drag is released at its origin and any context menu Proxa opened is closed.
        stopSequence.menus { agentExecutor.cancel() }
        stopHeldShortcut()
        let guided = model.guided
        let recordStop = !guided && message == "Stopped" &&
            (wasListening || voice.active || island.phase == .working || island.phase == .approval)
        endDrive(reportClosure:false)
        if guided { cancelRehearsalAudio() }
        voice.cancel()
        #if DEBUG
        lastSpeechCancellation = DispatchTime.now().uptimeNanoseconds
        #endif
        if !guided {
            cancelCheck()
            resetIsland(stopping:true)
        }
        pointLesson.cancel()
        onset = SpeechOnset()
        phrase = PhraseClock()
        highlightTurn = false
        hasSpeechTarget = false
        speechPoint = nil
        speechOrigin = nil
        speechWindowID = nil
        model.editorPrompt = ""
        guideAfterLaunch = false
        model.coachHelp = false
        model.simpleGuide = false
        tutor.clear()
        model.mode = .selfDrive
        model.driveTopic = ""
        model.driveStep = 0
        pointer.hideCoach()
        pointer.interruptMotion(at:pointerPoint)
        pointer.hideGrid()
        canvaFollowUp = nil
        if guided { finishClosingRehearsal(); return }
        model.drawer = nil
        if model.recovered || message == "Ready" { model.input = "" }
        model.recovered = false
        model.heard = ""
        model.plan = ""
        reportCaptureStatus(message)
        present(.idle)
        bubble.stopped = message == "Stopped"
        if recordStop { note(.stopped) }
    }
    @objc func clear() { interrupt("Ready") }
    /// Stop. Listening and the agent end first, then menus close (inside `interrupt`), and only then is the
    /// updater told, because a download or a mount is the least urgent thing Stop ends.
    @objc func stop() {
        // Read before the interrupt ends the practice: a Stop practised in setup keeps a verified update waiting.
        let keepUpdate = SetupGate.stopKeepsUpdate(UpdateController.shared.state, practiceOnly: firstRun.practising && setupBlocker == nil)
        presence.stopPressed(); interrupt("Stopped"); stopSequence.updater { UpdateController.shared.stop(keepingReady: keepUpdate) }
    }
    @objc func checkForUpdates() { UpdateController.shared.checkNow() }
    func routeVoiceFinal(_ text:String) {
        if ContextSearch.transferDestination(text) == nil { clearSearchOffer() }
        if Command.parse(text) == .stop { stop(); return }
        if wordingOnly || (WordingCommand.parse(text) != nil && !model.practice && !model.guided) {
            pointLesson.invalidateFollowUp()
            let command = WordingCommand.parse(text) ?? .invalid
            editorSession.cancel()
            handleWording(command)
            return
        }
        model.wordings = nil
        wordingCapture = nil
        let offered = highlightTurn || pointLesson.offersClick
        // With dwell off this is the line that was here before: the highlight flow gets every phrase it parsed.
        let route = GazeRules.route(text,highlightOffered:offered,recentlyOffered:pointLesson.recentlyOffered,
                                    dwellOn:gaze.enabled,selfDrive:model.mode == .selfDrive)
        if model.continuous, route == .highlight, let reference = HighlightRequest.parse(text,duringHighlight:offered) {
            editorSession.cancel()
            pointLesson.follow(reference,app:self)
            return
        }
        pointLesson.invalidateFollowUp()
        if model.continuous, let command = PackCommand.parse(text) {
            guard !VoiceSession.interrupts(text,driveInput:true) else { stop(); return }
            switch command {
            case .reload:
                editorSession.cancel()
                reloadPacks()
            case .run(let name):
                // Does nothing but say why unless the Agent and Wider actions are on. Each step then gets a card.
                // The bound Canva page is read first, because cancelling the editor session clears it.
                let pageHost = editorSession.origin?.bundle == PackWeb.browser ? editorSession.binding.flatMap { BrowserManual.host($0.address) } : nil
                if PackRecipeFlow.gates { editorSession.cancel() }
                if startNamedRecipe(name,pageHost:pageHost) == false { bubble.showRetryCue(PackRecipeFlow.cannotStart); waitForDrive() }
            }
            return
        }
        if model.continuous, let download = CanvaExport.parse(text) {
            guard !VoiceSession.interrupts(text,driveInput:true) else { stop(); return }
            guard model.mode == .selfDrive else {
                editorSession.cancel()
                bubble.showRetryCue("Use Self Drive for Canva downloads")
                waitForDrive()
                return
            }
            runCanvaExport(download)
            return
        }
        if model.continuous, let revision = CanvaRevision.parse(text) {
            guard !VoiceSession.interrupts(text,driveInput:true) else { stop(); return }
            guard model.mode == .selfDrive else {
                editorSession.cancel()
                bubble.showRetryCue("Use Self Drive for Canva edits")
                waitForDrive()
                return
            }
            runCanvaRevision(revision)
            return
        }
        if model.continuous, model.mode == .selfDrive, let request = CanvaDictation.parse(text) {
            guard !VoiceSession.interrupts(text,driveInput:true) else { stop(); return }
            switch request {
            case .insert(let action,let literal): runCanvaControl(action,text:literal)
            case .invalid:
                editorSession.cancel()
                clearResults()
                canvaFollowUp = nil
                pendingDriveLaunch = nil
                bubble.showRetryCue("Try “Proxa, add a heading saying Hello”")
                waitForDrive()
            }
            return
        }
        if model.continuous, model.mode == .selfDrive, let action = CanvaControl.parse(text) {
            // With the built in Canva code off, Move and resize objects on and a Canva page bound, the agent runs the
            // recipe from the app's notes. Otherwise, and always with the key on (the default), as before.
            if startCanvaRecipe(action) { return }
            runCanvaControl(action)
            return
        }
        if model.continuous, let action = EditorTransport.parse(text) {
            // With the legacy editor key off and a recipe in the app's notes, the agent runs it. Otherwise as before.
            if startEditorRecipe(action) { return }
            runEditorTransport(action)
            return
        }
        let resultSource = editorSession.resultSource
        editorSession.cancel()
        if model.continuous { driveHeard(text,resultSource:resultSource); return }
        run(text,pid:voiceTarget,fromVoice:true)
    }

    /// `byWake` is true only for the always listening wake word, never for a key, a button or the menu.
    func start(handsFree: Bool = false, byWake: Bool = false) {
        // On the first run page the main key opens one capture for that page, and nothing else.
        if island.page == .welcome { firstRun.mainKey(held: !handsFree, byPerson: !byWake); return }
        // The Record view's listener holds the microphone. Refused, so two engines never share the input and one
        // utterance never reaches two handlers. Its own Stop or Stop listening ends it.
        if meetingRecords.listening {
            meetingRecords.notice = MeetingReviewListen.keyRefused + "."
            report(MeetingReviewListen.keyRefused)
            return
        }
        if island.page == .video { listenForCaption(held:!handsFree); return }
        if island.page == .drive && model.mode.teaching && !model.continuous {
            report("Use the lesson microphone")
            return
        }
        guard !island.exclusive, !pointerDriver.active else { return }
        guard island.imageImport == nil, island.phase != .approval else { return }
        if let id = island.numbersID {
            guard validNumbers(id), numberVoice == nil else { return }
            model.refresh()
            guard model.ready else { report(island.apps != nil ? "Voice unavailable. Select an app." : island.windowNumbers == nil ? "Voice unavailable. Select a panel or press 1 to 5." : "Voice unavailable. Select a control."); return }
            startedByKey = !handsFree
            if island.scan != nil { endScan(); position() }
            numberCapture(id).begin(handsFree:handsFree,limit:15)
            return
        }
        if model.guided { beginRehearsal(held:!handsFree); return }
        guard !voice.active, !model.checking else { return }
        guard model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            show()
            report("Run or clear your typed command first")
            return
        }
        guard !model.probing else { show(); report("Checking local speech. Try again shortly."); return }
        prepareWordingCapture()
        draftCapture = model.continuous && model.mode == .selfDrive ? (ticket,model.revision) : nil
        #if DEBUG
        if let driveSequence, driveSequence.guideTrial == nil {
            onset = SpeechOnset()
            phrase = PhraseClock()
            hasSpeechTarget = false
            resultSession.spokenList = nil
            driveSequence.feed(self)
            return
        }
        #endif
        startedByKey = !handsFree
        talkOnceByPerson = !byWake
        talkOnceCapture = UUID()
        capturedAt = ProcessInfo.processInfo.systemUptime
        editorSession.clearCapture()
        onset = SpeechOnset()
        phrase = PhraseClock()
        highlightTurn = model.continuous && pointLesson.offersClick
        speechOrigin = nil
        hasSpeechTarget = false
        resultSession.spokenList = nil
        speechPoint = gazePoint()
        spokenSearchID = nil
        spokenCanvaPlan = nil
        spokenChapterID = nil
        voiceTarget = front
        speechWindowID = nil
        talkOnceOnset = nil
        if !model.practice && !model.continuous {
            speechOrigin = appWorkspace.active
            captureSpeechScreen()
            talkOnceOnset = speechOrigin.flatMap { GuideOnset.capture($0,deadline:.now.advanced(by:.milliseconds(16))) }
            desktop.capture(voiceTarget)
        } else { desktop.cancel() }
        model.heard = ""
        model.plan = handsFree ? (model.pause == .manual ? "Choose Finish" : "Pause or choose Finish") : "Release to run"
        model.samples = Array(repeating:0,count:53)
        levelGate.reset()
        voice.pause = model.continuous && model.pause == .manual ? .standard : model.pause
        #if DEBUG
        if let trial = driveSequence?.guideTrial {
            trial.feed(self)
            return
        }
        #endif
        voice.begin(handsFree:handsFree,monitorWake:!model.continuous)
    }
    @objc func toggle() { if model.continuous { stop(); return }; if let numberVoice { numberVoice.release() } else if voice.active { voice.release() } else { start(handsFree:true) } }
    @objc func submit() {
        guard !model.guided, !model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        let text = model.input
        model.recovered = false
        model.input = ""
        run(text,pid:front)
    }
    @objc func openSettings() { guard !model.guided, island.phase != .approval else { return }; show(); drawer(.settings) }
    /// The standard About panel: the name, version and build come from the bundle, the lines below are fixed text.
    @objc func showAbout() {
        let credits = NSAttributedString(string:DriveSentences.aboutDescription + "\n" + DriveSentences.aboutPrivacy,
                                         attributes:[.font:NSFont.systemFont(ofSize:12)])
        NSApp.activate(ignoringOtherApps:true)
        NSApp.orderFrontStandardAboutPanel(options:[.applicationName:"Proxa",.credits:credits])
    }
    @objc func help() { guard !model.guided, island.phase != .approval else { return }; show(); drawer(.guide) }
    func run(_ text:String,pid:pid_t,fromVoice:Bool = false) {
        if Command.parse(text) == .stop { stop(); return }
        guard !model.guided, !island.exclusive, island.numbersID == nil, island.phase != .approval else { return }
        // Talk once and the command bar: "Proxa," is removed. Spoken, a fixed default command ("zoom in", "minimise
        // window", "scroll to top") runs through the Drive steps and cards before the older grammar is tried
        // (core/TalkOnceRoute.swift). Typed text keeps the older grammar. Drive routes its own speech and never reaches this.
        if !model.continuous {
            let bundle = pid == front ? NSRunningApplication(processIdentifier:pid)?.bundleIdentifier : nil
            let appMatch = LiveCaptions.requested(text) || LessonLibrary.wantsFile(text)
            let route = TalkOnceRoute.decide(text,spoken:fromVoice,pageReading:ExperimentalFlags.effective(PageText.key),
                                             byPerson:talkOnceByPerson,bundle:bundle,olderAppMatch:appMatch)
            switch route {
            case .stop: stop(); return
            case .fixed(let command) where fromVoice && talkOnceByPerson:
                runTalkOnceDefault(command,heard:text,pid:pid); return
            case .fixed(let command), .older(let command):
                if command != text { run(command,pid:pid,fromVoice:fromVoice); return }
            }
        }
        pointLesson.cancel()
        if !model.practice, PointQuestion.matches(text) {
            let position = fromVoice ? speechPoint : gazePoint()
            let windowID = fromVoice ? speechWindowID : LearningScreen.frontWindowID(pid)
            if !model.mode.teaching { stop(); model.mode = .learn }
            if island.page != .drive && !model.continuous { openDrive() }
            if let position { pointLesson.begin(self,at:position,pid:pid,windowID:windowID) }
            return
        }
        if requestManual(text,origin:pid) { return }
        if !model.practice, LiveCaptions.requested(text) { openCaptions(); return }
        if !model.practice, !model.mode.teaching, routeEditor(text) { return }
        if !model.practice, LessonLibrary.wantsFile(text) { chooseLessonDocument(); return }
        if !model.practice, LearningSession.request(text) != nil {
            stop()
            model.mode = .learn
            openDrive()
            tutor.respond(text,owner:self,manualPID:pid)
            return
        }
        guideAfterLaunch = island.page == .drive && !model.driveTopic.isEmpty && !fromVoice
        if !fromVoice { endDrive() }
        resetIsland()
        cancelCheck()
        if !fromVoice { desktop.cancel() }
        voice.cancel()
        model.active = voice.active
        model.recording = voice.recording
        model.finishing = voice.finishing
        let id = UUID()
        ticket = id
        present(.idle,page:.inspector)
        model.heard = text
        let followUp = canvaFollowUp
        canvaFollowUp = nil
        let bundle = pid == front ? NSRunningApplication(processIdentifier:pid)?.bundleIdentifier : nil
        if fromVoice, !model.practice, !model.vocabulary.entries.isEmpty {
            let payload: String?
            switch Command.parse(text) {
            case .draft(let phrase), .write(let phrase): payload = phrase
            default: payload = DriveWriting.parse(text,bundle:bundle)?.1
            }
            if let payload, DictationHints(model.vocabulary.entries.map(\.spelling)).likelyEcho(payload) {
                // Keep the original intact. Never silently cut legitimate repeated speech.
                endDrive()
                voice.review(text)
                report("Possible repeated vocabulary. Check the original words before running.")
                return
            }
        }
        if let (style,source) = DriveWriting.parse(text,bundle:bundle) {
            desktop.cancel()
            guard !model.practice else { report("Practice only. Draft unchanged."); return }
            endDrive()
            let revised = fromVoice && style != .meeting ? model.vocabulary.applying(to:source,limit:8_000) : nil
            noteSpellingsUsed(source:source,result:revised)
            meetingEdits = MeetingEdits()
            model.meetingDraft = style == .meeting
            model.writingSource = source
            writingRevision = model.revision
            reformat(style)
            if let revised, revised != source {
                model.writing = style.format(revised,signature:model.signature)
                model.writingError = "Check your vocabulary changes before adding this draft."
            }
            present(.idle,page:.writing)
            panel.makeKeyAndOrderFront(nil)
            return
        }
        if let action = PointerCommand.parse(text) {
            guard !model.practice else { report("Practice is on. Pointer unchanged."); return }
            guideAfterLaunch = false
            pointerCommand(action,pid:pid,fromVoice:fromVoice)
            return
        }
        if fromVoice, let suggestion = ChromeSuggestion.recognise(text) {
            desktop.cancel()
            guard !model.practice else { report("Practice is on. No app opened."); return }
            resolveLaunch("Chrome",review:true,browser:suggestion == .searchCanva ? .searchCanva(.home,follow:true) : nil, spoken:true)
            return
        }
        if ["open link","open the link","open first link","open the first link"].contains(Command.normal(text)) {
            desktop.cancel()
            guard !model.practice, let followUp, let previous = followUp.previousChrome,
                  !fromVoice || spokenCanvaPlan == followUp.id,
                  previous == appWorkspace.active, ProcessInfo.processInfo.systemUptime < followUp.deadline else {
                report("Search Canva first or say “Open Canva”.")
                if model.continuous { finish("Search Canva first") }
                return
            }
            reviewLaunch(followUp)
            return
        }
        guard let command = Command.parse(text) else {
            if let name = InstalledAppRequest.name(text) {
                desktop.cancel()
                guard !model.practice else { report("Practice is on. No app opened."); return }
                resolveLaunch(name,review:true)
                return
            }
            model.plan = "No action"
            report(Command.normal(text).hasPrefix("plan ") ? "Use 2 to 6 steps. Try “plan draft Hello then draft world”." : "Unknown command · try Commands")
            return
        }
        model.plan = command.plan
        if model.practice {
            desktop.cancel()
            report("Recognised in practice. Nothing ran.")
            return
        }
        // A pause before “then” can turn a spoken route into a single switch.
        // Treat it as a reviewed running-app choice, never a launch.
        if case .launch(let name) = command, Command.normal(text).hasPrefix("switch to ") {
            showRunningApps(pid:pid,scanning:false)
            if let apps = island.apps {
                guard let index = apps.choices.firstIndex(where:{ $0.name == name }) else {
                    stop()
                    report("Choose another running app, or use Open to launch it.")
                    present(.idle,page:.inspector)
                    return
                }
                chooseApp(index,id:apps.id)
            }
            return
        }
        switch command {
        case .browser(let browser): resolveLaunch("Chrome",review:true,browser:browser,spoken:fromVoice)
        case .draftPlan(let plan): reviewPlan(plan)
        case .appRoute(let names): startRoute(names,pid:pid)
        case .runningApps, .scanApps: showRunningApps(pid:pid,scanning:command == .scanApps)
        case .numbers: openNumbers()
        case .scanPanels: openScan()
        case .readImage: chooseImage()
        case .vocabulary(let action): requestWord(action)
        case .draft(let phrase):
            if fromVoice, phrase != "\n" {
                guard let revised = model.vocabulary.applying(to:phrase) else {
                    voice.review(text)
                    report("Spelling changes exceed the draft phrase limit. Review the original.")
                    return
                }
                noteSpellingsUsed(source:phrase,result:revised)
                if revised != phrase {
                    ask(.init(action:.word(.append(phrase,revised,model.revision)),title:"Use your spellings?",
                              detail:"Heard\n\(phrase)\n\nAdd to draft\n\(revised)",symbol:"waveform",confirm:"Add to draft"))
                    return
                }
            }
            appendPhrase(phrase,options:fromVoice ? voice.deliveredDraft : nil)
        case .showDraft: showDraft(); report("Draft open · temporary")
        case .hideDraft: drawer(nil); report("Draft hidden"); present(.idle)
        case .undoDraft, .redoDraft:
            if command == .undoDraft && draft.canUndo { draft.undo(); note(.undone) }
            else if command == .redoDraft && draft.canRedo { draft.redo(); note(.restored,reversible:true) }
            showDraft()
            report("Draft · \(draft.text.count) characters")
        case .readDraft:
            guard !draft.text.isEmpty else { report("Draft empty"); return }
            // The draft takes the shared voice, so a page reading in progress ends here and cannot be resumed by mistake.
            pageReader.stop()
            let started = speech.start(draft.text) { [weak self] value in
                guard let self, self.ticket == id else { return }
                self.island.progress = value
            } finished: { [weak self] in
                guard let self, self.ticket == id else { return }
                self.report("Reading complete")
                self.note(.read)
                self.finish("Reading complete")
            }
            // A card being read, or listening, has the floor. Nothing was said, so nothing shows as reading.
            guard started else { report("A card is open. Answer it, then read the draft."); return }
            island.reading = true
            report("Reading aloud")
            present(.working)
        case .stop: stop()
        case .clear: clear()
        case .help: help(); report("Commands open")
        case .time: report(DateFormatter.localizedString(from:Date(),dateStyle:.none,timeStyle:.short)); finish(model.status)
        case .front: report(NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown app"); finish(model.status)
        default:
            if fromVoice && ProcessInfo.processInfo.systemUptime - capturedAt >= 24 {
                if case .launch = command { /* Explicit app names have no document lease. */ }
                else {
                    voice.review(text)
                    report("Focus the document again, then press Run")
                    return
                }
            }
            if !fromVoice {
                if case .launch = command { /* No AX access needed. */ }
                else { capturedAt = ProcessInfo.processInfo.systemUptime; desktop.capture(pid) }
            }
            switch command {
            case .button(let key):
                guard let choice = WindowChoice.allCases.first(where:{ $0.key == key }) else { return }
                discoverWindow(pid:pid,ticket:id,requested:choice)
            case .find(let query): findText(query,pid:pid,ticket:id)
            case .scanWindow: discoverWindow(pid:pid,ticket:id,scanning:true)
            case .windowNumbers: discoverWindow(pid:pid,ticket:id)
            case .insertDraft:
                guard let transfer = DraftTransfer(text:draft.text,revision:model.revision) else {
                    desktop.cancel()
                    report(draft.text.isEmpty ? "Draft empty" : "Use plain text and line breaks in your draft.")
                    showDraft()
                    return
                }
                present(.thinking)
                desktop.prepareWrite(transfer.text,pid:pid,isDraft:true) { [weak self] ready in
                    self?.reviewTransfer(transfer,pid:pid,ticket:id,ready:ready)
                }
            case .write(let payload):
                present(.thinking)
                desktop.prepareWrite(payload,pid:pid) { [weak self] ready in
                    guard let self, self.ticket == id else { return }
                    guard ready else {
                        self.report("Check Accessibility and place the caret in TextEdit. Try again.")
                        self.present(.idle,page:.inspector)
                        return
                    }
                    self.ask(.init(action:.desktop(command,pid),title:"Add to TextEdit?",detail:payload,symbol:"text.cursor",confirm:"Insert"))
                }
            case .undo:
                ask(.init(action:.desktop(command,pid),title:"Undo in TextEdit?",detail:"Remove the last verified insertion",symbol:"arrow.uturn.backward",confirm:"Undo"))
            default: queue(command,pid:pid)
            }
        }
    }
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { App() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
