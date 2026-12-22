import Foundation

/// When the agent may press a control inside a web page for a step of a bundled app's notes. Today that is one
/// site, Canva in Chrome. Every decision here is a value: nothing reads the screen, acts, or turns pack text
/// into authority. The native code reads the live facts and asks, and a pack file can neither add a host, nor
/// name a label that is not on the closed list below, nor lower the review a step gets.
///
/// The rules, in the order they are applied:
/// 1. Chrome only, a web page element only, and a page host that a bundled (trusted) pack names and that is on
///    Swift's own list (`trustedHosts`). A person's own pack file is never consulted.
/// 2. `proxa.canvas.objects` is on (it needs the Agent and Wider actions), and the legacy key for that pack's
///    flow is off. With either wrong the built in code runs, as it always did.
/// 3. The window is known to be an ordinary one. A private signal refuses, and so does a window that could not
///    be judged ("unknown means refuse").
/// 4. The control is enabled, is a kind a pack may press, has a plain name, and is not sensitive.
/// 5. The step is always reviewed. A label that names a consequential action (download, share, publish, delete,
///    buy and the rest) says so on the card, with the control's live name.
enum PackWeb {
    static let objectsKey = "proxa.canvas.objects"
    static let browser = "com.google.Chrome"

    /// Sites whose bundled notes may act on a web page. A pack file cannot add to this list.
    /// An exact list, not a suffix match: a subdomain such as user.canva.com can serve a person's own content, so it
    /// is never trusted. A pack file cannot add to it.
    static let trustedHosts: [String] = ["canva.com", "www.canva.com"]

    /// The legacy key of each pack's fixed flow. The pack route runs only with that key off.
    static let legacyKeys: [String: String] = ["canva": "proxa.legacy.canva"]

    /// Labels that read as risky (so a pack file is normally refused for naming them) but that a bundled pack for a
    /// trusted site may name, because the step is always reviewed and its card carries the live label.
    static let vettedLabels: Set<String> = ["share", "download"]

    /// Words that put the warning on the card, whatever the pack says.
    static let consequentialWords: Set<String> = ["download", "share", "publish", "delete", "buy", "send", "post",
                                                  "pay", "order", "remove", "upload", "export", "invite", "subscribe",
                                                  "upgrade", "trial", "pro", "public", "leave"]

    /// Two word phrases that do the same.
    static let consequentialPhrases: [String] = ["copy link"]

    /// True when the text names one of those words or phrases. A person's file may not name any of them for a
    /// control (core/PackFile.swift), so only the notes that ship with Proxa can.
    static func namesConsequentialWord(_ text: String) -> Bool {
        let folded = PackText.normalised(text)
        let words = folded.split(separator: " ").map(String.init)
        return words.contains { consequentialWords.contains($0) } || consequentialPhrases.contains { folded.contains($0) }
    }

    /// Words that mean a press saves a file to the Mac, so the card says so.
    static func savesFile(_ text: String) -> Bool {
        let words = PackText.normalised(text).split(separator: " ").map(String.init)
        return words.contains("download") || words.contains("export")
    }

    static let off = "Pack steps on a web page are off. Turn on Move and resize objects, and turn off the built in Canva code, in Settings."
    static let notTrusted = "I only act on a web page when the notes that ship with Proxa name that site."
    static let privateOrUnknown = "I do not act in private browser windows, or in a window I cannot confirm is an ordinary one."
    static let notThatControl = "I don’t press that kind of control on a web page from the app’s notes."
    static let unnamed = "I can’t read a safe name for that control, so I left it."

    enum Privacy: Equatable, Sendable {
        case ordinary, privateWindow, unknown
    }

    enum Decision: Equatable, Sendable {
        case refuse(String)
        /// Always a card. `consequential` adds the warning line.
        case review(consequential: Bool)
        var allowed: Bool {
            if case .refuse = self { return false }
            return true
        }
        var reason: String? {
            if case .refuse(let why) = self { return why }
            return nil
        }
    }

    /// What native code read live about one web control and its window.
    struct Facts: Equatable, Sendable {
        var bundle: String
        var host: String?
        var source: ScreenSnapshot.Source
        var role: ScreenSnapshot.Role
        var enabled: Bool
        var label: String
        var objectsOn: Bool
        /// The legacy key for this pack's flow is on. Nil when the pack has none.
        var legacyOn: Bool?
        var privacy: Privacy
        var secureInput: Bool = false
    }

