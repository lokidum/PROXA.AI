import Foundation

/// The order Stop ends things in, with one seam that records it. Listening and the agent end first (nothing new
/// starts and no step can land), then menus Proxa opened are closed (which asks another app and can wait on it),
/// and the updater is told last (a download or a mount is the least urgent thing Stop ends). The app calls the
/// three phases from its Stop path with the real work as closures; a check calls them with closures that record.
/// Names only are kept, never text from the screen or from speech.
final class StopSequence {
    enum Step: String, Equatable { case voiceCancel, agentHalt, closeMenus, updaterStop }

    private(set) var order: [Step] = []
    /// Phases called out of order or twice in one Stop. Zero in a correct app.
    private(set) var violations = 0

    /// Begins a Stop: listening, then the agent. Neither waits on another app.
    func urgent(voiceCancel: () -> Void, agentHalt: () -> Void) {
        order = []
        voiceCancel()
        order.append(.voiceCancel)
        agentHalt()
        order.append(.agentHalt)
    }

    /// Closes any menu Proxa opened. Only after listening and the agent have ended.
    func menus(_ close: () -> Void) {
        if order != [.voiceCancel, .agentHalt] { violations += 1 }
        close()
        order.append(.closeMenus)
    }

    /// Tells the updater, last.
    func updater(_ stop: () -> Void) {
        if order != [.voiceCancel, .agentHalt, .closeMenus] { violations += 1 }
        stop()
        order.append(.updaterStop)
    }
}
