import SwiftUI

@MainActor extension App {
    private func validWording(_ list:DraftWordings) -> Bool {
        list.drive == model.continuous && list.mode == model.mode &&
        (!list.drive || model.mode == .selfDrive) &&
        list.ticket == ticket && list.revision == model.revision && list.original == draft.latest &&
        ProcessInfo.processInfo.systemUptime < list.deadline && !model.practice && !model.guided &&
        !model.meetingLive && !model.meetingDraft && !model.recovered && !model.checking &&
        !island.exclusive && !island.paused && !island.reading && island.request == nil &&
        island.numbersID == nil && island.imageImport == nil && model.input.isEmpty &&
        !pointerDriver.active && unchangedByDictionary(list.original)
    }

    // Keep only a matching offer across rearm. A fresh display ID invalidates
    // old buttons. The offer's original expiry never moves.
    func prepareWordingCapture() {
        var offer = model.wordings.flatMap { validWording($0) ? $0 : nil }
        if island.page == .console && model.drawer == .draft { offer?.shown = true }
        renewCaptureTicket()
        resetIsland(resumingDrive:model.continuous)
        guard var offer else { return }
        offer.id = UUID()
        offer.ticket = ticket
        model.wordings = offer
        wordingCapture = offer.id
        wordingOnly = offer.shown
    }

    func expireWording(_ expiry:UUID) {
        guard let offer = model.wordings, offer.expiryID == expiry else { return }
        model.wordings = nil
        guard wordingOnly, wordingCapture == offer.id else { position(); return }
        // Revoke the restricted capture before ordinary speech can resume.
        voice.cancel()
        finishWordingReview("Wording choices expired")
    }

    func finishWordingReview(_ message:String) {
        wordingCapture = nil
        wordingOnly = false
        model.wordings = nil
        draftCapture = nil
        model.heard = ""
        model.plan = ""
        desktop.cancel()
        if model.continuous {
            waitForDrive()
            bubble.showRetryCue(message)
        } else {
            report(message)
            finish(message)
        }
    }

    func handleWording(_ command: WordingCommand) {
        let capture = wordingCapture
        wordingCapture = nil
        wordingOnly = false
        let list = model.wordings
        model.wordings = nil
        draftCapture = nil
        guard !voice.active, !island.exclusive, !island.paused, !island.reading,
              island.request == nil, island.numbersID == nil, !model.checking,
              [.listening,.thinking,.held].contains(island.phase) else { return }
        clearResults()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        desktop.cancel()
        bubble.clearRetryCue()
        model.heard = ""
        model.plan = ""
        func reply(_ message:String) {
            if model.continuous {
                waitForDrive()
                bubble.showRetryCue(message)
            } else {
                report(message)
                finish(message)
            }
        }
        guard var list, capture == list.id, validWording(list), island.page == .compact else {
            reply("No wording choices available")
            return
        }
        switch command {
        case .show:
            list.shown = true
            model.wordings = list
            if model.continuous { waitForDrive() }
            else {
                model.drawer = .draft
                report("Choose a wording or use Talk once again")
                present(.idle,page:.console)
            }
        case .keep:
            reply("Kept your wording")
        case .use(let number):
            guard list.shown, (1...list.choices.count).contains(number),
                  unchangedByDictionary(list.choices[number-1]) else {
                model.wordings = list
                reply(list.shown ? "Choose a listed number" : "Say “Proxa, show wordings” first")
                return
            }
            var updated = draft
            guard updated.replaceLatest(with:list.choices[number-1]) else {
                reply("That wording won’t fit")
                return
            }
            draft = updated
            chooseDictationWording(list.choices[number-1])
            if model.continuous { driveDraftHistory = (model.revision,false) }
            note(.edited,reversible:true)
            reportCaptureStatus("Wording updated")
            finish("Wording updated",undo:model.continuous ? nil : .undoDraft,outcome:.verified)
        case .invalid:
            reply("Kept your wording")
        }
    }

