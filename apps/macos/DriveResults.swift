import AppKit
import Carbon

struct ResultSource: Equatable {
    let chrome:AppIdentity
    let screen:ScreenBinding
    let binding:BrowserManual.ResultBinding

    func matches(_ other:ResultSource?) -> Bool {
        guard let other else { return false }
        return chrome == other.chrome && binding == other.binding &&
            screen.matches(window:other.screen.window,displays:other.screen.displays)
    }
}

/// URLs come only from the signed browser's visible search headings or gallery links. A list
/// exists for one selection and never enters the activity log or transcript.
struct DriveResults {
    let id = UUID()
    let chrome: AppIdentity
    let window: CGWindowID
    let page: BrowserManual.ResultPage
    let deadline: TimeInterval
    var source:ResultSource? = nil

    func matches(_ fresh:BrowserManual.ResultPage?, active:AppIdentity?, front:CGWindowID?, now:TimeInterval) -> Bool {
        active == chrome && front == window && now < deadline && fresh == page
    }
}

@MainActor final class ResultSession {
    var read: Task<Void,Never>?
    var expiry: Task<Void,Never>?
    var token: UUID?
    var spokenList: UUID?
    var selection: (DriveResults,Int)?
    var opening: Bool { selection != nil }

    func cancel() {
        token = nil
        spokenList = nil
        selection = nil
        read?.cancel()
        read = nil
        expiry?.cancel()
        expiry = nil
    }
}

@MainActor extension App {
    func clearResults() {
        resultSession.cancel()
        if island.results != nil {
            island.results = nil
            if island.page == .compact { position() }
        }
    }

    // Audio onset can precede the first transcript by several hundred ms.
    // A pending browser open loses authority before the next words arrive.
    func resultSpeechBegan() {
        if resultSession.opening { clearResults() }
        resultSession.spokenList = island.results?.id
    }

    private var resultsEnabled:Bool {
        model.continuous && model.mode == .selfDrive && !model.practice && !model.guided &&
        !model.recovered && !model.checking && !model.meetingLive && model.input.isEmpty &&
        !island.exclusive && !island.paused && island.request == nil && island.numbersID == nil &&
        island.page == .compact && [.listening,.thinking,.held,.idle,.completed].contains(island.phase)
    }

    /// Explicit result commands take precedence over the generic app launcher.
    /// Bare link phrases retain their Canva meaning outside a displayed list.
    func handleResults(_ command:String, raw:String, addressed:Bool, source:ResultSource?) -> Bool {
        guard model.mode == .selfDrive, let intent = ResultCommand.parse(command) else { return false }
        let list = island.results
        if raw.rangeOfCharacter(from:.controlCharacters.union(.newlines)) != nil {
            clearResults()
            waitForDrive()
            return true
        }
        if list == nil && (intent == .single || ActionPolicy.navigation(command) == .followCanva) { return false }
        let spoken = resultSession.spokenList
        clearResults()
        canvaFollowUp = nil
        pendingDriveLaunch = nil
        pointLesson.cancel()
        model.editorPrompt = ""
        guard resultsEnabled else { waitForDrive(); return true }
        func reply(_ message:String) {
            bubble.showRetryCue(message)
            waitForDrive()
        }
        let templates: Bool
        switch intent {
        case .showTemplates, .template, .templateAbout, .dismissTemplates: templates = true
        default: templates = false
        }
        let prompt = templates ? "Say “show templates”" : "Say “show results”"
        switch intent {
        case .dismiss, .dismissTemplates: waitForDrive()
        case .invalid:
            if let list, list.page.isCanva, spoken == list.id, list.chrome == appWorkspace.active,
               speechWindowID == list.window, ProcessInfo.processInfo.systemUptime < list.deadline {
                island.results = list
                expireResults(list)
                reply("Choose a template by number")
            } else {
                reply(command.lowercased().contains("template") ? "Say “show templates”" : prompt)
            }
        case .show, .showTemplates:
            guard let active = appWorkspace.active, active.pid == voiceTarget, let window = speechWindowID,
                  active.path == "/Applications/Google Chrome.app", active.bundle == "com.google.Chrome" else {
                reply(templates ? "Focus a Canva gallery in Chrome" : "Focus Chrome search results")
                return true
            }
            guard AXIsProcessTrusted() else { reply("Check Accessibility access"); return true }
            reply(templates ? "Looking for templates" : "Looking for results")
            readResults(chrome:active,window:window,choice:nil,source:source,templates:templates)
        case .single, .open, .about, .template, .templateAbout:
            guard let list, list.page.isCanva == templates, list.chrome.pid == voiceTarget, speechWindowID == list.window,
                  list.chrome == appWorkspace.active, ProcessInfo.processInfo.systemUptime < list.deadline else {
                reply(prompt)
                return true
            }
            func retry(_ message:String) -> Bool {
                island.results = list
                expireResults(list)
                reply(message)
                return true
            }
            guard spoken == list.id else { return retry("Repeat your choice") }
            guard addressed || !NSWorkspace.shared.isVoiceOverEnabled else { return retry("Start with “Proxa”") }
            let index:Int
            switch intent {
            case .about(let phrase), .templateAbout(let phrase):
                guard addressed, Drive.validWake(raw) else { return retry("Start with “Proxa”") }
                let matches = ResultCommand.titleMatches(phrase,titles:list.page.rows.map(\.title))
                guard matches.count == 1, let only = matches.first else {
                    return retry(matches.isEmpty ? "No title matched. Try a number" : "Several match. Choose a number")
                }
                index = only
            case .open(let number), .template(let number): index = number - 1
            case .single where list.page.rows.count == 1: index = 0
            default: return retry("Choose a listed number")
            }
            guard list.page.rows.indices.contains(index) else { return retry("Choose a listed number") }
            waitForDrive()
            readResults(chrome:list.chrome,window:list.window,choice:(list,index),source:source)
        }
        return true
    }

