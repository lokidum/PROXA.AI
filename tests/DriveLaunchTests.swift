import Foundation

private func checkResultTitles() {
    let topic = ["coastal","walks"]
    for phrase in ["Open result about coastal walks", "open the result about Coastal Walks!"] {
        check(ResultCommand.parse(phrase) == .about(topic), "parse an addressed result topic after wake removal")
        check(ActionPolicy.navigation(phrase) == nil, "title selection cannot launch an app")
    }
    let eight = "best coastal walks near sydney in summer 2026"
    check(ResultCommand.parse("open result about " + eight) == .about(eight.components(separatedBy:" ")), "eight topic words allowed")
    for tail in ["", "coastal", eight + " guide", "https://example.org", "example.com walks", "www example dot com",
                 "coastal walks then send", "coastal walks or three", "coastal walks and open Chrome",
                 "coastal walks click here", "coastal walks Proxa stop", "coastal walks delete draft",
                 "coastal walks result three", "coastal walks use wording one",
                 "coastal walks; run", "coastal walks!!", "coastal\nwalks", "coastal \u{202E}walks", "coastal\u{200B} walks"] {
        let phrase = "open result about " + tail
        check(ResultCommand.parse(phrase) == .invalid, "reject malformed result topic")
        check(ActionPolicy.navigation(phrase) == nil, "malformed title commands cannot reach the generic launcher")
    }
    for phrase in ["click result about coastal walks", "open results about coastal walks", "open link about coastal walks"] {
        check(ResultCommand.parse(phrase) == .invalid, "only the singular open result form selects by title")
    }
    check(ResultCommand.titleMatches(topic,titles:["Coastal walks", "Best COASTAL: walks!", "Coastal-walks guide"]) == [0,1,2],
          "an exact match does not override ambiguity")
    check(ResultCommand.titleMatches(topic,titles:["Walks coastal", "Coastal ocean walks", "Coastal walks and coastal walks"]) == [2],
          "match adjacent whole words in order and count a repeated phrase once")
    check(ResultCommand.titleMatches(topic,titles:["Intercoastal walks", "Coastal walk", "Coastal walkshed"]).isEmpty,
          "no partial or fuzzy title matches")
    check(ResultCommand.titleMatches(["café","walks"],titles:["Cafe walks", "Café, walks"]) == [1],"keep diacritics")
    for unsafe in ["Coastal\nwalks", "Coastal\u{202E} walks", "Coastal walks\u{200B}"] {
        check(ResultCommand.titleMatches(topic,titles:[unsafe,"Coastal walks"]).isEmpty, "invalid titles cannot hide ambiguity")
    }
    check(ResultCommand.titleMatches(topic,titles:Array(repeating:"Coastal walks",count:4)).isEmpty, "only a bounded snapshot may be matched")
    check(ResultCommand.titleMatches(["coastal"],titles:["Coastal walks"]).isEmpty, "single word cannot select a title")
}

private func checkTemplateChoices() {
    check(ResultCommand.parse("Show Canva templates.") == .showTemplates, "show the Canva picker")
    check(ResultCommand.parse("Show templates") == .showTemplates, "gallery shortcut")
    check(ResultCommand.parse("Hide templates") == .dismissTemplates, "clear gallery shortcut")
    check(ResultCommand.parse("Dismissed templates") == .dismissTemplates, "clear gallery from observed past tense")
    check(ResultCommand.parse("Dismiss templates!") == .dismissTemplates, "dismiss the Canva picker")
    check(ResultCommand.parse("Open template about Ocean Blue!") == .templateAbout(["ocean","blue"]), "select by template title")
    for (index, cardinal, ordinal) in [(1,"one","first"), (2,"two","second"), (3,"three","third")] {
        for phrase in ["open template \(cardinal)", "open template \(index)", "click the \(ordinal) template"] {
            check(InstalledAppRequest.name(phrase) == nil, "picker choices cannot name an installed app")
            check(ResultCommand.parse(phrase) == .template(index), "bounded template choice")
            check(ActionPolicy.navigation(phrase) == nil, "a template choice cannot launch an app")
        }
    }
    for phrase in ["open template", "open template4", "launch template two", "open template 03", "open template -1",
                   "open the fourth template", "open template two then send", "open template about ocean",
                   "open template about ocean blue and delete", "open template about ocean blue then open Chrome",
                   "open template about https://example.org", "open template about ocean\nblue", "open templates two",
                   "show Canva templates then click", "dismiss templates then open Chrome"] {
        check(InstalledAppRequest.name(phrase) == nil, "invalid template choices cannot name an installed app")
        check(ResultCommand.parse(phrase) == .invalid, "reject malformed template choice")
        check(ActionPolicy.navigation(phrase) == nil, "malformed template choices cannot launch apps")
    }
    for phrase in ["open Canva templates", "open Canva templates in Chrome", "open Canva poster templates",
                   "open Canva presentation templates", "search for Canva poster templates", "search for Canva templates"] {
        check(ResultCommand.parse(phrase) == nil, "leave Canva browser routes intact")
        check(ActionPolicy.navigation(phrase) != nil, "Canva browser route remains available")
    }
}

