import Foundation

// Head and eye pointer: smoothing, fixation, snapping, hysteresis, dwell, the never press set, rest zones,
// pausing, grammar and the proofs that looking can never approve anything. No screen, microphone, camera or
// Accessibility access is used. Every trace is made by a fixed generator, so a failure repeats exactly.

private struct GazeRNG {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }
    mutating func signed(_ amount: Double) -> Double { (next() * 2 - 1) * amount }
}

private func gazeStill(_ at: CGPoint, jitter: Double, seconds: Double, rate: Double, from: Double, _ rng: inout GazeRNG) -> [GazeSample] {
    var out: [GazeSample] = []
    var t = from
    let end = from + seconds
    while t < end {
        let x = Double(at.x) + rng.signed(jitter)
        let y = Double(at.y) + rng.signed(jitter)
        out.append(GazeSample(time: t, point: CGPoint(x: x, y: y)))
        t += 1.0 / rate
    }
    return out
}

private func gazeSpread(_ points: [CGPoint]) -> Double {
    guard !points.isEmpty else { return 0 }
    let mx = points.map { Double($0.x) }.reduce(0, +) / Double(points.count)
    let my = points.map { Double($0.y) }.reduce(0, +) / Double(points.count)
    var sum = 0.0
    for p in points {
        let dx = Double(p.x) - mx
        let dy = Double(p.y) - my
        sum += dx * dx + dy * dy
    }
    return (sum / Double(points.count)).squareRoot()
}

private struct GazeTraceCase {
    let name: String
    let samples: [GazeSample]
}

private func gazeTraces() -> [GazeTraceCase] {
    var rng = GazeRNG(7)
    let a = CGPoint(x: 400, y: 300)
    let b = CGPoint(x: 900, y: 500)
    var cases: [GazeTraceCase] = []
    cases.append(GazeTraceCase(name: "still small jitter", samples: gazeStill(a, jitter: 3, seconds: 4, rate: 20, from: 0, &rng)))
    cases.append(GazeTraceCase(name: "still large jitter", samples: gazeStill(a, jitter: 8, seconds: 4, rate: 20, from: 0, &rng)))
    cases.append(GazeTraceCase(name: "still fast tracker", samples: gazeStill(a, jitter: 4, seconds: 3, rate: 100, from: 0, &rng)))
    cases.append(GazeTraceCase(name: "still slow tracker", samples: gazeStill(a, jitter: 4, seconds: 6, rate: 5, from: 0, &rng)))
    var drift: [GazeSample] = []
    for i in 0..<80 {
        let t = Double(i) * 0.05
        let px: Double = 400 + 4 * t + rng.signed(3)
        let py: Double = 300 + rng.signed(3)
        drift.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
    }
    cases.append(GazeTraceCase(name: "slow drift", samples: drift))
    var fast: [GazeSample] = []
    for i in 0..<80 {
        let t = Double(i) * 0.05
        let px: Double = 100 + 150 * t + rng.signed(3)
        let py: Double = 300 + rng.signed(3)
        fast.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
    }
    cases.append(GazeTraceCase(name: "fast drift", samples: fast))
    var saccade = gazeStill(a, jitter: 3, seconds: 1.5, rate: 20, from: 0, &rng)
    saccade += gazeStill(b, jitter: 3, seconds: 2, rate: 20, from: 1.5, &rng)
    cases.append(GazeTraceCase(name: "one saccade", samples: saccade))
    var many = gazeStill(a, jitter: 3, seconds: 1, rate: 20, from: 0, &rng)
    many += gazeStill(b, jitter: 3, seconds: 1, rate: 20, from: 1, &rng)
    many += gazeStill(a, jitter: 3, seconds: 1, rate: 20, from: 2, &rng)
    many += gazeStill(b, jitter: 3, seconds: 1, rate: 20, from: 3, &rng)
    cases.append(GazeTraceCase(name: "four saccades", samples: many))
    var gap = gazeStill(a, jitter: 3, seconds: 1, rate: 20, from: 0, &rng)
    gap += gazeStill(b, jitter: 3, seconds: 1, rate: 20, from: 1.8, &rng)
    cases.append(GazeTraceCase(name: "dropout of 0.8 seconds", samples: gap))
    var blink = gazeStill(a, jitter: 3, seconds: 1, rate: 20, from: 0, &rng)
    blink += gazeStill(a, jitter: 3, seconds: 1, rate: 20, from: 1.2, &rng)
    cases.append(GazeTraceCase(name: "dropout of 0.2 seconds", samples: blink))
    var nan = gazeStill(a, jitter: 3, seconds: 2, rate: 20, from: 0, &rng)
    for i in stride(from: 3, to: nan.count, by: 5) { nan[i] = GazeSample(time: nan[i].time, point: CGPoint(x: Double.nan, y: 300)) }
    cases.append(GazeTraceCase(name: "not a number readings", samples: nan))
    var inf = gazeStill(a, jitter: 3, seconds: 2, rate: 20, from: 0, &rng)
    for i in stride(from: 4, to: inf.count, by: 7) { inf[i] = GazeSample(time: inf[i].time, point: CGPoint(x: 300, y: Double.infinity)) }
    cases.append(GazeTraceCase(name: "infinite readings", samples: inf))
    var huge = gazeStill(a, jitter: 3, seconds: 2, rate: 20, from: 0, &rng)
    for i in stride(from: 6, to: huge.count, by: 9) { huge[i] = GazeSample(time: huge[i].time, point: CGPoint(x: 1e12, y: -1e12)) }
    cases.append(GazeTraceCase(name: "absurd readings", samples: huge))
    var twice = gazeStill(a, jitter: 3, seconds: 2, rate: 20, from: 0, &rng)
    twice += twice.suffix(10)
    cases.append(GazeTraceCase(name: "repeated timestamps", samples: twice))
    var back = gazeStill(a, jitter: 3, seconds: 2, rate: 20, from: 0, &rng)
    for i in stride(from: 8, to: back.count, by: 11) { back[i] = GazeSample(time: back[i].time - 5, point: back[i].point) }
    cases.append(GazeTraceCase(name: "time running backwards", samples: back))
    var spike = gazeStill(a, jitter: 2, seconds: 3, rate: 20, from: 0, &rng)
    spike[30] = GazeSample(time: spike[30].time, point: CGPoint(x: 1500, y: 900))
    cases.append(GazeTraceCase(name: "one wild reading", samples: spike))
    var spikes = gazeStill(a, jitter: 2, seconds: 3, rate: 20, from: 0, &rng)
    for i in stride(from: 10, to: spikes.count, by: 10) { spikes[i] = GazeSample(time: spikes[i].time, point: CGPoint(x: 0, y: 0)) }
    cases.append(GazeTraceCase(name: "a wild reading every half second", samples: spikes))
    var steps: [GazeSample] = []
    for i in 0..<60 {
        let t = Double(i) * 0.05
        let px: Double = 100 + 40 * Double(i / 10)
        let py: Double = 300 + rng.signed(2)
        steps.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
    }
    cases.append(GazeTraceCase(name: "staircase", samples: steps))
    var circle: [GazeSample] = []
    for i in 0..<100 {
        let t = Double(i) * 0.05
        let px: Double = 600 + 120 * cos(t * 3)
        let py: Double = 400 + 120 * sin(t * 3)
        circle.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
    }
    cases.append(GazeTraceCase(name: "slow circle", samples: circle))
    var negative = gazeStill(CGPoint(x: -700, y: 250), jitter: 4, seconds: 2, rate: 20, from: 0, &rng)
    negative += gazeStill(CGPoint(x: -300, y: -150), jitter: 4, seconds: 2, rate: 20, from: 2, &rng)
    cases.append(GazeTraceCase(name: "second screen with negative coordinates", samples: negative))
    let nothing: [GazeSample] = []
    cases.append(GazeTraceCase(name: "no readings", samples: nothing))
    var all: [GazeSample] = []
    for i in 0..<20 { all.append(GazeSample(time: Double(i) * 0.05, point: CGPoint(x: Double.nan, y: Double.nan))) }
    cases.append(GazeTraceCase(name: "only not a number", samples: all))
    var badTime = gazeStill(a, jitter: 3, seconds: 1, rate: 20, from: 0, &rng)
    badTime[5] = GazeSample(time: Double.nan, point: a)
    badTime[9] = GazeSample(time: Double.infinity, point: a)
    cases.append(GazeTraceCase(name: "not a number times", samples: badTime))
    var tremor: [GazeSample] = []
    for i in 0..<120 {
        let t = Double(i) * 0.05
        let px: Double = 400 + 6 * sin(t * 40)
        let py: Double = 300 + 6 * cos(t * 37)
        tremor.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
    }
    cases.append(GazeTraceCase(name: "tremor", samples: tremor))
    return cases
}

private func checkGazeFilter() {
    let traces = gazeTraces()
    check(traces.count >= 20, "at least twenty synthetic traces")
    for trace in traces {
        var filter = GazeFilter()
        var out: [CGPoint] = []
        var valid = 0
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for s in trace.samples {
            if let p = filter.feed(s) { out.append(p) }
            if GazeFilter.valid(s), abs(s.point.x) <= 1e6 {
                valid += 1
                minX = min(minX, Double(s.point.x)); maxX = max(maxX, Double(s.point.x))
                minY = min(minY, Double(s.point.y)); maxY = max(maxY, Double(s.point.y))
            }
        }
        check(out.count <= valid, "never more output than valid input: " + trace.name)
        check(out.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "every output is finite: " + trace.name)
        if !out.isEmpty {
            let inside = out.allSatisfy { Double($0.x) >= minX - 0.001 && Double($0.x) <= maxX + 0.001 && Double($0.y) >= minY - 0.001 && Double($0.y) <= maxY + 0.001 }
            check(inside, "the filter never leaves the hull of its input: " + trace.name)
        }
    }
    // Shake is removed where a fixation lives.
    for (name, jitter) in [("small", 3.0), ("large", 8.0)] {
        var rng = GazeRNG(11)
        let samples = gazeStill(CGPoint(x: 500, y: 500), jitter: jitter, seconds: 6, rate: 20, from: 0, &rng)
        var filter = GazeFilter()
        var raw: [CGPoint] = [], smooth: [CGPoint] = []
        for (i, s) in samples.enumerated() {
            let p = filter.feed(s)
            if i >= 20, let p { raw.append(s.point); smooth.append(p) }
        }
        check(gazeSpread(smooth) < gazeSpread(raw) * 0.6, "shake cut by at least 40 percent: " + name)
    }
    // A saccade is followed quickly and lands.
    var rng = GazeRNG(5)
    var jump = gazeStill(CGPoint(x: 200, y: 200), jitter: 2, seconds: 1.5, rate: 20, from: 0, &rng)
    jump += gazeStill(CGPoint(x: 1000, y: 600), jitter: 2, seconds: 2, rate: 20, from: 1.5, &rng)
    var filter = GazeFilter()
    var atHalf: CGPoint?
    var atEnd: CGPoint?
    for s in jump {
        let p = filter.feed(s)
        if abs(s.time - 2.0) < 0.026 { atHalf = p }
        if abs(s.time - 3.45) < 0.026 { atEnd = p }
    }
    if let atHalf { check(hypot(Double(atHalf.x) - 1000, Double(atHalf.y) - 600) < 90, "a saccade is mostly followed after half a second") }
    else { check(false, "a half second reading exists") }
    if let atEnd { check(hypot(Double(atEnd.x) - 1000, Double(atEnd.y) - 600) < 10, "a saccade lands") }
    else { check(false, "an end reading exists") }
    // One wild reading does not move the pointer.
    var filter2 = GazeFilter()
    var worst = 0.0
    var rng2 = GazeRNG(13)
    var wild = gazeStill(CGPoint(x: 400, y: 300), jitter: 2, seconds: 3, rate: 20, from: 0, &rng2)
    wild[30] = GazeSample(time: wild[30].time, point: CGPoint(x: 1500, y: 900))
    for s in wild {
        if let p = filter2.feed(s) { worst = max(worst, hypot(Double(p.x) - 400, Double(p.y) - 300)) }
    }
    check(worst < 12, "a single wild reading is thrown away")
    // A long gap restarts rather than dragging.
    var filter3 = GazeFilter()
    _ = filter3.feed(GazeSample(time: 0, point: CGPoint(x: 100, y: 100)))
    _ = filter3.feed(GazeSample(time: 0.05, point: CGPoint(x: 100, y: 100)))
    let after = filter3.feed(GazeSample(time: 1.0, point: CGPoint(x: 800, y: 700)))
    check(after == CGPoint(x: 800, y: 700), "a gap restarts the filter at the new reading")
    check(filter3.feed(GazeSample(time: 0.9, point: CGPoint(x: 0, y: 0))) == nil, "an old timestamp is refused")
    check(filter3.feed(GazeSample(time: 1.0, point: CGPoint(x: 0, y: 0))) == nil, "a repeated timestamp is refused")
    check(filter3.feed(GazeSample(time: Double.nan, point: .zero)) == nil, "a not a number time is refused")
    check(filter3.feed(GazeSample(time: 2, point: CGPoint(x: 2e6, y: 0))) == nil, "an absurd reading is refused")
    filter3.reset()
    check(filter3.current == nil, "reset forgets the pointer")
    check(1.0 / GazeSettings.sampleInterval <= GazeSettings.maxSamplesPerSecond, "sampling is at most thirty a second")
    check(GazeSettings.maxSamplesPerSecond == 30, "the ceiling is thirty")
}

private func checkGazeSettings() {
    check(GazeSettings.dwell(Double.nan) == 1.2 && GazeSettings.defaultDwell == 1.2, "dwell defaults to 1.2 seconds")
    check(GazeSettings.dwell(0.1) == 0.6 && GazeSettings.dwell(-4) == 0.6, "dwell has a floor of 0.6")
    check(GazeSettings.dwell(9) == 3.0 && GazeSettings.dwell(Double.infinity) == 1.2, "dwell has a ceiling of 3.0")
    check(GazeSettings.dwell(2.0) == 2.0, "a good dwell is kept")
    check(GazeSettings.tolerance(Double.nan) == 12 && GazeSettings.tolerance(-1) == 0 && GazeSettings.tolerance(400) == 40, "tolerance is bounded")
    check(GazeDwell(seconds: 0).seconds == 0.6 && GazeDwell(seconds: 99).seconds == 3.0, "a dwell clamps what it is given")
}

