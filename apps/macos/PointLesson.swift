import AppKit
import SwiftUI

/// Temporary read-only aside. The underlying lesson, page and draft stay intact.
@MainActor final class PointLesson {
    private let overlay = TeachingOverlay()
    private let request = TutorRequest()
    private var watch:Task<Void,Never>?
    private var active:UUID?
    private var narrated = false
    private weak var owner:App?

    private enum FollowTarget {
        case button(HighlightedButton)
        case search(NativeSearch.Location)
    }
    private struct Cue {
        let lease:HighlightLease
        let onset:GuideOnset?
        let target:FollowTarget
        let refresh:@MainActor () async -> Bool
    }
    private var cue:Cue?
    /// When the last highlight offer ended (or will end). Used only to keep "click that" with this flow for a
    /// few seconds after an offer lapses (GazeRules.leaseGrace).
    private var offerEnded:ContinuousClock.Instant?
    var recentlyOffered:Bool {
        guard let offerEnded else { return false }
        return ContinuousClock.now < offerEnded.advanced(by:.seconds(GazeRules.leaseGrace))
    }
    private var spokenCue:UUID?
    private var dispatchID:UUID?
    private var orienting = false
    private var resolvingControl = false
    private let changes = SnapshotWatch()
    #if DEBUG
    var panelVisible:Bool { overlay.panelVisible }
    var showingControl:Bool { orienting && overlay.visible }
    #endif

    var offersClick:Bool {
        guard let cue, active == cue.lease.id, overlay.visible else { return false }
        return ContinuousClock.now < cue.lease.deadline
    }

    func bindSpeech(_ app:App) {
        if resolvingControl { cancel() }
        spokenCue = nil
        guard let cue, offersClick, !app.tutor.speaking,
              !app.voice.hasLessonAudio, app.pairAllowed else { return }
        spokenCue = cue.lease.id
    }

    func invalidateFollowUp() {
        if orienting || dispatchID != nil { cancel() }
    }

    func follow(_ request:HighlightRequest,app:App) {
        let saved = cue, captured = spokenCue
        let visible = overlay.visible && !app.tutor.speaking && !app.voice.hasLessonAudio
        cancel()
        app.clearResults()
        app.pendingDriveLaunch = nil
        app.canvaFollowUp = nil
        guard request == .click, visible, let saved, app.pairAllowed, !app.voice.active,
              captured == saved.lease.id, saved.onset == nil || saved.onset == app.guideOnset else {
            app.waitForDrive()
            app.bubble.showRetryCue("Ask where a button is first")
            return
        }
        let ticket = app.ticket, lease = saved.lease
        dispatchID = lease.id
        Task { @MainActor [weak self,weak app] in
            guard let self else { return }
            let fresh = dispatchID == lease.id ? await saved.refresh() : false
            guard let app, app.ticket == ticket, app.model.continuous, !app.voice.active,
                  app.island.request == nil else { return }
            guard dispatchID == lease.id else {
                if active == nil && dispatchID == nil && app.pairAllowed { app.waitForDrive() }
                return
            }
            dispatchID = nil
            guard fresh, saved.onset == nil || saved.onset == app.guideOnset, app.pairAllowed, app.voiceTarget == lease.origin.pid,
                  lease.permits(captured:captured,speech:app.speechOrigin,active:app.appWorkspace.active,
                                spokenWindow:app.speechWindowID,currentWindow:LearningScreen.frontWindowID(lease.origin.pid))
            else {
                app.waitForDrive()
                app.bubble.showRetryCue("The control changed. Ask again")
                return
            }
            switch saved.target {
            case .button(let button): app.clickHighlight(button)
            case .search(let location):
                let sent = NativeSearch.activate(location,in:lease.origin,window:lease.window)
                app.finish(sent ? "Search requested" : "Search changed")
            }
        }
    }

    /// True while a lesson is finding, pointing at or offering a control. Read by plain Escape
    /// (apps/macos/EscapeState.swift); Stop ends all of it through `cancel`.
    var busy:Bool { active != nil || orienting || resolvingControl || cue != nil || dispatchID != nil }

