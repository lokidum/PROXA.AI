func checkLessonContinuity() {
    var thread = LessonContinuity()
    thread.begin(.finalCut)
    check(thread.lesson("How do I extend a clip?",front:"iMovie")?.guide == .finalCut,"prior editor wins for related question")
    check(thread.lesson("How do I trim a clip in iMovie?",front:"Finder")?.guide == .iMovie,"explicit editor wins")
    check(thread.lesson("How do I trim a clip in Premiere?",front:"iMovie") == nil,"foreign app must not inherit")
    check(thread.lesson("How do I split a strip in Blender 4.1?",front:"Blender") == nil,"no version substitution")
    for text in ["Simpler","Explain that","Why do I do that?","How does that work?","Draw a diagram","Where was I?"] {
        check(LessonContinuity.turn(text) != nil,"recognise step question")
    }
    for text in ["Open Mail","Stop","New topic","Explain that in Premiere","Draft why?","Next"] {
        check(LessonContinuity.turn(text) == nil,"keep other commands out of clarification")
    }
    check(!LessonContinuity.aboutCurrentStep("How do I group clips?",step:"1. Select the clips."),"new task shares the object")
    check(LessonContinuity.aboutCurrentStep("Why select the clips?",step:"1. Select the clips."),"retain explanation context")
    check(LessonContinuity.aboutCurrentStep("What is a playhead?",step:"Move the playhead to the cut."),"local term follow-up")
    check(!LessonContinuity.aboutCurrentStep("What is a rainbow?",step:"Move the playhead to the cut."),"new concept")
    thread.cite(.init(title:"Guide",source:"Fixture",passage:.init(location:"Line 44",text:"A test passage."),quote:"A test passage.",publisher:false))
    thread.begin(.calc)
    check(thread.citation == nil && thread.product == .calc,"another product drops previous quote")
    thread.begin(nil)
    check(thread.lesson("How do I extend a clip?",front:"iMovie")?.guide == .iMovie,"reset clears old editor")
}
