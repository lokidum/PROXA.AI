import Foundation

/// The layered private-window rule (core/PrivateWindow.swift) and the dictation context rule, on values and fixture
/// trees only. Nothing here reads a live window.
func checkPrivateWindowSignals() {
    checkSafariStringTable()
    checkSafariLanguages()
    checkSignalTable()
    checkCombineRule()
    checkGatherTree()
    checkMayRead()
    checkPageStamp()
    checkChromiumStrings()
    checkChromiumLanguages()
    checkUnknownBrowsers()
    checkDictationContext()
}

private typealias Control = PrivateWindow.Control

/// A browser control outside the page. `toolbar` puts it under the toolbar, away from any tab or bookmarks bar.
private func chrome(_ role: String, id: String = "", title: String = "", description: String = "",
                    toolbar: Bool = false) -> Control {
    Control(role: role, identifier: id, title: title, description: description, inPage: false, inToolbar: toolbar)
}

private func page(_ role: String, id: String = "", title: String = "", description: String = "") -> Control {
    Control(role: role, identifier: id, title: title, description: description, inPage: true)
}

private let safari = "com.apple.Safari"
private let chromeApp = "com.google.Chrome"
private let braveApp = "com.brave.Browser"

/// A copy of the browser at the version each table was made from, shipping exactly the table's locales.
private func covered(_ key: String) -> PrivateWindow.Install {
    PrivateWindow.Install(version: PrivateWindow.chromium[key]?.version, locales: PrivateWindow.chromiumLocales(key))
}
private let addressID = SafariWeb.addressFieldIdentifier
private let address = chrome("AXTextField", id: addressID, description: "smart search field", toolbar: true)
private let picker = chrome("AXPopUpButton", description: "Tab Group picker")

private func evidence(flag: Bool? = nil, incognito: Bool? = nil, title: String = "Example", identifier: String = "",
                      _ controls: [Control], complete: Bool = true) -> PrivateWindow.Evidence {
    PrivateWindow.Evidence(privateFlag: flag, incognitoFlag: incognito, title: title, identifier: identifier,
                           controls: controls, complete: complete)
}

// MARK: The generated Safari strings

private func checkSafariStringTable() {
    let table = PrivateWindow.safari
    check(table.count >= 40, "the Safari strings cover about 45 languages")
    check(PrivateWindow.decode("a<U+00A0>b") == "a\u{00A0}b", "an escaped character is decoded")
    check(PrivateWindow.decode("a<U+zz>b") == "a<U+zz>b", "a broken escape is kept as text")
    let needed = ["address", "addressPrivate", "picker", "pickerTemplate", "privateBrowsing"]
    let browser = PrivateWindow.browser(safari)
    for (language, values) in table {
        for name in needed { check(values[name]?.isEmpty == false, "Safari " + language + " has " + name) }
        let normal = values["address"] ?? ""
        let hidden = values["addressPrivate"] ?? ""
        check(normal != hidden, "Safari " + language + ": the two address strings differ")
        check(!PrivateWindow.privateText(normal, browser), "Safari " + language + ": the ordinary address string has no private word")
        check(PrivateWindow.privateText(hidden, browser), "Safari " + language + ": the private address string is a private signal")
        check(!PrivateWindow.privateText(values["picker"] ?? "", browser), "Safari " + language + ": the picker label has no private word")
        check(values["pickerTemplate"]?.contains("%@") == true, "Safari " + language + ": the picker template has a placeholder")
        check(PrivateWindow.privateText(values["privateBrowsing"] ?? "", browser), "Safari " + language + ": Private Browsing is private")
        // The ordinary address string, read from the toolbar in this language, confirms one source.
        let field = chrome("AXTextField", id: addressID, description: normal, toolbar: true)
        check(PrivateWindow.addressSignal([field], browser, language: language) == .notPrivate, "Safari " + language + ": address confirms")
        let shut = chrome("AXTextField", id: addressID, description: hidden, toolbar: true)
        check(PrivateWindow.addressSignal([shut], browser, language: language) == .privateWindow, "Safari " + language + ": private address")
    }
    let text = SafariPrivateStrings.table
    let dashes = text.unicodeScalars.contains { $0.value >= 0x2010 && $0.value <= 0x2015 }
    check(!dashes, "the generated table holds no dash characters")
}

private func checkSafariLanguages() {
    let cases: [([String], String?)] = [
        (["en-AU"], "en_AU"), (["en-US"], "en"), (["en"], "en"), (["de-DE"], "de"), (["fr-CA"], "fr_CA"),
        (["zh-Hans-CN"], "zh_CN"), (["zh-Hant-TW"], "zh_TW"), (["zh-Hant-HK"], "zh_HK"), (["pt-BR"], "pt"),
        (["pt-PT"], "pt_PT"), (["es-MX"], "es_419"), (["es-ES"], "es"), (["nb-NO"], "no"), (["ja-JP"], "ja"),
        (["xx"], nil), (["xx", "fr-FR"], "fr"), ([], nil), ([""], nil),
    ]
    for (preferences, expected) in cases {
        let found: String? = PrivateWindow.safariLanguage(preferences: preferences)
        check(found == expected, "Safari language for " + preferences.joined(separator: ","))
    }
}

// MARK: The signal table

private struct Row {
    let name: String
    let bundle: String?
    let language: String?
    let evidence: PrivateWindow.Evidence
    let expected: PrivateWindow.Signal
}

