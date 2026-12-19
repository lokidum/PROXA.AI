import Foundation

struct RibbonPoint: Sendable {
    var pos: SIMD3<Double>
    var radius: Double
    var alpha: Double
    var strand: Int
    var blade: Double = 0
    var listeningWeight: Double = 0
}

/// Centred, y down. Every pose has the same sample budget. Paths only join
/// within a strand, including the explicit closing sample of each ring.
enum ProxaGeometry {
    static let count = 144

    static func points(for state: ProxaState, t: Double, audioLevel: Double) -> [RibbonPoint] {
        let time = t.isFinite ? max(0, min(t, 1e12)) : 0
        let level = audioLevel.isFinite ? min(1, max(0, audioLevel)) : 0
        let pi = Double.pi, tau = 2 * pi
        let arrival = 1 - pow(max(0, 1 - time / 0.55), 3)
        var result = [RibbonPoint]()
        result.reserveCapacity(count)
        var id = 0
        func sample(_ n: Int, _ f: (Double) -> RibbonPoint) {
            for i in 0..<n { result.append(f(Double(i) / Double(n - 1))) }
            id += 1
        }
        func p(_ x: Double, _ y: Double, _ z: Double, _ r: Double, _ a: Double = 1) -> RibbonPoint {
            RibbonPoint(pos: .init(x, y, z), radius: r, alpha: a, strand: id)
        }
        func cycle(_ x: Double) -> Double { x - floor(x) }
        func ring(_ n: Int, _ r: Double, _ w: Double, _ opacity: Double = 1,
                  x: Double = 0, y: Double = 0) {
            sample(n) { u in p(x + r*cos(tau*u), y + r*sin(tau*u), -0.08, w, opacity) }
        }
        func line(_ n: Int, _ coordinates: [(Double, Double)], _ width: Double,
                  _ progress: Double = 1) {
            sample(n) { u in
                let k = u * progress * Double(coordinates.count - 1)
                let index = min(Int(k), coordinates.count - 2)
                let fraction = k - Double(index)
                let a = coordinates[index], b = coordinates[index + 1]
                return p(a.0 + (b.0-a.0)*fraction, a.1 + (b.1-a.1)*fraction, 0.1, width)
            }
        }
        switch state {
        case .idle, .listening:
            let listening = state == .listening
            let breath = (1 - cos(time*pi/2)) / 2
            let size = listening ? 0.64 + 0.025*level : 0.97 + 0.05*breath
            // The stem and two crescents share the same winding and point
            // identities in both poses. Leave the centre of the eye open.
            func curve(_ u: Double, _ a: SIMD2<Double>, _ b: SIMD2<Double>,
                       _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> SIMD2<Double> {
                let v = 1 - u
                let first = a*(v*v*v) + b*(3*v*v*u)
                let last = c*(3*v*u*u) + d*(u*u*u)
                return first + last
            }
            func blade(_ position: SIMD2<Double>, _ u: Double, _ depth: Double) -> RibbonPoint {
                let z = depth + 0.065*sin(tau*u + time*0.85)
                let width = 0.026 + 0.098*pow(max(0, sin(pi*u)), 0.78)
                var point = p(position.x*size, position.y*size, z, max(0.025, width*min(1,size)))
                point.blade = 1
                point.listeningWeight = listening ? 1 : 0
                return point
            }
            sample(40) { u in
                let position = u < 0.58
                    ? curve(u/0.58, [-0.52,0.88], [-0.27,0.69], [-0.49,0.30], [-0.39,-0.04])
                    : curve((u-0.58)/0.42, [-0.39,-0.04], [-0.32,-0.29], [-0.14,-0.45], [0.07,-0.41])
                return blade(position, u, 0.10)
            }
            for side in [1.0, -1.0] {
                sample(28) { u in
                    let arc = u < 0.56
                        ? curve(u/0.56, [-0.78,0.19], [-0.83,-0.29], [-0.55,-0.72], [-0.10,-0.72])
                        : curve((u-0.56)/0.44, [-0.10,-0.72], [0.24,-0.72], [0.47,-0.45], [0.29,-0.16])
                    let centre = SIMD2<Double>(0,-0.17)
                    return blade(centre + (arc-centre)*side, u, -0.04)
                }
            }
            // Keep the hidden flanks in place so the waveform grows from
            // silence without crossing the logo when listening starts.
            for side in [-1.0, 1.0] {
                sample(24) { u in
                    let envelope = sin(pi*u)
                    let wave = sin(4*pi*u + time*6)
                    let amplitude = listening ? level*0.24 : 0
                    return p(side*(0.59 + 0.39*u), amplitude*envelope*wave, 0,
                             0.026 + 0.008*envelope, listening ? 0.72 + 0.28*level : 0)
                }
            }
        case .offline:
            let size = 0.88, alpha = 0.68
            sample(32) { u in
                p(size * (-0.34 - 0.06*sin(pi*u)), size * (-0.22 + u*1.12),
                  sin(u*pi)*0.14, 0.11 - 0.08*u, alpha)
            }
            for arm in 0..<2 {
                sample(44) { u in
                    let angle = u*pi*1.44 + Double(arm)*pi - 0.6
                    let radius = 0.155 + u*0.49
                    let z = 0.18*sin(angle*2)
                    return p(size*(0.04 + radius*cos(angle)), size*(-0.22 + radius*sin(angle)),
                             z, 0.025 + 0.079*sin(pi*u), alpha)
                }
            }
            line(24, [(-0.64,0.61),(0.64,-0.61)], 0.052, arrival)
        case .transcribing:
            sample(96) { u in
                p(1.84*u-0.92, -0.1 + 0.29*sin(tau*1.65*u - 4*time)*sin(u*pi),
                  0.12*cos(tau*u - 2*time), 0.062)
            }
            for i in 0..<4 {
                let f = cycle(time*0.32 + Double(i)/4 + 0.125)
                sample(12) { u in p(1.6*f - 0.9 + 0.2*u, 0.43, 0, 0.049, sin(pi*f)) }
            }
        case .thinking:
            for i in 0..<3 {
                let k = Double(i)
                let tilt = 1.15 + 0.21*sin(time*1.2 + k)
                let spin = time*(0.58 + 0.09*k) + k*pi/3
                sample(48) { u in
                    let x = 0.78*cos(tau*u), y = 0.78*sin(tau*u)
                    let projected = y*cos(tilt)
                    return p(x*cos(spin) - projected*sin(spin), x*sin(spin) + projected*cos(spin),
                             y*sin(tilt), 0.036)
                }
            }
        case .researching:
            for i in 0..<3 {
                let f = cycle(time*0.46 + Double(i)/3 + 0.11)
                ring(36, 0.12 + 0.8*f, 0.033, sin(pi*f))
            }
            let a = time*2.4 - 0.72
            line(18, [(0,0),(0.86*cos(a),0.86*sin(a))], 0.038)
            for (x,y) in [(0.48,-0.34),(-0.36,-0.2),(0.12,0.53)] {
                let light = pow((1 + cos(a - atan2(y,x)))/2, 6)
                sample(6) { u in p(x + 0.018*u, y, 0.2, 0.055 + 0.022*light, 0.55 + 0.45*light) }
            }
        case .driving:
            let f = cycle(time/1.65)
            let drift = 0.12*pow(sin(pi*f),2)
            let arrow = [(-0.34,-0.39),(-0.19,0.57),(0.05,0.34),(0.31,0.72),
                         (0.5,0.59),(0.24,0.2),(0.58,0.11),(-0.34,-0.39)]
            line(92, arrow.map { ($0.0+drift, $0.1-drift) }, 0.06)
            ring(52, 0.09 + 0.39*f, 0.04, sin(pi*f), x:-0.34+drift, y:-0.39-drift)
        case .working:
            sample(144) { u in
                let a = tau*2.25*u - time*4
                let h = 0.19*sin(a) + 0.46*pow(max(0, sin(a)), 17) - 0.26*pow(max(0, sin(a-0.63)), 12)
                return p(1.84*u-0.92, -sin(pi*u)*h, 0.14*cos(a), 0.05)
            }
        case .waiting:
            ring(72, 0.8 + 0.04*sin(time*2.5), 0.047)
            sample(46) { u in
                let a = pi + 1.39*pi*u
                return p(0.26*cos(a), -0.2 + 0.24*sin(a), 0.12, 0.075)
            }
            line(18, [(0.088,0.026),(0,0.1),(0,0.18)], 0.075)
            sample(8) { u in p(0, 0.42+0.012*u, 0.12, 0.084) }
        case .stuck:
            line(69, [(0.31,-0.54),(0.85,0),(0.31,0.54),(-0.23,0),(0.31,-0.54)], 0.048)
            line(49, [(-0.91,0),(-0.75,0),(-0.62,-0.23),(-0.5,0.2),(-0.37,0)], 0.043, arrival)
            line(18, [(0.31,-0.22),(0.31,0.04)], 0.062)
            line(8, [(0.31,0.22),(0.31,0.23)], 0.064)
        case .done:
            let f = min(1, time/1.1)
            ring(52, 0.68, 0.05)
            ring(48, 0.69 + 0.26*f, 0.03, 1-f)
            line(44, [(-0.36,0),(-0.11,0.25),(0.37,-0.26)], 0.083, arrival)
        case .paused:
            for side in [-1.0,1.0] {
                let x = side*(0.67 + 0.08*(1-arrival))
                line(40, [(x-side*0.17,-0.47),(x,-0.47),(x,0.47),(x-side*0.17,0.47)], 0.041)
                line(32, [(side*0.19,-0.29),(side*0.19,0.29)], 0.094)
            }
        }
        assert(result.count == count)
        return result
    }
}
