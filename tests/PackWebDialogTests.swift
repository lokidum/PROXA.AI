import Foundation

/// A bundled web recipe step that expects a dialog (core/PackWebDialog.swift). Hostile cases first: a dialog in a frame,
/// two dialogs, a step without the flag, a person's file with the flag, a label outside the dialog and look-alike hosts.
func checkPackWebDialog() {
    checkDialogKinds()
    checkDialogFrames()
    checkTwoDialogs()
    checkDialogStepGate()
    checkDialogUserFiles()
    checkDialogBinding()
    checkDialogHosts()
}

private let chrome = "com.google.Chrome"
private let page = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 1200, height: 800))

private func bundledLibrary(user: [(name: String, data: Data)] = []) -> PackLibrary {
    var files = [(name: String, data: Data)]()
    let folder = FileManager.default.currentDirectoryPath + "/packs/apps"
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() where name.hasSuffix(".json") {
        if let data = FileManager.default.contents(atPath: folder + "/" + name) { files.append((name, data)) }
    }
    return PackRegistry.build(bundled: files, user: user)
}

private func canvaDownload(_ trusted: AppPacks) -> (pack: AppPack, steps: [AppPack.Step])? {
    guard let canva = trusted.pack(id: "canva"), let recipe = canva.typedRecipe(id: "download-design") else { return nil }
    return (canva, recipe.steps)
}

private func element(_ label: String, path: [Int], x: Int = 10, source: ScreenSnapshot.Source = .web) -> ScreenSnapshot.Element {
    ScreenSnapshot.Element(role: .button, label: label, enabled: true, focused: false,
                           frame: CGRect(x: x, y: 40, width: 80, height: 24), source: source, path: path,
                           labelRisk: RiskTier.label(label))
}

private func dialogStep(_ label: String, op: String = "press") -> AppPack.Step {
    AppPack.Step(op: op, role: "button", label: label, alternates: nil, path: nil, keys: nil, slot: nil, url: nil, seconds: nil, dialog: true)
}

// MARK: What a node is

private func checkDialogKinds() {
    typealias D = PackWebDialog
    check(D.kind(role: "AXGroup", subrole: "AXApplicationDialog", tag: "div", modal: true) == .dialog, "an ARIA dialog is a dialog, modal or not")
    check(D.kind(role: "AXGroup", subrole: "AXApplicationDialog", tag: "", modal: false) == .dialog, "an ARIA dialog with no tag")
    check(D.kind(role: "AXGroup", subrole: "", tag: "DIALOG", modal: false) == .dialog, "a dialog element")
    check(D.kind(role: "AXButton", subrole: "", tag: "button", modal: false) == .plain, "a button is plain")
    check(D.kind(role: "AXGroup", subrole: "", tag: "div", modal: false) == .plain, "a group is plain")
    let refused: [(String, String, String, Bool)] = [
        ("AXGroup", "AXApplicationAlertDialog", "div", true),
        ("AXGroup", "AXApplicationAlertDialog", "dialog", false),
        ("AXDialog", "", "", false),
        ("AXGroup", "AXDialog", "", false),
        ("AXGroup", "", "div", true),
        ("AXSheet", "", "", false),
        ("AXTextField", "AXSecureTextField", "input", false),
        ("AXButton", "", "dialog", false),
        ("", "", "", false)
    ]
    for (role, sub, tag, modal) in refused {
        check(D.kind(role: role, subrole: sub, tag: tag, modal: modal) == .refused, "refused node: " + role + " " + sub + " " + tag)
    }
    for (role, sub, tag) in [("AXGroup", "AXApplicationDialog", "iframe"), ("AXGroup", "", "frame"), ("AXGroup", "", "embed"),
                             ("AXGroup", "", "object"), ("AXFrame", "", ""), ("AXGroup", "AXFrame", "div"), ("AXWebArea", "", "IFRAME")] {
        check(D.kind(role: role, subrole: sub, tag: tag, modal: false) == .frame, "a frame: " + role + " " + sub + " " + tag)
    }
}

