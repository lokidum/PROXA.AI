import AppKit

@MainActor extension App {
    func cancelAgentWork(clear:Bool) {
        if agentWork != nil || clear { agentExecutor.cancel() }
        agentWork?.cancel()
        agentWork = nil
        if clear { agentLoop.followUp.clear(); agentLoop.saveOffer.clear() }
    }

    func handleAgentCommand(_ command:String) -> Bool {
        var request = AgentCommand.window(command)
        let lower = command.lowercased()
        if lower.hasPrefix("find file ") {
            request = (.findFile,[String(command.dropFirst(10))])
        } else if lower.hasPrefix("open found file ") {
            guard let name = AgentCommand.spokenName(String(command.dropFirst(16)),among:agentExecutor.files.names),
                  let path = agentExecutor.files.path(for:name) else {
                waitForDrive()
                bubble.showRetryCue("Find the file again and use its full name")
                return true
            }
            request = (.openFile,[path])
        } else if Command.normal(command) == "reveal found file" { request = (.revealInFinder,[]) }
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
            guard valid(), let snapshot = await SnapshotReader.forAction(request.0,origin:origin,binding:binding,onset:onset),
                  valid(), let step = try? AgentStep.local(request.0,request.1,in:snapshot) else {
                if !Task.isCancelled { self.bubble.showRetryCue("I couldn’t verify this window") }
                return
            }
            let outcome = await AgentSearch.$spokenList.withValue(spoken) {
                await self.agentExecutor.perform(step,screen:snapshot,origin:origin,binding:binding,
                                                          onset:onset,app:self,authorised:valid)
            }
            guard valid(), outcome != .cancelled else { return }
            self.bubble.showRetryCue(outcome.message)
        }
        return true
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
