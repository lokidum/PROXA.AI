import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct ApprovalActionsTests {
    @Test(arguments: ["Cancel", "Cancel remaining", "Keep draft", "Use original"])
    func choicesStayDistinct(_ alternate: String) throws {
        var events: [String] = []
        let pair = ApprovalActions(alternate: alternate, confirm: "Switch", isCancellation: alternate != "Use original",
                                   onAlternate: { events.append("alternate") }, onConfirm: { events.append("confirm") })
        let buttons = try pair.body.inspect().findAll(ViewType.Button.self)
        #expect(buttons.count == 2)
        #expect(try buttons[0].labelView().text().string() == alternate)
        #expect(try buttons[1].labelView().text().string() == "Switch")
        try buttons[0].tap()
        #expect(events == ["alternate"])
        try buttons[1].tap()
        #expect(events == ["alternate", "confirm"])
        let disabled = try pair.disabled(true).inspect().findAll(ViewType.Button.self)
        #expect(disabled.count == 2)
        for button in disabled {
            #expect(throws: (any Error).self) { try button.tap() }
        }
        #expect(events == ["alternate", "confirm"])
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func fitsCompactPanels(_ scheme: ColorScheme) throws {
        for size in [DynamicTypeSize.large, .accessibility5] {
            for width in [320, 348, 368, 378] {
                let view = ApprovalActions(alternate: "Cancel remaining", confirm: "Add to draft", isCancellation: true,
                                           highContrast: true, still: true, onAlternate: {}, onConfirm: {})
                    .frame(width: CGFloat(width)).dynamicTypeSize(size).environment(\.colorScheme, scheme)
                let image = try #require(ImageRenderer(content: view).cgImage)
                #expect(image.width == width)
                #expect(image.height >= 44)
                #expect(image.height <= 100)
            }
        }
    }
}
