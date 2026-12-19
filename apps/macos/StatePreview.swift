#if DEBUG
import SwiftUI

@MainActor extension App {
    func renderStates() {
        // This diagnostic process exits after rendering. Keep sample controls inert.
        panel.ignoresMouseEvents = true
        rail.ignoresMouseEvents = true
        model.failed = []
        func snapshot(_ view:NSView) -> NSImage {
            RunLoop.current.run(until:Date().addingTimeInterval(0.25))
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            let image = NSImage(size:view.bounds.size)
            image.addRepresentation(rep)
            return image
        }
        func capture(_ view:NSView,_ name:String) -> NSImage {
            let image = snapshot(view)
            let data = (image.representations.first as! NSBitmapImageRep).representation(using:.png,properties:[:])!
            try! data.write(to:URL(fileURLWithPath:"/tmp/proxa-\(name).png"))
            return image
        }
        present(.idle)
        subtitles.show(self)
        _ = capture(subtitles.window.contentView!,"caption-consent")
        subtitles.show(self,meeting:true)
        subtitles.mirror("Let’s start with the first clip. Drag it down to the timeline, then play it back.")
        _ = capture(subtitles.window.contentView!,"subtitles")
        subtitles.stop()
        let overlayExample = NSHostingView(rootView:TeachingOverlayPreview())
        overlayExample.frame = CGRect(x:0,y:0,width:400,height:180)
        _ = capture(overlayExample,"teaching-overlay")
        let logo = capture(rail.contentView!,"idle")
        let card = panel.contentView!
        model.samples = Array(repeating:0,count:42) + [0.08,0.23,0.21,0.38,0.72,1,0.69,0.45,0.21,0.24,0.08]
        model.recording = true
        model.active = true
        present(.listening)
        let live = capture(card,"listening")
        model.continuous = true
        bubble.confirm()
        _ = capture(rail.contentView!,"drive-confirmation")
        bubble.clearConfirmation()
        island.results = Self.sampleResults()
        position()
        _ = capture(card,"visible-results")
        clearResults()
        model.mode = .learn
        position()
        _ = capture(card,"compact-learning")
        model.pointTitle = "Mixer"
        model.pointHint = "Balance the volume of each instrument here."
        position()
        _ = capture(card,"compact-point")
        model.pointHint = ""
        model.pointTitle = ""
        model.mode = .selfDrive
        model.continuous = false
        model.recording = false
        present(.thinking)
        let thinking = capture(card,"thinking")
        model.active = false
        model.heard = "Read my draft"
        model.plan = "Read draft aloud"
        model.status = "Reading aloud"
        island.reading = true
        island.progress = 0.66
        present(.working)
        let working = capture(card,"working")
        let dock = capture(rail.contentView!,"rail")
        inspect()
        let inspector = capture(card,"inspector")
        resetIsland()
        island.request = .init(action:.desktop(.write("Available now."),0),title:"Add to TextEdit?",detail:"Available now.",symbol:"text.cursor",confirm:"Insert")
        present(.approval)
        let approval = capture(card,"approval")
        // Present sample decisions directly. Never start an approval listener or dispatch an action.
        island.deadline = 0
        let original = "Please send the artwork to May."
        let revised = "Please send the artwork to Mei."
        island.request = .init(action:.word(.append(original,revised,model.revision)),title:"Use this spelling?",
                               detail:"Heard: " + original + "\nSuggested: " + revised,
                               symbol:"textformat",confirm:"Use spelling")
        present(.approval)
        _ = capture(card,"approval-spelling")
        let exampleText = String(repeating:"These are fictional notes for the design review. ",count:12)
        island.request = .init(action:.copy(exampleText,0),title:"Copy the design review notes to the clipboard?",
                               detail:exampleText,symbol:"doc.on.doc",confirm:"Copy")
        present(.approval)
        _ = capture(card,"approval-long")
        resetIsland()
        finish("Text added",undo:.undoDraft,outcome:.verified)
        let done = capture(card,"completed")
        stop()
        model.status = "Ready"
        show()
        _ = capture(card,"ready")
        // Presentation fixtures only. Never submit the example input or start audio.
        model.input = "Open Chrome"
        _ = capture(card,"console-typed")
        model.recovered = true
        model.status = "Review the transcript, then press Run"
        model.plan = "Check text before running"
        _ = capture(card,"console-recovered")
        model.failed = [1, 2]
        position()
        _ = capture(card,"console-busy")
        model.failed = []
        model.input = ""
        model.recovered = false
        model.plan = ""
        model.recording = true
        model.active = true
        model.status = "Listening"
        position()
        _ = capture(card,"console-listening")
        let savedCaptionSize = model.size
        model.size = 48
        model.heard = "Please find the next train to Central Station"
        position()
        _ = capture(card,"console-large")
        model.size = savedCaptionSize
        position()
        model.heard = ""
        model.status = "Ready"
        model.recording = false
        model.active = false
        openDrive()
        model.ready = true
        model.probing = false
        _ = capture(card,"drive")
        _ = capture(rail.contentView!,"toolbar")
        model.mode = .assisted
        _ = capture(card,"assisted")
        model.driveTopic = "chrome"
        _ = capture(card,"assisted-search")
        model.driveTopic = ""
        model.mode = .guide
        _ = capture(card,"teaching")
        model.mode = .learn
        position()
        _ = capture(card,"learning")
        model.pointTitle = "Mixer"
        model.pointHint = "The mixer helps you balance the volume of different sounds."
        _ = capture(card,"point-lesson")
        model.pointTitle = ""
        model.pointHint = ""
        tutor.sampleProcedure()
        _ = capture(card,"manual-steps")
        tutor.clear()
        tutor.previewChapters("How do I use bevel in Blender?")
        _ = capture(card,"chapter-choice")
        tutor.clear()
        tutor.displayGuide(GuideLesson.match("How do I split a strip in Blender?",app:"Finder")!)
        _ = capture(card,"automatic-lesson")
        tutor.clear()
        tutor.session.respond("I want to learn music",app:"FL Studio",labels:[])
        tutor.source = "FL Studio · Example lesson"
        _ = capture(card,"music")
        tutor.session.respond("beat",app:"FL Studio",labels:[])
        tutor.session.respond("next",app:"FL Studio",labels:["Kick"])
        _ = capture(card,"rhythm")
        tutor.session.respond("teach me a tune",app:"Finder",labels:[])
        tutor.session.respond("next",app:"Finder",labels:[])
        tutor.session.respond("next",app:"Finder",labels:[])
        tutor.source = "Example melody"
        _ = capture(card,"melody")
        tutor.session.respond("teach me to trim a video",app:"iMovie",labels:[])
        tutor.session.respond("next",app:"iMovie",labels:["Timeline"])
        tutor.source = "iMovie · Example lesson"
        _ = capture(card,"timeline")
        tutor.clear()
        tutor.session.respond("How do bicycle gears work?",app:"",labels:[])
        tutor.source = "Example explanation"
        tutor.reply = "When you push the pedals, the chain transfers motion to the rear wheel. A different gear changes how far you travel with each turn."
        tutor.stages = ["Pedals turn","Chain moves","Rear wheel turns"]
        _ = capture(card,"concept")
        tutor.clear()
        tutor.session.respond("How do I make a beat?",app:"",labels:[])
        tutor.source = "On-device AI"
        tutor.showLesson("Start by tapping four steady beats on the table. Count one, two, three, four. That steady pulse is the foundation of your rhythm. Now try making beats two and four a little louder. Listen for the difference between the steady pulse and the accents. When you are ready, add a quiet tap between each pair of beats.", stages:[])
        _ = capture(card,"parts")
        tutor.clear()
        tutor.respond("Find the manual for Blender",owner:self,manualPID:-1)
        _ = capture(card,"manual-search")
        tutor.clear()
        tutor.respond("Find the manual for ExampleApp",owner:self,manualPID:-1)
        _ = capture(card,"manual-browser")
        tutor.clear()
        let manual = LessonReference(pages:["A bar has four beats in common time.","For a simple backbeat, place the snare on beats two and four."],pdf:true)!
        tutor.library.attach(manual,name:"Rhythm basics.pdf")
        tutor.library.ask("next")
        tutor.library.ask("next")
        _ = capture(card,"reference")
        tutor.clear()
        model.mode = .selfDrive
        present(.idle,page:.preferences)
        _ = capture(card,"preferences")
        openDrive()
        openVideo()
        _ = capture(card,"video")
        stop()
        openMeeting()
        _ = capture(card,"meeting")
        // Fictional display data only. No consent, capture or model request.
        model.meetingText = "We agreed to review the design on Friday. Who will lead the review?"
        model.meetingOverview = "Decision · Review the design on Friday."
        meetingAssistant.context = "Mia will lead the design review on Friday."
        meetingAssistant.update(model.meetingText, live: false)
        model.meetingLive = true
        position()
        _ = capture(card,"meeting-summary")
        meetingAssistant.section = .context
        _ = capture(card,"meeting-context")
        meetingAssistant.section = .questions
        _ = capture(card,"meeting-questions")
        let sampleContext = meetingAssistant.context
        let sampleCaptions = model.meetingText
        meetingAssistant.context = "The proof is due on Friday."
        for (name, captions) in [
            ("deadline", "When is the proof due?"),
            ("conflict", "The proof is due on Monday. When is the proof due?"),
            ("correction", "Correction: the proof is due on Tuesday. When is the proof due?")
        ] {
            model.meetingText = captions
            meetingAssistant.update(captions, live:false)
            _ = capture(card,"meeting-" + name)
        }
        model.meetingText = sampleCaptions
        meetingAssistant.context = sampleContext
        meetingAssistant.update(sampleCaptions, live:false)
        // Exercise a smaller window without changing the Mac display settings.
        panel.setContentSize(NSSize(width: 460, height: 480))
        _ = capture(card,"meeting-short")
        position()
        toggleCompactMeeting()
        _ = capture(card,"meeting-compact")
        model.showMeetingCues = true
        _ = capture(card,"meeting-cues")
        model.meetingLive = false
        toggleCompactMeeting()
        _ = capture(card,"meeting-review")
        reviewMeeting(followUp: true)
        _ = capture(card,"writing-followup")
        stop()
        openDrive()
        openMeeting()
        model.meetingText = "We approved the design. The proof is due Friday. We cancelled Friday. The invoice is due Monday."
        reviewMeeting()
        _ = capture(card,"review-notes")
        model.writing = "The design was approved. I want to check the new proof date."
        model.viewingMeetingSource = true
        _ = capture(card,"review-source")
        reformat(.followUp)
        _ = capture(card,"review-email")
        reformat(.meeting)
        _ = capture(card,"review-edits")
        stop()
        openDrive()
        model.mode = .guide
        model.driveTopic = "photos"
        model.driveStep = 1
        _ = capture(card,"coach")
        model.driveTopic = ""
        model.driveStep = 0
        run("meeting notes We agreed to review the design on Friday. Who will lead the review?",pid:front)
        _ = capture(card,"writing")
        model.meetingDraft = false
        model.writingSource = "Could we meet on Friday to review the design?"
        reformat(.message)
        _ = capture(card,"writing-message")
        reformat(.canva)
        _ = capture(card,"writing-canva")
        reformat(.email)
        model.writing = ""
        _ = capture(card,"writing-empty")
        stop()
        show()
        if let target = LaunchTarget.resolve("Chrome") ?? LaunchTarget.resolve("TextEdit") {
            // Never use reviewLaunch or ask here. They arm approval and timeout callbacks.
            let plan = LaunchPlan(target:target,browser:target.isChrome ? .searchCanva(.posters,follow:true) : nil,
                                  deadline:0,previousChrome:nil)
            island.deadline = 0
            island.request = .init(action:.launchPlan(plan),title:plan.title+"?",detail:plan.detail,
                                   symbol:target.isChrome ? "magnifyingglass" : "arrow.up.forward.app",
                                   confirm:target.isChrome ? "Search" : "Open")
            present(.approval)
            _ = capture(card,"browser")
            model.continuous = true
            model.approvalListening = true
            present(.approval)
            _ = capture(card,"approval-voice")
            model.approvalListening = false
            model.failed = [2]
            model.approvalStatus = "Mic unavailable. Choose a button."
            _ = capture(card,"approval-unavailable")
            precondition(island.launchPlan == nil && island.queued == nil && !voice.active)
            model.failed = []
            model.approvalStatus = ""
            model.continuous = false
            stop()
        }
        showDraft()
        _ = capture(card,"image-draft")
        _ = draft.append("Hi Mia,\nThe first samples are ready. Can we meet on Tuesday?")
        capturedAt = ProcessInfo.processInfo.systemUptime
        present(.thinking)
        reviewTransfer(DraftTransfer(text:draft.text,revision:model.revision)!,pid:-1,ticket:ticket,ready:true)
        precondition(island.request?.isTransfer == true)
        _ = capture(card,"transfer")
        stop()
        draft = Draft()
        let imageJob = ImageImport(revision:model.revision)
        imageJob.deadline = ProcessInfo.processInfo.systemUptime + 90
        island.imageImport = imageJob
        present(.thinking)
        let sample = sampleImageScan("Campaign review\nTuesday 10 am\nCheck the new product photos.\nConfirm the launch date with Mia.")
        finishImage(.success(sample),job:imageJob)
        selectImageLines([0,2,3],id:island.request!.id)
        _ = capture(card,"image-selection")
        reviewImageSelection(island.request!.id)
        _ = capture(card,"image-review")
        stop()
        run("Plan draft Hi Mia, then new line then draft The first samples are ready. then draft Can we meet on Tuesday?",pid:front)
        _ = capture(card,"plan-review")
        approve(island.request!.id)
        _ = capture(card,"plan-working")
        stop()
        openNumbers()
        _ = capture(card,"numbers")
        stop()
        openScan()
        _ = capture(card,"scan")
        stop()
        let liveWorkspace = appWorkspace
        let example = SampleWorkspace()
        appWorkspace = example
        run("scan running apps",pid:example.origin.pid)
        _ = capture(card,"running-apps")
        stop()
        run("Switch to Preview then Finder then Notes",pid:example.origin.pid)
        _ = capture(card,"app-route")
        if let route = island.route {
            for step in route.names.indices.dropFirst() {
                let name = route.names[step]
                let leg = route.legs[step]
                island.routeStep = step
                island.request = .init(action:.switchApp(leg.apps,leg.index),title:"Switch to " + name + "?",
                                       detail:name,symbol:"app",confirm:"Switch")
                present(.approval)
                _ = capture(card,"app-route-step-" + String(step + 1))
            }
            precondition(example.attempts == 0)
        }
        stop()
        appWorkspace = liveWorkspace
        displayWindow(sampleWindow())
        _ = capture(card,"window-controls")
        stop()
        displayWindow(sampleWindow(),scanning:true)
        _ = capture(card,"window-scan")
        stop()
        let search = sampleSearch()
        island.searchPID = search.pid
        showMatch(search,index:1)
        _ = capture(card,"search")
        stop()
        precondition(historyStore == nil && wordStore == nil)
        openWords()
        _ = capture(card,"words-empty")
        model.wordSource = "42"
        model.wordSpelling = "Example"
        _ = capture(card,"words-invalid")
        model.wordSource = "blue bird"
        model.wordSpelling = "Bluebird"
        _ = capture(card,"words-ready")
        model.practice = true
        _ = capture(card,"words-practice")
        model.practice = false
        model.wordSource = ""
        model.wordSpelling = ""
        let beforeWording = draft
        let options = DraftAlternatives(parts:["Draft","Meet me at the blue gate."],options:[[],["Meet me at the blue gates.","Meet me at the blue grate."]])!
        appendPhrase(options.original,options:options)
        _ = capture(card,"wording-toast")
        showDraft()
        _ = capture(card,"wording-draft")
        draft = beforeWording
        model.vocabulary.put(.init(heard:"new nick",spelling:"Nunik",saved:false)!)
        model.vocabulary.put(.init(heard:"proxy",spelling:"Proxa",saved:true)!)
        openWords()
        _ = capture(card,"words")
        run("draft The new nick collection launches on Tuesday.",pid:front,fromVoice:true)
        _ = capture(card,"word-review")
        approve(island.request!.id)
        openWords(history:true)
        _ = capture(card,"activity")
        let sampleActivity = model.activity
        model.activity = []
        _ = capture(card,"activity-empty")
        model.activity = sampleActivity
        show()
        drawer(.draft)
        _ = capture(card,"console-draft")
        let shortDraft = model.draft
        _ = model.draft.append(String(repeating: "These are fictional notes for the design review. ", count: 12))
        _ = capture(card,"console-long-draft")
        panel.setContentSize(.init(width: 460, height: 480))
        _ = capture(card,"console-short-draft")
        model.draft = shortDraft
        position()
        drawer(.guide)
        _ = capture(card,"console-commands")
        drawer(.draft)
        drawer(.guide)
        drawer(.settings)
        _ = capture(card,"settings")
        panel.setContentSize(.init(width: 460, height: 480))
        _ = capture(card,"console-short")
        position()
        openRehearsal()
        _ = capture(card,"guide")
        if let id = model.check.begin() {
            model.check.audio(id)
            model.check.receive(.final("What time is it?"), id: id)
            model.status = "Choose Start, then say “Proxa stop”"
            model.failed = [1, 2]
            position()
            _ = capture(card,"guide-stop")
            model.failed = []
        }
        closeRehearsal()
        hide()
        rail.orderOut(nil)
        let sheet = NSHostingView(rootView:StateSheet(logo:logo,live:live,thinking:thinking,working:working,dock:dock,inspector:inspector,approval:approval,done:done))
        sheet.frame = NSRect(x:0,y:0,width:1220,height:750)
        _ = capture(sheet,"states")
    }
}

