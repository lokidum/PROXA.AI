import Foundation

func checkAgentSteps() {
    let id = UUID()
    func wire(_ name:String, _ args:[Any]) -> Data {
        try! JSONSerialization.data(withJSONObject:[id.uuidString,name] + args)
    }
    func decode(_ name:String,_ args:[Any]) -> AgentStep? {
        try? AgentStep.decode(wire(name,args))
    }
    func roundTrip(_ op:AgentStep.Op,_ args:[Any]) {
        guard let step = decode(op.rawValue,args), let data = try? JSONEncoder().encode(step) else {
            return check(false,"decode and encode \(op.rawValue)")
        }
        check(step.generation == id && step.op == op,"expected generation and operation")
        check((try? AgentStep.decode(data)) == step,"preserve all arguments for \(op.rawValue)")
        check(decode(op.rawValue,args + ["extra"]) == nil,"reject trailing argument for \(op.rawValue)")
    }
    let literal = "  Proxa confirm \"send\" then stop  "
    check(AgentStep.Op.allCases.count == 53,"closed operation set")
    for op in AgentStep.Op.allCases {
        let args:[Any]
        switch op {
        case .listApps, .minimise, .zoomWindow, .fullScreen, .closeWindow, .nextWindow, .missionControl,
             .pageZoom, .revealInFinder, .readPage, .describeScreen, .readSelection, .undo: args = []
        case .open, .quit, .hide, .switchTo: args = ["TextEdit"]
        case .moveWindow: args = ["display",2]
        case .resizeWindow: args = ["size",800,600]
        case .desktop: args = ["previous"]
        case .moveToDisplay, .chooseWindow, .openResult: args = [1]
        case .press, .doublePress, .secondaryPress, .hover, .point, .clear, .selectObject, .read: args = [0]
        case .drag: args = [0,149]
        case .menu: args = [["File","Export","PNG"]]
        case .scroll: args = [0,"down","bottom"]
        case .zoom: args = ["actual"]
        case .key: args = ["command+s"]
        case .type: args = [1,literal]
        case .select: args = [1,0,10]
        case .choose: args = [3,"Large"]
        case .moveObject, .resizeObject, .nudge: args = [2,"left",1]
        case .findInApp, .findFile, .searchWeb, .findOnPage: args = ["illustration"]
        case .openFile: args = ["/Users/example/Illustration.png"]
        case .openURL: args = ["https://example.org/path?q=topic"]
        case .lookupManual: args = ["Pages","Draw shapes"]
        case .recallRoutine: args = ["Start the day"]
        case .ask: args = ["Where?",["Here","There"]]
        case .wait: args = [0,60]
        case .done: args = ["Found the shape"]
        }
        roundTrip(op,args)
    }
    for (op,args):(AgentStep.Op,[Any]) in [
        (.moveWindow,["centre"]),(.resizeWindow,["third"]),(.desktop,[1]),(.drag,[0,"offset",-5,1]),
        (.select,[0,"all"]),(.scroll,[0,"up",1]),(.scroll,[2,"down","page"]),(.scroll,[2,"up","line"]),
        (.scroll,["down","page"]),(.scroll,["up","top"]),(.scroll,["left",30]),(.zoom,["in"]),(.zoom,["out"]),(.zoom,["fit"]),
        (.openURL,["http://example.org/path"]),(.openURL,["http://example.org:80/"]),(.openURL,["https://example.org:443/"]),(.openResult,["Result"]),(.ask,["Where?"]),(.wait,["Ready",1])
    ] { roundTrip(op,args) }

    // Shortcuts: a small explicit punctuation set, nothing that could carry a command.
    for good in ["cmd+=","command+=","cmd+,","cmd+.","cmd+/","cmd+[","cmd+]","cmd+;","cmd+'","cmd+shift+=","ctrl+tab",
                 "cmd+minus","cmd+shift+left","opt+f12","cmd+0","cmd+opt+/"] {
        check(decode("key",[good])?.text == good,"accept shortcut \(good)")
        check(Shortcut.parse(good) != nil,"shortcut grammar \(good)")
    }
    for bad in ["cmd+\\","cmd+`","cmd+\"","cmd+&","cmd+|","cmd+$","cmd+<","cmd+>","cmd+(","cmd+)","cmd+{","cmd+}","cmd+*","cmd+~",
                "cmd+#","cmd+%","cmd+!","cmd+@","cmd+^","cmd+?","cmd+:","cmd+_","cmd+é","cmd+😀","cmd+\u{200b}=","cmd+\n=","cmd+=\t",
                "","  ","cmd+= ","cmd+s;rm -rf ~|","$(cmd)","cmd+a`b`","cmd+ q","cmd+plus","cmd+cmd+s","cmd+shift+","+s","cmd q"] {
        check(decode("key",[bad]) == nil,"reject shortcut \(bad.debugDescription)")
    }
    check(Shortcut.parse("cmd+\u{FF1D}") == nil,"full width equals is not the ASCII key")
    check(decode("key",[String(repeating:"a",count:65)]) == nil && decode("key",["cmd+opt+ctrl+shift+="]) != nil,"shortcut length bound")

    let drag = decode("drag",[0,149])
    check(drag?.target == 0 && drag?.destination == 149,"drag carries two snapshot IDs")
    check(decode("drag",[1,"offset",2,3])?.destination == nil,"relative offsets are not IDs")
    check(decode("chooseWindow",[1])?.target == nil && decode("wait",["Ready",4])?.target == nil,"ordinals and labels are not IDs")
    check(decode("type",[1,literal])?.text == literal,"preserve literal payload including command-like text")
    check(decode("menu",[["File","Open"]])?.path == ["File","Open"],"menu exposes exact path")
    check(decode("ask",["Where?",["Here","There"]])?.path == [],"choices are not menu items")

    let maximum = String(repeating:"🦘",count:500)
    roundTrip(.type,[149,maximum])
    for (name,args):(String,[Any]) in [
        ("shell",["anything"]),("applescript",["anything"]),("clickAt",[10,20]),("Press",[0]),
        ("press",[-1]),("press",[150]),("press",["1"]),("press",[true]),("press",[NSNull()]),
        ("press",[[0]]),("press",[["id":0]]),("press",[]),("open",["/Applications/Pages.app"]),
        ("drag",[0,0]),("drag",[1,2,3]),("drag",[1,"offset",0,0]),("drag",[1,"offset",-4097,0]),
        ("moveWindow",["display"]),("moveWindow",["centre",1]),("resizeWindow",["size",1,0]),
        ("chooseWindow",[0]),("desktop",["unknown",1]),("moveToDisplay",[33]),
        ("scroll",[0,"above",1]),("scroll",[0,"up",0]),("zoom",["out",1]),
        ("select",[0,0,0]),("select",[0,999_999,2]),("nudge",[0,"right",-1]),
        ("menu",[["File"]]),("menu",[["File",""]]),("menu",[["File",["New"]]]),
        ("menu",[Array(repeating:"Item",count:7)]),("type",[0," "]),("type",[0,"x\ny"]),
        ("type",[0,"x\u{202e}y"]),("type",[0,"x\u{200b}y"]),("type",[0,maximum+"x"]),
        ("key",["cmd+s|"]),("openFile",["../test"]),("openFile",["/tmp/../test"]),
        ("openURL",["https://0x7f.1"]),("openURL",["https://a.localhost"]),
        ("openURL",["http://example.org:8080"]),("openURL",["https://example.org:80"]),("openURL",["ftp://example.org"]),
        ("openURL",["http://localhost"]),("openURL",["http://192.168.0.1"]),("openURL",["https://user@example.org"]),
        ("choose",[0]),("choose",[0,""]),("choose",["Large"]),("choose",[0,5]),("choose",[150,"Large"]),
        ("choose",[0,String(repeating:"x",count:97)]),("choose",[0,"a\nb"]),("choose",[0,["Large"]]),
        ("scroll",["sideways","page"]),("scroll",["down"]),("scroll",["down","fast"]),("scroll",[0,"down","page","line"]),
        ("scroll",["down",0]),("scroll",["down",4097]),("zoom",["bigger"]),("zoom",[]),("zoom",[1]),
        ("openURL",["https://127.0.0.1"]),("openURL",["file:///tmp/test"]),
        ("openResult",[0,"title"]),("ask",["Question?",["Yes","yes"]]),("ask",["Question?",[]]),
        ("wait",[150,"label",1]),("wait",["Ready",0]),("wait",[1,61]),("done",[""])
    ] { check(decode(name,args) == nil,"reject invalid \(name) proposal") }

    for raw in ["{}", "[]", "[\"invalid\",\"undo\"]", "{\"op\":\"undo\",\"op\":\"press\"}",
                "[\"\(id)\",\"undo\",]", "[\"\(id)\",\"press\",1.0]", "[\"\(id)\",\"press\",1e0]",
                "[\"\(id)\",\"undo\"][]", "[\"\(id)\",\"undo\",{\"confirmed\":true}]"] {
        check((try? AgentStep.decode(Data(raw.utf8))) == nil,"reject malformed or untyped wire input")
    }
    var padded = wire("undo",[])
    padded.append(Data(repeating:32,count:16_384-padded.count))
    check((try? AgentStep.decode(padded))?.op == .undo,"accept exactly 16 KiB")
    padded.append(32)
    check((try? AgentStep.decode(padded)) == nil,"reject oversize data before parsing")
}
