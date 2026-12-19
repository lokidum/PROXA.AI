import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct PanelActionTests {
    @Test(arguments: PanelActionStyle.Kind.allCases)
    func pressAndMotion(_ kind: PanelActionStyle.Kind) throws {
        let style = PanelActionStyle(kind)
        let resting = try style.inspect(isPressed: false)
        let pressed = try style.inspect(isPressed: true)
        let still = try PanelActionStyle(kind, still: true).inspect(isPressed: true)
        #expect(try resting.scaleEffect().width == 1)
        #expect(try pressed.scaleEffect().width == 0.97)
        #expect(try still.scaleEffect().width == 1)
        #expect(try still.brightness() < resting.brightness())
    }

    @Test(arguments: ["Email", "Message", "Canva", "Meeting", "Meeting notes", "Follow-up email"])
    func selectionAndActivation(_ name: String) throws {
        var taps = 0
        for selected in [false, true] {
            let choice = WritingFormatChoice(title: name, selected: selected) { taps += 1 }
            let button = try choice.body.inspect().button()
            #expect(try button.accessibilityLabel().string() == name)
            #expect(try button.accessibilityTraits().contains(.isSelected) == selected)
            #expect(try button.accessibilityHint().string().contains("original words"))
            #expect(try button.labelView().findAll(ViewType.Image.self).count == (selected ? 1 : 0))
            try button.tap()
            for scheme in [ColorScheme.light, .dark] {
                let width: CGFloat = name.count > 7 ? 206 : 99
                let view = choice.frame(width: width).environment(\.colorScheme, scheme)
                for size in [DynamicTypeSize.large, .accessibility5] {
                    let image = try #require(ImageRenderer(content: view.dynamicTypeSize(size)).cgImage)
                    #expect(image.height >= 44)
                    #expect(image.height <= 48)
                }
            }
        }
        #expect(taps == 2)
    }

    @Test func sourceChoice() throws {
        var opened = false
        let choice = WritingFormatChoice(hint:"Read only", title:"Source", selected:true) { opened = true }
        let button = try choice.body.inspect().button()
        #expect(try button.accessibilityHint().string() == "Read only")
        #expect(try button.accessibilityTraits().contains(.isSelected))
        try button.tap()
        #expect(opened)
    }

    @Test(arguments: PanelActionStyle.Kind.allCases)
    func disabledActionIsInert(_ kind: PanelActionStyle.Kind) throws {
        var fired = false
        let action = Button("Review") { fired = true }.buttonStyle(PanelActionStyle(kind)).disabled(true)
        let control = try action.inspect().button()
        #expect(control.isDisabled())
        #expect(throws: (any Error).self) { try control.tap() }
        #expect(!fired)
    }
}

extension PanelActionTests {
    @Test(arguments: [false, true])
    func meetingReadingSpace(_ compact: Bool) {
        let base: CGFloat = compact ? 340 : 530
        for size in [Int.min, 16, 18, 20, 24, 28, 30, Int.max] {
            #expect(MeetingLayout.height(compact: compact, readingSize: size, reviewing: false) == base)
            let height = MeetingLayout.height(compact: compact, readingSize: size, reviewing: true)
            #expect((base...(base + 96)).contains(height))
            if size >= 30 { #expect(height == base + 96) }
            if size <= 18 { #expect(height == base) }
        }
    }
}
