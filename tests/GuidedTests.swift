import Foundation

private func checkSegmentTiming() {
    let invalid: [(TimeInterval,TimeInterval)] = [
        (-0.1,0.8), (-.infinity,0.8), (.nan,0.8), (.infinity,.infinity),
        (1.4,1.3), (1.4,.nan), (1.4,.infinity), (1.4,-.infinity)
    ]
    for (start,end) in invalid {
        var wake = GuidedCheck.WakeGate()
        var bare = GuidedCheck.SegmentStop()
        _ = wake.interruption("Proxa",final:true,start:0,end:0.8)
        _ = bare.interruption("Draft bus",final:true,start:0,end:0.8)
        check(wake.interruption("Stop",final:false,start:start,end:end) == nil,"invalid Stop interval cannot complete wake pair")
        check(bare.interruption("Stop",final:true,start:start,end:end) == nil,"invalid Stop interval cannot interrupt dictation")
        var badWake = GuidedCheck.WakeGate()
        var badBare = GuidedCheck.SegmentStop()
        _ = badWake.interruption("Proxa",final:true,start:start,end:end)
        _ = badBare.interruption("Draft bus",final:true,start:start,end:end)
        check(badWake.interruption("Stop",final:true,start:1.7,end:2) == nil,"invalid first interval cannot supply wake evidence")
        check(badBare.interruption("Stop",final:false,start:1.7,end:2) == nil,"invalid first interval cannot establish a pause")
    }
    for start in [(0.8).nextDown, 0.8, (2.0).nextDown, 2.0] {
        var wake = GuidedCheck.WakeGate()
        _ = wake.interruption("Proxa",final:true,start:0,end:0.8)
        let expected = start >= 0.8 && start < 2 ? "Proxa Stop" : nil
        check(wake.interruption("Stop",final:false,start:start,end:start) == expected,"split wake requires a non-overlapping gap below 1.2 seconds")
    }
    for final in [false,true] {
        for start in [0.6, 0.65, 0.75, (1.0).nextDown, 1.0, 3.0] {
            var gate = GuidedCheck.SegmentStop()
            _ = gate.interruption("Draft bus",final:true,start:0,end:0.65)
            let expected = start >= 1 ? "STOP!" : nil
            check(gate.interruption("STOP!",final:final,start:start,end:start+0.1) == expected,"keep bus stop together unless speech resumed after 350 ms")
            if expected != nil {
                check(gate.interruption("Stop",final:true,start:4,end:5) == nil,"a bare interruption is delivered once per capture")
            }
        }
    }
    for (first,final) in [("",true), ("   ",true), ("Draft bus",false)] {
        var gate = GuidedCheck.SegmentStop()
        _ = gate.interruption(first,final:final,start:0,end:1)
        check(gate.interruption("Stop",final:false,start:2,end:3) == nil,"only a nonempty final establishes a new speech boundary")
    }
    for phrase in ["Proxa stop", "Please stop", "Stop tomorrow", "bus stop", "Open Chrome"] {
        var gate = GuidedCheck.SegmentStop()
        _ = gate.interruption("Earlier speech",final:true,start:0,end:1)
        check(gate.interruption(phrase,final:true,start:2,end:3) == nil,"segment interruption accepts bare Stop only")
    }
    typealias Word = GuidedCheck.SegmentStop.Word
    let search = Word(text:"Search",start:0,end:0.6)
    let stop = Word(text:"Stop",start:1.2,end:1.5)
    let signs = Word(text:"signs",start:1.5,end:1.8)
    var utterance = GuidedCheck.SegmentStop()
    check(utterance.interruption(words:[search,stop,signs],combined:"Search stop signs",final:false) == nil,"interior Stop stays literal")
    check(utterance.interruption(words:[stop],combined:"Search Stop",final:false) == nil,"no persistent volatile timing")
    _ = utterance.interruption(words:[search],combined:"Search",final:true)
    _ = utterance.interruption(words:[],combined:"Search",final:true)
    check(utterance.interruption(words:[stop],combined:"Search for coastal walks Stop",final:false) == "Stop","empty final cannot erase an interruption")
    for gap in [0.1, 0.6] {
        var note = GuidedCheck.SegmentStop()
        let bus = Word(text:"bus",start:0,end:stop.start - gap)
        let result = note.interruption(words:[bus,stop],combined:"bus stop",final:false,literalNote:true)
        check(result == (gap > 0.35 ? "Stop" : nil), "literal notes distinguish a paused interruption from adjacent words")
    }
    var wakeWords = GuidedCheck.SegmentStop()
    check(wakeWords.interruption(words:[Word(text:"Proxa",start:0,end:0.6),stop],combined:"Proxa Stop",final:true) == "Proxa Stop","retain exact wake evidence across a pause")
    var revised = GuidedCheck.SegmentStop()
    check(revised.interruption("Stop",final:false,start:0,end:0.3) == nil,"the initial Stop belongs to normal recognition")
    _ = revised.interruption("Draft",final:true,start:0,end:0.5)
    _ = revised.interruption("bus",final:true,start:1,end:1.5)
    check(revised.interruption("stop",final:true,start:1.6,end:2) == nil,"measure the pause from the latest final")
}

