import Foundation

func runGuidedNoiseTests() {
    var guidedCheck = GuidedCheck()
    check(guidedCheck.sampleName == "VoiceCheck","initial sample")
    for phrase in ["wait","cancel","random stop","do not stop","draft Proxa stop"] {
        check(VoiceSession.interrupts(phrase) && !GuidedCheck.confirmsStop(phrase),"cancel safely without granting a pass")
    }
    for phrase in ["Stop!", "Proxa, stop.", "Proxy stop", "Pro xa stop", "Prox ah stop", "please stop"] {
        check(VoiceSession.interrupts(phrase) && GuidedCheck.confirmsStop(phrase),"recognised Stop")
    }
    check(VoiceSession.interrupts("Open Mail pro is stop now") && GuidedCheck.confirmsStop("Pro is stop"),"Australian synthetic split Stop")
    check(!GuidedCheck.confirmsStop("Open Mail pro is stop") && Drive.addressed("Pro is open Mail") == nil,"Stop alias cannot authorise commands")
    check(!Drive.confirms("Pro is confirm search",action:"Search"),"Stop alias cannot approve")
    typealias Evidence = GuidedCheck.StopEvidence
    check(Evidence("Stop!") == .bare && Evidence("Proxa, stop.") == .wake,"literal fixture evidence")
    for phrase in ["Pro is stop","Proxy stop","please stop","stop now"] {
        check(Evidence(phrase) == .recognisedVariant,"accepted variants are not exact fixture matches")
    }
    let split = "Proro is stop"
    check(Evidence(split) == .driveVariant && !GuidedCheck.confirmsStop(split),"Drive cancellation cannot pass practice")
    check(Drive.addressed("Proro is open Chrome") == nil && !Drive.confirms("Proro is confirm search",action:"Search"),"Drive split has no authority")
    check(!VoiceSession.containsWakeStop(["proro","is","stop"]),"shared meeting wake set stays fixed")
    for phrase in ["draft Proro is stop now", "Open Chrome, proro is stop"] {
        check(!VoiceSession.interrupts(phrase) && Evidence(phrase) == .other,"non-Drive payload unaffected")
        for pause in VoiceSession.Pause.allCases {
            for final in [true,false] {
                var capture = VoiceSession()
                let old = capture.start(handsFree:true,now:0,drive:true)
                let id = capture.start(handsFree:true,now:0,pause:pause,drive:true)
                check(capture.receive(phrase,final:final,failed:false,id:old,now:1) == .none,"stale split ignored")
                check(capture.receive(phrase,final:final,failed:false,id:id,now:1) == .stop,"split stops Drive before command")
                check(capture.receive("open Chrome",final:true,failed:false,id:id,now:2) == .none,"cannot dispatch after split")
            }
        }
    }
    for phrase in ["Proro is stopping","Proro island stop now","Proro is almost stop","Write prorogue is stop"] {
        check(!VoiceSession.interrupts(phrase,driveInput:true),"no fuzzy Drive interruption")
    }
    let timeID = guidedCheck.begin()!
    guidedCheck.audio(timeID)
    guidedCheck.receive(.final("What time is it?"),id:timeID)
    check(guidedCheck.sampleName == "StopCheck","long Stop first")
    for miss in ["Proxa stock","some other words","please don't stop the music"] {
        let attempt = guidedCheck.begin()!
        guidedCheck.audio(attempt)
        guidedCheck.receive(.final(miss),id:attempt)
        check(guidedCheck.retryStop && guidedCheck.step == .stop,"miss keeps Stop pending")
        check(!GuidedCheck.stopFeedback(miss).contains(miss),"feedback omits transcript")
    }
    check(guidedCheck.sampleName == "ShortStopCheck","short retry matches prompt")
    let retry = guidedCheck.begin()!
    guidedCheck.audio(retry)
    guidedCheck.receive(.spokenStop,id:retry)
    check(!guidedCheck.retryStop && guidedCheck.step == .passed,"retry needs recognised interruption")
    let phrase = "What time is it?"
    for guided in [true,false] {
        var capture = VoiceSession()
        let id = capture.start(handsFree:true,now:0,limit:15,guidedTime:guided)
        check(capture.receive(phrase,final:false,failed:false,id:id,now:1) == .none,"partial never runs")
        for i in 1...8 {
            let effect = capture.audio(i.isMultiple(of:2) ? 0.012 : 0.02,duration:0.1,id:id,now:1+Double(i)/10)
            check(effect == .none,"wait for stable practice phrase")
        }
        check(capture.audio(0.012,duration:0.1,id:id,now:1.9) == (guided ? .finishInput : .none),"only practice can finish over changing noise")
        check(capture.receive("Proxa stop",final:false,failed:false,id:id,now:2) == .stop,"interrupt during finalisation")
    }
    var capture = VoiceSession()
    let id = capture.start(handsFree:true,now:0,limit:15,guidedTime:true)
    _ = capture.receive("What time",final:false,failed:false,id:id,now:10)
    check(capture.audio(0.02,duration:0.1,id:id,now:13) == .none,"incomplete phrase stays open")
    check(capture.tick(id:id,now:14.1) == .finishInput,"request final before practice timeout")
    check(capture.receive("",final:false,failed:true,id:id,now:15) == .review("What time"),"failure remains unverified")
    let held = capture.start(handsFree:false,now:0,limit:15,guidedTime:true)
    _ = capture.receive(phrase,final:false,failed:false,id:held,now:1)
    check(capture.audio(0.02,duration:0.1,id:held,now:3) == .none,"held key keeps control")
    check(Command.parse("Switch to Preview then Finder") == .appRoute(["Preview","Finder"]),"route command")
    check(Command.parse("Draft switch to Preview then Finder") == .draft("switch to Preview then Finder"),"literal route draft")
}
