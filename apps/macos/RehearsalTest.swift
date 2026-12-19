#if DEBUG
import AVFoundation
import AppKit
import Carbon

@MainActor extension App {
    enum TestFailure: Error { case unavailable, failedStep(Int), unexpectedAction }

    func checkGuidedPipeline(_ paths: [String]) async throws {
        guard let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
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
            var times = [Double]()
            for iteration in 0..<trials {
                openRehearsal()
                guard let id = model.check.begin() else { throw TestFailure.unavailable }
                let capture = prepareRehearsal(id)
                let audio = try AVAudioFile(forReading:URL(fileURLWithPath:paths[0]))
                let feed = Task { try await capture.streamTestAudio(audio) }
                for _ in 0..<40 where !model.check.hasAudio { try await Task.sleep(for:.milliseconds(25)) }
                guard capture.recording, model.check.hasAudio else { throw TestFailure.unavailable }
                if finishing { capture.release() }
                guard finishing ? capture.finishing : capture.recording,
                      let escape = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:[],
                        timestamp:ProcessInfo.processInfo.systemUptime, windowNumber:panel.windowNumber,
                        context:nil, characters:"\u{1b}", charactersIgnoringModifiers:"\u{1b}",
                        isARepeat:false, keyCode:UInt16(kVK_Escape)) else { throw TestFailure.unavailable }
                let valid = desktop.cancellationProbe()
                let previous = ticket
                let start = DispatchTime.now().uptimeNanoseconds
                NSApp.sendEvent(escape)
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                guard elapsed < 200, ticket != previous, !valid(), capture.isClosed, rehearsal == nil,
                      !model.guided, model.practice else { throw TestFailure.unexpectedAction }
                try await feed.value
                if iteration == trials - 1 { try await Task.sleep(for:.milliseconds(350)) }
                guard capture.isClosed, !model.active, model.input == "unsent", draft.text.isEmpty,
                      !island.canPause, island.request == nil else { throw TestFailure.unexpectedAction }
                times.append(elapsed)
            }
            let p95 = times.sorted()[Int(ceil(Double(trials) * 0.95)) - 1]
            print(String(format:"Escape during %@ passed %d times, p95 %.2f ms, max %.2f ms with streamed audio",
                         finishing ? "finalisation" : "capture",trials,p95,times.max()!))
        }
    }
}
#endif