private func checkGazeFixation() {
    var rng = GazeRNG(21)
    var filter = GazeFilter()
    var detector = GazeFixationDetector()
    var first: Double?
    var last: GazeFixation?
    for s in gazeStill(CGPoint(x: 300, y: 300), jitter: 4, seconds: 2, rate: 20, from: 0, &rng) {
        guard let p = filter.feed(s) else { continue }
        if let f = detector.feed(time: s.time, point: p) {
            if first == nil { first = s.time }
            last = f
        }
    }
    check(first != nil && (first ?? 9) >= GazeSettings.fixationMinimum - 0.001, "a fixation needs the minimum time")
    if let last { check(hypot(Double(last.centre.x) - 300, Double(last.centre.y) - 300) < 3, "the fixation centre is the resting point") }
    else { check(false, "a resting pointer fixates") }
    // A jump starts a new candidate.
    var d = GazeFixationDetector()
    for i in 0..<10 { _ = d.feed(time: Double(i) * 0.05, point: CGPoint(x: 100, y: 100)) }
    check(d.feed(time: 0.5, point: CGPoint(x: 100, y: 100)) != nil, "ten steady readings fixate")
    check(d.feed(time: 0.55, point: CGPoint(x: 400, y: 100)) == nil, "a reading outside the radius ends the fixation")
    check(d.feed(time: 0.6, point: CGPoint(x: 400, y: 100)) == nil, "a new candidate is not yet a fixation")
    // Slow drift is followed and fast drift is not.
    var slow = GazeFixationDetector()
    var slowCount = 0
    for i in 0..<80 {
        let ti: Double = Double(i) * 0.05
        let px: Double = 100 + 3 * ti
        if slow.feed(time: ti, point: CGPoint(x: px, y: 100)) != nil { slowCount += 1 }
    }
    check(slowCount > 60, "slow drift stays a fixation")
    var quick = GazeFixationDetector()
    var quickCount = 0
    for i in 0..<80 {
        let ti: Double = Double(i) * 0.05
        let px: Double = 100 + 300 * ti
        if quick.feed(time: ti, point: CGPoint(x: px, y: 100)) != nil { quickCount += 1 }
    }
    check(quickCount == 0, "fast drift never fixates")
    // A gap restarts it.
    var gap = GazeFixationDetector()
    for i in 0..<10 { _ = gap.feed(time: Double(i) * 0.05, point: CGPoint(x: 5, y: 5)) }
    check(gap.feed(time: 5, point: CGPoint(x: 5, y: 5)) == nil, "a dropout restarts the fixation")
    check(gap.feed(time: Double.nan, point: .zero) == nil && gap.feed(time: 6, point: CGPoint(x: Double.nan, y: 0)) == nil, "bad readings are ignored")
}

private func gazeTarget(_ key: String, _ label: String, _ frame: CGRect, role: ScreenSnapshot.Role = .button,
                        source: ScreenSnapshot.Source = .ax, duplicated: Bool = false, enabled: Bool = true) -> GazeTarget {
    GazeTarget(key: key, index: 0, role: role, label: label, frame: frame, source: source,
               labelRisk: RiskTier.label(label), enabled: enabled, duplicated: duplicated)
}

private func checkGazeSnap() {
    let back = gazeTarget("a", "Back", CGRect(x: 100, y: 100, width: 40, height: 30))
    let send = gazeTarget("b", "Send", CGRect(x: 300, y: 100, width: 80, height: 30))
    let toolbar = gazeTarget("c", "Toolbar", CGRect(x: 0, y: 90, width: 600, height: 50), role: .item)
    let icon = gazeTarget("d", "", CGRect(x: 110, y: 105, width: 12, height: 12))
    let all = [back, send, toolbar, icon]
    func snap(_ x: Double, _ y: Double, _ tol: Double = 12, _ list: [GazeTarget] = all) -> GazeSnap.Result {
        GazeSnap.snap(at: CGPoint(x: x, y: y), in: list, tolerance: tol)
    }
    // A table of points and the answer.
    check(snap(120, 115) == .target(back), "inside a labelled button beats an unlabelled icon and a large toolbar")
    check(snap(340, 115) == .target(send), "inside Send")
    check(snap(500, 115) == .target(toolbar), "only the toolbar holds the point")
    check(snap(145, 115) == .target(toolbar), "a control that holds the point beats one that is only near it")
    check(snap(145, 115, 12, [back, send]) == .target(back), "near Back with no toolbar, within five points")
    check(snap(150, 115, 12, [back, send]) == .target(back), "ten points from Back is within the tolerance")
    check(snap(160, 115, 12, [back, send]) == GazeSnap.Result.none, "twenty points from Back is too far")
    check(snap(150, 115, 0, [back, send]) == GazeSnap.Result.none, "no tolerance means the frame only")
    check(snap(139, 115, 0, [back, send]) == .target(back), "inside the frame with no tolerance")
    check(snap(0, 0, 12, []) == GazeSnap.Result.none, "no controls, no target")
    check(snap(Double.nan, 0) == GazeSnap.Result.none, "a not a number point has no target")
    // Smaller beats larger, labelled beats unlabelled.
    let big = gazeTarget("e", "Panel", CGRect(x: 0, y: 0, width: 400, height: 400))
    let small = gazeTarget("f", "Panel Close", CGRect(x: 10, y: 10, width: 20, height: 20))
    check(snap(15, 15, 12, [big, small]) == .target(small), "the smaller of two labelled controls")
    let unlabelled = gazeTarget("g", "", CGRect(x: 10, y: 10, width: 20, height: 20))
    check(snap(15, 15, 12, [big, unlabelled]) == .target(big), "a labelled control beats a smaller unlabelled one")
    // A tie means no target.
    let left = gazeTarget("h", "One", CGRect(x: 100, y: 100, width: 40, height: 30))
    let right = gazeTarget("i", "Two", CGRect(x: 150, y: 100, width: 40, height: 30))
    check(snap(145, 115, 12, [left, right]) == .tie, "halfway between two equal buttons is a tie")
    check(snap(140, 115, 12, [left, right]) == .target(left), "the nearer of two equal buttons wins")
    let twin = gazeTarget("j", "One", CGRect(x: 100, y: 100, width: 40, height: 30))
    check(snap(120, 115, 12, [left, twin]) == .tie, "two controls on the same frame are a tie")
    // Roles and flags.
    let field = gazeTarget("k", "Name", CGRect(x: 0, y: 0, width: 100, height: 20), role: .field)
    let slider = gazeTarget("l", "Volume", CGRect(x: 0, y: 30, width: 100, height: 20), role: .slider)
    check(snap(10, 10, 12, [field, slider]) == GazeSnap.Result.none, "a field and a slider are not pointing targets")
    let off = gazeTarget("m", "Back", CGRect(x: 0, y: 0, width: 100, height: 20), enabled: false)
    check(snap(10, 10, 12, [off]) == GazeSnap.Result.none, "a disabled control is not a target")
    let bad = gazeTarget("n", "Back", CGRect(x: Double.nan, y: 0, width: 100, height: 20))
    check(snap(10, 10, 12, [bad]) == GazeSnap.Result.none, "a control with a broken frame is not a target")
    check(GazeSnap.distance(from: CGPoint(x: 5, y: 5), to: CGRect(x: 0, y: 0, width: 10, height: 10)) == 0, "inside is distance zero")
    check(GazeSnap.distance(from: CGPoint(x: 13, y: 14), to: CGRect(x: 0, y: 0, width: 10, height: 10)) == 5, "outside is a straight distance")
}

private func checkGazeTracker() {
    let one = gazeTarget("a", "One", CGRect(x: 100, y: 100, width: 40, height: 30))
    let two = gazeTarget("b", "Two", CGRect(x: 145, y: 100, width: 40, height: 30))
    let list = [one, two]
    var tracker = GazeTracker()
    var u = tracker.update(time: 0, point: CGPoint(x: 120, y: 115), targets: list, tolerance: 12)
    check(u.target == one && u.agrees, "the first look takes a target")
    // The point jitters between the buttons. The highlight holds and never flickers.
    var flips = 0
    var held = 0
    var t = 0.05
    for i in 0..<40 {
        let x = i.isMultiple(of: 2) ? 141.0 : 146.0
        u = tracker.update(time: t, point: CGPoint(x: x, y: 115), targets: list, tolerance: 12)
        if u.target?.key != "a" { flips += 1 } else { held += 1 }
        t += 0.05
    }
    check(flips == 0 && held == 40, "a jittering point between neighbours never flickers the highlight")
    // A neighbour that wins for long enough takes over, and a held target does not agree while it waits.
    var tracker2 = GazeTracker()
    _ = tracker2.update(time: 0, point: CGPoint(x: 120, y: 115), targets: list, tolerance: 12)
    let early = tracker2.update(time: 0.1, point: CGPoint(x: 147, y: 115), targets: list, tolerance: 12)
    check(early.target == one && !early.agrees, "a challenger does not win at once")
    let later = tracker2.update(time: 0.6, point: CGPoint(x: 147, y: 115), targets: list, tolerance: 12)
    check(later.target == two && later.agrees, "a challenger that keeps winning takes over")
    // A tie holds the target near it, but does not agree. Far away it clears.
    var tracker3 = GazeTracker()
    _ = tracker3.update(time: 0, point: CGPoint(x: 120, y: 115), targets: list, tolerance: 12)
    let tied = tracker3.update(time: 0.1, point: CGPoint(x: 142.5, y: 115), targets: list, tolerance: 12)
    check(tied.target == one && !tied.agrees, "a tie holds the highlight but never agrees")
    let gone = tracker3.update(time: 0.2, point: CGPoint(x: 600, y: 600), targets: list, tolerance: 12)
    check(gone.target == nil && !gone.agrees, "moving far away clears the target")
    let none = tracker3.update(time: 0.3, point: nil, targets: list, tolerance: 12)
    check(none.target == nil && tracker3.current == nil, "no fixation clears the target")
    // A held target that disappears from the screen is dropped.
    var tracker4 = GazeTracker()
    _ = tracker4.update(time: 0, point: CGPoint(x: 120, y: 115), targets: list, tolerance: 12)
    let removed = tracker4.update(time: 0.1, point: CGPoint(x: 120, y: 115), targets: [two], tolerance: 12)
    check(removed.target == nil, "a control that left the window is dropped")
}

private func gazeScreen(_ bundle: String = "test.editor") -> GazeRules.Screen {
    var s = GazeRules.Screen()
    s.bundle = bundle
    return s
}

private func checkGazeEligibility() {
    let frame = CGRect(x: 0, y: 0, width: 50, height: 30)
    let normal = gazeScreen()
    var rows: [(String, GazeTarget, GazeRules.Screen, GazeEligibility)] = []
    rows.append(("Back button", gazeTarget("a", "Back", frame), normal, .press))
    rows.append(("lower case back", gazeTarget("a", "back", frame), normal, .press))
    rows.append(("Forward radio", gazeTarget("a", "Forward", frame, role: .radio), normal, .press))
    rows.append(("Home tab", gazeTarget("a", "Home", frame, role: .tab), normal, .press))
    rows.append(("New Tab", gazeTarget("a", "New Tab", frame), normal, .press))
    rows.append(("Send", gazeTarget("a", "Send", frame), normal, .readyOnly))
    rows.append(("Delete", gazeTarget("a", "Delete", frame), normal, .readyOnly))
    rows.append(("Pay now", gazeTarget("a", "Pay Now", frame), normal, .readyOnly))
    rows.append(("Buy", gazeTarget("a", "Buy", frame), normal, .readyOnly))
    rows.append(("Don't Save", gazeTarget("a", "Don't Save", frame), normal, .readyOnly))
    rows.append(("Sign In", gazeTarget("a", "Sign In", frame), normal, .readyOnly))
    rows.append(("Allow", gazeTarget("a", "Allow", frame), normal, .readyOnly))
    rows.append(("Approve", gazeTarget("a", "Approve", frame), normal, .readyOnly))
    rows.append(("Continue", gazeTarget("a", "Continue", frame), normal, .readyOnly))
    rows.append(("Bold", gazeTarget("a", "Bold", frame), normal, .readyOnly))
    rows.append(("unnamed", gazeTarget("a", "", frame), normal, .readyOnly))
    rows.append(("Back link", gazeTarget("a", "Back", frame, role: .link), normal, .readyOnly))
    rows.append(("Back checkbox", gazeTarget("a", "Back", frame, role: .checkbox), normal, .readyOnly))
    rows.append(("Back pop-up", gazeTarget("a", "Back", frame, role: .popup), normal, .readyOnly))
    rows.append(("Back menu button", gazeTarget("a", "Back", frame, role: .menuButton), normal, .readyOnly))
    rows.append(("Back item", gazeTarget("a", "Back", frame, role: .item), normal, .readyOnly))
    rows.append(("Back seen in a picture", gazeTarget("a", "Back", frame, source: .vision), normal, .readyOnly))
    rows.append(("Back on a web page", gazeTarget("a", "Back", frame, source: .web), normal, .readyOnly))
    rows.append(("two Back buttons", gazeTarget("a", "Back", frame, duplicated: true), normal, .readyOnly))
    rows.append(("disabled Back", gazeTarget("a", "Back", frame, enabled: false), normal, .never))
    var dialog = normal
    dialog.inDialog = true
    rows.append(("Back in an alert", gazeTarget("a", "Back", frame), dialog, .readyOnly))
    var partial = normal
    partial.partial = true
    rows.append(("Back in a partial window", gazeTarget("a", "Back", frame), partial, .readyOnly))
    var frameOnly = normal
    frameOnly.windowOnly = true
    rows.append(("Back with only a frame read", gazeTarget("a", "Back", frame), frameOnly, .never))
    var secure = normal
    secure.secureInput = true
    rows.append(("Back under secure input", gazeTarget("a", "Back", frame), secure, .never))
    for bundle in ["com.apple.mail", "com.apple.MobileSMS", "com.apple.iChat", "com.apple.Notes", "com.apple.iCal", "com.tinyspeck.slackmacgap"] {
        rows.append(("Back in " + bundle, gazeTarget("a", "Back", frame), gazeScreen(bundle), .never))
    }
    for bundle in ["com.apple.systempreferences", "com.apple.Terminal", "com.agilebits.onepassword", "com.apple.loginwindow", ""] {
        rows.append(("Back in protected " + bundle, gazeTarget("a", "Back", frame), gazeScreen(bundle), .never))
    }
    for label in ["Continue", "Cancel", "Back", "Press this control?", "Open Mail"] {
        rows.append(("Proxa own " + label, gazeTarget("a", label, frame), gazeScreen("co.nunik.proxa.local"), .never))
        rows.append(("Proxa own build " + label, gazeTarget("a", label, frame), gazeScreen("co.nunik.proxa"), .never))
    }
    for row in rows { check(GazeRules.eligibility(row.1, in: row.2) == row.3, "eligibility: " + row.0) }
    let pressable = rows.filter { $0.3 == .press }
    check(pressable.count == 5, "five table rows press")
    for row in pressable {
        check(DirectControl.navigationLabels.contains(row.1.label.lowercased()), "a pressable name is a navigation name")
        check([.button, .radio, .tab].contains(row.1.role) && row.1.source == .ax, "a pressable control is native and plain")
    }
    check(GazeRules.mayRead(bundle: "test.editor") && !GazeRules.mayRead(bundle: "com.apple.mail"), "Mail is never read for dwell")
    check(!GazeRules.mayRead(bundle: "co.nunik.proxa.local"), "Proxa itself is never read for dwell")
    // Real snapshots, so the name masking and the duplicate count are the real ones.
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
    func snapshot(_ bundle: String, _ labels: [String]) -> ScreenSnapshot? {
        var items: [ScreenSnapshot.Element] = []
        for (i, label) in labels.enumerated() {
            items.append(ScreenSnapshot.Element(role: .button, label: label, enabled: true, focused: false,
                                                frame: CGRect(x: 10, y: 10 + i * 40, width: 80, height: 30), source: .ax, path: [i]))
        }
        return ScreenSnapshot(app: "App", bundle: bundle, pid: 41, window: window, candidates: items, partial: false)
    }
    if let live = snapshot("test.editor", ["Back", "Send", "Back", "Forward", "Delete 3 items", "Home"]) {
        let list = GazeTarget.list(from: live)
        check(list.count == 6, "every button is listed")
        func verdict(_ key: String) -> GazeEligibility? {
            list.first { $0.key == key }.map { GazeRules.eligibility($0, in: normal) }
        }
        check(verdict("ax:0") == .readyOnly && verdict("ax:2") == .readyOnly, "a duplicated Back stops at ready")
        check(verdict("ax:1") == .readyOnly && verdict("ax:4") == .readyOnly, "Send and a masked Delete stop at ready")
        check(verdict("ax:3") == .press && verdict("ax:5") == .press, "a single Forward and a single Home press")
    } else { check(false, "the editor snapshot builds") }
    if let own = snapshot("co.nunik.proxa.local", ["Continue", "Cancel"]) {
        let list = GazeTarget.list(from: own)
        let own2 = GazeRules.Screen(bundle: own.bundle, windowOnly: false, partial: false, inDialog: false, secureInput: false)
        check(list.count == 2 && list.allSatisfy { GazeRules.eligibility($0, in: own2) == .never }, "Proxa's own card buttons are never dwell targets")
    } else { check(false, "the Proxa snapshot builds") }
}

