import AVFoundation
import Foundation

/// Uses only generated fixture audio. No mic, saved text or desktop executor.
@main @MainActor struct WakeRecoveryCheck {
    enum Outcome: Equatable { case veto, time, stop, unexpected }
    enum Failure: Error { case unavailable, invalidAudio, timeout, wrongResult, noMonitor }

    static func main() async throws {
        guard #available(macOS 26,*), let locale = await LocalTranscriber.installedLocale(),
              LocalTranscriber.supportsDictation(locale) else { throw Failure.unavailable }
        for (file,inject,expected) in [("VoiceCheck",true,Outcome.veto),("VoiceCheck",false,.time),
                                       ("ShortStopCheck",true,.stop),("VoiceCheck",false,.time),
                                       ("Chrome",true,.veto),("VoiceCheck",false,.time)] {
            let result = try await check(locale,file,inject:inject)
            guard result == expected else {
                print("Expected",expected,"received",result)
                throw Failure.wrongResult
            }
            print(file,inject ? "Injected monitor failure" : "Fresh monitored capture",result)
        }
    }

    @available(macOS 26,*)
    static func check(_ locale:Locale,_ name:String,inject:Bool) async throws -> Outcome {
        let url = name == "Chrome" ? URL(fileURLWithPath:CommandLine.arguments[2]) :
            URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(name+".aiff")
        let file = try AVAudioFile(forReading:url)
        guard file.length > 0, Double(file.length) < file.processingFormat.sampleRate * 5,
              let pcm = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:4096)
        else { throw Failure.invalidAudio }
        var terminal = [Outcome]()
        var primaryFailed = false
        var session = VoiceSession()
        let now = { ProcessInfo.processInfo.systemUptime }
        let id = session.start(handsFree:true,now:now())
        let pipeline = LocalTranscriber(locale:locale,mode:.command,monitorWake:true,draftOptions:{ _ in },
                                        speechModelFailed:{ primaryFailed = true }) { text,final,failed in
            switch session.receive(text,final:final,failed:failed,id:id,now:now()) {
            case .none: break
            case .stop: terminal.append(.stop)
            case .review(let words):
                let target = name == "Chrome"
                    ? (Command.parse(words) == .launch("Chrome") || ChromeSuggestion.recognise(words) == .openChrome)
                    : Command.parse(words) == .time
                terminal.append(failed && target ? .veto : .unexpected)
            case .run(let words): terminal.append(final && Command.parse(words) == .time ? .time : .unexpected)
            default: terminal.append(.unexpected)
            }
        }
        var secondRead = false
        pipeline.chromeCheck = { _ in secondRead = true }
        defer { pipeline.cancel() }
        guard pipeline.hasWakeMonitor else { throw Failure.noMonitor }
        if inject {
            pipeline.failWakeMonitorForTest()
            let limit = ContinuousClock.now + .seconds(5)
            while pipeline.monitorErrors == 0 && ContinuousClock.now < limit {
                try await Task.sleep(for:.milliseconds(10))
            }
            guard pipeline.monitorErrors == 1, terminal.isEmpty else { throw Failure.wrongResult }
        }
        while file.framePosition < file.length {
            try file.read(into:pcm,frameCount:4096)
            guard pcm.frameLength > 0 else { throw Failure.invalidAudio }
            pipeline.append(pcm)
            await Task.yield()
        }
        pipeline.finish()
        let deadline = ContinuousClock.now + .seconds(10)
        while terminal.isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for:.milliseconds(20)) }
        guard let first = terminal.first else { throw Failure.timeout }
        pipeline.cancel()
        try await Task.sleep(for:.milliseconds(80))
        guard !primaryFailed, !secondRead, pipeline.monitorErrors == (inject ? 1 : 0) else { throw Failure.wrongResult }
        return terminal.count == 1 ? first : .unexpected
    }
}
