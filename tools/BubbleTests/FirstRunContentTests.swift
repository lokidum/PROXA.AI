import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct FirstRunContentTests {
    private func action(_ id: String, _ title: String, key: String = "Command ]", primary: Bool = false) -> FirstRunActionData {
        FirstRunActionData(id: id, title: title, hint: "Does " + title + ".", key: key, primary: primary)
    }

    private func name(_ slots: [FirstRunPracticeData.Slot], tips: [String] = []) -> FirstRunPageData {
        FirstRunPageData(
            progress: "Step 5 of 8", title: "Say the name", lines: ["Say Proxa."], status: "Heard 1 of 3",
            message: "Not heard.", actions: [action("startPractice", "Try again", key: "Return", primary: true), action("skip", "Skip practice")],
            practice: FirstRunPracticeData(kind: .name, slots: slots, feedback: "Not heard.", tips: tips))
    }

    private func stop(running: Bool) -> FirstRunPageData {
        FirstRunPageData(
            progress: "Step 6 of 8", title: "Practise Stop", lines: ["Stop always works."], status: "Stop worked 0 of 2", message: "",
            actions: [action("stop", "Stop", key: "Option Escape", primary: true)],
            practice: FirstRunPracticeData(kind: .stop, slots: [.waiting, .waiting], running: running, count: 3, feedback: "Counting.", timing: "75 milliseconds"))
    }

    @Test func progressIsText() throws {
        let view = try FirstRunContent(page: name([.waiting, .waiting, .waiting]), press: { _ in }).body.inspect()
        _ = try view.find(text: "Step 5 of 8")
        _ = try view.find(text: "Say the name")
    }

    @Test func nameSlotsUseWordsAndLabels() throws {
        let data = name([.heard, .missed, .waiting]).practice!
        let view = try FirstRunPracticeView(data: data).body.inspect()
        for word in ["Heard", "Not heard", "Waiting"] { _ = try view.find(text: word) }
        let labels = try view.findAll(ViewType.VStack.self).compactMap { try? $0.accessibilityLabel().string() }
        #expect(labels.contains("Try 1 of 3: Heard"))
        #expect(labels.contains("Try 2 of 3: Not heard"))
        #expect(labels.contains("Try 3 of 3: Waiting"))
        #expect(Set([FirstRunPracticeData.Slot.waiting, .heard, .missed].map(FirstRunPracticeView.symbol)).count == 3)
    }

    @Test func tipsOnlyWhenGiven() throws {
        let none = try FirstRunPracticeView(data: name([.missed, .missed, .waiting]).practice!).body.inspect()
        #expect((try? none.find(text: "Tips")) == nil)
        let tips = ["Try a quieter room.", "Move a little closer to the microphone.", "Say it a little slower."]
        let some = try FirstRunPracticeView(data: name([.missed, .missed, .waiting], tips: tips).practice!).body.inspect()
        _ = try some.find(text: "Tips")
        for tip in tips { _ = try some.find(text: "• " + tip) }
    }

    @Test func stopStatesAreWords() throws {
        let running = try FirstRunPracticeView(data: stop(running: true).practice!).body.inspect()
        _ = try running.find(text: "Demo running. Count 3")
        let halted = try FirstRunPracticeView(data: stop(running: false).practice!).body.inspect()
        _ = try halted.find(text: "Demo stopped. Count 3")
        _ = try halted.find(text: "75 milliseconds")
        #expect(FirstRunPracticeView.word(.heard, kind: .stop) == "Stopped")
        #expect(FirstRunPracticeView.word(.missed, kind: .stop) == "Did not count")
    }

    @Test(arguments: [false, true])
    func reduceMotionKeepsEveryWord(_ still: Bool) throws {
        let data = stop(running: true).practice!
        let view = try FirstRunPracticeView(data: data, still: still).body.inspect()
        _ = try view.find(text: "Demo running. Count 3")
        _ = try view.find(text: "Counting.")
        let style = FirstRunButtonStyle(primary: true, still: still)
        #expect(style.still == still)
        let page = try FirstRunContent(page: stop(running: true), press: { _ in }, still: still).body.inspect()
        _ = try page.find(text: "Demo running. Count 3")
    }

    @Test func buttonsAreLabelledAndPressable() throws {
        var pressed = [String]()
        let content = FirstRunContent(page: name([.waiting, .waiting, .waiting]), press: { pressed.append($0) })
        let buttons = try content.body.inspect().findAll(ViewType.Button.self)
        try #require(buttons.count == 2)
        #expect(try buttons[0].accessibilityLabel().string() == "Try again")
        #expect(try buttons[1].accessibilityLabel().string() == "Skip practice")
        #expect(try buttons[0].accessibilityHint().string() == "Does Try again. Keyboard: Return.")
        #expect(try buttons[1].accessibilityHint().string().hasSuffix("Keyboard: Command ].") == true)
        try buttons[0].tap()
        try buttons[1].tap()
        #expect(pressed == ["startPractice", "skip"])
        #expect(FirstRunButtonStyle.minHeight >= 44)
    }

    @Test func keysAreOnlyReturnAndCommand() {
        #expect(FirstRunKeys.shortcut("Return", primary: true) == .defaultAction)
        #expect(FirstRunKeys.shortcut("Command [", primary: false)?.key == "[")
        #expect(FirstRunKeys.shortcut("Command ]", primary: false)?.modifiers == .command)
        #expect(FirstRunKeys.shortcut("Command Return", primary: false)?.key == .return)
        #expect(FirstRunKeys.shortcut("Option Space", primary: false) == nil)
        #expect(FirstRunKeys.shortcut("Option Escape", primary: false) == nil)
        #expect(FirstRunKeys.shortcut("Option Escape", primary: true) == .defaultAction)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func textIsSevenToOne(_ scheme: ColorScheme) {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        func luminance(_ colour: Color) -> Double {
            let c = colour.resolve(in: environment)
            let red: Double = 0.2126 * Double(c.linearRed)
            let green: Double = 0.7152 * Double(c.linearGreen)
            let blue: Double = 0.0722 * Double(c.linearBlue)
            return red + green + blue
        }
        func ratio(_ a: Color, _ b: Color) -> Double {
            let x: Double = luminance(a)
            let y: Double = luminance(b)
            let top: Double = max(x, y) + 0.05
            let bottom: Double = min(x, y) + 0.05
            return top / bottom
        }
        let palette = SurfaceTokens(scheme: scheme)
        #expect(ratio(palette.textPrimary, palette.surface) >= 7)
        #expect(ratio(palette.textSecondary, palette.surface) >= 7)
        // The primary button swaps the two, so its label has the same ratio.
        #expect(ratio(palette.surface, palette.textPrimary) >= 7)
    }

    @Test func statusHasTextNotColourAlone() throws {
        let view = try FirstRunContent(page: name([.waiting, .waiting, .waiting]), press: { _ in }).body.inspect()
        _ = try view.find(text: "Heard 1 of 3")
        _ = try view.find(text: "Not heard.")
        #expect(try view.find(ViewType.Label.self).title().text().string() == "Heard 1 of 3")
    }
}
