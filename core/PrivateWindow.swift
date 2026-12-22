import Foundation

/// Whether a browser window may be private, from layered signals. Each source says private, not private or unknown,
/// and the rule that combines them is:
///
/// - Any private signal from any source means private.
/// - Not private needs BOTH sources that may confirm (`Source.mayConfirm`): an explicit `AXPrivateBrowsing` or
///   `AXIncognito` false flag, and Safari's address field (the exact bundled ordinary description for the app's
///   language, on an `AXTextField` with Safari's address identifier, inside the toolbar and outside any tab bar,
///   bookmarks bar or extension area), plus a complete read of everything outside the page, no private signal, and
///   a browser whose table allows confirmation.
/// - Everything else is unknown. Unknown is not private, but it is not proof of an ordinary window either: what a
///   caller does on unknown is listed in `mayRead` and in docs/Readiness.md. Safari readers and every insert refuse
///   on unknown. Chrome, Brave and Edge can never be confirmed, so their page readers (reading a page aloud behind
///   `proxa.page.read`, the Chrome web reader in `SnapshotWeb.scope`, and the other features `mayRead` lists)
///   proceed on unknown only after a complete read with no private signal, only when the browser's own strings
///   (core/PrivateWindowChromium.swift) cover the Mac's language and the running version, and only behind their own
///   switches. An app outside the table that declares itself an http or https handler is an unknown browser and is
///   never read (`browserKind`).
///
/// Sources that can only ever say private: the window title (it carries the page title, so a page can put words in
/// it), the window identifier, private words or identifiers on any control, including controls inside the page, and
/// the profile or Tab Group control (its label can be copied by a tab title, a bookmark or an extension button, and
/// a private window in a named group shows an ordinary label). Page-authored text never counts as a not-private
/// signal: a control inside a web area is only ever a private signal.
///
/// Which Accessibility attribute carries each browser string is an assumption until a person checks it on a real
/// Mac (docs/ManualTests.md, "Private window signals"). Chrome publishes no flag for an Incognito or Guest window
/// (docs/Build.md, build 126) and no stable profile identifier is known, so Chrome is never confirmed ordinary today.
/// Chrome's and Brave's private strings in every locale they ship are generated from their own locale.pak files.
/// Firefox and Arc show nothing that proves a window ordinary, so their table never confirms one.
enum PrivateWindow {
    /// Private and incognito words, matched anywhere in a title or a control (folded: lower case, no accents).
    static let words: [String] = [
        "incognito", "inkognito", "navigation privee", "prive", "anonim", "inprivate", "private",
        "シークレット", "시크릿", "无痕", "無痕",
        "инкогнито", "gizli", "an danh", "גלישה בסתר", "गुप्त", "التصفح المتخفي"
    ]

    /// Guest words. Short Latin words, so they match only as whole words ("Gast" in a title, not "Gastronomy").
    static let guestWords: Set<String> = ["guest", "gast", "invite", "invitado", "ospite", "visitante", "convidado"]

    /// Guest words in scripts without word spaces, matched anywhere.
    static let guestMarks: [String] = ["ゲスト", "访客", "訪客", "게스트"]

    /// A toolbar control, as native code read it. Kept for callers that judge a title and buttons only.
    struct Button: Equatable, Sendable {
        let role: String
        let identifier: String
        let title: String
        let description: String
    }

    static let buttonRoles: Set<String> = ["AXButton", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXImage"]

    /// Roles read for private words only in the window's own chrome (outside the page), by title and description
    /// (never a value): Chrome may draw its avatar, badge or guest label as plain text or a group rather than a button. Never
    /// read inside the page, where they hold page text.
    static let chromeTextRoles: Set<String> = ["AXStaticText", "AXGroup", "AXImage"]

    /// Every role read as a control for private words. Static text is not a control.
    static let controlRoles: Set<String> = buttonRoles.union([
        "AXCheckBox", "AXTextField", "AXSearchField", "AXComboBox", "AXTab", "AXLink", "AXMenuItem"
    ])

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
    }

    private static func tokens(_ folded: String) -> [String] {
        folded.split { !$0.isLetter }.map(String.init)
    }

    /// The generic private and guest words, for every browser.
    static func marked(_ text: String) -> Bool {
        let folded = fold(text)
        if words.contains(where: { folded.contains(fold($0)) }) { return true }
        if guestMarks.contains(where: { folded.contains(fold($0)) }) { return true }
        return tokens(folded).contains { guestWords.contains($0) }
    }

    // MARK: Signals and sources

    enum Signal: String, Equatable, Sendable { case privateWindow, notPrivate, unknown }

    enum Source: String, CaseIterable, Sendable {
        case flag, title, windowIdentifier, browserControl, pageControl, addressField, profile

        /// Whether this source may say a window is not private. The others only ever say private or unknown. Both
        /// must agree: there are exactly two, so confirmation needs the flag and the address field together.
        var mayConfirm: Bool { self == .flag || self == .addressField }
    }

