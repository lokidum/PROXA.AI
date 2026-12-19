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
    func resolveLaunch(_ name:String, review:Bool, browser:BrowserCommand? = nil,
                       deadline:TimeInterval = ProcessInfo.processInfo.systemUptime + 90) {
        desktop.cancel()
        let session = ticket
        model.plan = browser?.title ?? "Open " + name
        guard browser == nil || review else { stop(); return }
        if review { present(.thinking) }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let target = LaunchTarget.resolve(name)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.ticket == session, self.island.phase == (review ? .thinking : .working),
                      !self.model.practice, !self.model.guided else { return }
                guard ProcessInfo.processInfo.systemUptime < deadline else { self.expireRequest(); return }
                guard let target else {
                    self.launchError("Can’t verify " + name + ". Check the app name and installation.")
                    return
                }
                let plan = LaunchPlan(target:target,browser:browser,deadline:deadline,previousChrome:nil)
                if review { self.reviewLaunch(plan) }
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
            self.expireRequest()
        }
    }

    func queueLaunch(_ plan:LaunchPlan) {
        let session = ticket
        guard island.launchPlan == plan else { stop(); return }
        island.queued = { [weak self] in
            guard let self, self.launchCurrent(plan,session:session) else { return }
            self.island.progress = plan.previousChrome == nil ? 0.35 : 0.8
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let valid = plan.target.valid()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.launchCurrent(plan,session:session) else { return }
                    guard valid else { self.launchError("The app changed. Try again."); return }
                    self.dispatchLaunch(plan,session:session)
                }
            }
        }
        island.progress = plan.previousChrome == nil ? 0.12 : 0.6
        present(.working)
        schedule(delay:0.55)
    }

    private func launchCurrent(_ plan:LaunchPlan,session:UUID) -> Bool {
        ticket == session && island.launchPlan?.id == plan.id && island.phase == .working &&
            !island.paused && !model.active && !model.guided && !model.practice &&
            ProcessInfo.processInfo.systemUptime < plan.deadline
    }

    private func launchError(_ message:String) {
        endDrive()
        guideAfterLaunch = false
        island.launchPlan = nil
        island.queued = nil
        report(message)
        present(.idle,page:.inspector)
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
        let callback: @Sendable (NSRunningApplication?,Error?) -> Void = { [weak self] app,error in
            DispatchQueue.main.async {
                guard let self, self.launchCurrent(plan,session:session) else { return }
                guard error == nil, let app else {
                    self.launchError("macOS couldn’t open " + plan.target.name + ".")
                    return
                }
                self.verifyLaunch(app,plan:plan,session:session,limit:limit)
            }
        }
        // One request per approval. A missing callback never causes a retry.
        if let browser = plan.browser {
            NSWorkspace.shared.open([browser.destination],withApplicationAt:plan.target.url,
                                    configuration:configuration,completionHandler:callback)
        } else {
            NSWorkspace.shared.openApplication(at:plan.target.url,configuration:configuration,completionHandler:callback)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,limit-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, self.launchCurrent(plan,session:session) else { return }
            self.launchError("Could not verify " + plan.target.name + ". Check the app.")
        }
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
        island.launchPlan = nil
        note(.opened)
        if case .searchCanva(let page,let follow) = plan.browser {
            guard let identity = MacWorkspace.identity(app), identity == appWorkspace.active else {
                launchError("Check Chrome before continuing.")
                return
            }
            let deadline = follow ? plan.deadline : min(plan.deadline,ProcessInfo.processInfo.systemUptime+30)
            let link = LaunchPlan(target:plan.target,browser:.canva(page),deadline:deadline,previousChrome:identity)
            if follow { reviewLaunch(link); return }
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
        finish(result)
    }

    func checkLaunchPlan() {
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
