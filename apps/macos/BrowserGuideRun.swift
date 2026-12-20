import AppKit

/// Only an active lesson may inspect the result of an ordinary web search.
/// The workspace callback holds an ID, never the user's query.
@MainActor final class BrowserGuideRun {
    let id = UUID()
    let plan: LaunchPlan
    let command: BrowserCommand
    let revision: UUID
    let drive: Bool
    let deadline: TimeInterval
    private(set) var chrome: AppIdentity?
    private(set) var accepted = false
    var timeout: Task<Void,Never>?
    var observation: Task<Void,Never>?

    static func matches(_ browser:BrowserCommand?,model:ConsoleState) -> Bool {
        guard model.driveStep == 0 else { return false }
        switch (model.driveTopic,browser) {
        case ("chrome",.search), ("youtube",.youtube), ("news",.news): return true
        default: return false
        }
    }

    init?(plan:LaunchPlan, model:ConsoleState, now:TimeInterval) {
        guard let command = plan.browser, Self.matches(plan.browser,model:model), now < plan.deadline else { return nil }
        self.plan = plan
        self.command = command
        revision = model.guideRevision
        drive = model.continuous
        deadline = min(plan.deadline,now + 8)
    }

    func current(_ model:ConsoleState,now:TimeInterval) -> Bool {
        now < deadline && model.continuous == drive && model.guideRevision == revision &&
        !model.practice && !model.guided && !model.meetingLive && !model.checking && !model.recovered
    }

    func pin(_ active:AppIdentity?) -> Bool {
        guard let active, active.bundle == "com.google.Chrome",
              active.path == "/Applications/Google Chrome.app",
              chrome == nil || chrome == active else { return false }
        chrome = active
        return true
    }

    func accept(_ app:AppIdentity) -> Bool {
        guard !accepted, pin(app) else { return false }
        accepted = true
        return true
    }

    func cancel() {
        timeout?.cancel()
        observation?.cancel()
        timeout = nil
        observation = nil
    }
}

@MainActor extension App {
    // Text entered in a search field is data, even if it sounds like a command.
    func reviewGuideQuery(_ terms:String,topic:DrivePanel.Topic) {
        guard island.page == .drive, model.driveTopic == topic.rawValue, model.driveStep == 0,
              !model.mode.teaching, !model.practice, !model.guided, !model.meetingLive,
              island.request == nil, !model.checking, !model.recovered,
              let command = topic.literalSearch(terms) else { return }
        guideAfterLaunch = true
        endDrive()
        resetIsland()
        desktop.cancel()
        voice.cancel()
        ticket = UUID()
        canvaFollowUp = nil
        model.heard = command.title
        resolveLaunch("Chrome",review:true,browser:command)
    }

