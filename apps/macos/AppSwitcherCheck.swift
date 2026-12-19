import Cocoa

@MainActor final class SampleWorkspace: AppWorkspace {
    let origin = AppIdentity(pid:500,path:"/Applications/Example.app",bundle:"example",launched:.distantPast)
    var active: AppIdentity?
    var candidates: [AppIdentity] = []
    var accepts = true
    var delayed = false
    var attempts = 0

    init() {
        active = origin
        for (name,bundle) in [("Finder","finder"),("Maps","Maps"),("Notes","Notes"),("Preview","Preview"),("Safari","Safari"),("TextEdit","TextEdit")] {
            candidates.append(AppIdentity(pid:pid_t(501+candidates.count),path:AppIdentity.systemPath(name),
                                          bundle:"com.apple."+bundle,launched:.distantPast))
        }
    }
    func activate(_ destination:AppIdentity,from origin:AppIdentity,before deadline:TimeInterval) -> Bool {
        guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
        attempts += 1
        if accepts && !delayed { active = destination }
        return accepts
    }
}

@MainActor extension App {
    func checkAppSwitcher() {
        let start = MacWorkspace.processStart(getpid())
        precondition(start != nil && start == MacWorkspace.processStart(getpid()))
        precondition(MacWorkspace.processStart(0) == nil && MacWorkspace.processStart(-1) == nil)
        for height in [948,949] {
            let area = CGRect(x:-1512,y:0,width:1512,height:height)
            for expanded in [false,true] {
                let frame = Self.railFrame(in:area,expanded:expanded)
                precondition(frame.height == (expanded ? 356 : 70) && frame.width == 70)
                precondition(frame.integral == frame && abs(frame.midY-area.midY) <= 0.5)
            }
        }
        let original = appWorkspace
        let fake = SampleWorkspace()
        appWorkspace = fake
        defer { stop(); appWorkspace = original }
        let pid = fake.origin.pid
        func open() -> UUID {
            fake.active = fake.origin
            run("show running apps",pid:pid)
            return island.apps!.id
        }
        func approved() -> () -> Void {
            let id = open()
            numberCapture(id).execute("Choose Finder")
            let request = island.request!
            precondition(island.numbersID == nil && island.phase == .approval)
            approve(request.id)
            precondition(island.phase == .working && island.canPause)
            let work = island.queued!
            island.queued = nil
            return work
        }
        model.practice = true
        run("scan running apps",pid:pid)
        precondition(island.apps == nil && island.request == nil)
        model.practice = false
        let first = open()
        choose(.draft,id:first)
        numberCapture(first).execute("open Safari")
        precondition(validNumbers(first) && island.request == nil)
        numberCapture(first).execute("choose two")
        precondition(island.request?.title == "Switch to Maps?")
        let stale = island.request!.id
        stop()
        let second = open()
        chooseApp(0,id:first)
        precondition(validNumbers(second))
        chooseApp(1,id:second)
        approve(stale)
        precondition(island.phase == .approval)
        approve(island.request!.id)
        pauseWork()
        let late = island.queued!
        late()
        precondition(island.paused && fake.attempts == 0)
        stop()
        late()
        precondition(island.apps == nil && fake.attempts == 0)
        run("scan running apps",pid:pid)
        let scan = island.apps!
        precondition(island.scan?.target == .app(0))
        for index in scan.choices.indices {
            precondition(island.scan?.target == .app(index))
            island.scan?.advance()
        }
        precondition(island.scan?.target == .exit)
        island.scan?.advance()
        pickSwitch(.app(1),id:scan.id)
        precondition(island.request == nil)
        pickSwitch(.app(0),id:scan.id)
        precondition(island.request?.title == "Switch to Finder?" && island.scan == nil)
        stop()
        let missing = approved()
        let finder = fake.candidates.removeFirst()
        missing()
        precondition(fake.attempts == 0 && island.apps == nil)
        fake.candidates.insert(finder,at:0)
        let switched = approved()
        fake.active = fake.candidates.last
        switched()
        precondition(fake.attempts == 0 && island.apps == nil)
        fake.accepts = false
        approved()()
        precondition(fake.attempts == 1 && island.phase == .idle)
        fake.accepts = true
        fake.delayed = true
        approved()()
        let old = ticket, oldID = island.apps!.id
        stop()
        fake.active = finder
        verifySwitch(session:old,id:oldID,until:.infinity)
        precondition(island.phase == .idle && island.destination == nil)
        approved()()
        verifySwitch(session:ticket,id:island.apps!.id,until:0)
        precondition(island.phase == .idle && island.apps == nil)
        fake.delayed = false
        let once = approved()
        once()
        once()
        precondition(fake.attempts == 4 && island.phase == .completed && island.result == "Finder is in front")
        print("Running apps, scan, approval, pause, stale choices, focus, verification and Stop passed")
    }
}
