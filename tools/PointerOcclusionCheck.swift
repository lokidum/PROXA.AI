import AppKit

@main struct PointerOcclusionCheck {
    static func main() {
        let window = CGRect(x:-300,y:20,width:300,height:250)
        let strip = CGRect(x:-161,y:90,width:1,height:50)
        let a = CGPoint(x:-290,y:110), b = CGPoint(x:-10,y:110)
        func row(_ id:UInt32, _ pid:pid_t, _ bounds:CGRect, _ layer:Int = 0) -> [String:Any] {
            [kCGWindowBounds as String:bounds.dictionaryRepresentation,
             kCGWindowOwnerPID as String:pid,kCGWindowNumber as String:id,
             kCGWindowAlpha as String:1.0,kCGWindowLayer as String:layer]
        }
        let host = row(1,10,window), cover = row(2,20,strip,3)
        func stack(_ rows:[[String:Any]],pass:Bool = false) -> PointerOcclusion {
            PointerOcclusion.decode(rows,owner:20) { pass && $0 == 2 }
        }
        let blocked = stack([cover,host])
        precondition(blocked.target(a,pid:10)?.id == 1 && blocked.target(b,pid:10)?.id == 1)
        precondition(blocked.target(a,through:b,pid:10) == nil)
        precondition(blocked.target(b,through:a,pid:10) == nil)
        precondition(blocked.target(CGPoint(x:-161,y:100),pid:10) == nil)
        precondition(stack([cover,host],pass:true).target(a,through:b,pid:10)?.id == 1)
        precondition(stack([row(2,30,strip,3),host],pass:true).target(a,through:b,pid:10) == nil)
        precondition(stack([row(3,20,strip,3),host],pass:true).target(a,through:b,pid:10) == nil)
        precondition(stack([[:],host]).target(a,pid:10) == nil)
        precondition(stack([host,[:]]).target(a,pid:10)?.id == 1)
        precondition(stack([row(4,10,strip),host]).target(a,pid:10) == nil)
        var invisible = host
        invisible[kCGWindowAlpha as String] = 0.0
        precondition(stack([invisible]).target(a,pid:10) == nil)
        invisible[kCGWindowAlpha as String] = nil
        precondition(stack([invisible]).target(a,pid:10) == nil)
        let corner = CGPoint(x:-12,y:262)
        precondition(blocked.target(a,through:corner,pid:10)?.id == 1)
        precondition(blocked.target(CGPoint(x:-161,y:40),through:CGPoint(x:-161,y:150),pid:10) == nil)
        precondition(blocked.target(a,through:CGPoint(x:1,y:110),pid:10) == nil)
        print("Pointer occlusion, malformed rows, foreground changes and continuous drag paths passed")
    }
}
