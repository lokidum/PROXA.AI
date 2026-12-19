#if DEBUG
import AVFoundation

@MainActor extension App {
    /// Isolated callbacks count outcomes without forwarding or logging any speech.
    func checkDictation(_ paths:[String]) async throws {
        let labels = [
            "Draft transcription", "Mid-command spoken Stop", "Hold and release",
            "Longer pause correction", "Vocabulary command",
            "Number choice 1", "Number choice 2", "Number choice 3", "Number choice 4", "Number choice 5",
            "Show window controls", "Window choice 1", "Window choice 2", "Scan panels", "Read image", "Three-step draft plan", "Paused plan prefix", "Insert draft",
            "Scan window controls", "Choose the Zoom button", "Choose Minimise", "Find in TextEdit",
            "Show running apps", "Scan running apps", "Switch to Preview then Finder",
            "Open Chrome", "Search Canva and review the official link", "Standalone Stop", "Open Canva", "Canva poster templates", "Canva presentation templates", "Drive grid", "Drive move", "Drive new tab", "Drive news", "Chrome guide", "Guided Chrome search", "Coach next",
            "Exact wake Stop", "Literal Stop in a draft", "Literal Stop in a search", "Literal Stop after a draft pause"
        ]
        guard paths.count == labels.count else { throw TestFailure.unavailable }
        guard let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
        var failures = [Int]()
        for (index,path) in paths.enumerated() {
            let audio = try AVAudioFile(forReading:URL(fileURLWithPath:path))
            guard audio.processingFormat.sampleRate == 48000, audio.processingFormat.channelCount == 1 else {
                throw TestFailure.unavailable
            }
            let capture = Voice()
            capture.installed = locale
            if index == 3 { capture.pause = .longer }
            var results = 0, stops = 0, partials = 0, reviews = 0
            var evidence:GuidedCheck.StopEvidence?
            capture.stopEvidence = { evidence = $0 }
            var matched = false
            capture.caption = { [weak capture] _ in if capture?.recording == true { partials += 1 } }
            capture.execute = { [weak capture] phrase in
                results += 1
                if let options = capture?.deliveredDraft {
                    guard case .draft(let body) = Command.parse(phrase), body == options.original,
                          (1...3).contains(options.choices.count) else { reviews += 1; return }
                    if index == 39 || index == 41 {
                        print("Case \(index) exact wording available as a separate choice",options.choices.contains { Command.normal($0) == "bus stop" })
                    }
                }
                if index == 0 {
                    let normal = Command.normal(phrase)
                    let spelled = "draft the meeting starts at nine tomorrow"
                    let digit = "draft the meeting starts at 9 tomorrow"
                    matched = normal == spelled || normal == digit
                    if normal == digit { print("Time rendered as a digit") }
                } else if index == 2 { matched = Command.parse(phrase) == .time }
                else if index == 3, case let .vocabulary(.correct(entry)) = Command.parse(phrase) {
                    matched = entry.heard.lowercased() == "tuesday" && entry.spelling.lowercased() == "thursday"
                } else if index == 4 { matched = Command.parse(phrase) == .vocabulary(.show) }
                else if (5...9).contains(index) { matched = NumberChoice.parse(phrase)?.rawValue == index - 4 }
                else if index == 10 { matched = Command.parse(phrase) == .windowNumbers }
                else if index == 11 || index == 12 { matched = WindowChoice.parse(phrase)?.rawValue == index - 10 }
                else if index == 13 { matched = Command.parse(phrase) == .scanPanels }
                else if index == 14 { matched = Command.parse(phrase) == .readImage }
                else if index == 17 { matched = Command.parse(phrase) == .insertDraft }
                else if index == 18 { matched = Command.parse(phrase) == .scanWindow }
                else if index == 19 { matched = WindowChoice.parse(phrase) == .zoom }
                else if index == 20 { matched = WindowChoice.parse(phrase) == .minimise }
                else if index == 21, case .find(let query) = Command.parse(phrase) { matched = query.lowercased() == "the meeting" }
                else if index == 22 { matched = Command.parse(phrase) == .runningApps }
                else if index == 23 { matched = Command.parse(phrase) == .scanApps }
                else if index == 24 { matched = Command.parse(phrase) == .appRoute(["Preview","Finder"]) }
                else if index == 25 { matched = Command.parse(phrase) == .launch("Chrome") || ChromeSuggestion.recognise(phrase) == .openChrome }
                else if index == 26 { matched = Command.parse(phrase) == .browser(.searchCanva(.home,follow:true)) || ChromeSuggestion.recognise(phrase) == .searchCanva }
                else if index == 28 { matched = Command.parse(phrase) == .browser(.canva(.home)) }
                else if index == 29 { matched = Command.parse(phrase) == .browser(.canva(.posters)) }
                else if index == 30 { matched = Command.parse(phrase) == .browser(.canva(.presentations)) }
                else if index == 31 { matched = Drive.addressed(phrase).flatMap(PointerCommand.parse) == .grid }
                else if index == 32 { matched = Drive.addressed(phrase).flatMap(PointerCommand.parse) == .move(50,0) }
                else if index == 33 { matched = Drive.addressed(phrase).flatMap(Command.parse) == .browser(.newTab) }
                else if index == 34 { matched = Drive.addressed(phrase).flatMap(Command.parse) == .browser(.news) }
                else if index == 35 { matched = Drive.addressed(phrase).map(Command.normal) == "guide me through chrome" }
                else if index == 36, case .browser(.search(let query)) = Drive.addressed(phrase).flatMap(Command.parse) {
                    matched = Command.normal(query) == "coastal walks"
                } else if index == 37 { matched = Drive.addressed(phrase).map(Command.normal) == "next" }
                else if index == 39 || index == 41, case .draft(let text) = Command.parse(phrase) {
                    matched = Command.normal(text) == "bus stop"
                } else if index == 40, case .browser(.search(let query)) = Command.parse(phrase) {
                    matched = Command.normal(query) == "bus stop"
                }
                else if (15...16).contains(index), case .draftPlan(let plan) = Command.parse(phrase) {
                    matched = plan.steps.count == 3 && plan.steps[0].lowercased().trimmingCharacters(in:.punctuationCharacters) == (index == 15 ? "good morning" : "hello") &&
                        plan.steps[1] == "\n" && Command.normal(plan.steps[2]) == (index == 15 ? "welcome back" : "world")
                }
            }
            capture.review = { _ in reviews += 1 }
            capture.spokenStop = { [weak capture] in
                stops += 1
                capture?.cancel()
            }
            defer { capture.cancel() }
            try await capture.streamTestAudio(audio,handsFree:index != 2,monitorWake:true)
            if index == 2 {
                guard results == 0, capture.active else { throw TestFailure.unexpectedAction }
                capture.release()
            }
            for _ in 0..<100 where capture.active { try await Task.sleep(for:.milliseconds(100)) }
            let expectedEvidence:GuidedCheck.StopEvidence? = index == 27 ? .bare : index == 38 ? .wake : nil
            let success:Bool
            if let expectedEvidence {
                success = stops == 1 && results == 0 && evidence == expectedEvidence
            } else if index == 1 {
                success = stops == 1 && results == 0
            } else {
                success = stops == 0 && evidence == nil && results == 1 && matched
            }
            guard success, capture.isClosed, reviews == 0, (index != 0 || partials > 0) else {
                print("Case \(index) results \(results), interruptions \(stops), reviews \(reviews), captions \(partials), closed \(capture.isClosed)")
                failures.append(index)
                continue
            }
            print(labels[index] + " passed at 48 kHz")
        }
        if let first = failures.first { throw TestFailure.failedStep(first) }
    }
}
#endif
