#if DEBUG
import AVFoundation

@MainActor extension App {
    enum TestFailure: Error { case unavailable, failedStep(Int), unexpectedAction }

    func checkGuidedPipeline(_ paths: [String]) async throws {
        guard let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
        useEngine(locale)
        model.input = "unsent"
        openRehearsal()
        for (index,path) in paths.enumerated() {
            guard let id = model.check.begin() else { throw TestFailure.failedStep(index) }
            let capture = prepareRehearsal(id)
            let audio = try AVAudioFile(forReading:URL(fileURLWithPath:path))
            try await capture.streamTestAudio(audio)
            // No explicit release. Recognition must finish on quiet or spoken Stop.
            for _ in 0..<90 where model.check.active {
                try await Task.sleep(for:.milliseconds(100))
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
        closeRehearsal()
    }
}
#endif
