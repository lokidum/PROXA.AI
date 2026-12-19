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
    let openControl = LessonReference(pages:["Type a question mark inside the Command Palette to see commands.\nWhen the Command Palette is open, select a command.\nChoose Open Command Palette from the View menu."],pdf:false)!
    check(openControl.supportingPassages("How do I open the Command Palette?").map(\.location) == ["Line 3"],"require the opening action, not later use")
    let macro = LessonReference(pages:["Press kb(workbench.action.showCommands) to open the Command Palette."],pdf:false)!
    check(macro.supportingPassages("How do I open the Command Palette?").isEmpty,"unresolved keyboard macros are not shortcuts")
    let effect = LessonReference(publisherText:"The Compressor effect reduces the dynamic range of audio.\nThe compressor graph shows the current level.",names:["audacity"])!
    check(effect.supportingPassages("What is the Compressor in Audacity?").first?.location == "Line 1","prefer introductory function over a later UI description")
    let frames = LessonReference(publisherText:"A keyframe is a point in time.\nKeyframes have a position on a timeline.",names:["blender"])!
    check(frames.supportingPassages("What are keyframes in Blender?").first?.location == "Line 1","match singular and plural subject")
    check(frames.supportingPassages("What are purple keyframes in Blender?").isEmpty,"preserve additional constraints")
    let rare = LessonReference(pages:["Drum kit\nDrum pedal\nKick pattern"],pdf:false)!
    check(rare.matches("drum kick").first?.location == "Line 3","rare terms break ties")
    let articles = LessonReference(pages:["Magnetic timeline", "Drag the audio clip into an empty lane."], pdf:false)!
    check(articles.supportingPassages("How do I use the magnetic timeline?").isEmpty, "never join separate topics")
    let unrelated = LessonReference(pages:["The magnetic field is strong. The timeline displays an image."], pdf:false)!
    check(unrelated.supportingPassages("What is a magnetic timeline?").isEmpty, "shared words must occur in one sentence")
    let navigation = (1...9).map { "Command Palette links and shortcuts \($0)" }.joined(separator:"\n")
    let answer = "The Command Palette provides access to editor commands."
    let guide = LessonReference(pages:[navigation+"\n"+answer+" Choose a different font."],pdf:false)!
    let evidence = guide.supportingPassages("What is the command palette?")
    check(evidence.first == .init(location:"Line 10",text:answer),"rank a complete definition above earlier navigation")
    check(guide.supportingPassages("Why is the command palette broken?").isEmpty, "do not discard unmatched detail")
    let complete = LessonReference(pages:["Select the recording input before you start.\nThe recording input is a source of audio."],pdf:false)!
    check(complete.supportingPassages("How do I select the recording input?").first?.location == "Line 1","prefer actionable steps")
    check(complete.supportingPassages("What is a recording input?").first?.location == "Line 2","prefer definitions")
    let longText = String(repeating:"Navigation for other sections.\n",count:4096) + answer
    let bounded = LessonReference(publisherText:longText,names:["vs code"])!
    check(bounded.truncated && bounded.passages.count == 4096 && bounded.matches("palette").isEmpty,"bounded publisher index")
    check(LessonReference(publisherText:String(repeating:"b",count:1_048_577),names:["vs code"]) == nil,"publisher byte budget")
    let page = LessonReference(pages:["A page without a match.","",answer],pdf:true)!
    check(page.supportingPassages("What is a command palette?").first?.location == "Page 3","retain original PDF page")
    let calc = LessonReference(publisherText:"SUM\nAdds a set of numbers.\n=SUM(B2:B4) calculates the sum of three cells.",names:["libreoffice calc"])!
    check(calc.supportingPassages("What is the SUM function in LibreOffice Calc?").first?.location == "Line 3","prefer exact cited formula over disconnected heading")
    check(calc.supportingPassages("What is the SUM function limit in LibreOffice Calc?").isEmpty,"formula cannot prove a limit")
}
