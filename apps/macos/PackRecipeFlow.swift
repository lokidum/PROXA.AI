import AppKit
import Carbon

/// Running a pack recipe through the agent executor. Every step is bound by role and exact label to one control
/// on a fresh snapshot (core/PackRecipe.swift), goes through `AgentExecutor.perform` as a never-grounded
/// `.recipe` step (so it gets a review card and is verified like any other step), and ends the run on the first
/// step that cannot be bound, is refused or is not verified. Stop ends it at once. The risk of each step is decided
/// by the executor, never by the file.
@MainActor enum PackRecipeFlow {
    static let editorKey = "proxa.legacy.editor"
    static let busy = "I am already doing something. Say Proxa stop first, then ask again."
    static let notNow = "Finish or answer what is on screen first, then ask again."
    static let cannotStart = "I can’t run that recipe here. The app in front has to be the one I am listening to, with no password field showing."

    /// The gates every recipe run needs, on top of the legacy key being off for the phrase's flow.
    static var gates:Bool { AgentLoop.enabled && AgentWideMac.enabled }

    /// The bundled pack that owns the Chrome page in front, when the built in code for its flow is off and Move and
    /// resize objects is on. Nil otherwise, so a phrase falls back to what it did before. The page host is the one the
    /// bound page named when the phrase was heard.
    static func webPack(origin:AppIdentity?,pageHost:String?) -> AppPack? {
        guard let origin, origin.bundle == PackWeb.browser, let pageHost,
              let pack = PackWeb.trustedPack(bundle:origin.bundle,host:pageHost,in:AppPacks.trusted),
              let key = PackWeb.legacyKey(for:pack), !ExperimentalFlags.legacyOn(key),
              ExperimentalFlags.effective(PackWeb.objectsKey) else { return nil }
        return pack
    }

    /// A timed-out card ends the run like a cancel, after saying so (never "Stopped").
    private static func outcome(_ result:AgentExecutor.Result,app:App) -> AgentOutcome {
        if result == .timedOut || result == .declined { app.bubble.showRetryCue(result.message,duration:.seconds(4)) }
        // A late approval that found the screen changed, or a step that had to be answered sooner, says why.
        if result == .refused, let why = ReRead.told(app.agentExecutor.refusal) { app.bubble.showRetryCue(why,duration:.seconds(4)) }
        return result.outcome ?? .cancelled
    }

