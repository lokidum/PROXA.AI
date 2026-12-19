import Foundation

func checkBrowserCommands() {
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
    for (page,path) in [(CanvaPage.templates,"/templates/"),(.posters,"/posters/templates/"),(.presentations,"/presentations/templates/")] {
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