/// The one place a test builds an engine input, so every trace goes through the production entry point.
private let gazeTop = 1000.0

private func gazeFrame(_ targets: [GazeTarget], screen: GazeRules.Screen, window: UInt32 = 5, fresh: Bool = true) -> GazeFrame {
    GazeFrame(generation: UUID(), window: window, bundle: screen.bundle, windowOnly: screen.windowOnly, partial: screen.partial,
              inDialog: screen.inDialog, targets: targets, fresh: fresh)
}

private func gazeInput(_ s: GazeSample, frame: GazeFrame?, screen: GazeRules.Screen, tolerance: Double = 12,
                       active: Bool = true, rest: Bool = false, button: Bool = false) -> GazeEngine.Input {
    var facts = GazeRules.Facts()
    facts.featureOn = true
    facts.resting = !active
    facts.frontBundle = screen.bundle
    facts.secureInput = screen.secureInput
    return GazeEngine.Input(time: s.time, raw: CGPoint(x: s.point.x, y: CGFloat(gazeTop) - s.point.y), facts: facts, rest: rest,
                            buttonDown: button, frame: frame, tolerance: tolerance, top: gazeTop)
}

/// Runs one trace through `GazeEngine.step`, the same function the timer calls, and returns every event.
private func gazeRun(_ samples: [GazeSample], targets: [GazeTarget], screen: GazeRules.Screen, seconds: Double,
                     tolerance: Double = 12, active: Bool = true, skip: Set<Int> = []) -> [GazeDwell.Event] {
    var engine = GazeEngine(seconds: seconds)
    let frame = gazeFrame(targets, screen: screen)
    var events: [GazeDwell.Event] = []
    for (i, s) in samples.enumerated() where !skip.contains(i) {
        events.append(engine.step(gazeInput(s, frame: frame, screen: screen, tolerance: tolerance, active: active)).event)
    }
    return events
}

private func gazePresses(_ events: [GazeDwell.Event]) -> [GazeTarget] {
    events.compactMap { event -> GazeTarget? in
        if case .press(let t) = event { return t }
        if case .confirm(let t) = event { return t }
        return nil
    }
}

private func checkGazeDwell() {
    let back = gazeTarget("a", "Back", CGRect(x: 100, y: 100, width: 60, height: 30))
    let send = gazeTarget("b", "Send", CGRect(x: 300, y: 100, width: 60, height: 30))
    let screen = gazeScreen()
    let aim = CGPoint(x: 130, y: 115)
    // A steady look on Back presses once, after the dwell time.
    var rng = GazeRNG(31)
    let still = gazeStill(aim, jitter: 3, seconds: 4, rate: 20, from: 0, &rng)
    let events = gazeRun(still, targets: [back, send], screen: screen, seconds: 1.2)
    check(gazePresses(events).count == 1 && gazePresses(events).first == back, "a steady look on Back presses it once")
    // The countdown never finishes sooner than the dwell time.
    var dwell = GazeDwell(seconds: 1.2)
    check(dwell.update(time: 0, target: back, agrees: true, eligibility: .press, active: true) == .started(back), "the countdown starts")
    check(dwell.progress(at: 0.6) == 0.5 && dwell.progress(at: 5) == 1 && dwell.progress(at: -1) == 0, "progress is a fraction of the dwell time")
    check(dwell.update(time: 1.19, target: back, agrees: true, eligibility: .press, active: true) == .none, "not yet at 1.19 seconds")
    check(dwell.update(time: 1.2, target: back, agrees: true, eligibility: .press, active: true) == .press(back), "presses at 1.2 seconds")
    check(dwell.update(time: 9, target: back, agrees: true, eligibility: .press, active: true) == .none, "never presses twice without leaving")
    check(dwell.update(time: 9.1, target: nil, agrees: false, eligibility: .never, active: true) == .none, "leaving after a press is quiet")
    check(dwell.update(time: 9.2, target: back, agrees: true, eligibility: .press, active: true) == .started(back), "looking again starts again")
    for seconds in [0.6, 1.2, 2.0, 3.0] {
        var run = GazeDwell(seconds: seconds)
        _ = run.update(time: 0, target: back, agrees: true, eligibility: .press, active: true)
        check(run.update(time: seconds - 0.01, target: back, agrees: true, eligibility: .press, active: true) == .none, "not early at \(seconds)")
        check(run.update(time: seconds + 0.001, target: back, agrees: true, eligibility: .press, active: true) == .press(back), "on time at \(seconds)")
    }
    // A control that is not plain stops at ready and presses nothing.
    var ready = GazeDwell(seconds: 1.0)
    _ = ready.update(time: 0, target: send, agrees: true, eligibility: .readyOnly, active: true)
    check(ready.update(time: 1.0, target: send, agrees: true, eligibility: .readyOnly, active: true) == .ready(send), "Send stops at ready")
    check(ready.isReady && ready.progress(at: 1) == 1, "ready is shown full")
    check(ready.update(time: 4, target: send, agrees: true, eligibility: .readyOnly, active: true) == .none, "ready waits and presses nothing")
    check(GazeRules.readySentence == "Say Proxa confirm, or press your confirm key", "the ready sentence")
    // Every cancel source cancels a countdown, and the same look cannot start it again.
    for why in GazeCancel.byPerson {
        var run = GazeDwell(seconds: 1.2)
        _ = run.update(time: 0, target: back, agrees: true, eligibility: .press, active: true)
        _ = run.update(time: 0.3, target: back, agrees: true, eligibility: .press, active: true)
        var event = GazeDwell.Event.none
        switch why {
        case .movedAway: event = run.update(time: 0.4, target: nil, agrees: false, eligibility: .never, active: true)
        case .switchPress: event = run.switchPress(at: 0.4)
        default: event = run.cancel(why)
        }
        check(event == .cancelled(why), "a countdown is cancelled by \(why.rawValue)")
        check(!run.counting, "the countdown ended for \(why.rawValue)")
        if why != .movedAway {
            let again = run.update(time: 0.5, target: back, agrees: true, eligibility: .press, active: true)
            check(again == .none, "the same look does not restart after \(why.rawValue)")
            check(run.update(time: 5, target: back, agrees: true, eligibility: .press, active: true) == .none, "and never presses after \(why.rawValue)")
            _ = run.update(time: 5.1, target: nil, agrees: false, eligibility: .never, active: true)
            check(run.update(time: 5.2, target: back, agrees: true, eligibility: .press, active: true) == .started(back), "leaving and returning re-arms after \(why.rawValue)")
        }
    }
    // A cancel while idle and looking at a control disarms it, so speech never starts a press afterwards.
    var idle = GazeDwell(seconds: 0.6)
    _ = idle.update(time: 0, target: back, agrees: false, eligibility: .press, active: true)
    check(idle.cancel(.speech) == .none, "speech while idle reports nothing")
    check(idle.update(time: 0.1, target: back, agrees: true, eligibility: .press, active: true) == .none, "but it disarms the control being looked at")
    // Pausing ends a countdown.
    var paused = GazeDwell(seconds: 1.2)
    _ = paused.update(time: 0, target: back, agrees: true, eligibility: .press, active: true)
    check(paused.update(time: 0.5, target: back, agrees: true, eligibility: .press, active: false) == .cancelled(.paused), "pausing cancels")
    check(paused.update(time: 0.6, target: back, agrees: true, eligibility: .press, active: false) == .none, "a paused dwell stays quiet")
    // A neighbour blip restarts the count.
    var blip = GazeDwell(seconds: 1.2)
    _ = blip.update(time: 0, target: back, agrees: true, eligibility: .press, active: true)
    check(blip.update(time: 0.5, target: back, agrees: false, eligibility: .press, active: true) == .cancelled(.movedAway), "a control that stops agreeing cancels")
    check(blip.update(time: 0.55, target: back, agrees: true, eligibility: .press, active: true) == .started(back), "and counts again from zero")
    check(blip.update(time: 1.7, target: back, agrees: true, eligibility: .press, active: true) == .none, "the new count starts late")
    // Ready: speech leaves it alone, the spoken confirm and the switch confirm, other cancels end it.
    func readyDwell() -> GazeDwell {
        var run = GazeDwell(seconds: 0.6)
        _ = run.update(time: 0, target: send, agrees: true, eligibility: .readyOnly, active: true)
        _ = run.update(time: 0.6, target: send, agrees: true, eligibility: .readyOnly, active: true)
        return run
    }
    var r1 = readyDwell()
    check(r1.cancel(.speech) == .none && r1.isReady, "speech does not end ready, because Proxa confirm is speech")
    check(r1.confirm(at: 2) == .confirm(send), "Proxa confirm after ready asks for one press")
    check(r1.confirm(at: 2.1) == .none, "a confirm is used once")
    var r2 = readyDwell()
    check(r2.switchPress(at: 3) == .confirm(send), "the switch confirms in ready")
    for why in [GazeCancel.stop, .key] {
        var r3 = readyDwell()
        check(r3.cancel(why) == .cancelled(why), "\(why.rawValue) ends ready")
        check(!r3.isReady && r3.confirm(at: 1) == .none, "nothing to confirm after \(why.rawValue)")
    }
    var r4 = readyDwell()
    check(r4.confirm(at: 0.6 + GazeSettings.readyWindow + 1) == .none, "ready expires")
    var r5 = GazeDwell(seconds: 0.6)
    check(r5.confirm(at: 1) == .none && r5.switchPress(at: 1) == .none, "a confirm with nothing ready does nothing")
    var r6 = GazeDwell(seconds: 0.6)
    _ = r6.update(time: 0, target: back, agrees: true, eligibility: .press, active: true)
    check(r6.confirm(at: 0.3) == .none, "a confirm during a countdown does nothing")
    check(r6.progress(at: 0.3) == 0.5, "the countdown carries on")
}

private func checkGazeRest() {
    let one = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let two = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    let bubble = CGRect(x: 600, y: 700, width: 240, height: 120)
    let screens = [one, two]
    func rest(_ x: Double, _ y: Double, _ on: [CGRect], _ proxa: [CGRect]) -> Bool {
        GazeRest.resting(CGPoint(x: x, y: y), screens: on, proxa: proxa)
    }
    func rest(_ x: Double, _ y: Double) -> Bool { rest(x, y, screens, [bubble]) }
    check(!rest(300, 300), "the middle of a screen does not rest")
    check(rest(10, 300), "the left edge rests")
    check(rest(300, 10), "the bottom edge rests")
    check(rest(300, 890), "the top edge rests")
    check(rest(1, 1) && rest(3350, 1070), "corners rest")
    check(!rest(1430, 400), "the join between two screens is not an edge")
    check(!rest(1450, 400), "the other side of the join is not an edge")
    check(rest(3350, 500), "the outer right edge rests")
    check(rest(1400, 400, [one], [bubble]), "with one screen the right edge rests")
    check(rest(-50, 100), "off every screen rests")
    check(rest(Double.nan, 100), "a not a number point rests")
    check(rest(700, 750), "inside Proxa's bubble rests")
    check(rest(595, 750), "just beside the bubble rests")
    check(!rest(500, 400), "away from the bubble does not rest")
    check(!rest(700, 750, screens, []), "with no bubble the same point does not rest")
    check(GazeSettings.edgeRest == 48, "the edge is 48 points")
}

