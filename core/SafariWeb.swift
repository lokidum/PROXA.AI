import Foundation

/// Read-only Accessibility values, so the Safari and web field decisions can be tested on fixture trees. Native code
/// adapts the live tree to this. Nothing here presses, writes or keeps a value after the decision.
protocol WebAXReading {
    associatedtype Node: Hashable
    func string(_ node: Node, _ key: String) -> String?
    /// Nil when the element does not publish the attribute at all, which is never the same as false.
    func bool(_ node: Node, _ key: String) -> Bool?
    func parent(_ node: Node) -> Node?
    func children(_ node: Node) -> [Node]
    /// Every child, or nil when they could not all be listed. The private-window check needs a complete list.
    func allChildren(_ node: Node) -> [Node]?
    /// Up to `limit` children. A cut list is not a failure here.
    func someChildren(_ node: Node, limit: Int) -> [Node]
    /// A read failed or timed out somewhere since this reading began.
    var failed: Bool { get }
}

extension WebAXReading {
    /// Fixtures list every child and never fail.
    func allChildren(_ node: Node) -> [Node]? { children(node) }
    func someChildren(_ node: Node, limit: Int) -> [Node] { Array(children(node).prefix(limit)) }
    var failed: Bool { false }
}

/// Whether a browser window is ordinary, by the layered rule in core/PrivateWindow.swift: any private signal is
/// private, and ordinary needs an explicit false flag and Safari's toolbar address field together and a complete
/// read. One explicit false flag alone is no longer enough, the Tab Group picker only ever says private, and
/// page-authored text never counts. Dictation insert (apps/macos/Desktop.swift) and the drag scene use this rule.
/// The web readers' page stamp uses `PrivateWindow.stamp` instead, which also passes Chrome and Brave on the shared gate.
enum BrowserPrivacy: Equatable, Sendable {
    case normal, privateWindow, unknown

    static func from(_ signal: PrivateWindow.Signal) -> BrowserPrivacy {
        switch signal {
        case .notPrivate: return .normal
        case .privateWindow: return .privateWindow
        case .unknown: return .unknown
        }
    }

    /// `language` is the Safari language folder for the app (`PrivateWindow.safariLanguage`), or nil when unknown.
    static func of<T: WebAXReading>(_ tree: T, window: T.Node, bundle: String?, language: String?) -> BrowserPrivacy {
        from(PrivateWindow.verdict(tree, window: window, bundle: bundle, language: language).signal)
    }
}

/// Safari through Accessibility only, behind `proxa.browser.safari` (off by default). With the key off every
/// decision here returns exactly what the build did before: Safari is refused with `DefaultCommand.safariRefusal`.
/// With it on, Safari takes the same routes, switches and review cards as Chrome, and the Safari surfaces below are
/// never read or pressed. Nothing here sends an Apple Event, runs a script or reads page text.
enum SafariWeb {
    static let key = "proxa.browser.safari"
    static let bundle = "com.apple.Safari"
    static let path = "/Applications/Safari.app"
    static let chromeBundle = "com.google.Chrome"
    static let chromePath = "/Applications/Google Chrome.app"

    static func isSafari(_ bundle: String?) -> Bool { bundle?.lowercased() == "com.apple.safari" }
    static func isChrome(_ bundle: String?) -> Bool { bundle?.lowercased() == "com.google.chrome" }

    /// The switch, read from the flag table each time and never carried in from a caller's state.
    static var on: Bool { ExperimentalFlags.effective(key) }

    /// Browsers whose web pages Proxa reads through Accessibility: Chrome always, Safari only with the key on.
    static func readsPages(_ bundle: String?, safari: Bool) -> Bool {
        isChrome(bundle) || (safari && isSafari(bundle))
    }

    // MARK: Fixed commands

    enum Route: Equatable, Sendable { case notSafari, refuse(String), proceed }

