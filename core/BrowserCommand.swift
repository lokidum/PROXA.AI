import Foundation

/// Only these reviewed addresses may follow a Google search.
enum CanvaPage: String, CaseIterable {
    case home = "Canva"
    case templates = "Canva templates"
    case instagram = "Canva Instagram post templates"
    case posters = "Canva poster templates"
    case presentations = "Canva presentation templates"

    var address: String {
        switch self {
        case .home: "www.canva.com/"
        case .templates: "www.canva.com/templates/"
        case .instagram: "www.canva.com/instagram-posts/templates/"
        case .posters: "www.canva.com/posters/templates/"
        case .presentations: "www.canva.com/presentations/templates/"
        }
    }
}

/// Browser commands are data. No transcript becomes a URL, script or shell argument.
enum BrowserCommand: Equatable {
    case newTab, canva(CanvaPage), search(String), searchCanva(CanvaPage, follow:Bool)

    case youtube(String), news

    var query: String? {
        switch self {
        case .search(let text), .youtube(let text): text
        case .searchCanva(let page,_): page.rawValue
        default: nil
        }
    }

    var destination: URL {
        switch self {
        case .newTab: return URL(string:"about:blank")!
        case .canva(let page): return URL(string:"https://" + page.address)!
        case .news: return URL(string:"https://news.google.com/home?hl=en-AU&gl=AU&ceid=AU%3Aen")!
        case .search, .searchCanva, .youtube:
            let youtube = if case .youtube = self { true } else { false }
            var url = URLComponents(string:youtube ? "https://www.youtube.com/results" : "https://www.google.com/search")!
            url.queryItems = [URLQueryItem(name:youtube ? "search_query" : "q",value:query)]
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
            return url.url!
        }
    }
    var title:String {
        switch self {
        case .newTab: "New Chrome tab"
        case .canva(let page): "Open " + page.rawValue
        case .youtube: "Search YouTube"
        case .news: "Open Google News"
        case .search, .searchCanva: "Search Google"
        }
    }
    var detail:String {
        switch self {
        case .newTab: return "Open a blank tab in Google Chrome."
        case .canva(let page): return page.address + " in Google Chrome"
        case .news: return "Australian headlines at news.google.com in Chrome."
        case .youtube(let text): return "Send “" + text + "” to YouTube in Chrome."
        case .search, .searchCanva:
            let text = "Send “" + (query ?? "") + "” to Google in Chrome."
            if case .searchCanva(_,true) = self { return text + " Review the official Canva page next." }
            return text
        }
    }

    static let chromeSuffixes = [["in","google","chrome"],["with","google","chrome"],
                                 ["in","chrome"],["with","chrome"]]
    static let chromePrefixes = ["search chrome for","search google chrome for","search with chrome for",
                                 "search with google chrome for","search in chrome for","search in google chrome for"]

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
        for suffix in chromeSuffixes where words.suffix(suffix.count).map(key) == suffix {
            words.removeLast(suffix.count)
            break
        }
        func safeQuery() -> String? {
            let query = words.joined(separator:" ")
            guard !words.isEmpty, query.count <= 120, !words.map(key).contains("then"),
                  !words.map(key).contains("open"), !query.contains("://") else { return nil }
            return query
        }
        if take("browse news") || take("browse the news") || take("open google news") {
            return words.isEmpty ? .news : nil
        }
        // Explicit local document searches must never be routed to the web.
        if DocumentSearch.query(raw) != nil { return nil }
        if take("search youtube") || take("search you tube") {
            _ = take("for")
            return safeQuery().map(Self.youtube)
        }
        if take("find a song") || take("find a video") {
            _ = take("called") || take("titled")
            return safeQuery().map(Self.youtube)
        }
        func canvaPage() -> CanvaPage? {
            guard take("canva") else { return nil }
            if take("instagram post templates") || take("instagram templates") { return .instagram }
            if take("poster templates") || take("poster template") { return .posters }
            if take("presentation templates") || take("presentation template") { return .presentations }
            if take("templates") { return .templates }
            return .home
        }
        if take("open the canva link") { return words.isEmpty ? .canva(.home) : nil }
        if take("open") || take("go to") || take("browse") {
            guard let page = canvaPage(), words.isEmpty else { return nil }
            return .canva(page)
        }
        guard chromePrefixes.contains(where:take) || take("search google for") || take("search the web for") || take("search web for") ||
              take("search for") || take("search") || take("google"), !words.isEmpty else { return nil }
        let saved = words
        if let page = canvaPage() {
            if words.isEmpty { return .searchCanva(page,follow:false) }
            joiner()
            if take("open link") || take("open the link") || take("open first link") || take("open the first link") || take("open canva") {
                return words.isEmpty ? .searchCanva(page,follow:true) : nil
            }
            guard page == .home, !saved.map(key).contains(where:{ $0 == "template" || $0 == "templates" }) else { return nil }
            words = saved
        }
        return safeQuery().map(Self.search)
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
        // Reserve the Canva namespace even when a malformed browser command
        // happens to match the filename of an installed application.
        let tokens = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard ResultCommand.parse(text) == nil, !tokens.contains("canva"), !tokens.contains("youtube"),
              !tokens.starts(with:["google","news"]) else { return nil }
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