// MARK: Frames

private func checkDialogFrames() {
    typealias D = PackWebDialog
    let inside = [element("Download", path: [2, 0])]
    // A dialog inside an iframe: the frame refuses the whole read.
    check(D.onlyDialog([.init(kind: .frame, path: [2]), .init(kind: .dialog, path: [2, 0])], partial: false) == nil, "a dialog in an iframe refuses")
    check(D.pick(inside, visits: [.init(kind: .frame, path: [2]), .init(kind: .dialog, path: [2, 0])], partial: false) == nil, "and binds nothing")
    // A frame anywhere else on the page refuses too, as the ordinary reader always did.
    check(D.onlyDialog([.init(kind: .dialog, path: [2]), .init(kind: .frame, path: [5])], partial: false) == nil, "a frame elsewhere refuses")
    check(D.onlyDialog([.init(kind: .dialog, path: [2]), .init(kind: .refused, path: [3])], partial: false) == nil, "an alert dialog or sheet refuses")
    // A partial read cannot prove there is one dialog.
    check(D.onlyDialog([.init(kind: .dialog, path: [2])], partial: true) == nil, "a partial read refuses")
    check(D.onlyDialog([], partial: false) == nil, "no dialog: the step expected one, so it reads nothing")
    check(D.onlyDialog([.init(kind: .dialog, path: [2])], partial: false) == [2], "one dialog in the page's own web area")
}

// MARK: Two dialogs

private func checkTwoDialogs() {
    typealias D = PackWebDialog
    let found = [element("Download", path: [1, 0]), element("Download", path: [2, 0], x: 200)]
    check(D.onlyDialog([.init(kind: .dialog, path: [1]), .init(kind: .dialog, path: [2])], partial: false) == nil, "two dialogs refuse")
    check(D.pick(found, visits: [.init(kind: .dialog, path: [1]), .init(kind: .dialog, path: [2])], partial: false) == nil, "and bind nothing")
    check(D.onlyDialog([.init(kind: .dialog, path: [1]), .init(kind: .dialog, path: [1, 3])], partial: false) == nil, "a dialog inside a dialog refuses")
}

// MARK: The step and the pack

private func checkDialogStepGate() {
    let trusted = bundledLibrary().trusted
    guard let download = canvaDownload(trusted), download.steps.count == 3 else { return check(false, "the Canva download recipe") }
    let canva = download.pack
    check(download.steps[0].dialog == nil && download.steps[0].label == "Share", "Share opens the panel and is an ordinary step")
    check(download.steps[1].dialog == true && download.steps[2].dialog == true, "both Download steps expect the dialog")
    for step in download.steps[1...] {
        check(PackWebDialog.mayRead(step, pack: canva, bundle: chrome, host: "www.canva.com", in: trusted), "a bundled dialog step on Canva may read the dialog")
        check(PackWebDialog.mayRead(step, pack: canva, bundle: chrome, host: "canva.com", in: trusted), "on canva.com as well")
    }
    // A step without the flag reads the page as before, so a dialog still refuses it.
    check(!PackWebDialog.mayRead(download.steps[0], pack: canva, bundle: chrome, host: "www.canva.com", in: trusted), "a step without the flag never reads a dialog")
    var unflagged = download.steps[1]
    unflagged.dialog = nil
    check(!PackWebDialog.mayRead(unflagged, pack: canva, bundle: chrome, host: "www.canva.com", in: trusted), "the same step without the flag refuses")
    unflagged.dialog = false
    check(!PackWebDialog.mayRead(unflagged, pack: canva, bundle: chrome, host: "www.canva.com", in: trusted), "a false flag refuses")
    // A flagged step that is not one of the pack's own steps, a double press, another browser, no pack, no table.
    check(!PackWebDialog.mayRead(dialogStep("Text"), pack: canva, bundle: chrome, host: "www.canva.com", in: trusted), "a step the pack does not hold refuses")
    check(!PackWebDialog.mayRead(dialogStep("Download", op: "doublePress"), pack: canva, bundle: chrome, host: "www.canva.com", in: trusted), "a double press refuses")
    check(!PackWebDialog.mayRead(download.steps[1], pack: canva, bundle: "com.apple.Safari", host: "www.canva.com", in: trusted), "another browser refuses")
    check(!PackWebDialog.mayRead(download.steps[1], pack: nil, bundle: chrome, host: "www.canva.com", in: trusted), "no owner pack refuses")
    check(!PackWebDialog.mayRead(download.steps[1], pack: canva, bundle: chrome, host: nil, in: trusted), "no host refuses")
    check(!PackWebDialog.mayRead(download.steps[1], pack: canva, bundle: chrome, host: "www.canva.com", in: AppPacks(packs: [])), "an empty table refuses")
    // A pack that is not exactly the bundled one, even with the same id and the same step.
    var altered = canva
    altered.hints = ["A plain hint that differs"]
    check(!PackWebDialog.mayRead(download.steps[1], pack: altered, bundle: chrome, host: "www.canva.com", in: trusted), "a pack that is not the bundled one refuses")
}

