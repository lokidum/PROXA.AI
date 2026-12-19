#if DEBUG
import AVFoundation
import AppKit
import Carbon

@MainActor extension App {
    enum TestFailure: Error { case unavailable, failedStep(Int), unexpectedAction }

    func checkGuidedPipeline(_ paths: [String]) async throws {
        guard let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
        guard historyStore == nil, model.activity.isEmpty else { throw TestFailure.unexpectedAction }
        item.isVisible = false
        for window in [panel,rail] {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
        }
        useEngine(locale)
        model.input = "unsent"
        openRehearsal()
        for (index,path) in paths.enumerated() {
            if index == 2 && model.check.step == .passed { break }
            guard let id = model.check.begin() else { throw TestFailure.failedStep(index) }
            let capture = prepareRehearsal(id)
            let audio = try AVAudioFile(forReading:URL(fileURLWithPath:path))
            try await capture.streamTestAudio(audio)
            // No explicit release. Recognition must finish on quiet or spoken Stop.
            for _ in 0..<90 where model.check.active {
                try await Task.sleep(for:.milliseconds(100))
            }
            if index == 1 && paths.count == 3 && model.check.step == .stop && model.check.retryStop {
                guard !model.check.active, model.check.hasAudio, rehearsal == nil, capture.isClosed,
                      model.guided, model.practice, model.check.sampleName == "ShortStopCheck",
                      model.input == "unsent", model.draft.text.isEmpty, model.heard.isEmpty else {
                    throw TestFailure.unexpectedAction
                }
                print("Long Stop did not pass. Testing the short Stop retry.")
                continue
            }
            guard model.check.step == (index == 0 ? .stop : .passed),
                  capture.isClosed, rehearsal == nil, model.check.hasAudio else {
                print("Step \(index+1) did not complete. Active \(model.check.active), input \(model.check.hasAudio)")
                capture.cancel()
                throw TestFailure.failedStep(index)
            }
            guard model.input == "unsent", model.draft.text.isEmpty, model.heard.isEmpty,
                  model.practice, model.guided else { throw TestFailure.unexpectedAction }
            print("Guided step \(index+1) passed with generated audio and no manual finish")
        }
        guard model.check.step == .passed else { throw TestFailure.failedStep(1) }
        closeRehearsal()
        // Exercise the production Escape monitor with the recogniser running.
        // No global shortcut registration, microphone or desktop dispatch.
        _ = installKeys(global:false) { [weak self] key, down in
            if key == 2 && down { self?.stop() }
        }
        for finishing in [false,true] {
            let trials = CommandLine.arguments.contains("--stress") ? 100 : 1
            var times = [StopTiming]()
            for iteration in 0..<trials {
                openRehearsal()
                guard let id = model.check.begin() else { throw TestFailure.unavailable }
                let capture = prepareRehearsal(id)
                let audio = try AVAudioFile(forReading:URL(fileURLWithPath:paths[0]))
                let feed = Task { try await capture.streamTestAudio(audio) }
                for _ in 0..<40 where !model.check.hasAudio { try await Task.sleep(for:.milliseconds(25)) }
                guard capture.recording, model.check.hasAudio else { throw TestFailure.unavailable }
                if finishing { capture.release() }
                guard finishing ? capture.finishing : capture.recording else { throw TestFailure.unavailable }
                let timing = try timedEscape()
                guard capture.isClosed, rehearsal == nil, !model.guided, model.practice else {
                    throw TestFailure.unexpectedAction
                }
                try await feed.value
                if iteration == trials - 1 { try await Task.sleep(for:.milliseconds(350)) }
                guard capture.isClosed, !model.active, model.input == "unsent", draft.text.isEmpty,
                      !island.canPause, island.request == nil else { throw TestFailure.unexpectedAction }
                times.append(timing)
            }
            printTiming(times, mode:"Guided", finishing:finishing)
        }
        try await checkCommandCancellation(URL(fileURLWithPath:paths[0]),drive:true)
        try await checkCommandCancellation(URL(fileURLWithPath:paths[0]),drive:false)
    }

    private struct StopTiming {
        let revocation: Double
        let speech: Double
        let event: Double
    }

