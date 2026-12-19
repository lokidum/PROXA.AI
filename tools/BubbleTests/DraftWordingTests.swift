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
        #expect(content.keepShortcut == .defaultAction)
        let buttons = try content.body.inspect().findAll(ViewType.Button.self)
        try #require(buttons.count == count + 2)
        #expect(try buttons[0].accessibilityLabel().string() == "Close and stop")
        for index in choices.indices {
            let button = buttons[index+1]
            let labels = try button.labelView().findAll(ViewType.Text.self).map { try $0.string() }
            #expect(labels == [String(index + 1),choices[index]])
            #expect(try button.accessibilityLabel().string() == "Wording \(index + 1), \(choices[index])")
            #expect(try button.accessibilityHint().string() == "Replace the last draft phrase")
            try button.tap()
        }
        try buttons[count+1].tap()
        try buttons[0].tap()
        #expect(actions == Array(choices.indices) + [-1,-2])
    }

    @Test func finishing() throws {
        let view = DraftWordingContent(original:"One",choices:["Two"],select:{ _ in },keep:{},close:{},
                                       voiceHint:"Finishing on this Mac",canChoose:false)
        let buttons = try view.body.inspect().findAll(ViewType.Button.self)
        try #require(buttons.count == 3)
        #expect(!buttons[0].isDisabled())
        #expect(buttons[1].isDisabled() && buttons[2].isDisabled())
    }

    @Test func listening() throws {
        let hint = "Listening. Say “Proxa, use wording one” or “Proxa, keep wording”."
        var actions = [Int]()
        let content = DraftWordingContent(original:"Value",choices:["**Raw** [link](example.org)"],
            select:{ actions.append($0) },keep:{ actions.append(-1) },close:{ actions.append(-2) },voiceHint:hint)
        #expect(content.keepShortcut == nil)
        let view = try content.body.inspect()
        #expect(try view.find(text:hint).string() == hint)
        let buttons = view.findAll(ViewType.Button.self)
        try #require(buttons.count == 3)
        #expect(try buttons[1].accessibilityLabel().string() == "Wording 1, **Raw** [link](example.org)")
        try buttons[1].tap()
        try buttons[2].tap()
        #expect(actions == [0,-1])
    }
}
