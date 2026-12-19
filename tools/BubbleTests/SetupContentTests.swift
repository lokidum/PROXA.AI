import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct SetupContentTests {
    @Test(arguments: [true, false])
    func explicitChoice(_ practice: Bool) throws {
        var choices = [Bool]()
        let content = SetupContent(practise: { choices.append(true) }, skip: { choices.append(false) })
        let view = try content.body.inspect()
        _ = try view.find(text: "Your microphone is off")
        _ = try view.find(text: "Choose the X on the toolbar or press Option Escape. You can also practise saying “Proxa stop”.")
        let buttons = view.findAll(ViewType.Button.self)
        try #require(buttons.count == 2)
        #expect(try buttons[0].labelView().text().string() == "Practise voice and Stop")
        #expect(try buttons[1].labelView().text().string() == "Skip for now")
        #expect(try buttons[0].accessibilityHint().string() == "Opens the practice steps with the microphone off.")
        #expect(try buttons[1].accessibilityHint().string() == "Opens Drive without starting the microphone.")
        #expect(choices.isEmpty)
        try buttons[practice ? 0 : 1].tap()
        #expect(choices == [practice])
    }

    @Test func canSkipDuringProbe() throws {
        var choices = [Bool]()
        let content = SetupContent(practise: { choices.append(true) }, skip: { choices.append(false) }, probing: true)
        let buttons = try content.body.inspect().findAll(ViewType.Button.self)
        try #require(buttons.count == 2)
        #expect(try buttons[0].labelView().text().string() == "Checking local speech…")
        #expect(buttons[0].isDisabled())
        #expect(!buttons[1].isDisabled())
        #expect(throws: (any Error).self) { try buttons[0].tap() }
        try buttons[1].tap()
        #expect(choices == [false])
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.large, .accessibility5])
    func narrowPanel(_ scheme: ColorScheme, _ size: DynamicTypeSize) throws {
        let content = SetupContent(practise: {}, skip: {}, strong: true, still: true)
            .frame(width: 320).dynamicTypeSize(size).environment(\.colorScheme, scheme)
        let image = try #require(ImageRenderer(content: content).cgImage)
        #expect(image.width == 320 && image.height > 88)
    }
}