private func checkCanvaExports() {
    for phrase in ["Proxa download Canva's PNG", "Proxa download Canva’s PNG", "Proxa download Canva as PNG", "PROXA,  DOWNLOAD Canva AS P N G!", "Proxy download Canva as png."] {
        check(CanvaExport.parse(phrase) == .png, "explicit PNG download")
    }
    for phrase in ["Proxa download Canva's PDF standard", "Proxa download Canva’s PDF standard", "Proxa download Canva as PDF Standard", "Proxa, download Canva as P D F standard."] {
        check(CanvaExport.parse(phrase) == .pdf, "explicit standard PDF download")
    }
    for phrase in ["download Canva's PNG", "Proxa download Canva’s PDF print", "Proxa download Canva's PNG then share", "download Canva as PNG", "Hey Proxa download Canva as PNG", "Proxa,, download Canva as PNG",
                   "Proxa export Canva as PNG", "Proxa download the Canva as PNG", "Proxa download Canva",
                   "Proxa download Canva as PDF", "Proxa download Canva as PDF print", "Proxa download Canva as JPG",
                   "Proxa download Canva as PNG then open Chrome", "Proxa download Canva as PNG!!",
                   "Proxa download Canva as PNG or PDF standard", "Proxa download Canva as PNG\u{200b}",
                   "Proxa download Canva as\nPNG", "Proxa download Canva as P\tN G",
                   "Proxa download Canva as PNG" + String(repeating: " ", count: 96)] {
        check(CanvaExport.parse(phrase) == .invalid, "reject incomplete or unsafe Canva downloads")
    }
    for phrase in ["open Canva", "Proxa open Canva templates", "Proxa search for download Canva as PNG",
                   "Proxa add a heading saying download Canva as PNG", "Proxa download a song", "Proxa undo Canva"] {
        check(CanvaExport.parse(phrase) == nil, "leave unrelated navigation and dictation alone")
    }
    check(VoiceSession.interrupts("Proxa download Canva as PNG Proxa stop", driveInput:true), "Stop interrupts export")
}

private func checkCanvaRevisions() {
    let prefix = "Proxa, change Canva text from "
    let limit = String(repeating:"🌊",count:120)
    for (before,after) in [("Coastal Walks","Ocean Views"),("Café  10:30","日本語  🌊!"),
                           ("Today","open Chrome then share"),("Bus stop","Tomorrow"),(limit,limit)] {
        check(CanvaRevision.parse(prefix + before + "  TO  " + after) == .change(before,after),
              "preserve both literal fields and interior spacing")
    }
    for phrase in ["Proxa undo Canva", "Proxa undo Canva edit", "PROXA,  UNDO Canva EDIT!", "Proxy undo Canva edit."] {
        check(CanvaRevision.parse(phrase) == .undo, "addressed Canva undo")
    }
    for phrase in ["change Canva text from A to B", "undo Canva edit", "Proxa undo Canva now", "Proxa undo Canva edit then send",
                   "Hey Proxa change Canva text from A to B", "Proxa,, undo Canva edit", "Proxa change Canva A to B",
                   "Proxa change the Canva text from A to B", "Proxa change Canva text to Blue", "Proxa undo Canva edit!!"] {
        check(CanvaRevision.parse(phrase) == .invalid, "reserve malformed Canva requests")
    }
    for args in ["", "Blue", "to Yellow", "Blue to", "A to B to C", "A to to C",
                 "A\nB to C", "B to C\tD", "A\u{202E}B to C", "A to \u{200B}B", limit+"x to B", "A to "+limit+"x"] {
        check(CanvaRevision.parse(prefix + args) == .invalid, "ambiguous, unsafe or oversized Canva change")
    }
    for phrase in ["Proxa change Tuesday to Friday", "Proxa change Canva to Figma", "Proxa change my Canva to Figma", "undo draft", "Proxa undo draft", "Proxa open Canva",
                   "Proxa add a heading saying change Canva text", "Proxa make a note undo Canva edit"] {
        check(CanvaRevision.parse(phrase) == nil, "leave unrelated commands alone")
    }
    check(VoiceSession.interrupts(prefix + "Blue to Green Proxa stop",driveInput:true), "interrupt a spoken revision")
}

