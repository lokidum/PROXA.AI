import Foundation

func checkHighlightRequest() {
    for phrase in ["click it","press it","click that","click there","press that","click on it",
                   "click on that","click the highlighted button","press the highlighted button",
                   "click the highlighted control","press the highlighted control"] {
        for wake in ["Proxa","PROXA,","proxy:","Proxes.","Peroxa"] {
            for suffix in ["",".","!","?"] {
                check(HighlightRequest.parse("  " + wake + "  " + phrase.uppercased() + suffix + "  ") == .click,
                      "exact addressed highlight request")
            }
        }
        check(HighlightRequest.parse(phrase) == .invalid,"highlight needs explicit wake")
        check(DirectControl.parse(phrase) == nil && PointerCommand.parse(phrase) == nil,
              "no fallback to pointer on an unbound reference")
        for prefix in ["Proxa!! ",".Proxa ","Proxa; ","Proxa\n","Proxa\t","Proxa " + String(repeating:" ",count:96)] {
            check(HighlightRequest.parse(prefix + phrase) == .invalid,"reject malformed highlight wake")
        }
        for suffix in ["!!","...","\n","\t","\u{200B}","\u{202E}"] {
            check(HighlightRequest.parse("Proxa " + phrase + suffix) == .invalid,"reject malformed highlight reference")
        }
        for suffix in [" and send"," then delete"," Proxa stop"," now"," or press it"] {
            check(HighlightRequest.parse("Proxa " + phrase + suffix) != .click,"reject compound highlight request")
        }
    }
    for phrase in ["click","click here","click that square","click that back button","draft click that",
                   "say click it","teach me to click it","Stop","Proxa stop","click it then stop"] {
        check(HighlightRequest.parse(phrase) == nil && HighlightRequest.parse("Proxa " + phrase) == nil,
              "leave unrelated commands alone")
    }
    check(DirectControl.parse("click here") == .press(.here),"explicit pointer command preserved")
    check(DirectControl.parse("click that square") == .press(.square),"shape command preserved")

    for command in ["click","Proxa click","Proxa, click.","Proxy click!"] {
        check(HighlightRequest.parse(command,duringHighlight:true) == .invalid,"truncated click cannot use pointer")
        check(HighlightRequest.parse(command) == nil,"ordinary pointer command is unaffected")
    }
    check(HighlightRequest.parse("Proxa click here",duringHighlight:true) == nil,"explicit pointer remains available")
    check(HighlightRequest.parse("Proxa click that",duringHighlight:true) == .click,"explicit highlight remains available")

    let origin = AppIdentity(pid:101,path:"/Test.app",bundle:"test",launched:.distantPast)
    let relaunched = AppIdentity(pid:101,path:origin.path,bundle:origin.bundle,launched:.distantFuture)
    let now = ContinuousClock.now
    let cue = HighlightLease(id:UUID(),origin:origin,window:22,deadline:now.advanced(by:.seconds(8)))
    func valid(_ id:UUID?, _ speech:AppIdentity?, _ active:AppIdentity?, _ spoken:UInt32?,
               _ current:UInt32?, at time:ContinuousClock.Instant) -> Bool {
        cue.permits(captured:id,speech:speech,active:active,spokenWindow:spoken,currentWindow:current,now:time)
    }
    check(valid(cue.id,origin,origin,22,22,at:now),"live reference")
    check(valid(cue.id,origin,origin,22,22,at:cue.deadline.advanced(by:.nanoseconds(-1))),"before expiry")
    check(!valid(cue.id,origin,origin,22,22,at:cue.deadline),"deadline is exclusive")
    check(!valid(cue.id,origin,origin,22,22,at:cue.deadline.advanced(by:.seconds(1))),"expired reference")
    for id in [nil,UUID()] {
        check(!valid(id,origin,origin,22,22,at:now),"late or replaced highlight")
    }
    for other in [nil,relaunched] {
        check(!valid(cue.id,other,origin,22,22,at:now),"invalid speech origin")
        check(!valid(cue.id,origin,other,22,22,at:now),"changed app or recycled PID")
    }
    for other:UInt32? in [nil,0,23] {
        check(!valid(cue.id,origin,origin,other,22,at:now),"wrong spoken window")
        check(!valid(cue.id,origin,origin,22,other,at:now),"changed window")
    }
    let missing = HighlightLease(id:cue.id,origin:origin,window:0,deadline:cue.deadline)
    check(!missing.permits(captured:cue.id,speech:origin,active:origin,spokenWindow:0,currentWindow:0,now:now),
          "zero window cannot authorise a reference")
}
