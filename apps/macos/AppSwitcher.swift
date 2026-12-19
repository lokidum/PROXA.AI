import Cocoa

@MainActor protocol AppWorkspace {
    var active: AppIdentity? { get }
    var candidates: [AppIdentity] { get }
    func activate(_ destination: AppIdentity, from origin: AppIdentity, before deadline:TimeInterval) -> Bool
}

@MainActor struct MacWorkspace: AppWorkspace {
    // Login processes such as Finder may have no NSRunningApplication launch date.
    // Keep the process birth time requirement even for those apps.
    static func processStart(_ pid:pid_t) -> Date? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size) == size,
              info.pbi_pid == UInt32(pid), info.pbi_start_tvsec > 0,
              info.pbi_start_tvusec < 1_000_000 else { return nil }
        return Date(timeIntervalSince1970:Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec)/1_000_000)
    }

    static func identity(_ app: NSRunningApplication) -> AppIdentity? {
        guard !app.isTerminated, let path = app.bundleURL?.path, let bundle = app.bundleIdentifier,
              let date = app.launchDate ?? processStart(app.processIdentifier), !app.isTerminated else { return nil }
        return AppIdentity(pid:app.processIdentifier,path:path,bundle:bundle,launched:date)
    }

    var active: AppIdentity? { NSWorkspace.shared.frontmostApplication.flatMap(Self.identity) }
    var candidates: [AppIdentity] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.isFinishedLaunching
        }.compactMap(Self.identity)
    }

    func activate(_ destination: AppIdentity, from origin: AppIdentity, before deadline:TimeInterval) -> Bool {
        guard destination.name != nil, let app = NSRunningApplication(processIdentifier:destination.pid),
              app.activationPolicy == .regular, app.isFinishedLaunching,
              Self.identity(app) == destination, active == origin,
              ProcessInfo.processInfo.systemUptime < deadline else { return false }
        return app.activate(options:[])
    }
}

@MainActor extension App {
    @objc func openRunningApps() { startAppMenu(scanning:false) }
    @objc func scanRunningApps() { startAppMenu(scanning:true) }

    private func startAppMenu(scanning:Bool) {
        guard !model.active, !model.checking, !model.recovered, !model.practice, !model.guided,
              island.imageImport == nil, island.phase == .idle, island.numbersID == nil else { return }
        run(scanning ? "scan running apps" : "show running apps",pid:front)
    }

