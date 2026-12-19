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
        #expect(!match(start,underway))
        let still = try pixels(state, at: 0, level: 0, still: true)
        let quiet = try pixels(state, at: 12, level: 1, still: true)
        #expect(match(still,quiet))
        let settles: Set<ProxaState> = [.paused, .offline, .stuck, .done]
        #expect(state.settles == settles.contains(state))
    }

    @Test func inputPowerIsBounded() throws {
        let quiet = try pixels(.listening, at: 0.25, level: 0)
        let loud = try pixels(.listening, at: 0.25, level: 1)
        #expect(!match(quiet,loud))
        for level in [-1.0, Double.nan, .infinity] {
            let frame = try pixels(.listening, at: 0.25, level: level)
            #expect(match(frame,quiet))
        }
        let clipped = try pixels(.listening, at: 0.25, level: 10)
        #expect(match(clipped,loud))
    }

    private func pixels(_ state: ProxaState, at seconds: Double, level: Double = 0.7,
                        still: Bool = false, high: Bool = false) throws -> Data {
        let frame = MarkFrame(state: state, seconds: seconds, level: level, still: still, high: high)
            .frame(width: 48, height: 48)
        let renderer = ImageRenderer(content: frame)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        return try pixelRows(image)
    }
}

@MainActor
struct RailTests {
    @Test func adaptiveRailKeepsOpaqueFallbackIndependentOfGlass() throws {
        func pixels(_ scheme: ColorScheme, liquid: Bool) throws -> Data {
            let view = RailSurface(liquid:liquid,opaque:true)
                .frame(width:70,height:356).environment(\.colorScheme,scheme)
            let image = try #require(ImageRenderer(content:view).cgImage)
            return try pixelRows(image)
        }
        let light = try pixels(.light,liquid:true)
        let dark = try pixels(.dark,liquid:true)
        #expect(!match(light,dark))
        #expect(try match(pixels(.light,liquid:false),light))
        #expect(try match(pixels(.dark,liquid:false),dark))
        let surface = RailSurface(liquid:true,opaque:true)
        #expect(try surface.body.inspect().zStack().count == 2)
    }
}

// Compare visible pixels only. CGImage providers can have undefined row padding.
private func pixelRows(_ image:CGImage) throws -> Data {
    let bytes = try #require(image.dataProvider?.data) as Data
    let width = (image.width * image.bitsPerPixel + 7) / 8
    var result = Data()
    for row in 0..<image.height {
        let start = row * image.bytesPerRow
        result.append(bytes[start..<(start+width)])
    }
    return result
}

// Repeated gradient compositing can round two 8-bit levels apart on isolated
// channels. A larger change or a coherent shift (over 0.1%) fails the check.
private func match(_ a:Data, _ b:Data) -> Bool {
    guard a.count == b.count else { return false }
    var outliers = 0
    for (x,y) in zip(a,b) {
        let delta = abs(Int(x)-Int(y))
        if delta > 2 { return false }
        if delta == 2 { outliers += 1 }
    }
    return outliers <= a.count/1000
}

extension RailTests {
    @Test(arguments:[ColorScheme.light,ColorScheme.dark])
    func selectedControlHasOverlayContrast(_ scheme:ColorScheme) {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        func luminance(_ colour:Color) -> Double {
            let c = colour.resolve(in:environment)
            return 0.2126*Double(c.linearRed) + 0.7152*Double(c.linearGreen) + 0.0722*Double(c.linearBlue)
        }
        let palette = SurfaceTokens(scheme:scheme)
        let background = luminance(palette.selectedFill)
        let foreground = luminance(palette.selectedIcon)
        #expect((background+0.05)/(foreground+0.05) >= 7)
    }
}
