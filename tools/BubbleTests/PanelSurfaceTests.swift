import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct PanelSurfaceTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func readingContrast(_ scheme: ColorScheme) {
        let palette = SurfaceTokens(scheme: scheme)
        var env = EnvironmentValues()
        env.colorScheme = scheme
        func light(_ colour: Color) -> Double {
            let c = colour.resolve(in: env)
            return 0.2126 * Double(c.linearRed) + 0.7152 * Double(c.linearGreen) + 0.0722 * Double(c.linearBlue)
        }
        func ratio(_ a: Color, _ b: Color) -> Double {
            let x = light(a), y = light(b)
            return (max(x,y) + 0.05) / (min(x,y) + 0.05)
        }
        for background in [palette.surface, palette.surfaceRaised] {
            #expect(ratio(palette.textPrimary, background) >= 7)
            #expect(ratio(palette.textSecondary, background) >= 7)
            #expect(ratio(palette.accent, background) >= 4.5)
            #expect(ratio(palette.stopText, background) >= 4.5)
        }
        #expect(ratio(palette.sliderTrack, palette.surfaceRaised) >= 3)
        #expect(ratio(.white, Ink.primary) >= 4.5)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func solidSurfaceIgnoresBackdropAndSlider(_ scheme: ColorScheme) throws {
        for high in [false, true] {
            func pixel(_ setting: Double, _ backdrop: Color) throws -> [UInt8] {
                let panel = PanelSurface(radius: 24, liquid: true, highContrast: high,
                                         opaque: !high, transparency: setting)
                let view = panel.frame(width: 120, height: 80).background(backdrop)
                    .environment(\.colorScheme, scheme)
                let image = try #require(ImageRenderer(content: view).cgImage)
                let bytes = try #require(image.dataProvider?.data)
                let pointer = try #require(CFDataGetBytePtr(bytes))
                let start = image.bytesPerRow * 40 + 60 * image.bitsPerPixel / 8
                return (0..<(image.bitsPerPixel / 8)).map { pointer[start + $0] }
            }
            #expect(try pixel(0, .white) == pixel(1, .black))
        }
    }

    @Test func decorativeLayerDoesNotInterceptControls() throws {
        let panel = PanelSurface(radius: 24, liquid: false, highContrast: false,
                                 opaque: false, transparency: 0.55)
        #expect(try !panel.body.inspect().allowsHitTesting())
    }
}