private func checkPausedStopPhrases() {
    typealias Word = GuidedCheck.SegmentStop.Word
    let prefix = Word(text:"bus",start:0.3,end:0.65)
    for (first,second) in [("Stop","please"), ("Stop","now"), ("Please","stop")] {
        let phrase = first + " " + second
        let combined = "Search for bus " + phrase
        for final in [false,true] {
            for start in [0.65, (1.0).nextDown, 1.0, 1.1] {
                let pair = [Word(text:first,start:start,end:1.2), Word(text:second,start:1.2,end:1.5)]
                let single = [Word(text:phrase,start:start,end:1.5)]
                for suffix in [pair,single] {
                    for committed in [false,true] {
                        var gate = GuidedCheck.SegmentStop()
                        if committed {
                            _ = gate.interruption(words:[prefix],combined:"Search for bus",final:true)
                        }
                        let words = committed ? suffix : [prefix] + suffix
                        let signal = gate.interruption(words:words,combined:combined,final:final)
                        let expected = start >= 1 ? Command.normal(phrase) : nil
                        check(signal.map(Command.normal) == expected,"require 350 ms before the complete Stop phrase")
                        if expected != nil {
                            check(gate.interruption(words:words,combined:combined,final:true) == nil,"deliver a paused phrase only once")
                        }
                    }
                }
            }
        }
        let suffix = [Word(text:first,start:1,end:1.2), Word(text:second,start:1.2,end:1.5)]
        var revision = GuidedCheck.SegmentStop()
        _ = revision.interruption(words:[prefix],combined:"Draft bus",final:false)
        check(revision.interruption(words:suffix,combined:"Draft bus " + phrase,final:true) == nil,"discard the timing of a revised draft")
        var note = GuidedCheck.SegmentStop()
        check(note.interruption(words:[prefix] + suffix,combined:"bus " + phrase,final:true,literalNote:true).map(Command.normal) == Command.normal(phrase),"support a separate interruption in a literal note")
        for (start,end) in [(1.1,1.5), (1.2,1.1), (Double.nan,1.5), (1.2,Double.infinity)] {
            var invalid = GuidedCheck.SegmentStop()
            let words = [prefix,suffix[0],Word(text:second,start:start,end:end)]
            check(invalid.interruption(words:words,combined:combined,final:true) == nil,"reject overlapping or invalid modifier timing")
        }
    }
    for start in [0.9,1.6] {
        var gate = GuidedCheck.SegmentStop()
        let words = [prefix,Word(text:"stop",start:0.65,end:0.9),Word(text:"please",start:start,end:1.8)]
        check(gate.interruption(words:words,combined:"bus stop please",final:true,literalNote:true) == nil,"a pause after bus stop does not interrupt a literal note")
    }
}

