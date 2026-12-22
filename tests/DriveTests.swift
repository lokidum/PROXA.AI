import Foundation

func checkDriveCore() {
    checkPreviewEvidence()
    checkSpeechSafety()
    for miss in ["Shug hand templates","Shug Canva templates"] {
        check(ActionPolicy.galleryReading(miss,second:"Show Canva templates.") == "Show Canva templates","independent gallery evidence")
        for other in ["Open template one","Show templates","Proxa show Canva templates","Show Canva templates then click","Stop",""] {
            check(ActionPolicy.galleryReading(miss,second:other) == miss,"second recogniser cannot substitute other commands")
        }
    }
    for other in ["Proxa stop","Proxa Shug hand templates","Shug hand templates then open","Proxa go to the employment",""] {
        check(!ActionPolicy.needsGalleryReading(other),"no unrelated replay")
    }
    for miss in ["Proxa go to the employment","Proxa go to the end point","Peroxa, go to the endpoint","Proxa, go to the employment.","Proxa go to the end point?"] {
        check(ActionPolicy.premiereRetry(miss) && EditorTransport.parse(miss) == nil,"retry never authorises a press")
    }
    for other in ["go to the employment","Proxa go to the in point","Proxa go to the employment stop","Proxa go to the employment!!","Proxa go to the\nendpoint"] {
        check(!ActionPolicy.premiereRetry(other),"restricted editor retry")
    }
    check(ActionPolicy.preferredFinal(["Open","crime."],alternatives:[["Open"],["crime.","Chrome."]]) == "open chrome","only explicit Chrome alternative")
    check(ActionPolicy.preferredFinal(["Open crime."],alternatives:[["Open crime."]]) == "Open crime.","no unsupported correction")
    check(ActionPolicy.preferredFinal(["Move lift."],alternatives:[["Move left","Move right"]]) == "Move lift.","reject ambiguous directions")
    for text in ["Stop","Click send","Search for crime","Draft move lift","Proxa stop","Confirm open now"] {
        check(ActionPolicy.preferredFinal([text],alternatives:[["Open Chrome","Move left"]]) == text,"isolate alternatives")
    }
    check(ActionPolicy.navigation("Open Chrome.") == .launch("Chrome"),"direct Chrome")
    check(ActionPolicy.navigation("Open Mail") == .launch("Mail"),"direct Mail")
    check(ActionPolicy.navigation("Open new tab") == .browser(.newTab),"direct tab")
    check(ActionPolicy.navigation("Search for coastal walks") == .browser(.search("coastal walks")),"direct search")
    check(ActionPolicy.navigation("search for Canva") == .browser(.searchCanva(.home,follow:false)),"direct Canva search")
    check(ActionPolicy.navigation("click the first result") == .followCanva,"bounded follow-up")
    for raw in ["send message","open crime","delete file","I said open Chrome","open Terminal","search for my password","search for 123456789","confirm open now","click","open Chrome then send"] {
        check(ActionPolicy.navigation(raw) == nil,"reject untrusted direct action")
    }
    for (text,fast) in [("Open Chrome",true),("Proxa, show grid",true),("New tab",true),("Search for blue",false),("Move left",false),("Draft hello",false)] {
        var session = VoiceSession()
        let id = session.start(handsFree:true,now:0,drive:true)
        _ = session.receive(text,final:false,failed:false,id:id,now:0.1)
        _ = session.audio(0,duration:0.18,id:id,now:0.28)
        let effect = session.audio(0,duration:0.18,id:id,now:0.46)
        check(effect == (fast ? .finishInput : .none),"endpoint requests only a final")
        check(session.receive("Stop",final:false,failed:false,id:id,now:0.47) == .stop,"Stop wins during endpoint")
    }
    for phrase in ["Open Chrome.", "Open Google Chrome"] {
        check(Drive.navigationRequest(phrase).flatMap(Command.parse) == .launch("Chrome"),"Chrome review shortcut")
    }
    for phrase in ["New tab", "Open a new tab.", "Open new tab"] {
        check(Drive.navigationRequest(phrase).flatMap(Command.parse) == .browser(.newTab),"new tab review shortcut")
    }
    for phrase in ["I said open Chrome", "open Chrome then click", "Open Mail", "confirm open now", "search for cats", "click", "new tab and send"] {
        check(Drive.navigationRequest(phrase) == nil,"only exact reviewed shortcuts")
    }
    for text in ["click", "open Mail", "I said Proxa move", "Proxa", "Proxamax click", ""] {
        check(Drive.addressed(text) == nil,"ignore unaddressed speech")
    }
    check(Drive.addressed("Proxa, move right 10") == "move right 10","wake command")
    check(Drive.addressed("Proxy. Open Mail") == "Open Mail","recognised name")
    check(Drive.addressed("Peroxa, move right 50.") == "move right 50.","local speech rendering")
    for phrase in ["yes","Proxa confirm open later","Proxy confirm open","Proxa confirm search","please Proxa confirm open"] {
        check(!Drive.confirms(phrase,action:"Open"),"reject stale, fuzzy or mismatched approval")
    }
    check(Drive.confirms("Proxa, confirm open.",action:"Open"),"exact review")
    check(Drive.confirms("Confirm search now.",action:"Search"),"exact active search phrase")
    check(Drive.confirms("Confirm open now!",action:"Open"),"exact active open phrase")
    for phrase in ["Confirm search", "Confirm open now", "please confirm search now", "Confirm search now and open", "confirm my search now"] {
        check(!Drive.confirms(phrase,action:"Search"),"no vague or unrelated approval")
    }
    for action in ["Send","Click","Copy","Drag","Delete"] {
        check(!Drive.confirms("Confirm " + action + " now",action:action),"never authorise a sensitive action")
    }
    check(Drive.addressed("Confirm search now") == nil,"outside approval the phrase cannot address Drive")
    check(!Drive.confirms("Proxa confirm click",action:"Click"),"pointer manual")
    let area = CGRect(x:-900,y:100,width:900,height:600)
    check(Drive.point(1,in:area) == CGPoint(x:-750,y:600),"upper left")
    check(Drive.point(9,in:area) == CGPoint(x:-150,y:200),"lower right")
    check(Drive.clamp(CGPoint(x:500,y:-400),in:area) == CGPoint(x:-1,y:100),"screen bounds")
    check(Drive.nextScreenIndex(after:nil,count:0) == nil && Drive.nextScreenIndex(after:0,count:0) == nil,"no displays, no next screen")
    check(Drive.nextScreenIndex(after:0,count:1) == 0,"one display wraps to itself")
    check(Drive.nextScreenIndex(after:0,count:2) == 1 && Drive.nextScreenIndex(after:1,count:2) == 0,"two displays swap")
    check(Drive.nextScreenIndex(after:nil,count:3) == 1 && Drive.nextScreenIndex(after:2,count:3) == 0,"an unknown display starts from the first")
    let hint = CGSize(width: 315, height: 164)
    for display in [area, CGRect(x: 10, y: -900, width: 1440, height: 840)] {
        for x in [display.minX, display.midX, display.maxX - 1] {
            for y in [display.minY, display.midY, display.maxY - 1] {
                let point = CGPoint(x: x, y: y)
                for fixed in [false, true] {
                    let placed = CoachPlacement.frame(at: point, size: hint, in: display, fixed: fixed, avoiding: [])
                    check(placed.map { display.contains($0) && !$0.contains(point) } == true, "coach stays on display and clear of tip")
                }
            }
        }
    }
    let rail = CGRect(x: -570, y: 200, width: 70, height: 300)
    let alternate = CoachPlacement.frame(at: CGPoint(x:-660,y:480), size:hint, in:area, fixed:false, avoiding:[rail])
    check(alternate.map { !$0.intersects(rail) } == true, "coach avoids rail")
    check(CoachPlacement.frame(at:.zero,size:hint,in:area,fixed:true,avoiding:[area]) == nil, "never cover controls")
    check(CoachPlacement.frame(at:.zero,size:hint,in:CGRect(x:0,y:0,width:280,height:90),fixed:false,avoiding:[]) == nil, "hide if display too small")
    var session = VoiceSession()
    let id = session.start(handsFree:true,now:0)
    check(!session.canRenewSilence(now:11),"missing buffers never renew")
    _ = session.audio(0,duration:0.1,id:id,now:10.9)
    check(session.canRenewSilence(now:11.1),"healthy quiet session rolls over")
    check(!session.canRenewSilence(now:12),"stalled audio")
    _ = session.audio(0.3,duration:0.1,id:id,now:11.1)
    check(!session.canRenewSilence(now:11.2),"do not cut off new speech")
    _ = session.receive("Proxa",final:false,failed:false,id:id,now:11.2)
    check(!session.canRenewSilence(now:11.3),"preserve partial speech")
    session.cancel()
    check(!session.canRenewSilence(now:11.4),"no restart after stop")
    let held = session.start(handsFree:false,now:0)
    _ = session.audio(0,duration:0.1,id:held,now:11)
    check(!session.canRenewSilence(now:11.1),"held command stays manual")
}

