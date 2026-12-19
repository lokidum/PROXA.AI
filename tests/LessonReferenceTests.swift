import Foundation

func checkLessonReference() {
    check(LessonReference(pages:[],pdf:true) == nil,"empty reference")
    check(LessonReference(pages:["   \n\t ",""],pdf:false) == nil,"blank reference")
    let pdf = LessonReference(pages:["A drum kit.","","A drum pattern.\nAdd the kick on the first beat.","A single kick."],pdf:true)!
    let found = pdf.matches("How do I add a KICK to the drum pattern?")
    check(found.first == .init(location:"Page 3",text:"A drum pattern.\nAdd the kick on the first beat."),"rank, page number and verbatim layout")
    check(!pdf.truncated && pdf.passages.count == 3,"ignore empty pages without renumbering")
    check(pdf.matches("Where is the moon?").isEmpty,"unrelated question")
    check(pdf.matches("kitten").isEmpty,"no substring match")
    let lines = LessonReference(pages:["One line.\r\n\r\nCafé   pitches!\r\nOne line."],pdf:false)!
    check(lines.matches("Cafe").first == .init(location:"Line 3",text:"Café   pitches!"),"accents, spacing and blank lines")
    check(lines.matches("one line").count == 1,"suppress duplicate excerpts")
    for question in ["","!","What is it?","Please tell me about this document","How do I learn from the notes?"] {
        check(lines.matches(question).isEmpty,"no stopword-only results")
    }
    let many = LessonReference(pages:[(1...600).map { "Melody number \($0)" }.joined(separator:"\n")],pdf:false)!
    check(many.truncated && many.passages.count == 512,"passage cap")
    check(many.matches("melody").map(\.location) == ["Line 1","Line 2","Line 3","Line 4"],"bounded stable ranking")
    let huge = LessonReference(pages:[String(repeating:"a",count:120_050)+" hidden"],pdf:true)!
    check(huge.truncated && huge.passages.allSatisfy { $0.text.count <= 450 },"split long unbroken text")
    check(huge.passages.reduce(0) { $0+$1.text.count } == 120_000 && huge.matches("hidden").isEmpty,"total source limit")
    let split = LessonReference(pages:[String(repeating:"phrase ",count:70)+"unbroken\nnext topic"],pdf:false)!
    check(split.matches("unbroken").first?.location == "Line 1" && split.matches("topic").first?.location == "Line 2","split at word without losing citation")
    check(!split.truncated && split.passages.count == 3,"ordinary splitting preserves text")
    let rare = LessonReference(pages:["Drum kit\nDrum pedal\nKick pattern"],pdf:false)!
    check(rare.matches("drum kick").first?.location == "Line 3","rare terms break ties")
}