private func checkSignalTable() {
    let rows: [Row] = [
        // Safari: the false flag and the toolbar address field, both from outside the page.
        Row(name: "flag, address and picker agree", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, picker]), expected: .notPrivate),
        Row(name: "flag and address agree", bundle: safari, language: "en", evidence: evidence(flag: false, [address]), expected: .notPrivate),
        Row(name: "the picker never confirms: address and picker with no flag", bundle: safari, language: "en",
            evidence: evidence([address, picker]), expected: .unknown),
        Row(name: "the picker never confirms: flag and picker with no address", bundle: safari, language: "en",
            evidence: evidence(flag: false, [picker]), expected: .unknown),
        Row(name: "one false flag alone", bundle: safari, language: "en", evidence: evidence(flag: false, []), expected: .unknown),
        Row(name: "both false flags are still one source", bundle: safari, language: "en",
            evidence: evidence(flag: false, incognito: false, []), expected: .unknown),
        Row(name: "the address field alone", bundle: safari, language: "en", evidence: evidence([address]), expected: .unknown),
        Row(name: "an incomplete read", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, picker], complete: false), expected: .unknown),
        Row(name: "a true flag", bundle: safari, language: "en", evidence: evidence(flag: true, [address, picker]), expected: .privateWindow),
        Row(name: "a true incognito flag", bundle: safari, language: "en",
            evidence: evidence(flag: false, incognito: true, [address, picker]), expected: .privateWindow),
        Row(name: "the private address description", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "smart search field in a private window"), picker]),
            expected: .privateWindow),
        Row(name: "the private address description in any language", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "intelligentes Suchfeld in einem privaten Fenster"), picker]),
            expected: .privateWindow),
        Row(name: "the window title", bundle: safari, language: "en",
            evidence: evidence(flag: false, title: "Example, Private Browsing", [address, picker]), expected: .privateWindow),
        Row(name: "a Japanese private title", bundle: safari, language: "en",
            evidence: evidence(flag: false, title: "例、プライベートブラウズ", [address, picker]), expected: .privateWindow),
        Row(name: "a German private title", bundle: safari, language: "en",
            evidence: evidence(flag: false, title: "Beispiel, „Privates Surfen“", [address, picker]), expected: .privateWindow),
        Row(name: "a page title with a private word", bundle: safari, language: "en",
            evidence: evidence(flag: false, title: "Private equity news", [address, picker]), expected: .privateWindow),
        Row(name: "the window identifier", bundle: safari, language: "en",
            evidence: evidence(flag: false, identifier: "PrivateBrowsingWindow", [address, picker]), expected: .privateWindow),
        Row(name: "the German strings in a German Safari", bundle: safari, language: "de",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "Intelligentes Suchfeld", toolbar: true),
                                             chrome("AXPopUpButton", description: "Tabgruppenauswahl")]), expected: .notPrivate),
        Row(name: "the picker template with a group name", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXPopUpButton", description: "Tab Group picker, Work Tab Group is currently selected")]),
            expected: .unknown),

        // The reviewer's rows: the picker can be copied, so none of these may confirm.
        Row(name: "review: false flag and a tab titled Tab Group picker, no address field", bundle: safari, language: "en",
            evidence: evidence(flag: false, title: "Tab Group picker", [chrome("AXRadioButton", title: "Tab Group picker")]),
            expected: .unknown),
        Row(name: "review: false flag and a bookmark named by the picker template", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXButton", title: "Tab Group picker, Work Tab Group is currently selected")]),
            expected: .unknown),
        Row(name: "review: ordinary address and an extension button described Tab Group picker", bundle: safari, language: "en",
            evidence: evidence([address, chrome("AXButton", description: "Tab Group picker", toolbar: true)]), expected: .unknown),
        Row(name: "review: ordinary address and the picker for a Work group", bundle: safari, language: "en",
            evidence: evidence([address, chrome("AXPopUpButton", description: "Tab Group picker, Work Tab Group is currently selected")]),
            expected: .unknown),

        // The address field must be an AXTextField with the identifier, inside the toolbar.
        Row(name: "near miss: the address field outside the toolbar", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "smart search field")]), expected: .unknown),
        Row(name: "near miss: the address field as a search field", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXSearchField", id: addressID, description: "smart search field", toolbar: true)]),
            expected: .unknown),
        Row(name: "near miss: the address field as a combo box", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXComboBox", id: addressID, description: "smart search field", toolbar: true)]),
            expected: .unknown),
        Row(name: "a private address description outside the toolbar is still private", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "smart search field in a private window")]),
            expected: .privateWindow),
        Row(name: "the picker template naming a Private group", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, chrome("AXPopUpButton", description: "Tab Group picker, Private Tab Group is currently selected")]),
            expected: .privateWindow),
        Row(name: "a private word on a toolbar button", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, picker, chrome("AXButton", title: "Private")]), expected: .privateWindow),

        // Near misses: none of these may confirm, and none of them is private.
        Row(name: "near miss: address in another case", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "Smart Search Field", toolbar: true)]), expected: .unknown),
        Row(name: "near miss: address with a trailing space", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "smart search field ", toolbar: true)]), expected: .unknown),
        Row(name: "near miss: address string in the title, not the description", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, title: "smart search field", toolbar: true)]), expected: .unknown),
        Row(name: "near miss: address with another identifier", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: "SEARCH_FIELD", description: "smart search field", toolbar: true)]), expected: .unknown),
        Row(name: "near miss: address as a button", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXButton", id: addressID, description: "smart search field", toolbar: true)]), expected: .unknown),
        Row(name: "near miss: two address fields", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, address]), expected: .unknown),
        Row(name: "near miss: English address in a French Safari", bundle: safari, language: "fr",
            evidence: evidence(flag: false, [address]), expected: .unknown),
        Row(name: "near miss: no language", bundle: safari, language: nil, evidence: evidence(flag: false, [address, picker]), expected: .unknown),
        Row(name: "near miss: the picker template with no name", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXPopUpButton", description: "Tab Group picker,  Tab Group is currently selected")]),
            expected: .unknown),
        Row(name: "near miss: the picker as static text", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXStaticText", description: "Tab Group picker")]), expected: .unknown),
        // Static text in the window's own chrome is read for private words since the audit fixes review: refuses more.
        Row(name: "Private as static text in the window chrome", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, chrome("AXStaticText", title: "Private")]), expected: .privateWindow),
        Row(name: "near miss: ordinary static text in the window chrome", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, chrome("AXStaticText", title: "Favourites")]), expected: .notPrivate),

        // Hostile pages: page-authored text never confirms, and can only ever add a private signal.
        Row(name: "hostile: a page faking the address field", bundle: safari, language: "en",
            evidence: evidence(flag: false, [page("AXTextField", id: addressID, description: "smart search field")]), expected: .unknown),
        Row(name: "hostile: a page faking the picker", bundle: safari, language: "en",
            evidence: evidence(flag: false, [page("AXPopUpButton", description: "Tab Group picker")]), expected: .unknown),
        Row(name: "hostile: a page faking both", bundle: safari, language: "en",
            evidence: evidence([page("AXTextField", id: addressID, description: "smart search field"),
                                page("AXPopUpButton", description: "Tab Group picker")]), expected: .unknown),
        Row(name: "hostile: a page element named Private cannot flip a private window", bundle: safari, language: "en",
            evidence: evidence(flag: true, [address, picker, page("AXButton", title: "Private")]), expected: .privateWindow),
        Row(name: "hostile: a page element named Private in a private window with ordinary toolbar strings", bundle: safari, language: "en",
            evidence: evidence(flag: false, [chrome("AXTextField", id: addressID, description: "smart search field in a private window"),
                                             page("AXButton", title: "Not private")]), expected: .privateWindow),
        Row(name: "hostile: a page element named Private refuses an ordinary window", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, picker, page("AXLink", title: "Private")]), expected: .privateWindow),
        Row(name: "hostile: a page identifier", bundle: safari, language: "en",
            evidence: evidence(flag: false, [address, picker, page("AXButton", id: "incognito-banner")]), expected: .privateWindow),

        // Chrome: no profile identifier is known, so it is never confirmed.
        Row(name: "Chrome with both flags false", bundle: chromeApp, language: "en",
            evidence: evidence(flag: false, incognito: false, title: "Cats - Google Chrome", [chrome("AXPopUpButton", title: "Sam")]),
            expected: .unknown),
        Row(name: "Chrome with Safari's strings", bundle: chromeApp, language: "en",
            evidence: evidence(flag: false, [address, picker]), expected: .unknown),
        Row(name: "Chrome Incognito avatar", bundle: chromeApp, language: "en",
            evidence: evidence([chrome("AXPopUpButton", title: "Incognito (2)")]), expected: .privateWindow),
        Row(name: "Chrome Incognito page", bundle: chromeApp, language: "en",
            evidence: evidence(title: "New Tab - Google Chrome", [page("AXStaticText", title: "x"), page("AXLink", title: "You’re Incognito")]),
            expected: .privateWindow),
        Row(name: "Chrome Guest avatar", bundle: chromeApp, language: "en",
            evidence: evidence([chrome("AXButton", description: "Guest")]), expected: .privateWindow),
        Row(name: "Chrome Profiles menu tick is not read", bundle: chromeApp, language: "en",
            evidence: evidence(flag: false, [chrome("AXMenuButton", title: "Sam")]), expected: .unknown),

        // Brave, Edge, Firefox, Arc and an unknown app.
        Row(name: "Brave Tor window", bundle: "com.brave.Browser", language: "en",
            evidence: evidence(title: "New Private Window with Tor", []), expected: .privateWindow),
        Row(name: "Brave Tor as a whole word", bundle: "com.brave.Browser", language: "en",
            evidence: evidence(title: "Tor - Brave", []), expected: .privateWindow),
        Row(name: "near miss: Brave Editor is not Tor", bundle: "com.brave.Browser", language: "en",
            evidence: evidence(flag: false, title: "Editor - Brave", []), expected: .unknown),
        Row(name: "Edge InPrivate", bundle: "com.microsoft.edgemac", language: "en",
            evidence: evidence(title: "Bing - [InPrivate]", []), expected: .privateWindow),
        Row(name: "Firefox is never confirmed", bundle: "org.mozilla.firefox", language: "en",
            evidence: evidence(flag: false, incognito: false, [address, picker]), expected: .unknown),
        Row(name: "Firefox Private Browsing", bundle: "org.mozilla.firefox", language: "en",
            evidence: evidence(title: "Mozilla Firefox Private Browsing", []), expected: .privateWindow),
        Row(name: "Arc is never confirmed", bundle: "company.thebrowser.Browser", language: "en",
            evidence: evidence(flag: false, incognito: false, [address, picker]), expected: .unknown),
        Row(name: "an unknown app is never confirmed", bundle: "com.example.app", language: "en",
            evidence: evidence(flag: false, [address, picker]), expected: .unknown),
        Row(name: "near miss: Gastronomy is not a guest", bundle: chromeApp, language: "en",
            evidence: evidence(title: "Gastronomy guide", []), expected: .unknown),
    ]
    for row in rows {
        let found = PrivateWindow.judge(row.evidence, bundle: row.bundle, language: row.language)
        check(found.signal == row.expected, "private window rule: " + row.name)
    }
    let firefox: PrivateWindow.Browser? = PrivateWindow.browser("org.mozilla.firefox")
    check(firefox?.confirmable == false, "the Firefox table never confirms")
    check(PrivateWindow.browser("company.thebrowser.Browser")?.confirmable == false, "the Arc table never confirms")
    check(PrivateWindow.browser("COM.APPLE.SAFARI")?.name == "Safari", "bundle identifiers match in any case")
    check(PrivateWindow.isBrowser("com.brave.Browser") && !PrivateWindow.isBrowser("com.apple.TextEdit"), "browsers are listed")
    // Channels and builds not listed by name are matched by bundle prefix.
    let prefixed: [(String, String)] = [
        ("org.torproject.torbrowser", "Privacy browser"), ("net.mullvad.mullvadbrowser", "Privacy browser"),
        ("io.gitlab.librewolf-community.librewolf", "Privacy browser"), ("org.mozilla.librewolf", "Firefox"),
        ("com.operasoftware.OperaGX", "Other browser"), ("com.microsoft.edgemac.Canary", "Edge"),
        ("com.google.chrome.for.testing", "Chrome"), ("com.kagi.kagimacOS", "Other browser"),
        ("com.apple.Safari.WebApp.1234ABCD", "Safari web app"), ("com.vivaldi.Vivaldi", "Other browser"),
        ("com.brave.Browser.nightly", "Brave"), ("company.thebrowser.dia", "Arc"),
    ]
    for (bundle, name) in prefixed {
        check(PrivateWindow.browser(bundle)?.name == name, "browser by prefix: " + bundle)
    }
    for bundle in ["com.apple.SafariTechnologyPreview", "com.apple.Safari"] {
        check(PrivateWindow.browser(bundle)?.name == "Safari", "Safari by exact bundle: " + bundle)
    }
    for bundle in ["com.apple.mail", "com.google.drivefs", "com.apple.safarifoo", "org.torprojectx"] {
        check(!PrivateWindow.isBrowser(bundle), "not a browser: " + bundle)
    }
    let webApp = PrivateWindow.judge(evidence(flag: false, [address, picker]), bundle: "com.apple.Safari.WebApp.1", language: "en")
    check(webApp.signal == .unknown, "a Safari web app is never confirmed")
    let tor = PrivateWindow.judge(evidence(flag: false, incognito: false, [address]), bundle: "org.torproject.torbrowser", language: "en")
    check(tor.signal == .unknown, "Tor Browser is never confirmed")
}