    /// The focus moves into a dialog when the page opens one, so a dialog step reads the focus again. The new one must
    /// be on the same page: the same window, the same web area and the same address stamp as the run's own. Nil
    /// otherwise, and the step then stops the run as not found.
    static func dialogOnset(_ origin:AppIdentity,from first:GuideOnset) -> GuideOnset? {
        // Gate, not confirmed: a Canva recipe reads the page through `SnapshotWeb.read`, which proceeds on the shared
        // gate, so the stamp only has to prove the same page.
        guard let area = first.focus.area, let stamp = first.pageStamp,
              let now = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(16))),
              now.pid == first.pid, now.focus.window == first.focus.window, now.focus.area == area,
              now.pageStamp == stamp else { return nil }
        return now
    }

    /// A dialog step's page. The step before it usually opened the dialog, so this waits, up to
    /// `PackWebDialog.settleWait`, for the page to settle, using the same change watch as the agent's waits (a quiet
    /// interval after a change, or a bounded resample when the page sends nothing). Each try takes a fresh focus record
    /// on the same page (`dialogOnset`) and a dialog read. Nil when the time runs out, the run is no longer valid or
    /// Stop arrives. It never sleeps on the main thread.
    static func dialogPage(_ op:AgentStep.Op,origin:AppIdentity,binding:ScreenBinding,first:GuideOnset,
                           valid:@escaping @MainActor () -> Bool) async -> (onset:GuideOnset,screen:ScreenSnapshot)? {
        let deadline = ContinuousClock.now.advanced(by:PackWebDialog.settleWait)
        let watch = SnapshotWatch()
        defer { watch.stop() }
        var settled = true
        // A host that sends no changes still gets the bounded resample below.
        _ = watch.start(first,invalidate:{},onSettled:{ settled = true })
        while ContinuousClock.now < deadline {
            guard valid(), !Task.isCancelled else { return nil }
            if settled {
                settled = false
                if let moved = dialogOnset(origin,from:first),
                   let screen = await SnapshotReader.forAction(op,origin:origin,binding:binding,onset:moved,webDialog:true) {
                    guard valid(), !Task.isCancelled else { return nil }
                    return (moved,screen)
                }
            }
            let until = min(deadline,ContinuousClock.now.advanced(by:.milliseconds(250)))
            while !settled, ContinuousClock.now < until {
                guard valid() else { return nil }
                do { try await Task.sleep(until:min(until,ContinuousClock.now.advanced(by:.milliseconds(50))),clock:.continuous) }
                catch { return nil }
            }
            settled = true
        }
        return nil
    }

    static func run(_ recipe:AppPack.TypedRecipe,pack:AppPack,slots:[String:String],origin:AppIdentity,
                    binding:ScreenBinding,onset first:GuideOnset,app:App,bundledOnly:Bool,valid:@escaping @MainActor () -> Bool) async {
        // The focus the run checks. It changes only for a dialog step of a bundled web pack, and only to one on the same page.
        var onset = first
        let live:@MainActor () -> Bool = {
            valid() && app.agentLoopAllowed && gates && !Task.isCancelled && !IsSecureEventInputEnabled() &&
                !DirectControl.isProtected(origin.bundle) && MacWorkspace().active == origin &&
                binding.isCurrent(for:origin.pid) && onset.current(origin)
        }
        guard live(), var run = PackRecipeRun(recipe,slots:slots,hosts:pack.hosts) else { return }
        // The pack must still be the one that owns this app, on the table in use now.
        // An editor's recipes are matched by its pinned identity, because Premiere's bundle id carries a version.
        let editorPack = EditorTransport.editor(bundle:origin.bundle).flatMap(PackRoutes.editorPackID)
        // A bundled pack for a web site (Canva) has no bundle ids: it owns a Chrome page, which each step checks again.
        let webSite = bundledOnly && origin.bundle == PackWeb.browser && pack.hosts.contains(where:PackWeb.hostTrusted)
        guard pack.bundles.contains(origin.bundle) || (editorPack != nil && editorPack == pack.id) || webSite else { return }
        // Same id is not enough: the pack must be exactly the one in the table now, and for a phrase it must be the
        // bundled one, never a person's file that shares the id.
        let table = bundledOnly ? AppPacks.trusted : AppPacks.current
        guard let id = pack.id, table.pack(id:id) == pack else { return }
        let until = ContinuousClock.now + AgentBudget.wallClock
        // The card names where the recipe came from: the app's notes only for a bundled, trusted pack.
        let bundled = PackRecipeRun.bundled(recipe,pack:pack,trusted:AppPacks.trusted)
        while true {
            // A dialog step of a bundled web pack, on that pack's own page: read the focus again before the gate.
            var expectsDialog = false
            var dialogScreen:ScreenSnapshot?
            if case .step(let next) = run.next, recipe.steps.indices.contains(next), recipe.steps[next].dialog == true {
                expectsDialog = true
                guard valid() else { run.cancel(); continue }
                guard webSite, let op = AgentStep.Op(rawValue:recipe.steps[next].op),
                      let found = await dialogPage(op,origin:origin,binding:binding,first:first,valid:valid) else {
                    if valid() { run.unbound() } else { run.cancel() }
                    continue
                }
                onset = found.onset
                dialogScreen = found.screen
            } else {
                // Every other step checks the run's own focus record, never one a dialog step took.
                onset = first
            }
            switch run.action(live:live(),timedOut:ContinuousClock.now >= until) {
            case .end(let message):
                if let message, valid() { app.bubble.showRetryCue(message,duration:.seconds(4)) }
                return
            case .perform(let index):
                let stored = recipe.steps[index]
                var read = dialogScreen
                if !expectsDialog, let op = AgentStep.Op(rawValue:stored.op) {
                    read = await SnapshotReader.forAction(op,origin:origin,binding:binding,onset:onset)
                }
                guard expectsDialog == (stored.dialog == true), let screen = read, live() else {
                    if live() { run.unbound() } else { run.cancel() }
                    continue
                }
                // A web control is reachable only on the page the bundled pack that runs now owns (core/PackWeb.swift).
                var owner:AppPack?
                if webSite, let found = PackWeb.trustedPack(bundle:origin.bundle,host:screen.host,in:AppPacks.trusted), found == pack { owner = found }
                // A dialog step needs every rule of core/PackWebDialog.swift on the page it read, or it binds nothing.
                if expectsDialog,
                   !PackWebDialog.mayRead(stored,pack:owner,bundle:origin.bundle,host:screen.host,in:AppPacks.trusted) {
                    run.unbound()
                    continue
                }
                guard case .step(let step) = PackRecipeBind.step(stored,in:screen,slots:slots,web:owner) else { run.unbound(); continue }
                let result = await app.agentExecutor.perform(step,screen:screen,origin:origin,binding:binding,onset:onset,
                                                             app:app,authorised:live,
                                                             source:.recipe(until:until,web:owner,dialog:expectsDialog,bundled:bundled))
                run.performed(outcome(result,app:app))
            }
        }
    }
}

