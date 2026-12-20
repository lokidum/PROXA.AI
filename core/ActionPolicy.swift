import Foundation

/// Matches only final Drive commands. Typed input, recovered text and meeting captions
/// never enter this policy. Keep the query separate from any executable address.
enum ActionPolicy {
    enum Navigation: Equatable {
        case launch(String), browser(BrowserCommand), followCanva
    }

    static func navigation(_ command: String) -> Navigation? {
        let phrase = Command.normal(command)
        if ["open link","open the link","open first link","open the first link",
            "click the first result","open the first result","click first result"].contains(phrase) {
            return .followCanva
        }
        guard ResultCommand.parse(command) == nil else { return nil }
        if case .browser(let browser) = Command.parse(command) {
            if let query = browser.query {
                let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }
                guard !words.contains(where: { ["password","passcode","pin","cvv","otp"].contains($0) }),
                      !words.contains(where: { $0.count >= 9 && $0.allSatisfy(\.isNumber) }) else { return nil }
            }
            return .browser(browser)
        }
        guard phrase.hasPrefix("open ") || phrase.hasPrefix("launch "),
              let name = InstalledAppRequest.name(command), ChromeSuggestion.recognise(command) == nil else { return nil }
        if case .launch(let canonical) = Command.parse(command) { return .launch(canonical) }
        guard !["bank","wallet","password","keychain","terminal","settings","installer","script editor"].contains(where:name.lowercased().contains)
        else { return nil }
        return .launch(name)
    }

    // Only use an actual alternative from the same final segment. Never infer a
    // click, query, edit, confirmation or Stop from a lower-ranked hypothesis.
    static func preferredFinal(_ parts:[String],alternatives:[[String]]) -> String {
        let raw = parts.joined(separator:" ")
        guard parts.count == alternatives.count, parts.count <= 4, !VoiceSession.interrupts(raw) else { return raw }
        let allowed:Set<String>
        switch Command.normal(raw) {
        case "open crime": allowed = ["open chrome"]
        case "move lift", "move ride": allowed = ["move left","move right"]
        default: return raw
        }
        var candidates = Set<String>()
        for index in parts.indices {
            for alternative in alternatives[index].prefix(5) {
                var copy = parts
                copy[index] = alternative
                let phrase = Command.normal(copy.joined(separator:" "))
                if allowed.contains(phrase) { candidates.insert(phrase) }
            }
        }
        guard candidates.count == 1, let only = candidates.first else { return raw }
        return only
    }

    // Only a completed, known gallery miss can request an independent local
    // reading. Never substitute a missing wake word or release an arbitrary verb.
    static func needsGalleryReading(_ raw:String) -> Bool {
        ["shug hand templates","shug canva templates"].contains(raw.lowercased())
    }

    static func galleryReading(_ raw:String, second:String) -> String {
        guard needsGalleryReading(raw),
              ["show canva templates","show canva templates."].contains(second.lowercased())
        else { return raw }
        return "Show Canva templates"
    }

    static func premiereRetry(_ raw:String) -> Bool {
        guard Drive.validWake(raw), let phrase = Drive.addressed(raw)?.lowercased() else { return false }
        return ["go to the employment","go to the end point","go to the endpoint"].contains(phrase)
    }

    static func shortCommand(_ raw:String) -> Bool {
        let text = Drive.addressed(raw) ?? raw
        if let action = navigation(text) {
            switch action {
            case .browser(.newTab), .followCanva: return true
            case .launch(let name): return name == "Chrome" || Command.apps.values.contains(name)
            default: return false
            }
        }
        if let pointer = PointerCommand.parse(text) {
            switch pointer {
            case .grid, .dismissGrid, .cell, .show, .hide, .here, .centre, .screen: return true
            default: return false
            }
        }
        return ["scroll down","scroll up","next desktop","previous desktop"].contains(Command.normal(text))
    }
}
