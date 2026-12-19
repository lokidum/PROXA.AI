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

    func cancel() {
        guard active != nil else { return }
        active = nil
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

    func begin(_ app:App,at point:CGPoint,pid:pid_t,windowID:CGWindowID?) {
        cancel()
        guard app.model.mode.teaching || app.model.continuous, !app.model.guided, !app.model.practice,
              !app.island.exclusive, app.island.request == nil, !app.tutor.library.attached,
              !app.tutor.library.busy, !app.tutor.reading, !app.tutor.thinking else { return }
        app.tutor.silence(resuming:app)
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
            sameSession() && (bounds?.contains(NSEvent.mouseLocation) ?? true) && PointQuestion.stable(point,now:NSEvent.mouseLocation,obstacles:exclusions(app))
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
            while !Task.isCancelled {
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
                if let tracked, !LearningScreen.pointWindowCurrent(tracked,at:point) {
                    self.cancel()
                    return
                }
            }
        }
        app.bubble.pointing = true
        let unclear = "I can’t identify that control. Hold the pointer over a toolbar button and ask again."
        var target:(LearningSnapshot,String,CGRect)?
        request.start(timeout:.seconds(8),operation:{
            guard valid(), let windowID, let hit = await LearningScreen.pointed(at:point,pid:pid,windowID:windowID,allowVision:mode.teaching),
                  !Task.isCancelled, valid(), hit.frame.contains(NSEvent.mouseLocation) else { return .unavailable(unclear) }
            bounds = hit.frame
            tracked = hit.snapshot
            model.pointTitle = hit.label
            model.pointHint = "Checking what this control does…"
            let explanation = await PointTutor.explain(label:hit.label,app:hit.snapshot.app)
            guard !Task.isCancelled, valid(), LearningScreen.isCurrent(hit.snapshot),
                  let fresh = await LearningScreen.pointed(at:point,pid:pid,windowID:windowID,allowVision:mode.teaching),
                  !Task.isCancelled, valid(), fresh.label == hit.label, fresh.frame == hit.frame,
                  fresh.frame.contains(NSEvent.mouseLocation), LearningScreen.isCurrent(hit.snapshot) else { return .unavailable(unclear) }
            target = (fresh.snapshot,fresh.label,fresh.frame)
            return .lesson(explanation,[])
        },deliver:{ [weak self] result in
            guard let self, self.active == id else { return }
            guard valid() else { self.cancel(); return }
            if case .lesson(let line,_) = result, let (snapshot,label,frame) = target,
               LearningScreen.isCurrent(snapshot), frame.contains(NSEvent.mouseLocation) {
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

    func check(_ app:App) {
        overlay.check()
        app.model.pointHint = "Example"
        self.owner = app
        active = UUID()
        app.stop()
        precondition(active == nil && app.model.pointHint.isEmpty && watch == nil)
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
