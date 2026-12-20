import Foundation

/// Reserve mixed app and browser requests before ordinary launch routing.
/// A browser destination is always parsed by the existing navigation policy.
enum DrivePair: Equatable, Sendable {
    case request(String, BrowserCommand)
    case invalid

    static func parse(_ raw:String) -> Self? {
        let tokens = raw.lowercased().split { !$0.isLetter && !$0.isNumber }
        let request = tokens.drop(while: { ["proxa","proxy","proxes","peroxa","hey"].contains($0) })
        guard request.first == "open" || request.first == "launch" else { return nil }
        let rest = request.dropFirst()
        // Existing Chrome and new-tab chains have their own grammar.
        guard rest.first != "chrome", !rest.starts(with:["google","chrome"]),
              !rest.starts(with:["new","tab"]), !rest.starts(with:["a","new","tab"]) else { return nil }
        guard rest.contains("then") || ((rest.first.flatMap { Command.apps[String($0)] } != nil || rest.starts(with:["text","edit"])) && rest.contains("and")) else { return nil }

        guard raw.utf8.count <= 192, raw.utf8.allSatisfy({ (32...126).contains($0) }),
              Drive.validWake(raw), var body = Drive.addressed(raw),
              !VoiceSession.interrupts(raw,driveInput:true) else { return .invalid }
        if let last = body.last, ".!?".contains(last) { body.removeLast() }
        let words = body.split(separator:" ")
        guard words.first?.lowercased() == "open",
              let index = words.firstIndex(where: { $0.lowercased() == "then" }), index >= 2 else { return .invalid }
        var first = words[1..<index].joined(separator:" ").lowercased()
        if first.last == "," { first.removeLast() }
        guard let name = Command.apps[first == "text edit" ? "textedit" : first] else { return .invalid }
        let destination = words.dropFirst(index+1).joined(separator:" ")
        // “Open Notes then search for” could mean searching private notes.
        // Only an explicit web provider can turn the second step into a query.
        let key = destination.lowercased()
        let web = ["search google for ","search the web for "].first(where:key.hasPrefix)
        let browserText = web.map { "search for " + destination.dropFirst($0.count) } ?? destination
        guard destination.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " }),
              web != nil || ["search youtube for ","search you tube for ","open canva "].contains(where:key.hasPrefix)
                || ["new tab","open new tab","open a new tab","open canva","browse news","browse the news","open google news"].contains(key),
              case .browser(let browser) = ActionPolicy.navigation(browserText) else { return .invalid }
        if case .searchCanva(_,true) = browser { return .invalid }
        if let query = browser.query {
            let forbidden:Set<Substring> = ["and","then","or","also","after","next","open","launch","send","share","delete",
                "publish","buy","click","download","upload","type","switch","search","proxa","confirm","cancel","stop",
                "verification","code","pass","passphrase","login","security","authentication","password","passwords","passcode","secret","token","otp","pin","cvv","credit","card","account","bank",
                "http","https","www","dot","localhost","url","find","file","files","document","documents",
                "textedit","editor","notes","mail","messages","save","post","purchase","paste","copy","run","execute",
                "close","move","select","press","tap","drag","write","email","call","reply","forward","print","export"]
            let words = query.lowercased().split(separator:" ")
            let digits:Set<Substring> = ["zero","one","two","three","four","five","six","seven","eight","nine","oh"]
            guard words.allSatisfy({ !forbidden.contains($0) }),
                  query.filter(\.isNumber).count + words.filter(digits.contains).count <= 4 else { return .invalid }
        }
        return .request(name,browser)
    }
}