    func cancel() {
        changes.stop()
        resolvingControl = false
        orienting = false
        dispatchID = nil
        if let cue { owner?.voice.setHighlight(false); offerEnded = min(cue.lease.deadline,ContinuousClock.now) }
        cue = nil
        spokenCue = nil
        guard let previous = active else { return }
        active = nil
        if let owner, let stopped = owner.pointer.withdrawFlight(previous) {
            owner.pointerPoint = stopped
        }
        request.cancel()
        watch?.cancel()
        watch = nil
        overlay.hide()
        if let owner {
            owner.bubble.pointing = false
            owner.model.pointHint = ""
            owner.model.pointTitle = ""
            if narrated { owner.tutor.silence(resuming:owner) }
            if owner.model.continuous { owner.position() }
        }
        narrated = false
        owner = nil
    }

    private func exclusions(_ app:App) -> [CGRect] {
        [app.panel,app.rail].filter(\.isVisible).map(\.frame)
    }

    func begin(_ app:App,at point:CGPoint,pid:pid_t,windowID:CGWindowID?,binding:ScreenBinding? = nil) {
        cancel()
        guard app.model.mode.teaching || app.model.continuous, !app.model.guided, !app.model.practice,
              !app.island.exclusive, app.island.request == nil, !app.tutor.library.attached,
              !app.tutor.library.busy, !app.tutor.reading, !app.tutor.thinking else { return }
        app.tutor.silence(resuming:app)
        app.tutor.withdrawHint()
        app.pointer.hideLessonRing()
        app.pointer.hideCoach()
        owner = app
        let id = UUID()
        active = id
        let mode = app.model.mode
        let continuous = app.model.continuous
        let model = app.model
        model.pointTitle = "Under your pointer"
        model.pointHint = "Checking the control…"
        if continuous { app.position() }
        var bounds:CGRect?
        func sameSession() -> Bool {
            active == id && app.front == pid && model.mode == mode && model.continuous == continuous &&
            !model.practice && !model.guided && !app.island.exclusive && app.island.request == nil &&
            !app.tutor.library.attached && (app.island.page == .drive || (continuous && app.island.page == .compact))
        }
        func valid() -> Bool {
            sameSession() && binding?.isCurrent(for:pid) != false && (bounds?.contains(app.gazePoint()) ?? true) && PointQuestion.stable(point,now:app.gazePoint(),obstacles:exclusions(app),slack:app.gazeSlack)
        }
        guard valid() else {
            model.pointHint = "Hold the pointer still over a control and ask again."
            watch = Task { [weak self] in
                try? await Task.sleep(for:.seconds(4))
                if self?.active == id { self?.cancel() }
            }
            return
        }
        var tracked:LearningSnapshot?
        var delivered = false
        let deadline = ContinuousClock.now.advanced(by:.seconds(22))
        watch = Task { @MainActor [weak self] in
            var tick = 0
            while !Task.isCancelled {
                tick += 1
                do { try await Task.sleep(for:.milliseconds(100)) } catch { return }
                guard let self, self.active == id else { return }
                guard sameSession(), ContinuousClock.now < deadline else { self.cancel(); return }
                if !valid() && delivered {
                    // Keep a readable answer while the user moves over to the card.
                    self.overlay.hide()
                    if self.narrated {
                        self.narrated = false
                        app.tutor.silence(resuming:app)
                    }
                } else if !valid() {
                    self.cancel()
                    return
                }
                if let tracked, delivered, valid(), tick.isMultiple(of:4) {
                    let current = await LearningScreen.stillPointing(tracked)
                    guard self.active == id else { return }
                    guard current else { self.cancel(); return }
                }
                if let tracked, !LearningScreen.pointWindowCurrent(tracked,at:point) {
                    self.cancel()
                    return
                }
            }
        }
        app.bubble.pointing = true
        let unclear = "I can’t identify that control. Hold the pointer over a toolbar button and ask again."
        var target:(LearningSnapshot,String,CGRect)?
        resolvingControl = true
        request.start(timeout:.seconds(8),operation:{
            guard valid(), let windowID, let hit = await LearningScreen.pointed(at:point,pid:pid,windowID:windowID,allowVision:mode.teaching),
                  !Task.isCancelled, valid(), hit.frame.contains(app.gazePoint()) else { return .unavailable(unclear) }
            bounds = hit.frame
            tracked = hit.snapshot
            model.pointTitle = hit.label
            model.pointHint = "Checking what this control does…"
            let explanation = await PointTutor.explain(label:hit.label,app:hit.snapshot.app)
            guard !Task.isCancelled, valid(), LearningScreen.isCurrent(hit.snapshot),
                  let fresh = await LearningScreen.pointed(at:point,pid:pid,windowID:windowID,allowVision:mode.teaching),
                  !Task.isCancelled, valid(), fresh.label == hit.label, fresh.frame == hit.frame,
                  LearningScreen.samePointTarget(hit.snapshot,fresh.snapshot),
                  fresh.frame.contains(app.gazePoint()), LearningScreen.isCurrent(hit.snapshot) else { return .unavailable(unclear) }
            tracked = fresh.snapshot
            target = (fresh.snapshot,fresh.label,fresh.frame)
            return .lesson(explanation,[])
        },deliver:{ [weak self] result in
            guard let self, self.active == id else { return }
            self.resolvingControl = false
            guard valid() else { self.cancel(); return }
            if case .lesson(let line,_) = result, let (snapshot,label,frame) = target,
               LearningScreen.isCurrent(snapshot), frame.contains(app.gazePoint()) {
                model.pointTitle = label
                model.pointHint = line
                if UserDefaults.standard.object(forKey:"proxa.coach.enabled") as? Bool != false {
                    _ = self.overlay.show(target:frame,label:label,avoiding:self.exclusions(app))
                }
            } else {
                model.pointTitle = "Under your pointer"
                model.pointHint = unclear
            }
            app.bubble.pointing = false
            delivered = true
            self.narrated = true
            let spoken = model.pointTitle == "Stop" ? "This control usually ends playback or recording." : model.pointHint
            app.tutor.announce(app,wordsOverride:spoken,pointing:true)
        })
    }

