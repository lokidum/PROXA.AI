import AppKit
import SwiftUI

/// This coach cannot call an action executor. Prompts, replies and window
/// observations live only in this session. Stop invalidates every pending turn.
@MainActor @Observable final class LearningCoach {
    let library = LessonLibrary()
    @ObservationIgnored private let research = GuideResearch()
    private(set) var guidedTask:GuideLesson?
    private var procedure:GuideResearch.Evidence?
    var stepCount:Int { procedure?.passages.count ?? guidedTask?.steps.count ?? 0 }
    var readingSteps:Bool { procedure != nil }

    private func displayProcedure(_ lesson:GuideResearch.Evidence) {
        guard lesson.ordered, lesson.issue == nil, (2...6).contains(lesson.passages.count),
              lesson.sources.count == lesson.passages.count else { clear(); return }
        guidedTask = nil
        procedure = lesson
        renewThread()
        stepIndex = min(max(0,stepIndex),stepCount-1)
        let passage = lesson.passages[stepIndex]
        let file = lesson.sources[stepIndex]
        thread.cite(.init(title:lesson.title,source:file,passage:passage,quote:passage.text,publisher:lesson.publisher))
        source = lesson.title
        evidence = file + " · " + passage.location + "\n" + passage.text
        showingEvidence = false
        audioNotice = ""
        reply = passage.text
    }

    func sampleProcedure() {
        let passages = [LessonReference.Passage(location:"Line 2",text:"1. Select the clips."),
                        LessonReference.Passage(location:"Line 3",text:"2. Choose Align.")]
        displayProcedure(.init(title:"App help · Unverified",sources:["Timeline.md","Timeline.md"],
                               passages:passages,issue:nil,publisher:false,ordered:true))
    }

    func checkProcedure(_ owner:App) {
        clear()
        sampleProcedure()
        precondition(stepCount == 2 && stepIndex == 0)
        respond("next",owner:owner)
        precondition(stepIndex == 1 && reply == "2. Choose Align." && thread.citation?.quote == reply)
        respond("show source",owner:owner)
        precondition(showingEvidence && evidence.contains("Line 3"))
        respond("next",owner:owner)
        precondition(stepIndex == 1)
        respond("back",owner:owner)
        respond("repeat",owner:owner)
        respond("resume lesson",owner:owner)
        precondition(stepIndex == 0 && reply == "1. Select the clips." && evidence.contains("Line 2"))
        explainingStep = true
        showLesson(String(repeating:"This explains the selection. ",count:40),stages:[])
        precondition(pages.count > 1)
        respond("next step",owner:owner)
        precondition(pages.count == 0 && stepIndex == 1 && thread.citation?.quote == reply)
        respond("Stop",owner:owner)
        precondition(stepCount == 0 && thread.citation == nil && evidence.isEmpty && !thinking)
        print("Manual steps, source changes, navigation, resume and Stop passed")
    }
    private(set) var thread = LessonContinuity()
    private(set) var explainingStep = false
    @ObservationIgnored private var expiry:Task<Void,Never>?

    private(set) var chapterPrompt:ChapterPrompt?
    @ObservationIgnored private var promptExpiry:Task<Void,Never>?

    private func dismissChapters() {
        promptExpiry?.cancel()
        promptExpiry = nil
        chapterPrompt = nil
    }

    private func showChapters(_ prompt:ChapterPrompt) {
        dismissChapters()
        chapterPrompt = prompt
        source = prompt.product + " · Choose a topic"
        reply = "Which one did you mean?"
        promptExpiry = Task { [weak self] in
            do { try await Task.sleep(until:prompt.expires,clock:.continuous) } catch { return }
            guard let self,self.chapterPrompt?.revision == prompt.revision else { return }
            let draft = self.input
            self.clear()
            self.input = draft
            self.reply = "That choice has expired. Ask your question again."
        }
    }

    func checkChapterPrompts(_ owner:App) {
        let prompt = ChapterPrompt("How do I use bevel in Blender?",revision:revision)!
        showChapters(prompt)
        input = "Keep this draft"
        respond("number three",owner:owner)
        precondition(chapterPrompt != nil && input == "Keep this draft")
        respond("one" + String(repeating:" ",count:510) + "offline",owner:owner)
        precondition(chapterPrompt != nil && !thinking)
        chooseChapter("one",id:UUID(),owner:owner)
        precondition(chapterPrompt != nil)
        respond("back",owner:owner)
        precondition(chapterPrompt == nil && input == "Keep this draft")
        showChapters(ChapterPrompt(prompt.question,revision:revision)!)
        chooseChapter("two",id:prompt.revision,owner:owner)
        precondition(chapterPrompt != nil)
        prepareForPicker()
        precondition(chapterPrompt == nil && reply != "Which one did you mean?")
        showChapters(ChapterPrompt(prompt.question,revision:revision)!)
        respond("Stop",owner:owner)
        precondition(chapterPrompt == nil && !thinking)
        print("Chapter choices, stale replies, draft preservation, cancellation and Stop passed")
    }

    #if DEBUG
    func previewChapters(_ text:String) {
        if let prompt = ChapterPrompt(text,revision:revision) {
            session.respond(text,app:"Blender",labels:[])
            showChapters(prompt)
        }
    }
    #endif

    func chooseChapter(_ answer:String,id:UUID,owner:App) {
        guard let prompt = chapterPrompt, id == revision, id == prompt.revision,
              let choice = prompt.resolve(answer,revision:revision),
              owner.model.mode == .learn, !owner.model.practice, !owner.model.guided,
              !owner.island.exclusive, !library.attached, !reading, !thinking else { return }
        dismissChapters()
        endHint(resuming:owner)
        guard let context, LearningScreen.isCurrent(context),
              LearningScreen.resourceApp(context.pid) != nil,
              UserDefaults.standard.bool(forKey:GuideResearch.key) else {
            clear(resuming:owner)
            reply = "The app or your settings changed. Ask again when you’re ready."
            return
        }
        revision = UUID()
        let text = prompt.question
        let query = TutorContext(goal:session.goal,question:text,history:recent,app:context.app,controls:context.labels)
        source = choice.choiceLabel
        reply = "Checking the guide…"
        thinking = true
        // The original turn already checked local help. A choice only selects its specific article.
        self.answer(text,owner:owner,snapshot:context,token:revision,query:query,appURL:nil,
                    publisher:choice,shouldCheck:true,selected:true)
    }