private func checkGazePause() {
    var f = GazeRules.Facts()
    check(GazeRules.pause(f) == .off, "off when the key is off")
    f.featureOn = true
    f.frontBundle = "test.editor"
    check(GazeRules.pause(f) == nil && GazeRules.mayShowRing(f), "nothing rests an ordinary editor")
    var cases: [(String, GazeRules.Pause, (inout GazeRules.Facts) -> Void)] = []
    cases.append(("rest", .resting, { $0.resting = true }))
    cases.append(("Proxa in front", .ownWindow, { $0.frontBundle = "co.nunik.proxa.local" }))
    cases.append(("review card", .reviewCard, { $0.reviewCardShowing = true }))
    cases.append(("Voice setup", .setup, { $0.setupShowing = true }))
    cases.append(("system dialog", .systemDialog, { $0.systemDialog = true }))
    cases.append(("secure input", .secureInput, { $0.secureInput = true }))
    cases.append(("protected app", .protectedApp, { $0.frontBundle = "com.apple.systempreferences" }))
    cases.append(("a password manager", .protectedApp, { $0.frontBundle = "com.agilebits.onepassword" }))
    cases.append(("Mail", .protectedApp, { $0.frontBundle = "com.apple.mail" }))
    cases.append(("Messages", .protectedApp, { $0.frontBundle = "com.apple.MobileSMS" }))
    cases.append(("unknown front app", .protectedApp, { $0.frontBundle = "" }))
    cases.append(("meeting", .meeting, { $0.meetingRecording = true }))
    cases.append(("typing now", .typing, { $0.secondsSinceKey = 0.2 }))
    cases.append(("typing a second ago", .typing, { $0.secondsSinceKey = 1.9 }))
    cases.append(("not a number key time", .typing, { $0.secondsSinceKey = Double.nan }))
    for row in cases {
        var g = f
        row.2(&g)
        check(GazeRules.pause(g) == row.1, "pauses for " + row.0)
        check(!GazeRules.mayShowRing(g), "no ring for " + row.0)
        check(!GazeRules.resting(row.1).isEmpty, "a plain sentence for " + row.0)
    }
    var quiet = f
    quiet.secondsSinceKey = 2.5
    check(GazeRules.pause(quiet) == nil, "typing rest ends after two seconds")
    // A pause beats a countdown: nothing presses while any pause holds.
    let back = gazeTarget("a", "Back", CGRect(x: 100, y: 100, width: 60, height: 30))
    var rng = GazeRNG(41)
    let still = gazeStill(CGPoint(x: 130, y: 115), jitter: 3, seconds: 4, rate: 20, from: 0, &rng)
    for row in cases {
        var g = f
        row.2(&g)
        let active = GazeRules.pause(g) == nil
        let events = gazeRun(still, targets: [back], screen: gazeScreen(), seconds: 0.6, active: active)
        check(gazePresses(events).isEmpty, "no press while paused for " + row.0)
    }
    let running = gazeRun(still, targets: [back], screen: gazeScreen(), seconds: 0.6, active: true)
    check(gazePresses(running).count == 1, "the same trace presses when nothing rests it")
    for why in GazeRules.Pause.allCases { check(!GazeRules.resting(why).contains("\u{2014}"), "no long dash for " + why.rawValue) }
}

private func checkGazeNeverApproves() {
    // The dwell has no approval output. Its events are a press request, ready, confirm and cancels.
    let events: [GazeDwell.Event] = [.none, .started(gazeTarget("a", "x", .zero)), .press(gazeTarget("a", "x", .zero)),
                                     .ready(gazeTarget("a", "x", .zero)), .confirm(gazeTarget("a", "x", .zero)), .cancelled(.stop)]
    check(events.count == 6, "six dwell events")
    // Proxa's own review card buttons, in Proxa's own bundle, over 200 steady looks at every dwell time.
    let window = ScreenBinding.Window(id: 3, bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
    var items: [ScreenSnapshot.Element] = []
    for (i, label) in ["Cancel", "Continue", "Back", "Allow", "Press this control?"].enumerated() {
        items.append(ScreenSnapshot.Element(role: .button, label: label, enabled: true, focused: false,
                                            frame: CGRect(x: 100 + i * 100, y: 300, width: 80, height: 30), source: .ax, path: [i]))
    }
    guard let card = ScreenSnapshot(app: "Proxa", bundle: "co.nunik.proxa.local", pid: 77, window: window, candidates: items, partial: false) else {
        check(false, "the card snapshot builds")
        return
    }
    let targets = GazeTarget.list(from: card)
    let screen = GazeRules.Screen(bundle: card.bundle, windowOnly: false, partial: false, inDialog: false, secureInput: false)
    var rng = GazeRNG(51)
    var cardPresses = 0
    var cardEvents = 0
    for n in 0..<200 {
        let target = targets[n % targets.count]
        let centre = CGPoint(x: target.frame.midX, y: target.frame.midY)
        let seconds = 0.6 + Double(n % 25) * 0.1
        let still = gazeStill(centre, jitter: 3, seconds: 5, rate: 20, from: 0, &rng)
        let out = gazeRun(still, targets: targets, screen: screen, seconds: seconds)
        cardPresses += gazePresses(out).count
        cardEvents += out.filter { $0 != .none }.count
    }
    check(cardPresses == 0 && cardEvents == 0, "looking at Proxa's own card buttons does nothing at all, over 200 looks")
    // The same card in front pauses dwell for everyone else.
    var facts = GazeRules.Facts()
    facts.featureOn = true
    facts.frontBundle = "test.editor"
    facts.reviewCardShowing = true
    check(GazeRules.pause(facts) == .reviewCard, "a review card in front pauses dwell")
    // Words: nothing that approves is a gaze command, and "confirm" only reaches a ready dwell.
    for phrase in ["approve", "yes", "continue", "allow", "ok", "okay", "accept", "agree", "confirm card", "confirm send",
                   "confirm delete", "confirm the card", "click continue", "press continue", "click allow", "press approve",
                   "click that button", "press that one", "click it", "press this", "confirm that", "yes please", "do it"] {
        check(GazeRules.Spoken.parse(phrase) == nil, "not a gaze command: " + phrase)
    }
    var idle = GazeDwell()
    check(idle.confirm(at: 1) == .none && idle.switchPress(at: 1) == .none, "confirm with nothing ready presses nothing")
    // Source scan: the pointing files never press, post an event, or reach the review card.
    let files = ["apps/macos/GazeFlow.swift", "apps/macos/GazePointerView.swift", "apps/macos/GazeSettingsView.swift", "core/GazePointer.swift", "core/GazeRules.swift", "core/GazeEngine.swift"]
    let banned = ["AgentReview", "AXUIElementPerformAction", "kAXPressAction", "CGEvent(", "CGEventPost", ".postToPid", "NSAppleScript",
                  "addGlobalMonitorForEvents", "CGEvent.tapCreate", "CGEventTapCreate", "requestAccess", "AVCaptureDevice", "AVCaptureSession"]
    for path in files {
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else { check(false, "readable: " + path); continue }
        for word in banned { check(!source.contains(word), path + " never uses " + word) }
        check(!source.contains("\u{2014}") && !source.contains("\u{2013}"), "no long dash in " + path)
    }
    if let core = try? String(contentsOfFile: "core/GazePointer.swift", encoding: .utf8) {
        check(!core.contains("import AppKit") && !core.contains("import SwiftUI"), "the model stays pure Foundation")
    }
    // The executor decision itself, over every tier: a step a dwell began is refused whenever it would need a card.
    for risk in [RiskTier.read, .reversible, .consequential, .blocked] {
        for wide in [false, true] {
            let refused = GazeRules.refusesWithoutCard(noCard: true, wideReview: wide, risk: risk)
            check(refused == (wide || risk >= .consequential), "a dwell step is refused when it would need a card")
            check(!GazeRules.refusesWithoutCard(noCard: false, wideReview: wide, risk: risk), "a spoken step keeps its own card rules")
        }
    }
}

private func checkGazeNeverPressesDestructive() {
    // 200 scripted traces that cross, pause on and linger over destructive controls near a plain Back button.
    let back = gazeTarget("back", "Back", CGRect(x: 100, y: 100, width: 60, height: 30))
    let delete = gazeTarget("delete", "Delete", CGRect(x: 170, y: 100, width: 70, height: 30))
    let send = gazeTarget("send", "Send", CGRect(x: 250, y: 100, width: 60, height: 30))
    let pay = gazeTarget("pay", "Pay Now", CGRect(x: 320, y: 100, width: 80, height: 30))
    let empty = gazeTarget("empty", "", CGRect(x: 410, y: 100, width: 30, height: 30))
    let targets = [back, delete, send, pay, empty]
    let destructive: Set<String> = ["delete", "send", "pay", "empty"]
    var rng = GazeRNG(61)
    var total = 0
    var backPresses = 0
    var bad = 0
    var readies = 0
    for n in 0..<200 {
        var samples: [GazeSample] = []
        var t = 0.0
        var x = 20.0 + rng.next() * 40
        let steps = 2 + n % 4
        for s in 0..<steps {
            let aimed = targets[(n + s) % targets.count]
            let goal = Double(aimed.frame.midX) + rng.signed(Double(aimed.frame.width) * 0.4)
            let rate = 20.0
            let move = 0.1 + rng.next() * 0.4
            let count = Int(move * rate)
            for k in 0..<max(1, count) {
                let u = Double(k + 1) / Double(max(1, count))
                let px: Double = x + (goal - x) * u + rng.signed(3)
                let py: Double = 115 + rng.signed(3)
                samples.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
                t += 1.0 / rate
            }
            x = goal
            let hold = 0.2 + rng.next() * 5
            for _ in 0..<Int(hold * rate) {
                let px: Double = x + rng.signed(3)
                let py: Double = 115 + rng.signed(3)
                samples.append(GazeSample(time: t, point: CGPoint(x: px, y: py)))
                t += 1.0 / rate
            }
        }
        let seconds = 0.6 + Double(n % 25) * 0.1
        let tolerance = Double(n % 5) * 8
        let events = gazeRun(samples, targets: targets, screen: gazeScreen(), seconds: seconds, tolerance: tolerance)
        for press in gazePresses(events) {
            total += 1
            if destructive.contains(press.key) { bad += 1 }
            if press.key == "back" { backPresses += 1 }
        }
        readies += events.filter { if case .ready = $0 { return true } else { return false } }.count
    }
    check(bad == 0, "zero presses of a destructive control over 200 scripted traces")
    check(backPresses > 20, "the same traces do press the plain Back button, so the check is not empty")
    check(total == backPresses, "the only thing pressed is Back")
    check(readies > 20, "destructive controls stop at ready")
    // The same traces with the controls inside Mail or Proxa itself press nothing at all.
    var none = 0
    for bundle in ["com.apple.mail", "co.nunik.proxa.local", "com.apple.systempreferences", "com.apple.MobileSMS"] {
        var run = GazeRNG(71)
        for _ in 0..<20 {
            let samples = gazeStill(CGPoint(x: 130, y: 115), jitter: 3, seconds: 5, rate: 20, from: 0, &run)
            let events = gazeRun(samples, targets: targets, screen: gazeScreen(bundle), seconds: 0.6)
            none += events.filter { $0 != .none }.count
        }
    }
    check(none == 0, "nothing is counted down in Mail, Proxa, settings or Messages")
}

private func checkGazeStopMatrix() {
    // Stop lands at every tick of a scripted dwell. After it, nothing presses, even if the look goes on.
    let back = gazeTarget("a", "Back", CGRect(x: 100, y: 100, width: 60, height: 30))
    var rng = GazeRNG(81)
    let still = gazeStill(CGPoint(x: 130, y: 115), jitter: 3, seconds: 6, rate: 20, from: 0, &rng)
    let frame = gazeFrame([back], screen: gazeScreen())
    var cases = 0
    for stopAt in 0..<still.count {
        var engine = GazeEngine(seconds: 0.6)
        var stopped = false
        var pressed = 0
        var afterStop = 0
        for (i, sample) in still.enumerated() {
            if i == stopAt {
                _ = engine.cancel(.stop, at: sample.time)
                stopped = true
            }
            let event = engine.step(gazeInput(sample, frame: frame, screen: gazeScreen())).event
            if case .press = event { pressed += 1; if stopped { afterStop += 1 } }
        }
        cases += 1
        check(afterStop == 0 && pressed <= 1, "Stop at tick \(stopAt) leaves nothing to press")
    }
    check(cases == still.count && cases > 100, "Stop was tried at every tick")
}

private func checkGazeGrammar() {
    let good: [(String, GazeRules.Spoken)] = [("click that", .clickThat), ("Click that.", .clickThat), ("  PRESS THAT!  ", .pressThat),
                                              ("rest dwell", .rest), ("pause dwell", .rest), ("Resume dwell.", .resume), ("confirm", .confirm)]
    for (phrase, expected) in good {
        check(GazeRules.Spoken.parse(phrase) == expected, "parses " + phrase)
        check(GazeRules.Spoken.parse("draft " + phrase) == nil, "no suffix match " + phrase)
        check(GazeRules.Spoken.parse(phrase + " and send") == nil, "no compound " + phrase)
        check(Drive.addressed("Proxa, " + phrase) != nil && Drive.addressed(phrase) == nil, "the wake name is needed for " + phrase)
    }
    let near = ["click", "click this", "click that button", "click that one", "click that please", "please click that", "click  that now",
                "press", "press that button", "press that and send", "click that then press that", "click thats", "clicks that",
                "rest", "resume", "rest now", "rest please", "rest dwell now", "take a rest", "resume now", "resume it", "re sume", "resume lesson", "carry on",
                "confirm that", "confirm it", "confirm now", "confirm the card", "dont click that", "click\nthat", "click that\u{200B}",
                "cl\u{200B}ick that", "click tháat", "", "   ", "pause", "stop", "that", "click that " + String(repeating: "x", count: 100)]
    for phrase in near { check(GazeRules.Spoken.parse(phrase) == nil, "near miss refused: " + phrase.debugDescription) }
    // The older grammars leave these phrases alone, so nothing answers twice.
    for phrase in ["click that", "press that", "rest dwell", "pause dwell", "resume dwell", "confirm"] {
        check(DirectControl.parse(phrase) == nil, "direct control ignores " + phrase)
        check(DefaultCommand.parse(phrase) == nil, "default commands ignore " + phrase)
        check(PointerCommand.parse(phrase) == nil, "pointer commands ignore " + phrase)
        check(Command.parse(phrase) == nil, "plain commands ignore " + phrase)
    }
    check(DirectControl.parse("click that button") == nil, "click that button was never a direct command")
    check(DirectControl.parse("click on that back button") == .press(.named("back")), "the older named click still works")
    // Help.
    for text in GazeRules.listed {
        let phrase = DefaultCommand.Phrase(text: text, owner: .gaze, topic: .click)
        check(DefaultCommand.parses(phrase), "help phrase parses: " + text)
        check(DefaultCommand.catalogue(dwellOn: true).contains { $0.text == text && $0.owner == .gaze }, "help lists " + text)
    }
    let click = DefaultCommand.lines(dwellOn: true).first { $0.title == "Click" }?.text ?? ""
    check(click.contains("click that") && click.contains("press that") && click.contains("rest dwell") && click.contains("resume dwell"), "the Click line shows the pointer phrases")
    check(DefaultCommand.catalogue(dwellOn: true).filter { $0.owner == .gaze }.count == 4, "four gaze phrases are listed")
    for text in GazeRules.listed { check(Command.normal(text) == text, "listed phrase is already normal: " + text) }
    // What's this uses the same pointer source: only the slack widens, and nothing else about the question.
    check(PointQuestion.matches("what's this") && !PointQuestion.matches("what's this and click it"), "the point question is unchanged")
    let at = CGPoint(x: 100, y: 100)
    check(PointQuestion.stable(at, now: CGPoint(x: 105, y: 100), obstacles: []), "within six points is stable")
    check(!PointQuestion.stable(at, now: CGPoint(x: 115, y: 100), obstacles: []), "fifteen points is not stable by default")
    check(PointQuestion.stable(at, now: CGPoint(x: 115, y: 100), obstacles: [], slack: GazeSettings.fixationRadius), "a head pointer's slack allows fifteen points")
    check(!PointQuestion.stable(at, now: CGPoint(x: 140, y: 100), obstacles: [], slack: GazeSettings.fixationRadius), "but not forty")
    check(!PointQuestion.stable(at, now: CGPoint(x: 105, y: 100), obstacles: [CGRect(x: 90, y: 90, width: 30, height: 30)], slack: GazeSettings.fixationRadius), "a covered point is never stable")
    check(PointQuestion.stable(at, now: at, obstacles: [], slack: Double.nan), "a bad slack falls back to six points")
    check(!PointQuestion.stable(at, now: CGPoint(x: 140, y: 100), obstacles: [], slack: 1000), "a huge slack is capped at the fixation radius")
}

private func checkGazeRing() {
    check(GazeRules.Ring.contrast(GazeRules.Ring.ink, GazeRules.Ring.halo) >= 7, "the ring is at least 7 to 1")
    check(GazeRules.Ring.contrast(0x000000, 0xFFFFFF) > 20.9 && GazeRules.Ring.contrast(0xFFFFFF, 0xFFFFFF) == 1, "the contrast arithmetic")
    check(GazeRules.Ring.shown(0.3, reduceMotion: false) == 0.3, "the fill grows smoothly")
    check(GazeRules.Ring.shown(0.3, reduceMotion: true) == 0.25 && GazeRules.Ring.shown(0.99, reduceMotion: true) == 0.75, "with Reduce Motion the fill steps in quarters")
    check(GazeRules.Ring.shown(1, reduceMotion: true) == 1 && GazeRules.Ring.shown(Double.nan, reduceMotion: true) == 0, "full and not a number")
    check(GazeRules.Ring.shown(-2, reduceMotion: false) == 0 && GazeRules.Ring.shown(7, reduceMotion: false) == 1, "the fill is bounded")
    let counting = GazeRules.Ring.text(label: "Back", state: .counting(key: "a", since: 0), progress: 0.4, eligibility: .press)
    check(counting == "Pressing Back, 40 percent. Move away to cancel.", "the counting text")
    let other = GazeRules.Ring.text(label: "Send", state: .counting(key: "a", since: 0), progress: 0.1, eligibility: .readyOnly)
    check(other.hasPrefix("Getting ready on Send"), "a control that will not press says it is getting ready")
    let ready = GazeRules.Ring.text(label: "Send", state: .ready(key: "a", since: 0), progress: 1, eligibility: .readyOnly)
    check(ready == "Send is ready. Say Proxa confirm, or press your confirm key.", "the ready text")
    check(GazeRules.Ring.text(label: "", state: .pressed(key: "a"), progress: 1, eligibility: .press) == "Pressed unnamed control.", "an unnamed control is said plainly")
    for text in [counting, other, ready, GazeRules.noTarget, GazeRules.nothingThere, GazeRules.nothingReady, GazeRules.dwellOff,
                 GazeRules.rested, GazeRules.resumed, GazeRules.notRested, GazeRules.neverPress] {
        check(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "no long dash in: " + text)
    }
}

private func checkGazeFlag() {
    guard let flag = ExperimentalFlags.flag(GazeSettings.dwellKey) else { check(false, "the dwell key is in the table"); return }
    check(flag.title == "Dwell to click" && flag.acts && flag.parent == nil, "Dwell to click is an acting key with no parent")
    check(flag.risk.contains("Resting your eyes") && flag.risk.contains("can press it"), "the risk sentence says resting can press")
    check(flag.risk.contains("approve a review card"), "the risk sentence says looking cannot approve a card")
    check(!ExperimentalFlags.effective(GazeSettings.dwellKey, stored: { _ in false }), "off by default")
    check(ExperimentalFlags.needsConfirmation(GazeSettings.dwellKey), "turning it on needs a confirmation")
    check(ExperimentalFlags.confirmationBody(GazeSettings.dwellKey).contains("Stop always works"), "the confirmation names Stop")
}

func checkGazePointer() {
    checkGazeSettings()
    checkGazeFilter()
    checkGazeFixation()
    checkGazeSnap()
    checkGazeTracker()
    checkGazeEligibility()
    checkGazeDwell()
    checkGazeRest()
    checkGazePause()
    checkGazeNeverApproves()
    checkGazeNeverPressesDestructive()
    checkGazeStopMatrix()
    checkGazeGrammar()
    checkGazeRing()
    checkGazeFlag()
    checkGazeCorners()
    checkGazeRouting()
    checkGazeFixationGate()
    checkGazeCooldown()
    checkGazeConfirmBinding()
    checkGazeLifecycle()
    checkGazeStillness()
    checkGazeDialogRule()
    checkGazeKeyConflicts()
    checkGazeRound3()
}

private func checkGazeCorners() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    func corner(_ x: Double, _ y: Double) -> GazeCorners.Corner? {
        GazeCorners.corner(of: CGPoint(x: x, y: y), in: screen)
    }
    check(corner(2, 2) == .bottomLeft, "corner check: bottom left")
    check(corner(1438, 898) == .topRight, "corner check: top right")
    check(corner(3, 897) == .topLeft && corner(1437, 4) == .bottomRight, "corner check: the other two")
    check(corner(720, 450) == nil, "corner check: the middle is no corner")
    check(corner(100, 2) == nil, "corner check: an edge is no corner")
    check(corner(-5, -5) == nil && corner(2000, 2000) == nil, "corner check: off screen is nothing")
    check(corner(Double.nan, 1) == nil && corner(1, Double.infinity) == nil, "corner check: non-finite is nothing")
    check(GazeCorners.corner(of: CGPoint(x: 1, y: 1), in: .zero) == nil, "corner check: an empty screen is nothing")
    var progress = GazeCorners.Progress()
    check(!progress.complete && progress.missing.count == 4, "corner check starts empty")
    check(progress.summary.contains("each corner"), "corner check asks for each corner")
    progress.feed(CGPoint(x: 1, y: 1), in: screen)
    progress.feed(CGPoint(x: 1, y: 1), in: screen)
    check(progress.reached.count == 1 && progress.summary.hasPrefix("Not reached yet"), "corner check counts a corner once")
    progress.feed(CGPoint(x: 1439, y: 1), in: screen)
    progress.feed(CGPoint(x: 1, y: 899), in: screen)
    progress.feed(CGPoint(x: 1439, y: 899), in: screen)
    check(progress.complete && progress.summary.contains("all four"), "corner check completes")
}