    /// Said before anything is read, for every fixed command, pointer phrase, numbers and next or previous app.
    static func route(bundle: String, enabled: Bool) -> Route {
        guard isSafari(bundle) else { return .notSafari }
        return enabled ? .proceed : .refuse(DefaultCommand.safariRefusal)
    }

    /// Scroll phrases move a Safari page with the same wheel step as Chrome, and only with the key on.
    static func scrollsByWheel(bundle: String, enabled: Bool) -> Bool {
        DefaultCommand.scrollsByWheel(bundle: bundle) || (enabled && isSafari(bundle))
    }

    /// What a spoken phrase does in front of Safari before any screen is read, as the native code decides it. The
    /// golden table in tests/SafariWebTests.swift pins every phrase with the key off to the origin/main result.
    enum Spoken: Equatable, Sendable {
        /// Refused with this sentence before anything is read.
        case refused(String)
        /// Goes on to the same guarded path Chrome takes.
        case proceeds
        /// Not one of the phrases this switch governs. The build treats it as it always did.
        case untouched
    }

    static func spoken(_ phrase: String, enabled: Bool, numbersShowing: Bool = false) -> Spoken {
        let found = DefaultCommand.parse(phrase, numbersShowing: numbersShowing)
        let pointer = PointerVoice.parse(phrase) != nil
        switch found {
        case .numbers(let kind)?:
            // Hide, next and previous only turn Proxa's own overlay, before any app is looked at.
            switch kind {
            // A number scan only moves a highlight over numbers already showing. Choosing a stop is a press by number
            // and takes the same refusals as "click N" before anything is read.
            case .hide, .next, .previous, .scan: return .untouched
            case .show, .choose: break
            }
            if let why = NumberOverlay.refusal(bundle: bundle, safari: enabled) { return .refused(NumberOverlay.sentence(why)) }
            return .proceeds
        case .cycleApp?:
            if case .refuse(let line) = route(bundle: bundle, enabled: enabled) { return .refused(line) }
            return .proceeds
        case .missionControl?, .desktop?, .help?:
            return .untouched
        case .some:
            if case .refuse(let line) = route(bundle: bundle, enabled: enabled) { return .refused(line) }
            return .proceeds
        case nil:
            guard pointer else { return .untouched }
            if case .refuse(let line) = route(bundle: bundle, enabled: enabled) { return .refused(line) }
            return .proceeds
        }
    }

    /// A view-only wheel scroll in Safari, with the key on, only on an ordinary page. The surface comes from
    /// `inspect` on the front window; nil means it could not be read and refuses like an unconfirmed window.
    static func scrollRefusal(bundle: String, enabled: Bool, surface: Surface?) -> String? {
        guard isSafari(bundle) else { return nil }
        guard enabled else { return DefaultCommand.safariRefusal }
        guard let surface else { return sentence(.unknownPrivacy) }
        return surface == .page ? nil : sentence(surface)
    }

    // MARK: Safari surfaces

    /// Where the focus is in a Safari window. Only `.page` may be read, numbered or written to.
    enum Surface: String, CaseIterable, Sendable {
        case page, privateWindow, unknownPrivacy, readerView, smartSearch, autofill, passwords, passkey, applePay,
             share, sitePermission, extensionPopover, sheet, notPage
    }

    static func sentence(_ surface: Surface) -> String {
        switch surface {
        case .page: return ""
        case .privateWindow: return DefaultCommand.privateApp
        case .unknownPrivacy: return "I can’t confirm this Safari window is not private, so I won’t read it."
        case .readerView: return "Reader view is not supported. Leave Reader view and repeat."
        case .smartSearch: return "Proxa does not act in the Safari address field. Click in the page and repeat."
        case .autofill, .passwords, .passkey: return "Proxa never reads or presses password, passkey or AutoFill sheets."
        case .applePay: return "Proxa never reads or presses Apple Pay."
        case .share: return "Proxa does not act in the share sheet. Close it and repeat."
        case .sitePermission: return "Proxa never answers a website’s request for the camera, microphone, location or notifications. Answer it yourself."
        case .extensionPopover: return "Proxa does not act in Safari extensions. Close the popover and repeat."
        case .sheet: return "A Safari sheet is open. Close it and repeat."
        case .notPage: return "Click in the web page and repeat."
        }
    }

