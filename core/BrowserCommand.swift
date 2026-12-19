import Foundation

/// Browser commands are data. No transcript becomes a URL, script or shell argument.
enum BrowserCommand: Equatable {
    case newTab, canva, search(String, openCanva:Bool)

    var destination: URL {
        switch self {
        case .newTab: return URL(string:"about:blank")!
        case .canva: return URL(string:"https://www.canva.com/")!
        case .search(let query,_):
            var url = URLComponents(string:"https://www.google.com/search")!
            url.queryItems = [URLQueryItem(name:"q",value:query)]
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
            return url.url!
        }
    }
    var title:String {
        switch self {
        case .newTab: "New Chrome tab"
        case .canva: "Open Canva"
        case .search: "Search Google"
        }
    }
    var detail:String {
        switch self {
        case .newTab: "Open a blank tab in Google Chrome."
        case .canva: "www.canva.com in Google Chrome"
        case .search(let query,let follow):
            "Send “" + query + "” to Google in Chrome." + (follow ? " Review Canva next." : "")
        }
    }

    static func parse(_ raw:String) -> Self? {
        guard raw.utf8.count <= 320, !raw.unicodeScalars.contains(where:{
            CharacterSet.controlCharacters.contains($0) || $0.properties.isDefaultIgnorableCodePoint
        }) else { return nil }
        var words = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        func key(_ word:String) -> String {
            word.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:",.!?"))
        }
        func take(_ prefix:String) -> Bool {
            let tokens = prefix.components(separatedBy:" ")
            guard words.prefix(tokens.count).map(key) == tokens else { return false }
            words.removeFirst(tokens.count)
            return true
        }
        func joiner() { _ = take("and then") || take("and") || take("then") }
        let chrome = take("open google chrome") || take("open chrome") || take("google chrome") || take("chrome")
        if chrome { joiner() }
        let tab = take("open a new tab") || take("open new tab") || take("new tab")
        if tab {
            if words.isEmpty || words.map(key) == ["in","chrome"] { return .newTab }
            joiner()
        }
        if take("open canva") || take("go to canva") || take("open the canva link") {
            return words.isEmpty || words.map(key) == ["in","chrome"] ? .canva : nil
        }
        guard take("search for") || take("search") || take("google") else { return nil }
        if words.suffix(2).map(key) == ["in","chrome"] { words.removeLast(2) }
        guard !words.isEmpty else { return nil }
        if key(words[0]) == "canva" {
            let saved = words
            words.removeFirst()
            if words.isEmpty { return .search("Canva",openCanva:false) }
            joiner()
            if take("open link") || take("open the link") || take("open first link") || take("open the first link") || take("open canva") {
                return words.isEmpty ? .search("Canva",openCanva:true) : nil
            }
            words = saved
        }
        let query = words.joined(separator:" ")
        guard query.count <= 120, !words.map(key).contains("then"),
              !words.map(key).contains("open"), !query.contains("://") else { return nil }
        return .search(query,openCanva:false)
    }
}

/// Only an exact installed application name can proceed to review.
enum InstalledAppRequest {
    static func name(_ raw:String) -> String? {
        let text = raw.trimmingCharacters(in:.whitespaces)
        guard text.utf8.count <= 100, let space = text.firstIndex(of:" "),
              ["open","launch"].contains(text[..<space].lowercased()) else { return nil }
        var name = String(text[text.index(after:space)...]).trimmingCharacters(in:.whitespaces)
        if let last = name.last, ".!?".contains(last) { name.removeLast() }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:" +&'-"))
        guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowed.contains),
              !name.lowercased().split(separator:" ").contains("then") else { return nil }
        return name
    }
}

/// Only voice input may suggest these corrections. Both require explicit review.
enum ChromeSuggestion: Equatable {
    case openChrome, searchCanva

    static func recognise(_ text:String) -> Self? {
        let words = Command.normal(text).split(whereSeparator: { $0.isWhitespace || ",.!?".contains($0) })
        if words == ["open","crime"] { return .openChrome }
        guard words.count == 8, words.prefix(5).elementsEqual(["chrome","open","new","tab","search"]),
              ["canver","canva"].contains(words[5]), words[6] == "open",
              ["ling","link"].contains(words[7]) else { return nil }
        return .searchCanva
    }
}