    private func timedEscape() throws -> StopTiming {
        guard let escape = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime, windowNumber:panel.windowNumber,
            context:nil, characters:"\u{1b}", charactersIgnoringModifiers:"\u{1b}",
            isARepeat:false, keyCode:UInt16(kVK_Escape)) else { throw TestFailure.unavailable }
        let valid = desktop.cancellationProbe()
        let previous = ticket
        lastRevocation = nil
        lastSpeechCancellation = nil
        guard valid() else { throw TestFailure.unavailable }
        let start = DispatchTime.now().uptimeNanoseconds
        NSApp.sendEvent(escape)
        let end = DispatchTime.now().uptimeNanoseconds
        guard let gate = lastRevocation, let speech = lastSpeechCancellation,
              start <= gate, gate <= speech, speech <= end, end-start < 200_000_000,
              ticket != previous, !valid() else { throw TestFailure.unexpectedAction }
        return StopTiming(revocation:Double(gate-start)/1_000_000, speech:Double(speech-start)/1_000_000,
                          event:Double(end-start)/1_000_000)
    }

    private func printTiming(_ times:[StopTiming], mode:String, finishing:Bool) {
        func stats(_ values:[Double]) -> String {
            let sorted = values.sorted()
            return String(format:"p95 %.2f ms, max %.2f ms", sorted[Int(ceil(Double(sorted.count)*0.95))-1], sorted[sorted.count-1])
        }
        let phase = finishing ? "finalisation" : "capture"
        print("\(mode) Escape during \(phase) passed \(times.count) times with streamed audio. " +
              "Revocation \(stats(times.map(\.revocation))), input detached \(stats(times.map(\.speech))), test event \(stats(times.map(\.event)))")
    }

    /// The debug entry runs before command handlers or persistent stores are installed.
    /// Observe the primary recogniser without ever routing a transcript or opening an input device.
    private func checkCommandCancellation(_ source: URL,drive:Bool) async throws {
        guard historyStore == nil, model.activity.isEmpty, rehearsal == nil,
              !model.guided, voice.isClosed, model.input == "unsent" else { throw TestFailure.unexpectedAction }
        let trials = CommandLine.arguments.contains("--stress") ? 100 : 1
        model.practice = false
        var callbacks = 0
        var unexpected = false
        var received = false
        voice.bufferReceived = { received = true; callbacks += 1 }
        voice.caption = { _ in callbacks += 1 }
        voice.report = { _ in callbacks += 1 }
        voice.level = { _ in callbacks += 1 }
        voice.localFailure = { unexpected = true }
        voice.execute = { _ in unexpected = true }
        voice.review = { _ in unexpected = true }
        voice.spokenStop = { unexpected = true }
        defer { endDrive(); voice.cancel() }
        for finishing in [false,true] {
            var times = [StopTiming]()
            for iteration in 0..<trials {
                let audio = try AVAudioFile(forReading:source)
                received = false
                model.continuous = drive
                voice.directSpeech = drive
                voice.renewSilence = { unexpected = true }
                voice.recoverEmptyDrive = { unexpected = true; return false }
                let feed = Task { try await voice.streamTestAudio(audio,monitorWake:!drive) }
                for _ in 0..<40 where !received { try await Task.sleep(for:.milliseconds(25)) }
                guard received, voice.recording, !voice.inputRunning else { throw TestFailure.unavailable }
                if finishing { voice.release() }
                guard finishing ? voice.finishing : voice.recording else { throw TestFailure.unavailable }
                island.phase = finishing ? .thinking : .listening
                model.active = true
                model.recording = voice.recording
                model.finishing = voice.finishing
                // Arm the real delayed re-listen path without yielding before Escape.
                // The unsent input independently prevents microphone access on failure.
                if drive { rearmDrive() }
                let queued = driveTask
                guard drive ? queued?.isCancelled == false : queued == nil else { throw TestFailure.unavailable }
                let timing = try timedEscape()
                let stoppedTicket = ticket
                let callbackCount = callbacks
                guard queued?.isCancelled != false, driveTask == nil, !model.continuous, voice.isClosed,
                      !voice.directSpeech, voice.renewSilence == nil, voice.recoverEmptyDrive == nil,
                      !unexpected, model.activity.count == 1, model.activity.first?.event == .stopped else {
                    throw TestFailure.unexpectedAction
                }
                try await feed.value
                await queued?.value
                if iteration == trials-1 { try await Task.sleep(for:.milliseconds(350)) }
                guard callbacks == callbackCount, !unexpected, ticket == stoppedTicket,
                      !model.continuous, driveTask == nil, pendingDriveLaunch == nil,
                      approvalVoice == nil, approvalRetry == nil, !pointerDriver.active,
                      voice.isClosed, !model.active, !model.recording, !model.finishing,
                      model.input == "unsent", model.heard.isEmpty, draft.text.isEmpty,
                      island.phase == .idle, island.request == nil, !island.canPause,
                      model.activity.count == 1, historyStore == nil else { throw TestFailure.unexpectedAction }
                model.activity.removeAll()
                times.append(timing)
            }
            printTiming(times, mode:drive ? "Drive" : "General command", finishing:finishing)
        }
    }
}
#endif
