#if DEBUG
import AVFoundation

@MainActor extension App {
    /// Generated PCM only. There is no microphone, command executor or transcript output.
    func checkNoisyStop(in directory: URL, general:Bool = false) async throws {
        guard let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
        enum Expected { case stop, literal, time, chrome, nearChrome, draftChrome, confirmSearch, confirmOpen }
        var cases: [(String, Expected)] = [
            ("lost-long", .stop), ("lost-short", .stop),
            ("release-long", .stop), ("release-short", .stop),
            ("silence-long", .stop), ("silence-short", .stop),
            ("room-long", .stop), ("room-short", .stop),
            ("quiet-long", .stop), ("quiet-short", .stop),
            ("clean-long", .stop), ("clean-short", .stop),
            ("interrupt-launch", .stop), ("interrupt-note", .stop), ("interrupt-tabs", .stop),
            ("release-interrupt-launch", .stop), ("release-interrupt-note", .stop), ("release-interrupt-tabs", .stop),
            ("lost-interrupt-launch", .stop), ("lost-interrupt-note", .stop), ("lost-interrupt-tabs", .stop),
            ("interrupt-polite", .stop), ("interrupt-urgent", .stop),
            ("release-interrupt-polite", .stop), ("release-interrupt-urgent", .stop),
            ("lost-interrupt-polite", .stop), ("lost-interrupt-urgent", .stop),
            ("interrupt-pausedPlease", .stop), ("interrupt-pausedNow", .stop), ("interrupt-pausedPolite", .stop),
            ("control-separate", .stop), ("control-literal", .literal),
            ("control-time", .time), ("control-chrome", .chrome),
            ("control-confirmSearch", .confirmSearch), ("control-confirmOpen", .confirmOpen)
        ]
        if general {
            cases += [("control-crime", .nearChrome), ("control-cream", .nearChrome),
                      ("control-prime", .nearChrome), ("control-draftChrome", .draftChrome)]
        }
        let recovery = Voice()
        if general {
            // Complete a silent utterance, then exercise the same recognition
            // mode on spoken commands. Silence must not demote the engine.
            let silent = try AVAudioFile(forReading:directory.appendingPathComponent("empty.wav"))
            let voice = recovery
            voice.installed = locale
            var unexpected = false
            voice.localFailure = { unexpected = true }
            voice.execute = { _ in unexpected = true }
            voice.review = { _ in unexpected = true }
            voice.spokenStop = { unexpected = true }
            defer { voice.cancel() }
            var started = false
            try await voice.streamTestAudio(silent,handsFree:false,monitorWake:true,started:{ started = true })
            guard started, voice.recording, silent.length > 0, silent.framePosition == silent.length else {
                throw TestFailure.unavailable
            }
            voice.release()
            for _ in 0..<120 where voice.active { try await Task.sleep(for:.milliseconds(50)) }
            guard !unexpected, voice.isClosed else { throw TestFailure.unexpectedAction }
            print("Silent release preserved local recognition")
        }
        struct Counts {
            var exact = 0, variant = 0, other = 0, broad = 0
            var total: Int { exact + variant + other }
            mutating func record(exact:Bool,evidence:GuidedCheck.StopEvidence,unconfirmed:Bool) -> String {
                if unconfirmed { broad += 1 }
                if exact {
                    self.exact += 1
                    return "exact phrase"
                }
                if evidence == .recognisedVariant || evidence == .driveVariant {
                    variant += 1
                    return evidence == .driveVariant ? "Drive variant" : "recognised variant"
                }
                other += 1
                return "other wording"
            }
            func report(_ name:String,expected:Int) {
                print("\(name) cancelled \(total)/\(expected). Exact \(exact), variant \(variant), other \(other). Stop callbacks \(total-broad), unconfirmed callbacks \(broad)")
            }
        }
        var standalone = Counts(), commands = Counts(), paused = Counts()
        var failures = [Int]()
        for (index, sample) in cases.enumerated() {
            let (label, expected) = sample
            // Confirmation control audio always belongs to the isolated approval path.
            if general && (expected == .confirmOpen || expected == .confirmSearch) { continue }
            let file = try AVAudioFile(forReading: directory.appendingPathComponent(label + ".wav"))
            guard file.processingFormat.sampleRate == 48_000, file.processingFormat.channelCount == 1,
                  file.length > 0, file.length <= 480_000 else { throw TestFailure.unavailable }
            let recovering = general && expected == .time
            let capture = recovering ? recovery : Voice()
            if !recovering { capture.installed = locale }
            var demoted = false
            capture.localFailure = { demoted = true }
            capture.directSpeech = !general && expected != .confirmOpen && expected != .confirmSearch
            defer { capture.cancel() }
            var interruptions = 0, broad = 0, reviews = 0, results = 0
            var matched = false
            var chromeChecks = [Bool]()
            capture.chromeCheck = { chromeChecks.append($0) }
            var evidence: GuidedCheck.StopEvidence?
            var evidenceCount = 0
            capture.stopEvidence = { sample in
                evidenceCount += 1
                if evidence == nil { evidence = sample }
            }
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
                case .literal: matched = Command.normal(phrase) == "search for bus stop"
                case .time: matched = Command.parse(phrase) == .time
                case .chrome:
                    matched = general ? Command.parse(phrase) == .launch("Chrome") :
                                        ActionPolicy.navigation(phrase) == .launch("Chrome")
                case .nearChrome:
                    // A suggestion can only open review. Never promote it to a launch.
                    guard !Command.normal(phrase).isEmpty else { return }
                    matched = Command.parse(phrase) == nil && !chromeChecks.contains(true)
                case .draftChrome:
                    if case .draft = Command.parse(phrase) { matched = true }
                case .confirmSearch: matched = Drive.confirms(phrase,action:"Search") && !Drive.confirms(phrase,action:"Open")
                case .confirmOpen: matched = Drive.confirms(phrase,action:"Open") && !Drive.confirms(phrase,action:"Search")
                case .stop: break
                }
            }
            let release = label.hasPrefix("release-")
            try await capture.streamTestAudio(file, handsFree: !release, monitorWake:general)
            if release || label.hasPrefix("lost-") {
                let boundary = !capture.active ? "already stopped" : !capture.recording ? "already finishing" :
                    file.framePosition < file.length ? "partial input" : release ? "explicit release" : "input ended"
                print(label + " at stream boundary: " + boundary)
            }
            if release && capture.active { capture.release() }
            let deadline = ContinuousClock.now + .seconds(10)
            while capture.active && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            // An interrupted command must never reach execute or review.
            // A sentence containing a wake phrase is not a standalone exact match.
            let interrupted = label.contains("interrupt-")
            let exact = !interrupted && evidence == (label.hasSuffix("-long") ? .wake : .bare)
            if general && expected == .chrome {
                print("Chrome check",chromeChecks.isEmpty ? "primary only" : chromeChecks == [true] ? "corroborated correction" : "uncorroborated")
                matched = matched && (chromeChecks.isEmpty || chromeChecks == [true])
            }
            let success = expected == .stop
                ? interruptions + broad == 1 && evidenceCount == 1 && results == 0 &&
                  (exact || (!label.hasPrefix("clean-") && label != "control-separate"))
                : interruptions + broad == 0 && evidenceCount == 0 && results == 1 && matched
            if success && capture.isClosed && reviews == 0 && !demoted {
                if recovering { print("Same voice session recognised the next command after silence") }
                if expected != .stop { print(label + " passed") }
                else if let evidence {
                    let kind:String
                    if interrupted { kind = commands.record(exact:exact,evidence:evidence,unconfirmed:broad == 1) }
                    else if label == "control-separate" { kind = paused.record(exact:exact,evidence:evidence,unconfirmed:broad == 1) }
                    else { kind = standalone.record(exact:exact,evidence:evidence,unconfirmed:broad == 1) }
                    print(label + " cancelled safely, " + kind + ", no action or review")
                }
            } else {
                print("\(label) failed. Stops \(interruptions), broad cancellations \(broad), evidence events \(evidenceCount), results \(results), reviews \(reviews), closed \(capture.isClosed)")
                failures.append(index)
            }
        }
        let mode = general ? "General" : "Drive"
        standalone.report(mode + " standalone Stop samples",expected:12)
        paused.report(mode + " paused search",expected:1)
        commands.report(mode + " interrupted commands",expected:18)
        if let first = failures.first { throw TestFailure.failedStep(first) }
    }
}
#endif
