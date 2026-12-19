import AppKit
import Carbon

/// URLs come only from the signed browser's visible search headings. A list
/// exists for one selection and never enters the activity log or transcript.
struct DriveResults {
    let id = UUID()
    let chrome: AppIdentity
    let window: CGWindowID
    let page: BrowserManual.ResultPage
    let deadline: TimeInterval

    func matches(_ fresh:BrowserManual.ResultPage?, active:AppIdentity?, front:CGWindowID?, now:TimeInterval) -> Bool {
        active == chrome && front == window && now < deadline && fresh == page
    }
}

@MainActor final class ResultSession {
    var read: Task<Void,Never>?
    var expiry: Task<Void,Never>?
    var token: UUID?
    var spokenList: UUID?
    var opening = false

    func cancel() {
        token = nil
        spokenList = nil
        opening = false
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

    private var resultsEnabled:Bool {
        model.continuous && model.mode == .selfDrive && !model.practice && !model.guided &&
        !model.recovered && !model.checking && !model.meetingLive && model.input.isEmpty &&
        !island.exclusive && !island.paused && island.request == nil && island.numbersID == nil &&
        island.page == .compact && [.listening,.thinking,.held,.idle,.completed].contains(island.phase)
    }

    /// Explicit result commands take precedence over the generic app launcher.
    /// Bare link phrases retain their Canva meaning outside a displayed list.
    func handleResults(_ command:String, raw:String, addressed:Bool) -> Bool {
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
        switch intent {
        case .dismiss: waitForDrive()
        case .invalid: reply("Say “show results”")
        case .show:
            guard let active = appWorkspace.active, active.pid == voiceTarget, let window = speechWindowID,
                  active.path == "/Applications/Google Chrome.app", active.bundle == "com.google.Chrome" else {
                reply("Focus Chrome search results")
                return true
            }
            guard AXIsProcessTrusted() else { reply("Check Accessibility access"); return true }
            reply("Looking for results")
            readResults(chrome:active,window:window,choice:nil)
        case .single, .open:
            guard let list, list.chrome.pid == voiceTarget, speechWindowID == list.window,
                  list.chrome == appWorkspace.active, ProcessInfo.processInfo.systemUptime < list.deadline else {
                reply("Say “show results”")
                return true
            }
            let index = if case .open(let number) = intent { number - 1 } else { 0 }
            guard spoken == list.id, addressed || !NSWorkspace.shared.isVoiceOverEnabled,
                  list.page.rows.indices.contains(index), intent != .single || list.page.rows.count == 1 else {
                island.results = list
                expireResults(list)
                bubble.showRetryCue(spoken != list.id ? "Repeat your choice" :
                    (!addressed && NSWorkspace.shared.isVoiceOverEnabled ? "Start with “Proxa”" : "Choose a listed number"))
                waitForDrive()
                return true
            }
            waitForDrive()
            readResults(chrome:list.chrome,window:list.window,choice:(list,index))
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

    private func readResults(chrome:AppIdentity, window:CGWindowID, choice:(DriveResults,Int)?) {
        let token = UUID()
        resultSession.token = token
        resultSession.opening = choice != nil
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        resultSession.expiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(5)) } catch { return }
            guard let self, resultSession.token == token else { return }
            clearResults()
            bubble.showRetryCue("Search check timed out")
        }
        resultSession.read = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let target = await Task.detached(priority:.userInitiated) { LaunchTarget.resolve("Chrome") }.value
            guard !Task.isCancelled, let self, resultSession.token == token else { return }
            guard let target, target.isChrome, appWorkspace.active == chrome,
                  LearningScreen.frontWindowID(chrome.pid) == window else {
                clearResults()
                bubble.showRetryCue("Check Chrome and try again")
                return
            }
            let fresh = await BrowserManual.results(pid:chrome.pid)
            guard !Task.isCancelled, resultSession.token == token else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let frontWindow = LearningScreen.frontWindowID(chrome.pid)
            guard resultsEnabled, now < deadline, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  appWorkspace.active == chrome, frontWindow == window, let fresh, !fresh.rows.isEmpty,
                  let app = NSRunningApplication(processIdentifier:chrome.pid), target.matches(app) else {
                clearResults()
                bubble.showRetryCue("No matching results visible")
                return
            }
            if let (list,index) = choice {
                sendResult(token:token,list:list,index:index,fresh:fresh,window:frontWindow,now:now) { url in
                    NSWorkspace.shared.open([url],withApplicationAt:target.url,
                                            configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
                }
            } else {
                clearResults()
                let list = DriveResults(chrome:chrome,window:window,page:fresh,deadline:now+30)
                bubble.clearRetryCue()
                island.results = list
                expireResults(list)
                position()
            }
        }
    }

    private func sendResult(token:UUID,list:DriveResults,index:Int,fresh:BrowserManual.ResultPage?,
                            window:CGWindowID?,now:TimeInterval,send:(URL)->Void) {
        guard resultSession.token == token, resultSession.opening else { return }
        clearResults()
        guard resultsEnabled, list.page.rows.indices.contains(index),
              list.matches(fresh,active:appWorkspace.active,front:window,now:now) else {
            bubble.showRetryCue("Results changed. Ask again")
            return
        }
        send(list.page.rows[index].url)
        bubble.showRetryCue("Sent to Chrome")
    }
}

@MainActor extension App {
    func chooseResult(_ index:Int,id:UUID) {
        guard let list = island.results, list.id == id, resultsEnabled,
              list.page.rows.indices.contains(index), model.recording, !bubble.partial,
              list.chrome == appWorkspace.active, ProcessInfo.processInfo.systemUptime < list.deadline else { return }
        clearResults()
        readResults(chrome:list.chrome,window:list.window,choice:(list,index))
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
        func stage() -> UUID {
            let id = UUID()
            resultSession.token = id
            resultSession.opening = true
            return id
        }
        func send(_ token:UUID,_ page:BrowserManual.ResultPage?,_ index:Int = 1) {
            sendResult(token:token,list:list,index:index,fresh:page,window:list.window,now:now) { sent.append($0) }
        }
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
        model.requireWake = previousWake
        let first = stage()
        send(UUID(),list.page)
        precondition(sent.isEmpty && resultSession.token == first)
        send(first,list.page)
        send(first,list.page)
        precondition(sent == [list.page.rows[1].url])
        send(stage(),nil)
        send(stage(),list.page,3)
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
