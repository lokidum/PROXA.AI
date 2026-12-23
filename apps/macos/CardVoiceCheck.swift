import AppKit

/// Waits for the smoke checks. One turn of the run loop can take many seconds when the window server is slow to answer
/// (seen: 31 seconds), so a wait counts the turns it was given, not the time on the wall.
@MainActor enum SmokeWait {
    /// Seconds of turning, only for something that never happens. Well under the 30 seconds a card stays up.
    static let limit: TimeInterval = 20
    /// The most one turn counts for, however long it was held up.
    static let longestTurn: TimeInterval = 0.05

    /// Turns the run loop once and returns what it counts for.
    @discardableResult private static func turn() -> TimeInterval {
        let start = ProcessInfo.processInfo.systemUptime
        RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.01))
        return max(0.001,min(ProcessInfo.processInfo.systemUptime - start,longestTurn))
    }

    /// Until the event itself has happened. The caller then checks that it did.
    static func until(_ done:() -> Bool) {
        var spent: TimeInterval = 0
        while !done(), spent < limit { spent += turn() }
    }

    /// At least `seconds`, and until everything already queued for the main actor has had its turn. For a check that
    /// something has not happened, which would prove nothing if the queue had not run.
    static func pass(_ seconds:TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { turn() }
        var reached = false
        Task { @MainActor in reached = true }
        until { reached }
    }
}

