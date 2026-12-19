import Cocoa

@MainActor extension App {
    func checkAppRoute() {
        let original = appWorkspace
        let fake = SampleWorkspace()
        appWorkspace = fake
        defer { stop(); appWorkspace = original }
        let finder = fake.candidates[0]
        let command = "Switch to Preview then Finder"
        func begin() -> UUID {
            fake.active = finder
            run(command,pid:finder.pid)
            precondition(island.routeStep == 0 && island.request?.title == "Switch to Preview?")
            return island.request!.id
        }
        func dispatch(_ request:UUID) -> () -> Void {
            approve(request)
            precondition(island.canPause && island.phase == .working)
            let work = island.queued!
            island.queued = nil
            work()
            return work
        }
        model.practice = true
        run(command,pid:finder.pid)
        precondition(island.request == nil && island.route == nil)
        model.practice = false
        fake.active = finder
        run("switch to Preview then Calculator",pid:finder.pid)
        precondition(island.request == nil && island.route == nil && fake.attempts == 0)
        run("Switch to Preview",pid:finder.pid,fromVoice:true)
        precondition(island.request?.title == "Switch to Preview?" && island.queued == nil)
        stop()
        model.input = "Switch to Preview"
        model.recovered = true
        submit()
        precondition(island.queued == nil && fake.attempts == 0)
        stop()
        run("Switch to Calculator",pid:finder.pid,fromVoice:true)
        precondition(island.request == nil && island.queued == nil && fake.attempts == 0)
        let request = begin()
        let routeID = island.route!.id
        let deadline = island.deadline
        let old = dispatch(request)
        precondition(island.routeStep == 1 && island.request?.title == "Switch to Finder?")
        precondition(island.deadline == deadline && island.queued == nil && fake.attempts == 1)
        old()
        approve(request)
        precondition(island.phase == .approval && fake.attempts == 1)
        stop()
        precondition(fake.active?.name == "Preview" && island.route == nil)
        _ = dispatch(begin())
        expireRoute(routeID)
        approve(island.request!.id)
        pauseWork()
        let paused = island.queued!
        expireRoute(island.route!.id)
        paused()
        precondition(island.route == nil && fake.attempts == 2 && island.queued == nil)
        _ = dispatch(begin())
        let second = island.request!.id
        fake.candidates[0] = AppIdentity(pid:finder.pid,path:finder.path,bundle:finder.bundle,launched:.now)
        _ = dispatch(second)
        precondition(fake.attempts == 3 && island.route == nil && fake.active?.name == "Preview")
        fake.candidates[0] = finder
        fake.delayed = true
        _ = dispatch(begin())
        let session = ticket, first = island.apps!.id
        stop()
        fake.active = fake.candidates[3]
        verifySwitch(session:session,id:first,until:.infinity)
        precondition(island.route == nil && island.request == nil)
        fake.delayed = false
        _ = dispatch(begin())
        _ = dispatch(island.request!.id)
        precondition(fake.active == finder && fake.attempts == 6 && island.route == nil)
        precondition(island.phase == .completed && island.result == "2 switches verified")
        print("Ordered app switches, distinct approvals, paused expiry, replacement, Stop and return passed")
    }
}
