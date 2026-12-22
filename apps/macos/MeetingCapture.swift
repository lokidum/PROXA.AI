import CryptoKit
import AVFoundation
import AppKit

/// Local microphone and optional app audio. Neither stream has a command executor.
@MainActor final class MeetingCapture {
    private var engine:AVAudioEngine?
    private var callStop:(() -> Void)?
    private var callHealthy:(() -> Bool)?
    private var channels = MeetingChannels()
    private var cancelSpeech:(() -> Void)?
    private var sink:AudioSink?
    private var timer:Task<Void,Never>?
    private var lastBuffer:TimeInterval = 0
    private var now:TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Which input heard each line of the current captions, for numbering a record. Empty without a call app.
    var channelTags:[MeetingChannel]? { callStop == nil ? nil : channels.channelsInOrder }
    /// When each of those lines was first heard and last revised, in the same order. Nil without a call app,
    /// and then the meeting is one unlabelled stream.
    var lineTimings:[TimedLine]? { callStop == nil ? nil : channels.shown }
    private var lastRouted = ""
    /// Off by default. When on, a final microphone sentence is routed for display and Stop only.
    static var routingEnabled:Bool { UserDefaults.standard.bool(forKey:"proxa.meeting.routing") }

    func start(locale:Locale,source:NSRunningApplication?,firstSound:@escaping @MainActor ()->Void,
               caption:@escaping (String)->Void,
               routed:@escaping @MainActor (MeetingRoute,String)->Void = { _,_ in },
               hardStop:@escaping ()->Void,ended:@escaping (String)->Void) {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {
                ended("Microphone permission required.")
                return
            }
            if let source {
                let call = MeetingAudio()
                callStop = { call.stop() }
                callHealthy = { call.healthy }
                do {
                    try call.start(source,locale:locale,firstSound:firstSound,caption:{ [weak self] text in
                        guard let self else { return }
                        caption(self.channels.update(text,from:.call,at:self.now))
                    },ended:ended)
                } catch {
                    stop()
                    ended("Cannot hear that app. Check audio access and select an active call.")
                    return
                }
            }
            Voice.willOpenMicrophone?()
            let audio = AVAudioEngine()
            let input = audio.inputNode
            let format = input.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { ended("Check your microphone."); return }
            let transcriber = LocalTranscriber(locale:locale,mode:.meetingMic,interruptSegment:{ segment in
                Self.interruptMicrophone(segment,hardStop:hardStop)
            }) { [weak self] text,final,failed in
                if failed { ended("Transcription ended. Check the last caption.") }
                else if Self.requestsStop(text) { hardStop() }
                else {
                    // Display and Stop only. Goals, confirmations and deletes are never connected from here.
                    if final, Self.routingEnabled, let heard = MeetingMicRouting.route(text) {
                        if heard.route == .stop { hardStop(); return }
                        if let self, self.lastRouted != heard.sentence { self.lastRouted = heard.sentence; routed(heard.route,heard.sentence) }
                    }
                    if source != nil, let self { caption(self.channels.update(text,from:.mic,at:self.now)) }
                    else { caption(text) }
                }
            }
            cancelSpeech = { transcriber.cancel() }
            let tap = AudioSink(consume:{ transcriber.append($0) }) { [weak self] _,_ in
                Task { @MainActor in guard let self else { return }; self.lastBuffer = self.now }
            }
            do {
                try tap.install(on:input)
                engine = audio
                sink = tap
                audio.prepare()
                try audio.start()
            } catch { stop(); ended("Could not start the microphone."); return }
            lastBuffer = now
            let deadline = now + 900
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(1)) } catch { return }
                    guard let self else { return }
                    if self.callHealthy?() == false { ended("Call audio disconnected. Check your last captions."); return }
                    if self.now >= deadline { ended("15 minute limit reached."); return }
                    if self.now - self.lastBuffer >= 5 { ended("No microphone signal."); return }
                }
            }
            return
        }
        #endif
        ended("Live captions need macOS 26 and installed English speech.")
    }

    // Only the local microphone supplies this hook. The cumulative check remains
    // in the receiver for a wake phrase spanning two recognition segments.
    static func interruptMicrophone(_ segment:String,hardStop:()->Void) -> Bool {
        guard requestsStop(segment) else { return false }
        hardStop()
        return true
    }

    static func requestsStop(_ text:String) -> Bool { MeetingIsolation.requestsStop(text) }

    func stop() {
        callStop?()
        callStop = nil
        callHealthy = nil
        channels = MeetingChannels()
        timer?.cancel()
        timer = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus:0)
        engine = nil
        sink?.end()
        sink = nil
        cancelSpeech?()
        cancelSpeech = nil
    }
}

