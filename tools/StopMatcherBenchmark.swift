import Foundation

/// Measures only the synchronous decision on a partial. No audio or app actions.
@main struct StopMatcherBenchmark {
    static func main() {
        let samples = [
            ("Launch", "Open Chrome", false),
            ("Literal", "Search for bus stop", false),
            ("Wake", "Proxa stop", true),
            ("Long draft", "Draft " + String(repeating: "I am writing a note about my project. ", count: 20), false)
        ]
        for (label, text, expected) in samples {
            var nanos = [UInt64]()
            for i in 0..<1000 {
                let start = DispatchTime.now().uptimeNanoseconds
                let stop = VoiceSession.interrupts(text, driveInput: i.isMultiple(of: 2))
                nanos.append(DispatchTime.now().uptimeNanoseconds - start)
                precondition(stop == expected, "Unexpected interruption decision for " + label)
            }
            nanos.sort()
            print(label, "median ns", nanos[500], "p95 ns", nanos[950])
        }
    }
}
