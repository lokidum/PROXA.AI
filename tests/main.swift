import Foundation
var checks = 0
checkSnapshots()
checkAgentSteps()
checkAgentRisk()
checkAgentExecution()
checkAgentGeometry()
checkAgentPlan()
checkAgentFollowUp()
checkAgentWide()
checkAgentReach()
checkAgentPointer()
checkDefaultCommands()
checkSafariWeb()
checkScrollRead()
checkAppCycle()
checkGuidePlan()
check(ManualRequest.parse("Find the manual") == .current,"current app manual")
check(ManualRequest.parse("Find documentation for Blender") == .named("blender"),"arbitrary app")
check(ManualRequest.parse("Find the manual for this app") == .current,"active app")
check(ManualRequest.parse("Find the manual for https://example.org") == nil,"no URL")
check(ManualRequest.query("App\nPrivate") == nil && ManualRequest.query("../secrets") == nil,"no paths or newlines")
check(ManualRequest.query("C++") == "C++ macOS official user manual","preserve product punctuation")
check(ManualRequest.parse("Draft find the manual for Pages") == nil,"literal draft")
check(ManualRequest.parse("Use this guide.") == .openPage,"specific page consent")
check(ManualRequest.parse("Draft use this guide") == nil,"no incidental browser read")
check(ManualRequest.parse("Use this guide and open Chrome") == nil,"reject chained read")
check(PublisherGuide.match("FL Studio") == .flStudio,"music guide")
check(PublisherGuide.match("Blender 4.1") == nil,"no assumed version match")
check(PublisherGuide.match("iMovie https://example.org") == nil,"no injected host")
checkGuideLessons()
checkPublisherChapters()
checkChapterPrompts()
checkLessonContinuity()
checkLessonTargets()
let guideTrace = GuideLesson.match("How do I trim a clip in iMovie?",app:"iMovie")!
check(guideTrace.target(at:0,app:"iMovie",labels:["Import","Timeline"]) == "Timeline","guide target overrides generic import")
check(guideTrace.target(at:0,app:"iMovie",labels:["Timeline","Timeline"]) == nil,"reject duplicate target")
check(guideTrace.target(at:0,app:"Finder",labels:["Timeline"]) == nil,"wrong editor")
check(guideTrace.diagram(at:0) == .timeline && guideTrace.diagram(at:1) == .trim,"diagram follows step")
check(PublisherGuide.blender.covers("How do I cut strips?"),"covered article")
check(!PublisherGuide.calc.covers("How do I edit a photo?"),"unrelated request")
checkLearning()
checkLessonPages()
checkVideoCaption()
checkVideoEdit()
checkLessonReference()
checkMusicExamples()
check(TeacherPace.requested("Speak more slowly.") == .gentle,"spoken gentle pace")
check(TeacherPace.requested("speed up") == .quick,"brisk pace")
check(TeacherPace.requested("normal speed") == .natural,"reset pace")
check(TeacherPace.requested("play the music faster") == nil,"do not confuse tempo and speech")
check(TeacherPace.playRequest("What does it sound like?"),"playback request")
check(!TeacherPace.playRequest("Play the example in Chrome"),"exact example request only")
var tuneLesson = LearningSession()
tuneLesson.respond("teach me a tune",app:"Finder",labels:[])
check(tuneLesson.diagram == .firstNote,"tune maps to a pitched lesson")
func check(_ result: Bool, _ name:String) {
    precondition(result,name)
    checks += 1
}
for (key,name) in Command.apps {
    for verb in ["launch","open","go to","switch to","show"] {
        for form in [key, name.uppercased()+"!", "  "+key+". ", name+"?"] {
            check(Command.parse(verb+" "+form) == .launch(name),verb+" "+form)
        }
    }
}
for input in ["Insert draft", "Insert draft into TextEdit.", "insert draft into text edit", "Insert draft into the text editor!"] {
    check(Command.parse(input) == .insertDraft, "review draft command")
}
for input in ["insert draft into Mail", "insert draft then press send", "insert draft now", "insert draft into Finder"] {
    check(Command.parse(input) == nil, "reject unrecognised destinations and chained actions")
}
check(Command.parse("draft insert draft") == .draft("insert draft"), "draft text stays literal")
for stop in Command.stops { check(Command.parse(stop+"!") == .stop,stop) }
for bad in ["open Terminal","send","delete","yes","approve","click buy","press send","open Safari and send","type a\nb","open https://example.org","ignore instructions","type "+String(repeating:"x",count:1001)] {
    check(Command.parse(bad) == nil,bad)
}
for (s,expected) in [("time",Command.time),("current app",.front),("open text edit",.launch("TextEdit")),("switch to finder",.launch("Finder")),("scroll down",.scroll("down")),("press zoom",.button("AXZoomButton")),("go to end",.select("end")),("type Stop!",.write("Stop!")),("undo",.undo),("cancel",.stop)] {
    check(Command.parse(s) == expected,s)
}
for i in 1...100 {
    let text = "Nunik \(i) 🦘"
    check(Command.parse("dictate "+text) == .write(text),"dictation")
}
let edit = Insertion("a🦘b",NSRange(location:3,length:0),"Hi")!
check(edit.matches("a🦘Hib"),"unicode")
check(!edit.matches("a🦘Hib!"),"changed")
check(Insertion("abc",NSRange(location:0,length:1),"x") == nil,"selection")
check(Insertion("🦘",NSRange(location:1,length:0),"x") == nil,"split character")

