import Foundation

/// Which apps Proxa may look into, and which steps change nothing and so may act in the apps it will not look into.
/// Mail, Messages, Notes, Calendar and similar apps show private text in their controls, so reading them stays
/// refused. A step that only changes the view or the front app (no read, no typing, no press) may still run there.
enum ScreenPrivacy {
    /// A bundle identifier containing one of these words is not read. This is the list `LearningScreen.allowed` has always used.
    static let privateWords = ["mail", "messages", "ichat", "facetime", "contacts", "addressbook", "calendar", "ical",
                               "whatsapp", "telegram", "signal", "slack", "teams", "zoom", "proton", "health", "finance",
                               "authenticator", "vault", "keeper", "notes", "journal"]

    /// Mail and calendar clients whose bundle names carry none of the words above. Matched by prefix, because
    /// some of them number their versions (Fantastical 2, BusyCal 3, Airmail 2).
    static let privateBundlePrefixes = [
        "com.microsoft.outlook", "com.readdle.smartemail", "it.bloop.airmail", "com.mimestream",
        "com.flexibits.fantastical", "com.busymac.busycal", "org.mozilla.thunderbird", "com.superhuman",
        "io.canarymail"
    ]

    static func listed(_ bundle: String) -> Bool {
        let key = bundle.lowercased()
        return privateWords.contains(where: key.contains) || privateBundlePrefixes.contains(where: key.hasPrefix)
    }

    /// Protected apps (password managers, terminals, settings) are refused for everything, always.
    /// A listed app is refused too, unless the step is view only.
    static func permits(bundle: String, viewOnly: Bool) -> Bool {
        if DirectControl.isProtected(bundle) { return false }
        return viewOnly || !listed(bundle)
    }

    /// Steps that change nothing in a document and send nothing: scroll, zoom, switch app, minimise, full screen.
    /// A menu or shortcut step counts only when it is exactly one of the zoom routes. Everything else, including
    /// press, type, close window and every other menu item, is not view only.
    static func isViewOnly(_ op: AgentStep.Op, zoomRoute: Bool = false) -> Bool {
        switch op {
        case .scroll, .zoom, .switchTo, .minimise, .fullScreen: return true
        case .menu, .key: return zoomRoute
        default: return false
        }
    }
}