// MARK: Review fixes

private func gazeBackTarget(_ key: String = "back", label: String = "Back", index: Int = 0, frame: CGRect? = nil) -> GazeTarget {
    GazeTarget(key: key, index: index, role: .button, label: label, frame: frame ?? CGRect(x: 100, y: 100, width: 60, height: 30),
               source: .ax, labelRisk: RiskTier.label(label), enabled: true, duplicated: false)
}

/// Feeds a still look into an engine, one sample at a time, and returns every press it asked for.
@discardableResult
private func gazeLook(_ engine: inout GazeEngine, at point: CGPoint, from: Double, seconds: Double, frame: GazeFrame?,
                      screen: GazeRules.Screen = gazeScreen(), button: Bool = false,
                      tweak: ((inout GazeRules.Facts) -> Void)? = nil) -> [GazeDwell.Event] {
    var rng = GazeRNG(UInt64(from * 100) + 3)
    var events: [GazeDwell.Event] = []
    for sample in gazeStill(point, jitter: 2, seconds: seconds, rate: 20, from: from, &rng) {
        var input = gazeInput(sample, frame: frame, screen: screen, button: button)
        tweak?(&input.facts)
        events.append(engine.step(input).event)
    }
    return events
}

private func gazeCount(_ events: [GazeDwell.Event], _ match: (GazeDwell.Event) -> Bool) -> Int { events.filter(match).count }

private func checkGazeRouting() {
    let gazePhrases = ["click that", "press that", "rest dwell", "pause dwell", "resume dwell", "confirm"]
    for phrase in gazePhrases {
        let said = "Proxa, " + phrase
        let addressed = Drive.addressed(said) ?? phrase
        check(GuideVoice.parse(said) == nil, "the lesson grammar ignores " + phrase)
        check(NumberOverlay.parse(addressed, showing: true) == nil && NumberOverlay.parse(addressed, showing: false) == nil,
              "the numbers grammar ignores " + phrase)
        check(PointerVoice.parse(addressed) == nil, "the pointer steps grammar ignores " + phrase)
        let highlight = HighlightRequest.parse(said) != nil
        check(highlight == (phrase == "click that" || phrase == "press that"), "only click that and press that are the highlight flow's: " + phrase)
    }
    // Every state of the switches, in both directions: exactly one owner, and the same one each time.
    for offered in [false, true] {
        for recent in [false, true] {
            for on in [false, true] {
                for drive in [false, true] {
                    func route(_ text: String) -> GazeRules.Route {
                        GazeRules.route("Proxa, " + text, highlightOffered: offered, recentlyOffered: recent, dwellOn: on, selfDrive: drive)
                    }
                    let pointer = on && drive
                    for phrase in ["click that", "press that"] {
                        let spoken: GazeRules.Spoken = phrase == "click that" ? .clickThat : .pressThat
                        let free = pointer && !offered && !recent
                        check(route(phrase) == (free ? .gaze(spoken) : .highlight), "click owner")
                    }
                    check(route("rest dwell") == (pointer ? .gaze(.rest) : .other), "rest dwell is claimed only with dwell on")
                    check(route("pause dwell") == (pointer ? .gaze(.rest) : .other), "pause dwell is claimed only with dwell on")
                    check(route("resume dwell") == (pointer ? .gaze(.resume) : .other), "resume dwell is claimed only with dwell on")
                    check(route("confirm") == (pointer ? .gaze(.confirm) : .other), "confirm is always claimed with dwell on, never otherwise")
                    check(route("resume") == .other && route("rest") == .other, "bare resume and rest are never claimed")
                    check(route("resume lesson") == .other && route("carry on") == .other, "lesson words are never claimed")
                }
            }
        }
    }
    check(GuideVoice.parse("Proxa, resume") == .resume, "a parked lesson still resumes")
    check(GazeRules.route("click that", highlightOffered: false, dwellOn: true) == .highlight, "no wake name: the old flow answers, the pointer does not claim it")
    check(GazeRules.route("Proxa, click that", highlightOffered: true, dwellOn: false) == .highlight, "the highlight flow keeps its click")
    check(GazeRules.route("proxa click that please", highlightOffered: false, dwellOn: true) == .other, "near misses are not claimed")
    // The lease grace is a few seconds, and a late "click that" is the highlight flow's answer, not a press.
    check(GazeRules.leaseGrace >= 2 && GazeRules.leaseGrace <= 10, "the highlight grace is a few seconds")
    gazeGoldenRouting()
}

/// What origin/main decided for each phrase the gaze code can take, written out by hand: the highlight flow got
/// the line when `HighlightRequest.parse(text, duringHighlight: offered)` was non-nil, and nothing else in this
/// router changed. With every switch off, the new router must give the same answer for every row, in Self Drive,
/// Learn and teaching alike (the router has no mode input of its own, and `selfDrive` only narrows the pointer).
private func gazeGoldenRouting() {
    struct Row { let said: String; let offered: Bool; let highlight: Bool }
    let rows: [Row] = [
        Row(said: "Proxa, click that", offered: false, highlight: true),
        Row(said: "Proxa, click that", offered: true, highlight: true),
        Row(said: "Proxa, press that", offered: false, highlight: true),
        Row(said: "Proxa, press that", offered: true, highlight: true),
        Row(said: "click that", offered: false, highlight: true),
        Row(said: "Proxa, rest dwell", offered: false, highlight: false),
        Row(said: "Proxa, rest dwell", offered: true, highlight: false),
        Row(said: "Proxa, pause dwell", offered: false, highlight: false),
        Row(said: "Proxa, resume dwell", offered: false, highlight: false),
        Row(said: "Proxa, resume dwell", offered: true, highlight: false),
        Row(said: "Proxa, confirm", offered: false, highlight: false),
        Row(said: "Proxa, confirm", offered: true, highlight: false),
        Row(said: "Proxa, resume", offered: false, highlight: false),
        Row(said: "Proxa, rest", offered: false, highlight: false)
    ]
    for row in rows {
        for recent in [false, true] {
            for drive in [false, true] {
                let got = GazeRules.route(row.said, highlightOffered: row.offered, recentlyOffered: recent, dwellOn: false, selfDrive: drive)
                let expected: GazeRules.Route = row.highlight ? .highlight : .other
                check(got == expected, "with dwell off, \(row.said) routes as origin/main did")
                check((HighlightRequest.parse(row.said, duringHighlight: row.offered) != nil) == row.highlight,
                      "the golden row still matches the highlight grammar: " + row.said)
            }
        }
    }
    // With dwell on, the pointer takes the phrase only in Self Drive with no offer and no recent one.
    let late = GazeRules.route("Proxa, click that", highlightOffered: false, recentlyOffered: true, dwellOn: true, selfDrive: true)
    check(late == .highlight, "a click that arrives just after a highlight lapsed is answered by the highlight flow")
    let learn = GazeRules.route("Proxa, click that", highlightOffered: false, recentlyOffered: false, dwellOn: true, selfDrive: false)
    check(learn == .highlight, "in Learn or teaching the old answer stands even with dwell on")
    let free = GazeRules.route("Proxa, click that", highlightOffered: false, recentlyOffered: false, dwellOn: true, selfDrive: true)
    check(free == .gaze(.clickThat), "with dwell on and no offer the pointer takes it")
    // The real routers, read as source: the highlight branch is guarded by the route, and the pointer hook runs
    // before the agent and the guide loop, so "resume" (which is not a gaze word) reaches the lesson as before.
    if let drive = try? String(contentsOfFile: "apps/macos/DriveSession.swift", encoding: .utf8),
       let gaze = drive.range(of: "handleGazeCommand(raw,"), let agent = drive.range(of: "handleAgentCommand(addressed)"),
       let guide = drive.range(of: "guideLoop.handle(raw,app:self)") {
        check(gaze.lowerBound < agent.lowerBound && agent.lowerBound < guide.lowerBound, "gaze hook, then agent, then guide loop")
    } else { check(false, "DriveSession.swift is readable") }
    if let main = try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8) {
        check(main.contains("route == .highlight, let reference = HighlightRequest.parse(text,duringHighlight:offered)"),
              "the highlight branch runs whenever the route says highlight")
        check(main.contains("dwellOn:gaze.enabled,selfDrive:model.mode == .selfDrive"), "the router is told the dwell key and the mode")
        if let start = main.range(of: "private func interruptForSpeech() {") {
            let body = String(main[start.upperBound...].prefix(120))
            check(body.contains("gaze.cancel(.speech)"), "speech reaches the gaze cancel first")
        } else { check(false, "interruptForSpeech is found") }
    } else { check(false, "main.swift is readable") }
    if let flow = try? String(contentsOfFile: "apps/macos/GazeFlow.swift", encoding: .utf8),
       let start = flow.range(of: "    func cancel(_") {
        let body = String(flow[start.upperBound...].prefix(700))
        check(body.contains("gate.cancel(") && body.contains("pressTask?.cancel()"), "every cancel renews the token and cancels the press task")
    } else { check(false, "GazeFlow.swift cancel is found") }
}