    static func orientation(_ command:String,raw:String? = nil) -> String? {
        let phrase = Command.normal(command)
        if phrase.hasPrefix("show me where to ") { return nil }
        if PromptField.requested(phrase) {
            let source = raw ?? command
            guard source.utf8.count <= 144, source.rangeOfCharacter(from:.controlCharacters) == nil,
                  Drive.addressed(source) == nil || Drive.validWake(source) else { return nil }
            return PromptField.label
        }
        if ScreenSnapshot.requestsOverview(command) { return "" }
        if ["what can i do here","what is on my screen","what controls can you see"].contains(phrase) { return "" }
        for prefix in ["where is ","point to ","circle ","move the cursor to ","move the pointer to ","move to ","show me where "] where phrase.hasPrefix(prefix) {
            let label = String(phrase.dropFirst(prefix.count))
            if let known = PointTutor.vocabulary[label] { return known }
            let source = raw ?? command
            guard source.utf8.count <= 112, source.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            return SpokenLabel.request(command)
        }
        return nil
    }

    /// Explain only controls confirmed under a fresh hit test in the same window.
    func orient(_ app:App,origin:AppIdentity,window:CGWindowID,label:String,binding:ScreenBinding,onset:GuideOnset?,goal:String? = nil,overview:Bool = false) {
        cancel()
        guard app.model.continuous, !app.model.practice, !app.model.guided,
              !app.island.exclusive, app.island.request == nil else { return }
        let id = UUID(), mode = app.model.mode
        app.tutor.withdrawHint()
        orienting = true
        resolvingControl = true
        active = id
        owner = app
        app.model.pointTitle = "On this screen"
        app.model.pointHint = "Checking visible controls…"
        app.position()
        watch = Task { @MainActor [weak self,weak app] in
            guard let self,let app else { return }
            @MainActor func valid() -> Bool {
                !Task.isCancelled && active == id && app.model.continuous && app.model.mode == mode &&
                app.appWorkspace.active == origin && binding.window.id == window && binding.isCurrent(for:origin.pid) &&
                !app.island.exclusive && app.island.request == nil
            }
            defer { if active == id { cancel() } }
            guard valid() else { return }
            if overview {
                guard let onset, onset.current(origin) else {
                    app.bubble.showRetryCue("Focus the window and ask again")
                    return
                }
                let observing = changes.start(onset,invalidate:{ [weak self, weak app] in
                    guard let self, let app, self.active == id else { return }
                    app.model.pointHint = ""
                    app.model.pointTitle = ""
                    if self.narrated {
                        self.narrated = false
                        app.tutor.silence(resuming:app)
                    }
                    app.position()
                },onSettled:{ [weak self,weak app] in
                    guard let self, self.active == id else { return }
                    self.cancel()
                    app?.bubble.showRetryCue("The window changed. Ask again.")
                })
                guard observing else {
                    app.bubble.showRetryCue("I can’t track changes in this window")
                    return
                }
                let inventory = await SnapshotReader.read(origin,binding:binding,onset:onset)
                guard valid() else { return }
                if changes.dirty || !onset.current(origin) {
                    app.bubble.showRetryCue("The window changed. Ask again.")
                    return
                }
                guard let inventory else {
                    app.bubble.showRetryCue("I couldn’t verify this window")
                    return
                }
                resolvingControl = false
                guard let result = app.agentExecutor.describe(inventory,origin:origin,onset:onset,binding:binding) else {
                    app.bubble.showRetryCue("The window changed. Ask again.")
                    return
                }
                app.model.pointTitle = inventory.partial ? "Partial view" : "Window overview"
                app.model.pointHint = result.detail
                narrated = true
                app.tutor.announce(app,wordsOverride:result.speech,pointing:true)
                // Apps can omit optional AX events. Bound the life of the card
                // and verify identity without walking the tree again.
                for _ in 0..<16 {
                    do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
                    guard valid() else { return }
                    if changes.dirty { continue }
                    guard onset.current(origin) else {
                        app.bubble.showRetryCue("The window changed. Ask again.")
                        return
                    }
                }
                return
            }
            var buttonNode:AXUIElement?
            var searchLocation:NativeSearch.Location?
            var names = [String]()
            var frame:CGRect?
            var refresh:(@MainActor () async -> Bool)?
            let prompt = label == PromptField.label
            let custom = !prompt && !label.isEmpty && PointTutor.vocabulary[label.lowercased()] == nil
            let nativeSearch = goal == nil && (label.isEmpty || label == "Search") &&
                origin.name.map { ContextSearch.followUp($0) == $0 } == true
            if !nativeSearch && onset?.current(origin) != true {
                app.bubble.showRetryCue("Keep the same control focused and ask again")
                return
            }
            if let goal, let onset {
                let timeout = Task { @MainActor [weak self,weak app] in
                    do { try await Task.sleep(for:.seconds(8)) } catch { return }
                    guard let self, self.active == id else { return }
                    self.cancel()
                    app?.bubble.showRetryCue("Try asking for the button by name")
                }
                defer { timeout.cancel() }
                if let proof = await PromptField.suggest(goal,origin:origin,binding:binding,onset:onset),
                   let key = proof.match.labels.first.flatMap(SpokenLabel.key) {
                    names = ["Try here"]
                    frame = proof.frame
                    refresh = { await PromptField.locate(origin,binding:binding,onset:onset,named:key,expected:proof.options) == proof }
                }
            } else if prompt, let onset {
                if let proof = await PromptField.locate(origin,binding:binding,onset:onset) {
                    names = [PromptField.label]
                    frame = proof.frame
                    refresh = { await PromptField.locate(origin,binding:binding,onset:onset) == proof }
                }
            } else if custom, let onset {
                if let proof = await LearningScreen.spokenToolbar(label,origin:origin,id:window) {
                    names = ["Here"]
                    buttonNode = proof.match.node
                    frame = proof.frame
                    refresh = {
                        await LearningScreen.spokenToolbar(label,origin:origin,id:window) == proof && onset.current(origin)
                    }
                } else if let proof = await PromptField.locate(origin,binding:binding,onset:onset,named:label) {
                    names = ["Here"]
                    frame = proof.frame
                    buttonNode = proof.match.path.last
                    refresh = { await PromptField.locate(origin,binding:binding,onset:onset,named:label) == proof }
                }
            } else if nativeSearch {
                if let location = await NativeSearch.location(in:origin,window:window) {
                    names = ["Search"]
                    searchLocation = location
                    frame = location.frame
                    refresh = { await NativeSearch.location(in:origin,window:window) == location }
                }
            } else {
                let page = await LearningScreen.read()
                guard valid(), LearningScreen.isCurrent(page) else { return }
                var snapshots = [LearningSnapshot]()
                for name in page.labels.filter({ label.isEmpty || $0 == label }).prefix(8) {
                    guard valid(), LearningScreen.isCurrent(page) else { return }
                    guard let point = page.targets[name],
                          let hit = await LearningScreen.pointed(at:point,pid:origin.pid,windowID:window,allowVision:mode.teaching),
                          hit.label == name, LearningScreen.isCurrent(hit.snapshot) else { continue }
                    names.append(name)
                    snapshots.append(hit.snapshot)
                    buttonNode = LearningScreen.accessibleButton(hit.snapshot)
                    if frame == nil { frame = hit.frame }
                    if names.count == 3 { break }
                }
                refresh = { [snapshots] in
                    // Validate the highlighted control last, nearest to presentation.
                    for snapshot in snapshots.reversed() {
                        guard await LearningScreen.stillPointing(snapshot) else { return false }
                    }
                    return onset?.current(origin) == true
                }
            }
            guard valid() else { return }
            // Discovery can outlive the original control, even in the same window.
            if goal == nil, let refresh, !(await refresh()) {
                names.removeAll()
            }
            guard valid() else { return }
            resolvingControl = false
            let message:String
            if let first = names.first, let frame {
                if UserDefaults.standard.object(forKey:"proxa.coach.enabled") as? Bool != false {
                    var target:FollowTarget?
                    if goal == nil, !prompt, mode == .selfDrive, !label.isEmpty, names.count == 1 {
                        if let searchLocation { target = .search(searchLocation) }
                        else if let buttonNode, let button = HighlightedButton.capture(
                            buttonNode,name:label,origin:origin,window:window,frame:frame) {
                            target = .button(button)
                        }
                    }
                    let duration:Duration = target == nil ? .seconds(3) : .seconds(16)
                    let deadline = ContinuousClock.now.advanced(by:duration)
                    let shown = overlay.show(target:frame,label:first,avoiding:exclusions(app),duration:duration)
                    if shown, goal != nil || !label.isEmpty, app.model.pointerVisible, !app.pointerDriver.active, valid() {
                        let tip = CGPoint(x:frame.midX,y:frame.midY)
                        app.pointerPoint = tip
                        app.pointer.show(at:tip,owner:id)
                    }
                    if shown, let target, let refresh, valid() {
                        cue = Cue(lease:HighlightLease(id:id,origin:origin,window:window,deadline:deadline),
                                  onset:nativeSearch ? nil : onset,target:target,refresh:refresh)
                        offerEnded = deadline
                        app.highlightAppeared()
                    }
                }
                if goal != nil || prompt {
                    let bounds = binding.window.bounds
                    let side = (frame.midX - bounds.minX) / bounds.width
                    let height = ((binding.displays.first?.frame.maxY ?? 0) - frame.midY - bounds.minY) / bounds.height
                    let row = height < 0.33 ? "top" : height > 0.67 ? "bottom" : "middle"
                    let column = side < 0.33 ? "left" : side > 0.67 ? "right" : "centre"
                    message = (prompt ? "Write your prompt in the text box near the " : "Try the control near the ") + row + " " + column + " of this window."
                } else if custom {
                    message = "Here’s the control you asked for."
                } else if first == "Search", let name = origin.name, ContextSearch.followUp(name) == name {
                    message = "I can see Search in " + name + ". Say “Proxa, find shopping list” to search here."
                } else if !label.isEmpty {
                    message = PointTutor.reference(first) ?? "I found " + first + " in this window."
                } else {
                    message = "I can see " + names.joined(separator:", ") + ". Ask me where a control is."
                }
            } else if goal != nil {
                message = TaskMatcher.available ? "I couldn’t narrow it down. What’s the button called?" :
                    "The local model isn’t ready. Ask me where a named button is."
            } else {
                message = prompt ? "I couldn’t identify a single prompt box. Bring the prompt into view and ask again." :
                    "I couldn’t verify that control here. Check the toolbar and Accessibility access."
            }
            app.model.pointHint = cue == nil ? message : "When listening resumes, say “Proxa, click that”."
            narrated = true
            app.tutor.announce(app,wordsOverride:message,pointing:true)
            for tick in 0..<(cue == nil ? 60 : 80) {
                try? await Task.sleep(for:.milliseconds(200))
                guard valid() else { return }
                if tick == 12 && cue == nil { overlay.hide() }
                if !names.isEmpty, let refresh, tick.isMultiple(of:2), tick < 12 || app.tutor.speaking || cue != nil {
                    guard await refresh(), valid() else { return }
                }
            }
        }
    }