private func checkCanvaDictation() {
    check(CanvaDictation.parse("Proxa add a heading say in Coastal Walks") == .insert(.heading,"Coastal Walks"),
          "Australian split separator")
    check(CanvaDictation.parse("Proxa add a heading saying Say in your own words") == .insert(.heading,"Say in your own words"),
          "do not correct literal words")
    for phrase in ["Proxa add a heading say in", "Proxa add a heading say it Hello", "Add a heading say in Hello"] {
        check(CanvaDictation.parse(phrase) == .invalid, "require complete addressed separator")
    }
    for (phrase, control) in [("add a heading", CanvaControl.heading), ("add a text box", .textBox)] {
        let prefix = "Proxa, " + phrase + " saying "
        for text in ["Open on Sunday.", "Café  10:30!", "こんにちは", "open Chrome then share", "bus stop",
                     "Coastal walks 🌊", String(repeating:"🌊",count:120)] {
            check(CanvaDictation.parse(prefix + text) == .insert(control,text), "preserve literal Canva wording")
        }
        check(CanvaDictation.parse("PROXA  " + phrase.uppercased() + "  SAYING  Blue  Sky") == .insert(control,"Blue  Sky"),
              "variable command spacing does not alter payload spacing")
        check(CanvaDictation.parse("Proxa " + phrase + ".") == nil, "keep existing placeholder action")
        for text in ["", "  ", "Hello\nthere", "\t", "A\u{2028}B", "A\u{200B}B", "A\u{202E}B",
                     String(repeating:"🌊",count:120) + "X"] {
            check(CanvaDictation.parse(prefix + text) == .invalid, "invalid Canva wording must not create a placeholder")
        }
        for wake in ["", "Hey ", "!Proxa ", "Proxa,, ", "Proxa\n", "Proxa\t"] {
            check(CanvaDictation.parse(wake + phrase + " saying Hello") == .invalid, "reject invalid Canva wake")
        }
        for tail in [" saying", " saying:", " then open Chrome", " say Hello"] {
            check(CanvaDictation.parse("Proxa " + phrase + tail) == .invalid, "reject malformed Canva requests")
        }
        check(VoiceSession.interrupts(prefix + "hello Proxa stop",driveInput:true), "Stop takes priority over Canva wording")
    }
    for text in ["Proxa open Chrome", "Proxa show Canva text", "Proxa customise this template", "Draft add a heading saying hi",
                 "Proxa search for add a text box saying hi", "Proxa add to draft a heading"] {
        check(CanvaDictation.parse(text) == nil, "leave unrelated requests to their original handler")
    }
}

private func checkCanvaControls() {
    let commands: [(String, CanvaControl)] = [
        ("customise this template", .customise), ("customize this template", .customise),
        ("show Canva text", .text), ("add a heading", .heading), ("add a text box", .textBox)
    ]
    for (phrase, expected) in commands {
        check(CanvaControl.parse("Proxa " + phrase) == expected, "addressed Canva command")
        check(CanvaControl.parse("PROXA,  " + phrase.uppercased() + ".") == expected, "spoken Canva punctuation")
        for prefix in ["", "Hey ", "!Proxa ", "Proxa,, ", "Proxa\n", "Proxa\t", "Proxa stop "] {
            check(CanvaControl.parse(prefix + phrase) == nil, "Canva requires a clean wake word")
        }
        for tail in [" then send", " and publish", " stop", "??", "\u{200B}", "\r", " open Chrome"] {
            check(CanvaControl.parse("Proxa " + phrase + tail) == nil, "Canva requires one complete action")
        }
    }
    for phrase in ["customise", "customise template two", "show text", "add a head\ning",
                   "add a heading to this design", "add a text", "open Canva templates", "show templates"] {
        check(CanvaControl.parse("Proxa " + phrase) == nil, "unrelated words cannot become Canva edits")
    }
}