private func checkGazeFixationGate() {
    let wide = gazeBackTarget(frame: CGRect(x: 100, y: 100, width: 400, height: 30))
    let screen = gazeScreen()
    let frame = gazeFrame([wide], screen: screen)
    // A 200 point a second sweep across the whole control, with a little shake, at 20 samples a second.
    var rng = GazeRNG(91)
    var sweepEvents: [GazeDwell.Event] = []
    var engine = GazeEngine(seconds: 0.6)
    for i in 0..<100 {
        let t = Double(i) * 0.05
        let jx: Double = rng.signed(3)
        let jy: Double = rng.signed(3)
        let point = CGPoint(x: 80 + 200 * t + jx, y: 115 + jy)
        sweepEvents.append(engine.step(gazeInput(GazeSample(time: t, point: point), frame: frame, screen: screen)).event)
    }
    check(sweepEvents.allSatisfy { $0 == .none }, "a sweep across a wide Back starts nothing and presses nothing")
    // The same control held still does press, so the sweep result is not an empty check.
    var held = GazeEngine(seconds: 0.6)
    let still = gazeLook(&held, at: CGPoint(x: 200, y: 115), from: 0, seconds: 3, frame: frame)
    check(gazeCount(still) { if case .press = $0 { return true } else { return false } } == 1, "holding still on Back presses it once")
    // Slow wandering inside the radius is still a fixation. Wandering beyond it is not.
    var wander = GazeEngine(seconds: 0.6)
    var wandered: [GazeDwell.Event] = []
    for i in 0..<120 {
        let t = Double(i) * 0.05
        let swing = 60.0 * sin(t * 6.0)
        wandered.append(wander.step(gazeInput(GazeSample(time: t, point: CGPoint(x: 250 + swing, y: 115)), frame: frame, screen: screen)).event)
    }
    check(gazeCount(wandered) { if case .press = $0 { return true } else { return false } } == 0, "a sweep back and forth never presses")
    // A reading of the window that is too old counts down nothing.
    var stale = GazeEngine(seconds: 0.6)
    let old = gazeFrame([wide], screen: screen, fresh: false)
    let none = gazeLook(&stale, at: CGPoint(x: 200, y: 115), from: 0, seconds: 3, frame: old)
    check(none.allSatisfy { $0 == .none }, "a stale reading counts down nothing")
    var absent = GazeEngine(seconds: 0.6)
    check(gazeLook(&absent, at: CGPoint(x: 200, y: 115), from: 0, seconds: 3, frame: nil).allSatisfy { $0 == .none }, "no reading counts down nothing")
    // A sheet or dialog pauses dwell, so nothing counts down there, not even a plain Back.
    var dialog = GazeEngine(seconds: 0.6)
    var inDialog = screen
    inDialog.inDialog = true
    let sheet = gazeFrame([wide], screen: inDialog)
    var reasons: [GazeRules.Pause] = []
    var rng2 = GazeRNG(5)
    var dialogEvents: [GazeDwell.Event] = []
    for sample in gazeStill(CGPoint(x: 200, y: 115), jitter: 2, seconds: 3, rate: 20, from: 0, &rng2) {
        let out = dialog.step(gazeInput(sample, frame: sheet, screen: inDialog))
        if let why = out.paused { reasons.append(why) }
        dialogEvents.append(out.event)
    }
    check(reasons.count >= 59 && Set(reasons) == [.systemDialog], "a dialog pauses dwell on every sample")
    check(dialogEvents.allSatisfy { $0 == .none }, "nothing counts down in a dialog")
    // System permission prompt hosts are never read and never counted down.
    for host in GazeRules.systemPromptHosts {
        check(GazeRules.neverRead(host) && !GazeRules.mayRead(bundle: host), "never read: " + host)
        var facts = GazeRules.Facts()
        facts.featureOn = true
        facts.frontBundle = host
        check(GazeRules.pause(facts) == .protectedApp, "dwell rests over " + host)
        check(GazeRules.eligibility(wide, in: gazeScreen(host)) == .never, "no eligibility over " + host)
    }
    for host in ["com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent", "com.apple.tcc.AuthorizationPromptService"] {
        check(GazeRules.neverRead(host), "mixed case host is refused: " + host)
    }
}

private func checkGazeCooldown() {
    let screen = gazeScreen()
    let back = gazeBackTarget()
    let forward = gazeBackTarget("fwd", label: "Forward")
    let centre = CGPoint(x: 130, y: 115)
    func isPress(_ e: GazeDwell.Event) -> Bool { if case .press = e { return true } else { return false } }
    // A parked pointer presses once, however long it stays, and however the page changes under it.
    var engine = GazeEngine(seconds: 0.6)
    var all = gazeLook(&engine, at: centre, from: 0, seconds: 3, frame: gazeFrame([back], screen: screen))
    all += gazeLook(&engine, at: centre, from: 3, seconds: 4, frame: gazeFrame([forward], screen: screen))
    all += gazeLook(&engine, at: centre, from: 7, seconds: 4, frame: gazeFrame([back], screen: screen))
    all += gazeLook(&engine, at: centre, from: 11, seconds: 20, frame: gazeFrame([forward, back], screen: screen))
    check(gazeCount(all, isPress) == 1, "a parked pointer presses once and never again")
    // Leaving by more than the fixation radius and coming back arms it again.
    all += gazeLook(&engine, at: CGPoint(x: 700, y: 600), from: 31, seconds: 2, frame: gazeFrame([forward], screen: screen))
    all += gazeLook(&engine, at: centre, from: 33, seconds: 3, frame: gazeFrame([forward], screen: screen))
    check(gazeCount(all, isPress) == 2, "after leaving and returning it can press once more")
    // A nudge inside the radius does not count as leaving.
    var nudge = GazeEngine(seconds: 0.6)
    var nudged = gazeLook(&nudge, at: centre, from: 0, seconds: 2, frame: gazeFrame([back], screen: screen))
    nudged += gazeLook(&nudge, at: CGPoint(x: 150, y: 115), from: 2, seconds: 6, frame: gazeFrame([forward], screen: screen))
    check(gazeCount(nudged, isPress) == 1, "a small move does not release the cooldown")
    // The cooldown has a time as well as a distance: a fast return is held back.
    var quick = GazeEngine(seconds: 0.6)
    var fast = gazeLook(&quick, at: centre, from: 0, seconds: 1.2, frame: gazeFrame([back], screen: screen))
    check(gazeCount(fast, isPress) == 1, "the first look presses")
    fast += gazeLook(&quick, at: CGPoint(x: 700, y: 600), from: 1.25, seconds: 0.3, frame: gazeFrame([back], screen: screen))
    fast += gazeLook(&quick, at: centre, from: 1.6, seconds: 0.35, frame: gazeFrame([back], screen: screen))
    check(gazeCount(fast, isPress) == 1, "a return inside the cooldown does not press")
    // A pointer that has not moved since dwell was resumed never arms.
    var resumed = GazeEngine(seconds: 0.6)
    resumed.resume()
    var after = gazeLook(&resumed, at: centre, from: 0, seconds: 6, frame: gazeFrame([back], screen: screen))
    check(after.allSatisfy { $0 == .none }, "a pointer that has not moved since resume never arms")
    after += gazeLook(&resumed, at: CGPoint(x: 700, y: 600), from: 6, seconds: 1.5, frame: gazeFrame([back], screen: screen))
    after += gazeLook(&resumed, at: centre, from: 7.5, seconds: 3, frame: gazeFrame([back], screen: screen))
    check(gazeCount(after, isPress) == 1, "once it has moved it arms")
    // After typing stops, a parked pointer does not press either.
    var typed = GazeEngine(seconds: 0.6)
    let typing = gazeLook(&typed, at: centre, from: 0, seconds: 3, frame: gazeFrame([back], screen: screen)) { $0.secondsSinceKey = 0.2 }
    let later = gazeLook(&typed, at: centre, from: 3, seconds: 8, frame: gazeFrame([back], screen: screen))
    check(typing.allSatisfy { $0 == .none } && later.allSatisfy { $0 == .none }, "a parked pointer does not press when typing stops")
    // A mouse button cancels a countdown and starts the cooldown.
    var clicked = GazeEngine(seconds: 1.2)
    var run = gazeLook(&clicked, at: centre, from: 0, seconds: 0.8, frame: gazeFrame([back], screen: screen))
    run += gazeLook(&clicked, at: centre, from: 0.8, seconds: 0.1, frame: gazeFrame([back], screen: screen), button: true)
    run += gazeLook(&clicked, at: centre, from: 0.9, seconds: 6, frame: gazeFrame([back], screen: screen))
    check(gazeCount(run, isPress) == 0, "a click cancels a countdown and a parked pointer does not restart it")
    check(run.contains { if case .cancelled(.switchPress) = $0 { return true } else { return false } }, "the click is reported as a cancel")
    // Every way a person cancels a countdown leaves the pointer disarmed.
    for why in GazeCancel.byPerson {
        var other = GazeEngine(seconds: 1.2)
        var events = gazeLook(&other, at: centre, from: 0, seconds: 0.7, frame: gazeFrame([back], screen: screen))
        _ = other.cancel(why, at: 0.7)
        events += gazeLook(&other, at: centre, from: 0.75, seconds: 8, frame: gazeFrame([back], screen: screen))
        check(gazeCount(events, isPress) == 0, "cancel by " + why.rawValue + " leaves a parked pointer disarmed")
    }
}

private func checkGazeConfirmBinding() {
    let screen = gazeScreen()
    let frameRect = CGRect(x: 100, y: 100, width: 80, height: 30)
    let centre = CGPoint(x: 140, y: 115)
    let delete = gazeBackTarget("ax:3", label: "Delete", index: 3, frame: frameRect)
    func ready() -> GazeEngine {
        var engine = GazeEngine(seconds: 0.6)
        let events = gazeLook(&engine, at: centre, from: 0, seconds: 3, frame: gazeFrame([delete], screen: screen))
        check(events.contains { if case .ready = $0 { return true } else { return false } }, "Delete stops at ready")
        check(engine.isReady && engine.binding?.label == "Delete" && engine.binding?.key == "ax:3", "ready stores what was announced")
        return engine
    }
    func confirm(_ engine: inout GazeEngine, _ frame: GazeFrame?) -> GazeEngine.Confirm {
        engine.confirm(time: 4, frame: frame, tolerance: 12, top: gazeTop)
    }
    var same = ready()
    let moved = gazeBackTarget("ax:3", label: "Delete", index: 7, frame: frameRect)
    check(confirm(&same, gazeFrame([moved], screen: screen)) == .press(moved), "confirm presses the control found again, with its current index")
    check(!same.isReady && same.binding == nil, "ready is spent by a confirm")
    var again = same
    check(confirm(&again, gazeFrame([moved], screen: screen)) == .nothing, "a second confirm presses nothing")
    // The reviewer's case: index 3 is relabelled and moved after the 0.7 second refresh.
    var relabelled = ready()
    let other = gazeBackTarget("ax:3", label: "Cancel", index: 3, frame: frameRect)
    check(confirm(&relabelled, gazeFrame([other], screen: screen)) == .changed, "a relabelled control is not confirmed")
    check(!relabelled.isReady, "and ready ends")
    var shifted = ready()
    let away = gazeBackTarget("ax:3", label: "Delete", index: 3, frame: frameRect.offsetBy(dx: 300, dy: 40))
    check(confirm(&shifted, gazeFrame([away], screen: screen)) == .changed, "a moved control is not confirmed")
    var gone = ready()
    check(confirm(&gone, gazeFrame([], screen: screen)) == .changed, "a missing control is not confirmed")
    var role = ready()
    let radio = GazeTarget(key: "ax:3", index: 3, role: .checkbox, label: "Delete", frame: frameRect, source: .ax,
                           labelRisk: RiskTier.label("Delete"), enabled: true, duplicated: false)
    check(confirm(&role, gazeFrame([radio], screen: screen)) == .changed, "a different role is not confirmed")
    var old = ready()
    check(confirm(&old, gazeFrame([delete], screen: screen, fresh: false)) == .changed, "a stale reading is not confirmed")
    var wrongWindow = ready()
    check(confirm(&wrongWindow, gazeFrame([delete], screen: screen, window: 9)) == .changed, "another window is not confirmed")
    var wrongApp = ready()
    check(confirm(&wrongApp, gazeFrame([delete], screen: gazeScreen("other.app"))) == .changed, "another app is not confirmed")
    var noFrame = ready()
    check(confirm(&noFrame, nil) == .changed, "no reading is not confirmed")
    var sheet = ready()
    var dialogScreen = screen
    dialogScreen.inDialog = true
    check(confirm(&sheet, gazeFrame([delete], screen: dialogScreen)) == .changed, "a dialog is not confirmed")
    // A second control that now fits the pointer better is not the one that was announced.
    var crowd = ready()
    let rival = gazeBackTarget("ax:9", label: "Delete", index: 9, frame: frameRect.insetBy(dx: 30, dy: 5))
    check(confirm(&crowd, gazeFrame([delete, rival], screen: screen)) == .changed, "a better fitting rival is not confirmed")
    var nothing = GazeEngine(seconds: 0.6)
    check(confirm(&nothing, gazeFrame([delete], screen: screen)) == .nothing, "nothing ready, nothing confirmed")
    // Ready ends when the label or the frame changes under it, before any confirm.
    for change in 0..<2 {
        var engine = ready()
        let next = change == 0 ? other : away
        let events = gazeLook(&engine, at: centre, from: 3, seconds: 0.2, frame: gazeFrame([next], screen: screen))
        check(!engine.isReady, "ready ends when the label or place changes")
        check(events.contains { if case .cancelled = $0 { return true } else { return false } }, "and says so")
        check(engine.step(gazeInput(GazeSample(time: 9, point: centre), frame: gazeFrame([delete], screen: screen), screen: screen)).event == .none,
              "and does not come back by itself")
    }
    // It also ends by itself, with the pointer parked, after the ready window.
    var parked = ready()
    let late = gazeLook(&parked, at: centre, from: 3, seconds: 10, frame: gazeFrame([delete], screen: screen))
    check(late.contains { if case .cancelled(.expired) = $0 { return true } else { return false } } && !parked.isReady, "ready expires")
}

