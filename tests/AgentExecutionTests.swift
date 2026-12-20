import Foundation

func checkAgentExecution() {
    check(AgentCommand.spokenName("Report.pdf.",among:["report.pdf"]) == "report.pdf","sentence punctuation")
    check(AgentCommand.spokenName("Q1.pdf.",among:["Q1.pdf","Q1.pdf."]) == "Q1.pdf.","literal first")
    check(AgentCommand.spokenName("Report.pdf!",among:["REPORT.pdf","report.pdf"]) == nil,"ambiguous name")
    check(AgentCommand.spokenName("Report.pdf..",among:["Report.pdf"]) == nil,"only one sentence mark")
    check(AgentCommand.window("Next window")?.0 == .nextWindow,"next window")
    check(AgentCommand.window("choose window 2")?.1.first as? Int == 2,"window ordinal")
    check(AgentCommand.window("choose window 1") == nil && AgentCommand.window("choose window 13") == nil,"window range")
    let origin = AppIdentity(pid:21,path:"/Fixture.app",bundle:"test.fixture",launched:Date())
    let window = ScreenBinding.Window(id:11,bounds:CGRect(x:20,y:80,width:500,height:300))
    func scene(_ label:String = "Back", _ id:UInt32 = 11, _ partial:Bool = false) -> ScreenSnapshot {
        ScreenSnapshot(app:"Fixture",bundle:origin.bundle,pid:21,window:.init(id:id,bounds:window.bounds),
                       candidates:[.init(role:.button,label:label,enabled:true,focused:false,
                                         frame:window.bounds,source:.ax,path:[0])],partial:partial)!
    }
    let original = scene()
    let gate = CancellationGate(), token = gate.renew()
    let step = try! AgentStep.local(.press,[0],in:original)
    let permit = AgentPermit(step:step,snapshot:original,origin:origin,gate:gate,token:token)
    var evidence = AgentEvidence(proposal:step,pid:21,bundle:origin.bundle,window:window,gate:gate,
                                 token:token,secureInput:false,context:.read,verifiedNavigation:true)
    var sends = 0
    for i in 0..<100 {
        var run = permit
        let other = AppIdentity(pid:21,path:origin.path,bundle:origin.bundle,launched:origin.launched.addingTimeInterval(1))
        if run.consume(scene("Back",i.isMultiple(of:2) ? 11 : 12),active:i.isMultiple(of:2) ? other : origin,evidence:evidence) { sends += 1 }
    }
    check(sends == 0,"no dispatch after process reuse or window change")
    var run = permit
    check(!run.consume(scene("Remove"),active:origin,evidence:evidence),"changed target")
    check(!run.consume(scene("Back",11,true),active:origin,evidence:evidence),"lost coverage")
    check(run.consume(scene(),active:origin,evidence:evidence),"one fresh dispatch")
    check(!run.consume(scene(),active:origin,evidence:evidence,reviewed:true),"no replay")
    check(!run.changedControl(scene("Something else"),expected:"Forward"),"no unrelated success")
    check(run.changedControl(scene("Forward"),expected:"Forward"),"specific postcondition")
    evidence.verifiedNavigation = false
    var review = permit
    check(!review.consume(scene(),active:origin,evidence:evidence),"review required")
    evidence = AgentEvidence(proposal:step,pid:21,bundle:origin.bundle,window:window,gate:gate,token:token,secureInput:true,context:.read)
    check(!review.consume(scene(),active:origin,evidence:evidence,reviewed:true),"review cannot override secure input")
    gate.renew()
    check(!run.changedControl(scene("Forward"),expected:"Forward"),"no late result")
    check(!review.matches(scene(),active:origin),"Stop revokes pending run")
    check(AgentCommand.window("move this window left")?.0 == .moveWindow,"window command")
    check(AgentCommand.window("move left") == nil && AgentCommand.window("move window left and delete") == nil,"no pointer or compound collision")
}
