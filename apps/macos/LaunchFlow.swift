import Cocoa

struct LaunchPlan: Equatable {
    let id = UUID()
    let target: LaunchTarget
    let browser: BrowserCommand?
    /// Moved later only by its own card, by the time Proxa took to read the card aloud (`Island.Action.lasting`).
    var deadline: TimeInterval
    let previousChrome: AppIdentity?
    var lessonRevision: UUID? = nil
    var hit: CanvaSearchHit? = nil
    var previousArea: AXUIElement? = nil
    var progressLabel: String {
        if previousChrome != nil { return "Step 2 of 2" }
        if case .searchCanva(_,true) = browser { return "Step 1 of 2" }
        return "Checking app"
    }
    var title:String { browser?.title ?? "Open " + target.name }
    var detail:String { browser?.detail ?? target.url.path }
}

/// Search evidence lives only for this follow-up. A direct "open Canva"
/// request has no previousChrome and never reads the search page.
struct CanvaSearchHit: Equatable {
    let source: ResultSource
    let page: CanvaPage
    let row: BrowserManual.ResultRow

    @MainActor func current(_ active:AppIdentity?) -> Bool {
        let pid = source.chrome.pid
        return active == source.chrome && source.screen.isCurrent(for:pid) &&
            row.url == BrowserCommand.canva(page).destination &&
            BrowserManual.resultStillCurrent(pid:pid,binding:source.binding)
    }

    @MainActor func refreshed() async -> Bool {
        guard !Task.isCancelled, source.screen.isCurrent(for:source.chrome.pid) else { return false }
        let fresh = await BrowserManual.canvaHit(pid:source.chrome.pid,binding:source.binding,page:page)
        return !Task.isCancelled && fresh == row
    }
}

@MainActor extension App {
    private func dependsOnBrowserScreen(_ browser:BrowserCommand?) -> Bool {
        if case .searchCanva = browser { return true }
        return (guideAfterLaunch || model.continuous) && BrowserGuideRun.matches(browser,model:model)
    }

    // A return to the same Space or display geometry must not revive an old
    // request. Cancel the independent background read without restarting Drive.
    func invalidateBrowserScreen() {
        browserScreen = UUID()
        let plan = island.launchPlan
        let revoke = screenLookupTicket == ticket || plan?.lessonRevision != nil || plan?.previousChrome != nil ||
            dependsOnBrowserScreen(plan?.browser)
        let waiting = pendingDriveLaunch?.page != nil || canvaFollowUp != nil
        if revoke || browserGuide != nil || canvaArrival.pending != nil { guideAfterLaunch = false }
        spokenCanvaPlan = nil
        canvaFollowUp = nil
        earlyCanvaSource = nil
        if pendingDriveLaunch?.page != nil { pendingDriveLaunch = nil }
        if let run = browserGuide { endBrowserGuide(run.id) }
        interruptArrival()
        if revoke {
            // Revoke the session before clearing approval, pause and queued work.
            // A request may already have reached Chrome. Never resend it.
            ticket = UUID()
            resetIsland()
            let message = "Screen changed. Check Chrome before continuing."
            report(message)
            finish(message,outcome:.notice)
        } else if waiting && model.continuous && island.request == nil && !island.exclusive {
            bubble.showRetryCue("Screen changed. Check Chrome.")
        }
    }