private func checkDrivePairs() {
    let frame = CGRect(x:-800,y:10,width:600,height:500)
    let firstWindow = ScreenBinding.Window(id:7,bounds:frame)
    var delayed = SearchWindowGate(now:0,limit:12)
    check(delayed.observe(nil,permitted:true,now:0.25) == .wait,"activation before first window")
    check(delayed.observe(firstWindow,permitted:true,now:1) == .wait,"pin first search window")
    check(delayed.observe(firstWindow,permitted:true,now:1.1) == .ready(firstWindow),"stable search window")
    check(delayed.observe(firstWindow,permitted:true,now:1.2) == .reject,"no second search")
    for replacement in [nil,ScreenBinding.Window(id:8,bounds:frame),
                        ScreenBinding.Window(id:7,bounds:frame.offsetBy(dx:1,dy:0))] {
        var gate = SearchWindowGate(now:0,limit:12)
        _ = gate.observe(firstWindow,permitted:true,now:0)
        check(gate.observe(replacement,permitted:true,now:0.1) == .reject,"window disappeared, moved or changed")
        check(gate.observe(firstWindow,permitted:true,now:0.2) == .reject,"old window cannot revive a cancelled search")
    }
    for (limit,permitted,now) in [(12.0,true,2.0),(1.0,true,1.0),(12.0,false,0.5)] {
        var gate = SearchWindowGate(now:0,limit:limit)
        _ = gate.observe(firstWindow,permitted:true,now:0)
        check(gate.observe(firstWindow,permitted:permitted,now:now) == .reject,"Stop or timeout wins")
    }
    for (phrase,name,browser):(String,String,BrowserCommand) in [
        ("Proxa open Notes then search Google for coastal walks","Notes",.search("coastal walks")),
        ("Proxa, open Preview, then open Canva poster templates.","Preview",.canva(.posters)),
        ("Proxa open Text Edit then open a new tab","TextEdit",.newTab),
        ("Proxa open Calculator then browse news","Calculator",.news),
        ("Proxy open Music then search YouTube for jazz","Music",.youtube("jazz")),
        ("Proxa open Calendar then search the web for Canva","Calendar",.searchCanva(.home,follow:false))
    ] {
        check(ContextSearch.parse(phrase) == nil,"explicit provider outranks local context")
        check(DrivePair.parse(phrase) == .request(name,browser),"two explicit Drive steps")
    }
    for phrase in ["Proxa open Notes then search for medical history","Proxa open Text Edit and browse news","open Notes then search for walks", "Hey Proxa open Notes then new tab",
                   "Proxa,, open Notes then browse news", "Proxa open Notes then", "Proxa open Notes and browse news",
                   "Proxa launch Notes then search for walks", "Proxa open Unknown then new tab",
                   "Proxa open Terminal then browse news","Proxa open Notes then new tab then search for dogs",
                   "Proxa open Notes then open Canva then open the link","Proxa open Notes then open the link",
                   "Proxa open Notes then search for Canva and open the link","Proxa open Notes then open Chrome search for coastal walks",
                   "Proxa open Notes then search Google for coastal walks and send email", "Proxa open Preview then open Calendar",
                   "Proxa open Preview then search for cats\n", "Proxa open Notes\tthen browse news",
                   "Proxa open Notes then search Google for coastal walks Proxa stop", "Proxa open Notes then search for cats!!"] {
        check(DrivePair.parse(phrase) == .invalid,"reserve unsafe or incomplete Drive pairs")
    }
    for query in ["my verification code one two three four five six","one two three 45","security passphrase","https://example.com", "example.org", "example dot org", "localhost", "www site",
                  "password", "secret token", "my PIN", "cvv 123", "credit card", "123 45 678 90", "1000000",
                  "my files", "a name in TextEdit", "a name in the text editor", "cats then click", "cats and dogs",
                  "cats open Mail", "dogs delete file", "cats or send", "cats paste", "cats search again"] {
        check(DrivePair.parse("Proxa open Notes then search Google for " + query) == .invalid,"avoid unintended web searches")
    }
    for phrase in ["Proxa open Notes", "Proxa open Canva poster templates", "Proxa search for cats",
                   "Proxa open Chrome then search for Canva then open the link", "Open a new tab then search for music",
                   "Proxa switch to Preview then Finder", "Proxa add to draft open Notes then browse news"] {
        check(DrivePair.parse(phrase) == nil,"preserve unrelated Drive actions")
    }
}

