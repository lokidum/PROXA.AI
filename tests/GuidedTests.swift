import Foundation

func runGuidedTests() {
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