private func checkGazeLifecycle() {
    // Which hot keys may exist, for every state.
    for enabled in [false, true] {
        for resting in [false, true] {
            for ready in [false, true] {
                let wanted = GazeKeys.wanted(enabled: enabled, resting: resting, ready: ready)
                check(wanted.pause == (enabled && !resting), "the pause key exists only while dwell runs")
                check(wanted.confirm == (enabled && !resting && ready), "the confirm key exists only while a control is ready")
            }
        }
    }
    // And after every exit from ready there is nothing left to register.
    let screen = gazeScreen()
    let delete = gazeBackTarget("ax:3", label: "Delete", index: 3, frame: CGRect(x: 100, y: 100, width: 80, height: 30))
    let centre = CGPoint(x: 140, y: 115)
    func ready() -> GazeEngine {
        var engine = GazeEngine(seconds: 0.6)
        gazeLook(&engine, at: centre, from: 0, seconds: 3, frame: gazeFrame([delete], screen: screen))
        return engine
    }
    func keys(_ engine: GazeEngine) -> Bool {
        GazeKeys.wanted(enabled: true, resting: false, ready: engine.isReady).confirm
    }
    let base = ready()
    check(keys(base), "the confirm key is wanted while ready")
    for why in GazeCancel.allCases where why != .speech {
        var engine = ready()
        _ = engine.cancel(why, at: 3)
        check(!keys(engine), "no confirm key after cancel by " + why.rawValue)
    }
    var speech = ready()
    _ = speech.cancel(.speech, at: 3)
    check(keys(speech), "speech leaves ready alone, because Proxa confirm is speech")
    var edge = ready()
    _ = edge.step(GazeEngine.Input(time: 3.1, raw: CGPoint(x: 140, y: CGFloat(gazeTop) - 115), facts: gazeInput(GazeSample(time: 3.1, point: centre), frame: nil, screen: screen).facts,
                                   rest: true, buttonDown: false, frame: gazeFrame([delete], screen: screen), tolerance: 12, top: gazeTop))
    check(!keys(edge), "no confirm key after the pointer reaches a screen edge")
    var staleReading = ready()
    _ = gazeLook(&staleReading, at: centre, from: 3.1, seconds: 0.2, frame: gazeFrame([delete], screen: screen, fresh: false))
    check(!keys(staleReading), "no confirm key after the reading goes stale")
    var missing = ready()
    _ = gazeLook(&missing, at: centre, from: 3.1, seconds: 0.2, frame: nil)
    check(!keys(missing), "no confirm key when there is no reading")
    var paused = ready()
    _ = gazeLook(&paused, at: centre, from: 3.1, seconds: 0.2, frame: gazeFrame([delete], screen: screen)) { $0.reviewCardShowing = true }
    check(!keys(paused), "no confirm key under a review card")
    var typed = ready()
    _ = gazeLook(&typed, at: centre, from: 3.1, seconds: 0.2, frame: gazeFrame([delete], screen: screen)) { $0.secondsSinceKey = 0.1 }
    check(!keys(typed), "no confirm key after a key press")
    var clicked = ready()
    _ = gazeLook(&clicked, at: centre, from: 3.1, seconds: 0.2, frame: gazeFrame([delete], screen: screen), button: true)
    check(!keys(clicked), "no confirm key after a mouse click")
    var confirmed = ready()
    _ = confirmed.confirm(time: 3.5, frame: gazeFrame([delete], screen: screen), tolerance: 12, top: gazeTop)
    check(!keys(confirmed), "no confirm key after a confirm")
    // The press gate: every cancel, speech included, makes a press on its way stale.
    for why in GazeCancel.allCases {
        var gate = GazePressGate()
        let mine = gate.begin()
        check(gate.isCurrent(mine), "a new press is current")
        gate.cancel(why)
        check(!gate.isCurrent(mine), "a press on its way is stale after " + why.rawValue)
        let next = gate.begin()
        check(gate.isCurrent(next) && !gate.isCurrent(mine), "a later press does not revive an earlier one")
    }
    // Keys: no Control with Option, at least two modifiers, and never the same key twice.
    check(GazeKeys.parse("control+shift+return") == GazeKeys.confirmDefault, "the confirm default parses")
    check(GazeKeys.parse("control+shift+p") == GazeKeys.pauseDefault, "the pause default parses")
    check(GazeKeys.allowed(GazeKeys.confirmDefault) && GazeKeys.allowed(GazeKeys.pauseDefault), "the defaults are allowed")
    for bad in ["control+option+return", "option+control+p", "control+option+shift+p", "option+space", "return", "shift+p", "control+control+p",
                "control+shift+q", "control+shift+", "+p", "", "control+shift+return+p", "super+shift+p", "control+shift+f13"] {
        check(GazeKeys.parse(bad) == nil, "refused key: " + bad.debugDescription)
    }
    check(GazeKeys.parse("shift+control+k")?.text == "control+shift+k", "modifiers are put in order")
    for mods in GazeKeys.modifierChoices {
        for key in GazeKeys.keyChoices {
            check(GazeKeys.allowed(GazeKeys.Combo(modifiers: mods, key: key)), "every offered choice is allowed")
            check(!(mods.contains(.control) && mods.contains(.option)), "no offered choice uses Control with Option")
        }
    }
    check(GazeKeys.confirm(stored: "garbage") == GazeKeys.confirmDefault && GazeKeys.confirm(stored: nil) == GazeKeys.confirmDefault, "a bad stored key falls back")
    let confirm = GazeKeys.confirm(stored: "command+shift+k")
    check(GazeKeys.pause(stored: "command+shift+k", confirm: confirm) == GazeKeys.pauseDefault, "the two keys are never the same")
    check(GazeKeys.pause(stored: "control+command+g", confirm: confirm).text == "control+command+g", "a chosen pause key is kept")
    check(GazeKeys.confirmDefault.spoken == "Control Shift Return", "the key is named in words")
}

private func gazePresses(of events: [GazeDwell.Event]) -> Int {
    var n = 0
    for e in events { if case .press = e { n += 1 } }
    return n
}

private func checkGazeStillness() {
    let screen = gazeScreen()
    let centre = CGPoint(x: 130, y: 115)
    let back = gazeBackTarget()
    let good = gazeFrame([back], screen: screen)
    // The reviewer's sequence: a still pointer on Back, a countdown, speech, one stale reading, fresh readings.
    var engine = GazeEngine(seconds: 1.5)
    var events = gazeLook(&engine, at: centre, from: 0, seconds: 0.9, frame: good)
    check(engine.dwell.counting, "a countdown is running")
    _ = engine.cancel(.speech, at: 0.9)
    events += gazeLook(&engine, at: centre, from: 0.95, seconds: 0.1, frame: gazeFrame([back], screen: screen, fresh: false))
    events += gazeLook(&engine, at: centre, from: 1.05, seconds: 12, frame: good)
    check(gazePresses(of: events) == 0, "speech, one stale reading, then fresh ones: zero presses")
    // The same with the target missing for a moment instead of the reading stale.
    var gap = GazeEngine(seconds: 1.5)
    var more = gazeLook(&gap, at: centre, from: 0, seconds: 0.9, frame: good)
    _ = gap.cancel(.speech, at: 0.9)
    more += gazeLook(&gap, at: centre, from: 0.95, seconds: 0.2, frame: gazeFrame([], screen: screen))
    more += gazeLook(&gap, at: centre, from: 1.15, seconds: 12, frame: good)
    check(gazePresses(of: more) == 0, "speech, the control missing for a moment, then back: zero presses")
    // Speech with the pointer still and nothing missing also stays disarmed.
    var plain = GazeEngine(seconds: 1.5)
    var base = gazeLook(&plain, at: centre, from: 0, seconds: 0.9, frame: good)
    _ = plain.cancel(.speech, at: 0.9)
    base += gazeLook(&plain, at: centre, from: 0.95, seconds: 12, frame: good)
    check(gazePresses(of: base) == 0, "speech and a still pointer: zero presses")
    // After moving away and back, it works again.
    base += gazeLook(&plain, at: CGPoint(x: 700, y: 600), from: 13, seconds: 2, frame: good)
    base += gazeLook(&plain, at: centre, from: 15, seconds: 4, frame: good)
    check(gazePresses(of: base) == 1, "after moving on and returning it presses once")
    // Wake from sleep: a gap of hours between two samples, with the same still pointer, presses nothing.
    var sleeper = GazeEngine(seconds: 1.5)
    var slept = gazeLook(&sleeper, at: centre, from: 0, seconds: 1.0, frame: good)
    slept += gazeLook(&sleeper, at: centre, from: 20000, seconds: 12, frame: good)
    check(gazePresses(of: slept) == 0, "a still pointer across sleep does not press")
    var woken = GazeEngine(seconds: 1.5)
    var after = gazeLook(&woken, at: centre, from: 0, seconds: 3, frame: good)
    check(gazePresses(of: after) == 1, "the first look presses")
    after += gazeLook(&woken, at: centre, from: 20000, seconds: 12, frame: good)
    check(gazePresses(of: after) == 1, "and waking does not press again")
    // New content under a still pointer never arms: Back appears under a resting pointer.
    var fresh = GazeEngine(seconds: 0.6)
    var content = gazeLook(&fresh, at: centre, from: 0, seconds: 2, frame: gazeFrame([], screen: screen))
    content += gazeLook(&fresh, at: centre, from: 2, seconds: 12, frame: good)
    check(gazePresses(of: content) == 0, "Back appears under a resting pointer: zero presses")
    // A different control under a pointer that stays within its fixation.
    var swap = GazeEngine(seconds: 0.6)
    let other = gazeBackTarget("other", label: "Save")
    var changed = gazeLook(&swap, at: centre, from: 0, seconds: 2, frame: gazeFrame([other], screen: screen))
    changed += gazeLook(&swap, at: centre, from: 2, seconds: 12, frame: good)
    check(gazePresses(of: changed) == 0, "a different control under a still pointer: zero presses")
    // The front app or window changing under a still pointer.
    for window in [UInt32(9)] {
        var moved = GazeEngine(seconds: 0.6)
        var run = gazeLook(&moved, at: centre, from: 0, seconds: 2, frame: gazeFrame([], screen: screen))
        run += gazeLook(&moved, at: centre, from: 2, seconds: 2, frame: gazeFrame([], screen: screen, window: window))
        run += gazeLook(&moved, at: centre, from: 4, seconds: 12, frame: gazeFrame([back], screen: screen, window: window))
        check(gazePresses(of: run) == 0, "a new window with Back under a still pointer: zero presses")
    }
    var otherApp = GazeEngine(seconds: 0.6)
    var apps = gazeLook(&otherApp, at: centre, from: 0, seconds: 2, frame: gazeFrame([], screen: screen))
    apps += gazeLook(&otherApp, at: centre, from: 2, seconds: 12, frame: gazeFrame([back], screen: gazeScreen("other.app")))
    check(gazePresses(of: apps) == 0, "another app in front with Back under a still pointer: zero presses")
    // The legitimate case is unchanged: a pointer that arrives on Back and rests presses it.
    var arrive = GazeEngine(seconds: 0.6)
    var walk = gazeLook(&arrive, at: CGPoint(x: 600, y: 400), from: 0, seconds: 1, frame: good)
    walk += gazeLook(&arrive, at: centre, from: 1, seconds: 3, frame: good)
    check(gazePresses(of: walk) == 1, "arriving on Back and resting presses it once")
}

