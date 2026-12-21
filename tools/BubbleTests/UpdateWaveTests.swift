import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct UpdateWaveTests {
    private typealias M = UpdateWaveMotion

    @Test func timelineIsCappedAtThirtyFramesASecond() {
        #expect(M.frameInterval == 1.0 / 30)
    }

    @Test func levelRisesWithTheDownloadAndStaysInside() {
        var last = -1.0
        for step in 0...20 {
            let p = Double(step) / 20
            let level = M.level(progress: p, phase: .downloading, seconds: 1)
            #expect(level > last)
            #expect((0...1).contains(level))
            last = level
        }
        for bad in [-3.0, .nan, .infinity, 9] {
            let level = M.level(progress: bad, phase: .downloading, seconds: 1)
            #expect((0...1).contains(level))
        }
        #expect(M.percent(0.426) == 42)
        #expect(M.percent(.nan) == 0)
        #expect(M.percent(4) == 100)
    }

    @Test func surfaceIsFiniteAndBoundedEverywhere() {
        for phase in UpdateWavePhase.allCases {
            for seconds in [0.0, 0.016, 0.59, 1.1, 2.59, 7.5, 3600] {
                for layer in 0..<M.layers {
                    for x in stride(from: 0.0, through: 1.0, by: 0.125) {
                        let y = M.surface(x: x, layer: layer, progress: 0.5, phase: phase, seconds: seconds)
                        #expect(y.isFinite && (0...1).contains(y))
                    }
                }
            }
        }
    }

    @Test func downloadSwellsGently() {
        let a = M.surface(x: 0.3, layer: 1, progress: 0.5, phase: .downloading, seconds: 0.2)
        let b = M.surface(x: 0.3, layer: 1, progress: 0.5, phase: .downloading, seconds: 1.4)
        #expect(a != b)
        #expect(abs(a - b) < 0.12)
        #expect(M.swell(0) == 0)
        #expect(abs(M.swell(M.swellPeriod / 4) - 1) < 1e-9)
    }

    @Test func verifyingCrestRollsAcrossAndWraps() {
        #expect(M.crest(0) == 0)
        #expect(abs(M.crest(M.curlPeriod / 2) - 0.5) < 1e-9)
        #expect(M.crest(M.curlPeriod * 0.25) < M.crest(M.curlPeriod * 0.75))
        #expect(M.crest(M.curlPeriod * 1.25) == M.crest(M.curlPeriod * 0.25))
        #expect(M.crestHeight(phase: .verifying, seconds: 5) > 0)
        #expect(M.crestHeight(phase: .downloading, seconds: 5) == 0)
    }

    @Test func crashSplashesThenCalmsWithATick() {
        let start = M.crash(0)
        #expect(start == UpdateCrash(fall: 0, splash: 0, calm: 0, tick: false))
        let falling = M.crash(M.fallEnd / 2)
        #expect(falling.fall > 0 && falling.fall < 1 && falling.splash == 0)
        let splashing = M.crash((M.fallEnd + M.splashEnd) / 2)
        #expect(splashing.fall == 1 && splashing.splash > 0 && splashing.calm == 0)
        let calming = M.crash((M.splashEnd + M.calmEnd) / 2)
        #expect(calming.splash == 1 && calming.calm > 0 && !calming.tick)
        #expect(M.crash(M.calmEnd).tick)
        #expect(M.crestHeight(phase: .ready, seconds: M.fallEnd) == 0)
        let flying = (0..<M.droplets).compactMap { M.droplet($0, seconds: M.fallEnd + 0.2) }
        #expect(flying.count >= M.droplets / 2)
        for index in 0..<M.droplets {
            #expect(M.droplet(index, seconds: 0.1) == nil)
            #expect(M.droplet(index, seconds: M.calmEnd) == nil)
        }
        #expect(M.droplet(-1, seconds: 1) == nil && M.droplet(M.droplets, seconds: 1) == nil)
        for phase in [UpdateWavePhase.ready, .installing] {
            #expect(M.amplitude(phase: phase, seconds: M.calmEnd) == 0)
            #expect(M.level(progress: 0.3, phase: phase, seconds: M.calmEnd) == 1)
            let flat = M.surface(x: 0.4, layer: 2, progress: 0.3, phase: phase, seconds: 30)
            #expect(flat == 1)
            #expect(M.settled(phase: phase, seconds: M.calmEnd))
            #expect(!M.settled(phase: phase, seconds: 1))
        }
        #expect(!M.settled(phase: .downloading, seconds: 99))
        #expect(M.settled(phase: .failed, seconds: 0))
    }

    @Test(arguments: UpdateWavePhase.allCases)
    func accessibilityLabelAlwaysNamesTheState(_ phase: UpdateWavePhase) throws {
        let view = UpdateWaveView(progress: 0.42, phase: phase)
        let label = try view.body.inspect().accessibilityLabel().string()
        #expect(label.hasPrefix(phase.title))
        if phase.showsPercent { #expect(label.hasSuffix("42 per cent")) }
        let still = UpdateWaveView(progress: 0.42, phase: phase, forceStill: true)
        #expect(try still.body.inspect().accessibilityLabel().string() == label)
    }

    @Test func reduceMotionShowsAPlainLevelAndThePercentage() throws {
        let view = UpdateWaveView(progress: 0.42, phase: .downloading, forceStill: true)
        let text = try view.inspect().find(text: "Downloading the update · 42%")
        #expect(try text.string().contains("42%"))
        #expect(throws: (any Error).self) { try view.inspect().find(ViewType.TimelineView.self) }
        let early = try pixels(.downloading, at: 0, still: true)
        let later = try pixels(.downloading, at: 9.3, still: true)
        #expect(early == later)
        let moving = try pixels(.downloading, at: 0)
        let moved = try pixels(.downloading, at: 0.8)
        #expect(moving != moved)
    }

    @Test func motionDrawsEachPhaseDifferently() throws {
        let verifying = try pixels(.verifying, at: 0.6)
        let rolled = try pixels(.verifying, at: 1.5)
        #expect(verifying != rolled)
        let splash = try pixels(.ready, at: 1.0)
        let calm = try pixels(.ready, at: M.calmEnd)
        let calmLater = try pixels(.ready, at: M.calmEnd + 5)
        #expect(splash != calm)
        #expect(calm == calmLater)
    }

    @Test func contrastAndTransparencyChangeTheDrawing() throws {
        let plain = try pixels(.downloading, at: 0.5)
        let solid = try pixels(.downloading, at: 0.5, opaque: true)
        let high = try pixels(.downloading, at: 0.5, high: true)
        #expect(plain != solid)
        #expect(plain != high)
    }

    @Test func announcesPhasesAndQuarters() {
        typealias S = UpdateWaveSpeech
        #expect(S.announcement(from: nil, to: (.checking, 0)) == "Checking for updates")
        #expect(S.announcement(from: (.checking, 0), to: (.downloading, 0)) == "Downloading the update")
        #expect(S.announcement(from: (.downloading, 0.1), to: (.downloading, 0.2)) == nil)
        #expect(S.announcement(from: (.downloading, 0.2), to: (.downloading, 0.26)) == "Downloaded 25 per cent")
        #expect(S.announcement(from: (.downloading, 0.26), to: (.downloading, 0.49)) == nil)
        #expect(S.announcement(from: (.downloading, 0.49), to: (.downloading, 0.8)) == "Downloaded 75 per cent")
        #expect(S.announcement(from: (.downloading, 0.99), to: (.downloading, 1)) == "Downloaded 100 per cent")
        #expect(S.announcement(from: (.downloading, 1), to: (.verifying, 1)) == "Checking the update is genuine")
        #expect(S.announcement(from: (.verifying, 1), to: (.ready, 1)) == "Update ready")
        #expect(S.announcement(from: (.ready, 1), to: (.installing, 1)) == "Installing the update")
        #expect(S.announcement(from: (.verifying, 1), to: (.failed, 1)) == "Update failed")
        #expect(S.announcement(from: (.verifying, 1), to: (.verifying, 1)) == nil)
    }

    private func pixels(_ phase: UpdateWavePhase, at seconds: Double, still: Bool = false,
                        opaque: Bool = false, high: Bool = false) throws -> Data {
        let frame = UpdateWaveFrame(progress: 0.42, phase: phase, seconds: seconds, still: still, opaque: opaque, high: high)
            .frame(width: 160, height: 130)
        let renderer = ImageRenderer(content: frame)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let bytes = try #require(image.dataProvider?.data) as Data
        let width = (image.width * image.bitsPerPixel + 7) / 8
        var result = Data()
        for row in 0..<image.height {
            let start = row * image.bytesPerRow
            result.append(bytes[start..<(start + width)])
        }
        return result
    }
}
