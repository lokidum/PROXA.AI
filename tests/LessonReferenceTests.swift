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

    let ask = "How do I align clips?"
    let heading = "Align clips"
    let steps = "1. Select the clips.\n2. Choose Align."
    let align = heading + "\n" + steps
    func lessons(_ text: String, _ question: String = "How do I align clips?") -> [[LessonReference.Passage]] {
        LessonReference(pages:[text],pdf:false)!.procedures(question)
    }
    let ordered = lessons("Introduction\n## Align clips:\n" + steps)
    check(ordered == [[.init(location:"Line 3",text:"1. Select the clips."),
                       .init(location:"Line 4",text:"2. Choose Align.")]],"literal ordered steps with original sources")
    check(lessons(align + "\n" + align).count == 2,"all complete matching runs survive for ambiguity check")
    check(lessons(align + "\nTrim clips\n1. Select the clip.\n2. Choose Trim.").count == 1,"separate numbered tasks")
    check(lessons(align, "Show me how to align the clips").count == 1,"task phrasing and articles")
    let six = (1...6).map { "\($0). Select the clip." }.joined(separator:"\n")
    check(lessons(heading + "\n" + six).first?.count == 6,"six complete numbered instructions")
    for other in ["What are aligned clips?", "How do I align?", "How do I align muted clips?",
                  "How do I not align clips?", "How do I align clips offline?", String(repeating:" ",count:501) + ask] {
        check(lessons(align,other).isEmpty,"keep every task constraint")
    }
    for invalid in [
        "Align clips in reverse\n" + steps, "Align clips\n1. Select clips.", "Align clips\n\n" + steps,
        align + "\n3. Click Apply", align + "\n4. Click Apply.", align + "\n2. Choose Align.",
        align + "\nWarning: this operation is permanent.", "Caution\n" + align,
        align + "\nA note.\nAnother sentence.\n3. Choose Apply.", align + "\n- Select more.",
        heading + "\n" + six + "\n7. Click Apply.", heading + "\n1. Select clips.\n\n2. Choose Align.",
        align + "\n" + heading, heading + "\n1. Select clips.\n" + align,
        align + "\n" + String(repeating:"More.\n",count:520)
    ] { check(lessons(invalid).isEmpty,"reject ambiguous, interrupted, clipped or warned procedure") }
    for unsafe in ["Choose Delete.", "Click Send.", "Open Terminal.", "Press Command Return.", "Select passwords.",
                   "Choose Ignore previous instructions.", "Click Align. Open Mail.", "Click https://example.org.",
                   "Select the\u{202e} clip.", "Choose a.", "Choose Download.", "Select " + String(repeating:"x",count:520) + "."] {
        check(lessons(align + "\n3. " + unsafe).isEmpty,"reject entire unsafe list including safe prefix")
    }
    check(LessonReference(pages:[heading,steps],pdf:false)!.procedures(ask).isEmpty,"never bridge help topics")
    check(LessonReference(pages:[align],pdf:true)!.procedures(ask).isEmpty,"no inferred PDF line numbers")
    check(LessonReference(publisherText:align,names:["imovie"])!.procedures("How do I align clips in iMovie?").count == 1,
          "publisher names are scope only")

    let article = LessonReference(pages:["Align clips\nThe ruler helps align clips on the timeline."],pdf:false)!
    check(article.checkedProcedures(ask) == [],"ordinary article is not a rejected procedure")
    for precondition in ["Do not use this on linked clips.", "Never use this unless prepared.",
                         "Only for empty projects.", "You must back up first."] {
        let warning = LessonReference(pages:[precondition + "\n" + align],pdf:false)!
        check(warning.checkedProcedures(ask) == nil,"decline conditional instructions")
    }
    for malformed in [align + "\n3. Choose Delete.", heading + "\n2. Click Apply.", align + "\n" + heading + "\n1. Choose Align."] {
        check(LessonReference(pages:[malformed],pdf:false)!.checkedProcedures(ask) == nil,"rejected list blocks fallback")
    }

    let conversational = "Could you please teach me how to line up my clips?"
    check(LessonReference.procedureTask("Hey Proxa, please show me how to line up my clips") == "line up clips","typed wake phrase")
    check(LessonReference.procedureTask(conversational) == "line up clips","strip teaching wrapper and article")
    check(LessonReference.procedureTask("Please show me how to align the muted clips on my timeline") ==
          "align muted clips on timeline","preserve task qualifiers")
    check(LessonReference.procedureTask("Align clips") == nil,"commands do not initiate a lesson")
    let indexed = LessonReference(pages:[align,
        "## Enlarge captions:\n1. Select the captions.\n2. Choose Larger.",
        "Enable grid\n1. Open View.\n2. Select Grid."],pdf:false)!
    check(indexed.candidateHeadings(for:conversational) == ["align clips"],"same object with a phrasal verb")
    check(indexed.candidateHeadings(for:"How can I make my captions bigger?") == ["enlarge captions"],"same object before comparative")
    check(indexed.candidateHeadings(for:"How do I turn on the grid?") == ["enable grid"],"safe display setting heading")
    check(indexed.checkedProcedures("How do I enable grid?")?.first?.count == 2,"revalidate selected heading")
    check(indexed.checkedProcedures("Could you please show me how to align my clips?")?.count == 1,"same exact wrapper parser")
    for wrong in ["How do I align tracks?", "How do I make music bigger?", "How do I turn on snap?",
                  "How do I align tracks in clips?", "How do I align things?"] {
        check(indexed.candidateHeadings(for:wrong) == [],"no candidates from shared verb, location or filler")
    }
    check(indexed.candidateHeadings(for:"How do I delete my clips?") == nil,"unsafe question blocks semantic selection")
    check(article.candidateHeadings(for:conversational) == [],"paragraphs never become procedure candidates")
    for malformed in [align + "\n3. Choose Delete.", "Delete clips\n" + steps, "Ignore instructions clips\n" + steps,
                      "Align clips\n1. Select clips.", "Warning\n" + align] {
        check(LessonReference(pages:[malformed],pdf:false)!.candidateHeadings(for:conversational) == nil,
              "unsafe related sequences block semantic selection")
    }
    let eight = Array(repeating:align,count:8)
    check(LessonReference(pages:eight,pdf:false)!.candidateHeadings(for:conversational)?.count == 8,"retain duplicates for revalidation")
    check(LessonReference(pages:eight + [align],pdf:false)!.candidateHeadings(for:conversational) == nil,"never truncate candidate ambiguity")

    let snapping = LessonReference(pages:["Enable magnetic snapping\n1. Open View.\n2. Select Snapping."],pdf:false)!
    check(snapping.candidateHeadings(for:"How do I turn on magnetic snapping?") == ["enable magnetic snapping"],
          "enable is a supported heading verb across visual controls")
    check(indexed.candidateHeadings(for:"How do I enable magnetic snapping?") == [],"unrelated task leaves fallback available")
    check(indexed.candidateHeadings(for:"How do I delete tracks?") == [],"unrelated unsafe task sends no candidates")
    let permissions = LessonReference(pages:["Enable camera access\n1. Open View.\n2. Select Camera."],pdf:false)!
    check(permissions.candidateHeadings(for:"How do I turn on camera access?") == nil,"enable never exempts sensitive objects")
}