@MainActor extension App {
    func openMeeting() {
        guard island.phase == .idle || island.phase == .completed,
              !island.exclusive, island.numbersID == nil,
              island.imageImport == nil, !voice.active, !model.continuous, !model.guided, !model.practice,
              !model.recovered, model.input.isEmpty, !model.checking else { return }
        stop()
        model.refresh()
        meetingAssistant.refreshApps()
        model.meetingNotice = "On this Mac · 15 minutes or 7,500 text units"
        present(.idle,page:.meeting)
        panel.makeKeyAndOrderFront(nil)
    }

    func startMeeting() {
        // A click on Start meeting ends the Record view's listener first, so its capture and the meeting's
        // never share the microphone.
        meetingRecords.endListening()
        guard island.page == .meeting, model.meetingConsent, !model.meetingLive, !voice.active,
              !model.practice, !model.guided, !model.continuous, !model.checking,
              meeting == nil, model.meetingText.isEmpty, let locale = voice.installed else { return }
        model.refresh()
        guard model.ready else { enable(); return }
        let capture = MeetingCapture()
        meeting = capture
        model.meetingLive = true
        wakeListener.reconcile()
        meetingRecords.begin(consented:true,appAudio:meetingAssistant.source != nil)
        meetingAssistant.callSoundDetected = false
        model.meetingNotice = meetingAssistant.source.map { "Waiting for sound from " + ($0.localizedName ?? "call app") } ?? "Microphone only"
        item.button?.image = NSImage(systemSymbolName:"mic.fill",accessibilityDescription:"Meeting microphone on")
        capture.start(locale:locale,source:meetingAssistant.source,firstSound:{ [weak self,weak capture] in
            guard let self, let capture, self.meeting === capture else { return }
            self.meetingAssistant.callSoundDetected = true
            self.model.meetingNotice = "Sound detected from " + (self.meetingAssistant.source?.localizedName ?? "call app")
        },caption:{ [weak self,weak capture] text in
            guard let self, let capture, self.meeting === capture else { return }
            self.updateMeeting(text,checkStop:false)
        },routed:{ [weak self,weak capture] route,sentence in
            guard let self, let capture, self.meeting === capture else { return }
            if let note = self.meetingRecords.heard(route,sentence,text:self.model.meetingText) { self.model.meetingNotice = note }
        },hardStop:{ [weak self,weak capture] in
            guard let capture else { return }
            self?.stopFromMeetingMicrophone(capture)
        },ended:{ [weak self,weak capture] reason in
            guard let self, let capture, self.meeting === capture else { return }
            self.stopMeeting()
            self.model.meetingNotice = reason
        })
    }

    private func stopFromMeetingMicrophone(_ capture:MeetingCapture) {
        guard meeting === capture else { return }
        stop()
    }

