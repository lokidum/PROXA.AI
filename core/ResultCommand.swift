import Foundation

/// The caller checks the wake word and binds these one-based choices to a
/// current browser snapshot. A malformed choice must not become an app name.
enum ResultCommand: Equatable {
    case show, open(Int), about([String]), single, dismiss, invalid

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
        guard let verb = tokens.first, ["show", "list", "hide", "dismiss", "open", "click"].contains(verb) else { return nil }
        let rest = tokens.dropFirst()
        let subject = rest.first == "the" ? rest.dropFirst() : rest
        guard let first = subject.first else { return nil }
        let nouns: Set<Substring> = ["result", "results", "link", "links"]
        // Preserve the established, fixed destination for the official Canva shortcut.
        if tokens.starts(with: ["open", "the", "canva", "link"]) { return nil }
        let partial = subject.count == 1 && ["first", "second", "third", "1st", "2nd", "3rd"].contains(first)
        let joined = nouns.contains { first.hasPrefix($0) && first.dropFirst($0.count).first?.isNumber == true }
        guard partial || joined || nouns.contains(first) || subject.dropFirst().first.map(nouns.contains) == true
        else { return nil }

        guard raw.utf8.count <= 100, raw.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !raw.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint })
        else { return .invalid }
        var text = lower.trimmingCharacters(in: .whitespaces)
        if let last = text.last, ".!?".contains(last) { text.removeLast() }
        let words = text.split(separator: " ")
        switch words.joined(separator: " ") {
        case "show results", "show search results", "list results": return .show
        case "dismiss results", "hide results": return .dismiss
        case "open link", "open the link": return .single
        default: break
        }
        guard words.first == "open" || words.first == "click" else { return .invalid }
        var choice = words.dropFirst()
        if choice.first == "the" { choice = choice.dropFirst() }
        if words.first == "open", choice.starts(with:["result","about"]) {
            let topic = choice.dropFirst(2).map(String.init)
            return validTopic(topic) ? .about(topic) : .invalid
        }
        guard choice.count == 2, let a = choice.first, let b = choice.last else { return .invalid }
        if a == "result" || a == "link" {
            switch b {
            case "one", "1": return .open(1)
            case "two", "2": return .open(2)
            case "three", "3": return .open(3)
            default: return .invalid
            }
        }
        guard b == "result" || b == "link" else { return .invalid }
        switch a {
        case "first", "1st": return .open(1)
        case "second", "2nd": return .open(2)
        case "third", "3rd": return .open(3)
        default: return .invalid
        }
    }
}
