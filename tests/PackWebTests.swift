import Foundation

/// Pressing a web control from a bundled pack's recipe (core/PackWeb.swift), the Canva route table, Final Cut Pro and
/// iMovie parity with the old editor code, and the switch scan order from a pack's notes (core/PackScan.swift).
/// Hostile cases come first: a person's pack naming canva.com, look-alike hosts, a web label that forges a vetted
/// label, private and unknown windows, and the built in code left on.
func checkPackWeb() {
    checkWebDecisionTable()
    checkWebHosts()
    checkWebUserFiles()
    checkWebBinding()
    checkWebWideRules()
    checkWebRisk()
    checkWebLegacyKey()
    checkCanvaRouteTable()
    checkNewEditorParity()
    checkPackScanOrder()
}

private let chrome = "com.google.Chrome"

private func loadedLibrary(user: [(name: String, data: Data)] = []) -> PackLibrary {
    var files = [(name: String, data: Data)]()
    let folder = FileManager.default.currentDirectoryPath + "/packs/apps"
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() where name.hasSuffix(".json") {
        if let data = FileManager.default.contents(atPath: folder + "/" + name) { files.append((name, data)) }
    }
    return PackRegistry.build(bundled: files, user: user)
}

private func facts(_ change: (inout PackWeb.Facts) -> Void = { _ in }) -> PackWeb.Facts {
    var value = PackWeb.Facts(bundle: chrome, host: "www.canva.com", source: .web, role: .button, enabled: true, label: "Text",
                              objectsOn: true, legacyOn: false, privacy: .ordinary)
    change(&value)
    return value
}

// MARK: The decision

private func checkWebDecisionTable() {
    let trusted = loadedLibrary().trusted
    check(PackWeb.press(facts(), in: trusted) == .review(consequential: true), "every web press carries the warning, even a plain button")
    for label in ["Share", "Download", "Delete page", "Publish", "Send", "Remove background", "Upload files", "Invite people"] {
        check(PackWeb.press(facts { $0.label = label }, in: trusted) == .review(consequential: true), "the warning is added for " + label)
    }
    let refused: [(String, PackWeb.Facts)] = [
        ("another browser", facts { $0.bundle = "com.apple.Safari" }),
        ("a native control", facts { $0.source = .ax }),
        ("a menu item", facts { $0.source = .menu }),
        ("a vision guess", facts { $0.source = .vision }),
        ("secure input", facts { $0.secureInput = true }),
        ("the objects key off", facts { $0.objectsOn = false }),
        ("the built in Canva code on", facts { $0.legacyOn = true }),
        ("an unknown legacy key", facts { $0.legacyOn = nil }),
        ("a private window", facts { $0.privacy = .privateWindow }),
        ("a window that cannot be judged", facts { $0.privacy = .unknown }),
        ("a disabled control", facts { $0.enabled = false }),
        ("a field", facts { $0.role = .field }),
        ("a link", facts { $0.role = .link }),
        ("a slider", facts { $0.role = .slider }),
        ("a row", facts { $0.role = .row }),
        ("no name", facts { $0.label = "" }),
        ("a name with a line break", facts { $0.label = "Text\nShare" }),
        ("a name with a hidden character", facts { $0.label = "Te\u{200B}xt" }),
        ("a very long name", facts { $0.label = String(repeating: "a", count: 200) }),
        ("a payment word", facts { $0.label = "Pay now" }),
        ("a password word", facts { $0.label = "Enter your password" }),
        ("a card word", facts { $0.label = "Checkout" }),
        ("no host", facts { $0.host = nil })
    ]
    for (name, value) in refused {
        check(PackWeb.press(value, in: trusted).allowed == false, "refused: " + name)
        check(PackWeb.press(value, in: trusted).reason?.isEmpty == false, "a plain reason for: " + name)
    }
    // An empty table of notes trusts nothing, even for a Canva page.
    check(PackWeb.press(facts(), in: AppPacks(packs: [])).allowed == false, "no bundled notes, no web press")
    for line in [PackWeb.off, PackWeb.notTrusted, PackWeb.privateOrUnknown, PackWeb.notThatControl, PackWeb.unnamed] {
        check(!line.contains("\u{2013}") && !line.contains("\u{2014}"), "a refusal line has no dash")
    }
}