func checkSpeechSafety() {
    var delivery = SpeechDelivery()
    check(delivery.requestFinalTranscript() && !delivery.requestFinalTranscript(), "request one final")
    check(delivery.deliverFinalTranscriptIfNeeded() && !delivery.deliverFinalTranscriptIfNeeded(), "deliver one final")
    var early = SpeechDelivery()
    check(early.deliverFinalTranscriptIfNeeded() && !early.requestFinalTranscript(), "early final blocks release")
    var recovery = DriveRecovery()
    check(recovery.nextDelay() == 500 && recovery.nextDelay() == 1500, "bounded Drive retry delays")
    check(recovery.nextDelay() == nil && recovery.nextDelay() == nil, "exhausted recovery stays off")

    let hints = DictationHints(["Talia","New South Wales","Nunik","Unneeded"], budget: 29)
    check(hints.terms == ["Talia","New South Wales","Nunik"],"budget at entry boundary")
    check(hints.likelyEcho("Talia, New South Wales, Nunik."),"three consecutive hints")
    check(hints.likelyEcho("Nunik Nunik Nunik!"),"looped hint")
    for text in ["Nunik Nunik", "New South Wales", "Talia, Nunik, New South Wales", "Talia, New South Wales, Nunik tomorrow", ""] {
        check(!hints.likelyEcho(text),"ordinary dictated words stay intact")
    }
    check(DictationHints(["😀","box"],budget:1).terms.isEmpty,"no split UTF16 entry")
    var session = VoiceSession()
    var now = 0.0
    for _ in 0..<12 {
        let id = session.start(handsFree:true,now:now)
        now += 11.1
        _ = session.audio(0, duration:0.1, id:id, now:now)
        check(session.canRenewSilence(now:now),"healthy silence for two simulated minutes")
        session.cancel()
        check(session.receive("Proxa open Chrome",final:true,failed:false,id:id,now:now) == .none,"no stale final after rollover")
    }
    let interrupted = session.start(handsFree:true,now:0)
    _ = session.receive("Proxa open",final:false,failed:false,id:interrupted,now:1)
    check(session.receive("",final:false,failed:true,id:interrupted,now:2) == .review("Proxa open"),"partial commands require review")
    let next = session.start(handsFree:true,now:3)
    check(session.receive("Proxa open Mail",final:true,failed:false,id:interrupted,now:4) == .none,"never replay old command")
    check(session.receive("Proxa open Chrome",final:true,failed:false,id:next,now:5) == .run("Proxa open Chrome"),"fresh command")
    check(session.receive("Proxa open Chrome",final:true,failed:false,id:next,now:5) == .none,"no duplicate automatic final")
    let stop = session.start(handsFree:true,now:6)
    check(session.receive("Draft Nunik Nunik Nunik Peroxa stop",final:false,failed:true,id:stop,now:7) == .stop,"raw Stop beats echo review and recognition errors")
    check(GuidedCheck.confirmsStop("Peroxa, stop.") && !GuidedCheck.confirmsStop("draft Peroxa stop"),"exact local alias in practice")
}