    func sendGuideSearch(_ plan:LaunchPlan) -> Bool {
        guard guideAfterLaunch || model.continuous,
              let run = BrowserGuideRun(plan:plan,model:model,now:ProcessInfo.processInfo.systemUptime) else { return false }
        let id = run.id
        let delay = max(0,run.deadline - ProcessInfo.processInfo.systemUptime)
        island.launchPlan = nil
        browserGuide = run
        run.timeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(delay)) } catch { return }
            self?.endBrowserGuide(id)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([run.command.destination],withApplicationAt:plan.target.url,
                                configuration:configuration) { [weak self] app,error in
            DispatchQueue.main.async {
                guard let self, let run = self.browserGuide, run.id == id, !run.accepted else { return }
                guard error == nil, let app, run.plan.target.matches(app),
                      let chrome = MacWorkspace.identity(app), run.accept(chrome) else {
                    self.endBrowserGuide(id)
                    return
                }
                run.observation = Task { [weak self] in
                    guard let self else { return }
                    let evidence = await self.guideEvidence(run,chrome:chrome)
                    guard !Task.isCancelled else { return }
                    self.endBrowserGuide(id,evidence:evidence)
                }
            }
        }
        if run.drive { finish("Request sent to Chrome") }
        return true
    }

    private func readingGuide(_ run:BrowserGuideRun) -> Bool {
        browserGuide === run && run.current(model,now:ProcessInfo.processInfo.systemUptime) &&
        !island.paused && !island.exclusive && island.request == nil && AXIsProcessTrusted()
    }

    private func guideEvidence(_ run:BrowserGuideRun,chrome:AppIdentity) async -> BrowserManual.ArrivalSample? {
        var pinned: BrowserManual.ChromeOnset?
        var screen: ScreenBinding?
        var first: BrowserManual.ArrivalSample?
        for attempt in 0..<30 {
            if attempt > 0 {
                do { try await Task.sleep(for:.milliseconds(200)) } catch { return nil }
            }
            guard !Task.isCancelled, readingGuide(run) else { return nil }
            guard appWorkspace.active == chrome else {
                if screen != nil { return nil }
                continue
            }
            let pid = chrome.pid
            if screen == nil, let window = LearningScreen.frontWindowSnapshot(pid) {
                screen = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),
                                       pointer:pointerPoint,visible:model.pointerVisible)
            }
            guard let screen, screen.isCurrent(for:pid) else { return nil }
            guard let onset = BrowserManual.chromeOnset(pid:pid) else {
                if pinned != nil { return nil }
                continue
            }
            if let pinned {
                guard pinned.window == onset.window, pinned.area == onset.area, pinned.focus == onset.focus else { return nil }
            } else {
                if onset.area == run.plan.previousArea { continue }
                pinned = onset
            }
            let sample = await BrowserManual.guideArrival(pid:pid,onset:onset,command:run.command)
            guard !Task.isCancelled, readingGuide(run), appWorkspace.active == chrome,
                  screen.isCurrent(for:pid) else { return nil }
            guard let sample else {
                if first != nil { return nil }
                continue
            }
            guard BrowserManual.resultStillCurrent(pid:pid,binding:sample.binding) else { return nil }
            if let first { return first == sample ? sample : nil }
            first = sample
        }
        return nil
    }

    func endBrowserGuide(_ id:UUID,evidence:BrowserManual.ArrivalSample? = nil) {
        guard let run = browserGuide, run.id == id else { return }
        let verified = evidence != nil && run.accepted && readingGuide(run) && appWorkspace.active == run.chrome
        browserGuide = nil
        guard model.guideRevision == run.revision, model.continuous == run.drive, !island.exclusive, !island.paused, island.request == nil else { return }
        let message: String
        if verified {
            message = run.command == .news ? "Headlines visible" : "Search results visible"
            note(.opened)
            advanceMatchingGuide(run.plan,searchEvidence:evidence)
        } else {
            message = AXIsProcessTrusted() ? "Check Chrome. Say Next when you’re ready." : "Allow Accessibility to check Chrome."
        }
        if run.drive {
            if verified { bubble.showObservedChange(message) }
            else { bubble.showRetryCue(message) }
        } else {
            report(message)
            finish(message,outcome:verified ? .verified : .notice)
        }
    }
}

@MainActor extension App {
    func checkBrowserGuideRun(_ target:LaunchTarget) {
        let chrome = AppIdentity(pid:77,path:"/Applications/Google Chrome.app",bundle:"com.google.Chrome",launched:.distantPast)
        let other = AppIdentity(pid:78,path:chrome.path,bundle:chrome.bundle,launched:.distantPast)
        let literal = "Canva then open link"
        precondition(DrivePanel.Topic.chrome.literalSearch(literal) == .search(literal))
        precondition(DrivePanel.Topic.youtube.literalSearch(literal) == .youtube(literal))
        precondition(DrivePanel.Topic.chrome.literalSearch("two\nlines") == nil)
        precondition(DrivePanel.Topic.news.literalSearch("ignored") == nil)
        let cases: [(String,BrowserCommand)] = [("chrome",.search("C++ basics")),("youtube",.youtube("waves")),("news",.news)]
        for (topic,command) in cases {
            stop()
            model.continuous = true
            model.driveTopic = topic
            let plan = LaunchPlan(target:target,browser:command,deadline:30,previousChrome:nil)
            advanceMatchingGuide(plan)
            precondition(model.driveStep == 0)
            let run = BrowserGuideRun(plan:plan,model:model,now:1)!
            browserGuide = run
            prepareWordingCapture()
            precondition(browserGuide === run && run.current(model,now:8) && !run.current(model,now:9))
            precondition(run.pin(chrome) && run.accept(chrome) && !run.accept(chrome) && !run.pin(other))
            endBrowserGuide(UUID())
            precondition(browserGuide === run)
            model.driveStep = 1
            model.driveStep = 0
            precondition(!run.current(model,now:2))
            let task = Task<Void,Never> {}
            run.observation = task
            driveLaunchActivation(other)
            precondition(browserGuide == nil && task.isCancelled && model.driveStep == 0)
            browserGuide = BrowserGuideRun(plan:plan,model:model,now:1)
            let timeout = Task<Void,Never> {}
            browserGuide?.timeout = timeout
            stop()
            precondition(browserGuide == nil && timeout.isCancelled)
        }
        print("Browser guide evidence gate, passive rearm, revision, activation, expiry and Stop passed")
    }
}