    // Only poll for the read. Never resubmit the search or navigate on a timeout.
    private func searchHit(_ page:CanvaPage,chrome:AppIdentity,limit:TimeInterval,previousArea:AXUIElement?) async -> CanvaSearchHit? {
        let pid = chrome.pid
        guard AXIsProcessTrusted(), let window = LearningScreen.frontWindowSnapshot(pid),
              let screen = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),
                                         pointer:pointerPoint,visible:model.pointerVisible) else { return nil }
        let deadline = min(limit,ProcessInfo.processInfo.systemUptime + 4)
        var pinned: BrowserManual.ChromeOnset?
        for attempt in 0..<12 {
            if attempt > 0 {
                do { try await Task.sleep(for:.milliseconds(200)) } catch { return nil }
            }
            guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline,
                  appWorkspace.active == chrome, screen.isCurrent(for:pid), AXIsProcessTrusted() else { return nil }
            guard let onset = BrowserManual.chromeOnset(pid:pid) else {
                if pinned != nil { return nil }
                continue
            }
            if pinned == nil, onset.area == previousArea { continue }
            if let pinned {
                guard pinned.window == onset.window, pinned.area == onset.area, pinned.focus == onset.focus else { return nil }
            } else { pinned = onset }
            guard let binding = await BrowserManual.bindChrome(pid:pid,onset:onset) else { continue }
            guard case .results(let result) = binding, BrowserManual.canvaQuery(result.page.address,page:page),
                  !Task.isCancelled, screen.isCurrent(for:pid), appWorkspace.active == chrome else { return nil }
            guard let row = await BrowserManual.canvaHit(pid:pid,binding:result,page:page) else { return nil }
            let hit = CanvaSearchHit(source:ResultSource(chrome:chrome,screen:screen,binding:result),page:page,row:row)
            guard !Task.isCancelled, hit.current(appWorkspace.active),
                  ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            return hit
        }
        return nil
    }

    private var missingHit:String {
        AXIsProcessTrusted() ? "Can’t verify the Canva result. Check the tab." : "Allow Accessibility to check the Canva result."
    }

    private func checkFollowUp(_ plan:LaunchPlan,session:UUID) {
        guard plan.previousChrome != nil else { dispatchLaunch(plan,session:session); return }
        launchHitTask?.cancel()
        launchHitTask = Task { [weak self] in
            guard let self, launchCurrent(plan,session:session) else { return }
            guard let hit = plan.hit, hit.current(appWorkspace.active), await hit.refreshed() else {
                if !Task.isCancelled, launchCurrent(plan,session:session) { launchError(missingHit) }
                return
            }
            guard !Task.isCancelled else { return }
            dispatchLaunch(plan,session:session)
        }
    }

    func executeNavigation(_ action:ActionPolicy.Navigation,searchOrigin:AppIdentity? = nil) {
        guard model.continuous, !model.practice, !model.guided, !model.recovered,
              !voice.active, island.request == nil, !island.exclusive,
              island.page != .writing, !pointerDriver.active else { return }
        pendingDriveLaunch = nil
        let previous = canvaFollowUp
        canvaFollowUp = nil
        driveTask?.cancel()
        ticket = UUID()
        resetIsland()
        reportCaptureStatus("Working")
        present(.working)
        #if DEBUG
        if let driveSequence {
            driveSequence.dispatched(action)
            resumeAfterDispatch()
            return
        }
        #endif
        switch action {
        case .launch(let name): resolveLaunch(name,review:false)
        case .browser(let browser): resolveLaunch("Chrome",review:false,browser:browser,spoken:true,searchOrigin:searchOrigin)
        case .followCanva:
            guard let plan = previous, let origin = plan.previousChrome, origin == appWorkspace.active,
                  ProcessInfo.processInfo.systemUptime < plan.deadline else {
                finish("Search Canva first")
                return
            }
            island.launchPlan = plan
            queueLaunch(plan,immediate:true)
        }
    }

    // The workspace callback deadline starts only after dispatch. Bound the
    // preceding lookup separately, without shortening a subsequent review.
    private func armDriveLookup(session:UUID, planID:UUID? = nil) -> TimeInterval {
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        DispatchQueue.main.asyncAfter(deadline:.now()+8) { [weak self] in
            self?.expireDriveLookup(session:session,planID:planID)
        }
        return deadline
    }

    private func expireDriveLookup(session:UUID, planID:UUID?) {
        guard ticket == session, model.continuous, !model.practice, !model.guided,
              island.phase == .working, !island.paused, !voice.active, !model.active,
              island.request == nil, island.launchPlan?.id == planID, pendingDriveLaunch == nil else { return }
        returnToDrive("App check timed out. Try again.")
    }

    func resolveLaunch(_ name:String, review:Bool, browser:BrowserCommand? = nil, spoken:Bool = false,
                       deadline:TimeInterval = ProcessInfo.processInfo.systemUptime + 90,searchOrigin:AppIdentity? = nil) {
        desktop.cancel()
        let session = ticket
        model.plan = browser?.title ?? "Open " + name
        guard browser == nil || review || model.continuous else { stop(); return }
        let bound = dependsOnBrowserScreen(browser)
        if spoken && bound && speechBrowserScreen != browserScreen {
            guideAfterLaunch = false
            finish("Screen changed. Ask again.",outcome:.notice)
            return
        }
        let revision = bound && BrowserGuideRun.matches(browser,model:model) ? model.guideRevision : nil
        screenLookupTicket = bound ? session : nil
        if review { present(.thinking) }
        let lookup = !review && model.continuous ? armDriveLookup(session:session) : nil
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let target = LaunchTarget.resolve(name)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ticket == session else { return }
                self.screenLookupTicket = nil
                guard self.island.phase == (review ? .thinking : .working),
                      !self.model.practice, !self.model.guided else { return }
                if let lookup, ProcessInfo.processInfo.systemUptime >= lookup {
                    self.expireDriveLookup(session:session,planID:nil)
                    return
                }
                guard ProcessInfo.processInfo.systemUptime < deadline else {
                    if self.model.continuous { self.returnToDrive("Request expired. Nothing opened.") }
                    else { self.expireRequest() }
                    return
                }
                guard let target else {
                    self.unresolvedLaunch(name)
                    return
                }
                if let searchOrigin {
                    guard target.isChrome, self.chromeSearchCurrent(searchOrigin),
                          let running = NSRunningApplication(processIdentifier:searchOrigin.pid), target.matches(running) else {
                        self.returnToDrive("Chrome changed. Please repeat the search.")
                        return
                    }
                }
                let plan = LaunchPlan(target:target,browser:browser,deadline:deadline,previousChrome:nil,lessonRevision:revision)
                // These editors have no pinned publisher team yet. Review the exact path.
                let needsReview = [EditorApp.resolve, .finalCut, .iMovie].contains { $0.matches(bundle:target.bundle) }
                if review || needsReview { self.reviewLaunch(plan) }
                else {
                    self.island.launchPlan = plan
                    self.checkFollowUp(plan,session:session)
                }
            }
        }
    }

    func reviewLaunch(_ plan:LaunchPlan) {
        guard plan.browser == nil || plan.target.isChrome else { stop(); return }
        if let previous = plan.previousChrome {
            guard previous.bundle == plan.target.bundle, previous.path == plan.target.url.path,
                  appWorkspace.active == previous else { stop(); return }
        }
        island.launchPlan = plan
        model.plan = plan.title
        let confirm = plan.browser?.query == nil ? "Open" : "Search"
        ask(.init(action:.launchPlan(plan),title:plan.title+"?",detail:plan.detail,
                  symbol:confirm == "Search" ? "magnifyingglass" : "arrow.up.forward.app",confirm:confirm))
        watchLaunch(plan.id)
    }

    /// Ends the launch at its deadline, which its card moves once Proxa has read the card aloud.
    private func watchLaunch(_ id:UUID) {
        guard let plan = island.launchPlan, plan.id == id else { return }
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,plan.deadline-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, let now = self.island.launchPlan, now.id == id else { return }
            if now.deadline > plan.deadline { self.watchLaunch(id); return }
            if self.model.continuous, self.island.phase == .working, !self.island.paused {
                // A launch may already be with macOS. Never claim it was cancelled or resend it.
                self.returnToDrive("Request expired. Check the app.")
            } else { self.expireRequest() }
        }
    }

    private func unresolvedLaunch(_ name:String) {
        if model.continuous { returnToDrive("Can’t verify app. Try again.") }
        else { launchError("Can’t verify " + name + ". Check the app name and installation.") }
    }

    private func returnToDrive(_ message:String) {
        ticket = UUID()
        guideAfterLaunch = false
        canvaFollowUp = nil
        resetIsland()
        report(message)
        finish(message,outcome:.failed)
    }

    func queueLaunch(_ plan:LaunchPlan, immediate:Bool = false) {
        let session = ticket
        guard island.launchPlan == plan else { stop(); return }
        island.queued = { [weak self] in
            guard let self, self.launchCurrent(plan,session:session) else { return }
            self.island.progress = plan.previousChrome == nil ? 0.35 : 0.8
            let lookup = immediate && self.model.continuous ? self.armDriveLookup(session:session,planID:plan.id) : nil
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let valid = plan.target.valid()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.launchCurrent(plan,session:session) else { return }
                    if let lookup, ProcessInfo.processInfo.systemUptime >= lookup {
                        self.expireDriveLookup(session:session,planID:plan.id)
                        return
                    }
                    guard valid else { self.launchError("The app changed. Try again."); return }
                    self.checkFollowUp(plan,session:session)
                }
            }
        }
        island.progress = plan.previousChrome == nil ? 0.12 : 0.6
        present(.working)
        if immediate && model.continuous {
            let work = island.queued
            island.queued = nil
            work?()
        } else { schedule(delay:0.55) }
    }

    private func launchCurrent(_ plan:LaunchPlan,session:UUID) -> Bool {
        guard ticket == session, island.launchPlan?.id == plan.id, island.phase == .working,
              !island.paused, !model.active, !model.guided, !model.practice else { return false }
        guard ProcessInfo.processInfo.systemUptime < plan.deadline else {
            if model.continuous { returnToDrive("Request expired. Check the app.") }
            else { expireRequest() }
            return false
        }
        return true
    }

    private func launchError(_ message:String) {
        if model.continuous {
            returnToDrive(message)
            return
        }
        endDrive()
        guideAfterLaunch = false
        island.launchPlan = nil
        island.queued = nil
        report(message)
        present(.idle,page:.inspector)
        island.outcome = .failed
    }

    private func dispatchLaunch(_ plan:LaunchPlan,session:UUID) {
        guard launchCurrent(plan,session:session) else { return }
        guard plan.browser == nil || plan.target.isChrome else { stop(); return }
        if let revision = plan.lessonRevision,
           revision != model.guideRevision || !dependsOnBrowserScreen(plan.browser) {
            launchError("Lesson changed. Ask again.")
            return
        }
        if let previous = plan.previousChrome {
            guard let hit = plan.hit, hit.source.chrome == previous, plan.browser == .canva(hit.page),
                  hit.current(appWorkspace.active), launchCurrent(plan,session:session) else {
                launchError(missingHit)
                return
            }
            sendCanvaHit(hit,target:plan.target,deadline:plan.deadline,resume:model.continuous)
            return
        }
        var request = plan
        let guidedSearch = (guideAfterLaunch || model.continuous) &&
            BrowserGuideRun.matches(plan.browser,model:model)
        let canvaSearch = if case .searchCanva = plan.browser { true } else { false }
        if (guidedSearch || canvaSearch), let active = appWorkspace.active,
           active.bundle == plan.target.bundle {
            request.previousArea = BrowserManual.chromeOnset(pid:active.pid)?.area
        }
        if guidedSearch {
            if !sendGuideSearch(request) { launchError("Search expired. Try again.") }
            return
        }
        let submitted = request
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let limit = min(plan.deadline,ProcessInfo.processInfo.systemUptime + 12)
        let direct = model.continuous
        let callback: @Sendable (NSRunningApplication?,Error?) -> Void = { [weak self] app,error in
            DispatchQueue.main.async {
                guard let self else { return }
                if direct {
                    self.observeDriveLaunch(error == nil ? app : nil,plan:submitted,limit:limit)
                    return
                }
                guard self.launchCurrent(plan,session:session) else { return }
                guard error == nil, let app else {
                    self.launchError("macOS couldn’t open " + plan.target.name + ".")
                    return
                }
                self.verifyLaunch(app,plan:submitted,session:session,limit:limit)
            }
        }
        if direct {
            pendingDriveLaunch = DriveLaunch(id:plan.id, browser:plan.browser, deadline:limit)
        }
        // One request per approval. A missing callback never causes a retry.
        if let browser = plan.browser {
            NSWorkspace.shared.open([browser.destination],withApplicationAt:plan.target.url,
                                    configuration:configuration,completionHandler:callback)
        } else {
            NSWorkspace.shared.openApplication(at:plan.target.url,configuration:configuration,completionHandler:callback)
        }
        if direct {
            resumeAfterDispatch()
            DispatchQueue.main.asyncAfter(deadline:.now()+max(0,limit-ProcessInfo.processInfo.systemUptime)) { [weak self] in
                self?.expireDriveLaunch(plan.id)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,limit-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, self.launchCurrent(plan,session:session) else { return }
            self.launchError("Could not verify " + plan.target.name + ". Check the app.")
        }
    }

    // A launch callback can take seconds. Resume recognition immediately and
    // observe the result independently. Never reopen the mic from a callback.
    private func resumeAfterDispatch() {
        island.launchPlan = nil
        finish("Request sent")
    }

    func driveLaunchActivation(_ active:AppIdentity?) {
        if let run = browserGuide, !run.pin(active) { endBrowserGuide(run.id) }
        if let receipt = canvaArrival.pending, receipt.source.chrome != active {
            interruptArrival()
        }
        if pairRun?.activation(active) == false { cancelPair("App changed. Sequence ended") }
        if pendingDriveLaunch?.acceptsActivation(active) == false { pendingDriveLaunch = nil }
        if let previous = canvaFollowUp?.previousChrome, previous != active { canvaFollowUp = nil }
    }

    private func expireDriveLaunch(_ id:UUID) {
        guard pendingDriveLaunch?.id == id else { return }
        pendingDriveLaunch = nil
        report("Check the app. No retry sent.")
    }

    private func observeDriveLaunch(_ app:NSRunningApplication?,plan:LaunchPlan,limit:TimeInterval) {
        guard model.continuous, pendingDriveLaunch?.id == plan.id, pendingDriveLaunch?.validating == false,
              !model.guided, !model.practice else { return }
        guard let app, !app.isTerminated, ProcessInfo.processInfo.systemUptime < limit else {
            pendingDriveLaunch = nil
            report("Check the app. No retry sent.")
            return
        }
        guard plan.target.matches(app), front == app.processIdentifier else {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.10) { [weak self] in
                self?.observeDriveLaunch(app,plan:plan,limit:limit)
            }
            return
        }
        note(.opened)
        guard case .searchCanva(let page,_) = plan.browser else {
            advanceMatchingGuide(plan)
            pendingDriveLaunch = nil
            return
        }
        guard let identity = MacWorkspace.identity(app), identity == appWorkspace.active,
              pendingDriveLaunch?.acceptsActivation(identity) == true else {
            pendingDriveLaunch = nil
            return
        }
        driveHitTask = Task { [weak self] in
            guard let self else { return }
            let evidence = await searchHit(page,chrome:identity,limit:limit,previousArea:plan.previousArea)
            guard !Task.isCancelled, pendingDriveLaunch?.id == plan.id, model.continuous else { return }
            guard let hit = evidence, hit.current(appWorkspace.active), !island.paused,
                  ProcessInfo.processInfo.systemUptime < limit else {
                pendingDriveLaunch = nil
                bubble.showRetryCue(missingHit)
                return
            }
            var verified = plan
            verified.hit = hit
            advanceMatchingGuide(verified)
            if pendingDriveLaunch?.requested != true {
                canvaFollowUp = LaunchPlan(target:plan.target,browser:.canva(page),
                    deadline:min(plan.deadline,ProcessInfo.processInfo.systemUptime+30),previousChrome:identity,hit:hit)
                pendingDriveLaunch = nil
                return
            }
            guard pendingDriveLaunch?.beginValidation(id:plan.id,chrome:identity,
                                                       now:ProcessInfo.processInfo.systemUptime) == true else {
                pendingDriveLaunch = nil
                return
            }
            let valid = await Task.detached(priority:.userInitiated) { plan.target.valid() }.value
            guard !Task.isCancelled, pendingDriveLaunch?.id == plan.id else { return }
            let fresh = await hit.refreshed()
            guard !Task.isCancelled, pendingDriveLaunch?.id == plan.id else { return }
            guard valid, fresh, hit.current(appWorkspace.active), !island.paused,
                  earlyCanvaSource == nil || hit.source.matches(earlyCanvaSource) else {
                pendingDriveLaunch = nil
                bubble.showRetryCue(missingHit)
                return
            }
            finishDriveLink(id:plan.id,valid:true) { destination in
                guard destination == hit.page else { return }
                self.sendCanvaHit(hit,target:plan.target,deadline:plan.deadline,resume:false)
            }
        }
    }

    private func finishDriveLink(id:UUID,valid:Bool,send:(CanvaPage)->Void) {
        guard var pending = pendingDriveLaunch, pending.id == id, pending.validating else { return }
        pendingDriveLaunch = nil
        guard valid, model.continuous, !model.mode.teaching, !model.practice, !model.guided,
              !model.recovered, !model.checking, !island.exclusive, island.request == nil,
              let page = pending.consume(id:id,active:appWorkspace.active,now:ProcessInfo.processInfo.systemUptime) else { return }
        send(page)
    }

    private func verifyLaunch(_ app:NSRunningApplication,plan:LaunchPlan,session:UUID,limit:TimeInterval) {
        guard launchCurrent(plan,session:session) else { return }
        guard !app.isTerminated, ProcessInfo.processInfo.systemUptime < limit else {
            launchError("Could not verify " + plan.target.name + ".")
            return
        }
        guard plan.target.matches(app), front == app.processIdentifier else {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { [weak self] in
                self?.verifyLaunch(app,plan:plan,session:session,limit:limit)
            }
            return
        }
        guard case .searchCanva(let page,_) = plan.browser else {
            completeVerifiedLaunch(plan,app:app)
            return
        }
        guard let chrome = MacWorkspace.identity(app) else { launchError(missingHit); return }
        launchHitTask = Task { [weak self] in
            guard let self else { return }
            let hit = await searchHit(page,chrome:chrome,limit:limit,previousArea:plan.previousArea)
            guard !Task.isCancelled, launchCurrent(plan,session:session) else { return }
            guard let hit, hit.current(appWorkspace.active), ProcessInfo.processInfo.systemUptime < limit else {
                launchError(missingHit)
                return
            }
            var verified = plan
            verified.hit = hit
            completeVerifiedLaunch(verified,app:app)
        }
    }

    private func completeVerifiedLaunch(_ plan:LaunchPlan,app:NSRunningApplication) {
        island.launchPlan = nil
        note(.opened)
        if case .searchCanva(let page,let follow) = plan.browser {
            guard let identity = MacWorkspace.identity(app), identity == appWorkspace.active,
                  let hit = plan.hit, hit.page == page, hit.source.chrome == identity else {
                launchError("Check Chrome before continuing.")
                return
            }
            let deadline = follow ? plan.deadline : min(plan.deadline,ProcessInfo.processInfo.systemUptime+30)
            let link = LaunchPlan(target:plan.target,browser:.canva(page),deadline:deadline,previousChrome:identity,hit:hit)
            if follow {
                if model.continuous {
                    island.launchPlan = link
                    queueLaunch(link,immediate:true)
                } else { reviewLaunch(link) }
                return
            }
            canvaFollowUp = link
        }
        let result = switch plan.browser {
        case .search, .searchCanva: "Search sent to Chrome"
        case .youtube: "YouTube search sent"
        case .news: "Google News sent to Chrome"
        case .newTab: "Tab request sent to Chrome"
        case .canva: "Canva sent to Chrome"
        case nil: plan.target.name + " opened"
        }
        report(result)
        if guideAfterLaunch || model.continuous {
            advanceMatchingGuide(plan)
        }
        finish(result,outcome:plan.browser == nil ? .verified : .notice)
    }

    // Exercise the real command router and final dispatch guard with a
    // fictional front app. The closure only records enum values, never URLs.
    static func sampleCanvaSource(_ page:CanvaPage,chrome:AppIdentity) -> ResultSource {
        let node = AXUIElementCreateApplication(chrome.pid)
        let bounds = CGRect(x:0,y:0,width:800,height:600)
        let display = ScreenBinding.Display(id:1,frame:bounds,visible:bounds,scale:2,rotation:0)
        let screen = ScreenBinding(window:.init(id:20,bounds:bounds),displays:[display],pointer:.zero,visible:false)!
        let query = BrowserCommand.searchCanva(page,follow:false).destination.absoluteString
        return ResultSource(chrome:chrome,screen:screen,binding:.init(
                focus:.init(window:node,focus:node,area:node),
                page:.init(window:node,area:node,address:query,viewport:bounds)))
    }

    #if DEBUG
    // Only the generated speech runner uses this synthetic page. It cannot
    // open Chrome or dispatch a URL. The signed app has no such handoff.
    func consumeSampleLink(_ source:ResultSource,send:(CanvaPage)->Void) {
        guard driveSequence != nil, appWorkspace is SampleWorkspace,
              let id = pendingDriveLaunch?.id, earlyCanvaSource == source,
              pendingDriveLaunch?.beginValidation(id:id,chrome:source.chrome,
                  now:ProcessInfo.processInfo.systemUptime) == true else { return }
        finishDriveLink(id:id,valid:true,send:send)
    }
    #endif

    private func checkDriveFollowTiming() {
        let prior = appWorkspace
        let mode = model.mode
        let fake = SampleWorkspace()
        appWorkspace = fake
        let chrome = AppIdentity(pid:5010,path:"/Applications/Google Chrome.app",
                                 bundle:"com.google.Chrome",launched:.distantPast)
        fake.active = chrome
        defer { stop(); appWorkspace = prior; model.mode = mode }
        var sent = [CanvaPage]()
        func stage(combined:Bool = false) -> UUID {
            stop()
            model.mode = .selfDrive
            model.continuous = true
            let id = UUID()
            pendingDriveLaunch = DriveLaunch(id:id,browser:.searchCanva(.posters,follow:combined),
                                            deadline:ProcessInfo.processInfo.systemUptime+12)
            resumeAfterDispatch()
            return id
        }
        func validate(_ id:UUID) {
            driveLaunchActivation(chrome)
            precondition(pendingDriveLaunch?.beginValidation(id:id,chrome:chrome,
                         now:ProcessInfo.processInfo.systemUptime) == true)
        }
        func deliver(_ id:UUID,valid:Bool = true) {
            finishDriveLink(id:id,valid:valid) { sent.append($0) }
        }
        func sample(_ page:CanvaPage) -> ResultSource { Self.sampleCanvaSource(page,chrome:chrome) }
        let source = sample(.posters)
        func receipt(_ drive:Bool = true) -> CanvaArrival.Receipt {
            CanvaArrival.Receipt(source:source,page:.posters,
                deadline:ProcessInfo.processInfo.systemUptime+6,drive:drive)
        }
        let first = receipt()
        model.continuous = true
        canvaArrival.begin(first)
        prepareWordingCapture()
        precondition(canvaArrival.pending?.id == first.id)
        precondition(canvaArrival.accept(first.id) != nil && canvaArrival.accept(first.id) == nil)
        let nextReceipt = receipt()
        canvaArrival.begin(nextReceipt)
        precondition(canvaArrival.accept(first.id) == nil && canvaArrival.pending?.id == nextReceipt.id)
        let worker = Task<Void,Never> {}
        canvaArrival.observation = worker
        driveLaunchActivation(fake.origin)
        precondition(canvaArrival.pending == nil && worker.isCancelled)
        canvaArrival.begin(receipt())
        stop()
        precondition(canvaArrival.pending == nil)
        canvaArrival.begin(receipt(false))
        present(.working)
        driveLaunchActivation(fake.origin)
        precondition(canvaArrival.pending == nil && island.phase == .completed && island.outcome == .notice)
        let one = BrowserManual.ArrivalSample(binding:source.binding,titleID:1)
        precondition(one != BrowserManual.ArrivalSample(binding:source.binding,titleID:2))
        print("Canva arrival rearm, late callbacks, title changes, app departure and Stop passed")
        _ = stage()
        driveHeard("Proxa open the link")
        precondition(pendingDriveLaunch == nil)
        _ = stage()
        driveHeard("Proxa open the link",resultSource:sample(.home))
        precondition(pendingDriveLaunch == nil)
        let early = stage()
        let savedWake = model.requireWake
        model.requireWake = false
        driveHeard("The weather looks lovely today")
        model.requireWake = savedWake
        precondition(pendingDriveLaunch?.id == early && pendingDriveLaunch?.requested == false)
        driveHeard("Proxa open the link",resultSource:source)
        driveHeard("Proxa open link",resultSource:source)
        precondition(model.continuous && driveTask != nil && pendingDriveLaunch?.requested == true)
        validate(early)
        driveHeard("Proxa open first link",resultSource:source)
        deliver(early)
        deliver(early)
        precondition(sent == [.posters] && pendingDriveLaunch == nil && driveTask != nil)
        let cancelled = stage(combined:true)
        validate(cancelled)
        driveHeard("Proxa stop")
        deliver(cancelled)
        precondition(!model.continuous && driveTask == nil && pendingDriveLaunch == nil)
        let old = stage(combined:true)
        validate(old)
        let next = stage(combined:true)
        validate(next)
        expireDriveLaunch(old)
        deliver(old)
        precondition(pendingDriveLaunch?.id == next)
        expireDriveLaunch(next)
        deliver(next)
        let switched = stage(combined:true)
        validate(switched)
        driveLaunchActivation(fake.origin)
        driveLaunchActivation(chrome)
        deliver(switched)
        let failed = stage(combined:true)
        validate(failed)
        deliver(failed,valid:false)
        deliver(failed)
        let replaced = stage(combined:true)
        validate(replaced)
        driveHeard("Proxa guide me through Chrome")
        deliver(replaced)
        precondition(sent == [.posters] && fake.attempts == 0 && pendingDriveLaunch == nil)
        print("Early Canva link, duplicate, Stop, stale, expiry, activation and validation checks passed")
    }

    func checkLaunchPlan() {
        checkDrivePairFlow()
        checkDriveFollowTiming()
        guard let target = LaunchTarget.resolve("TextEdit") else { preconditionFailure("Missing TextEdit") }
        let now = ProcessInfo.processInfo.systemUptime
        checkBrowserBoundary(target)
        let first = LaunchPlan(target:target,browser:nil,deadline:now+30,previousChrome:nil)
        reviewLaunch(first)
        let previous = island.request!.id
        approve(previous)
        pauseWork()
        let stale = island.queued!
        stop()
        stale()
        precondition(island.launchPlan == nil && island.queued == nil)
        reviewLaunch(first)
        approve(previous)
        precondition(island.phase == .approval)
        stop()
        model.practice = true
        run("chrome open new tab search Canva open link",pid:front)
        precondition(island.launchPlan == nil && island.request == nil && island.queued == nil)
        model.practice = false
        reviewLaunch(LaunchPlan(target:target,browser:nil,deadline:now-1,previousChrome:nil))
        precondition(island.launchPlan == nil && island.request == nil)
        stop()
        model.continuous = true
        for id in [nil,first.id] {
            model.continuous = true
            present(.working)
            island.launchPlan = id == nil ? nil : first
            let original = ticket
            expireDriveLookup(session:UUID(),planID:id)
            expireDriveLookup(session:original,planID:UUID())
            precondition(ticket == original && island.phase == .working)
            expireDriveLookup(session:original,planID:id)
            let replacement = ticket
            precondition(original != replacement && island.phase == .completed && driveTask != nil)
            expireDriveLookup(session:original,planID:id)
            precondition(ticket == replacement && !launchCurrent(first,session:original))
            stop()
            precondition(driveTask == nil && !model.continuous)
        }
        model.continuous = true
        // Exercise the actual post-launch transition without opening an app.
        let chrome = LaunchTarget.resolve("Chrome") ?? target
        checkBrowserGuideRun(chrome)
        model.continuous = true
        let opening = LaunchPlan(target:chrome,browser:nil,deadline:now+30,previousChrome:nil)
        island.launchPlan = opening
        island.phase = .working
        applicationDidChangeScreenParameters(Notification(name:NSApplication.didChangeScreenParametersNotification))
        precondition(model.continuous && island.launchPlan == opening)
        completeVerifiedLaunch(opening,app:.current)
        precondition(model.continuous && driveTask != nil && island.phase == .completed)
        precondition(island.launchPlan == nil && island.request == nil)
        stop()
        precondition(!model.continuous && driveTask == nil)
        model.continuous = true
        island.launchPlan = opening
        pendingDriveLaunch = DriveLaunch(id:opening.id,browser:nil,deadline:now+12)
        resumeAfterDispatch()
        precondition(driveTask != nil && pendingDriveLaunch?.id == opening.id && island.launchPlan == nil)
        stop()
        observeDriveLaunch(nil,plan:opening,limit:now+10)
        precondition(driveTask == nil && pendingDriveLaunch == nil && model.status == "Stopped")
        model.continuous = true
        launchError("Test verification timeout")
        precondition(model.continuous && driveTask != nil && island.launchPlan == nil)
        stop()
        model.continuous = true
        let priorTicket = ticket
        unresolvedLaunch("Missing application")
        precondition(ticket != priorTicket && model.continuous && driveTask != nil)
        precondition(island.phase == .completed && island.queued == nil && island.request == nil)
        stop()
        // Simulate an approved launch expiring while queued. Nothing may reach macOS.
        let expired = LaunchPlan(target:target,browser:nil,deadline:now-1,previousChrome:nil)
        model.continuous = true
        island.launchPlan = expired
        queueLaunch(expired)
        let delayed = island.queued!
        delayed()
        precondition(model.continuous && driveTask != nil && island.phase == .completed)
        precondition(island.launchPlan == nil && island.queued == nil && island.request == nil)
        stop()
        delayed()
        precondition(!model.continuous && driveTask == nil)
        if let origin = appWorkspace.active {
            let link = LaunchPlan(target:target,browser:.canva(.posters),deadline:now+30,previousChrome:origin)
            canvaFollowUp = link
            expireCanvaFollowUp(UUID())
            precondition(canvaFollowUp?.id == link.id)
            expireCanvaFollowUp(link.id)
            precondition(canvaFollowUp == nil)
            canvaFollowUp = link
            run("Open the link",pid:front)
            precondition(island.launchPlan == nil && island.request == nil && canvaFollowUp == nil)
            stop()
            canvaFollowUp = link
            stop()
            run("Open link",pid:front)
            precondition(island.launchPlan == nil && island.request == nil)
            stop()
        }
        if let chrome = LaunchTarget.resolve("Chrome") {
            for action in [BrowserCommand.youtube("ocean waves"), .news] {
                let plan = LaunchPlan(target:chrome,browser:action,deadline:now+30,previousChrome:nil)
                reviewLaunch(plan)
                precondition(island.request?.confirm == (action == .news ? "Open" : "Search"))
                precondition(island.request?.detail == action.detail && island.queued == nil)
                stop()
                precondition(island.launchPlan == nil && island.request == nil)
            }
            let search = LaunchPlan(target:chrome,browser:.searchCanva(.posters,follow:true),deadline:now+30,previousChrome:nil)
            reviewLaunch(search)
            precondition(island.request?.confirm == "Search" && search.progressLabel == "Step 1 of 2")
            let requestID = island.request!.id
            approve(requestID)
            pauseWork()
            let pending = island.queued!
            stop()
            pending()
            precondition(island.launchPlan == nil && island.request == nil && island.queued == nil)
        }
        print("App review, stale requests, pause, Stop, practice and expiry passed")
    }
}