private func checkGazeDialogRule() {
    // The executor's rule: dialog subroles, floating windows, modal windows, default and cancel buttons.
    for sub in ["AXDialog", "AXSystemDialog", "AXFloatingWindow"] {
        check(GazeRules.isDialog(subrole: sub, role: "AXWindow", modal: false, sheets: 0, defaultButton: false, cancelButton: false, readFailed: false),
              "a window with subrole " + sub + " is a dialog")
    }
    check(GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXWindow", modal: true, sheets: 0, defaultButton: false, cancelButton: false, readFailed: false), "modal")
    check(GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXWindow", modal: false, sheets: 0, defaultButton: true, cancelButton: false, readFailed: false), "default button")
    check(GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXWindow", modal: false, sheets: 0, defaultButton: false, cancelButton: true, readFailed: false), "cancel button")
    check(GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXWindow", modal: false, sheets: 1, defaultButton: false, cancelButton: false, readFailed: false), "sheet")
    check(GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXSheet", modal: false, sheets: 0, defaultButton: false, cancelButton: false, readFailed: false), "sheet role")
    check(GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXWindow", modal: false, sheets: 0, defaultButton: false, cancelButton: false, readFailed: true), "a failed read is a dialog")
    check(!GazeRules.isDialog(subrole: "AXStandardWindow", role: "AXWindow", modal: false, sheets: 0, defaultButton: false, cancelButton: false, readFailed: false), "an ordinary window is not")
    // The rule agrees with the executor's own core rule for everything but sheets and failures.
    for sub in ["", "AXStandardWindow", "AXDialog", "AXFloatingWindow"] {
        for modal in [false, true] {
            for def in [false, true] {
                for cancel in [false, true] {
                    let ours = GazeRules.isDialog(subrole: sub, role: "AXWindow", modal: modal, sheets: 0, defaultButton: def, cancelButton: cancel, readFailed: false)
                    check(ours == NumberOverlay.isDialog(subrole: sub, modal: modal, defaultButton: def, cancelButton: cancel), "same rule as the executor")
                }
            }
        }
    }
    if let flow = try? String(contentsOfFile: "apps/macos/GazeFlow.swift", encoding: .utf8) {
        check(flow.contains("GazeRules.isDialog(") && flow.contains("readFailed: failed"), "the native read uses the shared rule and its failure flag")
        check(flow.contains("return GazeWindowRead(dialog: true, window: nil, fresh: nil, mayRead: nil)") &&
              flow.contains("guard let window = seen.window else { return (true, false) }"), "no focused window to read counts as a dialog")
        check(flow.contains("Task.detached(priority: .userInitiated) { App.gazeWindowRead(") &&
              flow.contains("nonisolated static func gazeWindowRead(") && flow.contains("WindowPrivacyMemo.entry(pid: pid, window: window)") &&
              flow.contains("GazePace.mayRead("), "dwell reads the window off the main thread and uses the kept privacy verdict")
        check(flow.contains("pace(paused: paused)") && flow.contains("GazePace.interval("), "the dwell timer slows while paused, locked or asleep")
    }
}

private func checkGazeKeyConflicts() {
    // The confirm key is never the pause key, whichever way they are stored.
    let same = "control+shift+p"
    let confirm = GazeKeys.confirm(stored: same)
    let pause = GazeKeys.pause(stored: same, confirm: confirm)
    check(confirm != pause, "equal stored keys are made different")
    check(GazeKeys.conflict(confirm: same, pause: same), "Settings can tell that they were equal")
    check(!GazeKeys.conflict(confirm: nil, pause: nil), "defaults do not conflict")
    let swapped = GazeKeys.pause(stored: nil, confirm: GazeKeys.pauseDefault)
    check(swapped != GazeKeys.pauseDefault && GazeKeys.allowed(swapped), "a confirm key equal to the pause default moves the pause key")
    for c in GazeKeys.modifierChoices {
        for k in GazeKeys.keyChoices {
            let combo = GazeKeys.Combo(modifiers: c, key: k)
            let got = GazeKeys.pause(stored: combo.text, confirm: combo)
            check(got != combo && GazeKeys.allowed(got), "never the same key twice, for every choice")
        }
    }
    if let flow = try? String(contentsOfFile: "apps/macos/GazeFlow.swift", encoding: .utf8) {
        check(flow.contains("keyFailures") && flow.contains("retryAfter"), "a key that cannot be registered is not retried every sample")
        check(flow.contains("var keyProblem"), "Settings can show that a key could not be registered")
    }
    if let view = try? String(contentsOfFile: "apps/macos/GazeSettingsView.swift", encoding: .utf8) {
        check(view.contains("keyProblem") && view.contains("GazeKeys.conflict"), "Settings shows both problems")
    }
}

private func gazeWide() -> GazeTarget {
    gazeBackTarget(frame: CGRect(x: 100, y: 100, width: 400, height: 30))
}

private func checkGazeRound3() {
    let screen = gazeScreen()
    let wide = gazeWide()
    let frame = gazeFrame([wide], screen: screen)
    // Item 1, probe P1: speech cancels a countdown on a wide Back. The pointer stays and then drifts inside Back.
    for drift in [25.0, 40.0, 90.0] {
        var engine = GazeEngine(seconds: 1.2)
        var events = gazeLook(&engine, at: CGPoint(x: 150, y: 115), from: 0, seconds: 1.0, frame: frame)
        check(engine.dwell.counting, "a countdown is running before the speech")
        _ = engine.cancel(.speech, at: 1.0)
        events += gazeLook(&engine, at: CGPoint(x: 150, y: 115), from: 1.0, seconds: 3, frame: frame)
        events += gazeLook(&engine, at: CGPoint(x: 150 + drift, y: 115), from: 4.0, seconds: 5, frame: frame)
        check(gazePresses(of: events) == 0, "speech, then a drift of \(Int(drift)) points inside the same control: zero presses")
    }
    // The disarm is lost only after the snap has been elsewhere, or nowhere, for half a second.
    var away = GazeEngine(seconds: 1.2)
    var run = gazeLook(&away, at: CGPoint(x: 150, y: 115), from: 0, seconds: 1.0, frame: frame)
    _ = away.cancel(.speech, at: 1.0)
    run += gazeLook(&away, at: CGPoint(x: 150, y: 115), from: 1.0, seconds: 2, frame: frame)
    check(away.disarmedKey == "back", "a person's cancel leaves its control disarmed")
    run += gazeLook(&away, at: CGPoint(x: 700, y: 600), from: 3.0, seconds: 0.2, frame: frame)
    check(away.disarmedKey == "back", "a short time elsewhere does not clear it")
    run += gazeLook(&away, at: CGPoint(x: 700, y: 600), from: 3.2, seconds: 1.5, frame: frame)
    check(away.disarmedKey == nil, "half a second elsewhere clears it")
    run += gazeLook(&away, at: CGPoint(x: 150, y: 115), from: 5, seconds: 4, frame: frame)
    check(gazePresses(of: run) == 1, "after leaving and returning it presses once")
    // A lost reading in between does not clear the disarm.
    var lost = GazeEngine(seconds: 1.2)
    var gap = gazeLook(&lost, at: CGPoint(x: 150, y: 115), from: 0, seconds: 1.0, frame: frame)
    _ = lost.cancel(.speech, at: 1.0)
    gap += gazeLook(&lost, at: CGPoint(x: 150, y: 115), from: 1.0, seconds: 1, frame: gazeFrame([wide], screen: screen, fresh: false))
    gap += gazeLook(&lost, at: CGPoint(x: 150, y: 115), from: 2.0, seconds: 6, frame: frame)
    check(gazePresses(of: gap) == 0 && lost.disarmedKey == "back", "a stale reading does not clear the disarm")
    // Item 2, probe P5: the pointer arrives on blank space, and 0.1 s later a reading with Back under it lands.
    var late = GazeEngine(seconds: 1.2)
    var arrived = gazeLook(&late, at: CGPoint(x: 700, y: 600), from: 0, seconds: 1.0, frame: gazeFrame([], screen: screen))
    arrived += gazeLook(&late, at: CGPoint(x: 150, y: 115), from: 1.0, seconds: 0.1, frame: gazeFrame([], screen: screen))
    arrived += gazeLook(&late, at: CGPoint(x: 150, y: 115), from: 1.1, seconds: 5, frame: frame)
    check(gazePresses(of: arrived) == 0, "Back lands 0.1 s after the pointer arrived: zero presses")
    // The control the pointer moves onto, in a reading that already had it, is still pressed.
    var moved = GazeEngine(seconds: 1.2)
    var onto = gazeLook(&moved, at: CGPoint(x: 700, y: 600), from: 0, seconds: 1.0, frame: frame)
    onto += gazeLook(&moved, at: CGPoint(x: 150, y: 115), from: 1.0, seconds: 4, frame: frame)
    check(gazePresses(of: onto) == 1, "moving onto a control that was already there still presses")
    // A new reading of the same page (new generation, same controls) is not new content.
    var same = GazeEngine(seconds: 1.2)
    var reread = gazeLook(&same, at: CGPoint(x: 700, y: 600), from: 0, seconds: 1.0, frame: frame)
    reread += gazeLook(&same, at: CGPoint(x: 150, y: 115), from: 1.0, seconds: 0.3, frame: frame)
    reread += gazeLook(&same, at: CGPoint(x: 150, y: 115), from: 1.3, seconds: 4, frame: gazeFrame([wide], screen: screen))
    check(gazePresses(of: reread) == 1, "a fresh reading with the same controls does not lock")
    // Item 3: the help list.
    let off = DefaultCommand.catalogue(dwellOn: false)
    check(!off.contains { $0.owner == .gaze }, "no gaze phrase is listed with dwell off")
    let on = DefaultCommand.catalogue(dwellOn: true)
    check(on.filter { $0.owner == .gaze }.count == 4, "four gaze phrases are listed with dwell on")
    check(off.map { $0.text } == on.filter { $0.owner != .gaze }.map { $0.text }, "with dwell off the list is the list without the pointer's phrases")
    let offLines = DefaultCommand.lines(dwellOn: false).map { $0.title + ": " + $0.text }.joined(separator: "\n")
    for word in ["click that", "press that", "rest dwell", "resume dwell"] {
        check(!offLines.contains(word), "the help list does not mention " + word + " with dwell off")
        check(DefaultCommand.lines(dwellOn: true).map { $0.text }.joined().contains(word), "and does with dwell on: " + word)
    }
    let mainClick = "click · click the back button · show grid · show numbers · click 14 · next numbers · hide numbers · scan numbers · double click budget · right click budget"
    let clickLine = DefaultCommand.lines(dwellOn: false).first { $0.title == "Click" }?.text ?? ""
    check(clickLine == mainClick, "the Click line is exactly main's")
    // Item 4: the settings words.
    if let view = try? String(contentsOfFile: "apps/macos/GazeSettingsView.swift", encoding: .utf8) {
        check(!view.contains("cannot click with it"), "no wrong claim that Proxa cannot click")
        check(view.contains("unless you turn on Dwell to click"), "the words name the switch")
        check(view.contains("if dwellFlag || check.checking"), "the settings poll runs only while dwell is on or the corner check runs")
    } else { check(false, "GazeSettingsView.swift is readable") }
    // Item 5: a dialog is asked for again, synchronously, just before the press.
    if let flow = try? String(contentsOfFile: "apps/macos/GazeFlow.swift", encoding: .utf8),
       let ask = flow.range(of: "self.gazeWindowState(context.origin.pid)"), let go = flow.range(of: "self.agentExecutor.perform(step") {
        check(ask.lowerBound < go.lowerBound, "the window is asked about before the press")
        check(flow.contains("GazeRules.dialogNow"), "and a dialog refuses it in words")
        check(flow.contains("private var ringStorage: GazeRing?") && !flow.contains("let ring = GazeRing()"), "the ring window is made lazily")
        check(flow.contains("GazeKeys.typingIgnored("), "the confirm key's own press is not typing")
    } else { check(false, "GazeFlow.swift order is checkable") }
    // Item 6: holding the confirm key's modifiers while ready is not typing.
    let combo = GazeKeys.confirmDefault
    let held: Set<GazeKeys.Modifier> = [.control, .shift]
    check(GazeKeys.typingIgnored(ready: true, registered: true, held: held, combo: combo), "ignored while ready and registered")
    check(!GazeKeys.typingIgnored(ready: false, registered: true, held: held, combo: combo), "not while nothing is ready")
    check(!GazeKeys.typingIgnored(ready: true, registered: false, held: held, combo: combo), "not when the key is not registered")
    check(!GazeKeys.typingIgnored(ready: true, registered: true, held: [.shift], combo: combo), "not with only some of the modifiers")
    let delete = gazeBackTarget("ax:3", label: "Delete", index: 3, frame: CGRect(x: 100, y: 100, width: 80, height: 30))
    for ignored in [false, true] {
        var engine = GazeEngine(seconds: 0.6)
        let ready = gazeLook(&engine, at: CGPoint(x: 140, y: 115), from: 0, seconds: 3, frame: gazeFrame([delete], screen: screen))
        check(ready.contains { if case .ready = $0 { return true } else { return false } }, "Delete reaches ready")
        let typing = GazeKeys.typingIgnored(ready: engine.isReady, registered: true, held: held, combo: combo) == false
        _ = gazeLook(&engine, at: CGPoint(x: 140, y: 115), from: 3, seconds: 0.1, frame: gazeFrame([delete], screen: screen)) { facts in
            if ignored { facts.secondsSinceKey = .infinity } else { facts.secondsSinceKey = 0.05 }
        }
        check(engine.isReady == ignored || typing == false, "ready survives the key press only when it is ignored")
        if ignored { check(engine.isReady, "ready survives the confirm key's own press") } else { check(!engine.isReady, "other typing ends ready") }
    }
    // Item 7: a pending planner question wins "confirm".
    let pending = GazeRules.route("Proxa, confirm", highlightOffered: false, dwellOn: true, selfDrive: true, questionPending: true)
    check(pending == .other, "a pending question keeps its confirm")
    let free = GazeRules.route("Proxa, confirm", highlightOffered: false, dwellOn: true, selfDrive: true, questionPending: false)
    check(free == .gaze(.confirm), "without one the pointer answers it")
    for word in ["click that", "rest dwell", "resume dwell"] {
        let still = GazeRules.route("Proxa, " + word, highlightOffered: false, dwellOn: true, selfDrive: true, questionPending: true)
        check(still != .other, "other pointer words are unchanged by a pending question: " + word)
    }
    if let drive = try? String(contentsOfFile: "apps/macos/DriveSession.swift", encoding: .utf8),
       let held = drive.range(of: "let heldQuestion = agentLoop.followUp.take()"),
       let hook = drive.range(of: "handleGazeCommand(raw,questionPending:heldQuestion != nil || heldSave != nil)") {
        check(held.lowerBound < hook.lowerBound, "the pending question is taken before the pointer hook and told to it")
    } else { check(false, "DriveSession.swift passes the pending question") }
    // Item 9: the ready words name the key only when it is there.
    check(GazeRules.readySentence(confirmKey: true) == GazeRules.readySentence, "with the key: the usual sentence")
    check(GazeRules.readySentence(confirmKey: false) == "Say Proxa confirm", "without the key: no mention of it")
    let words = GazeRules.Ring.text(label: "Send", state: .ready(key: "k", since: 0), progress: 1, eligibility: .readyOnly, confirmKey: false)
    check(words == "Send is ready. Say Proxa confirm.", "the spoken ring text drops the key too")
}
