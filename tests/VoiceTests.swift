import Foundation

private func checkLiteralNotes() {
    var session = VoiceSession()
    for phrase in ["bus stop", "Next stop!", "The last stop", "Open Chrome", "Wait for me", "New tab"] {
        let id = session.start(handsFree:true, now:0, literalNote:true)
        check(session.receive(phrase,final:false,failed:false,id:id,now:1) == .none, "note partial stays open")
        check(session.receive(phrase,final:true,failed:false,id:id,now:2) == .run(phrase), "deliver literal words to the note recipient")
        check(session.receive(phrase,final:true,failed:false,id:id,now:3) == .none, "deliver each note once")
    }
    for phrase in ["Stop!", "Please stop", "Stop now", "Stop please", "Cancel", "Wait", "Proxa, stop",
                   "Note proxy stop here", "Open Chrome Prox a stop", "Note pro is stop", "Bus stop Proxa stop"] {
        for final in [true,false] {
            let id = session.start(handsFree:true, now:0, literalNote:true)
            check(session.receive(phrase,final:final,failed:false,id:id,now:1) == .stop, "reserved note cancellation")
            check(session.receive("late text",final:true,failed:false,id:id,now:2) == .none, "cancelled note cannot finish")
        }
    }
    let failed = session.start(handsFree:true, now:0, literalNote:true)
    _ = session.receive("bus stop",final:false,failed:false,id:failed,now:1)
    check(session.receive("",final:false,failed:true,id:failed,now:2) == .review("bus stop"), "failed note never commits")
    let cancelled = session.start(handsFree:true, now:0, literalNote:true)
    session.cancel()
    let regular = session.start(handsFree:true, now:0)
    check(session.receive("Proxa stop",final:false,failed:false,id:cancelled,now:1) == .none, "stale note cannot interrupt a later command")
    check(session.receive("Open Chrome",final:true,failed:false,id:cancelled,now:1) == .none, "stale note cannot become a command")
    check(session.receive("bus stop",final:false,failed:false,id:regular,now:1) == .stop, "ordinary cancellation fallback restored")
    check(VoiceSession.interrupts("bus stop",driveInput:true,literalNote:true), "literal note flag cannot weaken Drive")
}

private func checkInputContinuity() {
    var session = VoiceSession()
    let command = "Proxa confirm search"
    for (handsFree,drive) in [(false,false),(true,false),(true,true)] {
        func start() -> UUID { session.start(handsFree:handsFree,now:0,drive:drive) }
        for level in [0.0,0.002,0.025] {
            let late = start()
            _ = session.audio(level,duration:0.1,id:late,now:1)
            check(session.receive(command,final:true,failed:false,id:late,now:2.25) == .review(command),
                  "a delayed first final cannot run or arm key release after a gap")
            check(session.release(now:2.3) == .none,"key release cannot replay reviewed text")
            for stop in [false,true] {
                let id = start()
                _ = session.audio(level,duration:0.1,id:id,now:1)
                _ = session.receive("Proxa confirm",final:false,failed:false,id:id,now:1.1)
                check(session.audio(0.03,duration:0.1,id:id,now:2.25) == .finishInput,
                      "a fresh buffer cannot bridge disconnected inputs")
                let phrase = stop ? "Stop" : command
                check(session.receive(phrase,final:!stop,failed:false,id:id,now:2.3) == (stop ? .stop : .review(command)),
                      "a dropout allows immediate Stop and prevents command dispatch")
            }
            let timed = start()
            _ = session.audio(level,duration:0.1,id:timed,now:1)
            check(session.tick(id:timed,now:2.25) == .finishInput,"watchdog detects lost audio at any level")
            check(session.receive("Proxa stop",final:false,failed:false,id:timed,now:2.3) == .stop,
                  "wake Stop remains available while draining lost input")
        }

        for beforeFirstBuffer in [true,false] {
            let id = start()
            if !beforeFirstBuffer {
                _ = session.audio(0.002,duration:0.1,id:id,now:0.1)
                _ = session.receive("Open",final:false,failed:false,id:id,now:0.15)
            }
            check(session.inputInterrupted(id:id,now:0.2) == .finishInput,"a device change drains even during startup")
            check(session.inputInterrupted(id:id,now:0.21) == .none,"duplicate notifications cannot drain twice")
            check(session.receive("Open Chrome",final:true,failed:false,id:id,now:0.3) == .review("Open Chrome"),
                  "a changed input cannot complete an ordinary command")
            let next = start()
            check(session.inputInterrupted(id:id,now:0.4) == .none,"a previous engine cannot interrupt a new turn")
            check(session.receive("Stop",final:true,failed:false,id:id,now:0.5) == .none,"ignore old engine callbacks")
            _ = session.audio(0.02,duration:0.1,id:next,now:0.6)
            check(session.receive("Open Notes",final:true,failed:false,id:next,now:0.7) == (handsFree ? .run("Open Notes") : .hold),
                  "a clean turn uses only its own final")
            if !handsFree { check(session.release(now:0.8) == .run("Open Notes"),"new held command releases once") }
            check(session.release(now:0.9) == .none,"no repeated dispatch on release")
        }
        for stop in ["Stop","Proxa stop"] {
            let expiring = start()
            check(session.receive(stop,final:true,failed:false,id:expiring,now:VoiceSession.captureLimit,inputBroken:true) == .stop,
                  "a queued Stop wins over device loss at the exact deadline")
        }
        let changed = start()
        check(session.receive(command,final:true,failed:false,id:changed,now:0.1,inputBroken:true) == .review(command),
              "an engine notification blocks a final ahead of the main actor callback")
        let interrupted = start()
        _ = session.inputInterrupted(id:interrupted,now:0.1)
        check(session.receive("Proxa stop",final:false,failed:false,id:interrupted,now:0.2) == .stop,
              "a queued Stop still interrupts after an engine change")
    }
}