    private func expireResults(_ list:DriveResults) {
        resultSession.expiry = Task { [weak self] in
            let remaining = max(0,list.deadline-ProcessInfo.processInfo.systemUptime)
            do { try await Task.sleep(for:.seconds(remaining)) } catch { return }
            guard self?.island.results?.id == list.id else { return }
            self?.clearResults()
        }
    }

    private func readResults(chrome:AppIdentity, window:CGWindowID, choice:(DriveResults,Int)?, source:ResultSource?, templates:Bool = false) {
        let gallery = choice?.0.page.isCanva ?? templates
        let token = UUID()
        resultSession.token = token
        resultSession.selection = choice
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        #if DEBUG
        if let driveSequence {
            guard let (list,_) = choice, driveSequence.results else { preconditionFailure("Unexpected Chrome read") }
            sendResult(token:token,fresh:list.page,deadline:deadline,window:{ list.window },simulated:true,send:driveSequence.simulateResult)
            return
        }
        #endif
        resultSession.expiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(5)) } catch { return }
            guard let self, resultSession.token == token else { return }
            clearResults()
            bubble.showRetryCue("Search check timed out")
        }
        resultSession.read = Task { [weak self] in
            guard !Task.isCancelled, let self, resultSession.token == token else { return }
            guard let source, source.chrome == chrome, source.screen.window.id == window,
                  choice == nil || source.matches(choice?.0.source),
                  source.screen.isCurrent(for:chrome.pid) else {
                clearResults()
                bubble.showRetryCue("Focus the original tab and ask again")
                return
            }
            let target = await Task.detached(priority:.userInitiated) { LaunchTarget.resolve("Chrome") }.value
            guard !Task.isCancelled, resultSession.token == token else { return }
            guard let target, target.isChrome, appWorkspace.active == chrome,
                  source.screen.isCurrent(for:chrome.pid) else {
                clearResults()
                bubble.showRetryCue("Check Chrome and try again")
                return
            }
            let fresh = await BrowserManual.results(pid:chrome.pid,binding:source.binding,gallery:gallery)
            guard !Task.isCancelled, resultSession.token == token else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let frontWindow = LearningScreen.frontWindowID(chrome.pid)
            guard resultsEnabled, now < deadline, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  appWorkspace.active == chrome, frontWindow == window, let fresh, !fresh.rows.isEmpty,
                  let app = NSRunningApplication(processIdentifier:chrome.pid), target.matches(app),
                  source.screen.isCurrent(for:chrome.pid),
                  choice != nil || BrowserManual.resultStillCurrent(pid:chrome.pid,binding:source.binding) else {
                clearResults()
                bubble.showRetryCue(gallery ? "No visible templates. Check the gallery" : "No matching results visible")
                return
            }
            if choice != nil {
                sendResult(token:token,fresh:fresh,deadline:deadline,
                           window:{ LearningScreen.frontWindowID(chrome.pid) }) { url in
                    NSWorkspace.shared.open([url],withApplicationAt:target.url,
                                            configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
                }
            } else {
                clearResults()
                let list = DriveResults(chrome:chrome,window:window,page:fresh,deadline:now+30,source:source)
                bubble.clearRetryCue()
                island.results = list
                expireResults(list)
                position()
            }
        }
    }

    private func sendResult(token:UUID,fresh:BrowserManual.ResultPage?,
                            deadline:TimeInterval,window:()->CGWindowID?,simulated:Bool = false,send:(URL)->Void) {
        guard resultSession.token == token, let (list,index) = resultSession.selection else { return }
        clearResults()
        let front = window()
        let active = appWorkspace.active
        let now = ProcessInfo.processInfo.systemUptime
        guard resultsEnabled, now < deadline, list.page.rows.indices.contains(index),
              list.matches(fresh,active:active,front:front,now:now) else {
            bubble.showRetryCue("Results changed. Ask again")
            return
        }
        let url = list.page.rows[index].url
        guard !list.page.isCanva || BrowserManual.templateURL(url.absoluteString) == url else { return }
        if !simulated {
            guard let source = list.source, source.chrome == list.chrome, source.screen.window.id == list.window,
                  source.screen.isCurrent(for:list.chrome.pid),
                  BrowserManual.resultStillCurrent(pid:list.chrome.pid,binding:source.binding),
                  appWorkspace.active == list.chrome, ProcessInfo.processInfo.systemUptime < min(deadline,list.deadline) else {
                bubble.showRetryCue("Tab changed. Ask again")
                return
            }
        }
        send(url)
        bubble.showRetryCue("Sent to Chrome",told:.progress)
    }
}