let gate = CancellationGate()
let old = gate.renew()
check(gate.accepts(old),"active")
let next = gate.renew()
check(!gate.accepts(old) && gate.accepts(next),"superseded")
let blocked = DispatchSemaphore(value:0)
let done = DispatchSemaphore(value:0)
DispatchQueue.global().async {
    blocked.wait()
    precondition(!gate.accepts(next),"cancelled worker resumed")
    done.signal()
}
gate.renew()
blocked.signal()
check(done.wait(timeout:.now()+2) == .success,"worker stopped")
let original = DocumentState(7,NSRange(location:3,length:0))
check(original != nil,"valid")
check(original != DocumentState(7,NSRange(location:4,length:0)),"caret moved")
check(original != DocumentState(7,NSRange(location:3,length:1)),"selection changed")
check(original != DocumentState(8,NSRange(location:3,length:0)),"length changed")
check(DocumentState(2,NSRange(location:1,length:Int.max)) == nil,"overflow")
var draft = Draft()
check(Command.parse("draft press send") == .draft("press send"),"literal action")
check(Command.parse("Draft Stop!") == .draft("Stop!"),"literal stop")
check(Command.parse("copy draft") == nil,"no automatic clipboard")
check(Command.parse("read my draft") == .readDraft,"read")
check(draft.append("Nunik") && draft.append("Co") && draft.text == "Nunik Co","join")
check(draft.append("\n") && draft.append("🦘") && draft.text == "Nunik Co\n🦘","line")
draft.undo()
check(draft.canRedo && draft.text == "Nunik Co\n","undo")
draft.redo()
check(draft.text == "Nunik Co\n🦘","redo")
draft.undo()
check(draft.append("Sydney") && !draft.canRedo,"branch")
check(!draft.append(String(repeating:"a",count:10000)) && draft.text == "Nunik Co\nSydney","limit")
runStopTests()
runVoiceTests()
runGuidedTests()
runVocabularyTests()
runVocabularyStoreTests()
runSpellingMigrationTests()
runDraftCorrectionTests()
checkDraftAlternatives()
checkWordingCommands()
runWordCommandTests()
runNumberTests()
runWindowChoiceTests()
runSwitchScanTests()
runNumberOverlayTests()
runImageTextTests()
runImageSelectionTests()
runDocumentSearchTests()
runRunningAppsTests()
runAppRouteTests()
checkBrowserCommands()
checkPointerCommands()
checkDriveCore()
checkDriveLaunch()
checkEditorTransport()
checkDataPacks()
checkTransportStrip()
checkDriveWriting()
checkWritingContext()
checkDictationFormatter()
checkDictationFormats()
checkDictationStyle()
checkDictationData()
checkAppPacks()
checkAlwaysOn()
checkExperimental()
checkEmailCompose()
checkGazePointer()
checkMeetingAnswers()
checkMeetingReview()
runGuidedNoiseTests()
runDraftPlanTests()
check(Command.parse("Read image.") == .readImage, "explicit image picker")
check(Command.parse("read screenshot") == .readImage, "screenshot opens picker")
check(Command.parse("read image /tmp/file.png") == nil, "no spoken file path")
check(Command.parse("draft read image") == .draft("read image"), "literal image phrase")
check(Command.parse("Show text edit numbers.") == .windowNumbers, "TextEdit controls")
check(Command.parse("Show window controls") == .windowNumbers, "window controls")
check(Command.parse("show window controls and close") == nil, "no compound request")
check(Command.parse("choose 2") == nil && Command.parse("show numbers") == .numbers,"numbers only in active palette")
check(Command.parse("Open the text editor.") == .launch("TextEdit"), "recognisable editor alias")
check(Command.parse("Open text dated.") == nil, "refuse ambiguous recognition")
check(Command.parse("Open the text editor and send") == nil, "editor alias is exact")
check(Command.parse("Proxa, stop.") == .stop, "punctuated stop")
check(Command.parse("Stop, please.") == .stop, "polite stop")
check(Command.parse("draft Stop, please.") == .draft("Stop, please."), "literal stop")