// MARK: The rule itself

private func checkCombineRule() {
    let sources = PrivateWindow.Source.allCases.filter(\.mayConfirm)
    check(Set(sources) == [.flag, .addressField], "only the flags and the address field may confirm, and both must")
    let all = PrivateWindow.Source.allCases
    for first in all {
        for second in all where second != first {
            let said: [PrivateWindow.Source: PrivateWindow.Signal] = [first: .notPrivate, second: .notPrivate]
            let found = PrivateWindow.combine(said, complete: true, confirmable: true)
            let expected: PrivateWindow.Signal = first.mayConfirm && second.mayConfirm ? .notPrivate : .unknown
            check(found == expected, "two sources " + first.rawValue + " and " + second.rawValue)
            var withPrivate = said
            for third in all where third != first && third != second { withPrivate[third] = .privateWindow }
            check(PrivateWindow.combine(withPrivate, complete: true, confirmable: true) == .privateWindow, "any private wins")
            check(PrivateWindow.combine(said, complete: false, confirmable: true) != .notPrivate, "incomplete never confirms")
            check(PrivateWindow.combine(said, complete: true, confirmable: false) != .notPrivate, "an unconfirmable browser never confirms")
        }
    }
    check(PrivateWindow.isPrivate(title: "Cats", privateFlag: false, incognitoFlag: false, buttons: []) == false,
          "the button form still refuses only on a signal")
}

// MARK: Reading a fixture tree

private final class Tree: WebAXReading {
    var strings: [Int: [String: String]] = [:]
    var bools: [Int: [String: Bool]] = [:]
    var parents: [Int: Int] = [:]
    var kids: [Int: [Int]] = [:]
    var cut = Set<Int>()
    var broken = false
    var reads: [(Int, String)] = []
    private var next = 0

    func add(_ parent: Int?, _ role: String, _ more: [String: String] = [:], flags: [String: Bool] = [:]) -> Int {
        let node = next
        next += 1
        var values = more
        values["AXRole"] = role
        strings[node] = values
        bools[node] = flags
        if let parent {
            parents[node] = parent
            kids[parent, default: []].append(node)
        }
        return node
    }
    func string(_ node: Int, _ key: String) -> String? {
        reads.append((node, key))
        return strings[node]?[key]
    }
    func bool(_ node: Int, _ key: String) -> Bool? { bools[node]?[key] }
    func parent(_ node: Int) -> Int? { parents[node] }
    func children(_ node: Int) -> [Int] { kids[node] ?? [] }
    func allChildren(_ node: Int) -> [Int]? { cut.contains(node) ? nil : children(node) }
    var failed: Bool { broken }
}

private func safariTree(flag: Bool? = false) -> (tree: Tree, window: Int, toolbar: Int, area: Int) {
    let tree = Tree()
    var flags: [String: Bool] = [:]
    if let flag { flags["AXPrivateBrowsing"] = flag }
    let window = tree.add(nil, "AXWindow", ["AXTitle": "Example"], flags: flags)
    let toolbar = tree.add(window, "AXToolbar")
    _ = tree.add(toolbar, "AXTextField", ["AXIdentifier": addressID, "AXDescription": "smart search field", "AXValue": "https://secret.example/"])
    _ = tree.add(toolbar, "AXPopUpButton", ["AXDescription": "Tab Group picker"])
    let area = tree.add(tree.add(window, "AXScrollArea"), "AXWebArea", ["AXURL": "https://www.example.com/"])
    _ = tree.add(area, "AXButton", ["AXTitle": "Sign in"])
    return (tree, window, toolbar, area)
}

private func checkGatherTree() {
    let plain = safariTree()
    let seen = PrivateWindow.verdict(plain.tree, window: plain.window, bundle: safari, language: "en")
    check(seen.signal == .notPrivate, "a fixture Safari window is confirmed")
    check(!plain.tree.reads.contains { $0.1 == "AXValue" }, "no value is read for the private check")

    let hostile = safariTree(flag: nil)
    let fake = hostile.tree.add(hostile.area, "AXGroup")
    _ = hostile.tree.add(fake, "AXTextField", ["AXIdentifier": addressID, "AXDescription": "smart search field"])
    hostile.tree.strings[hostile.toolbar + 1]?["AXDescription"] = "address"
    check(PrivateWindow.verdict(hostile.tree, window: hostile.window, bundle: safari, language: "en").signal == .unknown,
          "a page faking the address description does not count")

    let named = safariTree()
    _ = named.tree.add(named.area, "AXButton", ["AXTitle": "Private"])
    check(PrivateWindow.verdict(named.tree, window: named.window, bundle: safari, language: "en").signal == .privateWindow,
          "a page element named Private refuses")

    let shut = safariTree(flag: true)
    shut.tree.reads = []
    check(PrivateWindow.verdict(shut.tree, window: shut.window, bundle: safari, language: "en").signal == .privateWindow,
          "a private flag is private")
    check(shut.tree.reads.allSatisfy { $0.0 == shut.window }, "nothing below a window that says private is read")

    let sheet = safariTree()
    let panel = sheet.tree.add(sheet.window, "AXSheet", ["AXTitle": "Use strong password"])
    let secret = sheet.tree.add(panel, "AXTextField", ["AXDescription": "Suggested password"])
    sheet.tree.reads = []
    _ = PrivateWindow.verdict(sheet.tree, window: sheet.window, bundle: safari, language: "en")
    let sheetKeys = Set(sheet.tree.reads.filter { $0.0 == panel || $0.0 == secret }.map(\.1))
    check(sheetKeys.isSubset(of: ["AXRole"]), "a sheet is never read for labels")

    let secure = safariTree()
    let password = secure.tree.add(secure.toolbar, "AXTextField", ["AXSubrole": "AXSecureTextField", "AXTitle": "Private"])
    secure.tree.reads = []
    _ = PrivateWindow.verdict(secure.tree, window: secure.window, bundle: safari, language: "en")
    check(!secure.tree.reads.contains { $0.0 == password && $0.1 == "AXTitle" }, "a secure field is not read for labels")

    let cutList = safariTree()
    cutList.tree.cut = [cutList.toolbar]
    check(PrivateWindow.verdict(cutList.tree, window: cutList.window, bundle: safari, language: "en").signal == .unknown,
          "a toolbar whose children could not all be listed is incomplete")

    let failing = safariTree()
    failing.tree.broken = true
    check(PrivateWindow.verdict(failing.tree, window: failing.window, bundle: safari, language: "en").signal == .unknown,
          "a reading with a failed read is incomplete")

    let crowded = safariTree()
    for _ in 0..<(PrivateWindow.chromeBudget + 10) { _ = crowded.tree.add(crowded.toolbar, "AXGroup") }
    check(PrivateWindow.verdict(crowded.tree, window: crowded.window, bundle: safari, language: "en").signal == .unknown,
          "a toolbar past the budget is incomplete")

    let longPage = safariTree()
    for _ in 0..<(PrivateWindow.pageBudget + 10) { _ = longPage.tree.add(longPage.area, "AXStaticText") }
    check(PrivateWindow.verdict(longPage.tree, window: longPage.window, bundle: safari, language: "en").signal == .notPrivate,
          "a long page is scanned within its budget and does not make the toolbar incomplete")

    let noFlagTree = safariTree(flag: nil)
    check(BrowserPrivacy.of(noFlagTree.tree, window: noFlagTree.window, bundle: safari, language: "en") == .unknown,
          "BrowserPrivacy uses the same rule: without the flag, the address field and picker are not enough")
    check(BrowserPrivacy.of(plain.tree, window: plain.window, bundle: safari, language: "en") == .normal,
          "BrowserPrivacy confirms the flag and the toolbar address field")

    // The address field under a tab bar, a bookmarks bar or a list is not the address field.
    for (role, identifier) in [("AXTabGroup", ""), ("AXGroup", "FavoritesBar"), ("AXGroup", "BookmarksBar"),
                               ("AXList", ""), ("AXGroup", "ExtensionsToolbarItems"), ("AXRadioGroup", "")] {
        let barred = Tree()
        let window = barred.add(nil, "AXWindow", ["AXTitle": "Example"], flags: ["AXPrivateBrowsing": false])
        let toolbar = barred.add(window, "AXToolbar")
        let holder = barred.add(toolbar, role, ["AXIdentifier": identifier])
        _ = barred.add(holder, "AXTextField", ["AXIdentifier": addressID, "AXDescription": "smart search field"])
        let found = PrivateWindow.verdict(barred, window: window, bundle: safari, language: "en").signal
        check(found == .unknown, "an address field under " + role + " " + identifier + " does not confirm")
    }
    let nested = Tree()
    let nestedWindow = nested.add(nil, "AXWindow", ["AXTitle": "Example"], flags: ["AXPrivateBrowsing": false])
    let nestedGroup = nested.add(nested.add(nestedWindow, "AXToolbar"), "AXGroup")
    _ = nested.add(nestedGroup, "AXTextField", ["AXIdentifier": addressID, "AXDescription": "smart search field"])
    check(PrivateWindow.verdict(nested, window: nestedWindow, bundle: safari, language: "en").signal == .notPrivate,
          "an address field in a plain group in the toolbar confirms")
    let outside = Tree()
    let outsideWindow = outside.add(nil, "AXWindow", ["AXTitle": "Example"], flags: ["AXPrivateBrowsing": false])
    _ = outside.add(outside.add(outsideWindow, "AXGroup"), "AXTextField", ["AXIdentifier": addressID, "AXDescription": "smart search field"])
    check(PrivateWindow.verdict(outside, window: outsideWindow, bundle: safari, language: "en").signal == .unknown,
          "an address field outside the toolbar does not confirm")

    // Any other app is judged by its window's own values; a browser by the full read.
    let native = Tree()
    let nativeWindow = native.add(nil, "AXWindow", ["AXTitle": "Notes"])
    let nativeSeen = PrivateWindow.windowVerdict(native, window: nativeWindow, bundle: "com.apple.TextEdit", language: "en")
    let anyMac = PrivateWindow.Install(version: nil, locales: nil)
    check(nativeSeen.signal == .unknown && nativeSeen.complete, "a native window with no private signal is complete")
    check(PrivateWindow.mayRead(nativeSeen, bundle: "com.apple.TextEdit", install: anyMac), "a native window may be read")
    native.broken = true
    let nativeFailed = PrivateWindow.windowVerdict(native, window: nativeWindow, bundle: "com.apple.TextEdit", language: "en")
    check(!PrivateWindow.mayRead(nativeFailed, bundle: "com.apple.TextEdit", install: anyMac),
          "a native window read that failed may not be read")
    let titled = Tree()
    let titledWindow = titled.add(nil, "AXWindow", ["AXTitle": "Private notes"])
    let titledSeen = PrivateWindow.windowVerdict(titled, window: titledWindow, bundle: "com.apple.TextEdit", language: "en")
    check(titledSeen.signal == .unknown && !titled.reads.contains { $0.1 == "AXTitle" },
          "a native window title is never read for the private check")
    let flagged = Tree()
    let flaggedWindow = flagged.add(nil, "AXWindow", flags: ["AXPrivateBrowsing": true])
    let flaggedSeen = PrivateWindow.windowVerdict(flagged, window: flaggedWindow, bundle: "com.example.app", language: "en")
    check(flaggedSeen.signal == .privateWindow, "a private flag on any app's window refuses")
    let unlisted = safariTree()
    let unlistedSeen = PrivateWindow.windowVerdict(unlisted.tree, window: unlisted.window, bundle: "com.example.browser",
                                                   language: "en", asBrowser: true)
    check(unlistedSeen.signal == .unknown && unlisted.tree.reads.contains { $0.1 == "AXTitle" },
          "an unlisted app treated as a browser gets the full read and is never confirmed")
    let marked = safariTree()
    _ = marked.tree.add(marked.area, "AXButton", ["AXTitle": "Private"])
    check(PrivateWindow.windowVerdict(marked.tree, window: marked.window, bundle: "com.example.browser", language: "en",
                                      asBrowser: true).signal == .privateWindow, "an unlisted browser still refuses on a private word")
}