// MARK: A person's own file

private func checkDialogUserFiles() {
    func file(host: String, label: String, dialog: Any, op: String = "press") -> Data {
        let step: [String: Any] = ["op": op, "role": "button", "label": label, "dialog": dialog]
        let recipe: [String: Any] = ["id": "go", "goal": "press the thing", "aliases": [String](), "steps": [step]]
        let object: [String: Any] = ["version": 1, "name": "Mine", "bundles": [String](), "hosts": [host], "hints": ["A plain hint"],
                                     "typedRecipes": [recipe]]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
    for host in ["canva.com", "www.canva.com", "example.com"] {
        for label in ["Text", "Add a heading"] {
            for flag: Any in [true, false] {
                let result = PackFile.parse(file(host: host, label: label, dialog: flag), fileName: "mine.json", origin: .user)
                if case .failure(let problem) = result {
                    check(problem.message == PackWebDialog.userFile, "a person's file with the dialog field is refused whole: " + host + " " + label)
                } else { check(false, "a person's file with the dialog field is refused: " + host + " " + label) }
            }
        }
    }
    // The table is unchanged by such a file, and the bundled Canva steps keep their flag.
    let base = bundledLibrary()
    let mine = bundledLibrary(user: [("mine.json", file(host: "canva.com", label: "Text", dialog: true))])
    check(mine.trusted == base.trusted && mine.packs == base.packs, "a refused file adds nothing anywhere")
    // Even a bundled file may set it only on a press, only as true, only for a trusted site.
    let ok = PackFile.parse(file(host: "canva.com", label: "Text", dialog: true), fileName: "mine.json", origin: .bundled)
    if case .success = ok { check(true, "a bundled press for canva.com may expect a dialog") } else { check(false, "a bundled press for canva.com may expect a dialog") }
    let bundledRefusals: [(String, Data)] = [
        ("another site", file(host: "example.com", label: "Text", dialog: true)),
        ("a false flag", file(host: "canva.com", label: "Text", dialog: false)),
        ("a double press", file(host: "canva.com", label: "Text", dialog: true, op: "doublePress")),
        ("a look-alike host", file(host: "canva.com.evil.example", label: "Text", dialog: true)),
        ("a text value", file(host: "canva.com", label: "Text", dialog: "yes"))
    ]
    for (name, data) in bundledRefusals {
        if case .success = PackFile.parse(data, fileName: "mine.json", origin: .bundled) { check(false, "a bundled dialog step refused: " + name) } else { check(true, "refused") }
    }
}

// MARK: Only the dialog's controls bind

private func checkDialogBinding() {
    let trusted = bundledLibrary().trusted
    guard let download = canvaDownload(trusted) else { return check(false, "the Canva download recipe") }
    let canva = download.pack
    // The page: Text and a Download outside the dialog, and one Download inside the dialog at [3].
    let found = [element("Text", path: [0]), element("Download", path: [1], x: 100), element("Share", path: [2], x: 190),
                 element("Download", path: [3, 0, 1], x: 300), element("Close", path: [3, 1], x: 400),
                 element("File", path: [0], x: 500, source: .menu)]
    guard let inside = PackWebDialog.pick(found, visits: [.init(kind: .dialog, path: [3])], partial: false) else {
        return check(false, "one dialog gives a snapshot")
    }
    check(inside.map(\.label) == ["Download", "Close"], "only the controls inside the dialog are kept, never the menu bar")
    check(PackWebDialog.inside([3, 0], dialog: [3]) && !PackWebDialog.inside([3], dialog: [3]) && !PackWebDialog.inside([30, 0], dialog: [3]),
          "inside means strictly under the dialog's own place")
    guard let screen = ScreenSnapshot(app: "Chrome", bundle: chrome, pid: 11, window: page, host: "www.canva.com", candidates: inside, partial: false) else {
        return check(false, "a dialog snapshot")
    }
    // The Download inside binds, once, although another Download sits outside the dialog.
    if case .step(let step) = PackRecipeBind.step(download.steps[1], in: screen, slots: [:], web: canva) {
        check(step.op == .press && step.target.map({ screen.elements[$0].path }) == [3, 0, 1], "the dialog's Download binds")
    } else { check(false, "the dialog's Download binds") }
    // Labels outside the dialog never bind during a dialog step.
    for label in ["Text", "Share"] {
        check(PackRecipeBind.step(dialogStep(label), in: screen, slots: [:], web: canva) == .failure(PackRecipeBind.notFound(label)), "a label outside the dialog does not bind: " + label)
    }
    // Two Downloads inside the one dialog still bind nothing: exactly one match, as always.
    let twins = [element("Download", path: [3, 0]), element("Download", path: [3, 1], x: 200)]
    if let both = PackWebDialog.pick(twins, visits: [.init(kind: .dialog, path: [3])], partial: false),
       let twin = ScreenSnapshot(app: "Chrome", bundle: chrome, pid: 11, window: page, host: "www.canva.com", candidates: both, partial: false) {
        check(PackRecipeBind.step(download.steps[1], in: twin, slots: [:], web: canva) == .failure(PackRecipeBind.notFound("Download")), "two matches in the dialog bind nothing")
    } else { check(false, "a dialog with two Downloads") }
    // The ordinary decision still applies to the bound control: the warning, and every refusal.
    let facts = PackWeb.Facts(bundle: chrome, host: "www.canva.com", source: .web, role: .button, enabled: true, label: "Download",
                              objectsOn: true, legacyOn: false, privacy: .ordinary)
    check(PackWeb.press(facts, in: trusted) == .review(consequential: true), "a dialog press is reviewed with the warning")
    var hidden = facts
    hidden.privacy = .unknown
    check(!PackWeb.press(hidden, in: trusted).allowed, "a window that cannot be judged still refuses a dialog press")
}

// MARK: Hosts

private func checkDialogHosts() {
    let trusted = bundledLibrary().trusted
    guard let download = canvaDownload(trusted) else { return check(false, "the Canva download recipe") }
    for host in ["canva.com.evil.example", "evilcanva.com", "xn--canva-9ua.com", "canva.co", "user.canva.com", "design.canva.com",
                 "www.canva.com.evil.example", ".canva.com", "c\u{0430}nva.com", "canva.com:8443x"] {
        check(!PackWebDialog.mayRead(download.steps[1], pack: download.pack, bundle: chrome, host: host, in: trusted), "a look-alike or other host refuses: " + host)
    }
}