    /// A control as native code read it: structure and labels, never a value.
    struct Control: Equatable, Sendable {
        let role: String
        let identifier: String
        let title: String
        let description: String
        /// Inside a web area, so authored by the page: only ever a private signal.
        let inPage: Bool
        /// Under the window's toolbar, and not under a tab bar, bookmarks bar, list or extension area. Only such a
        /// control can be the address field that helps confirm a window.
        var inToolbar = false
    }

    /// What was read from one window, used for one decision and then dropped.
    struct Evidence: Equatable, Sendable {
        var privateFlag: Bool?
        var incognitoFlag: Bool?
        var title = ""
        var identifier = ""
        var controls: [Control] = []
        /// Every read outside the page returned a value or said plainly there is none, and no cap was reached.
        var complete = false

        init(privateFlag: Bool? = nil, incognitoFlag: Bool? = nil, title: String = "", identifier: String = "",
             controls: [Control] = [], complete: Bool = false) {
            self.privateFlag = privateFlag
            self.incognitoFlag = incognitoFlag
            self.title = title
            self.identifier = identifier
            self.controls = controls
            self.complete = complete
        }
    }

    struct Verdict: Equatable, Sendable {
        let signal: Signal
        let sources: [Source: Signal]
        /// Every read outside the page succeeded and no cap was reached.
        var complete = false
        /// An app outside the browser table that is a browser by `browserKind`: it declares itself an http or https
        /// handler, or its Info.plist could not be read and its window shows a web area. Never read (`mayRead`).
        var unknownBrowser = false
        var confirmed: Bool { signal == .notPrivate }
    }

    // MARK: The browser table

    struct Browser: Sendable {
        let name: String
        let bundles: Set<String>
        /// Bundle prefixes of channels and builds not listed by name (Canary, Chrome for Testing, Opera GX).
        var prefixes: [String] = []
        /// Matched anywhere in folded text, in addition to the generic words.
        let words: [String]
        /// Matched only as whole folded words, so Brave's "Tor" does not match "Editor".
        let tokens: Set<String>
        /// Matched anywhere in an identifier, lower case, letters and digits only.
        let privateIdentifiers: [String]
        /// The browser's own address field, outside the page.
        let addressIdentifiers: Set<String>
        /// The browser's own profile or Tab Group control, outside the page.
        let profileIdentifiers: Set<String>
        /// False when nothing this browser shows proves a window ordinary: Firefox and Arc always refuse.
        let confirmable: Bool
        /// Uses the bundled Safari strings: private phrases, the address description and the Tab Group picker.
        let safariStrings: Bool
        /// The key of the browser's generated strings in core/ChromiumPrivateStrings.swift ("chrome", "brave"), for
        /// Chromium browsers. A key with no table (Edge) matches nothing and refuses every read (`mayRead`).
        var chromium: String? = nil
    }