// MARK: Who may read

private func checkMayRead() {
    func verdict(_ signal: PrivateWindow.Signal, complete: Bool) -> PrivateWindow.Verdict {
        PrivateWindow.Verdict(signal: signal, sources: [:], complete: complete)
    }
    // Every row runs on a Mac whose language and browser versions the generated tables cover.
    func install(_ bundle: String?) -> PrivateWindow.Install {
        let key: String? = PrivateWindow.browser(bundle)?.chromium
        return covered(key ?? "chrome")
    }
    let rows: [(String, String?, PrivateWindow.Signal, Bool, Bool)] = [
        ("Safari confirmed", safari, .notPrivate, true, true),
        ("Safari unknown, complete", safari, .unknown, true, false),
        ("Safari private", safari, .privateWindow, true, false),
        ("Chrome unknown, complete, no private signal", chromeApp, .unknown, true, true),
        ("Chrome unknown, incomplete", chromeApp, .unknown, false, false),
        ("Chrome private", chromeApp, .privateWindow, true, false),
        ("Chrome for Testing as Chrome", "com.google.chrome.for.testing", .unknown, true, true),
        ("Brave unknown, complete", "com.brave.Browser", .unknown, true, true),
        ("Edge has no generated strings, so it refuses", "com.microsoft.edgemac", .unknown, true, false),
        ("Edge Canary unknown, complete", "com.microsoft.edgemac.Canary", .unknown, true, false),
        ("ChatGPT Atlas", "com.openai.atlas", .unknown, true, false),
        ("Perplexity Comet", "ai.perplexity.comet", .unknown, true, false),
        ("Waterfox", "net.waterfox.waterfox", .unknown, true, false),
        ("Yandex Browser", "ru.yandex.desktop.yandex-browser", .unknown, true, false),
        ("Naver Whale", "com.naver.Whale", .unknown, true, false),
        ("SigmaOS", "com.sigmaos.sigmaos.macos", .unknown, true, false),
        ("Sidekick", "com.pushplaylabs.sidekick", .unknown, true, false),
        ("Helium", "net.imput.helium", .unknown, true, false),
        ("Floorp", "app.floorp.floorp", .unknown, true, false),
        ("Firefox unknown, complete", "org.mozilla.firefox", .unknown, true, false),
        ("Arc unknown, complete", "company.thebrowser.Browser", .unknown, true, false),
        ("Tor Browser unknown, complete", "org.torproject.torbrowser", .unknown, true, false),
        ("a Safari web app unknown, complete", "com.apple.Safari.WebApp.1", .unknown, true, false),
        ("TextEdit, complete", "com.apple.TextEdit", .unknown, true, true),
        ("TextEdit, failed", "com.apple.TextEdit", .unknown, false, false),
        ("TextEdit with a private signal", "com.apple.TextEdit", .privateWindow, true, false),
        ("no bundle, complete", nil, .unknown, true, true),
    ]
    for (name, bundle, signal, complete, expected) in rows {
        let found = PrivateWindow.mayRead(verdict(signal, complete: complete), bundle: bundle, install: install(bundle))
        check(found == expected, "may read: " + name)
    }
    var unknownBrowser = verdict(.unknown, complete: true)
    unknownBrowser.unknownBrowser = true
    check(!PrivateWindow.mayRead(unknownBrowser, bundle: "com.example.app", install: covered("chrome")),
          "may read: an unknown browser is never read")

    // Chrome and Brave proceed on unknown only where the table holds every locale the running copy ships and the
    // running version is within the margin. The Mac's own language plays no part: an Irish or Welsh Mac is fine.
    let complete = verdict(.unknown, complete: true)
    let recordedVersion = PrivateWindow.chromium["chrome"]?.version
    let recorded = PrivateWindow.major(recordedVersion) ?? 0
    let margin = PrivateWindow.chromiumMargin
    let table = PrivateWindow.chromiumLocales("chrome")
    let installs: [(String, Set<String>?, String?, Bool)] = [
        ("the recorded version", table, recordedVersion, true),
        ("the margin behind", table, String(recorded - margin) + ".0.0.0", true),
        ("one past the margin behind", table, String(recorded - margin - 1) + ".0.0.0", false),
        ("a much older version", table, "120.0.1.2", false),
        ("the margin ahead", table, String(recorded + margin) + ".0.0.0", true),
        ("one past the margin", table, String(recorded + margin + 1) + ".0.0.0", false),
        ("no version", table, nil, false),
        ("an unreadable version", table, "beta", false),
        ("a copy shipping Irish, which the table lacks", table.union(["ga"]), recordedVersion, false),
        ("a copy shipping Icelandic", ["en", "is"], recordedVersion, false),
        ("a copy shipping only English and Polish", ["en", "pl"], recordedVersion, true),
        ("a gender pack counts as its base locale", ["en", "de_FEMININE"], recordedVersion, true),
        ("a gender pack of a missing locale", ["en", "ga_FEMININE"], recordedVersion, false),
        ("locales that could not be read", nil, recordedVersion, false),
        ("no locales at all", [], recordedVersion, false),
    ]
    for (name, locales, version, expected) in installs {
        let install = PrivateWindow.Install(version: version, locales: locales)
        check(PrivateWindow.mayRead(complete, bundle: chromeApp, install: install) == expected, "Chrome install: " + name)
    }
    let edge = PrivateWindow.Install(version: "159.0.1.2", locales: ["en"])
    check(!PrivateWindow.mayRead(complete, bundle: "com.microsoft.edgemac", install: edge), "Edge refuses in every language")

    // The locale set is read from the bundle on disk. Where Chrome or Brave is installed, its own set is covered.
    let installed = [("chrome", "/Applications/Google Chrome.app"), ("brave", "/Applications/Brave Browser.app")]
    for (key, path) in installed where FileManager.default.fileExists(atPath: path) {
        let app = URL(fileURLWithPath: path)
        let locales = PrivateWindow.bundleLocales(app: app)
        check((locales?.count ?? 0) >= 40, key + ": the installed copy's locale folders are read")
        check(locales.map { $0.isSubset(of: PrivateWindow.chromiumLocales(key)) } == true,
              key + ": every locale the installed copy ships is in the table")
    }
    check(PrivateWindow.bundleLocales(app: URL(fileURLWithPath: "/nonexistent/Example.app")) == nil,
          "a bundle that cannot be read has no locale set")

    // A helper is judged by the outermost app with a readable Info.plist; an iPhone or iPad app by its wrapper's.
    let files: Set<String> = [
        "/Applications/Foo.app/Contents/Info.plist",
        "/Applications/Foo.app/Contents/Frameworks/Foo Helper.app/Contents/Info.plist",
        "/Users/me/Apps/Bar.APP/Contents/Info.plist",
        "/Applications/Game.app/Wrapper/Game.app/Info.plist",
        "/Applications/Flat.app/Info.plist",
        "/Applications/Broken.app/Contents/Frameworks/Inner.app/Contents/Info.plist",
    ]
    let folders: [String: [String]] = ["/Applications/Game.app/Wrapper": ["Game.app", "Extra"]]
    let helpers: [(String, String, String)] = [
        ("/Applications/Foo.app/Contents/Frameworks/Foo Helper.app", "/Applications/Foo.app",
         "/Applications/Foo.app/Contents/Info.plist"),
        ("/Applications/Foo.app/Contents/Frameworks/X.framework/Helpers/Foo Helper (Renderer).app", "/Applications/Foo.app",
         "/Applications/Foo.app/Contents/Info.plist"),
        ("/Applications/Foo.app", "/Applications/Foo.app", "/Applications/Foo.app/Contents/Info.plist"),
        ("/Users/me/Apps/Bar.APP/Contents/MacOS/Bar", "/Users/me/Apps/Bar.APP", "/Users/me/Apps/Bar.APP/Contents/Info.plist"),
        ("an iPhone app's wrapper: /Applications/Game.app", "/Applications/Game.app",
         "/Applications/Game.app/Wrapper/Game.app/Info.plist"),
        ("/Applications/Game.app/Wrapper/Game.app", "/Applications/Game.app",
         "/Applications/Game.app/Wrapper/Game.app/Info.plist"),
        ("/Applications/Flat.app", "/Applications/Flat.app", "/Applications/Flat.app/Info.plist"),
        ("an outer app with no Info.plist: /Applications/Broken.app/Contents/Frameworks/Inner.app",
         "/Applications/Broken.app/Contents/Frameworks/Inner.app",
         "/Applications/Broken.app/Contents/Frameworks/Inner.app/Contents/Info.plist"),
        ("/Applications/Gone.app", "/Applications/Gone.app", "/Applications/Gone.app/Contents/Info.plist"),
        ("/usr/local/bin/tool", "/usr/local/bin/tool", "/usr/local/bin/tool/Contents/Info.plist"),
    ]
    for (name, expectedApp, expectedInfo) in helpers {
        let path = name.components(separatedBy: ": ").last ?? name
        let found = PrivateWindow.outermostApp(URL(fileURLWithPath: path), exists: { files.contains($0) },
                                               list: { folders[$0] ?? [] })
        check(found.app.path == expectedApp && found.info.path == expectedInfo, "outermost app: " + name)
    }
}

