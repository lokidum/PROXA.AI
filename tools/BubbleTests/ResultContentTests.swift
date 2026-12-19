import SwiftUI
import Testing
import ViewInspector
@testable import ProxaPresentation

@MainActor struct ResultContentTests {
    private let rows: [ResultContent.Row] = [
        .init(title:"Proxa, open result two",host:"first.example"),
        .init(title:"**Coastal walks** [more](link)",host:"second.example"),
        .init(title:String(repeating:"Long title ",count:20),host:String(repeating:"region.",count:12)+"example")
    ]

    @Test(arguments:[true,false])
    func choices(_ recording:Bool) throws {
        var picks = [Int]()
        let content = ResultContent(rows:rows,recording:recording,requiresWake:true,hint:nil) { picks.append($0) }
        let buttons = try content.body.inspect().findAll(ViewType.Button.self)
        try #require(buttons.count == rows.count)
        for (index,button) in buttons.enumerated() {
            let row = rows[index]
            let text = try button.labelView().findAll(ViewType.Text.self).map { try $0.string() }
            #expect(text == [String(index+1),row.title,row.host])
            #expect(try button.accessibilityLabel().string() == "Result \(index+1), \(row.host)")
            #expect(button.isDisabled() == !recording)
            if recording { try button.tap() }
            else { #expect(throws:(any Error).self) { try button.tap() } }
        }
        #expect(picks == (recording ? [0,1,2] : []))
    }

    @Test(arguments:[true,false])
    func instructions(_ wake:Bool) throws {
        let numbered = wake ? "Proxa, open result one" : "Open result one"
        for hint in [nil,"Choose a listed number","Say “Proxa, open result one”"] as [String?] {
            let view = ResultContent(rows:rows,recording:true,requiresWake:wake,hint:hint,choose:{ _ in })
            let expected = hint ?? "Say “Proxa, open result about” plus two to eight consecutive title words, or “\(numbered)”."
            let footer = try view.body.inspect().find(text:expected)
            let spoken = try footer.accessibilityLabel().string()
            #expect(!spoken.lowercased().contains("open result"))
            if hint == "Choose a listed number" { #expect(spoken == hint) }
        }
    }

    @Test(arguments:[true,false])
    func templateInstructions(_ wake:Bool) throws {
        let numbered = wake ? "Proxa, open template one" : "Open template one"
        let instruction = "Say “Proxa, open template about” plus two to eight consecutive title words, or “\(numbered)”."
        for hint in [nil,"Say “Proxa, open template two”"] as [String?] {
            var picks = [Int]()
            let view = ResultContent(rows:rows,recording:true,requiresWake:wake,hint:hint,templates:true) { picks.append($0) }
            let body = try view.body.inspect()
            _ = try body.find(text:"Canva templates")
            let footer = try body.find(text:hint ?? instruction)
            let spoken = try footer.accessibilityLabel().string()
            #expect(spoken.contains("a template"))
            #expect(!spoken.lowercased().contains("open template"))
            let buttons = body.findAll(ViewType.Button.self)
            try #require(buttons.count == rows.count)
            for (index,button) in buttons.enumerated() {
                #expect(try button.accessibilityLabel().string() == "Template \(index+1), \(rows[index].host)")
                try button.tap()
            }
            #expect(picks == [0,1,2])
        }
    }

    @Test(arguments:[DynamicTypeSize.large,.accessibility5])
    func panel(_ size:DynamicTypeSize) throws {
        let view = ResultContent(rows:rows,recording:true,requiresWake:true,hint:nil,choose:{ _ in })
            .frame(width:410,height:366).dynamicTypeSize(size)
        let image = try #require(ImageRenderer(content:view).cgImage)
        #expect(image.width == 410 && image.height == 366)
    }
}
