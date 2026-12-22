import Foundation

func checkCaptionLimits() {
    check(CaptionLimits.silenceSeconds == 300 && CaptionLimits.hardLimitSeconds == 3600, "five minutes of silence, one hour at most")
    check(CaptionLimits.verdict(elapsed: 10, quiet: 10) == .keep, "fresh captions keep going")
    check(CaptionLimits.verdict(elapsed: 299, quiet: 299) == .keep, "just under the silence limit keeps going")
    check(CaptionLimits.verdict(elapsed: 300, quiet: 300) == .silence, "five quiet minutes stop the captions")
    check(CaptionLimits.verdict(elapsed: 1800, quiet: 20) == .keep, "words heard recently keep a long run going")
    check(CaptionLimits.verdict(elapsed: 1800, quiet: 301) == .silence, "silence after a long run still stops")
    check(CaptionLimits.verdict(elapsed: 3599, quiet: 0) == .keep, "just under the hard limit keeps going")
    check(CaptionLimits.verdict(elapsed: 3600, quiet: 0) == .limit, "the hard limit stops captions that are still busy")
    check(CaptionLimits.verdict(elapsed: 4000, quiet: 4000) == .limit, "when both apply the hard limit is the reason")
    check(CaptionLimits.notice(.keep) == nil, "no notice while captions continue")
    let silence = CaptionLimits.notice(.silence) ?? ""
    let limit = CaptionLimits.notice(.limit) ?? ""
    check(silence.contains("5 minutes of silence") && limit.contains("60 minute limit"), "the notices say why captions stopped")
    check(!silence.contains("\u{2014}") && !silence.contains("\u{2013}") && !limit.contains("\u{2014}") && !limit.contains("\u{2013}"), "no long dash in the notices")
    let source = (try? String(contentsOfFile: "apps/macos/LiveCaptions.swift", encoding: .utf8)) ?? ""
    check(source.contains("CaptionLimits.verdict(") && source.contains("end(notice)"), "the caption loop stops on the verdict")
    check(source.contains("owner.speech.start(notice") && source.contains(".announcementRequested"), "the notice is spoken and announced")
    check(source.contains("invalidate()\n        phase = .ended"), "the audio is released before the notice is shown")
    check(!source.contains("print(") && !source.contains("NSLog") && !source.contains("os_log"), "captions never log")
    check(source.contains("case .ended, .failed: return \"Close\""), "an ended or failed caption window has a Close button, not Stop captions")
    check(source.contains("Button(\"Start again\",action:session.startAgain)"), "an ended caption window can start again")
    let again = source.components(separatedBy: "func startAgain() {").dropFirst().first?.components(separatedBy: "\n    }").first ?? ""
    check(again.contains("phase = .consent") && !again.contains("start()"), "Start again shows the consent screen and does not start capture")
}