// MARK: The page stamp

/// `PrivateWindow.stamp`: the web readers' page stamp is issued on the shared gate for Chrome and Brave, on a
/// confirmed window for Safari, and never otherwise.
private func checkPageStamp() {
    let ordinary = evidence(flag: false, [chrome("AXTextField", description: "Address and search bar", toolbar: true)])
    func judged(_ e: PrivateWindow.Evidence, _ bundle: String) -> PrivateWindow.Verdict {
        PrivateWindow.judge(e, bundle: bundle, language: "en")
    }
    let chromeCovered = covered("chrome")
    let rows: [(String, PrivateWindow.Verdict, String, PrivateWindow.Install, Bool, PrivateWindow.Stamp)] = [
        ("Chrome covered, no private signal", judged(ordinary, chromeApp), chromeApp, chromeCovered, true, .gate),
        ("Chrome for Testing covered", judged(ordinary, "com.google.chrome.for.testing"), "com.google.chrome.for.testing",
         chromeCovered, true, .gate),
        ("Chrome with an English private label", judged(evidence([chrome("AXButton", description: "Incognito (2)")]), chromeApp),
         chromeApp, chromeCovered, true, .none),
        ("Chrome with a Czech private label", judged(evidence([chrome("AXButton", description: "Anonymní režim")]), chromeApp),
         chromeApp, chromeCovered, true, .none),
        ("Chrome with a Polish Guest label", judged(evidence([chrome("AXButton", description: "Gość")]), chromeApp),
         chromeApp, chromeCovered, true, .none),
        ("Chrome with a German private title", judged(evidence(title: "Beispiel (anonym)", []), chromeApp),
         chromeApp, chromeCovered, true, .none),
        ("Chrome with a true incognito flag", judged(evidence(incognito: true, []), chromeApp), chromeApp, chromeCovered, true, .none),
        ("Chrome, a version past the margin", judged(ordinary, chromeApp), chromeApp,
         PrivateWindow.Install(version: "999.0.0.0", locales: PrivateWindow.chromiumLocales("chrome")), true, .none),
        ("Chrome, no version", judged(ordinary, chromeApp), chromeApp,
         PrivateWindow.Install(version: nil, locales: PrivateWindow.chromiumLocales("chrome")), true, .none),
        ("Chrome, a locale the table lacks", judged(ordinary, chromeApp), chromeApp,
         PrivateWindow.Install(version: PrivateWindow.chromium["chrome"]?.version, locales: ["en", "ga"]), true, .none),
        ("Chrome, no install facts", judged(ordinary, chromeApp), chromeApp, PrivateWindow.Install(version: nil, locales: nil),
         true, .none),
        ("Chrome, an incomplete read", judged(evidence(flag: false, [], complete: false), chromeApp), chromeApp,
         chromeCovered, true, .none),
        ("Chrome, a failed read", judged(ordinary, chromeApp), chromeApp, chromeCovered, false, .none),
        ("Brave covered", judged(ordinary, braveApp), braveApp, covered("brave"), true, .gate),
        ("Brave with its private title", judged(evidence(title: "Example (Private)", []), braveApp), braveApp,
         covered("brave"), true, .none),
        ("Edge", judged(ordinary, "com.microsoft.edgemac"), "com.microsoft.edgemac",
         PrivateWindow.Install(version: "159.0.1.2", locales: ["en"]), true, .none),
        ("Safari unknown", judged(evidence(flag: false, []), safari), safari, chromeCovered, true, .none),
        ("Safari confirmed", judged(evidence(flag: false, [address]), safari), safari, chromeCovered, true, .confirmed),
        ("Safari confirmed but a read failed", judged(evidence(flag: false, [address]), safari), safari, chromeCovered, false, .none),
        ("Firefox", judged(ordinary, "org.mozilla.firefox"), "org.mozilla.firefox", chromeCovered, true, .none),
        ("Arc", judged(ordinary, "company.thebrowser.Browser"), "company.thebrowser.Browser", chromeCovered, true, .none),
        ("a native app", judged(evidence(flag: false, []), "com.apple.TextEdit"), "com.apple.TextEdit", chromeCovered, true, .none),
        ("no bundle", judged(ordinary, ""), "", chromeCovered, true, .none),
    ]
    for (name, verdict, bundle, install, read, expected) in rows {
        let found = PrivateWindow.stamp(verdict, bundle: bundle, install: install, read: read)
        check(found == expected, "page stamp: " + name)
        check(found.issued == (expected != .none), "page stamp issued: " + name)
    }
    check(judged(evidence(flag: false, [address]), safari).confirmed, "page stamp fixture: the Safari window is confirmed")
    // An unknown browser is never stamped, even under a listed bundle and with every other fact in its favour.
    var unknown = judged(ordinary, "com.example.newbrowser")
    unknown.unknownBrowser = true
    check(PrivateWindow.stamp(unknown, bundle: "com.example.newbrowser", install: chromeCovered, read: true) == .none,
          "page stamp: an unknown browser")
    var odd = judged(ordinary, chromeApp)
    odd.unknownBrowser = true
    check(PrivateWindow.stamp(odd, bundle: chromeApp, install: chromeCovered, read: true) == .none,
          "page stamp: anything marked an unknown browser")

    // Review of the audit fixes: short Guest and private labels with an Accessibility suffix on a button outside the
    // page (where the avatar button sits) are private. Polish, Czech, Ukrainian, Russian, Arabic, Indonesian, and
    // Brave's Arabic "Private".
    let suffixed: [(String, String)] = [
        ("Gość, przycisk", chromeApp), ("Host, tlačítko", chromeApp), ("Гість, кнопка", chromeApp),
        ("Гость, кнопка", chromeApp), ("Гость", chromeApp), ("ضيف, زر", chromeApp), ("Tamu, tombol", chromeApp),
        ("Tamu", chromeApp), ("خاص, زر", braveApp), ("Gość: 2 okna", chromeApp), ("Host | tlačítko", braveApp),
    ]
    for (label, bundle) in suffixed {
        for role in ["AXButton", "AXPopUpButton", "AXMenuButton"] {
            let inBar = judged(evidence([chrome(role, description: label, toolbar: true)]), bundle)
            check(inBar.signal == .privateWindow, "short label with a suffix on a toolbar " + role + ": " + label)
            // Toolbar position is unverified on a live Chrome: a button outside the page counts wherever it sits.
            let loose = judged(evidence([chrome(role, title: label)]), bundle)
            check(loose.signal == .privateWindow, "short label with a suffix on a button outside the toolbar: " + label)
        }
        check(PrivateWindow.stamp(judged(evidence([chrome("AXButton", description: label, toolbar: true)]), bundle),
                                  bundle: bundle, install: covered(bundle == braveApp ? "brave" : "chrome"), read: true) == .none,
              "no page stamp with a suffixed short label: " + label)
    }
    // Private strings drawn as static text, a group or an image in the window's own chrome are read too.
    let tree2 = Tree()
    for (role, key) in [("AXStaticText", "AXTitle"), ("AXStaticText", "AXDescription"), ("AXGroup", "AXDescription"),
                        ("AXGroup", "AXTitle"), ("AXImage", "AXDescription"), ("AXImage", "AXTitle")] {
        for label in ["Anonymní režim", "Incognito (2)", "Gość"] {
            let w = tree2.add(nil, "AXWindow", ["AXTitle": "Example Domain - Google Chrome"])
            let bar = tree2.add(w, "AXToolbar")
            _ = tree2.add(bar, "AXTextField", ["AXDescription": "Address and search bar"])
            _ = tree2.add(bar, role, [key: label])
            _ = tree2.add(w, "AXWebArea")
            let v = PrivateWindow.windowVerdict(tree2, window: w, bundle: chromeApp, language: "en")
            check(v.signal == .privateWindow, "a private string in the window chrome as " + role + " " + key + ": " + label)
            check(PrivateWindow.stamp(v, bundle: chromeApp, install: chromeCovered, read: true) == .none,
                  "no page stamp with a private string as " + role + ": " + label)
        }
    }
    // No value is ever read for this decision, in the chrome or the page: a value can hold what a person typed.
    let tree4 = Tree()
    let w4 = tree4.add(nil, "AXWindow", ["AXTitle": "Example Domain - Google Chrome"])
    let bar4 = tree4.add(w4, "AXToolbar")
    for role in ["AXStaticText", "AXGroup", "AXImage", "AXButton"] { _ = tree4.add(bar4, role, ["AXValue": "Incognito (2)"]) }
    _ = tree4.add(w4, "AXWebArea")
    _ = PrivateWindow.windowVerdict(tree4, window: w4, bundle: chromeApp, language: "en")
    check(!tree4.reads.contains { $0.1 == "AXValue" }, "the window chrome is read by title and description only, never a value")
    // Inside the page, static text and groups stay unread: only Chrome's own headline counts there.
    let tree3 = Tree()
    let w3 = tree3.add(nil, "AXWindow", ["AXTitle": "Example Domain - Google Chrome"])
    let area3 = tree3.add(w3, "AXWebArea")
    _ = tree3.add(area3, "AXStaticText", ["AXValue": "Incognito (2)"])
    _ = tree3.add(area3, "AXGroup", ["AXDescription": "Anonymní režim"])
    check(PrivateWindow.windowVerdict(tree3, window: w3, bundle: chromeApp, language: "en").signal != .privateWindow,
          "static text and groups inside the page are not read for private strings")

    // The auditor's probe: a complete, ordinary-looking Chrome window, both flags published and false, a toolbar
    // with an address field. It is never confirmed, so a confirmed-only stamp was always nil in Chrome.
    let tree = Tree()
    let window = tree.add(nil, "AXWindow", ["AXTitle": "Example Domain - Google Chrome"],
                          flags: ["AXPrivateBrowsing": false, "AXIncognito": false])
    let toolbar = tree.add(window, "AXToolbar")
    _ = tree.add(toolbar, "AXTextField", ["AXDescription": "Address and search bar"])
    _ = tree.add(window, "AXWebArea")
    let probe = PrivateWindow.windowVerdict(tree, window: window, bundle: chromeApp, language: "en")
    check(probe.signal == .unknown && !probe.confirmed && probe.complete, "probe: Chrome is complete and unknown, never confirmed")
    check(PrivateWindow.stamp(probe, bundle: chromeApp, install: chromeCovered, read: true) == .gate,
          "probe: a covered Chrome now gets its page stamp")
    check(PrivateWindow.stamp(probe, bundle: chromeApp, install: PrivateWindow.Install(version: nil, locales: nil), read: true) == .none,
          "probe: without install facts there is no stamp")
}