private func checkPreviewEvidence() {
    let raw = "Proxa preview then open Canva post templates"
    let parts = ["Proxa preview","then open Canva","post templates"]
    let alternatives = [["Proxa open preview"],["then open Canva"],["poster templates"]]
    let exact = "Proxa, open Preview, then open Canva poster templates."
    check(ActionPolicy.needsPreviewReading(parts,alternatives:alternatives),"complete evidence permits a second reading")
    check(ActionPolicy.needsPreviewReading([raw],alternatives:[["Proxa open Preview then open Canva poster templates"]]),"single segment evidence")
    for bad in [[[],[],["poster templates"]],[["Proxa open preview"],[],[]],
                [["Proxa open preview"],["stop"],["poster templates"]],
                [["Proxa open preview","Proxa open Notes"],[],["poster templates"]],
                [["Proxa open preview"],[],["poster templates","Instagram post templates"]],[]] {
        check(!ActionPolicy.needsPreviewReading(parts,alternatives:bad),"never invent missing evidence")
    }
    for bad in ["preview then open Canva post templates","Proxy preview then open Canva post templates",
                "Proxa preview then open Canva Instagram post templates",raw+" then send",raw+" Proxa stop",
                "Proxa preview then open Canva post templates\n","Proxa preview then open Canva post templates."] {
        check(!ActionPolicy.needsPreviewReading([bad],alternatives:[[exact]]),"limit second pass to bounded complete speech")
        check(ActionPolicy.previewReading(bad,second:exact) == bad,"no changes outside allowed first reading")
    }
    for valid in [exact,"Proxa open Preview then open Canva poster templates"] {
        check(ActionPolicy.previewReading(raw,second:valid) == valid,"full final with exact wake and destination")
        check(DrivePair.parse(valid) == .request("Preview",.canva(.posters)),"use existing pair parser")
    }
    for second in ["",raw,"Stop","Proxa stop",exact+" Proxa stop",exact+" and click",
                   "Proxa open Notes then open Canva poster templates","Proxa open Preview then open Canva post templates",
                   "Proxa open Preview then open Canva Instagram post templates","open Preview then open Canva poster templates",
                   "Proxy open Preview then open Canva poster templates","Proxa open Preview then open Canva poster templates\n",
                   "Proxa open Preview then open Canva posters","Proxa preview then open Canva poster templates"] {
        check(ActionPolicy.previewReading(raw,second:second) == raw,"do not substitute other recognised instructions")
    }
}