func runVoiceTests() {
    checkInputContinuity()
    var canva = VoiceSession()
    for value in ["bus stop","open Chrome","publish now"] {
        let phrase = "Proxa add a heading saying " + value
        let id = canva.start(handsFree:true,now:0,drive:true)
        check(canva.receive(phrase,final:false,failed:false,id:id,now:0.1) == .none, "Canva partial cannot press")
        check(canva.receive(phrase,final:true,failed:false,id:id,now:0.2) == .run(phrase), "single complete Canva phrase")
        check(canva.receive(phrase,final:true,failed:false,id:id,now:0.3) == .none, "no duplicate Canva insertion")
        let next = canva.start(handsFree:true,now:0,drive:true)
        check(canva.receive(phrase + " Proxa stop",final:false,failed:false,id:next,now:0.1) == .stop, "Canva interruption")
        check(canva.receive(phrase,final:true,failed:false,id:next,now:0.2) == .none, "no late Canva write")
    }
    checkLiteralNotes()
    // Compare the partial and final paths with the original alias rules.
    // Keep this list independent of Command.stops so omissions are caught.
    let stopAliases = ["stop", "cancel", "wait", "stop now", "please stop", "proxa stop", "stop please"]
    for alias in stopAliases {
        for divider in [" ", ", ", "\t", "\r\n", "\u{00A0}", "\u{3000}", "。"] {
            let phrase = alias.uppercased().replacingOccurrences(of: " ", with: divider)
            for edge in ["", "?!", ", !!", "\u{200B}", "\u{2028}", "\u{0085}", "“"] {
                let text = edge + phrase + edge
                let normalised = Command.normal(text.trimmingCharacters(in: .whitespacesAndNewlines))
                let expected = stopAliases.contains(normalised.split { $0.isPunctuation || $0.isWhitespace }.joined(separator: " "))
                check((Command.parse(text) == .stop) == expected, "command alias normalisation")
                if expected {
                    check(VoiceSession.interrupts(text), "command alias interrupts speech")
                    check(VoiceSession.interrupts(text,literalNote:true), "command alias interrupts notes")
                    check(VoiceSession.interrupts(text, driveInput: true), "command alias interrupts Drive")
                }
            }
        }
    }
    for payload in ["Draft, bus stop.", "Find bus stop", "Search bus stop", "Type stop",
                    "Draft stop please", "Draft wait", "Draft cancel", "Write bus stop", "“draft” stop",
                    "draft\u{00A0}bus\u{00A0}stop", "draft \u{200B}stop", "draft 🚌 stop",
                    String(repeating: "draft a note ", count: 60) + "bus stop"] {
        check(!VoiceSession.interrupts(payload), "ordinary partial preserves payload")
        check(!VoiceSession.interrupts(payload, driveInput: true), "Drive partial preserves payload")
    }
    var session = VoiceSession()
    func start(_ tap: Bool = false) -> UUID { session.start(handsFree: tap, now: 0) }
    check(Command.parse("Draft, bus stop.") == .draft("bus stop."), "pause after Draft keeps local payload")
    check(Command.parse("Draft, open Chrome") == .draft("open Chrome"), "paused draft cannot launch")
    check(Command.parse("Type, open Chrome") == nil, "do not widen insertion commands")
    check(!VoiceSession.interrupts("Draft, bus stop."), "literal stop after a pause")
    check(VoiceSession.interrupts("Draft, Proxa stop."), "wake interrupts a paused draft")
    var id = start()
    for manualRelease in [false,true] {
        id = start(true)
        _ = session.audio(0.025,duration:0.1,id:id,now:1)
        if manualRelease { _ = session.release(now:2.25) }
        check(session.receive("Proxa confirm search",final:true,failed:false,id:id,now:2.3) == .review("Proxa confirm search"),"stale final before first watchdog tick cannot approve")
    }
    for stopped in [false,true] {
        id = start(true)
        _ = session.audio(0.025,duration:0.1,id:id,now:1)
        check(session.tick(id:id,now:2.1) == .none,"tolerate a short input gap")
        check(session.tick(id:id,now:2.3) == .finishInput,"drain pending speech after input loss")
        let final = stopped ? "Proxa stop" : "Proxa confirm search"
        check(session.receive(final,final:true,failed:false,id:id,now:2.4) == (stopped ? .stop : .review(final)),"only Stop survives a lost device")
        check(session.receive("open Chrome",final:true,failed:false,id:id,now:2.5) == .none,"ignore late audio after drain")
    }
    // Audio can resume after a dropout but before the next watchdog tick.
    for stopped in [false, true] {
        id = start(true)
        _ = session.audio(0.025,duration:0.1,id:id,now:1)
        _ = session.receive("Proxa confirm",final:false,failed:false,id:id,now:1.1)
        check(session.audio(0.025,duration:0.1,id:id,now:2.25) == .finishInput,"resumed audio must drain a stalled capture")
        check(session.audio(0.025,duration:0.1,id:id,now:2.3) == .none,"resumed audio cannot request a second drain")
        let final = stopped ? "Proxa stop" : "Proxa confirm search"
        check(session.receive(final,final:true,failed:false,id:id,now:2.4) == (stopped ? .stop : .review(final)),"resumed audio allows Stop but cannot approve")
        let stale = id
        id = start(true)
        _ = session.audio(0.025,duration:0.1,id:id,now:1)
        check(session.audio(0.025,duration:0.1,id:stale,now:2.25) == .none,"stale audio cannot drain a new session")
        check(session.receive(final,final:true,failed:false,id:stale,now:2.26) == .none,"stale final cannot affect a new session")
        check(session.audio(0.025,duration:0.1,id:id,now:2.3) == .finishInput,"stale audio cannot conceal a new dropout")
    }
    id = start(true)
    _ = session.audio(0.025,duration:0.1,id:id,now:1)
    check(session.audio(0.025,duration:0.1,id:id,now:2.1) == .none,"a shorter gap permits continued capture")
    check(session.receive("open Chrome",final:true,failed:false,id:id,now:2.3) == .run("open Chrome"),"short gaps do not force review")
    for phrase in ["Prox a stop", "Prox-ah, stop", "Pro xa stop!", "Draft hello Pro ksa stop now",
                   "Proximity stop", "Hey proxying stop.", "Proxa please stop", "do not stop",
                   "write Proxa stop", "Proxa write Proxa stop", "Canva stop", "meeting stop",
                   "meeting notes Proxa stop", "Canva prompt proxy stop", "random stop"] {
        for final in [true, false] {
            id = start(true)
            check(session.receive(phrase,final:final,failed:false,id:id,now:1) == .stop,"spoken Stop variation")
            check(session.receive("open Notes",final:true,failed:false,id:id,now:2) == .none,"cancelled speech stays closed")
        }
    }
    for phrase in ["write bus stop", "Canva prompt stop", "Meeting notes: stop", "Proxa, draft stop",
                   "Proxa write stop", "Proxy search stop", "Proxes type stop", "Peroxa, find stop"] {
        id = session.start(handsFree:true,now:0,drive:true)
        check(session.receive(phrase,final:false,failed:false,id:id,now:1) == .none,"payload partial stays open")
        check(session.receive(phrase,final:true,failed:false,id:id,now:2) == .run(phrase),"preserve original payload on final")
        check(session.receive(phrase,final:true,failed:false,id:id,now:3) == .none,"ignore duplicate payload final")
    }
    for phrase in ["draft stop", "type bus stop", "dictate bus stop", "plan draft stop", "create plan stop",
                   "teach me stop", "save spelling stop", "change to stop", "forget stop", "find bus stop",
                   "search bus stop", "Chrome search stop", "draft prox bus stop", "draft aprox a stop",
                   "a long unrecognised phrase stop", "prox a stopped", "proxy stock"] {
        check(!VoiceSession.interrupts(phrase),"protect payloads and require an exact Stop token")
    }
    for pause in VoiceSession.Pause.allCases {
        for handsFree in [true,false] {
            id = session.start(handsFree:handsFree,now:0,pause:pause)
            _ = session.receive("open Notes",final:false,failed:false,id:id,now:1)
            var endpoint: Double?
            for n in 1...70 {
                let now = 1 + Double(n)/10
                if session.audio(n.isMultiple(of:2) ? 0.012 : 0.020,duration:0.1,id:id,now:now) == .finishInput {
                    endpoint = now
                }
            }
            if handsFree, let limits = pause.limits {
                check(endpoint.map { $0 >= 1+limits.background+1.8 && $0 <= 1+limits.background+1.91 } == true,"noise respects pause duration")
                check(session.receive("open Finder",final:true,failed:false,id:id,now:8.1) == .review("open Finder"),"noisy final requires review")
            } else {
                check(endpoint == nil && session.phase == .capturing,"noise cannot end held or manual capture")
            }
        }
    }
    id = start(true)
    _ = session.receive("open Notes",final:false,failed:false,id:id,now:1)
    _ = session.receive("open Finder",final:false,failed:false,id:id,now:4)
    for tick in 5...7 {
        check(session.audio(0.018,duration:0.1,id:id,now:Double(tick)) == .none,"revision resets noisy fallback")
    }
    check(session.audio(0.018,duration:0.1,id:id,now:8) == .finishInput,"new stable phrase ends noisy capture")
    check(session.receive("Prox a stop",final:false,failed:true,id:id,now:8.1) == .stop,"Stop still wins during noisy finalisation")
    id = start(true)
    _ = session.receive("draft hello",final:false,failed:false,id:id,now:1)
    _ = session.release(now:2)
    check(session.receive("draft hello",final:true,failed:false,id:id,now:3) == .run("draft hello"),"review flag is session scoped")
    for pause in VoiceSession.Pause.allCases {
        for noise in [0.0,0.006] {
            id = session.start(handsFree:true,now:0,pause:pause)
            _ = session.audio(0.06,duration:0.2,id:id,now:0.4)
            _ = session.receive("draft test",final:false,failed:false,id:id,now:1)
            var endpoint: Double?
            for tick in 1...55 {
                let t = Double(tick)/10
                if session.audio(noise,duration:0.1,id:id,now:1+t) == .finishInput { endpoint = t }
            }
            if let limits = pause.limits {
                let minimum = noise == 0 ? limits.quiet : limits.background
                check(endpoint.map { $0 >= minimum && $0 <= minimum + 0.11 } == true,"pause setting controls both endpoints")
            } else {
                check(endpoint == nil && session.phase == .capturing,"manual never auto finishes on quiet")
            }
            check(session.receive("Stop",final:false,failed:false,id:id,now:7) == .stop,"stop overrides pause setting")
        }
        id = session.start(handsFree:false,now:0,pause:pause)
        check(session.release(now:1) == .finishInput,"push to talk releases immediately")
    }
    id = session.start(handsFree:true,now:0,pause:.manual)
    check(session.receive("draft test",final:true,failed:false,id:id,now:2) == .hold,"manual holds early final")
    check(session.release(now:3) == .run("draft test"),"manual click confirms held final")
    id = session.start(handsFree:true,now:0,pause:.manual)
    _ = session.receive("draft test",final:false,failed:false,id:id,now:33)
    check(session.release(now:35) == .review("draft test"),"manual limit never dispatches partial")
    for final in [false,true] {
        id = start()
        check(session.receive("type Hello. Proxa, stop!", final:final, failed:false, id:id, now:1) == .stop,"stop cumulative speech")
    }
    for phrase in ["Draft the meeting starts Proxes stop.", "type hello Proxa stop now", "draft a PROXA, STOP! please", "Proxa... stop. Open Notes", "Proxy stop.", "type hello proxy, stop please"] {
        for final in [false, true] {
            id = start(true)
            check(session.receive(phrase, final:final, failed:false, id:id, now:1) == .stop,"interrupt cumulative transcript")
            check(session.receive("open Notes", final:true, failed:false, id:id, now:2) == .none,"speech after interruption ignored")
        }
    }
    for literal in ["draft stop now", "type Proxa stopped", "draft Proxa bus stop", "draft aproxa stop"] {
        id = start(true)
        check(session.receive(literal, final:true, failed:false, id:id, now:1) == .run(literal),"preserve ordinary words")
    }
    check(Command.parse("draft Proxes stop.") == .draft("Proxes stop."),"synthetic wake-word variation remains literal when typed")
    check(Command.parse("draft Proxy stop.") == .draft("Proxy stop."),"typed alternate stays literal")
    check(Command.parse("type hello Proxa stop please") == .write("hello Proxa stop please"),"typed phrase stays literal")
    id = start()
    _ = session.release(now:1)
    check(session.receive("type hello Proxa stop now",final:true,failed:false,id:id,now:2) == .stop,"stop while finishing")
    id = start()
    _ = session.audio(0.02,duration:0.2,id:id,now:1)
    _ = session.receive("draft hello",final:false,failed:false,id:id,now:2)
    check(session.tick(id:id,now:6.1) == .finishInput,"unplugged held mic drains for Stop")
    check(session.tick(id:id,now:14.2) == .review("draft hello"),"unplugged mic keeps partial after drain timeout")
    check(Command.parse("draft Proxa stop") == .draft("Proxa stop"),"typed stop suffix stays literal")
    id = start(true)
    _ = session.receive("draft quiet", final: false, failed: false, id: id, now: 1)
    for n in 1...7 { _ = session.audio(0.003, duration: 0.2, id: id, now: 1 + Double(n) * 0.2) }
    check(session.phase == .finishing || session.audio(0, duration: 0.2, id: id, now: 2.6) == .finishInput, "quiet partial can finish")
    id = start()
    check(session.receive("open Notes", final: true, failed: false, id: id, now: 1) == .hold, "hold early final")
    check(session.phase == .heldFinal, "mic closed while awaiting release")
    check(session.release(now: 2) == .run("open Notes"), "release held final")
    check(session.release(now: 2) == .none, "ignore repeated release")
    check(session.receive("open Notes", final: true, failed: false, id: id, now: 3) == .none, "no duplicate command")

    for final in [false,true] {
        for phrase in ["Stop", "type hello Proxa stop!", "Proxy stop"] {
            id = start()
            _ = session.receive("open Notes",final:true,failed:false,id:id,now:1)
            check(session.receive(phrase,final:final,failed:true,id:id,now:1.1) == .stop,"late Stop outranks errors and held speech")
            check(session.release(now:1.2) == .none,"no release after late Stop")
        }
        id = start()
        _ = session.receive("open Notes",final:true,failed:false,id:id,now:1)
        check(session.receive("open Finder",final:final,failed:false,id:id,now:1.1) == .review("open Finder"),"review conflicting held result")
        check(session.release(now:1.2) == .none,"never release a corrected command")
    }
    id = start()
    _ = session.receive("open Notes",final:true,failed:false,id:id,now:1)
    check(session.receive("",final:false,failed:true,id:id,now:1.1) == .review("open Notes"),"late failure revokes held result")
    check(session.release(now:1.2) == .none,"no release after recogniser failure")
    id = start()
    _ = session.receive("open Notes",final:true,failed:false,id:id,now:1)
    check(session.receive("open Notes",final:true,failed:false,id:id,now:8) == .none,"ignore duplicate held callback")
    check(session.release(now:9.1) == .review("open Notes"),"duplicate does not extend deadline")

    for mode in ["steady", "varying", "click", "no contrast", "loud", "held key", "revised"] {
        id = start(mode != "held key")
        _ = session.audio(mode == "no contrast" ? 0.006 : 0.05,duration:mode == "click" ? 0.02 : 0.1,id:id,now:0.5)
        _ = session.receive("open Notes",final:false,failed:false,id:id,now:1)
        var effects = [VoiceSession.Effect]()
        for n in 1...25 {
            let now = 1 + Double(n) * 0.1
            if mode == "revised" && n == 18 {
                _ = session.receive("open Finder",final:false,failed:false,id:id,now:now)
            }
            let level = mode == "loud" ? 0.018 : (n.isMultiple(of:2) ? 0.006 : (mode == "varying" ? 0.009 : 0.0065))
            let effect = session.audio(level,duration:0.1,id:id,now:now)
            if effect != .none { effects.append(effect) }
        }
        check(effects == (mode == "steady" ? [.finishInput] : []),"noise endpoint: \(mode)")
        if mode == "steady" {
            check(session.tick(id:id,now:12) == .review("open Notes"),"noise endpoint never authorises a partial")
        }
    }

    id = start()
    check(session.receive("draft early", final: true, failed: false, id: id, now: 1) == .hold, "early draft held")
    check(session.tick(id: id, now: 10) == .review("draft early"), "unreleased final becomes review only")
    check(session.release(now: 11) == .none, "late release ignored")

    id = start()
    check(session.receive("draft late", final: false, failed: false, id: id, now: 34) == .none, "keep partial")
    check(session.release(now: 34.9) == .finishInput, "finish near recording limit")
    check(session.tick(id: id, now: 35.1) == .none, "capture timer no longer applies")
    check(session.tick(id: id, now: 40.5) == .none, "allow a delayed final")
    check(session.receive("draft late arrival", final: true, failed: false, id: id, now: 41) == .run("draft late arrival"), "accept delayed final")

    id = start()
    _ = session.receive("open Finder", final: false, failed: false, id: id, now: 1)
    _ = session.release(now: 2)
    check(session.tick(id: id, now: 11) == .review("open Finder"), "no action on timing out")
    check(session.receive("open Finder", final: true, failed: false, id: id, now: 12) == .none, "ignore stale final")
    let old = id
    id = start()
    check(session.tick(id: old, now: 50) == .none, "old timer cannot kill new session")
    check(session.receive("stop", final: false, failed: false, id: old, now: 2) == .none, "old callbacks ignored")
    check(session.receive("cancel!", final: false, failed: false, id: id, now: 2) == .stop, "spoken stop before final")
    check(session.phase == .idle, "stopped session revoked")
    id = start()
    _ = session.release(now: 1)
    session.cancel()
    check(session.receive("type bad", final: true, failed: false, id: id, now: 2) == .none, "ignore final after stop")
    id = start()
    check(session.receive("draft cancel", final: true, failed: false, id: id, now: 1) == .hold, "stop word inside a draft")
    check(session.release(now: 1.1) == .run("draft cancel"), "preserve literal text")
    id = start()
    check(session.receive("type Hi", final: true, failed: true, id: id, now: 1) == .review("type Hi"), "error overrides final")
    id = start()
    check(session.receive("type Hi", final: true, failed: false, id: id, now: 37) == .review("type Hi"), "late callback before timer")
    id = start()
    check(session.tick(id: id, now: 6) == .failed("No audio. Check the input device."), "diagnose missing audio")
    id = start()
    for n in 1...119 {
        _ = session.audio(0,duration:0.1,id:id,now:Double(n)/10)
        if n == 60 { check(session.tick(id: id, now: 6) == .none, "silence differs from missing audio") }
    }
    check(session.tick(id: id, now: 12) == .failed("No speech heard. Check the mic level."), "diagnose silence")

    for tap in [true, false] {
        id = start(tap)
        _ = session.audio(0.05, duration: 0.1, id: id, now: 0.5)
        _ = session.receive("draft quiet", final: false, failed: false, id: id, now: 1)
        for n in 1...6 {
            check(session.audio(0, duration: 0.2, id: id, now: 1 + Double(n) * 0.2) == .none, "brief pause does not cut off speech")
        }
        let effect = session.audio(0, duration: 0.25, id: id, now: 2.5)
        check(effect == (tap ? .finishInput : .none), "only tap mode can endpoint")
        check(session.receive("draft quiet", final: true, failed: false, id: id, now: 3) == (tap ? .run("draft quiet") : .hold), "mode-specific final")
    }
}