// MARK: The generated Chromium strings

private func checkChromiumStrings() {
    let tables = PrivateWindow.chromium
    check(tables.keys.sorted() == ["brave", "chrome"], "the Chromium strings cover Chrome and Brave")
    check((tables["chrome"]?.rows.count ?? 0) >= 50, "Chrome's strings cover its 55 locales")
    check((tables["brave"]?.rows.count ?? 0) >= 60, "Brave's strings cover its 68 locales")
    for (key, table) in tables {
        check(PrivateWindow.major(table.version) != nil, key + " records the version its strings came from")
    }
    let text = ChromiumPrivateStrings.table
    let dashes = text.unicodeScalars.contains { $0.value >= 0x2010 && $0.value <= 0x2015 }
    check(!dashes, "the generated Chromium table holds no dash characters")

    // Generated assertion: every locale's own private strings are a private signal where the browser shows them.
    let bundles = ["chrome": chromeApp, "brave": braveApp]
    var pluralChecks = 0
    for (key, table) in tables {
        guard let bundle = bundles[key] else { continue }
        for (locale, values) in table.rows {
            let name = key + " " + locale + " "
            for label in PrivateWindow.chromiumLabelNames {
                for value in values[label] ?? [] {
                    let avatar = chrome("AXButton", description: value, toolbar: true)
                    let found = PrivateWindow.judge(evidence([avatar]), bundle: bundle, language: nil).signal
                    check(found == .privateWindow, name + label + " as a toolbar label")
                    let counted = chrome("AXPopUpButton", title: value + " (2)", toolbar: true)
                    check(PrivateWindow.judge(evidence([counted]), bundle: bundle, language: nil).signal == .privateWindow,
                          name + label + " with a window count")
                    let heading = Control(role: "AXHeading", identifier: "", title: value, description: "", inPage: true)
                    check(PrivateWindow.judge(evidence([heading]), bundle: bundle, language: nil).signal == .privateWindow,
                          name + label + " as a heading in the page")
                }
            }
            for plural in PrivateWindow.chromiumPluralNames {
                for value in values[plural] ?? [] {
                    for count in ["1", "2", "11"] {
                        let shown = value.replacingOccurrences(of: "#", with: count)
                        let button = chrome("AXButton", description: shown, toolbar: true)
                        let found = PrivateWindow.judge(evidence([button]), bundle: bundle, language: nil).signal
                        check(found == .privateWindow, name + plural + " branch " + value + " with " + count)
                        pluralChecks += 1
                    }
                }
            }
            for marker in PrivateWindow.chromiumMarkerNames {
                for value in values[marker] ?? [] {
                    let found = PrivateWindow.judge(evidence(title: "Example page " + value, []), bundle: bundle,
                                                    language: nil).signal
                    check(found == .privateWindow, name + marker + " in the window title")
                }
            }
            for template in PrivateWindow.chromiumTemplateNames {
                for value in values[template] ?? [] {
                    let title = value.replacingOccurrences(of: "$1", with: "Example page")
                    let found = PrivateWindow.judge(evidence(title: title, []), bundle: bundle, language: nil).signal
                    check(found == .privateWindow, name + template + " as the window title")
                    let plain = PrivateWindow.squash(title)
                    let spaced = PrivateWindow.judge(evidence(title: plain, []), bundle: bundle, language: nil).signal
                    check(spaced == .privateWindow, name + template + " with plain spaces as the window title")
                }
            }
        }
    }
    check(pluralChecks >= 1000, "every plural branch of every locale is checked with counts 1, 2 and 11")

    // The reviewer's misses: plural toolbar labels, no-break spaces, and Accessibility suffixes.
    let nbsp = "\u{00A0}"
    let missed: [(String, String, Control)] = [
        ("Czech plural avatar", chromeApp, chrome("AXButton", description: "Anonymní (2)", toolbar: true)),
        ("Ukrainian plural avatar", chromeApp,
         chrome("AXButton", description: "Вікна в режимі анонімного перегляду (2)", toolbar: true)),
        ("German plural guest", chromeApp, chrome("AXButton", description: "Gäste (2)", toolbar: true)),
        ("Brave Polish plural avatar", braveApp, chrome("AXButton", description: "Prywatne", toolbar: true)),
        ("Brave Polish plural avatar with eleven", braveApp, chrome("AXButton", description: "Prywatne (11)", toolbar: true)),
        ("English open windows count", chromeApp, chrome("AXButton", description: "3 open Incognito windows", toolbar: true)),
        ("Polish headline with a no-break space", chromeApp,
         Control(role: "AXHeading", identifier: "", title: "Jesteś w" + nbsp + "trybie incognito", description: "", inPage: true)),
        ("Polish headline with plain spaces", chromeApp,
         Control(role: "AXHeading", identifier: "", title: "Jesteś w trybie incognito", description: "", inPage: true)),
        ("Czech badge with a no-break space", chromeApp,
         chrome("AXButton", description: "Jste v" + nbsp + "anonymním režimu", toolbar: true)),
        ("Czech badge with a narrow no-break space", chromeApp,
         chrome("AXButton", description: "Jste v\u{202F}anonymním režimu", toolbar: true)),
        ("Czech badge with a thin space and a doubled space", chromeApp,
         chrome("AXButton", description: "Jste v\u{2009} anonymním  režimu", toolbar: true)),
        ("Czech avatar with a role suffix", chromeApp,
         chrome("AXButton", description: "Anonymní režim, tlačítko", toolbar: true)),
        ("Czech avatar with a count and a role suffix", chromeApp,
         chrome("AXButton", description: "Anonymní (2), tlačítko", toolbar: true)),
        ("English avatar with a count suffix", chromeApp,
         chrome("AXButton", description: "Incognito, 3 windows", toolbar: true)),
        ("English avatar after a bar", chromeApp, chrome("AXButton", description: "Incognito | Profile", toolbar: true)),
        ("Brave German avatar with a colon", braveApp, chrome("AXButton", description: "Privat: Profil", toolbar: true)),
    ]
    for (name, bundle, control) in missed {
        check(PrivateWindow.judge(evidence([control]), bundle: bundle, language: nil).signal == .privateWindow,
              "private: " + name)
    }
    check(PrivateWindow.judge(evidence(title: "Example (Incognito)", []), bundle: chromeApp, language: nil).signal
          == .privateWindow, "private: the Chrome marker in a window title")
    check(PrivateWindow.judge(evidence(title: "Example (Private)", []), bundle: braveApp, language: nil).signal
          == .privateWindow, "private: the Brave marker in a window title")

    // Safari's table is matched the same way: a no-break space in the shown text matches the table's plain space.
    let safariBrowser = PrivateWindow.browser(safari)
    var spacedPhrases = 0
    for phrase in PrivateWindow.safariPhrases where phrase.contains(" ") {
        let shown = phrase.replacingOccurrences(of: " ", with: nbsp)
        check(PrivateWindow.privateText(shown, safariBrowser), "Safari phrase with no-break spaces: " + phrase)
        spacedPhrases += 1
    }
    check(spacedPhrases >= 10, "Safari phrases with spaces are checked with no-break spaces")

    // Near misses: the browser's words inside an ordinary label, title or page heading are not its strings.
    let ordinary: [(String, String, PrivateWindow.Evidence)] = [
        ("an Indonesian story title", chromeApp, evidence(title: "Samaran dan cerita", [])),
        ("a Czech review title", chromeApp, evidence(title: "Anonymní recenze", [])),
        ("a Turkish guest room", chromeApp, evidence(title: "Misafir odası", [])),
        ("a Polish guest of honour", chromeApp, evidence(title: "Gość honorowy", [])),
        ("a Polish guest of honour as a label", chromeApp,
         evidence([chrome("AXButton", description: "Gość honorowy", toolbar: true)])),
        ("a short word before a separator, in the title", chromeApp, evidence(title: "Gość, honorowy", [])),
        ("a short Czech word before a separator, in the title", chromeApp, evidence(title: "Host: Jan Novák", [])),
        ("a short word before a separator, as a heading in the page", chromeApp,
         evidence([Control(role: "AXHeading", identifier: "", title: "Gość, honorowy", description: "", inPage: true)])),
        ("an Indonesian story label", chromeApp,
         evidence([chrome("AXButton", description: "Samaran dan cerita", toolbar: true)])),
        ("a longer word that starts with the label", chromeApp,
         evidence([chrome("AXButton", description: "Samarannya", toolbar: true)])),
        ("the label after other words", chromeApp,
         evidence([chrome("AXButton", description: "Cerita - Samaran", toolbar: true)])),
        ("a count with no label", chromeApp, evidence([chrome("AXButton", description: "(2)", toolbar: true)])),
        ("a number alone", chromeApp, evidence([chrome("AXButton", description: "11", toolbar: true)])),
        ("a German heading that is not the headline", chromeApp,
         evidence([Control(role: "AXHeading", identifier: "", title: "Inkognito reisen", description: "", inPage: true)])),
        ("a heading outside the page", chromeApp,
         evidence([Control(role: "AXHeading", identifier: "", title: "Du befindest dich jetzt im Inkognitomodus",
                           description: "", inPage: false)])),
        ("a Brave profile named Sam", braveApp, evidence([chrome("AXPopUpButton", title: "Sam", toolbar: true)])),
        ("Safari ignores Chrome's headline", safari,
         evidence([Control(role: "AXHeading", identifier: "", title: "Jesteś w trybie incognito", description: "", inPage: true)])),
    ]
    for (name, bundle, found) in ordinary {
        check(PrivateWindow.judge(found, bundle: bundle, language: nil).signal != .privateWindow, "not private: " + name)
    }

    // The headline is read from a heading in the page only when the reader may look at the page.
    let tree = Tree()
    let window = tree.add(nil, "AXWindow", ["AXTitle": "Nowa karta"])
    let area = tree.add(tree.add(window, "AXGroup"), "AXWebArea")
    let heading = tree.add(area, "AXHeading")
    _ = tree.add(heading, "AXStaticText", ["AXValue": "Jesteś w trybie incognito"])
    let scanned = PrivateWindow.verdict(tree, window: window, bundle: chromeApp, language: nil)
    check(scanned.signal == .privateWindow && scanned.sources[.pageControl] == .privateWindow,
          "Chrome's Polish new tab headline in the page is a private signal")
    tree.reads = []
    let outside = PrivateWindow.verdict(tree, window: window, bundle: chromeApp, language: nil, scanPage: false)
    check(outside.signal == .unknown && !tree.reads.contains { $0.0 == heading },
          "a reader that may not look at the page never reads the heading")
    let icelandic = PrivateWindow.Install(version: PrivateWindow.chromium["chrome"]?.version, locales: ["en", "is"])
    check(PrivateWindow.mayRead(outside, bundle: chromeApp, install: icelandic) == false,
          "a copy shipping a locale the table lacks refuses")
}

