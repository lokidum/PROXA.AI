import AppKit

@MainActor extension App {
    func checkBrowserBoundary(_ target: LaunchTarget) {
        let chrome = AppIdentity(pid: 5010, path: "/Applications/Google Chrome.app",
                                 bundle: "com.google.Chrome", launched: .distantPast)
        let deadline = ProcessInfo.processInfo.systemUptime + 60
        let search = LaunchPlan(target: target, browser: .searchCanva(.posters, follow: true),
                                deadline: deadline, previousChrome: nil)
        let follow = LaunchPlan(target: target, browser: .canva(.posters),
                                deadline: deadline, previousChrome: chrome)
        let direct = LaunchPlan(target: target, browser: .canva(.posters),
                                deadline: deadline, previousChrome: nil)
        let plain = LaunchPlan(target: target, browser: nil, deadline: deadline, previousChrome: nil)
        for space in [true, false] {
            let change: () -> Void = {
                if space {
                    self.pointSpaceChanged(Notification(name: NSWorkspace.activeSpaceDidChangeNotification))
                } else {
                    self.applicationDidChangeScreenParameters(Notification(name: NSApplication.didChangeScreenParametersNotification))
                }
            }
            stop()
            guideAfterLaunch = true
            model.driveTopic = "chrome"
            model.driveStep = 0
            let lookup = ticket
            speechBrowserScreen = browserScreen
            resolveLaunch("Chrome",review:true,browser:.search("coastal walks"))
            precondition(screenLookupTicket == lookup)
            change()
            precondition(screenLookupTicket == nil && ticket != lookup && !guideAfterLaunch)
            resolveLaunch("Chrome",review:true,browser:search.browser,spoken:true)
            precondition(island.phase == .completed && screenLookupTicket == nil && island.launchPlan == nil)
            stop()
            model.driveTopic = ""
            model.continuous = true
            island.phase = .listening
            bubble.showObservedChange("Search results visible")
            change()
            precondition(!bubble.verified && bubble.retryCue == nil)
            bubble.confirm()
            change()
            precondition(bubble.verified)
            bubble.clearConfirmation()
            let original = ticket
            canvaFollowUp = follow
            spokenCanvaPlan = follow.id
            pendingDriveLaunch = DriveLaunch(id: search.id, browser: search.browser, deadline: deadline)
            let worker = Task<Void, Never> {}
            driveHitTask = worker
            change()
            precondition(worker.isCancelled && driveHitTask == nil && pendingDriveLaunch == nil)
            precondition(canvaFollowUp == nil && spokenCanvaPlan == nil)
            precondition(model.continuous && ticket == original && island.phase == .listening)

            pendingDriveLaunch = DriveLaunch(id: plain.id, browser: nil, deadline: deadline)
            change()
            precondition(pendingDriveLaunch?.id == plain.id && ticket == original)
            stop()
            for plan in [plain, direct] {
                island.launchPlan = plan
                island.phase = .working
                let before = ticket
                change()
                precondition(island.launchPlan == plan && ticket == before)
                stop()
            }
            for plan in [search, follow] {
                let request = Island.Request(action: .launchPlan(plan), title: plan.title,
                                             detail: plan.detail, symbol: "magnifyingglass", confirm: "Open")
                island.launchPlan = plan
                island.request = request
                island.phase = .approval
                island.deadline = deadline
                guideAfterLaunch = true
                let before = ticket
                change()
                precondition(ticket != before && island.launchPlan == nil && island.request == nil && !guideAfterLaunch)
                approve(request.id)
                precondition(island.queued == nil)
                stop()

                island.launchPlan = plan
                island.request = request
                island.phase = .approval
                island.deadline = deadline
                approve(request.id)
                pauseWork()
                precondition(island.paused)
                let stale = island.queued!
                let hit = Task<Void, Never> {}
                launchHitTask = hit
                let queued = ticket
                change()
                precondition(ticket != queued && island.launchPlan == nil && island.queued == nil && hit.isCancelled && !island.paused)
                stale()
                precondition(island.launchPlan == nil && island.queued == nil && pendingDriveLaunch == nil)
                stop()
            }
        }
        print("Space and display changes revoke Canva searches, reviews and queued links while preserving Drive and unrelated launches")
    }
}