private struct StateSheet: View {
    let logo, live, thinking, working, dock, inspector, approval, done:NSImage
    func tile(_ image:NSImage) -> some View {
        Image(nsImage:image).shadow(color:Color(red:0,green:0.17,blue:0.39).opacity(0.23),radius:16,y:9)
    }
    var body:some View {
        VStack(spacing:42) {
            HStack(spacing:17) {
                WaveMark().frame(width:88,height:52)
                Text("Proxa").font(.system(size:54,weight:.semibold)).tracking(-2)
                    .foregroundStyle(Color(red:0.02,green:0.1,blue:0.23))
            }
            HStack(spacing:48) {
                VStack(spacing:32) { tile(logo); tile(live); tile(thinking); tile(working) }
                VStack(spacing:30) {
                    tile(approval)
                    InsertionCue(size:.init(width:124,height:25)).frame(width:230,height:88)
                        .background(alignment:.topLeading) {
                            Text("Available now.").font(.system(size:16,weight:.medium)).foregroundStyle(.white).offset(x:12,y:8)
                        }
                    tile(done)
                }
                HStack(spacing:18) { tile(inspector); tile(dock) }
            }
        }.frame(width:1220,height:750)
        .background(LinearGradient(colors:[Color(red:0.93,green:0.98,blue:1),Color(red:0.56,green:0.81,blue:1),Color(red:0.16,green:0.54,blue:0.84)],startPoint:.topLeading,endPoint:.bottomTrailing))
    }
}
#endif