private func checkContextSearch() {
    for (phrase,target,query) in [
        ("Proxa open Notes and search for coastal walks","Notes","coastal walks"),
        ("Proxa open notes search for coastal walks","Notes","coastal walks"),
        ("Proxa open Notes then find my shopping list","Notes","my shopping list"),
        ("Proxa search Notes for rent","Notes","rent"),
        ("find rent in Notes","Notes","rent"),
        ("find a song called private recording in Notes","Notes","a song called private recording"),
        ("find a video in Photos","Photos","a video"),
        ("Proxa, open Note, then search for Tea and Coffee.","Notes","Tea and Coffee"),
        ("Proxa open Apple Notes and then find Milk and Bread","Notes","Milk and Bread"),
        ("Search in my notes for my birthday","Notes","my birthday"),
        ("Search for July in Calendar","Calendar","July"),
        ("find Pier 7 in Finder","Finder","Pier 7"),
        ("find a café in Photos","Photos","a café"),
        ("search Reminders for shopping","Reminders","shopping"),
        ("open Contacts then find Alex","Contacts","Alex"),
        ("find it in Preview","Preview","it")
    ] {
        check(ContextSearch.parse(phrase) == .named(target,query),"local search stays with the named app")
    }
    for (phrase,query) in [("Proxa find rent","rent"),("search for Canva","Canva"),
                           ("search for bread and milk","bread and milk"),("search for café","café")] {
        check(ContextSearch.parse(phrase) == .current(query),"front app search preserves query")
    }
    for phrase in ["Proxa search Unknown for secrets","search Safari for rent","find my bills in Maps",
                   "Proxa open Bank then search for transactions","open Notes then find","find rent in Music",
                   "search TextEdit for rent","search Calendar for rent in Notes","find rent in","find in Notes",
                   "search for","find pin in Notes","find password in Notes","search for 123456789","find rent then send",
                   "search Notes for rent and delete it","Proxa,, search for rent","Proxa search Notes for x\ny",
                   "search Notes for x\u{200b}y","find https://example.com in Notes","search Notes for rent then Proxa stop",
                   "open Notes then then search for rent","open Notes and find rent in Finder"] {
        check(ContextSearch.parse(phrase) == .invalid,"unsafe search must not become a web query")
    }
    for phrase in ["Proxa search Google for weather","search the web for coastal walks","search YouTube for jazz",
                   "open Notes then search Google for walks","Proxa open Preview then open Canva poster templates",
                   "Proxa open Chrome then search for Canva","find rent in TextEdit","find notes in the text editor",
                   "find the manual for Preview","find a video called guitar","find a song called yesterday",
                   "open Canva","show templates","Proxa add to draft find rent in Notes"] {
        check(ContextSearch.parse(phrase) == nil,"dedicated command remains available")
    }
    for phrase in ["Notes", "in Notes", "try Note", "Proxa, try Apple Notes.", "search in Notes", "search Notes"] {
        check(ContextSearch.followUp(phrase) == "Notes","use a compatible local app")
    }
    for phrase in ["Proxa try Finder", "Proxa, try that in Finder.", "Proxa search in Finder instead",
                   "Proxa look in the Finder app", "Proxa, try Finder instead!"] {
        check(ContextSearch.transferDestination(phrase) == "Finder","explicitly reuse a local search")
    }
    check(ContextSearch.transferDestination("Proxa look in my notes instead") == "Notes","local app alias")
    for phrase in ["Finder", "Proxa Finder", "Proxa in Finder", "Proxa search Finder", "try Finder",
                   "search in Finder", "Proxa try Finder or Notes", "Proxa try Finder then stop",
                   "Proxa search in Chrome", "Proxa look in there", "Proxa! try Finder", "Proxa try Finder\n",
                   "Proxa try Find\u{200B}er", "Proxa try Finder instead instead", "Proxa search in Notes for rent"] {
        check(ContextSearch.transferDestination(phrase) == nil,"ambiguous or unsafe speech cannot reuse a query")
    }
    check(ContextSearch.followUp("Preview") == "Preview","bare Preview follow-up")
    for phrase in ["open Notes","Notes then send","Proxa stop","Safari","Music","Maps","TextEdit","in Notes\n"] {
        check(ContextSearch.followUp(phrase) == nil,"reject unexpected follow-up")
    }
}