private func checkChromiumLanguages() {
    let cases: [(String, String, String?)] = [
        ("chrome", "en-AU", "en"), ("chrome", "en-GB", "en_GB"), ("chrome", "en-US", "en"), ("chrome", "de-DE", "de"),
        ("chrome", "zh-Hans-CN", "zh_CN"), ("chrome", "zh-Hant-HK", "zh_TW"), ("chrome", "zh-Hant-TW", "zh_TW"),
        ("chrome", "pt-PT", "pt_PT"), ("chrome", "pt-BR", "pt_BR"), ("chrome", "pt", "pt_BR"),
        ("chrome", "es-MX", "es_419"), ("chrome", "es-ES", "es"), ("chrome", "es", "es"), ("chrome", "nb-NO", "nb"),
        ("chrome", "no", "nb"), ("chrome", "iw", "he"), ("chrome", "fil-PH", "fil"), ("chrome", "is-IS", nil),
        ("chrome", "ga-IE", nil), ("chrome", "", nil), ("brave", "pl-PL", "pl"), ("edge", "en-AU", nil),
    ]
    for (key, preference, expected) in cases {
        check(PrivateWindow.chromiumLocale(preference, key: key) == expected, "Chromium locale: " + key + " " + preference)
    }
}

// MARK: What is a browser

