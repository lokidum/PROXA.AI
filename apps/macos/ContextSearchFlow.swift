import AppKit
import Carbon

@MainActor struct SearchOffer {
    let watch = SearchOfferWatch()
    var cue:String {
        let example = origin.name == "Finder" ? "Notes" : "Finder"
        return "No results. Try another app? Say “Proxa, try " + example + "”"
    }

    func permitsTransfer(now:ContinuousClock.Instant = .now) -> Bool {
        !watch.revoked && now < deadline
    }

    let id = UUID()
    let origin:AppIdentity
    let window:CGWindowID
    let field:NativeSearch.Field
    let query:String
    let deadline:ContinuousClock.Instant

    func matches(_ active:AppIdentity?,window:CGWindowID?,now:ContinuousClock.Instant = .now) -> Bool {
        permitsTransfer(now:now) && active == origin && self.window == window
    }
}

@MainActor extension App {
    func clearSearchOffer() {
        if let searchOffer, bubble.retryCue == searchOffer.cue { bubble.clearRetryCue() }
        searchOffer = nil
        offerTimeout?.cancel()
        offerTimeout = nil
    }

    private func offerAnotherApp(_ origin:AppIdentity, window:CGWindowID, field:NativeSearch.Field, query:String) {
        clearSearchOffer()
        let offer = SearchOffer(origin:origin,window:window,field:field,query:query,deadline:.now.advanced(by:.seconds(20)))
        guard offer.watch.start(pid:origin.pid,field:field), offer.permitsTransfer() else {
            bubble.showRetryCue("No results. Say the full search for another app")
            return
        }
        searchOffer = offer
        let id = offer.id
        offerTimeout = Task { [weak self] in
            for _ in 0..<40 {
                do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
                guard let self, let current = self.searchOffer, current.id == id else { return }
                if !AXIsProcessTrusted() || !self.pairAllowed || !current.matches(self.appWorkspace.active,window:LearningScreen.frontWindowID(origin.pid)) {
                    self.clearSearchOffer()
                    return
                }
            }
            if self?.searchOffer?.id == id { self?.clearSearchOffer() }
        }
        bubble.showRetryCue(offer.cue,duration:.seconds(20))
    }

    func chromeSearchCurrent(_ origin:AppIdentity) -> Bool {
        model.continuous && model.mode == .selfDrive && appWorkspace.active == origin &&
        speechBrowserScreen == browserScreen && speechScreenMatches(origin) && !IsSecureEventInputEnabled()
    }

    func handleContextSearch(_ raw:String) -> Bool {
        var transfer:SearchOffer?
        var request = ContextSearch.parse(raw)
        if let offer = searchOffer {
            clearSearchOffer()
            if let next = ContextSearch.transferDestination(raw) {
                guard spokenSearchID == offer.id, next != offer.origin.name, offer.matches(speechOrigin,window:speechWindowID),
                      offer.matches(appWorkspace.active,window:LearningScreen.frontWindowID(offer.origin.pid)) else {
                    waitForDrive()
                    bubble.showRetryCue("Please repeat the full search")
                    return true
                }
                transfer = offer
                request = .named(next,offer.query)
            }
        }
        if transfer == nil {
            if let explicit = ContextSearch.chromeSearch(raw,currentChrome:false) {
                clearResults()
                pointLesson.cancel()
                executeNavigation(.browser(explicit))
                return true
            }
            if case .current = request, let origin = speechOrigin, origin.bundle == "com.google.Chrome",
               origin.path == "/Applications/Google Chrome.app",
               let search = ContextSearch.chromeSearch(raw,currentChrome:true) {
                clearResults()
                pointLesson.cancel()
                guard chromeSearchCurrent(origin) else {
                    waitForDrive()
                    bubble.showRetryCue("Focus Chrome or name the browser in your search")
                    return true
                }
                executeNavigation(.browser(search),searchOrigin:origin)
                return true
            }
            if ContextSearch.namesChrome(raw) {
                let key = Command.normal(Drive.addressed(raw) ?? raw)
                if !["search youtube for ","search you tube for ","search google for ","search the web for ","search web for "].contains(where:key.hasPrefix) {
                    request = .invalid
                }
            }
        }
        guard let request else { return false }
        guard !VoiceSession.interrupts(raw,driveInput:true) else { stop(); return true }
        #if DEBUG
        if driveSequence != nil, Command.normal(raw) == "search for canva" { return false }
        #endif
        let current = appWorkspace.active
        let unchanged = current != nil && current == speechOrigin && current?.pid == voiceTarget &&
            speechWindowID != nil && speechWindowID == LearningScreen.frontWindowID(voiceTarget)
        if case .current = request, unchanged, current?.bundle == "com.google.Chrome",
           current?.path == "/Applications/Google Chrome.app",
           case .searchCanva = BrowserCommand.parse(Drive.addressed(raw) ?? raw) { return false }
        clearResults()
        canvaFollowUp = nil
        pendingDriveLaunch = nil
        pointLesson.cancel()
        model.editorPrompt = ""
        func decline(_ cue:String) -> Bool {
            waitForDrive()
            bubble.showRetryCue(cue)
            return true
        }
        guard pairAllowed, !voice.active else { return decline("Search unavailable") }
        let name:String, query:String
        switch request {
        case .invalid: return decline("Try “Search Notes for shopping”")
        case .current(let words):
            guard unchanged else { return decline("Window changed. Please repeat") }
            guard let title = current?.name, ContextSearch.followUp(title) == title else {
                return decline("Which app? Try “Search Notes for shopping”")
            }
            name = title
            query = words
        case .named(let title,let words):
            name = title
            query = words
        }
        guard AXIsProcessTrusted() else { return decline("Allow Accessibility for Proxa to search") }
        let alreadyHere = current?.name == name
        guard !alreadyHere || unchanged else { return decline("Window changed. Please repeat") }
        beginPair(name,.local(query,window:alreadyHere ? speechWindowID : nil),transfer:transfer)
        return true
    }

    func searchInApp(_ run:DrivePairRun,identity:AppIdentity,pinned:ScreenBinding.Window, transfer:SearchOffer? = nil) async {
        let window = pinned.id
        guard case .local(let query,_) = pairRun?.consume(id:run.id,active:appWorkspace.active,
                                                         now:ProcessInfo.processInfo.systemUptime),
              identity.name == run.name, ContextSearch.followUp(run.name) == run.name else { return }
        bubble.showRetryCue("Looking for Search in " + run.name,told:.progress)
        let outcome = await NativeSearch.enter(query,in:identity,window:window,expectedWindow:pinned) { [weak self] in
            guard let self else { return false }
            return transfer?.permitsTransfer() != false && pairRun?.id == run.id && pairAllowed && voice.recording && voice.inputRunning &&
                ProcessInfo.processInfo.systemUptime < run.deadline
        }
        guard !Task.isCancelled, pairRun?.id == run.id else { return }
        pairRun = nil
        pairTask = nil
        guard appWorkspace.active == identity else { return }
        guard LearningScreen.frontWindowSnapshot(identity.pid) == pinned else {
            bubble.showRetryCue("Window changed. Check Search before repeating")
            return
        }
        if case .empty(let field) = outcome { offerAnotherApp(identity,window:window,field:field,query:query) }
        else { bubble.showRetryCue(outcome.message) }
    }
}
