import Foundation

func checkSpeechOnset() {
    var gate = SpeechOnset()
    for rms in [0, 0.0009, Double.nan, .infinity] {
        check(gate.sample(rms:rms,duration:0.02) == .none,"unusable or silent sample")
    }
    check(gate.sample(rms:0.3,duration:0.02) == .began,"first audio edge")
    for _ in 0..<3 { check(gate.sample(rms:0,duration:0.1) == .none,"brief gap") }
    check(gate.sample(rms:0,duration:0.1) == .discard,"release isolated impact")
    var late = gate
    late.caption()
    check(late.uncertain && late.sample(rms:0.9,duration:0.02) == .none,"no targeting from late text")
    check(gate.sample(rms:0.002,duration:0.02) == .began,"quiet speech can bind after a transient")
    gate.caption()
    check(!gate.uncertain && gate.hasText,"first caption locks original destination")
    for _ in 0..<50 {
        check(gate.sample(rms:0,duration:0.1) == .none,"do not forget an ongoing turn")
        check(gate.sample(rms:0.8,duration:0.1) == .none,"never rebind after caption")
    }
    var sustained = SpeechOnset()
    for _ in 0..<6 { _ = sustained.sample(rms:0.01,duration:0.02) }
    for _ in 0..<10 { check(sustained.sample(rms:0,duration:0.1) == .none,"preserve sustained speech") }
    sustained.caption()
    check(!sustained.uncertain,"sustained audio survives recognition delay")
}
