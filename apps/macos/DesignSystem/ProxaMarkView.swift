import SwiftUI

private typealias MarkState<Value> = SwiftUI.State<Value>

struct ProxaMarkView: View {
    let state: ProxaState
    var level: Double = 0
    var forceStill = false
    var yaw: Double = 0
    var pitch: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("proxa.coach.reduce") private var quiet = false
    @MarkState private var motion = MarkTransition()
    @MarkState private var settled = false
    private struct Signal: Equatable {
        let state: ProxaState
        let level: Double
    }
    private var still: Bool { reduced || quiet || forceStill }

    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/60,paused:still || settled)) { tick in
            let seconds = motion.frameTime(tick.date, state:state, settled:settled)
            MarkFrame(state:state,seconds:seconds,level:level,still:still,
                      high:contrast == .increased,origin:motion.origin,yaw:yaw,pitch:pitch)
        }
        .onChange(of:Signal(state:state,level:level)) { old,new in
            guard old.state != new.state else { return }
            settled = false
            motion.change(from:old.state,to:new.state,at:Date(),level:old.level,still:still)
        }
        .onChange(of:still) { _,_ in motion = MarkTransition() }
        .task(id:state) {
            guard state.settles else { return }
            do { try await Task.sleep(for:.milliseconds(1200)) } catch { return }
            settled = true
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Text(state.label))
    }
}

/// Indices retain their identity through interruption. Depth sorting is draw-only.
struct MarkTransition {
    static let restingTime = 1.15
    var start = Date()
    func frameTime(_ date: Date, state: ProxaState, settled: Bool) -> Double {
        // A paused timeline can keep an old date when the motion preference changes.
        settled && state.settles ? Self.restingTime : elapsed(date)
    }
    var origin: [RibbonPoint] = []
    func elapsed(_ date:Date) -> Double { max(0,date.timeIntervalSince(start)) }

    mutating func change(from old:ProxaState,to new:ProxaState,at date:Date,level:Double,still:Bool) {
        let instant = still || new == .stuck || new == .paused
        origin = instant ? [] : Self.sample(old,elapsed(date),level,origin)
        start = date
    }

    static func sample(_ state:ProxaState,_ time:Double,_ level:Double,_ previous:[RibbonPoint]) -> [RibbonPoint] {
        let safe = level.isFinite ? min(1,max(0,level)) : 0
        let t = state.settles ? min(time,Self.restingTime) : time
        var target = ProxaGeometry.points(for:state,t:t,audioLevel:safe)
        guard time < 0.45, previous.count == target.count else { return target }
        let remaining = pow(1-time/0.45,3)
        for i in target.indices {
            let src = previous[i], dst = target[i]
            target[i].pos = dst.pos + (src.pos-dst.pos)*remaining
            target[i].alpha += (src.alpha-dst.alpha)*remaining
            target[i].radius += (src.radius-dst.radius)*remaining
            if remaining > 0.5 { target[i].strand = src.strand }
        }
        return target
    }
}

struct MarkFrame: View {
    let state: ProxaState
    let seconds: Double
    let level: Double
    var still = false
    var high = false
    var origin: [RibbonPoint] = []
    var yaw: Double = 0
    var pitch: Double = 0

    var body: some View {
        Canvas { ctx,size in
            let side = min(size.width,size.height)
            ctx.translateBy(x:size.width/2,y:size.height/2)
            ctx.scaleBy(x:side/100,y:side/100)
            let time = still ? (state.settles ? MarkTransition.restingTime : 0.0) : max(0,seconds)
            let t = state.settles ? min(MarkTransition.restingTime,time) : time
            let points = MarkTransition.sample(state,t,still ? 0.72 : level,still ? [] : origin)
            draw(&ctx,points,t)
        }.aspectRatio(1,contentMode:.fit)
    }

    private struct Node {
        let p:CGPoint
        let z,r,a:Double
        let strand:Int
    }