    func updateMeeting(_ text:String,checkStop:Bool = true) {
        guard island.page == .meeting, model.meetingLive else { return }
        if checkStop && MeetingCapture.requestsStop(text) {
            stop()
            return
        }
        if text.utf16.count > 7500 {
            stopMeeting()
            model.meetingNotice = "Caption limit reached. Review the last complete update."
            return
        }
        // A revised or withdrawn fact must not stay visible during the summary debounce.
        if meetingAssistant.evidence?.requiresDirectAnswer == true, model.meetingText != text {
            meetingAssistant.update(text, live:model.meetingLive)
        }
        model.meetingText = text
        meetingRecords.captured(text,tags:meeting?.channelTags,timings:meeting?.lineTimings)
        if let turn = meetingRecords.liveTurns.last {
            subtitles.mirror(MeetingVocabulary.display(turn.text,with:model.vocabulary),turn:turn)
        } else {
            subtitles.mirror(MeetingVocabulary.display(text,with:model.vocabulary))
        }
        guard meetingRefresh == nil else { return }
        let delay = 1.2 - (ProcessInfo.processInfo.systemUptime - meetingUpdated)
        guard delay > 0 else { refreshMeetingNotes(); return }
        // Coalesce partial revisions. Read the newest caption only when the timer fires.
        meetingRefresh = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self, self.model.meetingLive, self.island.page == .meeting else { return }
            self.meetingRefresh = nil
            self.refreshMeetingNotes()
        }
    }

    private func refreshMeetingNotes() {
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        meetingAssistant.update(model.meetingText,live:model.meetingLive)
        model.meetingOverview = DriveWriting.meeting.format(model.meetingText,signature:"")
    }

    func stopMeeting(discard:Bool = false) {
        if subtitles.phase == .meeting { subtitles.stop() }
        if discard { meetingAssistant.reset() } else { meetingAssistant.cancel() }
        meetingRefresh?.cancel()
        meetingRefresh = nil
        let capture = meeting
        meeting = nil
        capture?.stop()
        model.meetingLive = false
        model.meetingConsent = false
        // A live meeting paused the wake listener; with it over, the listener may come back at once.
        if capture != nil { wakeListener.reconcile() }
        if capture != nil { item.button?.image = WaveMark.menuImage() }
        if !discard { refreshMeetingNotes() }
        if discard || model.meetingText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            model.compactMeeting = false
            model.showMeetingCues = false
            model.followCaptions = true
            if !discard { position() }
        }
        if discard {
            model.viewingMeetingSource = false
            meetingEdits = MeetingEdits()
            model.meetingDraft = false
            model.meetingText = ""
            model.meetingOverview = ""
            model.meetingNotice = ""
            meetingUpdated = 0
        }
    }

    func toggleCompactMeeting() {
        guard island.page == .meeting, model.meetingLive || !model.meetingText.isEmpty else { return }
        model.compactMeeting.toggle()
        position()
    }

    func reviewMeeting(followUp: Bool = false) {
        guard island.page == .meeting else { return }
        let source = model.meetingText
        stopMeeting(discard:true)
        guard !source.isEmpty else { openDrive(); return }
        model.meetingDraft = true
        model.writingSource = source
        writingRevision = model.revision
        reformat(followUp ? .followUp : .meeting)
        present(.idle,page:.writing)
    }
}

