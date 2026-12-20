import Foundation

func checkScreenBinding() {
    typealias Display = ScreenBinding.Display
    typealias Window = ScreenBinding.Window
    let full = CGRect(x:0,y:0,width:1440,height:900)
    let safe = CGRect(x:0,y:64,width:1440,height:800)
    func primary(_ id:UInt32 = 1,frame:CGRect = full,visible:CGRect = safe,
                 scale:CGFloat = 2,rotation:Double = 0) -> Display {
        Display(id:id,frame:frame,visible:visible,scale:scale,rotation:rotation)
    }
    let left = CGRect(x:-1920,y:-180,width:1920,height:1080)
    let above = CGRect(x:0,y:900,width:1080,height:1920)
    let screens = [primary(),primary(2,frame:left,visible:left,scale:1),
                   primary(3,frame:above,visible:above,scale:1,rotation:90)]
    let point = CGPoint(x:-1600,y:42)
    let window = Window(id:42,bounds:full)
    func bind(_ bounds:CGRect = full,id:UInt32 = 42,pointer:CGPoint = point,visible:Bool = true) -> ScreenBinding? {
        ScreenBinding(window:Window(id:id,bounds:bounds),displays:screens,pointer:pointer,visible:visible)
    }
    let saved = bind()!
    let centre = CGPoint(x:720,y:450)
    check(saved.clickLocation == nil && saved.scrollLocation == centre,"other display scroll fallback")
    let interior = bind(pointer:CGPoint(x:100,y:720))!
    check(interior.scrollLocation == CGPoint(x:100,y:180) && interior.clickLocation == interior.scrollLocation,"shared interior hit")
    let edge = bind(pointer:CGPoint(x:15,y:890))!
    check(edge.clickLocation == CGPoint(x:15,y:10) && edge.scrollLocation == centre,"toolbar scroll fallback")
    let invisible = bind(pointer:CGPoint(x:100,y:720),visible:false)!
    check(invisible.clickLocation == nil && invisible.scrollLocation == centre,"hidden pointer cannot click")
    let tiny = bind(CGRect(x:0,y:0,width:30,height:50),pointer:CGPoint(x:13,y:880))!
    check(tiny.scrollLocation == CGPoint(x:15,y:25),"tiny window scroll fallback")
    let leftTip = bind(CGRect(x:-1900,y:0,width:800,height:900),pointer:CGPoint(x:-1400,y:320))!
    check(leftTip.scrollLocation == CGPoint(x:-1400,y:580),"mixed scale scroll location")
    check(saved.matches(window:window,displays:screens),"fullscreen spans menu bar and Dock")
    check(saved.matchesPointer(point,visible:true),"Proxa pointer on another display")
    check(!saved.matchesPointer(CGPoint(x:-1600.5,y:42),visible:true),"subpoint movement")
    check(!saved.matchesPointer(point,visible:false),"pointer hidden")
    check(!saved.matchesPointer(CGPoint(x:CGFloat.nan,y:42),visible:true),"nonfinite pointer")
    check(bind(pointer:.zero,visible:false) != nil,"hidden pointer sentinel")
    let stale = CGPoint(x:1500,y:90)
    let hidden = bind(pointer:stale,visible:false)!
    check(hidden.matchesPointer(.zero,visible:false),"hidden scroll ignores disconnected pointer")
    check(!hidden.matchesPointer(point,visible:true),"newly shown pointer changes scroll destination")
    let offscreen = bind(pointer:stale)
    check(offscreen?.matches(window:window,displays:screens) == true,"pointer does not block window commands")
    check(offscreen?.matchesPointer(stale,visible:true) == false,"stale offscreen pointer")
    check(bind(CGRect(x:-1800,y:1000,width:100,height:60)) != nil,"left display extends below primary")
    check(bind(CGRect(x:80,y:-1900,width:100,height:40)) != nil,"portrait display above primary")
    check(bind(CGRect(x:-10,y:700,width:50,height:100)) != nil,"mixed scale spanning window")
    check(bind(CGRect(x:-100,y:-100,width:100,height:100)) == nil,"touching boundaries has no area")
    check(bind(CGRect(x:0,y:900,width:800,height:50)) == nil,"missing display below primary")
    check(bind(id:0) == nil && bind(pointer:CGPoint(x:CGFloat.infinity,y:0)) == nil,"invalid window or pointer")
    for rect in [CGRect.null,.zero,.infinite,CGRect(x:0,y:0,width:-100,height:90),
                 CGRect(x:CGFloat.nan,y:0,width:90,height:60)] {
        check(bind(rect) == nil,"invalid window geometry")
        check(!ScreenBinding.valid([primary(frame:rect)]),"invalid display geometry")
        check(!ScreenBinding.valid([primary(visible:rect)]),"invalid visible bounds")
    }
    for invalid in [[],[primary(0)],[primary(),primary(2)],[screens[1],primary()],
                    [primary(),primary(1,frame:left,visible:left)],
                    [primary(visible:safe.offsetBy(dx:-1,dy:0))],[primary(scale:0)],[primary(scale:.infinity)],
                    [primary(scale:.nan)],[primary(rotation:.nan)],[primary(rotation:45)]] {
        check(!ScreenBinding.valid(invalid),"ambiguous or invalid display metadata")
    }
    for replacement in [primary(4),primary(scale:1),primary(rotation:180),
                        primary(visible:safe.insetBy(dx:0,dy:1)),primary(frame:full.insetBy(dx:0,dy:-1))] {
        check(!saved.matches(window:window,displays:[replacement]+screens.dropFirst()),"display or safe area changed")
    }
    check(!saved.matches(window:window,displays:[primary()]),"secondary disconnected")
    for changed in [nil,Window(id:43,bounds:full),Window(id:42,bounds:full.offsetBy(dx:1,dy:0)),
                    Window(id:42,bounds:full.insetBy(dx:0,dy:3))] {
        check(!saved.matches(window:changed,displays:screens),"window missing, replaced, moved or resized")
    }
}