private func checkUnknownBrowsers() {
    typealias Handler = PrivateWindow.URLHandler
    // Info.plist URL types as the apps ship them: their own schemes only, or http and https for a browser.
    func plist(_ schemes: [String]) -> [String: Any] {
        ["CFBundleURLTypes": [["CFBundleURLName": "links", "CFBundleURLSchemes": schemes]]]
    }
    func ranked(_ schemes: [String], _ rank: String?, html: Bool = false) -> [String: Any] {
        var entry: [String: Any] = ["CFBundleURLSchemes": schemes]
        if let rank { entry["LSHandlerRank"] = rank }
        var info: [String: Any] = ["CFBundleURLTypes": [entry]]
        if html { info["CFBundleDocumentTypes"] = [["LSItemContentTypes": ["public.html"], "CFBundleTypeRole": "Viewer"]] }
        return info
    }
    // As this Mac's own copies ship them (checked with plutil): VLC and ChatGPT offer http and https, no HTML.
    var vlc = ranked(["http", "https"], nil)
    vlc["CFBundleIdentifier"] = "org.videolan.vlc"
    var chatGPT = ranked(["codex", "http", "https"], nil)
    chatGPT["CFBundleIdentifier"] = "com.openai.codex"
    let chromePlist: [String: Any] = [
        "CFBundleIdentifier": "com.google.Chrome",
        "CFBundleURLTypes": [["CFBundleURLSchemes": ["http", "https"]], ["CFBundleURLSchemes": ["file"]],
                             ["CFBundleURLSchemes": ["google-chrome"]]],
        "CFBundleDocumentTypes": [["LSItemContentTypes": ["public.html"], "CFBundleTypeRole": "Viewer"]],
    ]
    let safariPlist: [String: Any] = [
        "CFBundleURLTypes": [["CFBundleURLSchemes": ["http", "https"], "LSHandlerRank": "Default"]],
        "CFBundleDocumentTypes": [["CFBundleTypeExtensions": ["html", "htm", "shtml"], "LSHandlerRank": "Default"]],
    ]
    let parsed: [(String, [String: Any]?, Handler)] = [
        ("Chrome as shipped", chromePlist, .declaresWeb),
        ("Safari as shipped", safariPlist, .declaresWeb),
        ("VLC, listed as not a browser", vlc, .notWeb),
        ("ChatGPT offers http and https at the default rank", chatGPT, .declaresWeb),
        ("http and https ranked Owner", ranked(["http", "https"], "Owner"), .declaresWeb),
        ("http and https ranked None", ranked(["http", "https"], "None", html: true), .notWeb),
        ("http and https ranked Alternate", ranked(["http", "https"], "Alternate", html: true), .notWeb),
        ("http alone with HTML documents", ranked(["http"], nil, html: true), .declaresWeb),
        ("https alone, no HTML", ranked(["https"], nil), .notWeb),
        ("http alone, no HTML", ranked(["http"], "Default"), .notWeb),
        ("Slack", plist(["slack"]), .notWeb),
        ("Visual Studio Code", plist(["vscode"]), .notWeb),
        ("Discord", plist(["discord"]), .notWeb),
        ("Notion", plist(["notion"]), .notWeb),
        ("Claude", plist(["claude", "msauth.com.anthropic.claudefordesktop"]), .notWeb),
        ("no URL types", ["CFBundleIdentifier": "com.example.editor"], .notWeb),
        ("a made-up browser declaring HTTP and HTTPS", plist(["HTTP", "HTTPS"]), .declaresWeb),
        ("http and https in separate entries", ["CFBundleURLTypes": [["CFBundleURLSchemes": ["x-example", "https"]],
                                                                     ["CFBundleURLSchemes": ["file", "http"]]]], .declaresWeb),
        ("https in an Alternate entry, http in a Default one", ["CFBundleURLTypes": [
            ["CFBundleURLSchemes": ["https"], "LSHandlerRank": "Alternate"],
            ["CFBundleURLSchemes": ["http"], "LSHandlerRank": "Default"]]], .notWeb),
        ("a scheme that only starts like https", plist(["https-example", "webcal"]), .notWeb),
        ("an unreadable Info.plist", nil, .unreadable),
    ]
    for (name, info, expected) in parsed {
        check(PrivateWindow.urlHandler(info) == expected, "URL handler: " + name)
    }

    // The decision, and what mayRead does with it, for a window that shows a web area.
    let install = covered("chrome")
    let rows: [(String, String, Handler, PrivateWindow.Kind, Bool)] = [
        ("Slack", "com.tinyspeck.slackmacgap", .notWeb, .ordinary, true),
        ("Visual Studio Code", "com.microsoft.VSCode", .notWeb, .ordinary, true),
        ("Discord", "com.hnc.Discord", .notWeb, .ordinary, true),
        ("Notion", "notion.id", .notWeb, .ordinary, true),
        ("Claude", "com.anthropic.claudefordesktop", .notWeb, .ordinary, true),
        ("VLC, even if its handler reads as web", "org.videolan.vlc", .declaresWeb, .ordinary, true),
        ("VLC with an unreadable Info.plist", "org.videolan.vlc", .unreadable, .ordinary, true),
        ("ChatGPT, which offers http and https", "com.openai.codex", .declaresWeb, .unknownBrowser, false),
        ("ChatGPT Atlas", "com.openai.atlas", .declaresWeb, .listed, false),
        ("Perplexity Comet", "ai.perplexity.comet", .declaresWeb, .listed, false),
        ("Waterfox", "net.waterfox.waterfox", .declaresWeb, .listed, false),
        ("Orion", "com.kagi.kagimacOS", .declaresWeb, .listed, false),
        ("DuckDuckGo", "com.duckduckgo.macos.browser", .declaresWeb, .listed, false),
        ("Opera", "com.operasoftware.Opera", .declaresWeb, .listed, false),
        ("Vivaldi", "com.vivaldi.Vivaldi", .declaresWeb, .listed, false),
        ("a made-up bundle declaring https", "com.example.newbrowser", .declaresWeb, .unknownBrowser, false),
        ("an app with a web area and an unreadable Info.plist", "com.example.mystery", .unreadable, .unknownBrowser, false),
        ("an owner that could not be named", "", .unreadable, .unknownBrowser, false),
    ]
    for (name, bundle, handler, kind, expected) in rows {
        let tree = Tree()
        let window = tree.add(nil, "AXWindow", ["AXTitle": "Example"])
        let split = tree.add(window, "AXSplitGroup")
        let area = tree.add(tree.add(split, "AXGroup"), "AXWebArea")
        let searched: PrivateWindow.WebAreaSearch? = handler == .unreadable ? .found : nil
        check(PrivateWindow.browserKind(bundle: bundle, handler: handler, webArea: searched) == kind, "browser kind: " + name)
        let verdict = PrivateWindow.windowVerdict(tree, window: window, bundle: bundle, language: nil, handler: handler)
        check(PrivateWindow.mayRead(verdict, bundle: bundle, install: install) == expected, "browser read: " + name)
        if kind == .ordinary {
            check(tree.reads.allSatisfy { $0.0 == window } && !tree.reads.contains { $0.1 == "AXTitle" },
                  "an ordinary app is judged by its window's own flags only: " + name)
        } else {
            // Groups, static text and images in the window's own chrome are read for private strings since the audit
            // fixes review; the page and plain containers never are.
            check(!tree.reads.contains { ["AXTitle", "AXDescription", "AXValue"].contains($0.1) && ($0.0 == area || $0.0 == split) },
                  "the browser decision reads no label or value of the page or a plain container: " + name)
        }
    }

    // An unreadable Info.plist without a web area is an ordinary app; a search that could not finish refuses.
    let plain = Tree()
    let plainWindow = plain.add(nil, "AXWindow")
    _ = plain.add(plain.add(plainWindow, "AXGroup"), "AXButton")
    let plainSeen = PrivateWindow.windowVerdict(plain, window: plainWindow, bundle: "com.example.editor", language: nil,
                                                handler: .unreadable)
    check(PrivateWindow.mayRead(plainSeen, bundle: "com.example.editor", install: install),
          "an unreadable Info.plist with no web area is read as an ordinary app")
    let crowded = Tree()
    let crowdedWindow = crowded.add(nil, "AXWindow")
    var parent = crowdedWindow
    for _ in 0..<(PrivateWindow.webAreaBudget + 5) { parent = crowded.add(parent, "AXGroup") }
    let crowdedSeen = PrivateWindow.windowVerdict(crowded, window: crowdedWindow, bundle: "com.example.editor", language: nil,
                                                  handler: .unreadable)
    check(!PrivateWindow.mayRead(crowdedSeen, bundle: "com.example.editor", install: install),
          "an unreadable Info.plist and a window too deep to search refuses")
    check(PrivateWindow.browserKind(bundle: "com.example.editor", handler: nil, webArea: nil) == .ordinary,
          "a caller that did not read the Info.plist judges the app as before")
    // Dictation keeps its own list, unchanged from main.
    check(PrivateWindow.webViewApps.count == 6 && !PrivateWindow.webViewApps.contains("com.apple.helpviewer"),
          "the dictation web view list is the one on main")
}

// MARK: Dictation

private func checkDictationContext() {
    let rows: [(String, Bool, Bool, PrivateWindow.Signal, Bool)] = [
        ("a confirmed browser window", true, true, .notPrivate, true),
        ("an unknown browser window", true, true, .unknown, false),
        ("a private browser window", true, true, .privateWindow, false),
        ("a browser window that could not be read", true, false, .notPrivate, false),
        ("another app with no private signal", false, true, .unknown, true),
        ("another app with a private signal", false, true, .privateWindow, false),
        ("another app whose window could not be read", false, false, .unknown, false),
    ]
    for (name, browser, read, signal, expected) in rows {
        let found = PrivateWindow.dictationContextAllowed(browser: browser, windowRead: read, signal: signal)
        check(found == expected, "dictation context: " + name)
    }
    // The browser decision the formatter makes, through its seam: bundle, focus inside a web area, read, signal.
    let seam: [(String, String?, Bool, Bool, PrivateWindow.Signal, Bool)] = [
        ("Tor Browser, unknown", "org.torproject.torbrowser", false, true, .unknown, false),
        ("Mullvad Browser, unknown", "net.mullvad.mullvadbrowser", false, true, .unknown, false),
        ("LibreWolf, unknown", "io.gitlab.librewolf-community.librewolf", false, true, .unknown, false),
        ("Opera GX, unknown", "com.operasoftware.OperaGX", false, true, .unknown, false),
        ("Edge Canary, unknown", "com.microsoft.edgemac.Canary", false, true, .unknown, false),
        ("Chrome for Testing, unknown", "com.google.chrome.for.testing", false, true, .unknown, false),
        ("a Safari web app, unknown", "com.apple.Safari.WebApp.ABC", false, true, .unknown, false),
        ("an unlisted app with focus in a web area", "com.example.newbrowser", true, true, .unknown, false),
        ("an app with no bundle and focus in a web area", nil, true, true, .unknown, false),
        ("an unlisted app, native focus", "com.example.editor", false, true, .unknown, true),
        ("Mail with focus in its message web view", "com.apple.mail", true, true, .unknown, true),
        ("Notes with focus in a web area", "com.apple.Notes", true, true, .unknown, true),
        ("Safari confirmed", safari, true, true, .notPrivate, true),
        ("Safari unknown", safari, true, true, .unknown, false),
        ("TextEdit, private signal", "com.apple.TextEdit", false, true, .privateWindow, false),
        ("TextEdit, window not read", "com.apple.TextEdit", false, false, .unknown, false),
    ]
    for (name, bundle, web, read, signal, expected) in seam {
        let found = PrivateWindow.dictationAllowed(bundle: bundle, focusInWebArea: web, windowRead: read, signal: signal)
        check(found == expected, "dictation seam: " + name)
    }
}
