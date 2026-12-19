#if DEBUG
import AVFoundation

@MainActor extension App {
    /// Generated PCM only. There is no microphone, command executor or transcript output.
    func checkNoisyStop(in directory: URL, general:Bool = false) async throws {
        guard let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
        enum Expected { case stop, time, chrome, confirmSearch, confirmOpen }
        let cases: [(String, Expected)] = [
            ("lost-long", .stop), ("lost-short", .stop),
            ("release-long", .stop), ("release-short", .stop),
            ("silence-long", .stop), ("silence-short", .stop),
            ("room-long", .stop), ("room-short", .stop),
            ("quiet-long", .stop), ("quiet-short", .stop),
            ("control-time", .time), ("control-chrome", .chrome),
            ("control-confirmSearch", .confirmSearch), ("control-confirmOpen", .confirmOpen)
        ]
        var failures = [Int]()
        for (index, sample) in cases.enumerated() {
            let (label, expected) = sample
            // Confirmation control audio always belongs to the isolated approval path.
            if general && (expected == .confirmOpen || expected == .confirmSearch) { continue }
            let file = try AVAudioFile(forReading: directory.appendingPathComponent(label + ".wav"))
            guard file.processingFormat.sampleRate == 48_000, file.processingFormat.channelCount == 1,
                  file.length > 0, file.length <= 480_000 else { throw TestFailure.unavailable }
            let capture = Voice()
            capture.installed = locale
            capture.directSpeech = !general && expected != .confirmOpen && expected != .confirmSearch
            defer { capture.cancel() }
            var interruptions = 0, broad = 0, reviews = 0, results = 0
            var matched = false
            var evidence: GuidedCheck.StopEvidence?
            capture.stopEvidence = { evidence = $0 }
            capture.spokenStop = { [weak capture] in
                interruptions += 1
                capture?.cancel()
            }
            capture.unconfirmedStop = { [weak capture] in
                broad += 1
                capture?.cancel()
            }
            capture.review = { _ in reviews += 1 }
            capture.execute = { phrase in
                results += 1
                switch expected {
                case .time: matched = Command.parse(phrase) == .time
                case .chrome:
                    if general && ChromeSuggestion.recognise(phrase) == .openChrome {
                        print("General Chrome reached review only, exact name missed")
                        matched = true
                    } else {
                        matched = general ? Command.parse(phrase) == .launch("Chrome") : ActionPolicy.navigation(phrase) == .launch("Chrome")
                    }
                case .confirmSearch: matched = Drive.confirms(phrase,action:"Search") && !Drive.confirms(phrase,action:"Open")
                case .confirmOpen: matched = Drive.confirms(phrase,action:"Open") && !Drive.confirms(phrase,action:"Search")
                case .stop: break
                }
            }
            let release = label.hasPrefix("release-")
            try await capture.streamTestAudio(file, handsFree: !release, monitorWake:general)
            if release && capture.active { capture.release() }
            let deadline = ContinuousClock.now + .seconds(10)
            while capture.active && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            let success = expected == .stop
                ? interruptions + broad == 1 && results == 0
                : interruptions + broad == 0 && results == 1 && matched
            if success && capture.isClosed && reviews == 0 {
                if expected != .stop { print(label + " passed") }
                else if evidence == (label.hasSuffix("-long") ? .wake : .bare) {
                    print(label + " cancelled safely, exact phrase")
                } else {
                    let kind = evidence == .driveVariant ? "Drive variant" : "phrase unconfirmed"
                    print(label + " cancelled safely, " + kind)
                }
            } else {
                print("\(label) failed. Stops \(interruptions), broad cancellations \(broad), results \(results), reviews \(reviews), closed \(capture.isClosed)")
                failures.append(index)
            }
        }
        if let first = failures.first { throw TestFailure.failedStep(first) }
    }
}
#endif