    func tapWording(_ command:WordingCommand,id:UUID) {
        guard wordingCapture == id, model.wordings?.id == id, model.wordings?.shown == true,
              voice.recording, island.phase == .listening, !bubble.partial else { return }
        voice.cancel()
        handleWording(command)
    }
}

@MainActor struct SpokenWordingCard:View {
    let owner: App
    let list: DraftWordings
    let recording: Bool

    var body: some View {
        let ready = recording && owner.island.phase == .listening && !owner.bubble.partial
        DraftWordingContent(original:list.original,choices:list.choices,
            select:{ owner.tapWording(.use($0+1),id:list.id) },
            keep:{ owner.tapWording(.keep,id:list.id) },close:owner.stop,
            voiceHint:ready ? "Listening. Say Proxa, then use wording and the number, or keep wording." : "Finishing on this Mac",canChoose:ready)
            .glass(24,adaptive:true)
    }
}

@MainActor extension App {
    func checkSpokenWordings() {
        stop()
        let saved = (draft,model.activity,model.vocabulary,model.mode,model.drawer)
        defer {
            stop()
            draft = saved.0
            model.activity = saved.1
            model.vocabulary = saved.2
            model.mode = saved.3
            model.drawer = saved.4
        }
        model.mode = .selfDrive
        model.vocabulary = Vocabulary()
        let sample = DraftAlternatives(parts:["Draft","does stop."],options:[[],["bus stop.","open Chrome"]])!
        func stage(_ drive:Bool) {
            stop()
            draft = Draft()
            precondition(draft.append(sample.original))
            model.continuous = drive
            offerWordings(sample)
            present(.completed)
        }
        func capture() {
            driveTask?.cancel()
            driveTask = nil
            prepareWordingCapture()
            draftCapture = model.continuous ? (ticket,model.revision) : nil
            present(.thinking)
        }
        for drive in [false,true] {
            stage(drive)
            let expiry = model.wordings!.deadline
            capture()
            routeVoiceFinal("Proxa use wording two")
            precondition(draft.latest == sample.original && model.wordings?.shown == false)
            capture()
            routeVoiceFinal("Proxa show alternatives")
            precondition(model.wordings?.shown == true && (driveTask != nil) == drive)
            let old = model.wordings!.id
            capture()
            precondition(wordingOnly && old != wordingCapture && model.wordings?.deadline == expiry)
            tapWording(.use(1),id:old)
            routeVoiceFinal("Proxa use wording two")
            precondition(draft.latest == "open Chrome" && island.request == nil && island.launchPlan == nil)
            precondition(model.wordings == nil && (driveTask != nil) == drive)
            if drive {
                capture()
                routeVoiceFinal("Proxa undo draft")
            } else { draft.undo() }
            precondition(draft.latest == sample.original)
            for scenario in 0...7 {
                stage(drive)
                capture()
                routeVoiceFinal("Proxa show wordings")
                capture()
                switch scenario {
                case 0: routeVoiceFinal("Proxa keep wording")
                case 1: routeVoiceFinal("Proxa open Chrome")
                case 2: _ = draft.append("temporary"); draft.undo(); routeVoiceFinal("Proxa use wording one")
                case 3: wordingCapture = UUID(); routeVoiceFinal("Proxa use wording one")
                case 4: routeVoiceFinal("Proxa stop")
                case 5: expireWording(model.wordings!.expiryID)
                case 6: voice.review("open Chrome")
                default: ticket = UUID(); routeVoiceFinal("Proxa use wording one")
                }
                precondition(model.wordings == nil && draft.latest == sample.original && island.request == nil)
                precondition(!model.recovered && model.input.isEmpty && !wordingOnly)
                if scenario == 4 { precondition(!model.continuous && driveTask == nil) }
            }
        }
        print("Spoken wording choices, session isolation, literal replacement, undo and Stop passed")
    }
}
