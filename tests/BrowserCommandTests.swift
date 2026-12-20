import Foundation

private func checkContextChromeSearch() {
    for phrase in ["search Chrome for secret in Chrome", "search Notes for dogs in Chrome"] {
        check(ContextSearch.namesChrome(phrase) && ContextSearch.chromeSearch(phrase,currentChrome:true) == nil,
              "reserve conflicting destinations without returning them to generic navigation")
    }
    for phrase in ["open new tab and search for secret with Chrome","open new tab and search for 123 456 789"] {
        check(ActionPolicy.navigation(phrase) == nil,"tab chains use the same sensitive query checks")
    }
    let explicit = [
        "search for dogs with Chrome", "search for dogs in Google Chrome",
        "search Chrome for dogs", "search with Chrome for dogs"
    ]
    for active in [false,true] {
        for phrase in explicit + ["Proxa, search for dogs with Chrome"] {
            check(ContextSearch.chromeSearch(phrase,currentChrome:active) == .search("dogs"),"explicit Chrome search sends only the query")
        }
        check(ContextSearch.chromeSearch("search for dogs",currentChrome:active) == (active ? .search("dogs") : nil),"only the current Chrome context permits an implicit web search")
        for phrase in [
            "search Notes for dogs", "search for dogs in Notes", "find dogs", "find dogs in Chrome",
            "search for password with Chrome", "search Chrome for login", "search for pin 1234",
            "search for 123 456 789 with Chrome", "search for 123 456 789",
            "\nsearch for dogs with Chrome", "Proxa,\tsearch for dogs with Chrome",
            "search for dogs then open Mail with Chrome", "search for dogs and delete with Chrome",
            "Proxa!! search for dogs with Chrome", "Proxa? search for dogs in Chrome"
        ] {
            check(ContextSearch.chromeSearch(phrase,currentChrome:active) == nil,"keep local, sensitive and invalid searches out of Chrome")
        }
    }
    for phrase in explicit + ["open a new tab and search for dogs with Chrome", "Chrome new tab search for dogs with Chrome"] {
        check(BrowserCommand.parse(phrase) == .search("dogs"),"strip browser wording from plain and chained searches")
    }
}

