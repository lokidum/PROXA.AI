import Foundation

/// A small, deterministic score. Playback and display share the same zero-based clock.
struct MusicExample: Sendable {
    private enum Sound:Sendable { case pulse, tap, clap, kick, backbeat, low, high, rest }
    private static let rate = 24_000
    private static let beat = 60.0 / 80.0
    private let sounds:[Sound]
    private let interval:Double
    var duration:Double { interval * Double(sounds.count) }

    init?(diagram:LearningSession.Diagram) {
        let beat = Self.beat
        switch diagram {
        case .pulse: interval = beat; sounds = Array(repeating:.pulse,count:4)
        case .taps: interval = beat; sounds = [.tap,.rest,.tap,.rest]
        case .claps: interval = beat; sounds = [.tap,.clap,.tap,.clap]
        case .kick,.snare:
            interval = beat/4
            sounds = (0..<16).map { slot in
                guard slot.isMultiple(of:4) else { return .rest }
                return diagram == .snare && slot % 8 == 4 ? .backbeat : .kick
            }
        case .firstNote: interval = beat*2; sounds = [.low]
        case .higherNote: interval = beat; sounds = [.low,.high]
        case .returnNote,.pianoRoll: interval = beat; sounds = [.low,.high,.low]
        default: return nil
        }
    }

    func slot(at seconds:Double) -> Int? {
        guard seconds >= 0, seconds < duration else { return nil }
        return min(sounds.count-1,Int(seconds/interval))
    }

    func wave() -> Data {
        let frames = Int(interval * Double(Self.rate))
        let bytes = frames * sounds.count * 2
        var audio = Data(capacity:44 + bytes)
        func word<T:FixedWidthInteger>(_ number:T) {
            var value = number.littleEndian
            withUnsafeBytes(of:&value) { audio.append(contentsOf:$0) }
        }
        audio.append(contentsOf:"RIFF".utf8)
        word(UInt32(bytes + 36))
        audio.append(contentsOf:"WAVEfmt ".utf8)
        word(UInt32(16))
        word(UInt16(1)) // Linear PCM
        word(UInt16(1))
        word(UInt32(Self.rate))
        word(UInt32(Self.rate * 2))
        word(UInt16(2))
        word(UInt16(16))
        audio.append(contentsOf:"data".utf8)
        word(UInt32(bytes))

        let rate = Double(Self.rate)
        var seed:UInt32 = 0x504F5859
        for sound in sounds {
            let pitched = sound == .low || sound == .high
            let count = sound == .rest ? 0 : pitched ? frames : min(frames,Int(rate * 0.17))
            for i in 0..<count {
                let t = Double(i)/rate
                let phase = 2 * Double.pi * t
                let attack = min(1,t/(pitched ? 0.025 : 0.006))
                let release = min(1,Double(count-1-i)/rate/(pitched ? 0.12 : 0.04))
                let gain = attack * release
                let sample:Double
                switch sound {
                case .low,.high:
                    let frequency = sound == .low ? 261.6256 : 329.6276
                    sample = 0.9 * sin(phase * frequency) + 0.1 * sin(phase * frequency * 2)
                case .tap,.pulse:
                    sample = sin(phase * (sound == .tap ? 440 : 660)) * exp(-22*t)
                case .kick,.backbeat,.clap:
                    seed = seed &* 1664525 &+ 1013904223
                    let noise = (Double(seed)/Double(UInt32.max)*2-1) * exp(-23*t)
                    let bass = sin(phase*85 + 8*(1-exp(-45*t))) * exp(-17*t)
                    switch sound {
                    case .kick: sample = bass
                    case .backbeat: sample = 0.55*bass + 0.45*noise
                    default: sample = noise
                    }
                case .rest: sample = 0
                }
                word(Int16((max(-1,min(1,sample)) * gain * 6_000).rounded()))
            }
            audio.append(Data(count:(frames-count)*2))
        }
        return audio
    }
}
