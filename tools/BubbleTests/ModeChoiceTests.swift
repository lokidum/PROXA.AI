import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor
struct ModeChoiceTests {
    @Test(arguments: ["Self-drive", "Assisted drive", "Guide mode", "Learning mode"])
    func activationAndReselection(_ title: String) throws {
        var count = 0
        for selected in [false, true] {
            let choice = ModeChoice(title: title, detail: "Choose a goal", icon: "book",
                                    selected: selected, compact: selected) { count += 1 }
            let button = try choice.body.inspect().button()
            #expect(try button.accessibilityLabel().string() == title)
            #expect(try button.accessibilityHint().string() == "Choose a goal")
            #expect(try button.accessibilityTraits().contains(.isSelected) == selected)
            try button.tap()
        }
        #expect(count == 2)
    }

    @Test func disabledChoiceCannotRun() throws {
        var activated = false
        let choice = ModeChoice(title: "Guide mode", detail: "Follow along", icon: "book",
                                selected: false, compact: false) { activated = true }
        let button = try choice.disabled(true).inspect().find(ViewType.Button.self)
        #expect(button.isDisabled())
        #expect(throws: (any Error).self) { try button.tap() }
        #expect(!activated)
    }

    @Test(arguments: [false, true])
    func keepsTargetAtPanelWidth(_ compact: Bool) throws {
        for size in [DynamicTypeSize.large, .accessibility5] {
            let choice = ModeChoice(title: "Learning mode", detail: "Tell me what you want to learn.",
                                    icon: "book", selected: true, compact: compact) {}
                .frame(width: 202).dynamicTypeSize(size)
            if !compact {
                let detail = try choice.inspect().find(text: "Tell me what you want to learn.")
                #expect(try detail.string() == "Tell me what you want to learn.")
            }
            let image = try #require(ImageRenderer(content: choice).cgImage)
            #expect(image.width == 202)
            #expect(image.height >= 44)
            #expect(image.height <= (compact ? 84 : 116))
        }
    }
}
