import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct AppearanceSliderTests {
    @Test(arguments: [65, 100])
    func trackSnapsAndClamps(_ maximum: Int) {
        let scale = AppearanceScale(maximum: maximum)
        for n in stride(from: 0, through: maximum, by: 5) {
            let x = 10 + 180 * Double(n) / Double(maximum)
            let expected = Double(n) / 100
            #expect(scale.value(at: x, width: 200, reversed: false) == expected)
            #expect(scale.value(at: 200 - x, width: 200, reversed: true) == expected)
        }
        #expect(scale.value(at: -50, width: 200, reversed: false) == 0)
        #expect(scale.value(at: 900, width: 200, reversed: false) == scale.limit)
        #expect(scale.snapped(.nan) == 0)
        #expect(scale.snapped(0.274) == 0.25)
        #expect(scale.snapped(0.276) == 0.30)
    }

    @Test(arguments: [65, 100])
    func keyboardAndPercentage(_ maximum: Int) throws {
        var value = 0.55
        let binding = Binding(get: { value }, set: { value = $0 })
        func control() -> AppearanceSlider {
            AppearanceSlider(title: "Transparency", value: binding, scale: .init(maximum: maximum))
        }
        let row = try control().body.inspect().hStack()
        #expect(try row.text(0).string() == "Transparency")
        #expect(try row.text(2).string().contains("55"))
        try row.geometryReader(1).callOnMoveCommand(.right)
        #expect(value == 0.60)
        try control().body.inspect().hStack().geometryReader(1).callOnMoveCommand(.down)
        #expect(value == 0.55)
        value = Double(maximum) / 100
        try control().body.inspect().hStack().geometryReader(1).callOnMoveCommand(.up)
        #expect(value == Double(maximum) / 100)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func sliderFitsSettings(_ scheme: ColorScheme) throws {
        for size in [DynamicTypeSize.large, .accessibility5] {
            let view = AppearanceSlider(title: "Transparency", value: .constant(0.55), scale: .init(maximum: 100))
                .frame(width: 324).environment(\.colorScheme, scheme).dynamicTypeSize(size)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(image.width == 324)
            #expect(image.height >= 44)
        }
    }
}

extension AppearanceSliderTests {
    @Test func assistiveControlUsesTheSameBoundsAndSteps() throws {
        var stored = 0.15
        let binding = Binding(get: { stored }, set: { stored = $0 })
        let row = AppearanceSlider(title: "Idle fade", value: binding, scale: .init(maximum: 65))
        let control = try row.accessibleSlider.inspect().slider()
        #expect(try control.accessibilityValue().string() == 0.15.formatted(.percent.precision(.fractionLength(0))))
        // ViewInspector exposes SwiftUI's normalised position, even for 0...0.65.
        #expect(abs(try control.value() - 3.0 / 13.0) < 0.00001)
        for step in 0...13 {
            try control.setValue(Double(step) / 13)
            #expect(stored == Double(step) / 20)
        }
        let disabled = try row.accessibleSlider.disabled(true).inspect().slider()
        #expect(throws: (any Error).self) { try disabled.setValue(0.10) }
        #expect(stored == 0.65)
    }

    @Test func focusRingChangesRenderingWithoutMovingTheControl() throws {
        func render(_ focused: Bool) throws -> CGImage {
            let view = AppearanceSlider(title: "Idle fade", value: .constant(0.15),
                                        scale: .init(maximum: 65), previewFocus: focused).frame(width: 324)
            return try #require(ImageRenderer(content: view).cgImage)
        }
        let focused = try render(true), idle = try render(false)
        #expect(focused.height == idle.height)
        #expect(focused.width == idle.width)
        #expect(focused.dataProvider?.data != idle.dataProvider?.data)
    }
}
