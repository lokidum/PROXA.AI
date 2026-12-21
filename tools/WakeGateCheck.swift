import Foundation

/// A scripted soak of the wake gate on synthetic utterances. No microphone, no audio, no speech model and
/// no stored text: every utterance is generated here from word lists and a fixed seed, fed to the gate as
/// growing partials plus a final, and counted. It prints one line and exits non-zero on any false wake or
/// any missed wake.
@main struct WakeGateCheck {
    struct Generator {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(bound))
        }
        mutating func pick(_ list: [String]) -> String { list[next(list.count)] }
    }

    static let ordinary = ["the weather today is quite mild", "can you pass me the salt", "we should leave before the traffic builds",
        "the next song is from nineteen ninety", "stocks closed higher on the news", "please remember to lock the back door",
        "the match finishes at six tonight", "this episode is brought to you by our sponsors", "open the window it is warm in here",
        "turn the radio up a little", "I think the bus is late again", "that is a really good question",
        "and now the traffic report", "the recipe needs two cups of flour", "call me back when you get this"]
    static let nouns = ["Safari", "the calendar", "my email", "the news", "a document", "the settings", "the music"]
    static let midSentence = ["I told Proxa to open", "hey Proxa open", "she asked Proxa about", "ask Proxa to find", "so Proxa said", "thanks Proxa for"]
    static let homophones = ["Proxy", "Proxies", "Proxima", "Prox", "Proxes", "Peroxa", "Prokser", "Pro Xa", "Proksa", "Proxar",
                             "Proxa's", "Prosa", "Pro", "Proxi", "Roxa", "Brooksa"]
    static let ownSpeech = ["Proxa here is your draft", "Proxa says the text is ready", "Proxa reading the page now",
                            "Proxa is waiting for you", "Proxa, I have finished reading"]
    static let wakes = ["Proxa", "Proxa,", "Proxa open", "proxa", "PROXA", "Proxa what time is it", "Proxa, find"]

    static func partials(_ text: String, final: Bool = true, from start: TimeInterval) -> [WakeHeard] {
        let words = text.split(separator: " ").map(String.init)
        return (1...max(words.count, 1)).map { count in
            WakeHeard(text: words.prefix(count).joined(separator: " "), final: final && count == words.count,
                      confidence: nil, at: start + Double(count) * 0.25)
        }
    }

    static func main() {
        var generator = Generator(state: 0x9E3779B97F4A7C15)
        var gate = WakeGate()
        let ready = WakeContext(machine: PresenceMachine(state: .ready), busy: false, sleepPhrasesLive: true)
        var asleepByChoice = PresenceMachine(state: .ready)
        asleepByChoice.apply(.sleepPhrase)
        var held = PresenceMachine(state: .ready)
        held.apply(.autoSleep(.screenLocked))
        let sleeping = WakeContext(machine: asleepByChoice, busy: false, sleepPhrasesLive: true)
        let locked = WakeContext(machine: held, busy: false, sleepPhrasesLive: true)

        var expectedWakes = 0, utterances = 0, falseWakes = 0, missed = 0, falseStops = 0, missedStops = 0
        var clock: TimeInterval = 1000
        let target = 6000
        var speaking = false

        func run(_ text: String, context: WakeContext, expect: WakeDecision?, final: Bool = true) {
            utterances += 1
            clock += 6
            var seen: [WakeDecision] = []
            for heard in partials(text, final: final, from: clock) {
                let decision = gate.consider(heard, context)
                if case .ignore = decision { continue }
                seen.append(decision)
            }
            clock += 3
            if let expect {
                expectedWakes += 1
                if seen != [expect] { if seen.isEmpty { missed += 1 } else { falseWakes += 1 } }
            } else if !seen.isEmpty {
                if seen == [.stop] { falseStops += 1 } else { falseWakes += 1 }
            }
        }

        while utterances < target {
            switch generator.next(10) {
            case 0, 1, 2: // ordinary talk, idle
                run(generator.pick(ordinary), context: ready, expect: nil)
            case 3: // the name mid sentence
                run(generator.pick(midSentence) + " " + generator.pick(nouns), context: ready, expect: nil)
            case 4: // near homophones as the first word
                run(generator.pick(homophones) + " " + generator.pick(nouns), context: ready, expect: nil)
            case 5: // Proxa's own speech: read aloud with the name first
                gate.proxaSpeech(true, at: clock)
                speaking = true
                run(generator.pick(ownSpeech), context: ready, expect: nil)
                if generator.next(3) == 0 { // Stop still stops during read aloud
                    utterances += 1
                    clock += 2
                    let decision = gate.consider(WakeHeard(text: generator.next(2) == 0 ? "stop" : "Proxa stop", final: true, confidence: nil, at: clock), ready)
                    if decision != .stop { missedStops += 1 }
                }
                gate.proxaSpeech(false, at: clock)
                speaking = false
            case 6: // asleep by the person's choice: nothing but wake up and Stop
                run(generator.pick(wakes) + " " + generator.pick(nouns), context: sleeping, expect: nil)
            case 7: // asleep for a reason (locked)
                run(generator.pick(wakes) + " " + generator.pick(nouns), context: locked, expect: nil)
            default: // a real wake
                run(generator.pick(wakes) + " " + generator.pick(nouns), context: ready, expect: .wake)
            }
        }
        _ = speaking
        // The wake up phrase wakes from sleep by choice, in every spelling the gate accepts.
        for phrase in ["Proxa wake up", "proxa wake", "Proxa, wake up."] {
            run(phrase, context: sleeping, expect: .wakeUp)
        }
        var stopGate = WakeGate()
        for context in [sleeping, locked, WakeContext(machine: PresenceMachine(state: .acting), busy: true)] {
            utterances += 1
            if stopGate.consider(WakeHeard(text: "stop", final: true, confidence: nil, at: clock), context) != .stop { missedStops += 1 }
            clock += 10
        }
        let problems = falseWakes + falseStops + missed + missedStops
        print("Wake gate: \(utterances) utterances, \(falseWakes + falseStops) false wakes, \(missed + missedStops) missed")
        if problems != 0 { exit(1) }
        if utterances < 5000 { exit(2) }
        if expectedWakes < 500 { exit(3) } // a soak with almost no real wakes would prove nothing
    }
}