    /// A host as the snapshot reads it: ASCII letters, digits, dots and hyphens, with at most a numeric port. Anything
    /// else (a space, a hidden character, a wide or look-alike letter, a path, a user name) is not a host at all.
    static func asciiHost(_ raw: String) -> Bool {
        guard (1...253).contains(raw.utf8.count) else { return false }
        let name = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard name.count <= 2, name.allSatisfy({ !$0.isEmpty }) else { return false }
        if name.count == 2, !name[1].utf8.allSatisfy({ (48...57).contains($0) }) { return false }
        // One trailing dot is the root of a name and is allowed. Every part must then be a real label: not empty, at
        // most 63 bytes, letters, digits and hyphens, and no hyphen at either end (so .canva.com, ..canva.com and
        // -.canva.com are not hosts).
        var text = String(name[0])
        if text.hasSuffix(".") { text.removeLast() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return false }
        return parts.allSatisfy { part in
            guard (1...63).contains(part.utf8.count), part.first != "-", part.last != "-" else { return false }
            return part.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 65 && $0 <= 90) || ($0 >= 48 && $0 <= 57) || $0 == 45 }
        }
    }

    static func hostTrusted(_ raw: String) -> Bool {
        guard asciiHost(raw) else { return false }
        let host = PackText.host(raw)
        return trustedHosts.contains(host)
    }

    /// The bundled pack that owns this page, from the trusted table only. Nil unless the browser is Chrome, the host
    /// is on Swift's list, and a valid bundled pack with an id names that host.
    static func trustedPack(bundle: String, host: String?, in trusted: AppPacks) -> AppPack? {
        guard bundle.lowercased() == browser.lowercased(), let host, hostTrusted(host),
              let pack = trusted.pack(bundle: nil, host: host), pack.isValid, pack.id != nil,
              pack.hosts.contains(where: hostTrusted) else { return nil }
        return pack
    }

    /// True when this pack names a trusted site and this page (Chrome, that site or a subdomain of it) is one of them.
    /// Used where a step is bound, so a pack handed in for the wrong page binds nothing.
    static func owns(_ pack: AppPack, bundle: String, host: String?) -> Bool {
        guard bundle.lowercased() == browser.lowercased(), let host, hostTrusted(host) else { return false }
        let page = PackText.host(host)
        return pack.hosts.contains { value in
            let own = PackText.host(value)
            return hostTrusted(own) && (page == own || page == "www." + own)
        }
    }

    /// The legacy key that guards this pack's flow, or nil.
    static func legacyKey(for pack: AppPack) -> String? { pack.id.flatMap { legacyKeys[$0] } }

    /// True for a label a bundled pack for a trusted site may name although it reads as risky. Used when a file is
    /// checked. `hosts` are the pack's own hosts, so a file for any other site never gains this.
    static func vetted(label: String, hosts: [String]) -> Bool {
        guard hosts.contains(where: hostTrusted) else { return false }
        // The whole label, and nothing else: no extra word, no punctuation, no look-alike letter.
        let folded = label.lowercased()
        return vettedLabels.contains(folded) && PackText.normalised(label) == folded
    }

    /// Wording that names a consequential action, for the warning on the card.
    static func consequentialLabel(_ text: String) -> Bool {
        namesConsequentialWord(text) || AgentWide.consequentialWording(text)
    }

    /// The one decision for a press of a web control from a bundled pack's recipe.
    static func press(_ facts: Facts, in trusted: AppPacks) -> Decision {
        guard facts.source == .web, !facts.secureInput,
              let pack = trustedPack(bundle: facts.bundle, host: facts.host, in: trusted) else { return .refuse(notTrusted) }
        guard facts.objectsOn else { return .refuse(off) }
        if legacyKey(for: pack) != nil {
            guard facts.legacyOn == false else { return .refuse(off) }
        }
        guard facts.privacy == .ordinary else { return .refuse(privateOrUnknown) }
        guard facts.enabled, PackPolicy.pressRoles.contains(facts.role.rawValue) else { return .refuse(notThatControl) }
        guard !facts.label.isEmpty, AgentPlan.clean(facts.label, limit: 96) == facts.label else { return .refuse(unnamed) }
        guard RiskTier.label(facts.label) != .blocked, !AgentWide.sensitive(facts.label) else { return .refuse(notThatControl) }
        // Every step of a pack on a web page carries the warning, whatever the label says.
        return .review(consequential: true)
    }
}
