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
                let sensitive:Set<Substring> = ["password","passwords","passcode","pin","cvv","otp","secret","token",
                    "login","passphrase","verification","authentication","keychain","account","bank","credit"]
                let digits:Set<Substring> = ["zero","one","two","three","four","five","six","seven","eight","nine","oh"]
                guard !words.contains(where:sensitive.contains),
                      query.filter(\.isNumber).count + words.filter(digits.contains).count <= 8 else { return nil }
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

    // A missed pair is a prompt to repeat, never permission to launch.
    static func previewRetry(_ raw:String) -> Bool {
        raw.lowercased() == "proxa preview then open canva post templates"
    }

    // The first pass must contain every word of the proposed pair among its
    // own segment alternatives. This check only permits a second reading.
    static func needsPreviewReading(_ parts:[String], alternatives:[[String]]) -> Bool {
        guard parts.count == alternatives.count, (1...8).contains(parts.count),
              previewRetry(parts.joined(separator:" "))
        else { return false }
        let target = "proxa open preview then open canva poster templates"
        let permitted = [target, "proxa preview then open canva post templates",
                         "proxa preview then open canva poster templates",
                         "proxa open preview then open canva post templates"]
        var prefixes:Set<String> = [""]
        for (part,options) in zip(parts,alternatives) {
            var next = Set<String>()
            for word in [part] + options.prefix(5) {
                guard word.utf8.count <= 64, word.utf8.allSatisfy({ (32...126).contains($0) }),
                      !VoiceSession.interrupts(word,driveInput:true) else { return false }
                for prefix in prefixes {
                    let candidate = prefix.isEmpty ? word.lowercased() : prefix + " " + word.lowercased()
                    // Never discard a competing app, verb or destination to make a match.
                    guard permitted.contains(where:{ $0 == candidate || $0.hasPrefix(candidate + " ") })
                    else { return false }
                    next.insert(candidate)
                }
            }
            guard !next.isEmpty else { return false }
            prefixes = next
        }
        return prefixes.contains(target) && prefixes.allSatisfy(permitted.contains)
    }

    // Never insert an absent wake word, launch verb or destination. The
    // independent top final must supply all three, without action hints.
    static func previewReading(_ raw:String, second:String) -> String {
        guard previewRetry(raw),
              second.utf8.count <= 80, second.utf8.allSatisfy({ (32...126).contains($0) }),
              second.lowercased().hasPrefix("proxa ") || second.lowercased().hasPrefix("proxa, "),
              DrivePair.parse(second) == .request("Preview",.canva(.posters)) else { return raw }
        var phrase = second.lowercased()
        if phrase.hasSuffix(".") { phrase.removeLast() }
        guard ["proxa open preview","proxa, open preview"].contains(where: {
            phrase == $0 + " then open canva poster templates" ||
            phrase == $0 + ", then open canva poster templates"
        }) else { return raw }
        return second
    }

    static func premiereRetry(_ raw:String) -> Bool {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }),
              Drive.validWake(raw), var phrase = Drive.addressed(raw)?.lowercased() else { return false }
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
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
