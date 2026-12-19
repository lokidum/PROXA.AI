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
        scanSpeed = 2
        print("Switch scan, local Space, stale events, approval isolation and focus loss passed")
    }
}
