import CoreGraphics
import Foundation

func checkAgentGeometry() {
    let main = ScreenBinding.Display(id:1,frame:CGRect(x:0,y:0,width:1200,height:900),
        visible:CGRect(x:20,y:40,width:1180,height:830),scale:2,rotation:0)
    let left = ScreenBinding.Display(id:2,frame:CGRect(x:-800,y:0,width:800,height:900),
        visible:CGRect(x:-800,y:0,width:800,height:880),scale:1,rotation:90)
    let above = ScreenBinding.Display(id:3,frame:CGRect(x:0,y:900,width:1000,height:800),
        visible:CGRect(x:0,y:900,width:1000,height:780),scale:1,rotation:0)
    let start = CGRect(x:100,y:100,width:500,height:400)
    func result(_ op:String,_ args:[Any],from frame:CGRect? = nil) -> CGRect? {
        let binding = ScreenBinding(window:.init(id:42,bounds:frame ?? start),displays:[main,left,above],
                                    pointer:.zero,visible:false)!
        let data = try! JSONSerialization.data(withJSONObject:[UUID().uuidString,op] + args)
        return AgentGeometry.destination(for:try! AgentStep.decode(data),in:binding)
    }
    for (name,x,y) in [("left",20,100),("right",700,100),("top",100,30),("bottom",100,460),("centre",360,245)] {
        check(result("moveWindow",[name]) == CGRect(x:x,y:y,width:500,height:400),"move within visible bounds")
    }
    check(result("moveToDisplay",[2]) == CGRect(x:-650,y:260,width:500,height:400),"negative display in points")
    check(result("moveWindow",["display",3]) == CGRect(x:250,y:-590,width:500,height:400),"display above primary")
    check(result("moveToDisplay",[1]) == nil && result("moveToDisplay",[4]) == nil,"same or disconnected screen")
    check(result("moveWindow",["left"],from:CGRect(x:20,y:100,width:500,height:400)) == nil,"reject no-op")
    check(result("moveWindow",["right"],from:CGRect(x:-250,y:100,width:500,height:400)) == nil,"refuse tied overlap")
    check(result("moveWindow",["right"],from:CGRect(x:-450,y:100,width:500,height:400)) ==
          CGRect(x:-500,y:100,width:500,height:400),"majority display chooses the edge")
    check(result("moveToDisplay",[2],from:CGRect(x:100,y:100,width:900,height:400)) == nil,"move never shrinks")
    for (name,width) in [("half",590),("third",393),("full",1180)] {
        check(result("resizeWindow",[name]) == CGRect(x:20,y:30,width:width,height:830),"visible screen fraction")
    }
    check(result("resizeWindow",["size",1150,810]) == CGRect(x:50,y:50,width:1150,height:810),"fit explicit size")
    check(result("resizeWindow",["size",1200,900]) == nil,"menu bar and Dock remain clear")
    check(result("zoomWindow",[]) == CGRect(x:20,y:30,width:1180,height:830),"window zoom leaves menu bar and Dock visible")
    check(result("undo",[]) == nil,"undo requires verified geometry")
    let end = CGRect(x:20,y:30,width:400,height:830)
    check(AgentGeometry.stages(from:start,to:end) == [CGRect(x:100,y:100,width:400,height:400),
        CGRect(x:20,y:30,width:400,height:400),end],"shrink before moving and grow afterwards")
    check(AgentGeometry.stages(from:start,to:start).isEmpty,"no write without change")
    for target in [end,start.offsetBy(dx:-50,dy:0),CGRect(x:100,y:100,width:250,height:200)] {
        for (from,to) in [(start,target),(target,start)] {
            var prior = from
            let stages = AgentGeometry.stages(from:from,to:to)
            for frame in stages {
                check((prior.origin == frame.origin) != (prior.size == frame.size),"one attribute per write")
                prior = frame
            }
            check(stages.last == to && stages.count <= 3,"forward and undo recover exact frame")
        }
    }
}
