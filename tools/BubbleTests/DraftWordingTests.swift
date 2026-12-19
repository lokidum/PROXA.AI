import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct DraftWordingTests {
    @Test(arguments:[1,2,3])
    func review(_ count:Int) throws {
        var actions = [Int]()
        let choices = Array(["Meet at the gate.", "Open Chrome", "Meet at the park."].prefix(count))
        let content = DraftWordingContent(original:"Meet at the lake.",choices:choices,
            select:{ actions.append($0) },keep:{ actions.append(-1) },close:{ actions.append(-2) })
        let buttons = try content.body.inspect().findAll(ViewType.Button.self)
        try #require(buttons.count == count + 2)
        #expect(try buttons[0].accessibilityLabel().string() == "Close and stop")
        for index in choices.indices {
            let button = buttons[index+1]
            #expect(try button.labelView().find(ViewType.Text.self).string() == choices[index])
            #expect(try button.accessibilityHint().string() == "Replace the last draft phrase")
            try button.tap()
        }
        try buttons[count+1].tap()
        try buttons[0].tap()
        #expect(actions == Array(choices.indices) + [-1,-2])
    }
}
