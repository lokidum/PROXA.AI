import Testing
@testable import ProxaPresentation

struct KineticTests {
    @Test(arguments: ProxaState.allCases)
    func everySampleHasUsableGeometry(_ state: ProxaState) throws {
        let strands = ProxaGeometry.points(for: state, t: 0, audioLevel: 0).map(\.strand)
        #expect(strands.first == 0)
        #expect(strands == strands.sorted())
        for seconds in [0.0, 1.0 / 60, 0.39, 1.2, 4.0, 60.125, 3600.0] {
            for power in [0.0, 1.0] {
                let points = ProxaGeometry.points(for: state, t: seconds, audioLevel: power)
                let context: Comment = "Time \(seconds), power \(power)"
                try #require(points.count == 144, context)
                #expect(points.map(\.strand) == strands, context)
                let bad = points.firstIndex { point in
                    let p = point.pos
                    return !p.x.isFinite || !p.y.isFinite || !p.z.isFinite ||
                        max(abs(p.x), abs(p.y), abs(p.z)) > 1 ||
                        !point.alpha.isFinite || !(0...1).contains(point.alpha) ||
                        !point.radius.isFinite || !(0.025...0.125).contains(point.radius) ||
                        !(0..<144).contains(point.strand) ||
                        !point.blade.isFinite || !(0...1).contains(point.blade)
                }
                #expect(bad == nil, context)
            }
        }
    }

    @Test(arguments: ProxaState.allCases)
    func samplingIsIndependentOfThePreviousFrame(_ state: ProxaState) {
        let before = ProxaGeometry.points(for: state, t: 0.4, audioLevel: 0.55)
        _ = ProxaGeometry.points(for: .offline, t: 4, audioLevel: 0)
        let after = ProxaGeometry.points(for: state, t: 0.4, audioLevel: 0.55)
        #expect(before.map(\.pos) == after.map(\.pos))
        #expect(before.map(\.radius) == after.map(\.radius))
        #expect(before.map(\.alpha) == after.map(\.alpha))
        #expect(before.map(\.strand) == after.map(\.strand))
    }
}

extension KineticTests {
    @Test func interruptionStartsWhereThePreviousShapeStopped() {
        var motion = MarkTransition()
        let start = motion.start
        motion.change(from:.idle,to:.thinking,at:start,level:0,still:false)
        let now = start.addingTimeInterval(0.11)
        let displayed = MarkTransition.sample(.thinking,motion.elapsed(now),0,motion.origin)
        motion.change(from:.thinking,to:.working,at:now,level:0,still:false)
        #expect(motion.origin.map(\.pos) == displayed.map(\.pos))
        let finished = MarkTransition.sample(.working,0.45,0,motion.origin)
        #expect(finished.map(\.pos) == ProxaGeometry.points(for:.working,t:0.45,audioLevel:0).map(\.pos))
        for target in [ProxaState.stuck,.paused] {
            motion.change(from:.working,to:target,at:now,level:0,still:false)
            #expect(motion.origin.isEmpty)
        }
        motion.change(from:.paused,to:.listening,at:now,level:1,still:true)
        #expect(motion.origin.isEmpty)
    }

    @Test func legibilityAtMaximumTransparency() {
        for value in [-1.0,0,0.55,1,2,.nan] {
            #expect(SurfaceTokens(scheme:.dark).railOpacity(value) >= 0.8999)
            #expect(SurfaceTokens(scheme:.light).railOpacity(value) >= 0.8299)
        }
    }
}

extension KineticTests {
    @Test func pausedTimelineRetainsFinalFrameWhenMotionReturns() {
        let motion = MarkTransition()
        let stale = motion.start.addingTimeInterval(-3)
        for state in ProxaState.allCases {
            let time = motion.frameTime(stale,state:state,settled:true)
            #expect(time == (state.settles ? MarkTransition.restingTime : 0))
            #expect(motion.frameTime(stale,state:state,settled:false) == 0)
            if state.settles {
                let frame = MarkTransition.sample(state,time,0,[])
                let final = ProxaGeometry.points(for:state,t:2,audioLevel:0)
                #expect(frame.map(\.pos) == final.map(\.pos))
                #expect(frame.map(\.alpha) == final.map(\.alpha))
            }
        }
    }
}

extension KineticTests {
    @Test func invalidLevelsUseExactSilentGeometry() {
        for (raw, clamped) in [(Double.nan,0.0),(.infinity,0),(-1,0),(3,1)] {
            let actual = MarkTransition.sample(.listening,0.25,raw,[])
            let expected = MarkTransition.sample(.listening,0.25,clamped,[])
            #expect(actual.map(\.pos) == expected.map(\.pos))
            #expect(actual.map(\.alpha) == expected.map(\.alpha))
            #expect(actual.map(\.radius) == expected.map(\.radius))
        }
    }
}

extension KineticTests {
    @Test func hurricaneKeepsItsBladeTopology() {
        let expected = [40, 28, 28, 24, 24].enumerated().flatMap { strand, count in
            Array(repeating: strand, count: count)
        }
        for state in ProxaState.allCases {
            let points = ProxaGeometry.points(for:state,t:0.4,audioLevel:0.8)
            if state == .idle || state == .listening {
                #expect(points.map(\.strand) == expected)
                #expect(points.prefix(96).allSatisfy { $0.blade == 1 && $0.alpha == 1 })
                #expect(points.suffix(48).allSatisfy { $0.blade == 0 })
            } else {
                #expect(points.allSatisfy { $0.blade == 0 })
            }
        }
    }

    @Test func listeningFlanksFollowGainAndRestAtSilence() {
        for time in [0.0, 0.11, 0.45, 1.25, 4.0] {
            func flanks(_ state: ProxaState, _ gain: Double) -> ArraySlice<RibbonPoint> {
                ProxaGeometry.points(for:state,t:time,audioLevel:gain).suffix(48)
            }
            let idle = flanks(.idle,1)
            let silence = flanks(.listening,0)
            let half = flanks(.listening,0.5)
            let peak = flanks(.listening,1)
            #expect(idle.allSatisfy { $0.alpha == 0 })
            #expect(silence.allSatisfy { $0.alpha > 0 && $0.pos.y == 0 })
            #expect(peak.allSatisfy { abs($0.pos.x) >= 0.59 })
            #expect(peak.contains { abs($0.pos.y) > 0.16 })
            #expect(zip(half,peak).allSatisfy { $0.pos.y * 2 == $1.pos.y })
        }
    }
}

extension KineticTests {
    @Test func interruptedGlassMorphPreservesItsCoverage() {
        for target in [ProxaState.thinking, .listening, .working] {
            for time in [0.0, 0.09, 0.11, 0.45] {
                var motion = MarkTransition()
                let start = motion.start
                motion.change(from:.idle,to:target,at:start,level:0.8,still:false)
                let now = start.addingTimeInterval(time)
                let visible = MarkTransition.sample(target,motion.elapsed(now),0.8,motion.origin)
                motion.change(from:target,to:.listening,at:now,level:0.8,still:false)
                #expect(motion.origin.map(\.blade) == visible.map(\.blade))
                let next = MarkTransition.sample(.listening,0,0.8,motion.origin)
                #expect(zip(visible,next).allSatisfy { abs($0.blade-$1.blade) < 0.000001 })
                #expect(zip(visible,next).allSatisfy { abs($0.listeningWeight-$1.listeningWeight) < 0.000001 })
                if target != .listening { #expect(visible.allSatisfy { $0.listeningWeight == 0 }) }
                #expect(next.allSatisfy { (0...1).contains($0.blade) })
            }
        }
    }
}
