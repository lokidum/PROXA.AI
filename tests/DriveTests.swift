import Foundation

func checkDriveCore() {
    for text in ["click", "open Mail", "I said Proxa move", "Proxa", "Proxamax click", ""] {
        check(Drive.addressed(text) == nil,"ignore unaddressed speech")
    }
    check(Drive.addressed("Proxa, move right 10") == "move right 10","wake command")
    check(Drive.addressed("Proxy. Open Mail") == "Open Mail","recognised name")
    let area = CGRect(x:-900,y:100,width:900,height:600)
    check(Drive.point(1,in:area) == CGPoint(x:-750,y:600),"upper left")
    check(Drive.point(9,in:area) == CGPoint(x:-150,y:200),"lower right")
    check(Drive.clamp(CGPoint(x:500,y:-400),in:area) == CGPoint(x:-1,y:100),"screen bounds")
    var session = VoiceSession()
    let id = session.start(handsFree:true,now:0)
    check(!session.canRenewSilence(now:11),"missing buffers never renew")
    _ = session.audio(0,duration:0.1,id:id,now:10.9)
    check(session.canRenewSilence(now:11.1),"healthy quiet session rolls over")
    check(!session.canRenewSilence(now:12),"stalled audio")
    _ = session.receive("Proxa",final:false,failed:false,id:id,now:11.2)
    check(!session.canRenewSilence(now:11.3),"preserve partial speech")
    session.cancel()
    check(!session.canRenewSilence(now:11.4),"no restart after stop")
    let held = session.start(handsFree:false,now:0)
    _ = session.audio(0,duration:0.1,id:held,now:11)
    check(!session.canRenewSilence(now:11.1),"held command stays manual")
}
