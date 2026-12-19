import Foundation

func runGuidedTests() {
    for split in [true,false] {
        var gate = GuidedCheck.WakeGate()
        for text in ["Draft bus stop", "Proxy stop", "Stop", "Open Chrome", "Proxa stop tomorrow"] {
            check(gate.interruption(text,final:true,start:0,end:1) == nil,"secondary recogniser cannot act on an ordinary segment")
        }
        if split { check(gate.interruption("Proxa,",final:true,start:0,end:1) == nil,"wake alone is not a cancellation") }
        check(gate.interruption(split ? "Stop!" : "Proxa stop",final:false,start:1,end:2) == (split ? "Proxa, Stop!" : "Proxa stop"),"wake interrupts after previous final segments")
        check(gate.interruption("Proxa stop",final:true,start:0,end:1) == nil,"wake delivered once")
    }
    var wakeSequence = GuidedCheck.WakeGate()
    check(wakeSequence.interruption("Proxa",final:false,start:0,end:1) == nil && wakeSequence.interruption("Stop",final:true,start:1,end:2) == nil,"revised partial cannot create wake evidence")
    check(wakeSequence.interruption("Proxa",final:true,start:0,end:1) == nil && wakeSequence.interruption("Draft",final:true,start:1,end:1.2) == nil &&
          wakeSequence.interruption("Stop",final:true,start:1.2,end:2) == nil,"intervening segments break the wake pair")
    for blank in [false,true] {
        var gate = GuidedCheck.WakeGate()
        _ = gate.interruption("Proxa",final:true,start:0,end:1)
        if blank { _ = gate.interruption("",final:true,start:1,end:1.1) }
        check(gate.interruption("Stop",final:true,start:blank ? 1.1 : 3,end:4) == nil,"empty or distant segments break exact wake evidence")
    }
    var voice = VoiceSession()
    let recording = voice.start(handsFree:true,now:0,limit:15)
    check(voice.release(now:14.9) == .finishInput, "finish just before rehearsal deadline")
    check(voice.tick(id:recording,now:15.1) == .none, "recording limit cannot cancel finalisation")
    check(voice.receive("What time is it?",final:true,failed:false,id:recording,now:16) == .run("What time is it?"),"late rehearsal final")
    let timed = voice.start(handsFree:true,now:0,limit:15)
    _ = voice.receive("open Notes",final:false,failed:false,id:timed,now:14)
    check(voice.tick(id:timed,now:15) == .review("open Notes"),"unfinished rehearsal never executes")
    var practice = GuidedCheck()
    check(practice.step == .time && !practice.active && !practice.hasAudio, "practice starts idle")
    let first = practice.begin()!
    check(practice.active && practice.begin() == nil, "one capture at a time")
    practice.audio(UUID())
    check(!practice.hasAudio, "ignore unrelated audio")
    check(practice.receive(.final("time"), id: first) && practice.step == .time && !practice.active, "time needs audio")
    practice.audio(first)
    check(!practice.hasAudio, "ignore audio after capture")
    for event in [GuidedCheck.Event.spokenStop, .failed, .final("open Finder"), .final("draft time")] {
        let id = practice.begin()!
        practice.audio(id)
        check(practice.receive(event, id: id) && !practice.active && practice.step == .time, "no pass for other events")
    }
    let interrupted = practice.begin()!
    practice.audio(interrupted)
    practice.cancel()
    check(!practice.active && !practice.hasAudio && practice.step == .time, "cancel clears capture")
    let time = practice.begin()!
    practice.audio(time)
    check(!practice.receive(.final("time"), id: interrupted) && practice.active, "late result cannot end a retry")
    check(practice.receive(.final("What time is it?"), id: time) && practice.step == .stop, "recognised time")
    check(!practice.receive(.spokenStop, id: time), "one result per attempt")
    let silent = practice.begin()!
    check(!practice.hasAudio && practice.receive(.spokenStop, id: silent) && practice.step == .stop, "stop needs fresh audio")
    let manual = practice.begin()!
    practice.audio(manual)
    practice.cancel()
    check(!practice.receive(.spokenStop, id: manual) && practice.step == .stop, "manual stop cannot pass")
    let literal = practice.begin()!
    practice.audio(literal)
    check(practice.receive(.final("Stop!"), id: literal) && practice.step == .stop, "requires actual spoken stop route")
    let spoken = practice.begin()!
    practice.audio(spoken)
    check(practice.receive(.spokenStop, id: spoken) && practice.step == .passed && !practice.active, "spoken stop passes")
    check(practice.begin() == nil, "passed practice cannot reopen without reset")
}
