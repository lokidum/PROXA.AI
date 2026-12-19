import Foundation

func checkDriveCore() {
    for text in ["click", "open Mail", "I said Proxa move", "Proxa", "Proxamax click", ""] {
        check(Drive.addressed(text) == nil,"ignore unaddressed speech")
    }
    check(Drive.addressed("Proxa, move right 10") == "move right 10","wake command")
    check(Drive.addressed("Proxy. Open Mail") == "Open Mail","recognised name")
    check(Drive.addressed("Peroxa, move right 50.") == "move right 50.","local speech rendering")
    for phrase in ["yes","Proxa confirm open later","Proxy confirm open","Proxa confirm search","please Proxa confirm open"] {
        check(!Drive.confirms(phrase,action:"Open"),"reject stale, fuzzy or mismatched approval")
    }
    check(Drive.confirms("Proxa, confirm open.",action:"Open"),"exact review")
    check(!Drive.confirms("Proxa confirm click",action:"Click"),"pointer manual")
    let area = CGRect(x:-900,y:100,width:900,height:600)
    check(Drive.point(1,in:area) == CGPoint(x:-750,y:600),"upper left")
    check(Drive.point(9,in:area) == CGPoint(x:-150,y:200),"lower right")
    check(Drive.clamp(CGPoint(x:500,y:-400),in:area) == CGPoint(x:-1,y:100),"screen bounds")
    let hint = CGSize(width: 315, height: 164)
    for display in [area, CGRect(x: 10, y: -900, width: 1440, height: 840)] {
        for x in [display.minX, display.midX, display.maxX - 1] {
            for y in [display.minY, display.midY, display.maxY - 1] {
                let point = CGPoint(x: x, y: y)
                for fixed in [false, true] {
                    let placed = CoachPlacement.frame(at: point, size: hint, in: display, fixed: fixed, avoiding: [])
                    check(placed.map { display.contains($0) && !$0.contains(point) } == true, "coach stays on display and clear of tip")
                }
            }
        }
    }
    let rail = CGRect(x: -570, y: 200, width: 70, height: 300)
    let alternate = CoachPlacement.frame(at: CGPoint(x:-660,y:480), size:hint, in:area, fixed:false, avoiding:[rail])
    check(alternate.map { !$0.intersects(rail) } == true, "coach avoids rail")
    check(CoachPlacement.frame(at:.zero,size:hint,in:area,fixed:true,avoiding:[area]) == nil, "never cover controls")
    check(CoachPlacement.frame(at:.zero,size:hint,in:CGRect(x:0,y:0,width:280,height:90),fixed:false,avoiding:[]) == nil, "hide if display too small")
    var session = VoiceSession()
    let id = session.start(handsFree:true,now:0)
    check(!session.canRenewSilence(now:11),"missing buffers never renew")
    _ = session.audio(0,duration:0.1,id:id,now:10.9)
    check(session.canRenewSilence(now:11.1),"healthy quiet session rolls over")
    check(!session.canRenewSilence(now:12),"stalled audio")
    _ = session.audio(0.3,duration:0.1,id:id,now:11.1)
    check(!session.canRenewSilence(now:11.2),"do not cut off new speech")
    _ = session.receive("Proxa",final:false,failed:false,id:id,now:11.2)
    check(!session.canRenewSilence(now:11.3),"preserve partial speech")
    session.cancel()
    check(!session.canRenewSilence(now:11.4),"no restart after stop")
    let held = session.start(handsFree:false,now:0)
    _ = session.audio(0,duration:0.1,id:held,now:11)
    check(!session.canRenewSilence(now:11.1),"held command stays manual")
}
