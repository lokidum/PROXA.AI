import AppKit

@MainActor extension App {
    func cancelAgentWork(clear:Bool) {
        if agentWork != nil || clear { agentExecutor.cancel() }
        agentWork?.cancel()
        agentWork = nil
        if clear { agentLoop.followUp.clear(); agentLoop.saveOffer.clear() }
    }

    func handleAgentCommand(_ command:String) -> Bool {
        // "Show numbers" and "click 14" for the front window of another app (core/NumberOverlay.swift).
        let pageRead = ExperimentalFlags.effective(PageText.key)
        // With the key off nothing may go on being read, even if the switch was turned off a moment ago.
        if !pageRead, pageReader.active { pageReader.stop() }
        if case .numbers(let spoken)? = DefaultCommand.parse(command,numbersShowing:numberOverlay.live,pageReading:pageRead) {
            return handleNumbers(spoken,clean:NumberOverlay.isClean(command))
        }
        if let found = DefaultCommand.parse(command,pageReading:pageRead), handleSpaceCommand(found) { return true }
        var request = AgentCommand.window(command)
        var source = AgentStepSource.person
        var fixed:DefaultCommand?
        let lower = command.lowercased()
        switch FileVoice.parse(command) {
        case .find(let name)?:
            request = (.findFile,[name])
        case .open(let spokenFile)?:
            guard let name = AgentCommand.spokenName(spokenFile,among:agentExecutor.files.names),
                  let path = agentExecutor.files.path(for:name) else {
                waitForDrive()
                bubble.showRetryCue("Find the file again and use its full name")
                return true
            }
            request = (.openFile,[path])
        case .reveal?:
            request = (.revealInFinder,[])
        case nil: break
        }
        // The fixed default commands. Exact phrases only, and the executor refuses any step they do not mean.
        if request == nil, let found = DefaultCommand.parse(command,pageReading:pageRead) {
            if found == .help {
                showDefaultHelp()
                return true
            }
            if let step = found.step {
                fixed = found
                source = .spoken
                request = (step.op,step.arguments)
            }
        }
        // "Double click budget", "right click budget" and "pick two" (after a right click). The person named the
        // control themselves, so these work with every switch off. Double click always shows a card.
        var pointerSaid:PointerVoice.Request?
        var pickNumber:Int?
        if request == nil {
            if let said = PointerVoice.parse(command) {
                pointerSaid = said
                source = .spoken
                request = (said.kind == .doubleClick ? .doublePress : .secondaryPress,[])
            } else if let number = PointerVoice.pick(command), agentExecutor.pointerMac.holding?.spoken == true {
                pickNumber = number
                source = .spoken
                request = (.choose,[])
            }
        }
        let pointerFixed = pointerSaid != nil || pickNumber != nil
        #if DEBUG
        if lower.hasPrefix("run step ") {
            let suffix = String(command.dropFirst(9))
            request = AgentCommand.window(suffix) ?? developerStep(suffix)
            if request == nil {
                waitForDrive()
                bubble.showRetryCue("Unknown developer step")
                return true
            }
        }
        #endif
        guard let request else { return false }
        guard let origin = speechOrigin, let binding = speechScreen, let onset = guideOnset,
              speechScreenMatches(origin), appWorkspace.active == origin, pairAllowed else {
            // One line and one button for a missing Accessibility grant. Other causes keep their wording.
            if holdForAccessibility() { return true }
            waitForDrive()
            bubble.showRetryCue("Focus a supported window and repeat")
            return true
        }
        if fixed != nil || pointerFixed, DirectControl.isProtected(origin.bundle) {
            // Said before any snapshot is read, so a protected app is never looked into to explain the refusal.
            waitForDrive()
            spokenCue(DefaultCommand.privateApp)
            return true
        }
        // Safari is refused as before unless proxa.browser.safari is on (core/SafariWeb.swift).
        let safari = SafariWeb.on
        if fixed != nil || pointerFixed, case .refuse(let line) = SafariWeb.route(bundle:origin.bundle,enabled:safari) {
            waitForDrive()
            spokenCue(line)
            return true
        }
        if case .scroll(let kind)? = fixed, SafariWeb.scrollsByWheel(bundle:origin.bundle,enabled:safari) {
            // Web pages and apps Proxa does not read: the same wheel step as "scroll up" and "scroll down".
            pointLesson.cancel()
            clearSearchOffer()
            pendingDriveLaunch = nil
            canvaFollowUp = nil
            clearResults()
            waitForDrive()
            if kind == .top || kind == .bottom {
                // A bounded run of wheel events with the position read after each (core/ScrollEnd.swift).
                wheelScrollToEdge(kind == .top ? .top : .bottom,origin:origin)
                return true
            }
            let height = Double(speechScreen?.window.bounds.height ?? 0)
            guard let move = DefaultCommand.wheel(kind,windowHeight:height) else {
                spokenCue(DefaultCommand.noTopBottom)
                return true
            }
            if SafariWeb.isSafari(origin.bundle) {
                // Safari scrolls only on an ordinary page, checked first (core/SafariWeb.swift). Chrome is unchanged.
                let id = ticket
                Task { @MainActor [weak self] in
                    let surface = await SnapshotWeb.safariSurface(pid:origin.pid)
                    guard let self, self.ticket == id else { return }
                    if let why = SafariWeb.scrollRefusal(bundle:origin.bundle,enabled:SafariWeb.on,surface:surface) {
                        self.spokenCue(why)
                        return
                    }
                    self.wheelScroll(horizontal:move.horizontal,vertical:move.vertical,origin:origin)
                }
                return true
            }
            wheelScroll(horizontal:move.horizontal,vertical:move.vertical,origin:origin)
            return true
        }
        let spoken = resultSession.spokenList
        guard request.0 != .openResult || (spoken != nil && spoken == island.results?.id) else {
            waitForDrive()
            bubble.showRetryCue("Ask for the results again")
            return true
        }
        pointLesson.cancel()
        clearSearchOffer()
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        if request.0 != .openResult { clearResults() }
        waitForDrive()
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid:@MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return !Task.isCancelled && self.pairAllowed && self.voice.recording && self.voice.inputRunning
            }
            for _ in 0..<20 {
                if valid() { break }
                do { try await Task.sleep(for:.milliseconds(50)) } catch { return }
            }
            if case .switchTo(let name)? = fixed {
                // Say plainly why nothing happens, before reading the screen.
                let presence = await AgentApps.presence(name,origin:origin)
                guard valid() else { return }
                switch presence {
                case .notOpen(let shown)?: return self.spokenCue(DefaultCommand.notOpen(shown))
                case .front(let shown)?: return self.spokenCue(DefaultCommand.alreadyFront(shown))
                case .blocked(let why)?: return self.spokenCue(DriveSentences.switchBlocked(why))
                case nil: return self.spokenCue(DefaultCommand.noSuchApp)
                case .open?: break
                }
            }
            let viewOnly = fixed != nil && request.0 != .scroll && ScreenPrivacy.isViewOnly(request.0)
            guard valid(), let snapshot = await SnapshotReader.forAction(request.0,origin:origin,binding:binding,onset:onset,viewOnly:viewOnly),
                  valid() else {
                if !Task.isCancelled { self.bubble.showRetryCue("I couldn’t verify this window") }
                return
            }
            var step:AgentStep
            if pointerFixed {
                // Bind the control first (by its live name, or the menu held), then build the step with its index.
                if pointerSaid?.kind == .rightClick, let why = AgentPointer.appRefusal(.secondaryPress,bundle:snapshot.bundle) {
                    return self.spokenCue(why)
                }
                let names = AgentPointerMac.liveNames(in:snapshot,origin:origin,onset:onset)
                switch PointerVoice.plan(command,in:snapshot,names:names,hold:self.agentExecutor.pointerMac.holding) {
                case .none: return self.spokenCue(PointerVoice.pickLost)
                case .say(let text): return self.spokenCue(text)
                case .step(let bound): step = bound
                }
            } else {
                guard let bound = try? AgentStep.local(request.0,request.1,in:snapshot) else {
                    if !Task.isCancelled { self.bubble.showRetryCue("I couldn’t verify this window") }
                    return
                }
                step = bound
            }
            if request.0 == .scroll, fixed != nil {
                // The one focused or only native scroll area, or nothing. Web pages have none to bind.
                // The edge aliases alone also use the real pointer to pick among several areas (core/AgentReach.swift).
                let edge = DefaultCommand.isEdgeAlias(command)
                var tip:CGPoint?
                if edge, self.model.pointerVisible, let top = NSScreen.screens.first?.frame.maxY {
                    tip = CGPoint(x:self.pointerPoint.x,y:top-self.pointerPoint.y)
                }
                guard let bound = AgentReach.bindScroll(step,in:snapshot,edge:edge,pointer:tip) else {
                    let several = snapshot.elements.filter { $0.role == .scrollArea && $0.source == .ax }.count > 1
                    return self.spokenCue(edge && several ? ScrollEnd.askWhich : DefaultCommand.noScrollArea)
                }
                step = bound
            }
            let outcome = await AgentSearch.$spokenList.withValue(spoken) {
                await AgentPointerMac.$spokenName.withValue(pointerSaid?.name) {
                    await self.agentExecutor.perform(step,screen:snapshot,origin:origin,binding:binding,
                                                     onset:onset,app:self,authorised:valid,source:source)
                }
            }
            guard valid(), outcome != .cancelled else { return }
            var said = outcome.message
            if outcome == .refused, let why = self.agentExecutor.refusal { said = why }
            if case .readPage? = fixed, case .verified = outcome {
                // The page is being spoken and captioned. Announce only the fixed intro: no start of the text, and no
                // bubble that would replace the caption.
                self.report(PageText.introOnly(said))
            } else if fixed != nil || pointerFixed { self.spokenCue(said) } else { self.bubble.showRetryCue(said) }
        }
        return true
    }

    /// A short result for a fixed default command: shown, made the status line and announced for VoiceOver at the
    /// end of the turn, before "Ready" (core/CueTurn.swift). Never logged.
    func spokenCue(_ text:String) {
        bubble.showRetryCue(text,duration:.seconds(4),told:.status)
    }

    /// "Help" and "what can I say": the short list, generated from the same tables as the parser. It is shown
    /// and announced, not spoken aloud, because Drive keeps the microphone open and must not hear itself.
    private func showDefaultHelp() {
        waitForDrive()
        let help = DefaultCommand.shortHelp(pageReading:ExperimentalFlags.effective(PageText.key))
        bubble.showRetryCue(help,duration:.seconds(10),told:.status)
    }

    #if DEBUG
    func checkDeveloperSteps() {
        precondition(developerStep("search web coastal walks")?.0 == .searchWeb)
        precondition(developerStep("open result 2")?.1.first as? Int == 2)
        precondition(developerStep("open result Coastal Walks")?.1.first as? String == "Coastal Walks")
        precondition(developerStep("switch to Google Chrome")?.1.first as? String == "Google Chrome")
        precondition(developerStep("menu View then Show Sidebar")?.1.first as? [String] == ["View","Show Sidebar"])
        precondition(developerStep("choose window 2")?.1.first as? Int == 2)
        precondition(developerStep("type 3 My Draft.")?.1.last as? String == "My Draft.")
        precondition(developerStep("wait Save As 4")?.1.first as? String == "Save As")
        precondition(developerStep("shell whoami") == nil)
    }

    private func developerStep(_ text:String) -> (AgentStep.Op,[Any])? {
        let aliases:[String:AgentStep.Op] = [
            "close window":.closeWindow,"next window":.nextWindow,"choose window":.chooseWindow,"switch to":.switchTo,"list apps":.listApps,
            "find file":.findFile,"open file":.openFile,"reveal in finder":.revealInFinder,
            "search web":.searchWeb,"find in app":.findInApp,"open result":.openResult,
            "describe screen":.describeScreen,"full screen":.fullScreen,"move to display":.moveToDisplay,
            "resize window":.resizeWindow,"move window":.moveWindow,"zoom window":.zoomWindow
        ]
        if text.lowercased().hasPrefix("type ") {
            let parts = text.split(separator:" ",maxSplits:2)
            guard parts.count == 3, let index = Int(parts[1]) else { return nil }
            return (.type,[index,String(parts[2])])
        }
        var input = text.trimmingCharacters(in:CharacterSet(charactersIn:".!?"))
        for (prefix,op) in aliases where input.lowercased() == prefix || input.lowercased().hasPrefix(prefix+" ") {
            input = op.rawValue + String(input.dropFirst(prefix.count))
            break
        }
        let parts = input.split(separator:" ",maxSplits:1)
        guard let name = parts.first,
              let op = AgentStep.Op.allCases.first(where:{ $0.rawValue.lowercased() == name.lowercased() })
        else { return nil }
        guard parts.count == 2 else { return (op,[]) }
        let tail = String(parts[1])
        switch op {
        case .openResult where Int(tail) == nil: return (op,[tail])
        case .wait:
            guard let separator = tail.lastIndex(of:" "),let seconds = Int(tail[tail.index(after:separator)...]) else { return nil }
            let label = String(tail[..<separator])
            if let index = Int(label) { return (op,[index,seconds]) }
            return (op,[label,seconds])
        case .menu: return (op,[tail.lowercased().components(separatedBy:" then ").map { $0.trimmingCharacters(in:.whitespaces).capitalized }])
        case .open,.quit,.hide,.switchTo,.findFile,.openFile,.findInApp,.searchWeb: return (op,[tail])
        default:
            return (op,tail.split(separator:" ").map { word -> Any in
                if let number = Int(word) { return number }
                return String(word).lowercased()
            })
        }
    }
    #endif
}