/// Smoke check for cards read aloud: the order is speech, echo, microphone, and the time to answer starts when the
/// speech ends. Speech is marked the way a reading marks it, no sound is made and no microphone is opened.
@MainActor extension App {
    /// False when it could not run. The caller says so.
    func checkCardVoice() -> Bool {
        guard CardVoice.speaks, let target = LaunchTarget.resolve("TextEdit") else { return false }
        let savedDraft = draft, savedStandIn = CardVoice.standIn, savedTook = CardVoice.tookForCheck, previous = appWorkspace
        let fake = SampleWorkspace()
        appWorkspace = fake
        var stand = DriveCaptureStandIn()
        var words = "", finish:((Bool) -> Void)?, removed = 0
        // This stand-in takes real time to say its words.
        CardVoice.tookForCheck = nil
        CardVoice.standIn = { text, done in
            words = text
            finish = done
            ReadAloud.markForCheck(true)
        }
        var lines = [String]()
        CardVoice.lineForCheck = { lines.append($0) }
        let savedCapture = capturedAt
        RoutineFlow.removeForCheck = { _ in removed += 1; return true }
        defer {
            stop()
            DriveCaptureStandIn.current = nil
            RoutineFlow.removeForCheck = nil
            CardVoice.standIn = savedStandIn
            CardVoice.tookForCheck = savedTook
            CardVoice.lineForCheck = nil
            CardVoice.silentForCheck = nil
            CardVoice.lockedForCheck = nil
            MissedSound.playForCheck = {}
            announcedForCheck = nil
            capturedAt = savedCapture
            appWorkspace = previous
            draft = savedDraft
            ReadAloud.forgetForCheck()
        }
        func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }
        func wait(_ seconds:TimeInterval) { SmokeWait.pass(seconds) }
        func say(_ completed:Bool) {
            ReadAloud.markForCheck(false)
            let done = finish
            finish = nil
            done?(completed)
        }
        var asked: TimeInterval = 0
        /// Shows one card and returns the seconds it gives to answer.
        @discardableResult func card(_ kind:String,seconds:TimeInterval = 60) -> TimeInterval {
            stop()
            stand = DriveCaptureStandIn()
            DriveCaptureStandIn.current = stand
            model.continuous = true
            removed = 0
            words = ""
            asked = now()
            switch kind {
            case "open", "search":
                let plan = LaunchPlan(target:target,browser:nil,deadline:now()+seconds,previousChrome:nil)
                island.launchPlan = plan
                ask(.init(action:.launchPlan(plan),title:plan.title+"?",detail:plan.detail,symbol:"trash",
                          confirm:kind == "open" ? "Open" : "Search"))
                return seconds
            case "clear":
                var text = Draft()
                _ = text.append("sample words")
                draft = text
                precondition(askClearDraft("Proxa, clear the draft"),"the clear card shows")
            default:
                ask(.init(action:.forgetRoutine("Tidy"),title:RoutineWords.cardTitle("Tidy"),detail:RoutineWords.cardDetail,
                          symbol:"trash",confirm:RoutineWords.confirm))
            }
            return 30
        }
        func waiting() -> Bool { island.phase == .approval && island.request != nil && island.queued == nil && removed == 0 }
        for kind in ["open","search","clear","forget"] {
            let time = card(kind)
            // The moment between asking for the card and its own clock. Showing its window is not part of that.
            let before = (island.turn?.shown ?? asked) - asked
            let request = island.request
            precondition(words.contains(request?.title ?? "none") && words.contains(request?.detail ?? "none"),"the card says what it shows: " + kind)
            precondition(words.contains("Proxa, confirm " + kind) && words.contains("Proxa, cancel"),"then how to answer: " + kind)
            wait(0.6)
            precondition(stand.approval == nil && approvalVoice == nil && waiting(),"no microphone while the card is read: " + kind)
            precondition(!speech.start(" ",progress:{ _ in },finished:{}) && !speech.isSpeaking,"no other voice over the card: " + kind)
            // A microphone that hears only Stop is open meanwhile. Everything else it hears is dropped, and it opens again.
            for heard in ["Proxa, confirm " + kind + ".","Proxa, cancel","Proxa, open Notes"] {
                let ear = stand.stopOnly
                precondition(ear != nil && cardStop.capture === ear,"Stop is heard while the card is read: " + kind)
                precondition(ear?.stopFilter?(heard) == false && ear?.stopFilter?(words) == false && ear?.stopFilter?("Proxa, stop") == true,"only Stop is Stop: " + kind)
                if heard.hasSuffix("cancel") { ear?.review(heard) } else { ear?.execute(heard) }
                precondition(waiting() && model.continuous && stand.approval == nil,"nothing else counts while the card is read: " + kind)
                SmokeWait.until { stand.stopOnly !== ear }
                precondition(stand.stopOnly !== ear,"and it listens for Stop again: " + kind)
            }
            let ended = now()
            say(true)
            let after = now()
            precondition(cardStop.open,"Stop is heard through the echo: " + kind)
            precondition(stand.approval == nil,"the echo comes before the microphone: " + kind)
            precondition(island.deadline >= ended + time - before - 0.01 && island.deadline <= after + time + 0.01,"the time to answer starts when the speech ends: " + kind)
            SmokeWait.until { stand.approval != nil }
            precondition(stand.approval != nil && now() - ended >= ReadAloud.ownSpeech.tail,"the microphone opens after the echo: " + kind)
            precondition(!speech.start(" ",progress:{ _ in },finished:{}),"no other voice while the card listens: " + kind)
            precondition(!cardStop.open,"one microphone at a time: " + kind)
            stand.approval?.execute("Proxa, confirm " + kind + ".")
            precondition(kind == "clear" ? !draft.hasText : kind == "forget" ? removed == 1 : island.queued != nil,"a clean answer counts: " + kind)
            // A description that could not be said: the buttons only.
            card(kind)
            say(false)
            wait(3.2)
            precondition(stand.approval == nil && approvalVoice == nil && waiting(),"an unsaid card never listens: " + kind)
            precondition(model.approvalStatus == "Mic off. Choose a button.","and it says so: " + kind)
            // The spoken Stop, during the reading and in the echo after it.
            for echo in [false,true] {
                card(kind)
                if echo { say(true) }
                stand.stopOnly?.spokenStop?()
                precondition(island.request == nil && !model.continuous && !cardStop.open && removed == 0 && island.queued == nil,"a spoken Stop ends the card: " + kind)
                if !echo { say(true) }
                wait(0.1)
                precondition(stand.approval == nil,"and it stays ended: " + kind)
            }
            // Cancel, Stop and a changed app work during the description, and a late end changes nothing.
            for way in 0..<3 {
                card(kind)
                if way == 0 { dismissDriveRequest() }
                if way == 1 { stop() }
                if way == 2 { fake.active = fake.candidates[0]; approvalOriginChanged(fake.origin); fake.active = fake.origin }
                precondition(island.request == nil && !CardVoice.shared.describing,"Cancel and Stop end the description: " + kind)
                precondition(model.continuous == (way == 0),"only Cancel keeps Drive on: " + kind)
                say(true)
                wait(0.1)
                precondition(stand.approval == nil && island.request == nil && island.queued == nil && removed == 0,"a late end does nothing: " + kind)
            }
        }
        // Everything the recogniser says reaches that microphone the way it does in use, with no sound. The card's own
        // "stop" is not the person's, and every split of the Stop phrase that Drive takes is.
        for (heard,ends) in [("stop",false),("the bus stop",false),("Proro is stop",true),("please go on now proro is stop",true),("Prox a stop",true),("Proxa, stop",true)] {
            stop()
            stand = DriveCaptureStandIn()
            DriveCaptureStandIn.current = stand
            model.continuous = true
            ask(.init(action:.forgetRoutine("Tidy"),title:"Forget the bus stop?",detail:"Its steps are removed.",symbol:"trash",confirm:RoutineWords.confirm))
            let ear = stand.stopOnly
            precondition(ear?.directSpeech == true,"it hears as Drive does")
            ear?.hearForCheck(heard)
            precondition((island.request == nil) == ends && model.continuous != ends,"Stop through the recogniser's own path: " + heard)
            if !ends {
                SmokeWait.until { stand.stopOnly !== ear }
                precondition(stand.stopOnly !== ear && cardStop.open,"and it goes on listening: " + heard)
            }
            stop()
            say(true)
        }
        // A microphone that keeps failing is tried again for as long as the card is up, and the card says so.
        precondition((1...8).map(CardStopEar.delay) == [300,1_000,1_000,2_000,4_000,5_000,5_000,5_000],"the tries get further apart")
        card("forget")
        for attempt in 1...4 {
            let ear = stand.stopOnly
            _ = ear?.recoverEmptyDrive?()
            precondition(cardStop.down == (attempt >= 3),"down after three failures")
            precondition(model.approvalStatus.hasPrefix("Stop key only. ") == (attempt >= 3),"and the card says so")
            if attempt < 4 { SmokeWait.until { stand.stopOnly !== ear }; precondition(stand.stopOnly !== ear,"tried again: \(attempt)") }
        }
        stop()
        say(true)
        // The description is longer than the time to answer, and eats none of it.
        card("open",seconds:3)
        let before = (island.turn?.shown ?? asked) - asked
        wait(3.6)
        precondition(waiting(),"the card does not expire while it is read")
        let read = now()
        say(true)
        precondition(waiting() && island.deadline >= read + 3 - before - 0.01,"it has its whole time to answer")
        let closes = island.deadline
        wait(0.6)
        precondition(waiting() || now() >= closes,"the time to answer is still there")
        SmokeWait.until { island.request == nil }
        precondition(island.request == nil && island.queued == nil,"then it expires")
        // A card answered with buttons says so, and never listens.
        stop()
        ask(.init(action:.copy("test",0),title:"Copy this?",detail:"Card ending ••42",symbol:"doc",confirm:"Copy"))
        precondition(words.contains("Card ending ••42") && words.contains("choose the Copy button") && !words.contains("confirm"),"a masked value stays masked")
        say(true)
        precondition(approvalVoice == nil && approvalRetry == nil && waiting(),"a button card does not listen")
        // Muted, or at zero volume: nothing was said, so the card takes no spoken answer and says why.
        CardVoice.silentForCheck = true
        var announced = [(String,StatusVoice)]()
        announcedForCheck = { announced.append(($0,$1)) }
        card("open")
        precondition(announced.contains { $0.0 == SoundOutput.offLine && $0.1 == .high } && model.status == SoundOutput.offLine,"the reason is shown and announced")
        announcedForCheck = nil
        wait(1.2)
        precondition(words.isEmpty && stand.approval == nil && waiting() && model.approvalStatus == SoundOutput.offLine,"sound off is not a card read aloud")
        CardVoice.silentForCheck = false
        card("open")
        CardVoice.silentForCheck = true
        say(true)
        wait(1.2)
        precondition(stand.approval == nil && waiting() && model.approvalStatus == SoundOutput.offLine,"nor is sound turned off part way")
        CardVoice.silentForCheck = nil
        // The screen locks: during the reading, without the signal, and while the card listens.
        for part in 0..<3 {
            card("forget")
            if part == 0 { cardScreenLocked(); say(true) }
            if part == 1 { CardVoice.lockedForCheck = true; say(true); CardVoice.lockedForCheck = nil }
            if part == 2 { say(true); SmokeWait.until { stand.approval != nil }; cardScreenLocked() }
            let heard = stand.approval
            wait(1.2)
            heard?.execute("Proxa, confirm forget.")
            precondition(island.turn?.listens == false,"the card remembers the lock: \(part)")
            precondition(removed == 0 && approvalVoice == nil && approvalRetry == nil && !cardStop.open && waiting(),"a card read across a lock never listens: \(part)")
        }
        // A card tied to a screen reading keeps that reading's end, however often it is shown again.
        stop()
        capturedAt = now() - 13
        let end = capturedAt + 23
        for title in ["Undo this?","Undo that?","Undo the other?"] {
            ask(.init(action:.desktop(.undo,getpid()),title:title,detail:"In TextEdit",symbol:"arrow.uturn.backward",confirm:"Undo"))
            precondition(abs(island.deadline - end) < 0.001,"the closing time said is the true one")
            wait(0.3)
            if title != "Undo the other?" { ReadAloud.markForCheck(false) }
        }
        say(true)
        // An expired card says so.
        lines = []
        expireRequest()
        precondition(lines == ["Approval expired. Nothing was done."],"an expired card is said aloud")
        checkPlannedCardVoice({ words },say:say,wait:{ wait($0) })
        // Timed from the person's own words, not from the first noise in the room.
        var sounds = 0
        MissedSound.playForCheck = { sounds += 1 }
        for pause in [0.3,4.2] {
            stop()
            model.continuous = true
            present(.idle)
            bubble.clearRetryCue()
            ReadAloud.markForCheck(true)
            voice.audioSample(0.002,0.05)
            ReadAloud.markForCheck(false)
            let quiet = now() + pause
            while now() < quiet { voice.audioSample(0.002,0.02); wait(0.02) }
            voice.audioSample(0.05,0.1)
            voice.caption("Proxa, what time")
            let early = pause < 1
            sounds = 0
            voice.execute("Proxa, what time is it in the room")
            precondition((bubble.retryCue == DriveEcho.missedLine) == early,"a command after the echo is heard, and one in it is asked for again: \(pause)")
            precondition(sounds == (early ? 1 : 0),"with a short sound, only when it was missed: \(pause)")
        }
        // Drive's main microphone over Proxa's own voice.
        stop()
        model.continuous = true
        present(.idle)
        for text in ["Proxa, open TextEdit","Proxa, clear the draft","open Chrome","Proxa, pause reading"] {
            ReadAloud.markForCheck(true)
            voice.audioSample(0.02,0.1)
            voice.execute(text)
            ReadAloud.markForCheck(false)
            precondition(model.continuous && island.request == nil && island.queued == nil && island.phase == .idle,"Proxa's own voice asks for nothing: " + text)
        }
        ReadAloud.markForCheck(true)
        voice.execute("Proxa, stop")
        ReadAloud.markForCheck(false)
        precondition(!model.continuous,"Stop counts over Proxa's voice")
        model.continuous = true
        ReadAloud.markForCheck(true)
        voice.execute("Proxy, cancel")
        ReadAloud.markForCheck(false)
        precondition(!model.continuous,"cancel counts over Proxa's voice")
        return true
    }

    /// The planned step's own card: read aloud, with its 30 seconds counted from the end, never past the task's end.
    private func checkPlannedCardVoice(_ words:() -> String,say:(Bool) -> Void,wait:(TimeInterval) -> Void) {
        for capped in [false,true] {
            let review = AgentReview()
            var answer:ReviewAnswer?
            let until = ContinuousClock.now.advanced(by:.seconds(20))
            Task { @MainActor in answer = await review.askRoutine(detail:"Open Notes, then type hello",until:capped ? until : nil) }
            wait(0.3)
            precondition(review.showing && words().contains("Open Notes, then type hello") && words().contains("Press Tab to move to Continue"),
                         "a planned card is read out with its keys")
            precondition(capped ? review.secondsLeft < 20 : review.secondsLeft > 35,"its time waits for the description")
            let read = ProcessInfo.processInfo.systemUptime
            say(true)
            let left = review.secondsLeft
            let spent = ProcessInfo.processInfo.systemUptime - read
            precondition(capped ? left < 20 : left <= 30.01 && left >= 29.99 - spent,"then it has its own time, within the task's")
            review.dismiss()
            wait(0.1)
            precondition(answer == .closed && !CardVoice.shared.describing,"and closes")
        }
        // The executor is told once, when the card has been read out and not before, so it can read the screen again.
        for (same,lease) in [(false,nil),(true,nil),(false,5.9)] as [(Bool,TimeInterval?)] {
            let review = AgentReview()
            var told = 0
            var answer:ReviewAnswer?
            Task { @MainActor in
                answer = await review.ask(.quit,detail:"Notes",notBefore:.now.advanced(by:.seconds(8)),lead:same ? ReRead.renewLead : nil,
                                          same:same,lease:lease,brief:lease == nil ? nil : "Quit Notes.",readOut:{ told += 1 })
            }
            wait(0.3)
            precondition(review.showing && told == 0,"not while the card is read")
            precondition(words().hasPrefix(same ? "Still: Quit this app? Notes." : lease != nil ? "Quit Notes. Tab, Return, or Escape." : "Review card. Quit this app?"),
                         "a second card is short, and a short one says only what it is and its keys")
            precondition(lease == nil || review.secondsLeft < 5.9,"a short card closes with its reading")
            say(true)
            precondition(told == 1 && review.showing,"once, when it has been read")
            review.dismiss()
            wait(0.1)
            precondition(answer == .closed && told == 1,"and never again")
        }
        // A press that is not the person's own hand (a dwell, a voice command) counts only once the action and target
        // have been said.
        for lease in [nil,5.9] as [TimeInterval?] {
            let review = AgentReview()
            var answer:ReviewAnswer?
            Task { @MainActor in
                answer = await review.ask(.quit,detail:"Quit Notes",notBefore:.now.advanced(by:.seconds(8)),lease:lease,brief:lease == nil ? nil : "Quit Notes.")
            }
            wait(1.2)
            review.pressForCheck(true)
            CardVoice.progressForCheck?(0.05)
            review.pressForCheck(true)
            wait(0.1)
            precondition(answer == nil && review.showing,"not before the card has said what it is")
            CardVoice.progressForCheck?(lease == nil ? 0.99 : 0.4)
            review.pressForCheck(true)
            wait(0.1)
            precondition(answer == .approved,"and then it counts")
            say(true)
        }
        // Sound off, or speech that failed: the reason is shown, and an assistive press waits its usual second.
        for muted in [true,false] {
            let review = AgentReview()
            var answer:ReviewAnswer?
            var shown = ""
            announcedForCheck = { message,_ in shown = message }
            CardVoice.silentForCheck = muted
            Task { @MainActor in answer = await review.askRoutine(detail:"Open Notes") }
            // The press comes in the same turn as the reason, well inside the second it has to wait.
            if muted { SmokeWait.until { !shown.isEmpty } } else { wait(1.2); say(false) }
            precondition(shown == (muted ? SoundOutput.offLine : SoundOutput.unreadLine),"the card says why it was not heard")
            review.pressForCheck(true)
            wait(0.05)
            precondition(answer == nil && review.showing,"a card nobody heard is not a heard one")
            wait(1.1)
            review.pressForCheck(true)
            wait(0.4)
            precondition(answer == .approved,"then the guard every such press has")
            announcedForCheck = nil
            CardVoice.silentForCheck = nil
        }
        precondition(AgentReview.fromHardware(process:0,state:1) && !AgentReview.fromHardware(process:0,state:0) &&
                     !AgentReview.fromHardware(process:0,state:-1) && !AgentReview.fromHardware(process:42,state:1),"only the mouse itself is the person's hand")
        // The last card of a press that matters closes when the look after it is no longer fresh.
        let last = AgentReview()
        Task { @MainActor in _ = await last.ask(.quit,detail:"Quit Notes",notBefore:.now.advanced(by:.seconds(8)),answerTime:6.5) }
        wait(0.3)
        let read = ProcessInfo.processInfo.systemUptime
        say(true)
        let left = last.secondsLeft
        let spent = ProcessInfo.processInfo.systemUptime - read
        precondition(left <= 6.51 && left >= 6.49 - spent,"the last card has its real time")
        last.dismiss()
        checkCardOcclusion(say:say,wait:wait)
        checkCardGone(wait)
        checkFieldValues()
    }

    /// The look after an answer waits until the window server has dropped the card, for a quarter of a second at most.
    private func checkCardGone(_ wait:(TimeInterval) -> Void) {
        var results = [Bool](), asked = 0
        let start = ProcessInfo.processInfo.systemUptime
        var ended = start
        Task { @MainActor in
            results.append(await AgentReview.gone(7,listed:{ _ in asked += 1; return asked < 4 }))
            results.append(await AgentReview.gone(7,listed:{ _ in true }))
            ended = ProcessInfo.processInfo.systemUptime
        }
        SmokeWait.until { results.count == 2 }
        precondition(results == [true,false] && asked == 4,"it waits for the card to go, and not for ever")
        precondition(ended - start >= 0.25,"it gives the card its quarter of a second")
    }

    /// A window's text fields, sample text only: any changed value changes the digest, and a password is never read.
    private func checkFieldValues() {
        typealias F = SampleFields
        let first = F([0:F.Item("AXWindow",[1,2]),1:F.Item("AXTextField",[],"To Sam"),2:F.Item("AXGroup",[3]),3:F.Item("AXTextArea",[],"Hello")])
        func digest(_ change:(inout F) -> Void) -> Bool {
            var next = first
            change(&next)
            return FieldValues.same(FieldValues.digest(first,window:0),FieldValues.digest(next,window:0))
        }
        precondition(FieldValues.digest(first,window:0) != nil && digest { _ in },"the same fields are the same")
        precondition(!digest { $0.items[3]?.value = "Hello." } && !digest { $0.items[1]?.value = "To Pat" },"a changed message or recipient is not")
        precondition(!digest { $0.items[1]?.value = "To SamH"; $0.items[3]?.value = "ello" },"nor is text moved between them")
        precondition(!digest { $0.items[3]?.value = nil } && !digest { $0.items[2]?.children = [] },"nor a field that emptied or went")
        precondition(!digest { $0.items[3]?.fails = true },"nor one that can no longer be read")
        precondition(FieldValues.same(nil,nil) && FieldValues.same(nil,FieldValues.digest(first,window:0)),"fields that were never read refuse nothing")
        // Its own log: a copy of `first` would share the reads above.
        var password = F(first.items)
        password.items[1] = F.Item("AXTextField",[],"sample",subrole:"AXSecureTextField")
        var other = password
        other.items[1]?.value = "another"
        precondition(FieldValues.same(FieldValues.digest(password,window:0),FieldValues.digest(other,window:0)) && password.log.reads.contains("3 AXValue") &&
                     !password.log.reads.contains("1 AXValue"),"a password field is never read")
        var many = first
        many.items[0]?.children = Array(repeating:1,count:FieldValues.nodeLimit + 1)
        precondition(FieldValues.digest(many,window:0) == nil,"too much is not read")
    }

    /// The look taken while the card is still up: Proxa's own card may sit over the control it asks about, and nothing
    /// else may.
    private func checkCardOcclusion(say:(Bool) -> Void,wait:(TimeInterval) -> Void) {
        let review = AgentReview()
        Task { @MainActor in _ = await review.askRoutine(detail:"Open Notes") }
        wait(0.3)
        guard let card = review.windowForCheck else { preconditionFailure("the card shows") }
        func row(_ id:CGWindowID,_ pid:pid_t,_ frame:CGRect,_ layer:Int) -> [String:Any] {
            [kCGWindowNumber as String:id,kCGWindowOwnerPID as String:pid,kCGWindowLayer as String:layer,kCGWindowAlpha as String:1.0,
             kCGWindowBounds as String:["X":frame.minX,"Y":frame.minY,"Width":frame.width,"Height":frame.height]]
        }
        let place = CGRect(x:510,y:260,width:420,height:264), centre = CGPoint(x:720,y:400)
        let app = row(5,100,CGRect(x:200,y:100,width:1040,height:700),0)
        let own = row(CGWindowID(card.windowNumber),getpid(),place,3)
        precondition(PointerOcclusion.current([app]).target(centre,pid:100)?.id == 5,"the sample rows are read")
        precondition(PointerOcclusion.current([own,app]).target(centre,pid:100) == nil,"any other look stays strict: the card covers it")
        precondition(PointerOcclusion.behindOwnCard([own,app]).target(centre,pid:100)?.id == 5,"a control under Proxa's own card is still found")
        precondition(PointerOcclusion.behindOwnCard([own,row(9,200,place,3),app]).target(centre,pid:100) == nil,"another app's window over it still refuses")
        precondition(PointerOcclusion.behindOwnCard([row(CGWindowID(card.windowNumber),200,place,3),app]).target(centre,pid:100) == nil,"by owner, not by number")
        let plain = NSWindow(contentRect:place,styleMask:[.titled],backing:.buffered,defer:false)
        plain.isReleasedWhenClosed = false
        plain.orderBack(nil)
        precondition(PointerOcclusion.behindOwnCard([row(CGWindowID(plain.windowNumber),getpid(),place,0),app]).target(centre,pid:100) == nil,"an ordinary Proxa window still covers")
        plain.orderOut(nil)
        review.dismiss()
        say(true)
        precondition(PointerOcclusion.behindOwnCard([own,app]).target(centre,pid:100) == nil,"and only while the card is up")
    }
}