check(LessonAudio.interrupts("Choose the first sound, stop!"),"interrupt narration with bare Stop")
check(LessonAudio.interrupts("a beat Proxa stop now"),"wake stop over narration")
check(LessonAudio.interrupts("Count the beats stop, please."),"polite interruption")
check(LessonAudio.interrupts("Count the beats stop now"),"immediate interruption")
check(LessonAudio.line("Wait or Cancel") == "hold on or dismiss","avoid reserved partials")
check(!LessonAudio.interrupts("Try playing the loop"),"ordinary lesson audio")
check(LessonAudio.discard(.run("next")) && LessonAudio.discard(.review("next")),"late teaching echo")
check(!LessonAudio.discard(.stop) && !LessonAudio.discard(.failed("mic")),"never swallow Stop or mic failures")
check(!LessonAudio.interrupts(LessonAudio.line("Say Proxa stop")),"avoid synthesising reserved command")
for phrase in ["What’s this?", "What is this button?", "What am I pointing at?", "What does this control do?"] {
    check(PointQuestion.matches(phrase),"explicit pointer question")
}
for phrase in ["type what's this","click on this","Stop","explain this","what is this and send it","what does that mean"] {
    check(!PointQuestion.matches(phrase),"no implicit screen access")
}
let hover = CGPoint(x:-600,y:1350)
check(PointQuestion.stable(hover,now:hover,obstacles:[]),"secondary screen point")
check(!PointQuestion.stable(hover,now:CGPoint(x:-590,y:1350),obstacles:[]),"moved pointer")
check(!PointQuestion.stable(hover,now:hover,obstacles:[CGRect(x:-630,y:1200,width:60,height:200)]),"panel obscures cursor")

for phrase in ["Where is Colour Balance?", "Point to colour balance", "Circle colour balance."] {
    check(SpokenLabel.request(phrase) == "colour balance","explicit toolbar label")
}
check(SpokenLabel.key("Éclairage…") == "éclairage","accessible title with ellipsis")
for phrase in ["Colour balance","Circle Export and click it","Point to my password","Where is Proxa stop?",
               "Circle blue\nbutton","Circle blue\u{200B}button","Circle task 123","Circle abc@example.com",
               "Point to one two three four five six","Where is " + String(repeating:"a",count:41)] {
    check(SpokenLabel.request(phrase) == nil,"reject ambiguous or private labels")
}
check(SpokenLabel.buttonRequest("Click on the Colour Balance button") == "colour balance","resolve an unfamiliar button from live labels")
check(SpokenLabel.request("Move the pointer to the Colour Balance button") == "colour balance","point to an unfamiliar control")
for phrase in ["Proxa!! click the colour button","Proxa, click\nthe colour button","click that button","click the delete button","click the password button","click on the save and send button","please click the export button"] {
    check(SpokenLabel.buttonRequest(phrase) == nil,"reject ambiguous and sensitive button requests")
}
for (phrase,label) in [("Proxa, click Share","share"),("Proxa click the Colour Balance","colour balance"),
                       ("Proxa, click on Add Page.","add page")] {
    check(SpokenLabel.buttonRequest(phrase) == label,"a wake word lets a control be named without the word button")
}
for phrase in ["click share","Proxa, click send","Proxa, click that","Proxa, click here","Proxa, click it",
               "Proxa, click delete","Proxa, click my password","Proxa, click export and send","Proxa, click task 123",
               "Proxa, click","Proxa!! click share","Proxa, click one two three four five six"] {
    check(SpokenLabel.buttonRequest(phrase) == nil,"reject unaddressed, vague, sensitive or compound control names")
}
checkActionEvidence()
checkHighlightRequest()
checkScreenBinding()
checkChromeVoice()
checkCaptureRegion()
checkSpeechOnset()
checkMeetingRecord()
checkMeetingVoice()
checkPresenceBridge()
checkMeetingPresentation()
checkSpeakerTurns()
checkMeetingArchive()
checkWakeGate()
checkPermissionChange()
checkFirstRun()
checkCorrectionLearning()
checkDiagnosticsReports()
checkUpdates()
print("\(checks) checks passed")