    private func renewThread() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(900)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.clear()
            self.reply = "The lesson has expired. Ask again to start a new one."
        }
    }

    private func dropThread() {
        dismissChapters()
        expiry?.cancel()
        expiry = nil
        thread = LessonContinuity()
        research.clear()
        forgetGuide()
        session = LearningSession()
        recent = []
    }

    private func interruptExplanation() {
        request.cancel()
        pending?.cancel()
        pending = nil
        revision = UUID()
        thinking = false
        explainingStep = false
        resetParts()
    }

    private func clarify(_ text:String,owner:App) -> Bool {
        guard guidedTask != nil || thread.citation != nil else { return false }
        if let context, !LearningScreen.isCurrent(context) { changedApp(owner); return true }
        let step = guidedTask.map { $0.steps[stepIndex] } ?? thread.citation?.quote ?? ""
        let turn = LessonContinuity.turn(text)
        if turn == nil {
            if let linked = thread.lesson(text,front:context?.app ?? ""),
               linked.section != guidedTask?.section || linked.guide != guidedTask?.guide { return false }
            guard LessonContinuity.aboutCurrentStep(text,step:step) else { return false }
        }
        let citation = thread.citation
        if citation?.publisher == true && !UserDefaults.standard.bool(forKey:GuideResearch.key) {
            clear(resuming:owner)
            reply = "Publisher lookup is off. Ask a new question to continue offline."
            return true
        }
        interruptExplanation()
        renewThread()
        showingEvidence = false
        if turn == .recap || turn == .simpler {
            if let lesson = guidedTask { displayGuide(lesson) }
            else if let procedure { displayProcedure(procedure) }
            else { reply = step }
            if turn == .simpler {
                if procedure == nil, let end = step.range(of:". "), !step[end.upperBound...].isEmpty {
                    reply = String(step[...end.lowerBound])
                } else {
                    return explain(text,step:step,owner:owner)
                }
            }
            announce(owner,wordsOverride:reply)
            return true
        }
        return explain(text,step:step,owner:owner)
    }

    private func explain(_ text:String,step:String,owner:App) -> Bool {
        let token = revision
        let citation = thread.citation
        let title = guidedTask?.guide.title ?? citation?.title ?? source
        let question = LessonContinuity.turn(text) == .diagram ? "Draw a diagram of this step" : text
        let query = TutorContext(goal:title,question:question,history:[.init(role:.teacher,text:step)],app:title,controls:[])
        thinking = true
        explainingStep = true
        reply = "Checking this step…"
        request.start(operation:{
            if let citation {
                let question = "Explain the following statement in relation to the learner’s question. " + text + " Statement: " + citation.quote
                return await ReferenceTutor.answer(question,passages:[citation.passage])
            }
            return await LocalTutor.answer(query)
        },deliver:{ [weak self,weak owner] result in
            guard let self, let owner, self.revision == token, owner.model.mode == .learn else { return }
            self.thinking = false
            if let context = self.context, !LearningScreen.isCurrent(context) { self.changedApp(owner); return }
            if citation?.publisher == true && !UserDefaults.standard.bool(forKey:GuideResearch.key) {
                self.clear(resuming:owner)
                return
            }
            switch result {
            case .lesson(let words,let nodes) where citation == nil:
                self.showLesson(words,stages:nodes)
                self.audioNotice = "On-device explanation · Say “Resume lesson” to return"
            case .referenced(let words,0,let quote) where citation?.passage.text.contains(quote) == true:
                guard let citation else { return }
                self.evidence = citation.source + " · " + citation.passage.location + "\n" + quote
                self.showLesson(words,stages:[])
            default:
                self.reply = step
                self.audioNotice = "I couldn’t verify more detail. Here’s the original step."
            }
            self.announce(owner,wordsOverride:self.reply)
        })
        return true
    }
    private(set) var stepIndex = 0
    private(set) var evidence = ""
    var showingEvidence = false
    var activeDiagram:LearningSession.Diagram? {
        if let guidedTask { return guidedTask.diagram(at:stepIndex) }
        return readingSteps ? nil : session.diagram
    }

    // A teaching cue never changes where a later Drive click will land.
    private func circle(_ label:String,snapshot:LearningSnapshot,owner:App,token:UUID) async -> Bool {
        let hint = hintID
        guard owner.model.pointerVisible, revision == token, !Task.isCancelled,
              let point = await LearningScreen.lessonPoint(label,in:snapshot),
              !Task.isCancelled, hint == hintID, revision == token, owner.model.mode == .learn, owner.model.pointerVisible,
              !(owner.rail.isVisible && owner.rail.frame.contains(point)),
              !(owner.panel.isVisible && owner.panel.frame.contains(point)) else { return false }
        return owner.pointer.circleLesson(at:point) { [weak self,weak owner] in
            guard self?.revision == token, owner?.model.mode == .learn, owner?.model.pointerVisible == true,
                  await LearningScreen.lessonPoint(label,in:snapshot) == point else { return false }
            return self?.revision == token && owner?.model.mode == .learn && owner?.model.pointerVisible == true
        }
    }

    private func pointToStep(_ lesson:GuideLesson,snapshot:LearningSnapshot,owner:App,token:UUID) async {
        guard let label = lesson.target(at:stepIndex,app:snapshot.app,labels:snapshot.labels) else { return }
        _ = await circle(label,snapshot:snapshot,owner:owner,token:token)
    }

    private func forgetGuide() {
        explainingStep = false
        guidedTask = nil
        procedure = nil
        stepIndex = 0
        evidence = ""
        showingEvidence = false
    }

    func displayGuide(_ lesson:GuideLesson) {
        procedure = nil
        guidedTask = lesson
        thread.begin(lesson.guide)
        renewThread()
        stepIndex = min(max(0,stepIndex),lesson.steps.count-1)
        reply = lesson.steps[stepIndex]
        source = lesson.guide.title + " · Step " + String(stepIndex+1) + " of " + String(lesson.steps.count)
        evidence = lesson.section + "\n" + lesson.guide.url.absoluteString
    }

    private func continueGuide(_ key:String,owner:App) -> Bool {
        if procedure?.publisher == true && !UserDefaults.standard.bool(forKey:GuideResearch.key) {
            clear(resuming:owner)
            reply = "Publisher lookup is off. Ask again to continue offline."
            return true
        }
        if !evidence.isEmpty && ["show source","show the source","where did you get that"].contains(key) {
            if let context, !LearningScreen.isCurrent(context) { changedApp(owner); return true }
            showingEvidence = true
            return true
        }
        guard stepCount > 0 else { return false }
        if pages.count > 1 && ["next","back"].contains(key) { return false }
        if let context, !LearningScreen.isCurrent(context) { changedApp(owner); return true }
        switch key {
        case "next","next step","continue","go on","done": stepIndex += 1
        case "back","previous","previous step": stepIndex -= 1
        case "repeat","repeat step","read aloud":
            if explainingStep { announce(owner,force:true,wordsOverride:reply); return true }
        case "repeat that","read that aloud","say that again":
            announce(owner,force:true,wordsOverride:reply)
            return true
        default: return false
        }
        interruptExplanation()
        if let procedure { displayProcedure(procedure) }
        else if let guidedTask {
            displayGuide(guidedTask)
            if let context, owner.model.pointerVisible {
                let token = revision, hint = hintID
                pending = Task { @MainActor [weak self,weak owner] in
                    guard let self, let owner, !Task.isCancelled, self.revision == token,
                          LearningScreen.isCurrent(context), owner.model.mode == .learn else { return }
                    // Refresh native controls on navigation without another pixel capture.
                    let fresh = await LearningScreen.read(allowVision:false)
                    guard !Task.isCancelled, self.revision == token, self.hintID == hint, owner.model.mode == .learn,
                          LearningScreen.sameLessonWindow(context,fresh),
                          let label = guidedTask.target(at:self.stepIndex,app:fresh.app,labels:fresh.labels),
                          !context.labels.contains(label) || context.targets[label] != nil else { return }
                    await self.pointToStep(guidedTask,snapshot:fresh,owner:owner,token:token)
                }
            }
        }
        showingEvidence = false
        if recent.last?.role == .teacher { recent.removeLast() }
        remember(.teacher,reply)
        announce(owner,force:["read aloud","repeat","repeat step"].contains(key),wordsOverride:reply)
        return true
    }
    var session = LearningSession()
    var input = ""
    var source = "Use the front app for context"
    var reply = ""
    private(set) var speaking = false
    private(set) var playingExample = false
    private(set) var slot:Int?
    private(set) var audioNotice = ""
    @ObservationIgnored private let examplePlayer = ExamplePlayer()
    @ObservationIgnored private let narrator = ReadAloud()
    @ObservationIgnored private weak var pointer:ProxaPointer?
    @ObservationIgnored private var narration = UUID()
    private func retireAudio(_ owner:App) {
        guard !speaking, owner.model.continuous,
              owner.voice.hasLessonAudio, owner.island.phase == .listening else { return }
        owner.voice.cancel()
        owner.waitForDrive()
    }
    func silence(resuming owner:App? = nil) {
        narration = UUID()
        examplePlayer.stop()
        playingExample = false
        slot = nil
        narrator.stop()
        if speaking, let owner, owner.model.continuous {
            finishOutput(owner,token:narration)
        } else {
            speaking = false
        }
    }
    // Only invalidate visual reads. Keep the underlying lesson and its place.
    @ObservationIgnored private var hintID = UUID()
    func withdrawHint() {
        hintID = UUID()
        pointer?.hideLessonRing()
    }
    private func endHint(resuming owner:App? = nil) {
        silence(resuming:owner)
        withdrawHint()
    }
    var reading = false
    private(set) var researching = false
    var thinking = false { didSet { if !thinking { researching = false } } }
    var message:String {
        if library.loading { return "Reading on this Mac…" }
        if !library.answer.isEmpty { return library.answer }
        return reply.isEmpty ? session.prompt : reply
    }
    private(set) var manualQuery:String?
    private(set) var offeredGuide:PublisherGuide?
    private(set) var readingGuide = ""
    private(set) var guideQuestion:String?
    private var revision = UUID()

    private func guideReady(_ owner:App,notice:String) {
        if let question = guideQuestion {
            guideQuestion = nil
            audioNotice = ""
            // Never reroute delayed text through the desktop command parser.
            library.ask(question)
        } else if owner.model.continuous {
            announce(owner,wordsOverride:notice)
        }
    }

    func loadPublisher(_ guide:PublisherGuide,owner:App,
                       fetch:@escaping @Sendable (PublisherGuide) async throws -> LessonReference = { try await PublisherManual.fetch($0) }) {
        guard offeredGuide == guide, !reading, !library.attached, !library.busy,
              owner.model.mode == .learn, !owner.model.guided, !owner.model.practice,
              !owner.model.recovered, !owner.island.exclusive, owner.island.request == nil,
              owner.island.page == .drive || owner.model.continuous else { return }
        endHint(resuming:owner)
        let token = UUID()
        revision = token
        reading = true
        readingGuide = "Reading " + (guide.url.host ?? guide.title)
        reply = "Fetching the selected article…"
        pending = Task { [weak self,weak owner] in
            guard !Task.isCancelled else { return }
            let result = try? await fetch(guide)
            guard let self, self.revision == token, !Task.isCancelled,
                  let owner, owner.model.mode == .learn else { return }
            self.reading = false
            self.readingGuide = ""
            guard let result else {
                self.guideQuestion = nil
                defer { if owner.model.continuous { self.announce(owner) } }
                self.reply = "I couldn’t load this article. Try the search, or open a guide in Safari or Chrome and say “Use this guide”."
                return
            }
            self.offeredGuide = nil
            self.manualQuery = nil
            self.library.attach(result,name:guide.title,source:guide.url.absoluteString)
            self.guideReady(owner,notice:"I have the article. What would you like to know?")
        }
    }

    private func openPage(_ origin:pid_t,owner:App) {
        let token = revision
        reading = true
        readingGuide = "Reading the visible page on this Mac"
        reply = "Checking for guide text in Safari or Chrome…"
        pending = Task { [weak self,weak owner] in
            let result = await BrowserManual.read(pid:origin)
            guard let self, self.revision == token, !Task.isCancelled,
                  let owner, owner.model.mode == .learn else { return }
            self.reading = false
            self.readingGuide = ""
            guard let result else {
                self.guideQuestion = nil
                self.reply = "I couldn’t read that page. Focus the guide in Safari or Chrome, check Accessibility access and try again. You can also paste an excerpt."
                if owner.model.continuous { self.announce(owner) }
                return
            }
            self.library.attach(result.reference,name:"Visible guide · Unverified",source:result.name)
            self.guideReady(owner,notice:"I have the visible text. What would you like to know?")
        }
    }

    private func discover(_ intent:ManualRequest,owner:App,origin:pid_t) {
        clear(resuming:owner)
        if intent == .openPage { openPage(origin,owner:owner); return }
        func offer(_ name:String) {
            offeredGuide = PublisherGuide.match(name)
            manualQuery = ManualRequest.query(name)
            defer {
                if owner.model.continuous {
                    announce(owner,wordsOverride:offeredGuide.map { $0.title + ". Say load guide to request this article from " + ($0.url.host ?? "the publisher") } ?? reply)
                }
            }
            if let guide = offeredGuide {
                reply = "Say “Load guide” to request this article from " + (guide.url.host ?? "the publisher") + ". Your question stays on this Mac."
            } else {
                reply = "Open the publisher’s guide in Safari or Chrome and say “Use this guide”. I’ll read the visible text on this Mac."
            }
        }
        if case .named(let name) = intent,
           origin <= 0 || NSWorkspace.shared.frontmostApplication?.localizedName?.lowercased() != name { offer(name); return }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == origin, app != .current,
              app.activationPolicy == .regular, let url = app.bundleURL, let name = app.localizedName,
              ManualRequest.query(name) != nil else {
            reply = "Bring the app forward or say “Find the manual for” and its name."
            return
        }
        let token = revision
        reading = true
        let job = Task.detached(priority:.userInitiated) { try? BundledManual.find(in:url) }
        pending = Task { [weak self] in
            let result = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            guard let self, self.revision == token, !Task.isCancelled else { return }
            self.reading = false
            guard !app.isTerminated, NSWorkspace.shared.frontmostApplication == app, app.bundleURL == url else {
                self.reply = "The front app changed. Ask again when you’re ready."
                return
            }
            if let result {
                self.library.attach(result.reference,name:"Unverified · " + name + " · " + result.name)
            } else { offer(name) }
        }
    }

    func pasteManual(_ excerpt:String,owner:App) {
        guard !library.busy, !library.attached, owner.model.mode == .learn, !owner.model.practice,
              !owner.model.guided, !owner.island.exclusive else { return }
        guard excerpt.utf8.count <= 120_000, let document = LessonReference(pages:[excerpt],pdf:false) else {
            reply = "Paste a shorter passage of plain text."
            return
        }
        clear(resuming:owner)
        library.attach(document,name:"Pasted guide · Unverified")
    }
    @ObservationIgnored private var pending:Task<Void,Never>?
    @ObservationIgnored private var context:LearningSnapshot?
    @ObservationIgnored private var recent:[TutorContext.Turn] = []
    @ObservationIgnored private let request = TutorRequest()
    var stages:[String] = []

    private(set) var pages = LessonPages()
    private var finalStages: [String] = []

    func showLesson(_ answer: String, stages: [String]) {
        pages = LessonPages(answer)
        finalStages = stages
        displayPart()
    }

    private func displayPart() {
        reply = pages.current.trimmingCharacters(in: .whitespacesAndNewlines)
        stages = pages.canGoForward ? [] : finalStages
    }

    private func rememberPart() {
        let labels = stages.isEmpty ? "" : " Diagram " + stages.joined(separator:", ")
        remember(.teacher,String(reply.prefix(450 - labels.count)) + labels)
    }

    private func resetParts() {
        if pages.count > 0 { reply = "" }
        pages = LessonPages()
        finalStages = []
        stages = []
    }

    func prepareForPicker() {
        if chapterPrompt != nil { reply = "Ask again when you’re ready." }
        dismissChapters()
        endHint()
        if pages.count == 0 { context = nil }
        revision = UUID()
        pending?.cancel()
        pending = nil
        request.cancel()
        if thinking || !readingGuide.isEmpty { reply = "Ask again when you’re ready." }
        readingGuide = ""
        guideQuestion = nil
        reading = false
        thinking = false
    }
    func clear(resuming owner:App? = nil) {
        dropThread()
        manualQuery = nil
        offeredGuide = nil
        readingGuide = ""
        guideQuestion = nil
        library.clear()
        endHint(resuming:owner)
        revision = UUID()
        request.cancel()
        resetParts()
        pending?.cancel()
        pending = nil
        reading = false
        thinking = false
        context = nil
        session = LearningSession()
        recent = []
        audioNotice = ""
        input = ""
        reply = ""
        source = "Use the front app for context"
    }
    func changedApp(_ owner:App) {
        guard let context, !LearningScreen.isCurrent(context) else { return }
        endHint(resuming:owner)
        dropThread()
        self.context = nil
        revision = UUID()
        request.cancel()
        resetParts()
        pending?.cancel()
        reading = false
        thinking = false
        audioNotice = ""
        reply = "You changed apps. Say “look again” for the next step."
        source = "Screen changed"
    }
    func respond(_ raw:String,owner:App,submitted:Bool = false,manualPID:pid_t? = nil) {
        let text = String(raw.trimmingCharacters(in:.whitespacesAndNewlines).prefix(500))
        guard !owner.model.practice, !owner.model.guided, owner.model.mode == .learn,
              !owner.island.exclusive else { return }
        if Command.parse(text) == .stop { owner.stop(); return }
        guard !library.busy else { return }
        guard raw.utf8.count <= 2048, raw.trimmingCharacters(in:.whitespacesAndNewlines).count <= 500 else {
            audioNotice = "Please ask a shorter question. Nothing was sent."
            return
        }
        owner.pointLesson.cancel()
        if PointQuestion.matches(text), !library.attached {
            let mouse = NSEvent.mouseLocation
            if [owner.panel,owner.rail].contains(where:{ $0.isVisible && $0.frame.contains(mouse) }) {
                audioNotice = "Hover over the control, then press Return here."
                return
            }
            let pid = manualPID ?? owner.front
            if submitted { input = "" }
            owner.pointLesson.begin(owner,at:mouse,pid:pid,windowID:LearningScreen.frontWindowID(pid))
            return
        }
        if reading && !readingGuide.isEmpty {
            if !submitted, LearningSession.isQuestion(text), guideQuestion == nil {
                guideQuestion = text
                reply = "I’ll check your question as soon as the guide is ready."
            }
            return
        }
        endHint(resuming:owner)
        pointer = owner.pointer
        let draft = input
        input = ""
        audioNotice = ""
        let key = Command.normal(text)
        if let prompt = chapterPrompt {
            if ["repeat","repeat that","read aloud","read that aloud"].contains(key) {
                announce(owner,force:true,wordsOverride:prompt.spoken(wake:owner.model.requireWake))
                if !submitted { input = draft }
                return
            }
            if prompt.resolve(text,revision:revision) != nil {
                guard manualPID == nil || !owner.model.continuous ||
                      (owner.spokenChapterID == prompt.revision && context?.pid == manualPID) else {
                    audioNotice = "Please say your choice again."
                    if !submitted { input = draft }
                    return
                }
                chooseChapter(text,id:prompt.revision,owner:owner)
                if !submitted { input = draft }
                return
            }
            let decline = ["back","dismiss","none","neither","skip"].contains(key)
            if !decline && LearningSession.request(text) == nil && ManualRequest.parse(text) == nil &&
               GuideLesson.product(in:text) == nil && !["new topic","new goal","start over","change goal"].contains(key) &&
               PublisherChapter.permitsLookup(text) && key.split(separator:" ").count <= 3 {
                audioNotice = "Choose one of the listed topics."
                if !submitted { input = draft }
                announce(owner,wordsOverride:prompt.spoken(wake:owner.model.requireWake))
                return
            }
            dismissChapters()
            if decline {
                clear(resuming:owner)
                if !submitted { input = draft }
                reply = "What would you like to learn?"
                return
            }
        }
        if let intent = ManualRequest.parse(text) {
            if library.attached {
                audioNotice = "Say “Remove guide” to change sources."
                if owner.model.continuous { announce(owner,wordsOverride:audioNotice) }
                return
            }
            discover(intent,owner:owner,origin:manualPID ?? owner.front)
            return
        }
        if let guide = offeredGuide, ["load guide","load the guide","load article","load the article"].contains(key) {
            loadPublisher(guide,owner:owner)
            return
        }
        if manualQuery != nil && ["search for the manual","search online","search the web"].contains(key) {
            owner.searchManual()
            return
        }
        manualQuery = nil
        offeredGuide = nil
        if library.attached && ["remove guide","forget guide","remove file","forget document","detach document","remove document","new topic","new goal","start over","change goal"].contains(key) {
            clear(resuming:owner)
            return
        }
        if !library.attached && !library.answer.isEmpty { library.clear() }
        if let pace = TeacherPace.requested(text) {
            UserDefaults.standard.set(pace.rawValue,forKey:TeacherPace.key)
            audioNotice = "Teacher pace · " + pace.rawValue
            announce(owner,wordsOverride:audioNotice)
            return
        }
        if library.attached {
            if ["read aloud","read that aloud","read this step","read answer","repeat","repeat that","read source"].contains(key) {
                let content = key == "read source" ? library.quote : library.spokenText
                if !content.isEmpty { announce(owner,force:true,wordsOverride:content) }
            } else { library.ask(text) }
            return
        }
        if ["new topic","new goal","start over","change goal"].contains(key) {
            clear(resuming:owner)
            return
        }
        if let explicit = GuideLesson.product(in:text), explicit != thread.product {
            dropThread()
            thread.begin(explicit)
        }
        if continueGuide(key,owner:owner) || clarify(text,owner:owner) {
            if !submitted { input = draft }
            return
        }
        if pages.count > 1 {
            if let context, !LearningScreen.isCurrent(context) {
                changedApp(owner)
                return
            }
            let previous = pages.index
            if pages.handle(key) {
                if !submitted { input = draft }
                if previous == pages.index {
                    audioNotice = pages.canGoBack ? "That’s the last part." : "This is the first part."
                    announce(owner,wordsOverride:audioNotice)
                } else {
                    displayPart()
                    if recent.last?.role == .teacher { recent.removeLast() }
                    rememberPart()
                    announce(owner)
                }
                return
            }
        }
        if TeacherPace.playRequest(text) {
            playExample(owner)
            return
        }
        if ["repeat","repeat that","repeat step","say that again","read aloud","read that aloud","read this step"].contains(Command.normal(text)) {
            announce(owner,force:true)
            return
        }
        let priorLesson = guidedTask
        let priorStep = stepIndex
        expiry?.cancel()
        expiry = nil
        thread.begin(thread.product)
        forgetGuide()
        request.cancel()
        resetParts()
        pending?.cancel()
        let token = UUID()
        revision = token
        reading = true
        thinking = false
        if (LearningSession.request(text) != nil && !LearningSession.isQuestion(text)) || ["new topic","new goal","start over","change goal"].contains(Command.normal(text)) {
            recent.removeAll()
        }
        let hint = hintID
        let origin = manualPID ?? owner.front
        pending = Task { @MainActor [weak self, weak owner] in
            guard !Task.isCancelled else { return }
            guard (NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1) == origin else {
                if let self, self.revision == token { self.changedWindow() }
                return
            }
            let snapshot = await LearningScreen.read()
            guard let self, let owner, self.revision == token, !Task.isCancelled, owner.model.mode == .learn else { return }
            self.reading = false
            guard self.hintID == hint else { return }
            guard snapshot.pid == origin, LearningScreen.isCurrent(snapshot) else {
                self.changedWindow()
                return
            }
            self.context = snapshot
            self.source = [snapshot.app, snapshot.status].filter { !$0.isEmpty }.joined(separator:" · ")
            self.reply = ""
            let pointAgain = ["circle it","circle that","show me where","where do i click","point to it","point it out"].contains(Command.normal(text))
            let refresh = pointAgain || ["look again","read my screen","look at my screen","what do you see","check my screen"].contains(Command.normal(text))
            let linked = refresh ? priorLesson : self.thread.lesson(text,front:snapshot.app)
            if !refresh, linked == nil, GuideLesson.product(in:text) == nil {
                self.thread.begin(nil)
            }
            self.session.respond(refresh ? "" : text,app:snapshot.app,labels:snapshot.labels)
            let query = TutorContext(goal:self.session.goal,question:text,history:self.recent,
                app:snapshot.app,controls:snapshot.labels)
            if !refresh && !text.isEmpty && !self.session.goal.isEmpty {
                self.remember(.learner,text)
            }
            var delegated = false
            defer {
                if !delegated && self.revision == token && !Task.isCancelled && LearningScreen.isCurrent(snapshot) {
                    if !self.session.goal.isEmpty { self.remember(.teacher,self.session.prompt) }
                    self.announce(owner)
                }
            }
            if let lesson = query.asksForDiagram ? nil : linked {
                if refresh { self.stepIndex = priorStep }
                self.displayGuide(lesson)
                await self.pointToStep(lesson,snapshot:snapshot,owner:owner,token:token)
                guard self.revision == token, self.hintID == hint, !Task.isCancelled, owner.model.mode == .learn,
                      LearningScreen.isCurrent(snapshot) else { delegated = true; return }
                self.remember(.teacher,self.reply)
                delegated = true
                self.announce(owner,wordsOverride:self.reply)
                return
            }
            if let label = self.session.target {
                let shown = await self.circle(label,snapshot:snapshot,owner:owner,token:token)
                guard self.revision == token, self.hintID == hint, !Task.isCancelled, owner.model.mode == .learn,
                      LearningScreen.isCurrent(snapshot) else { delegated = true; return }
                if shown { self.reply = "Look for " + label + ". " + self.session.prompt }
            }
            if pointAgain {
                if self.reply.isEmpty { self.reply = "I can’t see a single matching control yet. " + self.session.prompt }
                return
            }
            guard self.session.needsModel, !self.session.goal.isEmpty else { return }
            delegated = true
            self.thinking = true
            self.reply = "Thinking about your question…"
            let explicit = GuideLesson.product(in:text)
            let frontGuide = PublisherGuide.match(snapshot.app)
            let validProduct = GuideLesson.allowsForeground(in:text)
            // A display name alone must never cause a network request.
            let publisher = GuideLesson.chapter(for:text)
            let shouldCheck = !refresh && !query.asksForDiagram &&
                (LearningSession.isQuestion(text) || LearningSession.request(text)?.isEmpty == false)
            let appMatches = validProduct || (frontGuide == nil && !snapshot.app.isEmpty && text.localizedCaseInsensitiveContains(snapshot.app))
            let appURL = shouldCheck && appMatches && (explicit == nil || explicit == frontGuide) ? LearningScreen.resourceApp(origin) : nil
            self.answer(text,owner:owner,snapshot:snapshot,token:token,query:query,appURL:appURL,
                        publisher:publisher,shouldCheck:shouldCheck,selected:false)
        }
    }

    private func answer(_ text:String,owner:App,snapshot:LearningSnapshot,token:UUID,query:TutorContext,
                        appURL:URL?,publisher:PublisherChapter?,shouldCheck:Bool,selected:Bool) {
        researching = shouldCheck
        let research = self.research
        let origin = snapshot.pid
        var offer:ChapterPrompt?
        var checked:GuideResearch.Evidence?
        self.request.start(timeout:.seconds(20),operation:{ [weak self, weak owner] in
            if shouldCheck {
                let found = await research.evidence(question:text,appURL:appURL,appName:snapshot.app,publisher:publisher,
                    authorised:{ UserDefaults.standard.bool(forKey:GuideResearch.key) &&
                        LearningScreen.resourceApp(origin) != nil && LearningScreen.isCurrent(snapshot) },
                    current:{ self?.revision == token && owner?.model.mode == .learn && LearningScreen.isCurrent(snapshot) })
                guard !Task.isCancelled, self?.revision == token else { return .timedOut }
                self?.researching = false
                if let found {
                    if let issue = found.issue {
                        checked = found
                        return .unavailable(issue.message)
                    }
                    if found.ordered, let first = found.passages.first {
                        checked = found
                        return .referenced(first.text,0,first.text)
                    }
                    if let instruction = found.menuInstruction, let passage = found.passages.first {
                        checked = found
                        return .referenced(instruction,0,passage.text)
                    }
                    let question = found.publisher ? (publisher?.tutorQuestion(text) ?? text) : text
                    let result = await ReferenceTutor.answer(question,passages:found.passages)
                    checked = found
                    if case .unavailable = result {
                        return .unavailable("I found related instructions, but I couldn’t verify the answer.")
                    }
                    return result
                }
                if selected { return .unavailable("I couldn’t verify that step in the selected chapter. Try asking about one control.") }
                if publisher == nil, UserDefaults.standard.bool(forKey:GuideResearch.key),
                   LearningScreen.resourceApp(origin) != nil, LearningScreen.isCurrent(snapshot),
                   let prompt = ChapterPrompt(text,revision:token) {
                    offer = prompt
                    return .unavailable("Choose a topic.")
                }
            }
            guard !Task.isCancelled else { return .timedOut }
            return await LocalTutor.answer(query)
        },deliver:{ [weak self, weak owner] result in
            guard let self, let owner, self.revision == token, owner.model.mode == .learn else { return }
            self.thinking = false
            guard LearningScreen.isCurrent(snapshot) else {
                self.source = "Screen changed"
                self.reply = "The window changed. Ask again when you’re ready."
                return
            }
            switch result {
            case .lesson(let answer,let nodes):
                self.source = "On-device AI" + (query.controls.isEmpty ? "" : " · " + query.app)
                self.showLesson(answer,stages:nodes)
                self.rememberPart()
            case .referenced(let answer,let index,let quote):
                guard let checked, checked.passages.indices.contains(index),
                      checked.passages[index].text.contains(quote) else { self.changedWindow(); return }
                let web = checked.publisher
                guard !web || UserDefaults.standard.bool(forKey:GuideResearch.key) else { self.clear(resuming:owner); return }
                if checked.ordered {
                    self.displayProcedure(checked)
                    self.rememberPart()
                    self.announce(owner)
                    return
                }
                self.thread.cite(.init(title:checked.title,source:checked.sources[index],passage:checked.passages[index],quote:quote,publisher:web))
                self.renewThread()
                self.source = checked.title
                self.evidence = checked.sources[index] + " · " + checked.passages[index].location + "\n" + quote
                self.showLesson(answer,stages:[])
                self.rememberPart()
            case .unavailable(let reason):
                if let offer {
                    guard UserDefaults.standard.bool(forKey:GuideResearch.key) else { self.clear(resuming:owner); return }
                    self.showChapters(offer)
                    self.announce(owner,wordsOverride:offer.spoken(wake:owner.model.requireWake))
                    return
                }
                if let checked {
                    guard !checked.publisher || UserDefaults.standard.bool(forKey:GuideResearch.key) else {
                        self.clear(resuming:owner)
                        return
                    }
                    self.source = checked.title
                    self.evidence = checked.excerpts
                    self.showingEvidence = !self.evidence.isEmpty
                    self.renewThread()
                } else {
                    self.source = selected ? "Chapter unavailable" : "Local tutor unavailable"
                }
                self.reply = reason
            case .timedOut:
                self.source = "Local tutor timed out"
                self.reply = "That took too long. Try asking about one part at a time."
            }
            self.announce(owner)
        })
    }

    private func changedWindow() {
        dropThread()
        reading = false
        thinking = false
        source = "Screen changed"
        reply = "The front app changed. Ask again when you’re ready."
    }

    private func remember(_ role:TutorContext.Turn.Role,_ text:String) {
        recent.append(.init(role:role,text:String(text.prefix(450))))
        recent = Array(recent.suffix(6))
    }
    func playExample(_ owner:App) {
        guard owner.model.mode == .learn, !owner.model.practice, !owner.model.guided,
              owner.island.page == .drive || (owner.model.continuous && owner.island.page == .compact),
              !reading && !thinking else { return }
        guard let diagram = activeDiagram, let example = MusicExample(diagram:diagram) else {
            audioNotice = "Choose a beat or melody step to hear an example."
            announce(owner,wordsOverride:audioNotice)
            return
        }
        audioNotice = ""
        let token = beginOutput(owner)
        playingExample = true
        examplePlayer.play(example,slot:{ [weak self] slot in
            guard let self, self.narration == token else { return }
            self.slot = slot
        },finished:{ [weak self, weak owner] ok in
            guard let self, let owner, self.narration == token else { return }
            self.slot = nil
            self.playingExample = false
            if !ok {
                self.audioNotice = "Couldn’t play the example. Check your sound output."
                NSAccessibility.post(element:owner.panel,notification:.announcementRequested,
                    userInfo:[.announcement:self.audioNotice,.priority:NSAccessibilityPriorityLevel.medium.rawValue])
            }
            self.finishOutput(owner,token:token)
        })
    }
    private func beginOutput(_ owner:App) -> UUID {
        silence()
        speaking = true
        if owner.model.continuous { owner.voice.markLessonAudio() }
        return narration
    }
    private func finishOutput(_ owner:App,token:UUID) {
        Task { @MainActor [weak self, weak owner] in
            try? await Task.sleep(for:.milliseconds(180))
            guard let self, self.narration == token else { return }
            self.speaking = false
            if let owner { self.retireAudio(owner) }
        }
    }
    func announce(_ owner:App,force:Bool = false,wordsOverride:String? = nil,pointing:Bool = false) {
        guard owner.model.mode == .learn || (pointing && (owner.model.mode == .guide || owner.model.continuous)), owner.island.page == .drive ||
              (owner.model.continuous && owner.island.page == .compact) else { return }
        if !pointing, pages.count > 0, let context, !LearningScreen.isCurrent(context) {
            changedApp(owner)
            return
        }
        let diagram = pages.count > 0 ? "" : activeDiagram.map { " " + $0.description } ?? ""
        let words = wordsOverride ?? chapterPrompt?.spoken(wake:owner.model.requireWake) ?? (library.attached ? library.spokenText : message + diagram + (stages.isEmpty ? "" : ". " + stages.joined(separator:", then ")))
        if NSWorkspace.shared.isVoiceOverEnabled && !owner.model.continuous && !library.attached {
            NSAccessibility.post(element:owner.panel,notification:.announcementRequested,
                userInfo:[.announcement:words,.priority:NSAccessibilityPriorityLevel.medium.rawValue])
            return
        }
        guard force || UserDefaults.standard.object(forKey:"proxa.learning.voice") as? Bool != false else { return }
        let token = beginOutput(owner)
        let done:() -> Void = { [weak self, weak owner] in
            guard let owner else { return }
            self?.finishOutput(owner,token:token)
        }
        narrator.cancelled = done
        let line = library.attached && !owner.model.continuous ? words : LessonAudio.line(words)
        if !narrator.start(line,teaching:true,progress:{ _ in },finished:done) { done() }
    }
}

