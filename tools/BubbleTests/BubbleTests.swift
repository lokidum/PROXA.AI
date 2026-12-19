import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor
struct BubbleTests {
    @Test func labelsAndStillSymbolsAreDistinct() throws {
        let labels = ProxaState.allCases.map(\.label)
        #expect(labels.count == 12)
        #expect(Set(labels).count == labels.count)
        #expect(labels.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        let shapes = try ProxaState.allCases.map { try pixels($0, at: 0, still: true, high: true) }
        #expect(Set(shapes).count == labels.count)
    }

    @Test(arguments: ProxaState.allCases)
    func announcesCurrentState(_ state: ProxaState) throws {
        let mark = ProxaMarkView(state: state, level: 0.6)
        let actual = try mark.body.inspect().accessibilityLabel().string()
        #expect(actual == state.label)
    }

    @Test(arguments: ProxaState.allCases)
    func hasMotionAndAnEquivalentStillFrame(_ state: ProxaState) throws {
        let start = try pixels(state, at: 0.05)
        let underway = try pixels(state, at: 0.45)
        #expect(start != underway)
        let still = try pixels(state, at: 0, level: 0, still: true)
        let quiet = try pixels(state, at: 12, level: 1, still: true)
        #expect(still == quiet)
        let settles: Set<ProxaState> = [.paused, .offline, .stuck, .done]
        #expect(state.settles == settles.contains(state))
    }

    @Test func inputPowerIsBounded() throws {
        let quiet = try pixels(.listening, at: 0.25, level: 0)
        let loud = try pixels(.listening, at: 0.25, level: 1)
        #expect(quiet != loud)
        for level in [-1.0, Double.nan, .infinity] {
            let frame = try pixels(.listening, at: 0.25, level: level)
            #expect(frame == quiet)
        }
        let clipped = try pixels(.listening, at: 0.25, level: 10)
        #expect(clipped == loud)
    }

    private func pixels(_ state: ProxaState, at seconds: Double, level: Double = 0.7,
                        still: Bool = false, high: Bool = false) throws -> Data {
        let frame = MarkFrame(state: state, seconds: seconds, level: level, still: still, high: high)
            .frame(width: 48, height: 48)
        let renderer = ImageRenderer(content: frame)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let bytes = try #require(image.dataProvider?.data)
        return bytes as Data
    }
}