    func check(_ app:App) {
        for phrase in ["circle it","circle that","point to it"] {
            precondition(Self.orientation(phrase) == nil)
        }
        precondition(Self.orientation("circle colour balance",raw:"Proxa circle colour\nbalance") == nil)
        precondition(Self.orientation("Where is Colour Balance?") == "colour balance")
        precondition(Self.orientation("Where is Search?") == "Search")
        precondition(Self.orientation("What can I do here?") == "")
        precondition(Self.orientation("Circle Export and click it") == nil)
        precondition(Self.orientation("Where do I write a prompt on what’s open on my screen right now?") == PromptField.label)
        precondition(Self.orientation("Where can I type my prompt here?") == PromptField.label)
        precondition(Self.orientation("Where do I write a prompt then send it?") == nil)
        precondition(Self.orientation("Where do I write a prompt",raw:"Where do I write\na prompt") == nil)
        precondition(Self.orientation("Move the cursor to the Colour Balance button") == "colour balance")
        for phrase in ["where do i make the sound louder","which button lets me trim the clip"] {
            precondition(ScreenGoal.parse(phrase,raw:phrase) != nil)
        }
        for phrase in ["where do i enter a password","where can i crop and send","where can i stop","how do i play piano","where do i enter\na prompt"] {
            precondition(ScreenGoal.parse(phrase,raw:phrase) == nil)
        }
        let variant = "Which control leads me turn the picture sideways"
        precondition(ScreenGoal.parse(variant,raw:variant) == "turn the picture sideways")
        let show = "Show me where to crop"
        precondition(Self.orientation(show) == nil && ScreenGoal.parse(show,raw:show) == "crop")
        active = UUID()
        resolvingControl = true
        orienting = true
        bindSpeech(app)
        precondition(active == nil && !resolvingControl && !offersClick)
        PromptField.check()
        overlay.check()
        app.model.pointHint = "Example"
        self.owner = app
        active = UUID()
        app.stop()
        precondition(active == nil && app.model.pointHint.isEmpty && watch == nil)
        active = UUID()
        orienting = true
        invalidateFollowUp()
        precondition(!orienting && active == nil && !offersClick)
        app.model.continuous = true
        app.routeVoiceFinal("Proxa click it")
        precondition(app.driveTask != nil && !app.pointerDriver.active && app.island.request == nil)
        app.stop()
        print("Pointer explanation cancellation and overlay lifecycle passed")
    }
}

@MainActor struct PointLessonCard:View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    let owner:App
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(owner.model.pointTitle,systemImage:"cursorarrow.rays")
                    .font(.headline).foregroundStyle(palette.accent).lineLimit(1)
                Spacer()
                if owner.model.recording {
                    Image(systemName:"mic.fill").foregroundStyle(palette.accent)
                        .accessibilityLabel(owner.tutor.speaking ? "Listening for Stop" : "Listening")
                }
                Button { owner.pointLesson.cancel() } label: {
                    Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(palette.textSecondary).frame(width:44,height:44).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel("Dismiss explanation")
            }
            ScrollView {
                Text(verbatim:owner.model.pointHint).font(.system(size:17,weight:.medium)).lineSpacing(3)
                    .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