func checkDriveLaunch() {
    for phrase in ["search Google for weather","search the web for weather","search web for weather"] {
        check(BrowserCommand.parse(phrase) == .search("weather"),"explicit web search strips provider")
    }
    check(ContextSearch.parse("Proxa open template about find joy") == nil,"template selection stays separate")
    checkContextSearch()
    checkDrivePairs()
    checkPairOrdering()
    checkCanvaExports()
    checkCanvaRevisions()
    checkCanvaDictation()
    checkCanvaControls()
    checkResultTitles()
    checkTemplateChoices()
    for phrase in ["open result two", "open result four", "open result 01", "open the second link"] {
        check(ActionPolicy.navigation(phrase) == nil, "never launch a result phrase as an app")
    }
    for phrase in ["Show results.", "Show search results", "list results"] {
        check(ResultCommand.parse(phrase) == .show, "request a visible result list")
    }
    for phrase in ["open link", "Open the link!"] {
        check(ResultCommand.parse(phrase) == .single, "unqualified link is not a numbered choice")
    }
    for phrase in ["hide results", "Dismiss results."] {
        check(ResultCommand.parse(phrase) == .dismiss, "dismiss results")
    }
    for (index, cardinal, ordinal, digit) in [(1,"one","first","1st"), (2,"two","second","2nd"), (3,"three","third","3rd")] {
        for phrase in ["Open result \(cardinal)", "open result \(index).", "open the \(ordinal) link",
                       "Click the \(ordinal) result", "open \(ordinal) result", "open the \(digit) link", "click link \(index)"] {
            check(ResultCommand.parse(phrase) == .open(index), "bounded one-based result number")
        }
    }
    for phrase in ["open result", "open results", "open result zero", "open result 4", "open result -1",
                   "open result 01", "open result two then send", "open the fourth link", "open result1", "open link2", "open the first",
                   "open the first result again", "open result 1.2", "show results then click", "open result two or three",
                   "open result to", "open result\n1", "open result \u{202E}1", "open link now", "click the link"] {
        check(ResultCommand.parse(phrase) == .invalid, "malformed result commands cannot become app launches")
    }
    for phrase in ["open Chrome", "open the Canva link", "open Canva", "search for links", "draft open result one",
                   "Proxa show results", "click here", "show grid", "Open Chrome and search Canva then open link"] {
        check(ResultCommand.parse(phrase) == nil, "leave unrelated routes alone")
    }
    let search = UUID()
    let wrongID = UUID()
    func app(_ pid: pid_t = 101, path: String = "/Applications/Google Chrome.app",
             bundle: String = "com.google.Chrome", born: TimeInterval = 1) -> AppIdentity {
        AppIdentity(pid:pid, path:path, bundle:bundle, launched:Date(timeIntervalSince1970:born))
    }
    let chrome = app()
    let impostors = [app(path:"/tmp/Google Chrome.app"), app(bundle:"example.chrome")]
    let others = impostors + [app(202), app(born:2)]
    func pending(_ command: BrowserCommand?) -> DriveLaunch {
        DriveLaunch(id:search, browser:command, deadline:12)
    }
    for page in CanvaPage.allCases {
        for combined in [false, true] {
            var launch = pending(.searchCanva(page,follow:combined))
            check(launch.requested == combined, "initial intent belongs to search")
            check(launch.requestFollow(now:1), "accept early link")
            check(launch.requestFollow(now:2) && launch.deadline == 12, "duplicate does not extend deadline")
            check(launch.acceptsActivation(chrome), "expected activation")
            check(launch.beginValidation(id:search,chrome:chrome,now:3), "validation takes ownership")
            check(launch.requestFollow(now:4), "duplicate while validating coalesces")
            check(launch.consume(id:search,active:chrome,now:5) == page, "preserve exact official collection")
            check(launch.consume(id:search,active:chrome,now:6) == nil, "one-use follow request")
        }
    }
    for command: BrowserCommand? in [nil,.newTab,.news,.search("canva unofficial"),.youtube("Canva"),.canva(.home)] {
        var launch = pending(command)
        check(!launch.requestFollow(now:1), "unrelated launch never receives a link")
        check(launch.consume(id:search,active:chrome,now:2) == nil, "no cross-provider dispatch")
    }
    var early = pending(.searchCanva(.home,follow:false))
    check(!early.requestFollow(now:12), "deadline is exclusive")
    for other in impostors {
        var launch = pending(.searchCanva(.home,follow:true))
        check(!launch.acceptsActivation(other), "reject wrong Chrome location or bundle")
    }
    for other in others {
        var launch = pending(.searchCanva(.posters,follow:true))
        check(launch.acceptsActivation(chrome) && !launch.acceptsActivation(other), "activation pins Chrome process")
        var validation = pending(.searchCanva(.templates,follow:true))
        check(validation.beginValidation(id:search,chrome:chrome,now:1), "start validation")
        check(validation.consume(id:search,active:other,now:2) == nil, "reject different process at dispatch")
    }
    var late = pending(.searchCanva(.home,follow:true))
    check(!late.beginValidation(id:wrongID,chrome:chrome,now:1), "stale launch cannot approve replacement")
    check(!late.beginValidation(id:search,chrome:chrome,now:12), "late callback ignored")
    var expiry = pending(.searchCanva(.home,follow:true))
    check(expiry.beginValidation(id:search,chrome:chrome,now:11), "before deadline")
    check(expiry.consume(id:search,active:chrome,now:12) == nil, "never extend lifetime during signature validation")
    var duplicate = pending(.searchCanva(.home,follow:true))
    check(duplicate.beginValidation(id:search,chrome:chrome,now:1), "first callback")
    check(!duplicate.beginValidation(id:search,chrome:chrome,now:2), "duplicate callback cannot restart validation")
    check(duplicate.consume(id:wrongID,active:chrome,now:3) == nil, "ignore stale validation")
}