    private func draw(_ ctx:inout GraphicsContext,_ points:[RibbonPoint],_ t:Double) {
        let base = high ? Color.white : state.tint
        let edge = high ? Color.white : state.edge
        let disc = Path(ellipseIn:CGRect(x:-49,y:-49,width:98,height:98))
        ctx.fill(disc,with:.color(MarkPalette.ink))
        if !high {
            ctx.fill(disc,with:.radialGradient(Gradient(colors:[base.opacity(0.32),.clear]),
                center:CGPoint(x:-8,y:-13),startRadius:1,endRadius:59))
        }
        let rim = Gradient(colors:[.white.opacity(0.82),edge.opacity(0.38),base.opacity(0.13),edge.opacity(0.64)])
        ctx.stroke(disc,with:.linearGradient(rim,startPoint:CGPoint(x:-25,y:-42),endPoint:CGPoint(x:23,y:44)),lineWidth:1.6)
        let spin = still || state.settles ? 0 : sin(t*0.85)*0.13
        let y = yaw + spin, x = pitch + spin*0.48
        let cy = cos(y), sy = sin(y), cx = cos(x), sx = sin(x)
        let nodes = points.map { sample -> Node in
            let p = sample.pos
            let rx = p.x*cy+p.z*sy, rz = p.z*cy-p.x*sy
            let ry = p.y*cx-rz*sx, z = p.y*sx+rz*cx
            let scale = 42*2.6/max(1.4,2.6-z)
            return Node(p:CGPoint(x:rx*scale,y:ry*scale),z:z,r:sample.radius*scale,a:sample.alpha,strand:sample.strand)
        }
        let order = nodes.indices.sorted { nodes[$0].z == nodes[$1].z ? $0 < $1 : nodes[$0].z < nodes[$1].z }
        // Draw connected spans with rounded joins. Never bridge separate ribbons.
        func span(_ i:Int) -> Path {
            let n = nodes[i]
            var line = Path()
            line.move(to:n.p)
            if i+1 < nodes.count {
                let b = nodes[i+1]
                if n.strand == b.strand && b.a > 0.02 && hypot(b.p.x-n.p.x,b.p.y-n.p.y) < 10 {
                    line.addLine(to:b.p)
                    return line
                }
            }
            line.addLine(to:CGPoint(x:n.p.x+0.01,y:n.p.y))
            return line
        }
        ctx.clip(to:disc)
        if !high {
            for i in order where nodes[i].a > 0.04 {
                let n = nodes[i]
                ctx.stroke(span(i),with:.color(base.opacity(n.a*0.10)),style:StrokeStyle(lineWidth:n.r*3.8,lineCap:.round))
            }
        }
        let tint = Gradient(colors:[edge,.white,base,base.opacity(0.72)])
        for i in order where nodes[i].a > 0.02 {
            let n = nodes[i], r = max(0.45,n.r)
            let intensity = min(1,max(0.42,0.8+n.z*0.48))
            let path = span(i)
            // Light across the ribbon normal so highlights follow bends continuously.
            let before = i > 0 && nodes[i-1].strand == n.strand ? nodes[i-1].p : n.p
            let after = i+1 < nodes.count && nodes[i+1].strand == n.strand ? nodes[i+1].p : n.p
            let dx = after.x-before.x, dy = after.y-before.y
            let length = hypot(dx,dy)
            let nx = length > 0.001 ? -dy/length : 0.0
            let ny = length > 0.001 ? dx/length : 1.0
            let start = CGPoint(x:n.p.x-r*nx,y:n.p.y-r*ny)
            let end = CGPoint(x:n.p.x+r*nx,y:n.p.y+r*ny)
            ctx.opacity = n.a * (high ? 1 : intensity)
            ctx.stroke(path,with:high ? .color(.white) : .linearGradient(tint,startPoint:start,endPoint:end),
                       style:StrokeStyle(lineWidth:2*r,lineCap:.round))
        }
    }
}
