import AppKit

@MainActor extension App {
    /// Only an explicit app name may launch anything. A general editing goal
    /// lists choices, even when a single signed editor is installed.
    func routeEditor(_ text:String) -> Bool {
        guard let request = EditorApp.request(text), !model.mode.teaching, !model.practice,
              !model.guided, !model.recovered, !model.checking, !island.exclusive,
              island.request == nil, island.imageImport == nil, island.numbersID == nil,
              !pointerDriver.active, !voice.active, island.phase != .working else { return false }
        model.editorPrompt = ""
        pendingDriveLaunch = nil
        canvaFollowUp = nil
        driveTask?.cancel()
        ticket = UUID()
        resetIsland()
        desktop.cancel()
        switch request {
        case .open(let editor):
            if model.continuous { executeNavigation(.launch(editor.rawValue)) }
            else { resolveLaunch(editor.rawValue,review:true) }
        case .choose:
            let session = ticket
            present(.thinking)
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let choices = EditorApp.allCases.filter { LaunchTarget.resolve($0.rawValue) != nil }.map(\.rawValue)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.ticket == session, self.island.phase == .thinking else { return }
                    let opening = self.model.continuous && self.model.requireWake ? "Proxa, open " : "Open "
                    let prompt = choices.isEmpty ? "No verified video editor found" :
                        "Try " + choices.map { "“" + opening + $0 + "”" }.formatted(.list(type:.or))
                    if self.model.continuous { self.model.editorPrompt = prompt }
                    self.report(prompt)
                    if self.model.continuous { self.finish(prompt) }
                    else { self.present(.idle,page:.console) }
                }
            }
        }
        return true
    }
}
