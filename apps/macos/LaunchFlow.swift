import Cocoa

struct LaunchPlan: Equatable {
    let id = UUID()
    let target: LaunchTarget
    let browser: BrowserCommand?
    let deadline: TimeInterval
    let previousChrome: AppIdentity?
    var progressLabel: String {
        if previousChrome != nil { return "Step 2 of 2" }
        if case .searchCanva(_,true) = browser { return "Step 1 of 2" }
        return "Checking app"
    }
    var title:String { browser?.title ?? "Open " + target.name }
    var detail:String { browser?.detail ?? target.url.path }
}

@MainActor extension App {
    func executeNavigation(_ action:ActionPolicy.Navigation) {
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
        case .browser(let browser): resolveLaunch("Chrome",review:false,browser:browser)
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

    func resolveLaunch(_ name:String, review:Bool, browser:BrowserCommand? = nil,
                       deadline:TimeInterval = ProcessInfo.processInfo.systemUptime + 90) {
        desktop.cancel()
        let session = ticket
        model.plan = browser?.title ?? "Open " + name
        guard browser == nil || review || model.continuous else { stop(); return }
        if review { present(.thinking) }
        let lookup = !review && model.continuous ? armDriveLookup(session:session) : nil
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let target = LaunchTarget.resolve(name)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ticket == session, self.island.phase == (review ? .thinking : .working),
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
                let plan = LaunchPlan(target:target,browser:browser,deadline:deadline,previousChrome:nil)
                // These editors have no pinned publisher team yet. Review the exact path.
                let needsReview = [EditorApp.resolve, .finalCut, .iMovie].contains { $0.matches(bundle:target.bundle) }
                if review || needsReview { self.reviewLaunch(plan) }
                else {
                    self.island.launchPlan = plan
                    self.dispatchLaunch(plan,session:session)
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
        let id = plan.id
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,plan.deadline-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, self.island.launchPlan?.id == id else { return }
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
                    self.dispatchLaunch(plan,session:session)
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
        if let previous = plan.previousChrome, appWorkspace.active != previous {
            launchError("Chrome changed. Ask to open Canva again.")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let limit = min(plan.deadline,ProcessInfo.processInfo.systemUptime + 12)
        let direct = model.continuous
        let callback: @Sendable (NSRunningApplication?,Error?) -> Void = { [weak self] app,error in
            DispatchQueue.main.async {
                guard let self else { return }
                if direct {
                    self.observeDriveLaunch(error == nil ? app : nil,plan:plan,limit:limit)
                    return
                }
                guard self.launchCurrent(plan,session:session) else { return }
                guard error == nil, let app else {
                    self.launchError("macOS couldn’t open " + plan.target.name + ".")
                    return
                }
                self.verifyLaunch(app,plan:plan,session:session,limit:limit)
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
        advanceMatchingGuide(plan)
        guard case .searchCanva(let page,_) = plan.browser,
              let identity = MacWorkspace.identity(app), identity == appWorkspace.active,
              pendingDriveLaunch?.acceptsActivation(identity) == true else {
            pendingDriveLaunch = nil
            return
        }
        if pendingDriveLaunch?.requested != true {
            pendingDriveLaunch = nil
            canvaFollowUp = LaunchPlan(target:plan.target,browser:.canva(page),
                deadline:min(plan.deadline,ProcessInfo.processInfo.systemUptime+30),previousChrome:identity)
            return
        }
        // The initial speech session has already ended. Validate independently
        // without cancelling the new listener or dispatching the search again.
        canvaFollowUp = nil
        guard pendingDriveLaunch?.beginValidation(id:plan.id,chrome:identity,
                                                   now:ProcessInfo.processInfo.systemUptime) == true else {
            pendingDriveLaunch = nil
            return
        }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let valid = plan.target.valid()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.finishDriveLink(id:plan.id,valid:valid) { page in
                    NSWorkspace.shared.open([BrowserCommand.canva(page).destination],withApplicationAt:plan.target.url,
                                            configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
                }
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
        completeVerifiedLaunch(plan,app:app)
    }

    private func completeVerifiedLaunch(_ plan:LaunchPlan,app:NSRunningApplication) {
        island.launchPlan = nil
        note(.opened)
        if case .searchCanva(let page,let follow) = plan.browser {
            guard let identity = MacWorkspace.identity(app), identity == appWorkspace.active else {
                launchError("Check Chrome before continuing.")
                return
            }
            let deadline = follow ? plan.deadline : min(plan.deadline,ProcessInfo.processInfo.systemUptime+30)
            let link = LaunchPlan(target:plan.target,browser:.canva(page),deadline:deadline,previousChrome:identity)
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
        let early = stage()
        let savedWake = model.requireWake
        model.requireWake = false
        driveHeard("The weather looks lovely today")
        model.requireWake = savedWake
        precondition(pendingDriveLaunch?.id == early && pendingDriveLaunch?.requested == false)
        driveHeard("Proxa open the link")
        driveHeard("Proxa open link")
        precondition(model.continuous && driveTask != nil && pendingDriveLaunch?.requested == true)
        validate(early)
        driveHeard("Proxa open first link")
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
