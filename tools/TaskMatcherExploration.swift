import Foundation
@main struct Holdout {
    static func main() async {
        let examples = [
            ("Centre shapes","place shapes in the middle","distribute shapes"),
            ("Magnify waveform","enlarge waveform","invert waveform"),
            ("Conceal annotations","hide annotations","highlight annotations"),
            ("Reverse playback","playback in reverse","pause playback"),
            ("Sort rows","arrange rows","filter rows"),
            ("Restore panel","recover panel","move panel"),
            ("Freeze columns","pin columns","resize columns"),
            ("Recolour shapes","repaint shapes","resize shapes"),
            ("Expand folder","unfold folder","rename folder"),
            ("Combine layers","merge layers","isolate layers")
        ]
        var hits = 0, wrong = 0
        for (heading,positive,negative) in examples {
            let doc = LessonReference(pages:[heading + "\n1. Select the item.\n2. Choose the tool."],pdf:false)!
            for text in [positive,negative] {
                let question = "How do I " + text + "?"
                let task = LessonReference.procedureTask(question)!
                let choices = doc.candidateHeadings(for:question) ?? []
                let id = await TaskMatcher.choose(task,choices)
                if id > 0 && TaskMatcher.compatible(task,with:choices[id-1]) {
                    if text == positive { hits += 1 } else { wrong += 1; print("Wrong:",text) }
                } else if text == positive { print("Declined:",text) }
            }
        }
        print("Exploratory matches",hits,"of 10. Incorrect selections",wrong,"of 10.")
    }
}
