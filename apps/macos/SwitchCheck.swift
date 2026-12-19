import Cocoa
import Carbon

@MainActor extension App {
    func checkScan() {
        func space(_ type:NSEvent.EventType = .keyDown,_ flags:NSEvent.ModifierFlags = [],repeatKey:Bool = false) -> NSEvent {
            NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                             windowNumber:panel.windowNumber,context:nil,characters:" ",charactersIgnoringModifiers:" ",
                             isARepeat:repeatKey,keyCode:UInt16(kVK_Space))!
        }
        let before = model.input
        precondition(!handleSwitch(space()))
        let previousPress = space()
        run("scan panels",pid:front)
        precondition(handleSwitch(previousPress) && handleSwitch(space(.keyUp)))
        let id = island.numbersID!
        precondition(island.scan?.target == .panel(.draft))
        precondition(!handleSwitch(space(.keyDown,.option)) && !handleSwitch(space(.keyDown,.command)))
        let stale = scanTick
        pickSwitch(.speed,id:id)
        precondition(island.scan?.speed == 3)
        advanceScan(id,tick:stale)
        precondition(island.scan?.target == .panel(.draft))
        pickSwitch(.pause,id:id)
        advanceScan(id,tick:scanTick)
        precondition(island.scan?.paused == true)
        NSApp.sendEvent(space())
        precondition(island.scan?.paused == false, "Space should resume the key scan panel")
        NSApp.sendEvent(space(.keyUp))
        advanceScan(id,tick:scanTick)
        precondition(island.scan?.target == .panel(.words))
        NSApp.sendEvent(space())
        precondition(island.page == .words && island.scan == nil)
        precondition(handleSwitch(space(repeatKey:true)) && handleSwitch(space(.keyUp)))
        precondition(!handleSwitch(space()))
        openScan()
        let next = island.numbersID!
        advanceScan(id,tick:scanTick)
        pickSwitch(.exit,id:id)
        precondition(next != id && island.scan?.target == .panel(.draft))
        model.input = "Recovered phrase"
        model.recovered = true
        windowDidResignKey(Notification(name:NSWindow.didResignKeyNotification,object:panel))
        precondition(!island.expanded && island.scan == nil)
        precondition(model.recovered && model.input == "Recovered phrase")
        model.recovered = false
        model.input = before
        openNumbers()
        precondition(!handleSwitch(space()))
        stop()
        for pause in [false,true] {
            openScan()
            let session = island.numbersID!
            if pause { pickSwitch(.pause,id:session) }
            let tick = scanTick
            let escape = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,
                context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",
                isARepeat:false,keyCode:UInt16(kVK_Escape))!
            NSApp.sendEvent(escape)
            advanceScan(session,tick:tick)
            precondition(island.scan == nil && !island.expanded)
        }
        openScan()
        let expired = island.numbersID!
        island.numbersDeadline = 0
        advanceScan(expired,tick:scanTick)
        pickSwitch(.panel(.words),id:expired)
        precondition(island.scan?.target == .panel(.draft) && island.page == .numbers)
        dismissScan()
        displayWindow(sampleWindow())
        openScan()
        precondition(island.windowNumbers != nil && island.scan == nil)
        precondition(!handleSwitch(space()))
        stop()
        ask(.init(action:.copy("test",0),title:"Check",detail:"Test only",symbol:"doc",confirm:"Copy"))
        openScan()
        precondition(island.request != nil && !handleSwitch(space()) && island.scan == nil)
        stop()
        model.practice = true
        openScan()
        precondition(island.scan == nil && model.input == before)
        model.practice = false
        model.input = "Recovered draft"
        model.recovered = true
        openWindowScan()
        precondition(model.recovered && model.input == "Recovered draft" && island.numbersID == nil)
        model.recovered = false
        model.input = before
        let spoken = sampleWindow()
        displayWindow(spoken,scanning:true)
        let originalDeadline = island.numbersDeadline
        let spokenTick = scanTick
        endScan()
        position()
        advanceScan(spoken.id,tick:spokenTick)
        precondition(island.scan == nil && validNumbers(spoken.id) && island.numbersDeadline == originalDeadline)
        numberCapture(spoken.id).execute("Choose the Zoom button")
        guard case .window(let bound, .zoom) = island.request?.action else { preconditionFailure() }
        precondition(bound.id == spoken.id && island.deadline == originalDeadline && island.queued == nil)
        stop()
        let both = sampleWindow()
        displayWindow(both,scanning:true)
        precondition(island.scan?.target == .window(.zoom) && island.size(model) == CGSize(width:340,height:300))
        let beforeAdvance = space()
        let oldTick = scanTick
        advanceScan(both.id,tick:oldTick)
        advanceScan(both.id,tick:oldTick)
        precondition(island.scan?.target == .window(.minimise))
        pickSwitch(.window(.zoom),id:both.id)
        precondition(handleSwitch(beforeAdvance) && handleSwitch(space(.keyUp)) && island.request == nil)
        NSApp.sendEvent(space())
        guard let review = island.request, case .window(let snapshot, .minimise) = review.action else {
            preconditionFailure("A switch must open a separate review")
        }
        precondition(snapshot.id == both.id && island.scan == nil && island.queued == nil)
        NSApp.sendEvent(space(repeatKey:true))
        NSApp.sendEvent(space(.keyUp))
        precondition(island.request?.id == review.id && island.queued == nil)
        stop()
        approve(review.id)
        precondition(island.queued == nil && island.windowNumbers == nil)
        let single = WindowNumbers(id:UUID(),pid:front,deadline:ProcessInfo.processInfo.systemUptime+15,
                                   frames:[.minimise:both.frames[.minimise]!])
        displayWindow(single,scanning:true)
        precondition(island.scan?.target == .window(.minimise))
        pickSwitch(.exit,id:both.id)
        advanceScan(single.id,tick:scanTick)
        precondition(island.scan?.target == .exit)
        NSApp.sendEvent(space())
        NSApp.sendEvent(space(.keyUp))
        precondition(island.windowNumbers == nil && island.request == nil && island.scan == nil)
        displayWindow(sampleWindow(),scanning:true)
        windowDidResignKey(Notification(name:NSWindow.didResignKeyNotification,object:panel))
        precondition(island.windowNumbers == nil && island.scan == nil && island.request == nil)
        let timed = sampleWindow()
        displayWindow(timed,scanning:true)
        island.numbersDeadline = 0
        pickSwitch(.window(.zoom),id:timed.id)
        precondition(island.request == nil && island.queued == nil)
        stop()
        model.practice = true
        run("scan window controls",pid:front)
        precondition(island.scan == nil && island.windowNumbers == nil)
        model.practice = false
        print("Window scan, distinct approval, held Space, single control, expiry and focus loss passed")
        scanSpeed = 2
        print("Switch scan, local Space, stale events, approval isolation and focus loss passed")
    }
}
