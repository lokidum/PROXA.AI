import Foundation

@main struct TutorCheck {
    @MainActor static func main() async {
        await TutorRequest.check()
        let history = (0..<20).map { TutorContext.Turn(role:$0 % 2 == 0 ? .teacher : .learner,text:String($0)) }
        let bounded = TutorContext(goal:"Music",question:"Draw a diagram",history:history,app:"Practice",controls:Array(repeating:"Play",count:40))
        precondition(bounded.history.count == 6 && bounded.history.first?.text == "14" && bounded.controls.count == 20 && bounded.asksForDiagram)
        guard case .lesson(_,[]) = LocalTutor.validated("Example",stages:["A","A","B"]) else { fatalError() }
        guard case .unavailable = LocalTutor.validated(" ",stages:[]) else { fatalError() }
        let longReply = String(repeating:"Listen for the beat. ", count:40) + "Try it now."
        guard case .lesson(let full,[]) = LocalTutor.validated(longReply,stages:[]), full == longReply,
              case .unavailable = LocalTutor.validated(String(repeating:"A",count:2401),stages:[]) else { fatalError() }
        for question in ["What does map do in Swift?", "How do I draw a portrait?"] {
            precondition(!TutorContext(goal:"",question:question,history:[],app:"",controls:[]).asksForDiagram)
        }
        print("Role history, label limits and diagram validation passed")
        guard CommandLine.arguments.contains("--local") else { return }
        let cases = [
            ("Spreadsheet","How can I find the average of A2 to A8?","average"),
            ("Bicycle gears","Draw a diagram of how pedals drive a bike wheel.","wheel"),
            ("Fractions","Why is a quarter smaller than a half? Use the previous example.","pizza")
        ]
        for (topic,question,expected) in cases {
            let context = TutorContext(goal:topic,question:question,history:topic == "Fractions" ? [.init(role:.learner,text:"Let's use pizza slices.")] : [],app:"",controls:[])
            let start = ContinuousClock.now
            let result = await LocalTutor.answer(context)
            guard case .lesson(let reply,let stages) = result else { print("Local model unavailable or failed"); exit(2) }
            let content = (reply + " " + stages.joined(separator:" ")).lowercased()
            let passed = content.contains(expected) && (!context.asksForDiagram || stages.count == 3)
            print(topic,passed ? "matched" : "check answer",start.duration(to:.now),"diagram nodes",stages.count)
            if !passed { exit(1) }
        }
    }
}
