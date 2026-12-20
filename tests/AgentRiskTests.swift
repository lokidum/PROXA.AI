import Foundation

func checkAgentRisk() {
    typealias S = ScreenSnapshot
    let gate = CancellationGate()
    let token = gate.renew()
    let window = ScreenBinding.Window(id:9,bounds:CGRect(x:0,y:0,width:640,height:480))
    let now = ContinuousClock.Instant.now
    func screen(_ name:String = "Back",_ role:S.Role = .button,focused:Bool = false,
                enabled:Bool = true,source:S.Source = .ax,partial:Bool = false,
                bundle:String = "test.editor") -> S {
        S(app:"Editor",bundle:bundle,pid:37,window:window,candidates:[
            .init(role:role,label:name,enabled:enabled,focused:focused,frame:window.bounds,source:source,path:[0])
        ],partial:partial,takenAt:now)!
    }
    let base = screen()
    func assess(_ op:String,_ args:[Any],_ s:S,age:Duration = .zero,
                modify:(inout AgentEvidence)->Void = { _ in }) -> RiskTier {
        let data = try! JSONSerialization.data(withJSONObject:[s.generation.uuidString,op] + args)
        let step = try! AgentStep.decode(data)
        var evidence = AgentEvidence(proposal:step,pid:s.pid,bundle:s.bundle,window:s.window,
                                     gate:gate,token:token,secureInput:false,context:.read,verifiedNavigation:true)
        modify(&evidence)
        return RiskTier.assess(step,in:s,evidence:evidence,now:now+age)
    }
    for name in ["Send","Move to Bin","Supprimer","Permanently destroy","post","Publish","share","Submit","buy","Order","delete","remove","erase",
                 "install","sign","grant","allow","log out","SIGN OUT","Sénd","ＳＥＮＤ","Se\u{200b}nd",
                 "Send to hello@example.org","Delete 12 items"] {
        check(assess("press",[0],screen(name)) == .consequential,"review \(name)")
    }
    for name in ["pay","ApplePay","PayNow","CreditCard","PlaceOrder","Pay $42","Check out","Credit card","Payment method","System Settings","P\u{200b}ay"] {
        check(assess("press",[0],screen(name)) == .blocked,"block \(name)")
    }
    for name in ["sender","design","shareholder","postage","border","allowance","paymentless","reorder"] {
        check(RiskTier.label(name) == .read,"word boundary \(name)")
    }
    // Inflections and quit or close wording are reviewed. Near misses stay as they were.
    for name in ["Sending","Sends","Deletes","Deleting","Deleted","Quit","Quit Mail","Quitting","Close","Close without saving","Closing window",
                 "Closed","Posting","Posted","Publishing","Shares","Shared","Submitting","Submitted","Removing","Removes","Erased","Installing",
                 "Signed in","Granted","Granting","Allows","Allowed","Emptying","Emptied","Empties","Transferred","Resetting","Exporting",
                 "Uploading","Purchased","Ordering","Sent","Bought","Revert to Saved","Exit","Discarding","Replaced","Authorised","Confirmed",
                 "send now","SENDING…","Sénding","Ｄｅｌｅｔｅｓ"] {
        check(RiskTier.label(name) == .consequential,"inflection reviewed \(name)")
    }
    for name in ["Sender name","Sender","Closet","Closely","Closer","Closure","Posture","Postage","Postcode","Sendai","Sendmail","Exiting soon",
                 "Exiled","Deleterious","Designed","Designer","Assigned","Signal","Signature","Quite","Quiet","Quota","Quitclaim","Revertible",
                 "Borders","Allowance","Granted-free","Shareholder","Reorder","Orderly","Exporter","Importing","Sentinel","Resend-free","Boughten"] {
        let expected:RiskTier = ["Exiting soon","Granted-free","Resend-free"].contains(name) ? .consequential : .read
        check(RiskTier.label(name) == expected,"near miss \(name) is \(expected)")
    }
    for name in ["Pay","Checkout","Password","Credit card","System Settings","Sudo"] { check(RiskTier.label(name) == .blocked,"blocked stays blocked \(name)") }
    for name in ["Back","Forward","Show Sidebar","Open","Save","Cancel","Next","Help","Zoom In"] { check(RiskTier.label(name) == .read,"plain label stays read \(name)") }
    check(RiskTier.label("Send") == .consequential && RiskTier.label("Log Out") == .consequential,"existing review words unchanged")
    let frame = S(app:"Editor",bundle:base.bundle,pid:base.pid,window:window,candidates:[],
                  partial:false,takenAt:now,windowOnly:true)!
    check(assess("moveWindow",["left"],frame) == .reversible,"verified frame can move")
    check(assess("nextWindow",[],frame) == .reversible,"window order is independently pinned")
    check(assess("chooseWindow",[2],frame) == .reversible,"window choice needs no document scan")
    check(assess("switchTo",["Finder"],frame) { $0.resolvedBundle = "com.apple.finder" } == .blocked,"frame cannot launch")
    check(assess("menu",[["View","Show Sidebar"]],frame) { $0.resolvedResource = true } == .blocked,"frame cannot select a menu")
    check(assess("menu",[["View","Show Sidebar"]],base) { $0.resolvedResource = true } == .consequential,"review view toggles")
    check(assess("quit",["Preview"],base) { $0.resolvedBundle = "com.apple.Preview" } == .consequential,"quit requires review")
    check(assess("describeScreen",[],frame) == .blocked,"frame is not a whole screen")
    check(assess("press",[0],frame) == .blocked,"frame cannot press")
    check(assess("findFile",["report"],frame) == .blocked,"frame cannot search")
    check(assess("closeWindow",[],frame) == .blocked,"frame alone cannot close")
    check(assess("closeWindow",[],frame) { $0.resolvedResource = true } == .consequential,"verified close needs review")
    check(assess("moveWindow",["left"],screen(partial:true)) == .blocked,"partial is not verified geometry")
    check(frame.difference(from:base) == nil,"different observation scopes")
    check(S(app:"Editor",bundle:base.bundle,pid:base.pid,window:window,candidates:base.elements,
            partial:false,windowOnly:true) == nil,"frame cannot smuggle controls")
    let masked = screen("Pay $42")
    let json = try! masked.modelJSON()
    check(!json.contains("$42") && !json.contains("Pay") && !json.contains("labelRisk"),"private classification")
    check(assess("press",[0],base) { $0.verifiedNavigation = false } == .consequential,"unverified Back")
    check(assess("read",[0],screen(partial:true)) == .read,"partial read")
    check(assess("press",[0],screen(partial:true)) == .blocked,"partial write")
    check(assess("press",[0],screen(enabled:false)) == .blocked,"disabled")
    check(assess("press",[0],screen(source:.vision)) == .consequential,"vision")
    check(assess("press",[0],screen(bundle:"com.apple.mail")) == .consequential,"mail")
    check(assess("press",[1],base) == .blocked,"unknown ID")
    check(assess("press",[0],base,age:.seconds(9)) == .blocked,"expired")
    check(assess("press",[0],base) { $0.context = .blocked } == .blocked,"unsafe context")
    check(assess("scroll",[0,"up",1],base) == .blocked,"scroll role")
    let field = screen("",.field,focused:true)
    check(assess("type",[0,"Hello"],field) == .blocked,"unknown form")
    for risk in [RiskTier.read,.consequential,.blocked] {
        check(assess("type",[0,"Hello"],field) { $0.fieldRisk = risk } == max(.reversible,risk),"form risk")
    }
    check(assess("type",[0,"Hello"],screen("",.field)) { $0.fieldRisk = .read } == .blocked,"focus")
    check(assess("key",["command+s"],base) == .blocked,"unknown shortcut")
    check(assess("key",["command+s"],base) { $0.shortcuts = [base.bundle:["command+s"]] } == .consequential,"known shortcut")
    check(assess("menu",[["File","Pay"]],base) { $0.resolvedResource = true } == .blocked,"payment menu")
    check(assess("open",["Editor"],base) { $0.resolvedBundle = "com.apple.Terminal" } == .blocked,"protected")
    check(assess("quit",["Editor"],base) { $0.resolvedBundle = base.bundle } == .consequential,"quit")
    check(assess("closeWindow",[],base) == .blocked,"missing close proof")
    let step = try! AgentStep.decode(Data("[\"\(base.generation)\",\"press\",0]".utf8))
    func bound(_ s:S, pid:Int32 = 37, secure:Bool = false) -> RiskTier {
        let evidence = AgentEvidence(proposal:step,pid:pid,bundle:s.bundle,window:s.window,
                                     gate:gate,token:token,secureInput:secure,context:.read,verifiedNavigation:true)
        return RiskTier.assess(step,in:s,evidence:evidence,now:now)
    }
    check(bound(base) == .reversible && bound(screen()) == .blocked,"same UI new generation")
    check(bound(base,secure:true) == .blocked,"secure input")
    for n in 1...100 { check(bound(base,pid:Int32(100+n)) == .blocked,"different pid") }
    gate.renew()
    check(bound(base) == .blocked,"Stop revokes authority")
}