/// A made-up window for `checkFieldValues`.
private struct SampleFields:BrowserManual.Tree {
    struct Item {
        var role:String, children:[Int], value:String?, subrole:String?
        var fails = false
        init(_ role:String,_ children:[Int],_ value:String? = nil,subrole:String? = nil) {
            (self.role,self.children,self.value,self.subrole) = (role,children,value,subrole)
        }
    }
    final class Log { var reads = [String]() }
    var items:[Int:Item]
    let log = Log()
    init(_ items:[Int:Item]) { self.items = items }
    var bundle:String? { nil }
    var version:String? { nil }
    var locales:Set<String>? { nil }
    var urlHandler:PrivateWindow.URLHandler? { nil }
    func focused() throws -> (window:Int,focus:Int) { (0,0) }
    func text(_ node:Int,_ attribute:String) throws -> String? {
        log.reads.append("\(node) " + attribute)
        guard let item = items[node], !item.fails || attribute != "AXValue" else { throw CancellationError() }
        return attribute == "AXRole" ? item.role : attribute == "AXSubrole" ? item.subrole : attribute == "AXValue" ? item.value : nil
    }
    func flag(_ node:Int,_ attribute:String) throws -> Bool { false }
    func parent(_ node:Int) throws -> Int? { nil }
    func children(_ node:Int,limit:Int) throws -> [Int] { items[node]?.children ?? [] }
    func childrenCapped(_ node:Int,limit:Int) throws -> (nodes:[Int],cut:Bool) {
        let all = items[node]?.children ?? []
        return (Array(all.prefix(limit)),all.count > limit)
    }
    func frame(_ node:Int) throws -> CGRect? { nil }
    func writable(_ node:Int) throws -> Bool { false }
    func optionalFlag(_ node:Int,_ attribute:String) throws -> Bool? { nil }
}