@MainActor extension App {
    /// "Proxa, reload packs".
    func reloadPacks() {
        pointLesson.cancel()
        clearResults()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        waitForDrive()
        Task { @MainActor [weak self] in
            let line = await PackStore.reload()
            self?.bubble.showRetryCue(line,duration:.seconds(4))
        }
    }

    /// An editor transport phrase, run from the app's notes when the legacy editor key is off, the agent and the
    /// wider actions are on and the notes have a recipe for this app and phrase. Returns false when it does not
    /// apply, so the built in code handles the phrase exactly as before.
    func startEditorRecipe(_ action:EditorTransport) -> Bool {
        // Same gate as the old path (never cover an approval, a pause or another request), and only bundled notes.
        guard !ExperimentalFlags.legacyOn(PackRecipeFlow.editorKey), PackRecipeFlow.gates, model.mode == .selfDrive,
              recipeMayStart,
              let origin = editorSession.origin, let editor = EditorTransport.editor(bundle:origin.bundle),
              let found = PackRoutes.recipe(action,editor:editor,in:AppPacks.trusted) else { return false }
        return startRecipe(found.recipe,pack:found.pack,slots:[:],requiresEditorInstall:true)
    }

    /// "Proxa, run recipe <name>": a recipe of the front app's pack that needs no words from the person.
    func startNamedRecipe(_ name:String,pageHost:String? = nil) -> Bool {
        // A bundled pack for the web page in Chrome, only with the built in code for that flow off. With it on the
        // front app's own notes are used exactly as before.
        let web = PackRecipeFlow.webPack(origin:speechOrigin,pageHost:pageHost)
        guard PackRecipeFlow.gates, let origin = speechOrigin,
              let pack = web ?? AppPacks.current.pack(bundle:origin.bundle,host:nil),
              let recipe = PackRoutes.named(name,in:pack) else {
            waitForDrive()
            bubble.showRetryCue("I only run recipes from the notes of the app in front, with the Agent and Wider actions on")
            return true
        }
        if let why = recipeRefusal(requiresEditorInstall:false) {
            waitForDrive()
            bubble.showRetryCue(why)
            return true
        }
        guard startRecipe(recipe,pack:pack,slots:[:],requiresEditorInstall:false,bundledOnly:web != nil) else {
            waitForDrive()
            bubble.showRetryCue(PackRecipeFlow.cannotStart)
            return true
        }
        return true
    }

    /// Why a recipe cannot start right now, in a plain sentence, or nil when it may.
    private func recipeRefusal(requiresEditorInstall:Bool) -> String? {
        if agentWork != nil { return PackRecipeFlow.busy }
        if !recipeMayStart { return PackRecipeFlow.notNow }
        return nil
    }

    /// A Canva control phrase run from the app's notes, when the built in Canva code is off, Move and resize objects
    /// is on and a Canva page is bound. Returns false when it does not apply, so the built in code handles the phrase
    /// exactly as before (which it always does with the legacy key on, the default).
    func startCanvaRecipe(_ action:CanvaControl) -> Bool {
        let host = editorSession.origin?.bundle == PackWeb.browser ? editorSession.binding.flatMap { BrowserManual.host($0.address) } : nil
        guard PackRecipeFlow.gates, model.mode == .selfDrive, recipeMayStart,
              let pack = PackRecipeFlow.webPack(origin:editorSession.origin,pageHost:host), pack.id == "canva",
              let found = PackRoutes.recipe(action,in:AppPacks.trusted), found.pack == pack else { return false }
        return startRecipe(found.recipe,pack:pack,slots:[:],requiresEditorInstall:false,bundledOnly:true)
    }

    private func startRecipe(_ recipe:AppPack.TypedRecipe,pack:AppPack,slots:[String:String],requiresEditorInstall:Bool,
                             bundledOnly:Bool? = nil) -> Bool {
        let editorOrigin = editorSession.origin
        guard agentWork == nil, recipeMayStart, agentLoopAllowed, let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed, origin.pid == voiceTarget,
              !DirectControl.isProtected(origin.bundle), !IsSecureEventInputEnabled(),
              !requiresEditorInstall || (editorOrigin == origin && EditorControls.installIsGenuine(origin)) else { return false }
        editorSession.cancel()
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        clearResults()
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid:@MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.agentLoopAllowed && self.voice.recording && self.voice.inputRunning
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
            guard valid() else { return }
            await PackRecipeFlow.run(recipe,pack:pack,slots:slots,origin:origin,binding:binding,onset:onset,app:self,
                                     bundledOnly:bundledOnly ?? requiresEditorInstall,valid:valid)
        }
        return true
    }
}
