import Foundation

func checkMusicExamples() {
    for silent in [LearningSession.Diagram.rack,.clip,.timeline,.trim,.file,.editor,.output] {
        check(MusicExample(diagram:silent) == nil,"no audio for this step")
    }
    let scores:[(LearningSession.Diagram,Int,Double,[Int])] = [
        (.pulse,4,0.75,[0,1,2,3]),(.taps,4,0.75,[0,2]),(.claps,4,0.75,[0,1,2,3]),
        (.kick,16,0.1875,[0,4,8,12]),(.snare,16,0.1875,[0,4,8,12]),
        (.firstNote,1,1.5,[0]),(.higherNote,2,0.75,[0,1]),
        (.returnNote,3,0.75,[0,1,2]),(.pianoRoll,3,0.75,[0,1,2])
    ]
    var kick:[Int16] = []
    for (diagram,slots,interval,hits) in scores {
        guard let score = MusicExample(diagram:diagram) else { preconditionFailure("Missing music example") }
        let bytes = score.wave()
        func value(_ offset:Int,_ length:Int) -> Int {
            (0..<length).reduce(0) { $0 | Int(bytes[offset+$1]) << (8*$1) }
        }
        check(score.duration == Double(slots)*interval,"80 bpm timing")
        for invalid in [-1,.nan,.infinity,score.duration,score.duration+1] {
            check(score.slot(at:invalid) == nil,"no highlight outside playback")
        }
        check(String(decoding:bytes.prefix(4),as:UTF8.self) == "RIFF" &&
            String(decoding:bytes[8..<16],as:UTF8.self) == "WAVEfmt " &&
            String(decoding:bytes[36..<40],as:UTF8.self) == "data","wave container")
        check(value(4,4) == bytes.count-8 && value(40,4) == bytes.count-44,"audio sizes")
        check(value(20,2) == 1 && value(22,2) == 1 && value(24,4) == 24_000 && value(34,2) == 16,"mono PCM")
        let frames = Int(24_000 * interval)
        let pcm = stride(from:44,to:bytes.count,by:2).map { Int16(bitPattern:UInt16(value($0,2))) }
        check(pcm.count == slots*frames && pcm.allSatisfy { abs(Int($0)) <= 6_000 },"bounded peak and duration")
        for i in 0..<slots {
            check(score.slot(at:Double(i)*interval) == i && score.slot(at:(Double(i+1)*interval).nextDown) == i,"highlight timing")
            let samples = pcm[(i*frames)..<((i+1)*frames)]
            check(samples.first == 0 && samples.last == 0,"gentle start and end")
            check(samples.contains(where: { $0 != 0 }) == hits.contains(i),"notes and rests")
        }
        if diagram == .kick { kick = pcm }
        if diagram == .snare {
            check(kick.prefix(frames) == pcm.prefix(frames) && kick[(4*frames)..<(5*frames)] != pcm[(4*frames)..<(5*frames)],"snare on second beat")
        }
        if diagram == .returnNote {
            check(pcm.prefix(frames) == pcm.suffix(frames) && pcm.prefix(frames) != pcm[frames..<(2*frames)],"melody returns to the first pitch")
        }
    }
}