    /// Safari's own address field. Its suggestions list belongs to it.
    static let addressFieldIdentifier = "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"
    private static let overlayRoles: Set<String> = ["AXSheet", "AXPopover", "AXDialog", "AXSystemDialog", "AXMenu"]

    private static func folded(_ text: String) -> String {
        " " + text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
    }

    /// The protected Safari surface a sheet, popover or label names, by its words. The order is the order of danger.
    static func wordsSurface(_ text: String) -> Surface? {
        let words = folded(text)
        func has(_ list: [String]) -> Bool { list.contains { words.contains(" " + $0 + " ") } }
        if has(["apple pay", "applepay", "pay with apple pay"]) { return .applePay }
        if has(["passkey", "passkeys"]) { return .passkey }
        if has(["password", "passwords", "strong password", "keychain"]) { return .passwords }
        if has(["autofill", "auto fill", "credit card", "contact card"]) { return .autofill }
        if has(["camera", "microphone", "location", "notifications", "screen sharing", "allow", "don t allow"]) { return .sitePermission }
        if has(["extension", "extensions"]) { return .extensionPopover }
        if has(["share", "airdrop", "copy link"]) { return .share }
        if has(["reader"]) { return .readerView }
        return nil
    }

    /// A page label naming a Safari password, passkey, AutoFill or Apple Pay surface is blocked: never numbered,
    /// pressed or sent to a planner. Applied to Safari snapshots only.
    static func protectedLabel(_ text: String) -> Bool {
        guard let surface = wordsSurface(text) else { return false }
        return [.applePay, .passkey, .passwords, .autofill].contains(surface)
    }

    /// The front Safari window and its focus, judged in one pass. The surface is `.page` only for an ordinary
    /// standard window with no sheet, popover or dialog, a focus inside exactly one web area, an https address and
    /// no Reader view.
    struct Inspection<Node: Hashable>: Equatable {
        let surface: Surface
        let area: Node?
        let host: String?
    }

    static func inspect<T: WebAXReading>(_ tree: T, window: T.Node, focus: T.Node, language: String?) -> Inspection<T.Node> {
        func refuse(_ s: Surface) -> Inspection<T.Node> { Inspection(surface: s, area: nil, host: nil) }
        guard tree.string(window, "AXRole") == "AXWindow" else { return refuse(.sheet) }
        // Privacy first: below a window that is not confirmed ordinary nothing is read beyond the private-window check
        // itself (roles, identifiers and control labels, never a value, never a sheet's text).
        switch BrowserPrivacy.of(tree, window: window, bundle: bundle, language: language) {
        case .privateWindow: return refuse(.privateWindow)
        case .unknown: return refuse(.unknownPrivacy)
        case .normal: break
        }
        let subrole = tree.string(window, "AXSubrole") ?? ""
        if subrole != "AXStandardWindow" || tree.bool(window, "AXModal") == true {
            return refuse(overlay(tree, window) ?? .sheet)
        }
        // Sheets, popovers and menus over the page come first, so the protected ones are named.
        var budget = 64
        for child in tree.children(window) {
            budget -= 1
            guard budget > 0 else { return refuse(.sheet) }
            let role = tree.string(child, "AXRole") ?? ""
            let childSubrole = tree.string(child, "AXSubrole") ?? ""
            if overlayRoles.contains(role) || childSubrole.contains("Dialog") || tree.bool(child, "AXModal") == true {
                return refuse(overlay(tree, child) ?? .sheet)
            }
        }
        // The focus must sit inside exactly one web area. Safari's own fields and lists are not the page.
        var node = focus
        var area: T.Node?
        var steps = 0
        while node != window {
            steps += 1
            guard steps <= 32 else { return refuse(.notPage) }
            let role = tree.string(node, "AXRole") ?? ""
            let identifier = tree.string(node, "AXIdentifier") ?? ""
            if area == nil, identifier == addressFieldIdentifier { return refuse(.smartSearch) }
            if role.contains("Secure") || (tree.string(node, "AXSubrole") ?? "").contains("Secure") { return refuse(.passwords) }
            if overlayRoles.contains(role) { return refuse(overlay(tree, node) ?? .sheet) }
            if role == "AXWebArea" {
                guard area == nil else { return refuse(.notPage) }
                area = node
            }
            guard let parent = tree.parent(node) else { return refuse(.notPage) }
            node = parent
        }
        guard let area else {
            let role = tree.string(focus, "AXRole") ?? ""
            let label = [tree.string(focus, "AXDescription"), tree.string(focus, "AXTitle")].compactMap { $0 }.joined(separator: " ")
            if ["AXTextField", "AXSearchField", "AXComboBox", "AXList", "AXTable", "AXOutline", "AXRow"].contains(role),
               folded(label).contains(" search ") || folded(label).contains(" address ") { return refuse(.smartSearch) }
            return refuse(.notPage)
        }
        let address = tree.string(area, "AXURL") ?? ""
        let areaWords = [tree.string(area, "AXDescription"), tree.string(area, "AXIdentifier"), tree.string(area, "AXTitle")]
            .compactMap { $0 }.joined(separator: " ")
        if address.lowercased().hasPrefix("safari-reader:") || folded(areaWords).contains(" reader ") { return refuse(.readerView) }
        guard let host = host(address) else { return refuse(.notPage) }
        return Inspection(surface: .page, area: area, host: host)
    }

