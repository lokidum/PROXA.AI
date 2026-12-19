import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct ConsoleTabTests {
    @Test(arguments: ["Draft", "Words", "Commands", "Settings"])
    func activationAndSelection(_ name: String) throws {
        var count = 0
        for selected in [false, true] {
            let tab = ConsoleTab(title: name, icon: "command", selected: selected) { count += 1 }
            let button = try tab.body.inspect().button()
            #expect(try button.accessibilityLabel().string() == name)
            #expect(try button.accessibilityTraits().contains(.isSelected) == selected)
            try button.tap()
            let disabled = try tab.disabled(true).inspect().find(ViewType.Button.self)
            #expect(throws: (any Error).self) { try disabled.tap() }
        }
        #expect(count == 2)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func nonColourSelectionFitsThePanel(_ scheme: ColorScheme) throws {
        for size in [DynamicTypeSize.large, .accessibility5] {
            func render(selected: Bool) throws -> CGImage {
                let view = ConsoleTab(title: "Commands", icon: "command", selected: selected,
                                      highContrast: true, still: true) {}
                    .frame(width: 105).dynamicTypeSize(size).environment(\.colorScheme, scheme)
                return try #require(ImageRenderer(content: view).cgImage)
            }
            let idle = try render(selected: false)
            let selected = try render(selected: true)
            #expect(selected.width == 105)
            #expect(selected.height == 44)
            #expect(idle.height == selected.height)
            // Compare just the bottom band to exclude the title and its font weight.
            let band = CGRect(x: 40, y: 37, width: 24, height: 3)
            let activeMark = try #require(selected.cropping(to: band))
            let inactiveMark = try #require(idle.cropping(to: band))
            #expect(activeMark.dataProvider?.data != inactiveMark.dataProvider?.data)
        }
    }
}

extension ConsoleTabTests {
    @Test func captionGrowthPreservesControlSpace() {
        for size in stride(from: 20.0, through: 48, by: 2) {
            for drawer in [true, false] {
                for warning in [true, false] {
                    let height = ConsoleLayout.height(size: size, guided: false, drawer: drawer, shortcutWarning: warning)
                    let controls = height - ConsoleLayout.captionHeight(size)
                    let expected: CGFloat = 250 + (drawer ? 215 : 0) + (warning ? 30 : 0)
                    #expect(controls == expected, "Reserved \(controls) pt, expected \(expected) pt")
                }
            }
        }
        #expect(ConsoleLayout.captionHeight(48) == 220)
        #expect(ConsoleLayout.captionHeight(.nan) == 124)
        #expect(ConsoleLayout.height(size: 48, guided: true, drawer: false, shortcutWarning: true) == 404)
    }
}