    func showRunningApps(pid:pid_t,scanning:Bool) {
        desktop.cancel()
        guard let origin = appWorkspace.active, origin.pid == pid else {
            report("The front app changed. Try again.")
            return
        }
        let deadline = ProcessInfo.processInfo.systemUptime + (scanning ? 120 : 60)
        guard let apps = RunningApps(origin:origin,candidates:appWorkspace.candidates,deadline:deadline) else {
            report("No other supported apps are running.")
            return
        }
        island.apps = apps
        island.numbersID = apps.id
        island.numbersDeadline = deadline - 2
        if scanning { island.scan = SwitchScan(apps:apps,speed:scanSpeed) }
        report("Choose a running app")
        present(.idle,page:.numbers)
        panel.makeKeyAndOrderFront(nil)
        if scanning { scheduleScan(apps.id) }
        let id = apps.id
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,deadline-2-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, self.island.apps?.id == id, self.island.destination == nil else { return }
            self.appSwitchError("App choices expired. Try again.")
        }
    }

    func startRoute(_ names:[String],pid:pid_t) {
        desktop.cancel()
        model.heard = ""
        let deadline = ProcessInfo.processInfo.systemUptime + 120
        guard let origin = appWorkspace.active, origin.pid == pid,
              let route = AppRoute(names:names,origin:origin,candidates:appWorkspace.candidates,deadline:deadline) else {
            appSwitchError("Use running apps and start with a different app. Nothing switched.")
            return
        }
        island.route = route
        let routeID = route.id
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,deadline-2-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            self?.expireRoute(routeID)
        }
        reviewRoute(route,step:0)
    }

    func expireRoute(_ id:UUID) {
        guard island.route?.id == id, island.destination == nil else { return }
        appSwitchError("Switch sequence expired.")
    }

    private func reviewRoute(_ route:AppRoute,step:Int) {
        guard island.route?.id == route.id, route.legs.indices.contains(step) else { return }
        let leg = route.legs[step]
        island.routeStep = step
        island.apps = leg.apps
        guard canSwitch(leg.apps,leg.index) else {
            appSwitchError("An app changed or the sequence expired.")
            return
        }
        model.plan = "Switch to " + route.names[step]
        ask(.init(action:.switchApp(leg.apps,leg.index),title:model.plan + "?",
                  detail:route.names.joined(separator:" → "),symbol:"macwindow.on.rectangle",confirm:"Switch"))
    }

    private func switchProgress(_ fraction:Double) -> Double {
        guard let route = island.route else { return fraction }
        return (Double(island.routeStep)+fraction)/Double(route.names.count)
    }

    private func appSwitchError(_ message:String) {
        let completed = island.routeStep
        stop()
        report(completed > 0 ? "Verified \(completed). " + message : message)
        present(.idle,page:.inspector)
    }

    private func canSwitch(_ apps:RunningApps,_ index:Int) -> Bool {
        guard island.apps?.id == apps.id, !model.practice, !model.checking, !model.guided,
              let active = appWorkspace.active else { return false }
        let candidates = appWorkspace.candidates
        let now = ProcessInfo.processInfo.systemUptime
        return now < apps.deadline - 2 && apps.valid(index,front:active,candidates:candidates,now:now)
    }

    func chooseApp(_ index:Int,id:UUID) {
        guard validNumbers(id), let apps = island.apps, apps.id == id,
              apps.choices.indices.contains(index), let name = apps.choices[index].name else { return }
        guard canSwitch(apps,index) else { appSwitchError("App changed. Show running apps again."); return }
        endNumbers()
        island.apps = apps
        model.heard = ""
        model.plan = "Switch to " + name
        ask(.init(action:.switchApp(apps,index),title:"Switch to " + name + "?",
                  detail:"Bring the running app to the front.",symbol:"macwindow.on.rectangle",confirm:"Switch"))
    }

    func queueApp(_ apps:RunningApps,index:Int) {
        let session = ticket
        island.queued = { [weak self] in
            guard let self, self.ticket == session, self.island.apps?.id == apps.id,
                  self.island.phase == .working, !self.island.paused, self.island.destination == nil else { return }
            guard self.canSwitch(apps,index), !self.model.active else {
                self.appSwitchError("App changed. Show running apps again.")
                return
            }
            let target = apps.choices[index]
            self.island.destination = target
            self.island.progress = self.switchProgress(0.67)
            let limit = min(apps.deadline,ProcessInfo.processInfo.systemUptime + 1.8)
            let accepted = self.appWorkspace.activate(target,from:apps.origin,before:apps.deadline - 2)
            guard self.ticket == session, self.island.apps?.id == apps.id else { return }
            guard accepted else { self.appSwitchError("Could not switch apps."); return }
            self.verifySwitch(session:session,id:apps.id,until:limit)
        }
        island.progress = switchProgress(0.33)
        present(.working)
        schedule()
    }

    func verifySwitch(session:UUID,id:UUID,until limit:TimeInterval) {
        guard session == ticket, let apps = island.apps, apps.id == id, island.phase == .working,
              let target = island.destination, let name = target.name else { return }
        let active = appWorkspace.active
        guard ProcessInfo.processInfo.systemUptime < limit else {
            appSwitchError("Could not verify the switch. Check the front app.")
            return
        }
        if active == target {
            island.apps = nil
            island.destination = nil
            report(name + " is in front")
            note(.opened)
            if let route = island.route {
                let next = island.routeStep + 1
                if next < route.legs.count {
                    reviewRoute(route,step:next)
                    return
                }
                island.route = nil
                island.routeStep = 0
                finish("\(next) switches verified",outcome:.verified)
            } else { finish(name + " is in front",outcome:.verified) }
        } else if active == apps.origin || active == nil {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak self] in
                self?.verifySwitch(session:session,id:id,until:limit)
            }
        } else { appSwitchError("Another app came forward.") }
    }
}