@MainActor extension App {
    func chooseResult(_ index:Int,id:UUID) {
        guard let list = island.results, list.id == id, resultsEnabled,
              list.page.rows.indices.contains(index), model.recording, !bubble.partial,
              list.chrome == appWorkspace.active, ProcessInfo.processInfo.systemUptime < list.deadline else { return }
        clearResults()
        readResults(chrome:list.chrome,window:list.window,choice:(list,index),source:list.source)
    }

    static func sampleResults() -> DriveResults {
        let chrome = AppIdentity(pid:5010,path:"/Applications/Google Chrome.app",
                                 bundle:"com.google.Chrome",launched:.distantPast)
        let names = [("Coastal walks in Sydney","nationalparks.nsw.gov.au"),
                     ("Bondi to Coogee walk","sydney.com"),
                     ("Plan your trip to Bondi Beach","transportnsw.info")]
        let rows = names.enumerated().map { offset, item in
            BrowserManual.ResultRow(title:item.0,url:URL(string:"https://"+item.1+"/")!,
                                    frame:CGRect(x:30,y:100+offset*60,width:320,height:40))
        }
        let page = BrowserManual.ResultPage(address:"https://www.google.com/search?q=coastal+walks",
                                           viewport:CGRect(x:0,y:0,width:900,height:600),rows:rows)
        return DriveResults(chrome:chrome,window:7,page:page,deadline:ProcessInfo.processInfo.systemUptime+30)
    }