@MainActor struct LearningCard:View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    let owner:App
    var compact = false
    var body:some View {
        @Bindable var tutor = owner.tutor
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                Image(systemName:owner.model.recording ? "mic.fill" : "book")
                    .foregroundStyle(palette.accent)
                Text(tutor.library.attached ? tutor.library.name : tutor.guidedTask?.section ?? (tutor.pages.count > 1 ? tutor.session.goal : tutor.session.heading)).font(.system(size:16,weight:.semibold)).lineLimit(1)
                Spacer()
                if tutor.reading || tutor.thinking || tutor.library.loading || tutor.library.answering { ProgressView().controlSize(.small) }
                if !tutor.library.attached {
                    Button { tutor.respond("Find the manual",owner:owner) } label: {
                        Image(systemName:"book.closed").frame(width:44,height:44).contentShape(.rect)
                    }.buttonStyle(.plain).disabled(tutor.library.busy || !tutor.readingGuide.isEmpty)
                    .accessibilityLabel("Find the front app’s manual").help("Find the front app’s manual")
                }
                if !compact || tutor.library.attached {
                    Button {
                        if tutor.library.attached { tutor.respond("remove file",owner:owner) }
                        else { tutor.library.choose(owner) }
                    } label: {
                        Image(systemName:tutor.library.attached ? "xmark.circle" : "paperclip")
                            .foregroundStyle(palette.accent).frame(width:44,height:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(tutor.library.busy || !tutor.readingGuide.isEmpty)
                        .accessibilityLabel(tutor.library.attached ? "Remove file and clear lesson" : "Learn from a file")
                        .help(tutor.library.attached ? "Remove file and clear lesson" : "Choose a local PDF, TXT or Markdown file")
                }
                if tutor.pages.count == 0, let diagram = tutor.activeDiagram, MusicExample(diagram:diagram) != nil {
                    Button {
                        if tutor.playingExample { tutor.silence(resuming:owner) }
                        else { tutor.playExample(owner) }
                    } label: {
                        Image(systemName:tutor.playingExample ? "stop.fill" : "play.fill")
                            .foregroundStyle(.white).frame(width:36,height:36).background(Ink.accent,in:Circle())
                            .frame(width:44,height:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(tutor.reading || tutor.thinking)
                        .accessibilityLabel(tutor.playingExample ? "End music example" : "Play example")
                        .help(tutor.playingExample ? "End music example" : "Play example at 80 beats per minute")
                }
                Button {
                    if tutor.speaking { tutor.silence(resuming:owner) } else { tutor.announce(owner,force:true) }
                } label: {
                    Image(systemName:tutor.speaking ? "speaker.slash.fill" : "speaker.wave.2")
                        .foregroundStyle(palette.accent).frame(width:44,height:44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(tutor.speaking ? "Silence lesson" : "Read lesson aloud")
                if compact {
                    Text(tutor.speaking && owner.model.recording ? "Stop only" : owner.model.recording ? "Listening" : "Mic off").font(.caption).foregroundStyle(palette.textSecondary)
                }
            }
            if tutor.readingSteps {
                HStack {
                    Text("Step \(tutor.stepIndex+1) of \(tutor.stepCount)").font(.callout.bold().monospacedDigit())
                    ProgressView(value:Double(tutor.stepIndex+1),total:Double(tutor.stepCount))
                        .tint(palette.accent).accessibilityHidden(true)
                }
            }
            if tutor.library.attached && !tutor.audioNotice.isEmpty {
                Text(tutor.audioNotice).font(.caption).foregroundStyle(palette.textSecondary)
            } else if tutor.library.attached {
                Label(tutor.library.guideSource != nil ? (tutor.library.truncated ? "Partial guide · On this Mac" : "Guide excerpt · On this Mac") : tutor.library.name.hasSuffix(".help") ? "Selected help topics only · On this Mac" : tutor.library.truncated ? "Part of file only · On this Mac" : "File only · Read aloud on request",systemImage:"lock.fill")
                    .foregroundStyle(palette.textSecondary).font(.caption)
            } else if tutor.pages.count > 1 && !compact {
                partControls
            } else if !tutor.evidence.isEmpty || !tutor.session.goal.isEmpty || tutor.reading || !tutor.audioNotice.isEmpty {
                Text(tutor.reading ? (tutor.readingGuide.isEmpty ? "Checking the front app…" : tutor.readingGuide) : !tutor.audioNotice.isEmpty ? tutor.audioNotice : tutor.source)
                    .foregroundStyle(palette.textSecondary).font(.caption).lineLimit(2)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                Text(verbatim:tutor.message).font(.system(size:17)).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
                if let prompt = tutor.chapterPrompt {
                    ForEach(prompt.choices.indices,id:\.self) { index in
                        let number = String(index + 1)
                        let label = prompt.choices[index].choiceLabel
                        Button {
                            owner.tutor.chooseChapter(number,id:prompt.revision,owner:owner)
                        } label: {
                            HStack(spacing:10) {
                                Text(number).font(.body.bold().monospacedDigit())
                                    .frame(width:28,height:28).foregroundStyle(.white)
                                    .background(Ink.accent,in:Circle())
                                Text(label).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal:false,vertical:true)
                                Spacer(minLength:4)
                                Image(systemName:"chevron.right").foregroundStyle(palette.textSecondary)
                            }.padding(.horizontal,12).frame(minHeight:48)
                                .background(palette.surface,in:.rect(cornerRadius:12))
                                .contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel("Option " + number + ", " + label)
                            .accessibilityHint("Checks the selected publisher article")
                    }
                    Text(owner.model.continuous && owner.model.requireWake ? "Say “Proxa” followed by the number or name." : "Say the number or name, or ask a new question.")
                        .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal:false,vertical:true)
                }
                if tutor.explainingStep && tutor.stepCount > 0 {
                    Button("Resume lesson") { turn("resume lesson") }.buttonStyle(.bordered).controlSize(.extraLarge)
                }
                if !tutor.evidence.isEmpty {
                    DisclosureGroup(tutor.explainingStep && tutor.stepCount > 0 ? "Source for the original step" : "Source",isExpanded:$tutor.showingEvidence) {
                        Text(verbatim:tutor.evidence).font(.caption).textSelection(.enabled)
                            .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                    }.foregroundStyle(palette.accent)
                }
                if let location = tutor.library.guideSource {
                    Text(verbatim:location).font(.caption).foregroundStyle(palette.textSecondary).textSelection(.enabled)
                }
                if let query = tutor.manualQuery, !tutor.reading {
                    if let guide = tutor.offeredGuide {
                        VStack(alignment:.leading,spacing:7) {
                            Label(guide.title,systemImage:"book.pages").font(.headline)
                            Text(verbatim:guide.url.absoluteString).font(.caption).textSelection(.enabled)
                                .fixedSize(horizontal:false,vertical:true)
                            Button("Load guide") { tutor.loadPublisher(guide,owner:owner) }
                                .buttonStyle(.borderedProminent).controlSize(.extraLarge).tint(Ink.accent)
                        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                            .background(palette.surface,in:.rect(cornerRadius:14))
                    }
                    Text(verbatim:query).font(.subheadline).textSelection(.enabled)
                    Button(action:owner.searchManual) { Text("Review Google search").frame(minHeight:44).contentShape(.rect) }
                }
                if !tutor.library.attached && tutor.manualQuery != nil && !tutor.reading {
                    Button { tutor.respond("Use this guide",owner:owner) } label: {
                        Label("Use visible guide in Safari or Chrome",systemImage:"safari").frame(minHeight:44).contentShape(.rect)
                    }.accessibilityHint("Reads the visible page text once using Accessibility")
                    PasteButton(payloadType:String.self) { values in
                        if let first = values.first { tutor.pasteManual(first,owner:owner) }
                    }.controlSize(.extraLarge).accessibilityLabel("Paste guide text").help("Learn from a copied manual excerpt")
                }
                if tutor.library.attached && !tutor.library.quote.isEmpty {
                    VStack(alignment:.leading,spacing:6) {
                        Label(tutor.library.browsing ? tutor.library.location : "AI answer · Check " + tutor.library.location,systemImage:"doc.text").font(.caption.bold()).foregroundStyle(palette.accent)
                        Text(verbatim:tutor.library.quote).font(.system(size:15)).textSelection(.enabled)
                            .fixedSize(horizontal:false,vertical:true)
                    }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(palette.surface,in:.rect(cornerRadius:12))
                } else if !tutor.stages.isEmpty {
                    ConceptDiagram(stages:tutor.stages)
                } else if tutor.pages.count == 0, let diagram = tutor.activeDiagram {
                    LessonDiagram(diagram:diagram,slot:tutor.slot)
                }
                }
            }.id(String(tutor.pages.index) + tutor.message)
            if tutor.stepCount > 0 && !compact {
                HStack {
                    Button { turn("previous step") } label: { Text("Back").frame(minWidth:44,minHeight:44).contentShape(.rect) }.disabled(tutor.stepIndex == 0)
                    Spacer()
                    Button { turn("repeat") } label: { Text("Repeat").frame(minWidth:44,minHeight:44).contentShape(.rect) }
                    Spacer()
                    Button { turn("next step") } label: { Text("Next").frame(minWidth:44,minHeight:44).contentShape(.rect) }.disabled(tutor.stepIndex+1 >= tutor.stepCount)
                }.font(.headline).foregroundStyle(palette.accent)
            }
            if !compact {
                HStack {
                    TextField(tutor.library.attached ? "Ask about this source" : tutor.pages.count > 0 ? "Ask a follow-up question" : tutor.manualQuery != nil ? "Ask about another app" : "What would you like to learn?",text:$tutor.input)
                        .textFieldStyle(.plain).onSubmit { send() }
                    Button(action:send) { Image(systemName:"arrow.up.circle.fill").font(.system(size:25)).foregroundStyle(palette.accent).frame(width:44,height:44).contentShape(.rect) }
                        .accessibilityLabel("Ask Proxa").disabled(tutor.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.disabled(tutor.library.busy || !tutor.readingGuide.isEmpty).padding(.leading,12).background(palette.surface,in:.rect(cornerRadius:13))
            } else if tutor.pages.count > 1 {
                partControls
            } else {
                HStack {
                    ForEach(tutor.library.attached ? ["Back","Read aloud","Next","Show source"] : ["Back","Repeat","Next","Look again"],id:\.self) { label in
                        Button { owner.tutor.respond(label,owner:owner) } label: {
                            Text(label).frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.font(.system(size:14,weight:.medium)).foregroundStyle(palette.accent)
            }
        }.padding(16)
            .background {
                if compact {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.surfaceRaised).padding(8)
                }
            }
    }
    private var partControls: some View {
        let pages = owner.tutor.pages
        return HStack(spacing: 6) {
            Button { turn("previous part") } label: {
                Label("Back", systemImage: "chevron.left")
                    .frame(minWidth: 70, minHeight: 44).contentShape(.rect)
            }.disabled(!pages.canGoBack).accessibilityLabel("Previous part")
            Spacer(minLength: 0)
            Text("Part \(pages.index + 1) of \(pages.count)").monospacedDigit().foregroundStyle(palette.textSecondary)
            Spacer(minLength: 0)
            Button { turn("more") } label: {
                HStack(spacing: 4) { Text("More"); Image(systemName: "chevron.right") }
                    .frame(minWidth: 70, minHeight: 44).contentShape(.rect)
            }.disabled(!pages.canGoForward).accessibilityLabel("More").accessibilityHint("Read the next part")
        }.buttonStyle(.plain).foregroundStyle(palette.accent).font(.system(size: 14, weight: .medium))
    }
    private func turn(_ command: String) {
        owner.tutor.respond(command, owner: owner)
    }
    private func send() {
        guard !owner.tutor.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        owner.tutor.respond(owner.tutor.input,owner:owner,submitted:true)
    }
}
