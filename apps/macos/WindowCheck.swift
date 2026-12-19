import Cocoa

@MainActor extension App {
    func sampleWindow() -> WindowNumbers {
        WindowNumbers(id:UUID(),pid:front,deadline:ProcessInfo.processInfo.systemUptime+15,
                      frames:[.zoom:CGRect(x:55,y:50,width:12,height:12),
                              .minimise:CGRect(x:35,y:50,width:12,height:12)])
    }

    /// Exercise the real approval and queue, without creating a desktop lease.
    func checkWindowNumbers() {
        let sample = sampleWindow()
        let screen = CGRect(x:0,y:0,width:800,height:600)
        let layout = WindowBadges.layout(sample,top:600,screens:[screen],avoid:[])!
        precondition(layout[.zoom]?.midY == 544 && layout[.minimise]?.midX == 41)
        precondition(WindowBadges.layout(sample,top:600,screens:[screen],avoid:[layout[.zoom]!]) == nil)
        precondition(WindowBadges.layout(sample,top:600,screens:[],avoid:[]) == nil)
        let other = WindowNumbers(id:UUID(),pid:front,deadline:sample.deadline,
                                  frames:[.zoom:CGRect(x:-100,y:-100,width:12,height:12)])
        let external = CGRect(x:-800,y:600,width:800,height:600)
        let badge = WindowBadges.layout(other,top:600,screens:[screen,external],avoid:[])?[.zoom]
        precondition(badge?.midX == -94 && badge?.midY == 694)
        let crowded = WindowNumbers(id:UUID(),pid:front,deadline:sample.deadline,
                                   frames:[.zoom:CGRect(x:48,y:50,width:12,height:12),.minimise:sample.frames[.minimise]!])
        precondition(WindowBadges.layout(crowded,top:600,screens:[screen],avoid:[]) == nil)
        model.practice = true
        run("show window controls",pid:front)
        precondition(island.windowNumbers == nil && island.request == nil)
        model.practice = false
        for choice in WindowChoice.allCases {
            let snapshot = sampleWindow()
            displayWindow(snapshot)
            let rejected = numberCapture(snapshot.id)
            rejected.execute("choose to")
            choose(.draft,id:snapshot.id)
            precondition(validNumbers(snapshot.id) && island.request == nil)
            let capture = numberCapture(snapshot.id)
            capture.execute("choose number " + String(choice.rawValue))
            guard let request = island.request, case let .window(bound,action) = request.action else {
                preconditionFailure("Missing window approval")
            }
            precondition(bound.id == snapshot.id && action == choice && island.numbersID == nil)
            capture.execute("choose two")
            precondition(island.request?.id == request.id && !island.canPause)
            approve(request.id)
            precondition(island.canPause && island.phase == .working)
            pauseWork()
            let late = island.queued!
            stop()
            late()
            approve(request.id)
            precondition(island.windowNumbers == nil && island.request == nil && island.queued == nil && !island.expanded)
        }
        for choice in WindowChoice.allCases {
            let named = sampleWindow()
            displayWindow(named)
            numberCapture(named.id).execute("Choose " + choice.title)
            guard case let .window(bound,selected) = island.request?.action else { preconditionFailure() }
            precondition(bound.id == named.id && choice == selected && island.queued == nil)
            stop()
        }
        displayWindow(other)
        numberCapture(other.id).execute("Choose minimise")
        precondition(island.request == nil && validNumbers(other.id))
        stop()
        displayWindow(sample)
        let expired = numberCapture(sample.id)
        island.numbersDeadline = 0
        expired.execute("choose one")
        precondition(island.request == nil)
        expired.execute("stop")
        precondition(island.windowNumbers == nil && !island.expanded)
        displayWindow(sampleWindow())
        numberCapture(island.numbersID!).execute("stop")
        precondition(island.windowNumbers == nil && !island.expanded)
        print("TextEdit number layout, approval, pause, stale work and Stop passed")
    }
}