func checkBrowserCommands() {
    checkContextChromeSearch()
    for phrase in ["Find a song Ocean Eyes", "Find a video called Ocean Eyes", "Search YouTube for Ocean Eyes", "Chrome new tab search You Tube for Ocean Eyes in Chrome"] {
        check(Command.parse(phrase) == .browser(.youtube("Ocean Eyes")),"review YouTube search")
    }
    check(Command.parse("Find a song Ocean Eyes in TextEdit") == .find("a song Ocean Eyes"),"local find stays local")
    check(Command.parse("Draft find a song Ocean Eyes") == .draft("find a song Ocean Eyes"),"draft stays literal")
    let youtube = BrowserCommand.parse("Search YouTube for C++ & blue#2")!
    let results = URLComponents(url:youtube.destination,resolvingAgainstBaseURL:false)!
    check(results.scheme == "https" && results.host == "www.youtube.com" && results.path == "/results" && results.fragment == nil,"YouTube results only")
    check(results.queryItems == [URLQueryItem(name:"search_query",value:"C++ & blue#2")] && results.percentEncodedQuery?.contains("%2B%2B") == true,"one encoded YouTube query")
    check(youtube.detail.contains("C++ & blue#2") && youtube.detail.contains("YouTube"),"review shows exact recipient and query")
    for phrase in ["Browse news", "Browse the news in Chrome.", "Chrome, open Google News"] {
        check(Command.parse(phrase) == .browser(.news),"Australian headlines")
    }
    check(BrowserCommand.news.destination.absoluteString == "https://news.google.com/home?hl=en-AU&gl=AU&ceid=AU%3Aen" && BrowserCommand.news.query == nil,"fixed Australian edition")
    for phrase in ["find a song", "find a video called", "search YouTube for", "search YouTube for https://example.org", "find a song then send", "find a video open link", "browse news then send", "Open Google News and delete","search YouTube for a\nb","search YouTube for "+String(repeating:"x",count:121)] {
        check(Command.parse(phrase) == nil && InstalledAppRequest.name(phrase) == nil,"no malformed cross-provider fallback")
    }
    check(Command.parse("Open Mail") == nil && InstalledAppRequest.name("Open Mail") == "Mail","Mail requires installed app review")
    check(ChromeSuggestion.recognise("Open crime.") == .openChrome && Command.parse("Open crime.") == nil,"voice suggestion only")
    check(ChromeSuggestion.recognise("Chrome open, new tab search, Canver Open Ling.") == .searchCanva,"review known speech variant")
    for phrase in ["draft open crime","open crime then send","search canver","Chrome open new tab search Canva open link now"] {
        check(ChromeSuggestion.recognise(phrase) == nil,"never guess compound speech")
    }
    for phrase in ["Chrome open new tab search Canva open link", "Open Google Chrome, open a new tab, search for Canva, then open the link.", "Chrome. New tab. Search Canva. Open the first link.", "Search Canva and open Canva"] {
        check(BrowserCommand.parse(phrase) == .searchCanva(.home,follow:true),"review Canva search and official site")
    }
    for phrase in ["Chrome new tab", "Open a new tab in Chrome", "New tab", "open chrome and open new tab"] {
        check(BrowserCommand.parse(phrase) == .newTab,"blank tab")
    }
    for phrase in ["open Canva","Chrome open Canva","Go to Canva in Chrome"] {
        check(BrowserCommand.parse(phrase) == .canva(.home),"official Canva destination")
    }
    for (page,path) in [(CanvaPage.templates,"/templates/"),(.instagram,"/instagram-posts/templates/"),(.posters,"/posters/templates/"),(.presentations,"/presentations/templates/")] {
        let name = page.rawValue
        let direct = BrowserCommand.canva(page)
        check(direct.destination.absoluteString == "https://www.canva.com" + path,"official template address")
        check(Command.parse("Open " + name) == .browser(direct),"direct template request")
        check(Command.parse("Browse " + name + " in Chrome.") == .browser(direct),"browse templates")
        check(Command.parse("Search for " + name) == .browser(.searchCanva(page,follow:false)),"one-use template follow-up")
        let search = BrowserCommand.searchCanva(page,follow:true)
        check(Command.parse("Chrome open new tab search " + name + ", then open link.") == .browser(search),"template search and official link")
        check(search.destination.host == "www.google.com" && search.query == name,"match template query to destination")
    }
    for bad in ["open canva templates then publish","search Canva poster templates then send","search Canva unknown templates","search Canva templates and delete","open canva presentation templates now","search canva poster templates then open canva presentation templates"] {
        check(Command.parse(bad) == nil,"reject ambiguous template request")
        check(InstalledAppRequest.name(bad) == nil,"template requests cannot fall back to app launches")
    }
    for bad in ["open link","chrome open link","search Canva then open evil","open Canva then send","Chrome search","search a\nb","open a new tab and delete","search a\u{202e}b","search https://example.org","draft search Canva","search "+String(repeating:"x",count:121)] {
        check(BrowserCommand.parse(bad) == nil,"refuse unsupported browser instruction")
    }
    check(BrowserCommand.parse("Search C++")?.destination.absoluteString.hasSuffix("q=C%2B%2B") == true,"literal plus preserved")
    let search = BrowserCommand.parse("Search for design & abc=2 #🌊")!
    let url = URLComponents(url:search.destination,resolvingAgainstBaseURL:false)!
    check(url.scheme == "https" && url.host == "www.google.com" && url.fragment == nil,"search stays on Google")
    check(url.queryItems == [URLQueryItem(name:"q",value:"design & abc=2 #🌊")],"query stays a single parameter")
    check(BrowserCommand.canva(.home).destination.absoluteString == "https://www.canva.com/","official site only")
    check(InstalledAppRequest.name("Open Visual Studio Code.") == "Visual Studio Code","exact app")
    for bad in ["open Canva flyer templates","open Canva template and send","open the Canva link now","launch Canva templates","open Chrome open Canva templates and delete","launch ../test","open /Applications/Foo.app","open file:abc","open Notes then send","open a\nb","launch \u{202e}test","open $(test)"] {
        check(InstalledAppRequest.name(bad) == nil,"no paths or compound launch")
    }
}
