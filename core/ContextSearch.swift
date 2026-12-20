import Foundation

/// Local searches stay local, including malformed app names. Only nil allows
/// another route to interpret the utterance as a browser or guide request.
enum ContextSearch: Equatable, Sendable {
    case current(String)
    case named(String, String)
    case invalid

    private static func app(_ raw:String) -> String? {
        var key = raw.lowercased()
        if key.hasSuffix(" app") { key.removeLast(4) }
        if key.hasPrefix("the ") { key.removeFirst(4) }
        if ["note","my notes","my note","apple notes","apple note"].contains(key) { key = "notes" }
        guard ["notes","finder","preview","calendar","contacts","reminders","photos"].contains(key) else { return nil }
        return Command.apps[key]
    }

    private static func safe(_ raw:String) -> Bool {
        raw.utf8.count <= 320 && !raw.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0) || $0.properties.isDefaultIgnorableCodePoint
        }
    }

    private static func body(_ raw:String) -> String {
        var text = Drive.addressed(raw) ?? raw
        text = text.split(whereSeparator: \.isWhitespace).joined(separator:" ")
        if let last = text.last, ".!?".contains(last) { text.removeLast() }
        return text
    }

    static func followUp(_ raw:String) -> String? {
        guard safe(raw), Drive.addressed(raw) == nil || Drive.validWake(raw) else { return nil }
        var key = body(raw).lowercased()
        if let prefix = ["search in ","search ","in ","try "].first(where:key.hasPrefix) { key.removeFirst(prefix.count) }
        return app(key)
    }

    /// Reusing a previous query requires a deliberate, addressed destination.
    /// A bare app name is still useful for identification, never for transfer.
    static func transferDestination(_ raw:String) -> String? {
        guard safe(raw), Drive.addressed(raw) != nil, Drive.validWake(raw),
              !VoiceSession.interrupts(raw,driveInput:true) else { return nil }
        var key = body(raw).lowercased()
        guard let prefix = ["try that in ","try ","search in ","look in "].first(where:key.hasPrefix) else { return nil }
        key.removeFirst(prefix.count)
        if key.hasSuffix(" instead") { key.removeLast(" instead".count) }
        return app(key)
    }

    // Only an explicit browser destination or an independently bound Chrome
    // window may turn a current-app request into a network search.
    static func namesChrome(_ raw:String) -> Bool {
        let key = body(raw).lowercased()
        return key.hasPrefix("search ") && (BrowserCommand.chromePrefixes.contains { key.hasPrefix($0 + " ") } ||
            BrowserCommand.chromeSuffixes.contains { key.hasSuffix(" " + $0.joined(separator:" ")) })
    }

    static func chromeSearch(_ raw:String,currentChrome:Bool) -> BrowserCommand? {
        guard safe(raw), Drive.addressed(raw) == nil || Drive.validWake(raw),
              !VoiceSession.interrupts(raw,driveInput:true) else { return nil }
        let command = body(raw)
        let key = command.lowercased()
        guard namesChrome(raw) || currentChrome,
              key.hasPrefix("search for ") || BrowserCommand.chromePrefixes.contains(where:{ key.hasPrefix($0 + " ") }),
              case .browser(let browser) = ActionPolicy.navigation(command),
              let query = browser.query, case .current(let checked) = parse("search for " + query),
              checked == query else { return nil }
        let terms = query.lowercased().split { !$0.isLetter && !$0.isNumber }
        let localTerms:Set<Substring> = ["notes","finder","mail","messages","contacts","calendar","reminders","photos","chrome"]
        guard !terms.contains(where:localTerms.contains) else { return nil }
        switch browser {
        case .search, .searchCanva(_,false): return browser
        default: return nil
        }
    }

    static func parse(_ raw:String) -> Self? {
        let text = body(raw)
        let lower = text.lowercased()
        let tokens = lower.split { !$0.isLetter && !$0.isNumber }
        guard let verb = tokens.first else { return nil }
        let opening = verb == "open" || verb == "launch"
        if opening {
            if case .request = DrivePair.parse(raw) { return nil }
            if ResultCommand.parse(text) != nil { return nil }
            let rest = tokens.dropFirst()
            guard rest.first != "chrome", !rest.starts(with:["google","chrome"]),
                  !rest.starts(with:["new","tab"]), !rest.starts(with:["a","new","tab"]),
                  rest.contains("search") || rest.contains("find") else { return nil }
        } else if verb != "search" && verb != "find" { return nil }
        guard safe(raw), Drive.addressed(raw) == nil || Drive.validWake(raw),
              !VoiceSession.interrupts(raw,driveInput:true) else { return .invalid }
        var target:String?
        var words = text.components(separatedBy:" ")
        if opening {
            // Local dictation sometimes drops “and” after the app name.
            // Only recover an exact named local destination and literal search verb.
            if words.count > 3, app(words[1]) != nil,
               ["search","find"].contains(words[2].lowercased()) {
                words.insert("then",at:2)
            }
            guard let separator = words.firstIndex(where:{ ["then","and"].contains($0.lowercased()) }),
                  separator > 1 else { return .invalid }
            var name = words[1..<separator].joined(separator:" ")
            if name.last == "," { name.removeLast() }
            let joiner = words[separator].lowercased()
            words.removeFirst(separator+1)
            if joiner == "and", words.first?.lowercased() == "then" { words.removeFirst() }
            guard let name = app(name) else { return .invalid }
            target = name
        }
        guard let first = words.first?.lowercased(), ["search","find"].contains(first) else { return .invalid }
        let phrase = words.joined(separator:" ")
        let key = phrase.lowercased()
        if ["search google for ","search the web for ","search web for ","search youtube ","search you tube "].contains(where:key.hasPrefix) { return nil }
        if target == nil {
            if ManualRequest.parse(phrase) != nil || DocumentSearch.query(phrase) != nil { return nil }
            if ["find a song ","find a video "].contains(where:key.hasPrefix) && !key.contains(" in ") { return nil }
            if key.hasSuffix(" in chrome") || key.hasSuffix(" in google chrome") { return nil }
        }
        words.removeFirst()
        if let index = words.firstIndex(where: { $0.lowercased() == "for" }), index > 0, first == "search" {
            var name = words[..<index].joined(separator:" ").lowercased()
            if name.hasPrefix("in ") { name.removeFirst(3) }
            guard target == nil, let name = app(name) else { return .invalid }
            target = name
            words.removeFirst(index+1)
        } else if words.first?.lowercased() == "for" { words.removeFirst() }
        if let index = words.lastIndex(where:{ $0.lowercased() == "in" }) {
            let suffix = words.dropFirst(index+1).joined(separator:" ")
            guard target == nil, let name = app(suffix) else { return .invalid }
            target = name
            words.removeSubrange(index...)
        }
        let query = words.joined(separator:" ")
        let terms = query.lowercased().split { !$0.isLetter && !$0.isNumber }
        let blocked:Set<Substring> = ["then","proxa","password","passwords","passcode","otp","pin","cvv","token","login",
            "send","publish","delete","confirm","click","launch","open","upload","download","share","buy","paste",
            "execute","http","https","www","stop","cancel"]
        guard !terms.isEmpty, query.count <= 120, !terms.contains(where:blocked.contains),
              query.allSatisfy({ $0.isLetter || $0.isNumber || " '-’&".contains($0) }),
              query.filter(\.isNumber).count <= 8 else { return .invalid }
        if let target { return .named(target,query) }
        return .current(query)
    }
}
