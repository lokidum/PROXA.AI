import Foundation

/// The caller checks the wake word and binds these one-based choices to a
/// current browser snapshot. A malformed choice must not become an app name.
enum ResultCommand: Equatable {
    case show, open(Int), about([String]), single, dismiss, invalid
    case showTemplates, template(Int), templateAbout([String]), dismissTemplates

    private static let reserved: Set<String> = [
        "and", "then", "or", "also", "next", "after", "before", "instead", "please",
        "proxa", "proxy", "proxes", "peroxa", "stop", "cancel", "confirm", "approve",
        "open", "launch", "click", "press", "select", "choose", "run", "execute", "type",
        "delete", "send", "share", "post", "publish", "download", "install", "upload",
        "search", "navigate", "go", "play", "pause", "close", "quit", "save", "copy",
        "paste", "move", "drag", "scroll", "show", "hide", "dismiss", "switch", "draft",
        "use", "keep", "replace", "undo", "redo", "toggle", "result", "results", "link", "links",
        "http", "https", "www", "dot", "slash", "ftp", "file", "javascript"
    ]

    private static func validTopic(_ words:[String]) -> Bool {
        (2...8).contains(words.count) && words.allSatisfy { word in
            !word.isEmpty && word.utf8.count <= 100 && !reserved.contains(word) &&
            word.allSatisfy { $0.isLetter || $0.isNumber } &&
            !word.unicodeScalars.contains { $0.properties.isDefaultIgnorableCodePoint }
        }
    }

    /// Return every matching row. An exact title has no priority over another
    /// visible title containing the same phrase. Only a unique row may be used.
    static func titleMatches(_ words:[String], titles:[String]) -> [Int] {
        let topic = words.map { $0.lowercased() }
        guard validTopic(topic), (1...3).contains(titles.count) else { return [] }
        var matches = [Int]()
        for (index,title) in titles.enumerated() {
            guard title.utf8.count <= 1024, title.count <= 240,
                  title.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
                  !title.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint })
            else { return [] }
            let tokens = title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if tokens.indices.contains(where:{ tokens[$0...].starts(with:topic) }) {
                matches.append(index)
            }
        }
        return matches
    }

    static func parse(_ raw: String) -> Self? {
        let lower = raw.lowercased()
        let tokens = lower.split { !$0.isLetter && !$0.isNumber }
        guard let verb = tokens.first, ["show", "list", "hide", "dismiss", "dismissed", "open", "click", "launch"].contains(verb) else { return nil }
        let rest = tokens.dropFirst()
        let subject = rest.first == "the" ? rest.dropFirst() : rest
        guard let first = subject.first else { return nil }
        let templateNouns: Set<Substring> = ["template", "templates"]
        let nouns: Set<Substring> = ["result", "results", "link", "links"]
        let templateChoice = subject.prefix(2).contains { word in
            templateNouns.contains { word == $0 || (word.hasPrefix($0) && word.dropFirst($0.count).first?.isNumber == true) }
        }
        if verb == "launch" { return templateChoice ? .invalid : nil }
        // The gallery is a browser destination, not a choice from the picker.
        if tokens.starts(with:["open","canva","templates"]), BrowserCommand.parse(raw) == .canva(.templates) { return nil }
        // Preserve the established, fixed destination for the official Canva shortcut.
        if tokens.starts(with: ["open", "the", "canva", "link"]) { return nil }
        let partial = subject.count == 1 && ["first", "second", "third", "1st", "2nd", "3rd"].contains(first)
        let joined = nouns.contains { first.hasPrefix($0) && first.dropFirst($0.count).first?.isNumber == true }
        guard partial || joined || templateChoice || nouns.contains(first) || subject.dropFirst().first.map(nouns.contains) == true
        else { return nil }

        guard raw.utf8.count <= 100, raw.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !raw.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint })
        else { return .invalid }
        var text = lower.trimmingCharacters(in: .whitespaces)
        if let last = text.last, ".!?".contains(last) { text.removeLast() }
        let words = text.split(separator: " ")
        switch words.joined(separator: " ") {
        case "show canva templates", "show templates": return .showTemplates
        case "dismiss templates", "hide templates", "dismissed templates": return .dismissTemplates
        case "show results", "show search results", "list results": return .show
        case "dismiss results", "hide results": return .dismiss
        case "open link", "open the link": return .single
        default: break
        }
        guard words.first == "open" || words.first == "click" else { return .invalid }
        var choice = words.dropFirst()
        if choice.first == "the" { choice = choice.dropFirst() }
        if words.first == "open", choice.starts(with:["result","about"]) || choice.starts(with:["template","about"]) {
            let topic = choice.dropFirst(2).map(String.init)
            guard validTopic(topic) else { return .invalid }
            return choice.first == "template" ? .templateAbout(topic) : .about(topic)
        }
        guard choice.count == 2, let a = choice.first, let b = choice.last else { return .invalid }
        func numbered(_ index:Int) -> Self {
            a == "template" || b == "template" ? .template(index) : .open(index)
        }
        if a == "result" || a == "link" || a == "template" {
            switch b {
            case "one", "1": return numbered(1)
            case "two", "2": return numbered(2)
            case "three", "3": return numbered(3)
            default: return .invalid
            }
        }
        guard b == "result" || b == "link" || b == "template" else { return .invalid }
        switch a {
        case "first", "1st": return numbered(1)
        case "second", "2nd": return numbered(2)
        case "third", "3rd": return numbered(3)
        default: return .invalid
        }
    }
}