    /// The keys read from a sheet, popover or dialog and its descendants: structure only. Never a value, title,
    /// description or help text, which could hold a suggested password, a user name or card details.
    static let overlayKeys = ["AXRole", "AXSubrole", "AXIdentifier"]

    /// A sheet, popover or dialog named by its role and developer identifiers only, never by any text it shows.
    private static func overlay<T: WebAXReading>(_ tree: T, _ root: T.Node) -> Surface? {
        var pending = [(root, 0)]
        var seen = 0
        var parts = [String]()
        while let (node, depth) = pending.popLast(), seen < 40 {
            seen += 1
            for key in overlayKeys {
                if let text = tree.string(node, key), text.utf8.count <= 200 { parts.append(text) }
            }
            if depth < 3 { pending += tree.children(node).prefix(12).map { ($0, depth + 1) } }
        }
        return identifierSurface(parts.joined(separator: " "))
    }

    /// The protected surface named by developer identifiers such as "ApplePayPaymentSheet" or "PasskeyPanel".
    static func identifierSurface(_ text: String) -> Surface? {
        let joined = String(text.lowercased().filter { $0.isLetter || $0.isNumber })
        func has(_ list: [String]) -> Bool { list.contains { joined.contains($0) } }
        if has(["applepay", "paymentsheet", "paymentrequest"]) { return .applePay }
        if has(["passkey", "webauthn", "publickeycredential"]) { return .passkey }
        if has(["password", "keychain", "credential"]) { return .passwords }
        if has(["autofill", "autocomplete"]) { return .autofill }
        if has(["permission", "camera", "microphone", "geolocation", "notificationprompt", "mediacapture"]) { return .sitePermission }
        if has(["extension"]) { return .extensionPopover }
        if has(["share", "airdrop"]) { return .share }
        if has(["reader"]) { return .readerView }
        return nil
    }

    /// The https host of a page address, or nil. The same rules as BrowserManual.host in the app.
    static func host(_ source: String) -> String? {
        guard source.utf8.count <= 8192, !source.contains("\\"), !source.contains(where: { $0.isWhitespace }),
              let parts = URLComponents(string: source), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, let name = parts.host?.lowercased(),
              name.utf8.count <= 253, name.contains("."), !name.allSatisfy({ $0.isNumber || $0 == "." }),
              name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                      label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return name
    }
}
