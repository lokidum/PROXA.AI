import SwiftUI

struct ProxaMarkView: View {
    let state: ProxaState
    var level: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("proxa.coach.reduce") private var quiet = false

    var body: some View {
        MarkSequence(state: state, level: level, still: reduced || quiet, high: contrast == .increased)
            .id(state)
            .transition(.opacity)
            .animation(.easeOut(duration: reduced || quiet ? 0.12 : 0.2), value: state)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(state.label))
    }
}

private typealias MarkState<Value> = SwiftUI.State<Value>

private struct MarkSequence: View {
    let state: ProxaState
    let level: Double
    let still, high: Bool
    @MarkState private var start = Date()
    @MarkState private var settled = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: still || settled)) { tick in
            let elapsed = max(0, tick.date.timeIntervalSince(start))
            MarkFrame(state: state, seconds: still || settled ? 0 : elapsed,
                      level: level, still: still || settled, high: high)
        }
        .task(id: still) {
            guard state.settles, !still else { return }
            do { try await Task.sleep(for: .milliseconds(1150)) } catch { return }
            settled = true
        }
    }
}

/// A time sample of the same artwork for live animation, previews and regression tests.
struct MarkFrame: View {
    let state: ProxaState
    let seconds: Double
    let level: Double
    var still = false
    var high = false

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            ctx.translateBy(x: size.width/2, y: size.height/2)
            ctx.scaleBy(x: side/100, y: side/100)
            draw(&ctx)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func draw(_ ctx: inout GraphicsContext) {
        let t = still ? 0 : seconds
        let tint = high ? Color.white : state.tint
        let light = high ? Color.white : MarkPalette.haze
        let ink = MarkPalette.ink
        let tau = 2 * Double.pi
        let arrival = still ? 1 : 1 - pow(max(0, 1 - t/0.56), 3)
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func circle(_ r: Double, _ x: Double = 0, _ y: Double = 0) -> Path {
            Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
        }
        func line(_ points: [CGPoint]) -> Path {
            var p = Path()
            p.addLines(points)
            return p
        }
        func round(_ w: Double) -> StrokeStyle { StrokeStyle(lineWidth:w, lineCap:.round, lineJoin:.round) }
        func gradient(_ colours: [Color], _ y: Double = 32) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors:colours), startPoint:point(-14,-y), endPoint:point(12,y))
        }
        let shine = gradient([.white, light, tint, .white])
        ctx.fill(circle(49), with: .color(ink))
        if !high {
            ctx.fill(circle(49), with:.radialGradient(Gradient(colors:[tint.opacity(0.33), tint.opacity(0)]),
                                                      center:point(-9,-18), startRadius:0, endRadius:62))
        }
        ctx.stroke(circle(48.5), with:gradient([light.opacity(0.85), tint.opacity(0.18), light.opacity(0.5)],46),lineWidth:1.4)
        func mark(_ g: inout GraphicsContext, height: Double, x: Double = 0, y: Double = 0, turn: Double = 0) {
            let bounds = CGRect(x:x-height/2, y:y-height/2, width:height, height:height)
            let p = WaveRibbons(winding:turn).path(in:bounds)
            let a = sin(t * 1.57)
            let colours: [Color] = high ? [.white,.white] : [.white, tint, .white, tint, tint.opacity(0.65)]
            let fill = GraphicsContext.Shading.linearGradient(Gradient(colors:colours),
                startPoint:point(x-14,y-height*0.5+6*a),endPoint:point(x+11,y+height*0.52+6*a))
            g.fill(p,with:fill)
            g.stroke(p,with:.color(tint.opacity(0.9)),lineWidth:0.85)
        }
        switch state {
        case .idle:
            let breath = (1 - cos(t*tau/4))/2
            ctx.stroke(circle(38+4*breath),with:.color(tint.opacity(0.14+0.18*breath)),lineWidth:1.4)
            mark(&ctx,height:63+4*breath,turn:breath*0.08)
        case .listening:
            let power = still ? 0.65 : (level.isFinite ? min(1,max(0,level)) : 0)
            mark(&ctx,height:49,turn:power*0.14)
            var bars = Path()
            for i in 0..<40 {
                let angle = Double(i)*tau/40
                let amp = (0.5 + 0.5*cos(6*angle + t*7))*power
                let r = 33+10*amp
                let dx = cos(angle), dy = sin(angle)
                bars.move(to: point(30*dx,30*dy))
                bars.addLine(to: point(r*dx,r*dy))
            }
            ctx.stroke(bars,with:.color(tint),style:round(2.8))
        case .transcribing, .working:
            let writing = state == .transcribing
            if writing { mark(&ctx,height:38,x:-22,y:-6,turn:0.04*sin(t*3)) }
            var wave = Path()
            let start = writing ? -16.0 : -38.0
            for i in 0...72 {
                let f = Double(i)/72
                let angle = f*tau*(writing ? 1.25 : 2.3) - t*4
                let h = writing ? sin(angle)*11 : 12*sin(angle) + 12*pow(max(0,sin(angle)),7)
                let p = point(start+(37-start)*f,-sin(f*Double.pi)*h)
                if i == 0 { wave.move(to:p) } else { wave.addLine(to:p) }
            }
            ctx.stroke(wave,with:.color(tint.opacity(0.3)),style:round(9))
            ctx.stroke(wave,with:shine,style:round(4.4))
            if writing {
                for i in 0..<3 {
                    let f = (t*0.5+Double(i)/3+0.1).truncatingRemainder(dividingBy:1)
                    let pill = CGRect(x:-16+39*f,y:17,width:10,height:4)
                    ctx.fill(Path(roundedRect:pill,cornerRadius:2),with:.color(tint.opacity(still ? 1 : sin(f*Double.pi))))
                }
            }
        case .thinking:
            for i in 0..<3 {
                var orbit = ctx
                let n = Double(i)
                orbit.rotate(by:.radians(t*(0.55+0.2*n)+n*Double.pi/3))
                let ry = 13+4*sin(t*1.7+n)
                let ring = Path(ellipseIn:CGRect(x:-36,y:-ry,width:72,height:ry*2))
                orbit.stroke(ring,with:shine,lineWidth:3.3)
                orbit.fill(circle(3.4,36*cos(t*2+n),ry*sin(t*2+n)),with:.color(.white))
            }
            ctx.fill(circle(6+sin(t*3)),with:shine)
        case .researching:
            for i in 0..<2 {
                let f = (t*0.55+Double(i)/2+0.16).truncatingRemainder(dividingBy:1)
                ctx.stroke(circle(20+25*f),with:.color(tint.opacity(1-f)),lineWidth:2.4)
            }
            mark(&ctx,height:34)
            let angle = t*2-0.7
            ctx.stroke(line([point(18*cos(angle),18*sin(angle)),point(39*cos(angle),39*sin(angle))]),with:.color(tint),style:round(3))
            ctx.fill(circle(3.8,23,-19),with:.color(.white))
        case .driving:
            mark(&ctx,height:44,x:-12,y:-9,turn:0.06*sin(t*3))
            let f = still ? 0.45 : (t/1.6).truncatingRemainder(dividingBy:1)
            let move = pow(sin(f*Double.pi),2)*8
            ctx.translateBy(x:4+move,y:move-3)
            ctx.stroke(circle(6+18*f),with:.color(light.opacity(1-f)),lineWidth:2.5)
            let arrow = line([.zero,point(6,26),point(12,19),point(18,28),point(23,24),point(17,15),point(26,13),.zero])
            ctx.fill(arrow,with:.color(.white))
        case .waiting:
            mark(&ctx,height:54+sin(t*2.5)*2,x:-6,y:-3,turn:0.055*sin(t*2.5))
            ctx.fill(circle(15+sin(t*2.5),18,17),with:.color(tint))
            ctx.draw(Text("?").font(.system(size:23,weight:.bold,design:.rounded)).foregroundStyle(ink),at:point(18,17))
        case .stuck:
            let fracture = line([point(-37,4),point(-26,4),point(-20,-10),point(-13,11),point(-7,-1)])
            ctx.stroke(fracture.trimmedPath(from:0,to:arrival),with:.color(tint),style:round(4))
            ctx.translateBy(x:15,y:0)
            let diamond = line([point(0,-21),point(21,0),point(0,21),point(-21,0),point(0,-21)])
            ctx.stroke(diamond,with:.color(tint),style:round(4))
            ctx.draw(Text("!").font(.system(size:23,weight:.bold)).foregroundStyle(tint),at:.zero)
        case .done:
            let f = still ? 1 : min(1,t/1.1)
            ctx.stroke(circle(28+17*f),with:.color(tint.opacity(1-f)),lineWidth:3)
            ctx.stroke(circle(30),with:.color(tint),lineWidth:4.5)
            let check = line([point(-15,0),point(-5,10),point(16,-12)])
            ctx.stroke(check.trimmedPath(from:0,to:arrival),with:.color(.white),style:round(6))
        case .paused:
            for sign in [-1.0,1.0] {
                let x = sign*(31+6*(1-arrival))
                ctx.stroke(line([point(x-sign*7,-22),point(x,-22),point(x,22),point(x-sign*7,22)]),with:.color(tint),style:round(3.5))
                ctx.fill(Path(roundedRect:CGRect(x:sign*9-4,y:-16*arrival,width:8,height:32*arrival),cornerRadius:4),with:shine)
            }
        case .offline:
            mark(&ctx,height:57)
            let slash = line([point(-23,25),point(23,-25)]).trimmedPath(from:0,to:arrival)
            ctx.stroke(slash,with:.color(ink),style:round(10))
            ctx.stroke(slash,with:.color(tint),style:round(4))
        }
    }
}