    static let browsers: [Browser] = [
        Browser(name: "Safari", bundles: ["com.apple.safari", "com.apple.safaritechnologypreview"],
                words: ["private browsing", "private window"], tokens: [],
                privateIdentifiers: ["privatebrowsing", "privatewindow"],
                addressIdentifiers: ["WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD"], profileIdentifiers: [],
                confirmable: true, safariStrings: true),
        // A web app added to the Dock from Safari. It has no address field, so it is never confirmed.
        Browser(name: "Safari web app", bundles: [], prefixes: ["com.apple.safari.webapp"],
                words: ["private browsing", "private window"], tokens: [],
                privateIdentifiers: ["privatebrowsing", "privatewindow"], addressIdentifiers: [], profileIdentifiers: [],
                confirmable: false, safariStrings: true),
        Browser(name: "Chrome", bundles: ["com.google.chrome", "org.chromium.chromium"],
                prefixes: ["com.google.chrome.", "org.chromium."],
                words: ["you're incognito", "you’re incognito", "incognito ("], tokens: ["guest"],
                privateIdentifiers: ["incognito", "guest", "offtherecord"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: true, safariStrings: false,
                chromium: "chrome"),
        Browser(name: "Brave", bundles: ["com.brave.browser"], prefixes: ["com.brave."],
                words: ["private window with tor", "private window", "incognito"], tokens: ["tor", "guest"],
                privateIdentifiers: ["incognito", "offtherecord"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: true, safariStrings: false,
                chromium: "brave"),
        Browser(name: "Edge", bundles: ["com.microsoft.edgemac"], prefixes: ["com.microsoft.edgemac."],
                words: ["inprivate"], tokens: ["guest"], privateIdentifiers: ["inprivate", "offtherecord"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: true, safariStrings: false,
                chromium: "edge"),
        Browser(name: "Firefox", bundles: ["org.mozilla.firefox"], prefixes: ["org.mozilla."],
                words: ["private browsing", "mozilla firefox private"], tokens: [], privateIdentifiers: ["privatebrowsing"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: false, safariStrings: false),
        Browser(name: "Arc", bundles: ["company.thebrowser.browser"], prefixes: ["company.thebrowser."],
                words: ["incognito", "private"], tokens: [], privateIdentifiers: ["incognito"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: false, safariStrings: false),
        // Browsers built for privacy: every window may be private, so none is ever confirmed.
        Browser(name: "Privacy browser", bundles: [], prefixes: ["org.torproject.", "net.mullvad.", "io.gitlab.librewolf"],
                words: ["private browsing", "private window"], tokens: [], privateIdentifiers: ["privatebrowsing"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: false, safariStrings: false),
        // Browsers and AI browsers whose windows Proxa never reads: nothing they show is checked, so none is confirmed.
        Browser(name: "Other browser", bundles: ["com.duckduckgo.macos.browser"],
                prefixes: ["com.vivaldi.", "com.operasoftware.", "com.kagi.", "com.duckduckgo.", "app.zen-browser.",
                           "com.openai.atlas", "ai.perplexity.comet", "net.waterfox.", "ru.yandex.",
                           "com.naver.whale", "com.sigmaos.", "com.pushplaylabs.sidekick", "net.imput.helium",
                           "app.floorp."],
                words: ["private window", "fire window"], tokens: [], privateIdentifiers: ["incognito"],
                addressIdentifiers: [], profileIdentifiers: [], confirmable: false, safariStrings: false),
    ]

    /// The table entry by exact bundle, then by prefix.
    static func browser(_ bundle: String?) -> Browser? {
        guard let bundle else { return nil }
        let key = bundle.lowercased()
        if let exact = browsers.first(where: { $0.bundles.contains(key) }) { return exact }
        return browsers.first { entry in entry.prefixes.contains { key.hasPrefix($0) } }
    }

    static func isBrowser(_ bundle: String?) -> Bool { browser(bundle) != nil }

    // MARK: Safari strings (generated data in core/SafariPrivateStrings.swift)

    /// Language folder, then our name for the string, then the string.
    static let safari: [String: [String: String]] = parseSafari(SafariPrivateStrings.table)

    static func parseSafari(_ table: String) -> [String: [String: String]] {
        var out = [String: [String: String]]()
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count == 3 else { continue }
            let language = String(parts[0])
            let name = String(parts[1])
            out[language, default: [:]][name] = decode(String(parts[2]))
        }
        return out
    }

    /// Turns each `<U+XXXX>` back into its character.
    static func decode(_ text: String) -> String {
        guard text.contains("<U+") else { return text }
        var out = ""
        var rest = Substring(text)
        while let open = rest.range(of: "<U+") {
            out += rest[rest.startIndex..<open.lowerBound]
            let after = rest[open.upperBound...]
            guard let close = after.firstIndex(of: ">"), let code = UInt32(after[after.startIndex..<close], radix: 16),
                  let scalar = Unicode.Scalar(code) else {
                out += "<U+"
                rest = after
                continue
            }
            out.unicodeScalars.append(scalar)
            rest = after[after.index(after: close)...]
        }
        out += rest
        return out
    }

    /// Private phrases from every Safari language, folded and squashed, matched anywhere.
    static let safariPhrases: [String] = {
        var found = Set<String>()
        let names = ["addressPrivate", "privateBrowsing", "privateTitle", "privateBanner"]
        for values in safari.values {
            for name in names {
                if let value = values[name] { found.insert(squash(fold(value))) }
            }
            if let template = values["privateTitleTemplate"] {
                let bare = template.replacingOccurrences(of: "%@", with: " ")
                let trimmed = bare.trimmingCharacters(in: CharacterSet.letters.inverted)
                if trimmed.count >= 4 { found.insert(squash(fold(trimmed))) }
            }
        }
        return found.filter { !$0.isEmpty }.sorted()
    }()

    /// Safari's one-word "Private" in every language. Whole words, except in scripts written without spaces.
    static let safariWords: [String] = {
        var found = Set<String>()
        for values in safari.values {
            for name in ["private", "privateHint"] {
                if let value = values[name] { found.insert(squash(fold(value))) }
            }
        }
        return found.filter { !$0.isEmpty }.sorted()
    }()

    private static func unspaced(_ word: String) -> Bool {
        word.unicodeScalars.contains { scalar in
            let v: UInt32 = scalar.value
            let thaiOrLao: Bool = v >= 0x0E00 && v <= 0x0EFF
            let burmese: Bool = v >= 0x1000 && v <= 0x109F
            return thaiOrLao || burmese || v >= 0x3000
        }
    }

    /// The Safari language folder for the app's preferred languages, or nil when none is bundled. Only the first
    /// preferred language with a bundled folder is used, as Safari would.
    static func safariLanguage(preferences: [String]) -> String? {
        for preference in preferences {
            if let found = safariFolder(preference) { return found }
        }
        return nil
    }

    /// The Safari folder for this Mac's preferred languages. A per-app language set only for Safari is not read (that
    /// would mean reading Safari's own preferences), so such a window gives no address match and is refused.
    static var appLanguage: String? { safariLanguage(preferences: Locale.preferredLanguages) }

    static func safariFolder(_ preference: String) -> String? {
        let parts = preference.replacingOccurrences(of: "-", with: "_").split(separator: "_").map(String.init)
        guard let first = parts.first, !first.isEmpty else { return nil }
        var language = first.lowercased()
        if language == "nb" || language == "nn" { language = "no" }
        let script = parts.dropFirst().first { $0.count == 4 }?.lowercased()
        let region = parts.dropFirst().last { $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }?.uppercased()
        var tries = [String]()
        if language == "zh" {
            if region == "HK" || region == "MO" { tries.append("zh_HK") }
            if region == "TW" || script == "hant" { tries.append("zh_TW") }
            tries.append("zh_CN")
        } else {
            if let region { tries.append(language + "_" + region) }
            if language == "es", let region, region != "ES", region != "US" { tries.append("es_419") }
            if language == "pt", region == "PT" { tries.append("pt_PT") }
            tries.append(language)
        }
        return tries.first { safari[$0] != nil }
    }

    // MARK: Matching

    /// Private words of the browser, or the generic ones for any other app.
    /// `toolbarButton`: the text is the label of a button outside the page, where Chrome's and Brave's avatar or
    /// profile button sits. There a short table label (five characters or fewer, such as "Gość", "Host", "Tamu")
    /// followed by an Accessibility suffix ("Gość, przycisk") also counts. Whether the button sits under an
    /// `AXToolbar` is not required: that position is unverified on a live Chrome, so every button outside the page
    /// gets the wider match, which can only refuse more.
    static func privateText(_ text: String, _ browser: Browser?, toolbarButton: Bool = false) -> Bool {
        guard !text.isEmpty else { return false }
        if marked(text) { return true }
        guard let browser else { return false }
        // White space folded on both sides: a no-break space in the browser's string matches a plain one.
        let folded = squash(fold(text))
        if browser.words.contains(where: { folded.contains(fold($0)) }) { return true }
        if !browser.tokens.isEmpty, tokens(folded).contains(where: { browser.tokens.contains($0) }) { return true }
        if let key = browser.chromium,
           chromiumTitle(text, key: key) || chromiumLabel(text, key: key, short: toolbarButton) { return true }
        guard browser.safariStrings else { return false }
        if safariPhrases.contains(where: { folded.contains($0) }) { return true }
        let split = Set(tokens(folded))
        for word in safariWords {
            if unspaced(word) {
                if folded.contains(word) { return true }
            } else if split.contains(word) {
                return true
            } else if word.contains(" "), folded.contains(word) {
                return true
            }
        }
        return false
    }

    static func privateIdentifier(_ identifier: String, _ browser: Browser?) -> Bool {
        guard !identifier.isEmpty else { return false }
        if marked(identifier) { return true }
        let joined = String(identifier.lowercased().filter { $0.isLetter || $0.isNumber })
        return browser?.privateIdentifiers.contains(where: { joined.contains($0) }) == true
    }

    static func privateControl(_ control: Control, _ browser: Browser?) -> Bool {
        if control.role == headingRole {
            // A heading inside the page counts only as a Chromium browser's own new tab headline, word for word.
            guard control.inPage, let key = browser?.chromium else { return false }
            return chromiumLabel(control.title, key: key)
        }
        if !control.inPage, chromeTextRoles.contains(control.role), !controlRoles.contains(control.role) {
            return privateText(control.title, browser) || privateText(control.description, browser)
        }
        guard controlRoles.contains(control.role) else { return false }
        if privateIdentifier(control.identifier, browser) { return true }
        let button: Bool = !control.inPage && buttonRoles.contains(control.role)
        return privateText(control.title, browser, toolbarButton: button)
            || privateText(control.description, browser, toolbarButton: button)
    }

    /// The role of a heading inside the page, read only for a Chromium browser's new tab headline.
    static let headingRole = "AXHeading"

    /// The role Safari's address field is assumed to have (docs/ManualTests.md, "Private window signals").
    static let addressRole = "AXTextField"

    /// Safari's address field: an exact match of its description against the bundled non-private string for the
    /// app's language, on an `AXTextField` with the known identifier inside the toolbar. Only a control outside the
    /// page counts. More than one candidate is ambiguous. A private string on it is private wherever it sits.
    static func addressSignal(_ controls: [Control], _ browser: Browser?, language: String?) -> Signal {
        guard let browser else { return .unknown }
        let found = controls.filter { !$0.inPage && browser.addressIdentifiers.contains($0.identifier) }
        guard found.count == 1, let field = found.first else { return .unknown }
        if privateText(field.description, browser) || privateText(field.title, browser) { return .privateWindow }
        guard field.role == addressRole, field.inToolbar, browser.safariStrings, let language,
              let normal = safari[language]?["address"], !normal.isEmpty else { return .unknown }
        return field.description == normal ? .notPrivate : .unknown
    }

    /// Whether a label is the Tab Group picker for this language: the fixed label, or the template with a name in it.
    static func pickerLabel(_ label: String, language: String?) -> Bool {
        guard let language, let values = safari[language], !label.isEmpty else { return false }
        if let fixed = values["picker"], label == fixed { return true }
        guard let template = values["pickerTemplate"], let mark = template.range(of: "%@") else { return false }
        let prefix = String(template[template.startIndex..<mark.lowerBound])
        let suffix = String(template[mark.upperBound...])
        let needed = prefix.count + suffix.count
        guard label.count > needed else { return false }
        return label.hasPrefix(prefix) && label.hasSuffix(suffix)
    }

    /// The profile or Tab Group control outside the page. It can only ever say private: its label can be copied by a
    /// tab, a bookmark or an extension button, and a private window in a named group shows an ordinary label.
    static func profileSignal(_ controls: [Control], _ browser: Browser?, language: String?) -> Signal {
        guard let browser else { return .unknown }
        var found = [Control]()
        for control in controls where !control.inPage && buttonRoles.contains(control.role) {
            let byIdentifier = browser.profileIdentifiers.contains(control.identifier)
            let byLabel = browser.safariStrings &&
                (pickerLabel(control.description, language: language) || pickerLabel(control.title, language: language))
            if byIdentifier || byLabel { found.append(control) }
        }
        if found.contains(where: { privateControl($0, browser) }) { return .privateWindow }
        return .unknown
    }

    static func flagSignal(privateFlag: Bool?, incognitoFlag: Bool?) -> Signal {
        if privateFlag == true || incognitoFlag == true { return .privateWindow }
        if privateFlag == false || incognitoFlag == false { return .notPrivate }
        return .unknown
    }

    // MARK: The rule

    static func combine(_ sources: [Source: Signal], complete: Bool, confirmable: Bool) -> Signal {
        if sources.values.contains(.privateWindow) { return .privateWindow }
        guard complete, confirmable else { return .unknown }
        var agreeing = 0
        for source in Source.allCases where source.mayConfirm && sources[source] == .notPrivate { agreeing += 1 }
        return agreeing >= 2 ? .notPrivate : .unknown
    }

    static func judge(_ evidence: Evidence, bundle: String?, language: String?) -> Verdict {
        let browser = self.browser(bundle)
        var sources = [Source: Signal]()
        sources[.flag] = flagSignal(privateFlag: evidence.privateFlag, incognitoFlag: evidence.incognitoFlag)
        sources[.title] = privateText(evidence.title, browser) ? .privateWindow : .unknown
        sources[.windowIdentifier] = privateIdentifier(evidence.identifier, browser) ? .privateWindow : .unknown
        var chrome = Signal.unknown
        var page = Signal.unknown
        for control in evidence.controls where privateControl(control, browser) {
            if control.inPage { page = .privateWindow } else { chrome = .privateWindow }
        }
        sources[.browserControl] = chrome
        sources[.pageControl] = page
        sources[.addressField] = addressSignal(evidence.controls, browser, language: language)
        sources[.profile] = profileSignal(evidence.controls, browser, language: language)
        let confirmable = browser?.confirmable ?? false
        let signal = combine(sources, complete: evidence.complete, confirmable: confirmable)
        return Verdict(signal: signal, sources: sources, complete: evidence.complete)
    }

    /// The window's own values say private, before anything under it is read.
    static func windowSaysPrivate(_ evidence: Evidence, _ browser: Browser?) -> Bool {
        if flagSignal(privateFlag: evidence.privateFlag, incognitoFlag: evidence.incognitoFlag) == .privateWindow { return true }
        return privateText(evidence.title, browser) || privateIdentifier(evidence.identifier, browser)
    }

    // MARK: Reading

    /// Nodes read outside the page, and controls kept, before the read counts as incomplete.
    static let chromeBudget = 800
    static let controlCap = 400
    /// Nodes read inside the page. The page can only add private signals, so a cut page scan is not incomplete.
    static let pageBudget = 400

    /// Overlays are never read for labels: a sheet can hold a suggested password or a user name.
    static let overlayRoles: Set<String> = ["AXSheet", "AXPopover", "AXDialog", "AXSystemDialog", "AXMenu", "AXMenuBar"]

    /// Only the window's own flags, title and identifier.
    static func windowEvidence<T: WebAXReading>(_ tree: T, window: T.Node) -> Evidence {
        Evidence(privateFlag: tree.bool(window, "AXPrivateBrowsing"), incognitoFlag: tree.bool(window, "AXIncognito"),
                 title: tree.string(window, "AXTitle") ?? "", identifier: tree.string(window, "AXIdentifier") ?? "")
    }

    private static func control<T: WebAXReading>(_ tree: T, _ node: T.Node, role: String, inPage: Bool) -> Control? {
        let subrole = tree.string(node, "AXSubrole") ?? ""
        guard !subrole.contains("Secure"), !role.contains("Secure") else { return nil }
        return Control(role: role, identifier: tree.string(node, "AXIdentifier") ?? "",
                       title: tree.string(node, "AXTitle") ?? "", description: tree.string(node, "AXDescription") ?? "",
                       inPage: inPage)
    }

    /// Containers that hold tabs, bookmarks, lists or extension buttons. Nothing under one can be the address field.
    static let barRoles: Set<String> = ["AXTabGroup", "AXRadioGroup", "AXList", "AXOutline", "AXTable", "AXScrollArea",
                                        "AXTab", "AXMenuButton", "AXPopUpButton", "AXRadioButton"]
    static let barWords: [String] = ["bookmark", "favorite", "favourite", "extension", "tabbar", "tab_bar", "tabs"]

    private static func barred(_ role: String, identifier: String) -> Bool {
        if barRoles.contains(role) { return true }
        let lowered = identifier.lowercased()
        return barWords.contains { lowered.contains($0) }
    }

    /// Everything the rule needs from one window. A window whose own values say private is not read further. The
    /// browser's own controls are read in full or the read is incomplete; the page is scanned within a budget for
    /// private words only. Labels are kept for this decision only; no value is ever read. `scanPage` false leaves the
    /// page untouched: the page can only add private signals, so leaving it out never confirms a window, and the
    /// readers that promise not to touch page content before their gate passes judge from outside the page alone.
    static func gather<T: WebAXReading>(_ tree: T, window: T.Node, bundle: String?, scanPage: Bool = true) -> Evidence {
        var evidence = windowEvidence(tree, window: window)
        if windowSaysPrivate(evidence, browser(bundle)) { return evidence }
        var complete = true
        /// A node, whether it is under the toolbar, and whether it is under a tab bar, bookmarks bar or list.
        var queue = [(node: T.Node, toolbar: Bool, bar: Bool)]()
        if let top = tree.allChildren(window) {
            queue = top.map { (node: $0, toolbar: false, bar: false) }
        } else {
            complete = false
        }
        var areas = [T.Node]()
        var index = 0
        while index < queue.count {
            guard index < chromeBudget, evidence.controls.count < controlCap else { complete = false; break }
            let item = queue[index]
            index += 1
            let role = tree.string(item.node, "AXRole") ?? ""
            if overlayRoles.contains(role) { continue }
            if role == "AXWebArea" { areas.append(item.node); continue }
            var identifier: String?
            if controlRoles.contains(role), var found = control(tree, item.node, role: role, inPage: false) {
                found.inToolbar = item.toolbar && !item.bar
                identifier = found.identifier
                evidence.controls.append(found)
            } else if chromeTextRoles.contains(role), var found = control(tree, item.node, role: role, inPage: false) {
                // Within the same budget and cap, by title and description only: no value is ever read, so nothing a
                // person typed or a page wrote reaches this decision. Kept only when it has some text.
                if !found.title.isEmpty || !found.description.isEmpty {
                    evidence.controls.append(found)
                }
            }
            guard let kids = tree.allChildren(item.node) else { complete = false; continue }
            if kids.isEmpty { continue }
            let ownIdentifier: String = identifier ?? (tree.string(item.node, "AXIdentifier") ?? "")
            let toolbar: Bool = item.toolbar || role == "AXToolbar"
            let bar: Bool = item.bar || barred(role, identifier: ownIdentifier)
            for kid in kids { queue.append((node: kid, toolbar: toolbar, bar: bar)) }
        }
        var page = scanPage ? areas : []
        let headlines: Bool = browser(bundle)?.chromium != nil
        var cursor = 0
        while cursor < page.count, cursor < pageBudget, evidence.controls.count < controlCap {
            let node = page[cursor]
            cursor += 1
            let role = tree.string(node, "AXRole") ?? ""
            if overlayRoles.contains(role) { continue }
            if headlines, role == headingRole {
                let text = headingText(tree, node)
                evidence.controls.append(Control(role: role, identifier: "", title: text, description: "", inPage: true))
                continue
            }
            if controlRoles.contains(role), let found = control(tree, node, role: role, inPage: true) {
                evidence.controls.append(found)
            }
            page += tree.someChildren(node, limit: 64)
        }
        evidence.complete = complete && !tree.failed
        return evidence
    }

    static func verdict<T: WebAXReading>(_ tree: T, window: T.Node, bundle: String?, language: String?,
                                         scanPage: Bool = true) -> Verdict {
        judge(gather(tree, window: window, bundle: bundle, scanPage: scanPage), bundle: bundle, language: language)
    }

    /// The verdict for any app's window: the full layered read for a browser, and only the window's own private
    /// flags for any other app. A native app has no page, a full read of it would rarely finish, and its window title
    /// is a document name ("Private notes"), so no title, label or text of a native window is read here.
    /// `asBrowser` overrides the bundle table (dictation also treats an unlisted app focused in a web area as one).
    ///
    /// `handler` is what the owning app's Info.plist on disk says about the http and https schemes, or nil when the
    /// caller did not look (dictation, test fakes): then the app is judged exactly as before. An app outside the table
    /// that declares itself a web handler is an unknown browser; one whose Info.plist could not be read is searched for
    /// a web area, by role alone, and is an unknown browser if it shows one or the search could not finish.
    static func windowVerdict<T: WebAXReading>(_ tree: T, window: T.Node, bundle: String?, language: String?,
                                               asBrowser: Bool? = nil, scanPage: Bool = true,
                                               handler: URLHandler? = nil) -> Verdict {
        if asBrowser ?? isBrowser(bundle) {
            return verdict(tree, window: window, bundle: bundle, language: language, scanPage: scanPage)
        }
        let evidence = Evidence(privateFlag: tree.bool(window, "AXPrivateBrowsing"),
                                incognitoFlag: tree.bool(window, "AXIncognito"), complete: !tree.failed)
        var judged = judge(evidence, bundle: bundle, language: language)
        var search: WebAreaSearch?
        let listedNot: Bool = notBrowsers.contains((bundle ?? "").lowercased())
        if handler == .unreadable, !listedNot { search = webAreaSearch(tree, window: window) }
        judged.unknownBrowser = browserKind(bundle: bundle, handler: handler, webArea: search) == .unknownBrowser
        return judged
    }

    // MARK: What is a browser

    /// What an app's Info.plist on disk says about web links: it offers to open them as a browser does, it does
    /// not, or the file could not be read.
    enum URLHandler: Equatable, Sendable { case declaresWeb, notWeb, unreadable }

    /// Ranks at which a URL type is offered as a handler. "None" and "Alternate" are not.
    static let handlerRanks: Set<String> = ["default", "owner"]

    /// Apps that declare web links but are not browsers, checked on this Mac: VLC opens http and https streams.
    static let notBrowsers: Set<String> = ["org.videolan.vlc"]

    /// Reads the handler from an Info.plist's top-level dictionary. Pure: the app layer reads the file.
    ///
    /// A browser here offers http or https in a `CFBundleURLTypes` entry whose `LSHandlerRank` is absent, Default or
    /// Owner, and also either opens HTML documents (`public.html` in `LSItemContentTypes`, or the html or htm
    /// extension in `CFBundleDocumentTypes`) or offers https together with http. Chrome, Brave and Safari as
    /// installed on the build Mac declare both; Firefox-style browsers are expected to (unchecked, not installed). An app listed in `notBrowsers` never counts.
    static func urlHandler(_ info: [String: Any]?) -> URLHandler {
        guard let info else { return .unreadable }
        if let bundle = info["CFBundleIdentifier"] as? String, notBrowsers.contains(bundle.lowercased()) {
            return .notWeb
        }
        guard let types = info["CFBundleURLTypes"] as? [[String: Any]] else { return .notWeb }
        var offered = Set<String>()
        for entry in types {
            let rank = (entry["LSHandlerRank"] as? String)?.lowercased()
            if let rank, !handlerRanks.contains(rank) { continue }
            let schemes = entry["CFBundleURLSchemes"] as? [String] ?? []
            for scheme in schemes { offered.insert(scheme.lowercased()) }
        }
        guard offered.contains("http") || offered.contains("https") else { return .notWeb }
        let both: Bool = offered.contains("http") && offered.contains("https")
        return both || opensHTML(info) ? .declaresWeb : .notWeb
    }

    /// Whether an Info.plist declares HTML documents, by content type or extension.
    static func opensHTML(_ info: [String: Any]) -> Bool {
        let documents = info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
        for document in documents {
            let types = document["LSItemContentTypes"] as? [String] ?? []
            if types.contains(where: { $0.lowercased() == "public.html" }) { return true }
            let extensions = document["CFBundleTypeExtensions"] as? [String] ?? []
            if extensions.contains(where: { ["html", "htm"].contains($0.lowercased()) }) { return true }
        }
        return false
    }

    enum Kind: Equatable, Sendable {
        /// In the browser table, by bundle or prefix: judged by the full layered rule and its table.
        case listed
        /// Not in the table but a browser by definition: never read.
        case unknownBrowser
        /// Any other app (Slack, Visual Studio Code, Discord, Notion, Electron apps): its own window flags only.
        case ordinary
    }

    /// The definition of a browser. Listed by bundle or prefix; otherwise a browser when the app declares itself an
    /// http or https handler, or when its Info.plist could not be read and its window shows a web area (or the search
    /// for one could not finish). A web area alone does not make an app a browser.
    static func browserKind(bundle: String?, handler: URLHandler?, webArea: WebAreaSearch?) -> Kind {
        if isBrowser(bundle) { return .listed }
        if let bundle, notBrowsers.contains(bundle.lowercased()) { return .ordinary }
        switch handler {
        case .declaresWeb: return .unknownBrowser
        case .unreadable: return webArea == WebAreaSearch.none ? .ordinary : .unknownBrowser
        case .notWeb, nil: return .ordinary
        }
    }
    enum WebAreaSearch: Equatable, Sendable { case none, found, cut }

    /// Containers a web area can sit in. Lists, tables and outlines are not opened: a web view is never a row.
    static let webAreaContainers: Set<String> = ["AXGroup", "AXSplitGroup", "AXScrollArea", "AXTabGroup",
                                                 "AXLayoutArea", "AXUnknown"]
    static let webAreaBudget = 400

    /// Whether the window holds a web area, by role only: no title, label or value is read.
    static func webAreaSearch<T: WebAXReading>(_ tree: T, window: T.Node) -> WebAreaSearch {
        guard var queue = tree.allChildren(window) else { return .cut }
        var index = 0
        while index < queue.count {
            guard index < webAreaBudget else { return .cut }
            let node = queue[index]
            index += 1
            let role = tree.string(node, "AXRole") ?? ""
            if role == "AXWebArea" { return .found }
            guard webAreaContainers.contains(role) else { continue }
            guard let kids = tree.allChildren(node) else { return .cut }
            queue += kids
        }
        return .none
    }

    /// Whether a feature may read this window's page text, controls or address. The one rule for every reader:
    ///
    /// - Any private signal: never.
    /// - Confirmed not private: yes.
    /// - Safari, and any browser that can never be confirmed (Firefox, Arc, Tor Browser, Safari web apps and the
    ///   other listed browsers): no, unless confirmed.
    /// - Chrome, Brave and Edge: they cannot be confirmed, so Proxa refuses when it sees any private signal and
    ///   otherwise proceeds only after a complete read, only when the generated strings cover the Mac's first
    ///   preferred language and the running version (`chromiumCovered`; Edge has none, so it always refuses), and
    ///   only for the features that already sit behind their own switch or explicit request (docs/Readiness.md).
    /// - Any other app: a complete read of the window's own values with no private signal, unless `browserKind`
    ///   says it is an unknown browser (an http or https handler, or an unreadable Info.plist with a web area).
    static func mayRead(_ verdict: Verdict, bundle: String?, install: Install) -> Bool {
        if verdict.signal == .privateWindow { return false }
        if verdict.signal == .notPrivate { return true }
        guard let browser = browser(bundle) else { return verdict.complete && !verdict.unknownBrowser }
        if browser.safariStrings || !browser.confirmable { return false }
        guard let key = browser.chromium, chromiumCovered(key, install: install) else { return false }
        return verdict.complete
    }

    /// Under which rule a page stamp (`GuideOnset.pageStamp`, a process-local hash of the focused web area's address
    /// that the web readers compare before and after a read) may be issued.
    enum Stamp: Equatable, Sendable {
        /// Not issued: the window is or may be private, the read failed or did not finish, or the app is not a
        /// listed browser whose rule allows it.
        case none
        /// Issued on the shared gate: Chrome or Brave, a complete read with no private signal in any locale, and
        /// generated strings that cover the running copy's locales and version (`mayRead`). The web readers built
        /// on it (agent, numbers, Guide, gaze, Canva recipes, search results, window choice) proceed on this.
        case gate
        /// Issued because the window is confirmed not private by both signals, which today means Safari alone.
        case confirmed

        var issued: Bool { self != .none }
    }

    /// The page stamp decision, as one pure rule. `read` is false when any Accessibility read behind `verdict`
    /// failed. Safari, and any browser that can be confirmed, needs a confirmed window; Chrome and Brave pass on the
    /// shared gate; Edge (no generated strings), Firefox, Arc, the other listed browsers, unknown browsers and every
    /// app outside the browser table never get a stamp, whatever their window says.
    static func stamp(_ verdict: Verdict, bundle: String?, install: Install, read: Bool) -> Stamp {
        guard read, verdict.complete, verdict.signal != .privateWindow, !verdict.unknownBrowser else { return .none }
        guard let browser = browser(bundle) else { return .none }
        if verdict.confirmed { return .confirmed }
        // Only a Chromium browser with its own generated strings may pass on unknown. Safari never does.
        guard browser.chromium != nil, !browser.safariStrings else { return .none }
        return mayRead(verdict, bundle: bundle, install: install) ? .gate : .none
    }

    /// Apps whose own web views (a Mail message, for example) are not browsing: dictation shapes text there as before.
    /// Used by dictation only; the readers decide with `browserKind`.
    static let webViewApps: Set<String> = [
        "com.apple.mail", "com.apple.notes", "com.apple.mobilesms", "com.apple.textedit", "com.apple.ical",
        "com.apple.reminders"
    ]

    /// Whether dictation treats this app as a browser: a listed browser by bundle or prefix, or any focused field
    /// inside a web area in an app not known to show only its own content.
    static func dictationTreatsAsBrowser(bundle: String?, focusInWebArea: Bool) -> Bool {
        if isBrowser(bundle) { return true }
        guard focusInWebArea else { return false }
        guard let bundle else { return true }
        return !webViewApps.contains(bundle.lowercased())
    }

    /// The whole dictation decision, as the formatter makes it: the seam the tests drive.
    static func dictationAllowed(bundle: String?, focusInWebArea: Bool, windowRead: Bool, signal: Signal) -> Bool {
        let browser = dictationTreatsAsBrowser(bundle: bundle, focusInWebArea: focusInWebArea)
        return dictationContextAllowed(browser: browser, windowRead: windowRead, signal: signal)
    }

    // MARK: Callers

    /// True when any signal says the window may be private. Never proof of an ordinary window.
    static func isPrivate(title: String, privateFlag: Bool, incognitoFlag: Bool, buttons: [Button]) -> Bool {
        var controls = [Control]()
        for button in buttons {
            controls.append(Control(role: button.role, identifier: button.identifier, title: button.title,
                                    description: button.description, inPage: false))
        }
        let evidence = Evidence(privateFlag: privateFlag, incognitoFlag: incognitoFlag, title: title, controls: controls)
        return judge(evidence, bundle: nil, language: nil).signal == .privateWindow
    }

    /// Dictation context (field label, nearby buttons, page host) may be read only from a window that was read, and
    /// for a browser only from one confirmed not private. Otherwise dictation is literal: nothing is read, rewritten
    /// or sent to any model.
    static func dictationContextAllowed(browser: Bool, windowRead: Bool, signal: Signal) -> Bool {
        guard windowRead, signal != .privateWindow else { return false }
        return !browser || signal == .notPrivate
    }

    /// How many toolbar buttons are read before the window is refused as unchecked.
    static let buttonCap = 200

    static let sentence = "I do not read private browser windows. Chrome does not always say when a window is private, so I also refuse when its title or toolbar looks private."
}