private func checkExtendedWakeStop() {
    for ending in ["please", "now"] {
        let tail = "Stop, " + ending + "!"
        for final in [false, true] {
            for prefix in ["PROXA", "Open Chrome, Proxa"] {
                let phrase = prefix + " " + tail
                var gate = GuidedCheck.WakeGate()
                let signal = gate.interruption(phrase,final:final,start:0,end:2)
                check(signal?.lowercased() == "proxa stop" && gate.embedded,"strip the command and polite ending without standalone credit")
                check(gate.interruption(phrase,final:true,start:0,end:2) == nil,"extended wake stops only once")
                check(GuidedCheck.StopEvidence(phrase) != .wake,"extended speech cannot pass the exact wake fixture")

                var split = GuidedCheck.WakeGate()
                check(split.interruption(prefix,final:true,start:0,end:1) == nil,"wait for the interruption after the wake name")
                let joined = split.interruption(tail,final:final,start:1.1,end:2)
                check(joined?.lowercased() == "proxa stop" && split.embedded,"join a confirmed wake to an extended Stop only")
            }
            for text in [tail, "Proxy " + tail, "Proxa stop tomorrow", "Proxa " + tail + " open Notes", "Draft bus " + tail] {
                var gate = GuidedCheck.WakeGate()
                check(gate.interruption(text,final:final,start:0,end:2) == nil,"reject unrelated or unaddressed speech")
            }
        }
        for (confirmed, start) in [(false,1.1), (true,0.9), (true,2.2), (true,4.0)] {
            var gate = GuidedCheck.WakeGate()
            _ = gate.interruption("Proxa",final:confirmed,start:0,end:1)
            check(gate.interruption(tail,final:true,start:start,end:5) == nil,"reject revised, overlapping or stale wake prefixes")
        }
    }
}

func runGuidedTests() {
    checkExtendedWakeStop()
    checkSegmentTiming()
    checkPausedStopPhrases()
    for split in [true,false] {
        var gate = GuidedCheck.WakeGate()
        for text in ["Draft bus stop", "Proxy stop", "Stop", "Open Chrome", "Proxa stop tomorrow"] {
            check(gate.interruption(text,final:true,start:0,end:1) == nil,"secondary recogniser cannot act on an ordinary segment")
        }
        if split { check(gate.interruption("Proxa,",final:true,start:0,end:1) == nil,"wake alone is not a cancellation") }
        check(gate.interruption(split ? "Stop!" : "Proxa stop",final:false,start:1,end:2) == (split ? "Proxa, Stop!" : "Proxa stop"),"wake interrupts after previous final segments")
        check(gate.embedded,"earlier speech excludes standalone credit")
        check(gate.interruption("Proxa stop",final:true,start:0,end:1) == nil,"wake delivered once")
    }
    for final in [true, false] {
        for text in ["New tab Proxa stop", "Open Chrome, PROXA. STOP!", "Draft this. Proxa, stop."] {
            var gate = GuidedCheck.WakeGate()
            let signal = gate.interruption(text, final:final, start:0, end:2)
            check(gate.embedded,"suffix is an interruption within speech")
            check(signal?.lowercased() == "proxa stop", "only the exact wake suffix leaves the monitor")
            check(gate.interruption("Proxa stop", final:true, start:0, end:3) == nil, "one interruption per capture")
            check(GuidedCheck.StopEvidence(text) != .wake, "mixed speech is not standalone wake evidence")
        }
        for text in ["Draft bus stop", "New tab proxy stop", "Open Chrome stop", "New tab Proxa stop tomorrow",
                     "Open Chrome Proxa nonstop", "Draft preproxa stop", "Search for Proxa bus stop"] {
            var gate = GuidedCheck.WakeGate()
            check(gate.interruption(text, final:final, start:0, end:2) == nil, "no inferred wake suffix")
        }
        var split = GuidedCheck.WakeGate()
        check(split.interruption("New tab, Proxa", final:final, start:0, end:1) == nil, "no cancellation on a name")
        let next = split.interruption("Stop!", final:false, start:1.1, end:1.5)
        check(split.embedded == final,"only a confirmed mixed prefix marks a split interruption")
        var standalone = GuidedCheck.WakeGate()
        _ = standalone.interruption("Proxa",final:final,start:0,end:0.5)
        let match = standalone.interruption(final ? "Stop" : "Proxa stop",final:false,start:0.6,end:1)
        check(match != nil && !standalone.embedded,"standalone wake across revisions and segments")
        check(next == (final ? "Proxa Stop!" : nil), "only a confirmed name can join the next segment")
    }
    for gap in [-0.1, 1.2, 3] {
        var split = GuidedCheck.WakeGate()
        _ = split.interruption("New tab Proxa", final:true, start:0, end:1)
        check(split.interruption("Stop", final:true, start:1 + gap, end:5) == nil, "reject stale or overlapping mixed wake")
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
