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
    /// The window holding the mark is on screen and not covered (`WindowShownReader`).
    @MarkState private var shown = true
    @ObservedObject private var power = ScreenPower.shared
    private struct Signal: Equatable {
        let state: ProxaState
        let level: Double
    }
    private var still: Bool { reduced || quiet || forceStill }

    /// How often to redraw (core/MarkFrameRate.swift, installed by the app). Idle is slow; nothing moves while the
    /// window is hidden or covered, the screen is locked or asleep, or, at idle, in Low Power Mode.
    private var pace: MarkPace {
        let activity: MarkPaceFacts.Activity
        if state.settles { activity = settled ? .settled : .moving } else if state == .idle { activity = .idle } else { activity = .moving }
        return MarkPacing.rule(MarkPaceFacts(activity: activity, still: still, visible: shown, screenLocked: power.screenLocked,
                                             displaysAsleep: power.displaysAsleep, lowPower: power.lowPower))
    }

    var body: some View {
        let pace = self.pace
        TimelineView(.animation(minimumInterval:pace.interval,paused:pace.paused)) { tick in
            let seconds = motion.frameTime(tick.date, state:state, settled:settled)
            MarkFrame(state:state,seconds:seconds,level:level,still:still,
                      high:contrast == .increased,origin:motion.origin,yaw:yaw,pitch:pitch)
        }
        .background(WindowShownReader { shown = $0 })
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
            target[i].listeningWeight += (src.listeningWeight-dst.listeningWeight)*remaining
            target[i].blade += (src.blade-dst.blade)*remaining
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
        // Only a nearly complete branded silhouette has safe contour topology.
        // Blend through the ordinary stroke renderer during unrelated morphs.
        let coverage = min(1,max(0,((points.first?.blade ?? 0)-0.86)/0.14))
        ctx.clip(to:disc)
        if coverage > 0 {
            let light = sin(t*1.4 + yaw*2 + pitch)
            // Use the interpolated waveform opacity so the meter also fades
            // continuously through an interrupted listening transition.
            let listening = points[0].listeningWeight
            let strength = nodes[96].a * listening
            if strength > 0 {
                let power = max(0,min(1,(strength-0.72)/0.28))
                var meter = Path()
                for index in 0..<48 {
                    let angle = Double(index)*Double.pi/24
                    let x = cos(angle), y = sin(angle)
                    guard abs(y) > 0.28 else { continue }
                    let length = 1.4 + power*(3.2 + 2.4*sin(angle*6-t*6))
                    meter.move(to:CGPoint(x:x*29,y:y*29))
                    meter.addLine(to:CGPoint(x:x*(29+length),y:y*(29+length)))
                }
                let tint = high ? Color.white : MarkPalette.aqua
                ctx.stroke(meter,with:.color(tint.opacity(coverage*strength*(high ? 1 : 0.78))),
                           style:StrokeStyle(lineWidth:1.65,lineCap:.round))
            }
            for range in [40..<68,68..<96,0..<40] {
                drawBlade(&ctx,nodes:nodes,range:range,light:light,strength:coverage,listening:listening)
            }
        }
        let first = coverage == 1 ? 96 : 0
        if first == 96 && nodes[first].a == 0 { return }
        let order = (first..<nodes.count).sorted { nodes[$0].z == nodes[$1].z ? $0 < $1 : nodes[$0].z < nodes[$1].z }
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
        if !high {
            for i in order where nodes[i].a > 0.04 {
                let n = nodes[i]
                ctx.stroke(span(i),with:.color(base.opacity(n.a*0.10*(i < 96 ? 1-coverage : 1))),style:StrokeStyle(lineWidth:n.r*3.8,lineCap:.round))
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
            ctx.opacity = n.a * (high ? 1 : intensity) * (i < 96 ? 1-coverage : 1)
            ctx.stroke(path,with:high ? .color(.white) : .linearGradient(tint,startPoint:start,endPoint:end),
                       style:StrokeStyle(lineWidth:2*r,lineCap:.round))
        }
    }

    /// A closed strip follows each projected centreline. Each edge and its
    /// reflection share normals, so the highlight stays on the blade in orbit.
    private func drawBlade(_ context: inout GraphicsContext, nodes: [Node],
                           range: Range<Int>, light: Double, strength: Double, listening: Double) {
        var ctx = context
        ctx.opacity = strength
        var centres = [CGPoint]()
        var normals = [CGPoint]()
        centres.reserveCapacity(range.count)
        normals.reserveCapacity(range.count)
        for i in range {
            let before = nodes[max(range.lowerBound,i-1)].p
            let after = nodes[min(range.upperBound-1,i+1)].p
            let dx = after.x-before.x, dy = after.y-before.y
            let length = hypot(dx,dy)
            let u = Double(i-range.lowerBound)/Double(range.count-1)
            let tip = min(1, min(u,1-u)*12)
            let width = nodes[i].r * (high ? 1.42 : 1.32) * tip
            centres.append(nodes[i].p)
            normals.append(length < 0.001 ? .zero : CGPoint(x:-dy*width/length,y:dx*width/length))
        }
        func edge(_ i:Int, _ offset:Double) -> CGPoint {
            CGPoint(x:centres[i].x+normals[i].x*offset,y:centres[i].y+normals[i].y*offset)
        }
        func strip(_ low:Double,_ high:Double) -> Path {
            var path = Path()
            path.move(to:edge(0,low))
            for i in centres.indices.dropFirst() { path.addLine(to:edge(i,low)) }
            for i in centres.indices.reversed() { path.addLine(to:edge(i,high)) }
            path.closeSubpath()
            return path
        }
        let body = strip(-1,1)
        if high {
            ctx.fill(body,with:.color(.white))
            return
        }
        let gleam = MarkPalette.cyan
        let deep = Color.proxaBlue
        let top = CGPoint(x:-25+light*9,y:-36)
        let bottom = CGPoint(x:22,y:34)
        let bodyTint = Gradient(colors:[deep,gleam,MarkPalette.ink,deep,gleam])
        ctx.fill(strip(-1.32,1.32),with:.color(gleam.opacity(0.10)))
        ctx.fill(body,with:.linearGradient(bodyTint,startPoint:top,endPoint:bottom))
        let sheen = Gradient(colors:[.white,gleam,deep.opacity(0.5),MarkPalette.aqua,.white])
        ctx.fill(strip(-0.92,0.34),with:.linearGradient(sheen,startPoint:top,endPoint:bottom))
        if listening > 0 {
            let wash = Gradient(colors:[.proxaSeaGlass,MarkPalette.aqua.opacity(0.34),.proxaSeaGlass])
            var reflection = ctx
            reflection.opacity *= listening*0.82
            reflection.fill(body,with:.linearGradient(wash,startPoint:top,endPoint:bottom))
        }
        let glint = CGPoint(x:light*19,y:-10+light*11)
        ctx.fill(strip(-0.84,-0.59),with:.radialGradient(Gradient(colors:[.white,gleam.opacity(0.32),.white.opacity(0.8)]),
                 center:glint,startRadius:1,endRadius:32))
        ctx.fill(strip(0.60,0.87),with:.linearGradient(Gradient(colors:[gleam,.white.opacity(0.22),MarkPalette.haze]),
                 startPoint:top,endPoint:bottom))
        ctx.stroke(body,with:.linearGradient(Gradient(colors:[.white,gleam.opacity(0.44),.white.opacity(0.8)]),
                   startPoint:top,endPoint:bottom),lineWidth:0.62)
    }
}