private func checkWebHosts() {
    let trusted = loadedLibrary().trusted
    for host in ["canva.com", "www.canva.com", "CANVA.COM", "Www.Canva.Com", "canva.com.", "canva.com:443"] {
        check(PackWeb.hostTrusted(host), "a real Canva host is trusted: " + host)
        check(PackWeb.trustedPack(bundle: chrome, host: host, in: trusted)?.id == "canva", "the bundled Canva pack owns " + host)
    }
    let lookalikes = ["canva.com.evil.example", "evilcanva.com", "notcanva.com", "canva.co", "canva.com.au.evil.io", "xn--canva-9ua.com",
                      "xn--canva.com", "canva.com.xn--evil-9ua", "canvа.com", "canva\u{2024}com", "canva.com@evil.example",
                      "evil.example/canva.com", "canva.com evil.example", "", " ", ".", "canva", "com", "canva.comx", "canvacom",
                      "www.canva.com.evil.example", "canva.com\u{200B}", "xn--canva-com-9ua.example", "ｃａｎｖａ.com",
                      "user.canva.com", "design.canva.com", "a.b.c.canva.com", "www.www.canva.com", "my-design.canva.com", ".canva.com",
                      "..canva.com", "-.canva.com", "-canva.com", "canva-.com", "canva..com", "www..canva.com", "a.canva.com.", "canva.com.."]
    for host in lookalikes {
        check(PackWeb.trustedPack(bundle: chrome, host: host, in: trusted) == nil, "no trusted pack for the host: " + host)
    }
    check(PackWeb.trustedPack(bundle: chrome, host: nil, in: trusted) == nil, "no host, no pack")
    for bundle in ["com.apple.Safari", "com.google.Chrome.canary", "com.google.chrome.evil", "", "com.example.canva"] {
        check(PackWeb.trustedPack(bundle: bundle, host: "www.canva.com", in: trusted) == nil, "only Chrome: " + bundle)
    }
    check(PackWeb.trustedPack(bundle: "COM.GOOGLE.CHROME", host: "canva.com", in: trusted) != nil, "the bundle compares without case")
    for host in lookalikes {
        check(PackWeb.press(facts { $0.host = host }, in: trusted).allowed == false, "a web press is refused on: " + host)
    }
    // The list is Swift's: a pack file naming other sites does not add them.
    check(PackWeb.trustedHosts == ["canva.com", "www.canva.com"], "the trusted host list is canva.com and www.canva.com alone, with no subdomains")
    for part in ["", "-", "a-", "-a", "a b", "a_b", String(repeating: "a", count: 64)] {
        check(!PackWeb.asciiHost(part + ".canva.com"), "a bad host part is refused: " + part)
    }
    check(!PackWeb.hostTrusted("docs.google.com") && !PackWeb.hostTrusted("support.apple.com"), "other sites that openURL may name are not web press sites")
}

// MARK: A person's files

private func userFile(_ host: String, label: String, hosts: [String]? = nil) -> [(name: String, data: Data)] {
    let step: [String: Any] = ["op": "press", "role": "button", "label": label]
    let recipe: [String: Any] = ["id": "go", "goal": "press the thing", "aliases": [String](), "steps": [step]]
    let object: [String: Any] = ["version": 1, "name": "Mine", "bundles": [String](), "hosts": hosts ?? [host], "menus": [String: Any](),
                                 "shortcuts": [String: Any](), "hints": ["A plain hint"], "recipes": [Any](), "typedRecipes": [recipe]]
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    return [("mine.json", data)]
}

private func checkWebUserFiles() {
    let base = loadedLibrary()
    // A person's file naming canva.com changes nothing Swift trusts.
    for label in ["Share", "Download", "Text"] {
        let mine = loadedLibrary(user: userFile("canva.com", label: label))
        check(mine.trusted == base.trusted, "a user file naming canva.com leaves the trusted table as it was: " + label)
        check(mine.packs.pack(id: "canva")?.typedRecipes == base.packs.pack(id: "canva")?.typedRecipes, "and adds no recipe to the Canva pack: " + label)
        check(PackWeb.trustedPack(bundle: chrome, host: "www.canva.com", in: mine.trusted) == base.trusted.pack(id: "canva"), "the Canva page is still owned by the bundled pack")
    }
    // The vetted labels are for bundled files only. A person's file with Share is refused whole. (Download does not read
    // as risky to a pack file, so naming it gains a person nothing: it is vetted only so a card always warns for it.)
    for label in ["Share", "Download", "Upgrade", "Upgrade to Pro", "Start free trial", "Make public", "Leave", "Copy link", "Subscribe", "Buy", "Pay", "Invite"] {
        for host in ["canva.com", "www.canva.com", "example.com"] {
            let result = PackFile.parse(userFile(host, label: label)[0].data, fileName: "mine.json", origin: .user)
            if case .success = result { check(false, "a user file may not name " + label + " on " + host) } else { check(true, "refused") }
        }
    }
    // A person's pack for another site gets no web press.
    let other = loadedLibrary(user: userFile("example.com", label: "Text"))
    check(PackWeb.trustedPack(bundle: chrome, host: "example.com", in: other.trusted) == nil, "no trusted pack for a user site")
    check(PackWeb.trustedPack(bundle: chrome, host: "example.com", in: other.packs) == nil, "a user site is not on Swift's list, even in the full table")
    check(PackWeb.press(facts { $0.host = "example.com" }, in: other.trusted).allowed == false, "no press on a user site")
    // A bundled-style file for a site Swift does not list gains nothing either.
    for label in ["Share"] {
        let data = userFile("example.com", label: label)[0].data
        if case .success = PackFile.parse(data, fileName: "mine.json", origin: .bundled) { check(false, "the vetted labels need a trusted site: " + label) } else { check(true, "refused") }
        if case .success = PackFile.parse(userFile("canva.com", label: label)[0].data, fileName: "mine.json", origin: .bundled) { check(true, "a bundled file for canva.com may name " + label) } else { check(false, "a bundled file for canva.com may name " + label) }
    }
    // Only exactly the two vetted names, on the trusted host.
    for label in ["Share design", "Share and publish", "Publish", "Delete", "Send", "Buy", "share!", "Share ", "Sh are", "Shаre",
                  "Order", "Remove", "Invite", "Upload"] {
        if case .success = PackFile.parse(userFile("canva.com", label: label)[0].data, fileName: "mine.json", origin: .bundled) {
            check(false, "a bundled file may not name " + label)
        } else { check(true, "refused: " + label) }
    }
    check(PackWeb.vetted(label: "Share", hosts: ["canva.com"]) && PackWeb.vetted(label: "download", hosts: ["canva.com"]), "the two vetted labels pass")
    check(!PackWeb.vetted(label: "Share", hosts: ["example.com"]) && !PackWeb.vetted(label: "Share", hosts: []), "never without a trusted host")
    check(!PackWeb.vetted(label: "Share!", hosts: ["canva.com"]) && !PackWeb.vetted(label: "Share now", hosts: ["canva.com"]), "never with extra text")
}