    func checkResultSession(_ list:DriveResults) {
        let previous = appWorkspace
        let fake = SampleWorkspace()
        appWorkspace = fake
        defer { stop(); appWorkspace = previous }
        let now = ProcessInfo.processInfo.systemUptime
        fake.active = list.chrome
        model.continuous = true
        present(.listening)
        var sent = [URL]()
        func stage(_ index:Int = 1) -> UUID {
            let id = UUID()
            resultSession.token = id
            resultSession.selection = (list,index)
            return id
        }
        func send(_ token:UUID,_ page:BrowserManual.ResultPage?) {
            sendResult(token:token,fresh:page,deadline:now+5,window:{list.window},simulated:true) { sent.append($0) }
        }
        // A synthetic list without a source must never reach the production sender.
        sendResult(token:stage(),fresh:list.page,deadline:now+5,window:{list.window}) { sent.append($0) }
        precondition(sent.isEmpty && resultSession.token == nil)
        let previousWake = model.requireWake
        model.requireWake = true
        island.results = list
        resultSession.spokenList = list.id
        driveHeard("Open result two")
        precondition(resultSession.read == nil && island.results?.id == list.id)
        driveHeard("Proxa open result\ntwo")
        precondition(resultSession.read == nil && island.results == nil)
        island.results = list
        for (phrase,binding) in [("Proxa open the link",list.id),("Proxa open result two",UUID())] {
            resultSession.spokenList = binding
            driveHeard(phrase)
            precondition(island.results?.id == list.id && resultSession.read == nil)
        }
        resultSession.spokenList = list.id
        driveHeard("Proxa open result two")
        precondition(resultSession.opening && resultSession.read != nil && island.results == nil)
        // Synchronous smoke never yields to the reader or touches Chrome.
        clearResults()
        model.requireWake = false
        island.results = list
        for phrase in ["Open result about coastal walks","Proxa open result about blue mountains",
                       "Proxa open result about coastal walk","!Proxa open result about coastal walks"] {
            resultSession.spokenList = list.id
            driveHeard(phrase)
            precondition(resultSession.read == nil && island.results?.id == list.id &&
                         island.results?.deadline == list.deadline && driveTask != nil)
        }
        resultSession.spokenList = UUID()
        driveHeard("Proxa open result about coastal walks")
        precondition(resultSession.read == nil && island.results?.id == list.id)
        resultSpeechBegan()
        driveHeard("Proxa open result about coastal walks")
        precondition(resultSession.opening && resultSession.read != nil && island.results == nil)
        resultSpeechBegan()
        precondition(resultSession.read == nil && resultSession.token == nil && !resultSession.opening)
        let repeated = BrowserManual.ResultPage(address:list.page.address,viewport:list.page.viewport,
                                                rows:[list.page.rows[0],list.page.rows[0]])
        let ambiguous = DriveResults(chrome:list.chrome,window:list.window,page:repeated,deadline:list.deadline)
        island.results = ambiguous
        resultSpeechBegan()
        driveHeard("Proxa open result about coastal walks")
        precondition(resultSession.read == nil && island.results?.id == ambiguous.id && driveTask != nil)
        clearResults()
        driveHeard("Proxa open result about coastal walks")
        precondition(resultSession.read == nil && !resultSession.opening && driveTask != nil)
        island.results = list
        resultSpeechBegan()
        driveHeard("Proxa open result about Bondi Beach")
        guard let selected = resultSession.token else { preconditionFailure("Missing title selection") }
        send(selected,list.page)
        precondition(sent == [list.page.rows[2].url])
        sent.removeAll()
        let poster = URL(string:"https://www.canva.com/templates/EAF20274ikI-minimalist-art-exhibition-poster/")!
        let row = BrowserManual.ResultRow(title:"Art exhibition poster",url:poster,frame:list.page.rows[0].frame)
        let gallery = BrowserManual.ResultPage(address:"https://www.canva.com/posters/templates/",
                                               viewport:list.page.viewport,rows:[row])
        let templates = DriveResults(chrome:list.chrome,window:list.window,page:gallery,deadline:list.deadline)
        for (source,phrase) in [(list,"Proxa open template one"),(templates,"Proxa open result one"),
                                (templates,"Proxa open the link")] {
            island.results = source
            resultSpeechBegan()
            driveHeard(phrase)
            precondition(!resultSession.opening && island.results == nil)
        }
        for phrase in ["Proxa open template one","Proxa open template about art exhibition"] {
            island.results = templates
            resultSpeechBegan()
            driveHeard(phrase)
            guard let id = resultSession.token else { preconditionFailure("Missing template selection") }
            send(id,gallery)
        }
        precondition(sent == [poster,poster])
        sent.removeAll()
        island.results = templates
        resultSpeechBegan()
        driveHeard("Proxa open template one")
        guard let stale = resultSession.token else { preconditionFailure("Missing gallery read") }
        send(stale,list.page)
        precondition(sent.isEmpty)
        model.requireWake = previousWake
        sendResult(token:stage(0),fresh:list.page,deadline:now,window:{list.window},simulated:true) { sent.append($0) }
        sendResult(token:stage(0),fresh:list.page,deadline:now+5,window:{8},simulated:true) { sent.append($0) }
        precondition(sent.isEmpty)
        let first = stage()
        send(UUID(),list.page)
        precondition(sent.isEmpty && resultSession.token == first)
        send(first,list.page)
        send(first,list.page)
        precondition(sent == [list.page.rows[1].url])
        send(stage(),nil)
        send(stage(3),list.page)
        let shifted = BrowserManual.ResultPage(address:list.page.address,viewport:list.page.viewport,
                                              rows:Array(list.page.rows.reversed()))
        send(stage(),shifted)
        let other = BrowserManual.ResultPage(address:list.page.address+"s",viewport:list.page.viewport,rows:list.page.rows)
        send(stage(),other)
        precondition(!list.matches(list.page,active:list.chrome,front:8,now:now))
        precondition(!list.matches(list.page,active:list.chrome,front:7,now:list.deadline))
        fake.active = fake.origin
        send(stage(),list.page)
        fake.active = list.chrome
        island.results = list
        resultSession.spokenList = list.id
        let stopped = stage()
        stop()
        send(stopped,list.page)
        precondition(sent.count == 1 && island.results == nil && resultSession.token == nil &&
                     resultSession.spokenList == nil && !model.continuous && fake.attempts == 0)
    }
}
