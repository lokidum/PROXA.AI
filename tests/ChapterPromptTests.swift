import Foundation

func checkChapterPrompts() {
    let revision = UUID()
    let now = ContinuousClock.now
    let tracks = PublisherChapter(.ableton,path:"tracks/")!
    check(tracks.matchesHeading("12 Tracks") && !tracks.matchesHeading("12 Mixing Tracks"),"exact generic heading")

    for topic in ["bevel","shrinkwrap","subdivide","mask"] {
        let original = "How do I use " + topic + " in Blender?"
        guard let prompt = ChapterPrompt(original,revision:revision,now:now) else {
            check(false,"missing clarification for " + topic)
            continue
        }
        check(prompt.question == original && prompt.choices.count == 2,"hold exact question and choices")
        for (index,choice) in prompt.choices.enumerated() {
            for answer in ["option " + String(index+1),"number " + String(index+1),choice.choiceLabel.replacingOccurrences(of:" · ",with:", "),String(index+1),index == 0 ? "first" : "two",choice.choiceLabel,choice.choiceLabel.components(separatedBy:" · ").last!] {
                check(prompt.resolve(answer,revision:revision,now:now) == choice,"exact named or numbered chapter " + answer)
            }
        }
        for answer in ["0","3","second and open Mail","two offline","second please stop","Stop",topic,"","one or two",prompt.spoken(wake:true),prompt.spoken(wake:false)] {
            check(prompt.resolve(answer,revision:revision,now:now) == nil,"reject ambiguous selection " + answer)
        }
        check(prompt.resolve("first",revision:UUID(),now:now) == nil,"stale revision")
        check(prompt.resolve("first",revision:revision,now:now.advanced(by:.seconds(90))) == nil,"choice expiry")
    }
    for question in ["How do I use bevel?", "How do I use bevel in Blender offline?", "How do I use bevel in Blender 4.1?",
                     "How do I use bevel in Blender and Audacity?", "Open Blender", "What is stem separation in Ableton Live 12?"] {
        check(ChapterPrompt(question,revision:revision) == nil,"no clarification for " + question)
    }
}