// MARK: Binding a step to a web control

private let pageWindow = ScreenBinding.Window(id: 7, bounds: CGRect(x: 0, y: 0, width: 1200, height: 800))

private func webScreen(_ labels: [String], host: String? = "www.canva.com", bundle: String = chrome, source: ScreenSnapshot.Source = .web,
                       role: ScreenSnapshot.Role = .button, partial: Bool = false) -> ScreenSnapshot? {
    var items = [ScreenSnapshot.Element]()
    for (index, name) in labels.enumerated() {
        let frame = CGRect(x: 10 + index * 90, y: 10, width: 80, height: 24)
        items.append(ScreenSnapshot.Element(role: role, label: name, enabled: true, focused: false, frame: frame, source: source,
                                            path: [index], labelRisk: RiskTier.label(name)))
    }
    return ScreenSnapshot(app: "Chrome", bundle: bundle, pid: 11, window: pageWindow, host: host, candidates: items, partial: partial)
}

private func press(_ label: String, alternates: [String]? = nil) -> AppPack.Step {
    AppPack.Step(op: "press", role: "button", label: label, alternates: alternates, path: nil, keys: nil, slot: nil, url: nil, seconds: nil)
}

private func checkWebBinding() {
    let trusted = loadedLibrary().trusted
    guard let canva = trusted.pack(id: "canva"), let download = canva.typedRecipe(id: "download-design") else {
        check(false, "the Canva pack has a download recipe")
        return
    }
    check(download.steps.map { $0.label ?? "" } == ["Share", "Download", "Download"] && download.steps.allSatisfy { $0.op == "press" }, "the download recipe is Share, Download, Download")
    guard let page = webScreen(["Text", "Share", "Download", "Undo"]) else { check(false, "a page snapshot"); return }
    // The owner pack binds a plain web control, and a risky one only when it is Share or Download exactly.
    for label in ["Text", "Share", "Download"] {
        if case .step(let step) = PackRecipeBind.step(press(label), in: page, slots: [:], web: canva) {
            check(step.op == .press, "a web press binds for " + label)
        } else { check(false, "a web press binds for " + label) }
    }
    // Without the owner pack, no web control binds, whatever its name.
    for label in ["Text", "Share", "Download"] {
        check(PackRecipeBind.step(press(label), in: page, slots: [:]) == .failure(PackRecipeBind.notFound(label)), "no web press without the owner pack: " + label)
    }
    // A pack for another site, or a user pack that names canva.com, is not an owner.
    var mine = canva
    mine.hosts = ["example.com"]
    check(PackRecipeBind.step(press("Text"), in: page, slots: [:], web: mine) == .failure(PackRecipeBind.notFound("Text")), "a pack for another site binds nothing on Canva")
    guard let elsewhere = webScreen(["Text"], host: "example.com") else { check(false, "another page"); return }
    check(PackRecipeBind.step(press("Text"), in: elsewhere, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Text")), "the Canva pack binds nothing on another site")
    for host in ["canva.com.evil.example", "evilcanva.com", "xn--canva-9ua.com", "canva.co"] {
        if let lookalike = webScreen(["Text", "Share"], host: host) {
            check(PackRecipeBind.step(press("Text"), in: lookalike, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Text")), "no bind on the look-alike host " + host)
            check(PackRecipeBind.step(press("Share"), in: lookalike, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Share")), "no Share on " + host)
        }
    }
    if let safari = webScreen(["Text"], bundle: "com.apple.Safari") {
        check(PackRecipeBind.step(press("Text"), in: safari, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Text")), "no bind in another browser")
    }
    // A web label that forges a vetted label with extra text, punctuation or look-alike letters never binds as Share or Download.
    let forged = ["Share design publicly", "Share and publish", "Download all my files", "Share!", "Shаre", "Sha\u{200B}re", "Download\u{200B}", "Ｓhare",
                  "Share (public)", "Share, Download", "Publish", "Share Download"]
    for label in forged {
        guard let hostile = webScreen([label, "Text"]) else { continue }
        for wanted in ["Share", "Download"] {
            check(PackRecipeBind.step(press(wanted), in: hostile, slots: [:], web: canva) == .failure(PackRecipeBind.notFound(wanted)), "the label " + label + " does not stand for " + wanted)
        }
    }
    // A control whose own name is a payment, a password or other risky word never binds, even when a pack file names it.
    for label in ["Delete", "Publish", "Buy now", "Send", "Pay", "Password"] {
        if let risky = webScreen([label]) {
            check(PackRecipeBind.step(press(label), in: risky, slots: [:], web: canva) == .failure(PackRecipeBind.notFound(label)), "a risky web name never binds: " + label)
        }
    }
    // Exactly one control: two Downloads, or none, stop the run.
    if let twin = webScreen(["Download", "Download"]) {
        check(PackRecipeBind.step(press("Download"), in: twin, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Download")), "two matching web controls bind nothing")
    }
    // Only a plain press reaches the web: a double press, a field and a type step do not.
    let double = AppPack.Step(op: "doublePress", role: "button", label: "Text", alternates: nil, path: nil, keys: nil, slot: nil, url: nil, seconds: nil)
    check(PackRecipeBind.step(double, in: page, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Text")), "a double press never binds on the web")
    if let fields = webScreen(["Text"], role: .field) {
        let type = AppPack.Step(op: "type", role: "field", label: "Text", alternates: nil, path: nil, keys: nil, slot: "text", url: nil, seconds: nil)
        check(PackRecipeBind.step(type, in: fields, slots: ["text": "words"], web: canva) == .failure(PackRecipeBind.notFound("Text")), "a type step never binds on the web")
    }
    // A snapshot that is partial, or only a window, binds nothing.
    if let partial = webScreen(["Text"], partial: true) {
        if case .failure = PackRecipeBind.step(press("Text"), in: partial, slots: [:], web: canva) { check(true, "a partial page binds nothing") } else { check(false, "a partial page binds nothing") }
    }
    // Native steps are unchanged: a native control with a risky name is still refused, and a web owner changes nothing for it.
    let native = ScreenSnapshot(app: "Editor", bundle: "com.adobe.premierepro.25", pid: 5, window: pageWindow, candidates: [
        ScreenSnapshot.Element(role: .button, label: "Share", enabled: true, focused: false, frame: CGRect(x: 0, y: 0, width: 50, height: 20), source: .ax,
                               path: [0], labelRisk: RiskTier.label("Share"))], partial: false)
    if let native {
        check(PackRecipeBind.step(press("Share"), in: native, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Share")), "a native Share is refused as before")
    }
    // Every bundled pack with a recipe still loads, and no bundled file other than Canva names a vetted label.
    for pack in loadedLibrary().packs.packs where pack.id != "canva" {
        let names = (pack.typedRecipes ?? []).flatMap { $0.steps.compactMap(\.label) }
        check(!names.contains { PackWeb.vetted(label: $0, hosts: pack.hosts) }, "no other bundled pack relies on a vetted label")
    }
}

// MARK: The wide press rule

private func control(_ label: String, role: String = "AXButton", web: Bool = true, change: (inout AgentWide.Control) -> Void = { _ in }) -> AgentWide.Control {
    var value = AgentWide.Control(role: role, label: label, labels: label.isEmpty ? [] : [label])
    value.web = web
    change(&value)
    return value
}

private func checkWebWideRules() {
    let plain = AgentWide.press(control("Text"), packWeb: true)
    check(plain == .review(consequential: true), "a named web button of a pack always carries the warning")
    check(AgentWide.press(control("Text")) == .refuse, "a web button is refused without the pack flag")
    check(AgentWide.press(control("Text"), web: true) == .refuse, "the numbers switch alone never lets a non numbered web press through")
    check(AgentWide.press(control("Text", web: false), packWeb: true) == .refuse, "the pack flag is for web controls only")
    check(AgentWide.press(control("Back"), packWeb: true) == .review(consequential: true), "a web Back is not the old verified navigation press")
    check(AgentWide.press(control("Share"), packWeb: true) == .review(consequential: true), "Share carries the warning")
    check(AgentWide.press(control("Download"), packWeb: true) == .review(consequential: true), "Download carries the warning")
    check(AgentWide.press(control("Export"), packWeb: true) == .review(consequential: true), "Export carries the warning")
    check(AgentWide.press(control("", role: "AXButton"), packWeb: true) == .refuse, "an unnamed web control is refused")
    check(AgentWide.press(control("Text", role: "AXLink"), packWeb: true) == .refuse, "a link is refused")
    check(AgentWide.press(control("Text", role: "AXMenuButton"), packWeb: true) == .refuse, "a menu button is refused")
    check(AgentWide.press(control("Text", role: "AXTextField"), packWeb: true) == .refuse, "a field is refused")
    let guarded: [(String, (inout AgentWide.Control) -> Void)] = [
        ("secure", { $0.secure = true }), ("a sheet", { $0.sheet = true }), ("Proxa's own app", { $0.ownApp = true }),
        ("a protected app", { $0.protectedApp = true }), ("disabled", { $0.enabled = false }), ("a blocked context", { $0.context = .blocked }),
        ("a secure subrole", { $0.subrole = "AXSecureTextField" })
    ]
    for (name, change) in guarded {
        check(AgentWide.press(control("Text", change: change), packWeb: true) == .refuse, "refused: " + name)
    }
    check(AgentWide.press(control("Enter your password"), packWeb: true) == .refuse, "a password name is refused")
    check(AgentWide.press(control("Text") { $0.labels = ["Text", "Pay now"] }, packWeb: true) == .refuse, "a second live name that is a payment word refuses")
    check(AgentWide.press(control("Text") { $0.labels = ["Other"] }, packWeb: true) == .refuse, "the shown name must be one of the live names")
    check(AgentWide.press(control("Text") { $0.labels = ["Text", "Delete everything"] }, packWeb: true) == .review(consequential: true), "a risky second name adds the warning")
    // The card's decision must hold again at the press.
    let card = control("Text")
    var now = card
    check(AgentWide.pressUnchanged(card: card, now: now, packWeb: true), "the same control passes the second look")
    now.labels = ["Text", "Share"]
    check(!AgentWide.pressUnchanged(card: card, now: now, packWeb: true), "a changed name fails the second look")
    now = card
    now.enabled = false
    check(!AgentWide.pressUnchanged(card: card, now: now, packWeb: true), "a disabled control fails the second look")
    // The card says where, and that a download saves a file. The words come from Swift and the live host.
    let down = AgentWide.pressDetail(app: "Chrome", role: "AXButton", label: "Download", consequential: true, host: "www.canva.com", savesFile: true) ?? ""
    check(down.contains("on www.canva.com") && down.contains("saves a file to your Mac"), "a download card names the host and the saved file")
    let plainCard = AgentWide.pressDetail(app: "Chrome", role: "AXButton", label: "Text", consequential: true, host: "www.canva.com", savesFile: PackWeb.savesFile("Text")) ?? ""
    check(plainCard.contains("on www.canva.com") && !plainCard.contains("saves a file"), "another card names the host and no file")
    check(AgentWide.pressDetail(app: "Chrome", role: "AXButton", label: "Text", consequential: true, host: "canva.com.evil example") == nil, "a card refuses a host that is not plain")
    check(PackWeb.savesFile("Export as PDF") && PackWeb.savesFile("Download") && !PackWeb.savesFile("Share"), "download and export save a file")
    for word in ["Upgrade", "Upgrade to Pro", "Start free trial", "Make public", "Leave", "Copy link", "Subscribe", "Buy", "Pay", "Invite people"] {
        check(PackWeb.consequentialLabel(word), "the warning list holds " + word)
    }
    // Cutting a clip changes the project: the card says so and that Command Z undoes it.
    for path in [["Trim", "Blade"], ["Modify", "Split Clip"]] {
        let menu = AgentWide.menuDetail(app: "Final Cut Pro", path: path, consequential: false) ?? ""
        check(menu.contains("changes your project") && menu.contains("Command Z"), "a cut card says Command Z undoes it: " + path.joined(separator: " "))
    }
    check(!(AgentWide.menuDetail(app: "Pages", path: ["View", "Zoom In"], consequential: false) ?? "").contains("Command Z"), "other menu cards are unchanged")
    // The numbers path is unchanged by the new flag.
    check(AgentWide.press(control("Text"), numbered: true, web: true) == .review(consequential: true), "a numbered web press is still reviewed with the warning")
    check(AgentWide.press(control("Text"), numbered: true, web: false) == .refuse, "a numbered web press still needs its switch")
}

// MARK: Risk as a numbered press uses it

private func checkWebRisk() {
    let gate = CancellationGate()
    let token = gate.renew()
    let now = ContinuousClock.Instant.now
    let screen = ScreenSnapshot(app: "Chrome", bundle: chrome, pid: 11, window: pageWindow, host: "www.canva.com", candidates: [
        ScreenSnapshot.Element(role: .button, label: "Text", enabled: true, focused: false, frame: CGRect(x: 10, y: 10, width: 80, height: 24), source: .web, path: [0]),
        ScreenSnapshot.Element(role: .button, label: "Share", enabled: true, focused: false, frame: CGRect(x: 100, y: 10, width: 80, height: 24), source: .web, path: [1],
                               labelRisk: RiskTier.label("Share")),
        ScreenSnapshot.Element(role: .button, label: "Pay", enabled: true, focused: false, frame: CGRect(x: 200, y: 10, width: 80, height: 24), source: .web, path: [2],
                               labelRisk: RiskTier.label("Pay"))
    ], partial: false, takenAt: now)
    guard let screen else { check(false, "a web snapshot"); return }
    func tier(_ index: Int, wide: Bool) -> RiskTier {
        let data = (try? JSONSerialization.data(withJSONObject: [screen.generation.uuidString, "press", index])) ?? Data()
        guard let step = try? AgentStep.decode(data) else { return .blocked }
        let evidence = AgentEvidence(proposal: step, pid: 11, bundle: chrome, window: pageWindow, gate: gate, token: token, secureInput: false, context: .read)
        return wide ? AgentWide.assess(step, in: screen, evidence: evidence, wide: true) : RiskTier.assess(step, in: screen, evidence: evidence, now: now)
    }
    check(tier(0, wide: false) == .consequential, "a web press is a card, as a numbered press is")
    check(tier(1, wide: false) == .consequential, "Share is a card")
    check(tier(2, wide: false) == .blocked, "a payment name is blocked")
    check(tier(0, wide: true) == .blocked, "the wide assessment still blocks web, so a pack press must use the numbered one")
}

// MARK: The legacy key

private func checkWebLegacyKey() {
    guard let suite = UserDefaults(suiteName: "proxa.packweb.tests") else { check(false, "a test defaults suite"); return }
    suite.removePersistentDomain(forName: "proxa.packweb.tests")
    let key = "proxa.legacy.canva"
    check(PackWeb.legacyKeys["canva"] == key, "Canva is guarded by the Canva legacy key")
    check(ExperimentalFlags.legacyOn(key, suite), "the built in Canva code is on by default")
    check(PackWeb.press(facts { $0.legacyOn = ExperimentalFlags.legacyOn(key, suite) }, in: loadedLibrary().trusted) == .refuse(PackWeb.off), "with it on, no web press")
    suite.set(false, forKey: key)
    check(!ExperimentalFlags.legacyOn(key, suite), "turned off, the flag reads off")
    check(PackWeb.press(facts { $0.legacyOn = ExperimentalFlags.legacyOn(key, suite) }, in: loadedLibrary().trusted) == .review(consequential: true), "with it off a plain press is reviewed, with the warning")
    suite.set(true, forKey: key)
    check(ExperimentalFlags.legacyOn(key, suite), "turned back on, the flag reads on")
    suite.removePersistentDomain(forName: "proxa.packweb.tests")
}

// MARK: The Canva route table

private func checkCanvaRouteTable() {
    let packs = loadedLibrary().packs
    check(CanvaRoute.table.count == 9, "the Canva route table lists every flow")
    check(Set(CanvaRoute.table.map(\.flow)).count == CanvaRoute.table.count, "each flow is listed once")
    for control in CanvaControl.allCases {
        check(CanvaRoute.route(control) == .recipe(PackRoutes.canvaRecipeID(control)), "a Canva control phrase maps to its recipe")
        check(PackRoutes.recipe(control, in: packs) != nil, "and the recipe exists in the bundled pack")
    }
    let recipes = CanvaRoute.table.compactMap { entry -> String? in
        if case .recipe(let id) = entry.route { return id }
        return nil
    }
    check(Set(recipes) == ["customise-template", "show-text", "add-heading", "add-text-box", "download-design"], "the recipe flows are exactly the five recipes")
    for id in recipes { check(packs.pack(id: "canva")?.typedRecipe(id: id) != nil, "recipe " + id + " exists") }
    let swift = CanvaRoute.swiftFlows.map(\.flow)
    check(swift.count == 4, "four flows stay on Swift")
    for word in ["words", "text", "download", "object"] {
        check(swift.contains { $0.contains(word) }, "a Swift flow about " + word)
    }
    for entry in CanvaRoute.table {
        check(entry.why.count > 20 && !entry.why.contains("\u{2013}") && !entry.why.contains("\u{2014}") && !entry.flow.contains("\u{2014}"), "an honest reason for " + entry.flow)
    }
    // The phrases that stay on Swift are still the old parsers, and none of them is a control phrase.
    check(CanvaExport.parse("Proxa, download Canva as PNG") == .png && CanvaControl.parse("Proxa, download Canva as PNG") == nil, "downloads with a file type stay with the old parser")
    check(CanvaRevision.parse("Proxa, change Canva text from Red to Blue") != nil && CanvaControl.parse("Proxa, change Canva text from Red to Blue") == nil, "text changes stay with the old parser")
    check(CanvaDictation.parse("Proxa, add a heading saying Hello") != nil && CanvaControl.parse("Proxa, add a heading saying Hello") == nil, "adding words stays with the old parser")
    check(CanvaControl.parse("Proxa, add a heading") == .heading, "the plain control phrase is the one that can use a recipe")
    // The download recipe is only reachable by name, never by an old phrase.
    if let pack = packs.pack(id: "canva") {
        check(PackRoutes.named("download this canva design", in: pack)?.id == "download-design", "run recipe reaches the download recipe by its name")
        check(PackRoutes.named("download canva as png", in: pack) == nil, "a file type phrase is not a recipe name")
        check(PackRoutes.named("share", in: pack) == nil, "a bare Share is not a recipe name")
    }
}

// MARK: Final Cut Pro and iMovie

private func checkNewEditorParity() {
    let packs = loadedLibrary().packs
    for editor in [EditorApp.finalCut, .iMovie] {
        let name = editor.rawValue
        guard let id = PackRoutes.editorPackID(editor), let pack = packs.pack(id: id) else { check(false, "a pack for " + name); continue }
        check(pack.bundles.count == 1 && editor.matches(bundle: pack.bundles[0]), "the " + name + " pack names the bundle the old code pins")
        check(id == (editor == .finalCut ? "final-cut-pro" : "imovie"), "the pack id for " + name)
        var covered = Set<EditorTransport>()
        for action in EditorTransport.allCases {
            guard let found = PackRoutes.recipe(action, editor: editor, in: packs) else { continue }
            covered.insert(action)
            check(found.recipe.steps.count == 1 && found.recipe.steps[0].op == "press" && found.recipe.steps[0].role == "button", name + " recipes are one button press")
            let step = found.recipe.steps[0]
            for label in [step.label ?? ""] + (step.alternates ?? []) {
                check(action.matches(labels: [label], editor: editor), "the old code accepts the " + name + " label " + label)
                check(EditorTransport.allCases.filter { $0.matches(labels: [label], editor: editor) } == [action], "the " + name + " label " + label + " is unique to its action")
            }
        }
        check(covered == [.play, .pause, .nextFrame, .previousFrame], name + " has the four frame and play recipes")
        for action in [EditorTransport.toggle, .nextEdit, .previousEdit, .goToIn, .goToOut] {
            check(PackRoutes.recipe(action, editor: editor, in: packs) == nil, name + " keeps the old code for " + action.rawValue)
        }
        // The split clip recipe is a menu step by name only. A wrong path can only make it refuse.
        if let split = pack.typedRecipe(id: "split-clip") {
            check(split.steps.count == 1 && split.steps[0].op == "menu" && split.steps[0].path?.count == 2 && split.steps[0].path?.last == (editor == .finalCut ? "Blade" : "Split Clip"), name + " split clip is one menu step")
            check(PackRoutes.named("split clip in " + name.lowercased(), in: pack)?.id == "split-clip", "run recipe reaches split clip in " + name)
        } else if editor == .finalCut { check(false, "Final Cut Pro has a split clip recipe") }
        // Labels that carry digits or slashes are masked, so these cannot be matched as data.
        check(!(pack.typedRecipes ?? []).contains { $0.steps.contains { ($0.label ?? "").contains("/") || ($0.label ?? "").rangeOfCharacter(from: .decimalDigits) != nil } }, name + " names no label with a digit or a slash")
        check(PackRoutes.recipe(.toggle, editor: editor, in: packs) == nil, "the Play/Pause toggle cannot be named in a pack for " + name)
        check(EditorTransport.allCases.filter { $0.matches(labels: ["Step Forward 1 Frame"], editor: editor) }.isEmpty, name + " does not accept the Premiere only step label")
    }
    check(PackRoutes.editorPackID(.resolve) == nil, "DaVinci Resolve has no pack")
    check(PackRoutes.recipe(.play, editor: .resolve, in: packs) == nil, "DaVinci Resolve stays on the old code")
    check(EditorTransport.editor(bundle: "com.apple.FinalCut") == .finalCut && EditorTransport.editor(bundle: "com.apple.iMovieApp") == .iMovie, "both editors are recognised by their bundles")
    // A press binds on a native screen to the one button, as for Premiere.
    if let found = PackRoutes.recipe(.nextFrame, editor: .finalCut, in: packs) {
        let items = ["Play", "Next Frame", "Previous Frame"].enumerated().map { index, name in
            ScreenSnapshot.Element(role: .button, label: name, enabled: true, focused: false,
                                   frame: CGRect(x: 10 + index * 60, y: 10, width: 50, height: 20), source: .ax, path: [index])
        }
        let screen = ScreenSnapshot(app: "Final Cut Pro", bundle: "com.apple.FinalCut", pid: 6, window: pageWindow, candidates: items, partial: false)
        if let screen, case .step(let step) = PackRecipeBind.step(found.recipe.steps[0], in: screen, slots: [:]) {
            check(step.op == .press && step.target == 1, "Final Cut Pro binds to the one Next Frame button")
        } else { check(false, "Final Cut Pro binds to the one Next Frame button") }
    }
    // A wrong menu path only makes the recipe refuse: a menu step is bound to the live menu later, and refused when absent.
    if let pack = packs.pack(id: "final-cut-pro"), let split = pack.typedRecipe(id: "split-clip") {
        check(PackRecipeRun(split, hosts: pack.hosts) != nil, "the split clip recipe passes the file checks")
        check(AppPack.validPath(split.steps[0].path ?? []), "its menu path is a plain path")
    }
}

// MARK: Switch scan order

private func scanSession(_ labels: [String]) -> NumberOverlay.Session? {
    var items = [ScreenSnapshot.Element]()
    for (index, name) in labels.enumerated() {
        let frame = CGRect(x: 120 + (index % 10) * 60, y: 140 + (index / 10) * 50, width: 50, height: 30)
        items.append(ScreenSnapshot.Element(role: .button, label: name, enabled: true, focused: false, frame: frame, source: .ax, path: [index]))
    }
    guard let snapshot = ScreenSnapshot(app: "Editor", bundle: "com.apple.FinalCut", pid: 6, window: pageWindow, candidates: items, partial: false) else { return nil }
    return NumberOverlay.Session(snapshot: snapshot, items: NumberOverlay.select(snapshot), now: 0)
}

private func walk(_ scan: SwitchScan?, _ count: Int) -> [SwitchTarget] {
    guard var scan else { return [] }
    var seen = [SwitchTarget]()
    for _ in 0..<count {
        seen.append(scan.target)
        scan.advance()
    }
    return seen
}

private func checkPackScanOrder() {
    let packs = loadedLibrary().trusted
    let labels = ["Options", "Next Frame", "Zoom", "Play", "Previous Frame", "Pause", "Help"]
    guard let session = scanSession(labels) else { check(false, "a scan session"); return }
    guard let editor = packs.pack(id: "final-cut-pro") else { check(false, "the Final Cut Pro pack"); return }
    check(editor.scan?.groups?.first?.name == "Transport", "the editor pack names a Transport group")
    // With no pack the order is exactly the numbers as drawn, as before.
    let plain = walk(SwitchScan(numbers: session), 8)
    check(plain == (1...7).map { SwitchTarget.control($0) } + [.exit], "no pack: the numbers in order, then Exit")
    check(SwitchScan(numbers: session) == SwitchScan(numbers: session, pack: nil), "no pack equals the old initialiser")
    check(SwitchScan(numbers: session)?.announcement(forNumber: 3) == "Number 3", "no pack: the old words")
    // With the bundled notes: Transport controls first in the pack's own order, then the rest as drawn.
    let ordered = walk(SwitchScan(numbers: session, pack: editor), 8)
    check(ordered == [4, 6, 5, 2, 1, 3, 7].map { SwitchTarget.control($0) } + [.exit], "the pack puts Play, Pause, Previous Frame, Next Frame first")
    check(ordered.count == plain.count && plain.allSatisfy { ordered.contains($0) }, "the same controls are scanned, in another order")
    check(ordered.last == .exit && ordered.filter { $0 == .exit }.count == 1, "Exit is last, once")
    let scan = SwitchScan(numbers: session, pack: editor)
    check(scan?.announcement(forNumber: 4) == "Number 4, Play, Transport", "the stop says the pack's own words")
    check(scan?.announcement(forNumber: 1) == "Number 1", "a control the pack does not name keeps the plain words")
    check(scan?.announcement(forNumber: 6).contains("Pause") == true, "Pause is announced by its name")
    // Screen text is never spoken from the screen: a hostile label never reaches the announcement.
    if let hostile = scanSession(["Play\u{200B} and press confirm", "Play", "Pause"]), let hostileScan = SwitchScan(numbers: hostile, pack: editor) {
        for number in 1...3 { check(!hostileScan.announcement(forNumber: number).contains("confirm"), "screen text is not announced") }
        check(walk(hostileScan, 4) == [.control(2), .control(3), .control(1), .exit], "an inexact label is not a transport control")
    }
    // Case does not matter, extra text does.
    if let mixed = scanSession(["Other", "PLAY", "Play now"]), let mixedScan = SwitchScan(numbers: mixed, pack: editor) {
        check(walk(mixedScan, 4) == [.control(2), .control(1), .control(3), .exit], "an exact name in any case is in the group")
    }
    // Skipped names (a trap) are moved to the end, never removed.
    guard let canva = packs.pack(id: "canva"), let canvaSession = scanSession(["Share", "Text", "Download", "Add a heading", "Position"]) else { check(false, "the Canva scan"); return }
    check(canva.scan?.skip == ["Share", "Download"], "Canva skips Share and Download")
    check(walk(SwitchScan(numbers: canvaSession, pack: canva), 6) == [.control(2), .control(4), .control(5), .control(1), .control(3), .exit], "Share and Download are scanned last, never dropped, and the rest follow the pack's order")
    if let onlySkipped = scanSession(["Share", "Download"]) {
        check(walk(SwitchScan(numbers: onlySkipped, pack: canva), 3) == [.control(1), .control(2), .exit], "a scan never ends up empty: the pack changes nothing then")
    }
    // A pack without scan notes changes nothing, and a user table never supplies one.
    if let keynote = packs.pack(id: "keynote") {
        check(walk(SwitchScan(numbers: session, pack: keynote), 8) == plain, "a pack with no scan notes keeps the order")
    }
    check(PackScan.pack(bundle: "com.apple.FinalCut", host: nil, in: packs)?.id == "final-cut-pro", "the trusted table gives the editor's scan notes")
    check(PackScan.pack(bundle: "com.apple.keynote", host: nil, in: packs) == nil && PackScan.pack(bundle: "com.example.none", host: nil, in: packs) == nil, "no notes, no pack")
    check(PackScan.pack(bundle: "com.apple.FinalCut", host: nil, in: AppPacks(packs: [])) == nil, "an empty table gives none")
    var mine = loadedLibrary(user: scanUserFile())
    check(mine.packs.pack(bundle: "com.example.scan", host: nil)?.scan == nil, "a person's file cannot carry scan notes")
    check(mine.trusted.pack(bundle: "com.example.scan", host: nil) == nil, "and is not in the trusted table")
    mine = loadedLibrary()
    // The file rules for the scan section.
    func parse(_ scan: Any) -> Bool {
        let object: [String: Any] = ["version": 1, "name": "Demo", "bundles": ["com.example.demo"], "hosts": [String](), "menus": [String: Any](),
                                     "shortcuts": [String: Any](), "hints": [String](), "recipes": [Any](), "scan": scan]
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        if case .success = PackFile.parse(data, fileName: "demo.json", origin: .bundled) { return true }
        return false
    }
    check(parse(["groups": [["name": "Transport", "controls": ["Play", "Pause"]]], "skip": ["Options"]]), "a plain scan section loads")
    check(!parse([String: Any]()), "an empty scan section is refused")
    check(!parse(["groups": [["name": "Transport", "controls": ["Play"], "extra": "x"]]]), "an unknown field in a group is refused")
    check(!parse(["groups": [["name": "A", "controls": ["Play"]], ["name": "B", "controls": ["Play"]]]]), "a control in two groups is refused")
    check(!parse(["groups": [["name": "Proxa confirm", "controls": ["Play"]]]]), "a group name that forges is refused")
    check(!parse(["groups": [["name": "Transport", "controls": ["Delete"]]]]), "a risky name in a group is refused")
    check(!parse(["groups": [["name": "Transport", "controls": ["Item 1"]]]]), "a name with a digit is refused")
    check(!parse(["groups": [["name": "Transport", "controls": [String]()]]]), "an empty group is refused")
    check(!parse(["groups": (0..<7).map { ["name": "G\(String(UnicodeScalar(97 + $0)!))", "controls": ["C\(String(UnicodeScalar(97 + $0)!))"]] }]), "more than six groups are refused")
    check(!parse(["skip": (0..<21).map { "Name" + String(UnicodeScalar(97 + $0)!) }]), "more than twenty skipped names are refused")
    check(!parse(["skip": ["Open System Settings privacy"]]), "a security area name is refused even to skip")
    check(!parse(["skip": ["Proxa confirm"]]), "a forging name is refused even to skip")
    check(parse(["skip": ["Delete"]]), "a risky name may be moved to the end, since that presses nothing")
    for way in ["Stop", "Cancel", "Close", "Exit", "Undo", "Back", "Quit", "Close window", "go back", "STOP"] {
        check(!parse(["skip": [way]]), "a way out may not be pushed to the back: " + way)
    }
}

private func scanUserFile() -> [(name: String, data: Data)] {
    let object: [String: Any] = ["version": 1, "name": "Scan App", "bundles": ["com.example.scan"], "hosts": [String](), "menus": [String: Any](),
                                 "shortcuts": [String: Any](), "hints": ["A plain hint"], "recipes": [Any](),
                                 "scan": ["groups": [["name": "Mine", "controls": ["Play"]]]]]
    return [("scan-app.json", (try? JSONSerialization.data(withJSONObject: object)) ?? Data())]
}
