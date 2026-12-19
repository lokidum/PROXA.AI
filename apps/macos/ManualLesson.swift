import AppKit

@MainActor extension App {
    func requestManual(_ text:String,origin:pid_t) -> Bool {
        guard ManualRequest.parse(text) != nil, !model.practice, !model.guided, !model.recovered,
              !island.exclusive, !model.checking, island.request == nil, island.imageImport == nil,
              island.numbersID == nil, island.phase != .working else { return false }
        if model.mode == .learn && (tutor.library.attached || !tutor.readingGuide.isEmpty) {
            tutor.respond(text,owner:self,manualPID:origin)
            return true
        }
        stop()
        model.mode = .learn
        openDrive()
        tutor.respond(text,owner:self,manualPID:origin)
        return true
    }

    func searchManual() {
        guard model.mode == .learn, !model.practice, !model.guided, !model.recovered, !island.exclusive,
              island.request == nil, let query = tutor.manualQuery else { return }
        stop()
        resolveLaunch("Chrome",review:true,browser:.search(query))
    }
}