@MainActor extension App {
    func checkMeeting() {
        stop()
        model.input = ""
        openDrive()
        openMeeting()
        precondition(island.page == .meeting && !model.meetingConsent)
        showDraft()
        help()
        precondition(island.page == .meeting)
        startMeeting()
        precondition(meeting == nil && !model.meetingLive)
        model.meetingLive = true
        updateMeeting("Open Mail.")
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        updateMeeting("Open Mail. Please do not stop.")
        precondition(model.meetingLive && meetingRefresh != nil)
        updateMeeting("Open Mail. We agreed to review this tomorrow.")
        stopMeeting()
        precondition(meetingRefresh == nil && model.meetingOverview.contains("review this tomorrow"))
        precondition(!model.meetingOverview.contains("do not stop"))
        precondition(model.meetingText == "Open Mail. We agreed to review this tomorrow.")
        precondition(island.request == nil && island.launchPlan == nil && !voice.active)
        reviewMeeting()
        precondition(island.page == .writing && model.writing.contains("Open Mail") && !model.meetingLive)
        stop()
        openDrive()
        openMeeting()
        model.meetingLive = true
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        toggleCompactMeeting()
        precondition(model.compactMeeting && island.size(model).height == 340)
        updateMeeting("Earlier words.")
        precondition(meetingRefresh != nil)
        updateMeeting("Earlier words. Stop.")
        precondition(!model.meetingLive && meetingRefresh == nil && model.meetingOverview.isEmpty)
        precondition(!model.compactMeeting)
        updateMeeting("stale")
        precondition(model.meetingText.isEmpty && model.writingSource.isEmpty && !model.meetingConsent)
        openDrive()
        openMeeting()
        model.meetingConsent = true
        model.meetingLive = true
        updateMeeting("Open Mail. Owner is Mia. What happens next?")
        let original = draft.text
        reviewMeeting(followUp:true)
        precondition(model.meetingDraft && model.writing.hasPrefix("Hi,") && model.writing.contains("Owner is Mia."))
        precondition(island.request == nil && !model.meetingLive && !model.meetingConsent && draft.text == original)
        model.writing = "Reviewed email"
        reformat(.meeting)
        model.writing = "Private notes only"
        model.viewingMeetingSource = true
        keepWriting()
        precondition(draft.text == original && model.writing == "Private notes only" && island.page == .writing)
        reformat(.followUp)
        precondition(!model.viewingMeetingSource)
        precondition(model.writing == "Reviewed email")
        model.writing = ""
        reformat(.meeting)
        precondition(model.writing == "Private notes only")
        reformat(.followUp)
        precondition(model.writing.isEmpty)
        model.viewingMeetingSource = true
        stop()
        precondition(!model.viewingMeetingSource)
        precondition(!model.meetingDraft && model.writing.isEmpty && model.writingSource.isEmpty && meetingEdits.isEmpty)
        openDrive()
        openMeeting()
        model.meetingLive = true
        meetingAssistant.context = "Private context only"
        updateMeeting("We approved the design. The proof is due Friday. We cancelled Friday.")
        reviewMeeting()
        precondition(model.writing.contains("approved the design") && !model.writing.contains("due Friday"))
        precondition(!model.writing.contains("Private notes") && !model.writing.contains("Private context"))
        reformat(.followUp)
        precondition(!model.writing.contains("Private context") && !model.writing.contains("due Friday"))
        let beforeKeep = draft
        model.writing = String(repeating:"x",count:10_001)
        keepWriting()
        precondition(!model.writingError.isEmpty && !meetingEdits.isEmpty && draft.text == beforeKeep.text)
        model.writing = "Reviewed email only"
        keepWriting()
        precondition(draft.latest == "Reviewed email only" && meetingEdits.isEmpty && !model.meetingDraft)
        precondition(model.writingSource.isEmpty && model.writing.isEmpty && island.request == nil)
        draft = beforeKeep
        stop()
        openDrive()
        openMeeting()
        model.meetingConsent = true
        model.meetingLive = true
        model.followCaptions = false
        updateMeeting("Discard this. Proxa stop and open Mail.")
        precondition(!model.meetingLive && model.followCaptions && island.request == nil)
        updateMeeting("Late revision.")
        precondition(!model.meetingConsent && model.meetingText.isEmpty && model.meetingOverview.isEmpty)
        precondition(!MeetingAssistant.hasSignal(0) && !MeetingAssistant.hasSignal(.nan))
        precondition(MeetingAssistant.hasSignal(0.001))
        meetingAssistant.context = "The proof is due on Tuesday."
        meetingAssistant.update("When is the proof due?",live:false)
        precondition(meetingAssistant.excerpt.contains("Tuesday"))
        meetingAssistant.context = "The proof is due on Thursday."
        meetingAssistant.update("When is the proof due?",live:false)
        precondition(meetingAssistant.excerpt.contains("Thursday") && !meetingAssistant.excerpt.contains("Tuesday"))
        for live in [false, true] {
            meetingAssistant.context = "The proof is due on Friday."
            meetingAssistant.update("When is the proof due?",live:live)
            precondition(meetingAssistant.answer == "From our notes, “The proof is due on Friday.”")
            precondition(!meetingAssistant.thinking)
            meetingAssistant.context = "The invoice is due on Friday."
            meetingAssistant.update("When is the proof due?",live:live)
            precondition(meetingAssistant.excerpt.isEmpty && !meetingAssistant.answer.contains("Friday"))
            meetingAssistant.context = "Mia owns billing."
            meetingAssistant.update("Who owns billing?",live:live)
            precondition(meetingAssistant.answer == "From our notes, “Mia owns billing.”")
            meetingAssistant.context = ""
            meetingAssistant.update("Who owns billing?",live:live)
            precondition(meetingAssistant.excerpt.isEmpty && !meetingAssistant.answer.contains("Mia"))
            meetingAssistant.update("The proof is due on Monday. The proof is due on Friday. When is the proof due?",live:live)
            precondition(meetingAssistant.excerpt.isEmpty && !meetingAssistant.thinking)
        }
        meetingAssistant.reset()
        openDrive()
        openMeeting()
        model.meetingLive = true
        meetingAssistant.context = "The proof is due on Tuesday."
        meetingUpdated = 0
        updateMeeting("When is the proof due?")
        precondition(meetingAssistant.answer.contains("Tuesday"))
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        updateMeeting("When is the proof due? Actually, that date is wrong.")
        precondition(meetingAssistant.excerpt.isEmpty && !meetingAssistant.answer.contains("Tuesday"))
        precondition(island.request == nil && island.launchPlan == nil && !voice.active)
        reviewMeeting(followUp:true)
        precondition(!model.writing.contains("Tuesday") && !model.writingSource.contains("Tuesday"))
        precondition(meetingAssistant.context.isEmpty && meetingAssistant.answer.isEmpty)
        stop()
        var channels = MeetingChannels()
        _ = channels.update("We agreed on Friday.",from:.mic)
        _ = channels.update("What happens on Friday?",from:.call)
        let revised = channels.update("We agreed on Monday.",from:.mic)
        precondition(revised == "We agreed on Monday.\nWhat happens on Friday?")
        let evidence = MeetingEvidence(captions:"When is the proof due?",context:"The proof is due on Friday.")
        precondition(evidence?.candidates == ["The proof is due on Friday."])
        precondition(MeetingEvidence(captions:"Who owns billing?",context:"The proof is due on Friday.")?.candidates.isEmpty == true)
        openDrive()
        openMeeting()
        meetingAssistant.context = "The proof is due on Friday."
        model.meetingLive = true
        updateMeeting("Proxa stop. Open Mail.",checkStop:false)
        precondition(model.meetingLive && island.launchPlan == nil && island.request == nil)
        let current = MeetingCapture()
        meeting = current
        let stale = MeetingCapture()
        precondition(MeetingCapture.interruptMicrophone("Stop") { stopFromMeetingMicrophone(stale) })
        precondition(meeting === current && model.meetingLive)
        updateMeeting("The report is ready",checkStop:false)
        precondition(!MeetingCapture.requestsStop("The report is ready Stop"))
        for phrase in ["bus stop","stop by tomorrow","please do not stop","stopping"] {
            precondition(!MeetingCapture.interruptMicrophone(phrase) { stopFromMeetingMicrophone(current) })
        }
        precondition(model.meetingLive && model.meetingText == "The report is ready")
        precondition(MeetingCapture.interruptMicrophone("Stop!") { stopFromMeetingMicrophone(current) })
        precondition(meeting == nil && !model.meetingLive && model.meetingText.isEmpty && meetingRefresh == nil)
        updateMeeting("Late caption",checkStop:false)
        precondition(model.meetingText.isEmpty && island.request == nil)
        precondition(meetingAssistant.context.isEmpty && meetingAssistant.evidence == nil && meetingAssistant.source == nil)
        precondition(MeetingIsolation.route("Proxa confirm open",meetingLive:true,channel:.appAudio) == .captionsOnly)
        precondition(MeetingIsolation.route("Proxa, open Mail",meetingLive:true,channel:.appAudio) == .captionsOnly)
        precondition(MeetingIsolation.route("Proxa, open Mail",meetingLive:true,channel:.microphone) == .needsOnScreenConfirmation)
        precondition(MeetingIsolation.route("Proxy settings need updating by Friday.",meetingLive:true,channel:.microphone) == .captionsOnly)
        // The record session holds a numbered record in memory only. Nothing is written, spoken or kept after discard.
        let session = MeetingRecordSession()
        session.begin(consented:true)
        session.prepare(source:"When is the proof due? Mia will send the invoice by Monday.")
        precondition(session.record?.excerpts.count == 2 && session.record?.summary.actions.count == 1)
        precondition(session.retention.informed != nil && !session.retention.saved && session.retention.persistable == nil)
        // Saving goes to the encrypted store only. The smoke check uses a throwaway folder and a fake key, never the
        // real Keychain or the real data folder.
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("proxa-smoke-" + UUID().uuidString, isDirectory:true)
        let keys = SmokeKeys()
        session.store = { nil }
        precondition(session.commitSave(edits:[]) == .storeOff && !session.retention.saved)
        keys.broken = true
        session.store = { MemoryStore(directory:scratch,keys:keys) }
        precondition(session.commitSave(edits:[]) == .keyUnavailable && !session.retention.saved)
        precondition(!FileManager.default.fileExists(atPath:scratch.path))
        keys.broken = false
        session.askSave()
        precondition(session.confirmingSave && !FileManager.default.fileExists(atPath:scratch.path))
        precondition(session.commitSave(edits:[]) == nil && session.retention.saved && session.savedID != nil)
        let kept = session.store().map { MeetingVault(memory:$0).archive() } ?? MeetingArchive()
        precondition(kept.meetings.count == 1 && kept.meetings[0].excerpts.count == 2 && !kept.meetings[0].labels.labelled)
        let files = (try? FileManager.default.contentsOfDirectory(atPath:scratch.path)) ?? []
        precondition(files == [MemoryStore.meetingsFilename])
        let sealed = (try? Data(contentsOf:scratch.appendingPathComponent(MemoryStore.meetingsFilename))) ?? Data()
        precondition(!sealed.isEmpty && sealed.range(of:Data("invoice".utf8)) == nil)
        // Re-save keeps the title and the keep clock. A copy deleted while open is said plainly, and only the next
        // confirmed Save makes a new copy.
        if let memory = session.store(), let firstID = session.savedID, let first = MeetingVault(memory:memory).archive().meeting(firstID) {
            precondition(MeetingVault(memory:memory).rename(firstID,to:"Smoke title"))
            precondition(session.askDelete() && session.notice.contains("saved copy"))
            session.confirmingDelete = false
            precondition(session.commitSave(edits:[]) == nil && session.savedID == firstID)
            let again = MeetingVault(memory:memory).archive().meeting(firstID)
            precondition(again?.title == "Smoke title" && again?.saved == first.saved && again?.end == first.end)
            precondition(MeetingVault(memory:memory).remove([firstID]))
            precondition(session.commitSave(edits:[]) == .savedCopyGone && session.savedID == nil && MeetingVault(memory:memory).archive().isEmpty)
            precondition(session.notice == MeetingSaveRefusal.savedCopyGone.message)
            session.askSave()
            precondition(session.confirmingSave && session.commitSave(edits:[]) == nil && session.savedID != nil && session.savedID != firstID)
            precondition(MeetingVault(memory:memory).archive().meeting(session.savedID!)?.title == first.title)
        } else { preconditionFailure("the smoke save should be readable") }
        if let id = session.savedID, let memory = session.store() { precondition(MeetingVault(memory:memory).remove([id])) }
        precondition(session.store().map { MeetingVault(memory:$0).archive().isEmpty } == true)
        try? FileManager.default.removeItem(at:scratch)
        session.runHelp(.lastQuestion,text:"When is the proof due? Mia will send the invoice by Monday.")
        precondition(session.help?.citations == [1] && session.help?.speakAloud == false)
        session.discard()
        precondition(session.record == nil && session.help == nil && session.source == nil && !session.retention.saved)
        // Spoken meeting phrases decide from the record held by a real session. No audio is opened.
        // Delete only asks for the click-only confirmation. Nothing is deleted by speech.
        session.begin(consented:true)
        session.prepare(source:"We agreed to move the launch to next Tuesday. Mia will send the invoice by Monday.")
        let spoken = session.record
        precondition(spoken != nil && session.askDelete() && session.confirmingDelete && session.record != nil)
        let askDelete = MeetingVoice.decide("Proxa, delete this meeting",channel:.microphone,meetingLive:false,record:spoken,followUpEnabled:false,carryOn:true,wideActions:true)
        precondition(askDelete == .confirmDelete)
        let appDelete = MeetingVoice.decide("Proxa, delete this meeting",channel:.appAudio,meetingLive:false,record:spoken,followUpEnabled:true,carryOn:true,wideActions:true)
        precondition(appDelete == .ignore)
        let liveDelete = MeetingVoice.decide("Proxa, delete this meeting",channel:.microphone,meetingLive:true,record:spoken,followUpEnabled:true,carryOn:true,wideActions:true)
        precondition(liveDelete == .ignore)
        let keyOff = MeetingVoice.decide("Proxa, draft the follow-up email",channel:.microphone,meetingLive:false,record:spoken,followUpEnabled:false,carryOn:true,wideActions:true)
        precondition(keyOff == .ignore)
        let appAudio = MeetingVoice.decide("Proxa, draft the follow-up email",channel:.appAudio,meetingLive:false,record:spoken,followUpEnabled:true,carryOn:true,wideActions:true)
        precondition(appAudio == .refuse(.notFromMicrophone))
        if case .followUp(let goal) = MeetingVoice.decide("Proxa, draft the follow-up email",channel:.microphone,meetingLive:false,record:spoken,followUpEnabled:true,carryOn:true,wideActions:true) {
            precondition(goal.task == "draft a follow-up email" && goal.text.hasPrefix("Open Mail and draft an email. Do not send it.") && goal.included >= 1)
        } else { preconditionFailure("a reviewed record should give a follow-up goal") }
        let noSwitches = MeetingVoice.decide("Proxa, draft the follow-up email",channel:.microphone,meetingLive:false,record:spoken,followUpEnabled:true,carryOn:false,wideActions:false)
        precondition(noSwitches == .refuse(.needsSwitches(.email,["Carry on after a switch","Wider actions"])))
        // No record is on screen here, so the delete phrase is not ours and the caller carries on as before.
        precondition(meetingRecordOnScreen == nil && !handleMeetingVoice("Proxa, delete this meeting"))
        // The Record view's listener: the same decisions on the same real record, and a click with no record
        // on screen opens no capture.
        let heardDelete = MeetingReviewListen.outcome(.final("Proxa, delete this meeting"),recordOnScreen:true,meetingLive:false,record:spoken,followUpEnabled:false,carryOn:false,wideActions:false)
        precondition(heardDelete == .act(.confirmDelete))
        let heardOther = MeetingReviewListen.outcome(.final("Proxa open Safari"),recordOnScreen:true,meetingLive:false,record:spoken,followUpEnabled:true,carryOn:true,wideActions:true)
        precondition(heardOther == .notACommand)
        let heardNoSwitches = MeetingReviewListen.outcome(.final("Proxa, draft the follow-up email"),recordOnScreen:true,meetingLive:false,record:spoken,followUpEnabled:true,carryOn:true,wideActions:false)
        precondition(heardNoSwitches == .act(.refuse(.needsSwitches(.email,["Wider actions"]))))
        let noticeBefore = meetingRecords.notice
        listenOnRecord()
        precondition(!meetingRecords.listening && meetingRecords.capture == nil && meetingRecords.notice == "Open the meeting record first.")
        meetingRecords.notice = noticeBefore
        session.discard()
        precondition(session.record == nil && !session.confirmingDelete)
        print("Meeting consent, cumulative captions, command isolation, local review and Stop passed")
    }
}

/// A key held in memory for the smoke check only. It never touches the Keychain.
private final class SmokeKeys: MemoryKeyProvider, @unchecked Sendable {
    var stored: SymmetricKey?
    var broken = false
    var location: String? { stored == nil ? nil : "smoke key" }
    func key(create: Bool) throws -> SymmetricKey? {
        if broken { throw MemoryKeyFailure.unavailable(-1) }
        if stored == nil && create { stored = SymmetricKey(size:.bits256) }
        return stored
    }
    func candidates() throws -> [SymmetricKey] {
        if broken { throw MemoryKeyFailure.unavailable(-1) }
        return stored.map { [$0] } ?? []
    }
    func createNext() throws -> SymmetricKey { throw MemoryKeyFailure.unavailable(-2) }
    func promoteNext() throws {}
    func deleteKey() throws { stored = nil }
}