private func checkPairOrdering() {
    let origin = AppIdentity(pid:201,path:AppIdentity.systemPath("Finder"),bundle:"com.apple.finder",launched:.distantPast)
    let notes = AppIdentity(pid:202,path:AppIdentity.systemPath("Notes"),bundle:"com.apple.Notes",launched:.distantPast)
    let replaced = AppIdentity(pid:202,path:notes.path,bundle:notes.bundle,launched:.distantFuture)
    let fake = AppIdentity(pid:203,path:"/tmp/Notes.app",bundle:notes.bundle,launched:.distantPast)
    func start() -> DrivePairRun {
        DrivePairRun(origin:origin,name:"Notes",destination:.browser(.search("coastal walks")),deadline:10)
    }
    for early in [true,false] {
        var run = start()
        let id = run.id
        check(run.consume(id:id,active:notes,now:0) == nil,"no continuation before a callback")
        check(!run.open(id:UUID(),active:origin,now:1),"ignore stale preflight")
        check(run.open(id:id,active:origin,now:2),"open once")
        check(!run.open(id:id,active:origin,now:2),"no repeat opening")
        if early { check(run.activation(notes),"allow early matching activation") }
        check(run.validate(id:id,callback:notes,active:notes,now:3),"callback attests front app")
        check(!run.validate(id:id,callback:notes,active:notes,now:3),"duplicate callback")
        check(run.activation(notes),"matching activation after callback")
        check(run.consume(id:UUID(),active:notes,now:4) == nil,"stale worker isolated")
        check(run.consume(id:id,active:notes,now:5) == .browser(.search("coastal walks")),"one browser request")
        check(run.consume(id:id,active:notes,now:6) == nil,"one-use continuation")
    }
    for wrong in [nil,origin,replaced,fake] {
        var run = start()
        let id = run.id
        check(run.open(id:id,active:origin,now:1) && run.activation(notes),"expected first app")
        check(!run.activation(wrong) && !run.activation(notes),"activation change is permanent")
        check(!run.validate(id:id,callback:notes,active:notes,now:3),"no late callback after changing apps")
        var other = start()
        let token = other.id
        check(other.open(id:token,active:origin,now:1),"second preflight")
        check(other.validate(id:token,callback:notes,active:notes,now:2),"second validation")
        check(other.consume(id:token,active:wrong,now:3) == nil && other.consume(id:token,active:notes,now:4) == nil,"recheck at dispatch")
    }
    var late = start()
    let id = late.id
    check(late.open(id:id,active:origin,now:1) && late.validate(id:id,callback:notes,active:notes,now:2),"timed pair")
    check(late.consume(id:id,active:notes,now:10) == nil,"strict expiry")
    var spoof = start()
    let token = spoof.id
    check(spoof.open(id:token,active:origin,now:1) && !spoof.validate(id:token,callback:fake,active:fake,now:2),"reject unsigned location")
}
