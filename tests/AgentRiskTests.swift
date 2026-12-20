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
    // Label wording. The old matcher (before inflections) is kept here so no label can be downgraded.
    func oldLabel(_ raw:String) -> RiskTier {
        let review:Set<String> = ["send","post","publish","share","submit","buy","order","delete","remove","erase",
            "install","uninstall","sign","grant","allow","logout","signout","upload","invite","discard","empty","replace",
            "overwrite","transfer","subscribe","purchase","confirm","authorise","authorize","approve","resend","trash","reset",
            "paywall","export"]
        let refuse:Set<String> = ["pay","payment","payments","checkout","password","passcode","keychain","cvv","otp","paynow","applepay",
            "placeorder","creditcard","buynow","paymentmethod","wallet","banking","bank","authenticate","sudo","unlock","autofill","paypal"]
        guard raw.utf8.count <= 1024 else { return .blocked }
        let normal = raw.precomposedStringWithCompatibilityMapping
        let plain = String(String.UnicodeScalarView(normal.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        let folded = plain.folding(options:[.diacriticInsensitive,.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_AU"))
        let words = folded.split(whereSeparator:{ !$0.isLetter }).map(String.init)
        let tokens = Set(words), joined = words.joined()
        let pairs = Set(zip(words,words.dropFirst()).map { $0 + $1 })
        if !tokens.isDisjoint(with:refuse) || refuse.contains(joined) ||
            !pairs.isDisjoint(with:["creditcard","placeorder","buynow","paynow","applepay","checkout","systemsettings","securitysettings","paymentmethod"]) { return .blocked }
        if !tokens.isDisjoint(with:review) || review.contains(joined) ||
            !pairs.isDisjoint(with:["logout","signout","signin","logoff","movebin","tobin"]) ||
            plain != normal || raw.rangeOfCharacter(from:.controlCharacters) != nil { return .consequential }
        return .read
    }
    let verbs = ["send","post","publish","share","submit","buy","order","delete","remove","erase","install","uninstall","sign","grant","allow",
                 "logout","signout","upload","invite","discard","empty","replace","overwrite","transfer","subscribe","purchase","confirm",
                 "authorise","authorize","approve","resend","trash","reset","paywall","export","pay","payment","checkout","password","passcode",
                 "keychain","wallet","bank","sudo","unlock","autofill","paypal"]
    var corpus = Set<String>()
    for v in verbs {
        corpus.formUnion([v,v.capitalized,v.uppercased(),v.capitalized + " now",v.capitalized + " all",v.capitalized + "…","Please " + v,
                          v.capitalized + " to hello@example.org",v.capitalized + " 12 items","Sén" + v.dropFirst(3)])
    }
    corpus.formUnion(["Move to Bin","Log out","SIGN OUT","Sign In","Credit card","Place Order","Buy Now","System Settings","Check out","Pay $42","Payment method",
                      "Se\u{200b}nd","ＳＥＮＤ","Supprimer","Delete 12 items","Empty Trash","Share with Mail","Send to Mail Recipient","Export as PDF","Reset Zoom",
                      "Back","Forward","Show Sidebar","Open","Save","Cancel","Next","Help","Zoom In","Shared","Sharing","Closed Captions","Close Tab","Close Window",
                      "Exit Full Screen","Orders","Ordered List","Posts","Installed","Signed In","Uploads","Allowed Apps","Invites","Exports","Removed Items",
                      "Replaced","Shared with You","Quit","Quit Mail","Close without saving","Don’t Save","Revert to Saved","Sending","Deletes"])
    check(corpus.count >= 150,"label corpus is large enough (\(corpus.count))")
    for label in corpus.sorted() { check(RiskTier.label(label) >= oldLabel(label),"label never downgraded: \(label.debugDescription)") }
    // No past forms, and plural or participle forms only as the first word.
    for name in ["Shared","Shared with You","Closed Captions","Posted Items","Installed","Installed Apps","Signed In","Removed Items","Replaced","Allowed Apps",
                 "Ordered List","Deleted","Sent","Bought","Authorised Devices","Emptied","Granted","Transferred","Exported Files","Uploaded Files","Confirmed",
                 "Close Tab","Close Window","Close","Closing Soon","Exit Full Screen","Exit","Zoom Exports Folder"] {
        check(RiskTier.label(name) == .read,"stays plain: \(name)")
    }
    for name in ["Sending","Sends","Deleting","Deletes","Posting","Posts","Sharing","Sharing Options","Orders","Ordering","Uploads","Uploading","Invites","Inviting",
                 "Exports","Exporting","Installing","Removing","Replacing","Emptying","Quitting","Quits","Quit","Quit Mail","Revert to Saved","Reverting",
                 "Close without saving","Close Without Saving","Don’t Save","Discard Changes","Send","Delete","Allow Once","Sénding","Ｄｅｌｅｔｅｓ"] {
        check(RiskTier.label(name) == .consequential,"reviewed: \(name)")
    }
    for name in ["Sender name","Sender","Closet","Closely","Closer","Posture","Postage","Postcode","Sendai","Sendmail","Exiled","Deleterious","Designed","Designer",
                 "Assigned","Signal","Signature","Quite","Quiet","Quota","Quitclaim","Revertible","Borders","Allowance","Shareholder","Reorder","Orderly",
                 "Exporter","Importing","Sentinel"] {
        check(RiskTier.label(name) == oldLabel(name),"near miss unchanged: \(name)")
    }
    for name in ["Pay","Checkout","Password","Credit card","System Settings","Sudo"] { check(RiskTier.label(name) == .blocked,"blocked stays blocked \(name)") }
    check(RiskTier.label("Send") == .consequential && RiskTier.label("Log Out") == .consequential,"existing review words unchanged")
    // Reading, pointing and hovering never need review for their wording, but a blocked label still blocks.
    for op in ["read","point"] {
        for name in ["Send","Delete","Shared","Quit","Share with Mail","Empty Trash"] {
            check(assess(op,[0],screen(name)) == .read,"\(op) \(name) needs no review")
        }
        check(assess(op,[0],screen("Pay $42")) == .blocked,"\(op) of a payment label is blocked")
    }
    check(assess("press",[0],screen("Send")) == .consequential,"press Send still needs review")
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
