import Cocoa

// Compile this file only in the separate Desktop integration test executable.
// The local type cannot be passed to any system Accessibility API. AXValue is
// used only to encode and decode in-memory points, sizes and selection ranges.
final class AXUIElement: NSObject {
    var attributes: [String: AnyObject] = [:]
    var actions = [String]()
    var presses = 0
    // Only write and search tests opt in. Never consult the mutable global document
    // from a delayed bounds probe after the Desktop completion has fired.
    var allowsText = false
    var writeStatus = AXError.success
    var selectionWrites = 0
    var alterSelection = false
    var writes = 0
    var alterWrite = false

    func load(_ text: String, selection: NSRange) {
        precondition(allowsText)
        var range = CFRange(location: selection.location, length: selection.length)
        attributes["AXValue"] = text as NSString
        attributes["AXNumberOfCharacters"] = NSNumber(value: text.utf16.count)
        attributes["AXSelectedTextRange"] = AXValueCreate(.cfRange, &range)
        attributes["AXSelectedText"] = (text as NSString).substring(with: selection) as NSString
    }

    var contents: String { attributes["AXValue"] as! String }

    func move(_ rect: CGRect) {
        var point = rect.origin
        var size = rect.size
        attributes["AXPosition"] = AXValueCreate(.cgPoint, &point)
        attributes["AXSize"] = AXValueCreate(.cgSize, &size)
    }
}

struct RunningFixture {
    var processIdentifier: pid_t = 42
    var bundleURL: URL? = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
    var bundleIdentifier: String? = "com.apple.TextEdit"
}

final class NSWorkspace {
    static let shared = NSWorkspace()
    var frontmostApplication: RunningFixture? = RunningFixture()
}

final class ProcessInfo {
    static let processInfo = ProcessInfo()
    var systemUptime: TimeInterval = 100
}

private final class Document {
    let app = AXUIElement()
    let window = AXUIElement()
    let field = AXUIElement()
    let zoom = AXUIElement()
    let minimise = AXUIElement()
    let bounds = CGRect(x: 20, y: 40, width: 500, height: 300)
    let zoomBounds = CGRect(x: 70, y: 50, width: 14, height: 14)
    var trusted = true
    var onEnabledRead: (() -> Void)?
    var pressStatus = AXError.success
    var presses: Int { zoom.presses + minimise.presses }

    init() {
        var caret = CFRange(location: 0, length: 0)
        app.attributes = ["AXFocusedWindow": window, "AXFocusedUIElement": field]
        window.attributes = ["AXSubrole": "AXStandardWindow" as NSString, "AXMinimized": NSNumber(value: false),
                             "AXSheets": NSArray(), "AXZoomButton": zoom, "AXMinimizeButton": minimise]
        window.move(bounds)
        field.attributes = ["AXRole": "AXTextArea" as NSString, "AXWindow": window,
                            "AXNumberOfCharacters": NSNumber(value: 0),
                            "AXSelectedTextRange": AXValueCreate(.cfRange, &caret)!]
        for (node, key) in [(zoom, "AXZoomButton"), (minimise, "AXMinimizeButton")] {
            node.attributes = ["AXRole": "AXButton" as NSString, "AXSubrole": key as NSString,
                               "AXEnabled": NSNumber(value: true)]
            node.actions = ["AXPress"]
        }
        zoom.move(zoomBounds)
        minimise.move(zoomBounds.offsetBy(dx: -20, dy: 0))
    }
}

// The driver only mutates the fixture between completed Desktop queue requests.
private var document = Document()
let AXIsProcessTrusted: () -> Bool = { document.trusted }
let AXUIElementCreateApplication: (pid_t) -> AXUIElement = { pid in
    precondition(pid == 42)
    return document.app
}
func AXUIElementSetMessagingTimeout(_ node: AXUIElement, _ timeout: Float) {}
func AXUIElementCopyAttributeValue(_ node: AXUIElement, _ key: CFString, _ result: inout CFTypeRef?) -> AXError {
    if key as String == "AXValue" || key as String == "AXSelectedText" {
        precondition(node.allowsText, "Window actions must not request document text")
    }
    if key as String == "AXEnabled", let invalidate = document.onEnabledRead {
        document.onEnabledRead = nil
        invalidate()
    }
    result = node.attributes[key as String]
    return result == nil ? .attributeUnsupported : .success
}
func AXUIElementIsAttributeSettable(_ node: AXUIElement, _ key: CFString, _ result: inout DarwinBoolean) -> AXError {
    result = DarwinBoolean(node.attributes[key as String] != nil)
    return .success
}
func AXUIElementCopyActionNames(_ node: AXUIElement, _ result: inout CFArray?) -> AXError {
    result = node.actions as CFArray
    return .success
}
func AXUIElementPerformAction(_ node: AXUIElement, _ action: CFString) -> AXError {
    precondition(action as String == "AXPress" && (node === document.zoom || node === document.minimise))
    node.presses += 1
    if node === document.zoom { document.window.move(document.bounds.insetBy(dx: -10, dy: -10)) }
    else { document.window.attributes["AXMinimized"] = NSNumber(value: true) }
    return document.pressStatus
}
func AXUIElementSetAttributeValue(_ node: AXUIElement, _ key: CFString, _ value: CFTypeRef) -> AXError {
    precondition(node.allowsText, "Window actions must never write document attributes")
    var range = CFRange()
    switch key as String {
    case "AXSelectedTextRange":
        precondition(AXValueGetValue(value as! AXValue, .cfRange, &range))
        node.selectionWrites += 1
        let actual = node.alterSelection ? NSRange(location: 0, length: 0) : NSRange(location: range.location, length: range.length)
        node.load(node.contents, selection: actual)
    case "AXSelectedText":
        node.writes += 1
        guard node.writeStatus == .success else { return node.writeStatus }
        let selection = node.attributes["AXSelectedTextRange"] as! AXValue
        precondition(AXValueGetValue(selection, .cfRange, &range))
        let replacement = node.alterWrite ? "Different" : value as! String
        let span = NSRange(location: range.location, length: range.length)
        let updated = (node.contents as NSString).replacingCharacters(in: span, with: replacement)
        node.load(updated, selection: NSRange(location: range.location + replacement.utf16.count, length: 0))
    default: fatalError("Unexpected document mutation")
    }
    return .success
}
func AXUIElementCopyParameterizedAttributeValue(_ node: AXUIElement, _ key: CFString,
                                               _ input: CFTypeRef, _ result: inout CFTypeRef?) -> AXError {
    precondition(node.allowsText, "Window actions must never read document content")
    return .attributeUnsupported
}

private func kindOf(_ gate: DictationInsert.Gate) -> String {
    switch gate {
    case .insert: return "insert"
    case .ask: return "ask"
    case .refuse: return "refuse"
    }
}

@main
struct WindowFixture {
    static func main() async {
        let desktop = Desktop()
        var checks = 0
        func check(_ condition: Bool, _ name: String) {
            precondition(condition, name)
            checks += 1
        }
        func prepare(_ configure: () -> Void = {}) async -> WindowNumbers? {
            document = Document()
            NSWorkspace.shared.frontmostApplication = RunningFixture()
            ProcessInfo.processInfo.systemUptime = 100
            configure()
            desktop.capture(42)
            return await withCheckedContinuation { continuation in
                desktop.prepareNumbers(pid: 42) { continuation.resume(returning: $0) }
            }
        }
        func valid(_ id: UUID) async -> Bool {
            await withCheckedContinuation { continuation in
                desktop.validateNumbers(id: id) { continuation.resume(returning: $0) }
            }
        }
        func press(_ id: UUID, _ choice: WindowChoice = .zoom) async -> String {
            await withCheckedContinuation { continuation in
                desktop.performNumber(id: id, choice: choice) { continuation.resume(returning: $0) }
            }
        }

        let both = await prepare()!
        check(both.frames.count == 2 && both.frames[.zoom] == document.zoomBounds, "capture both controls")
        check(await valid(both.id), "validate through the real Desktop queue")
        check(await press(both.id) == "TextEdit resized", "verify zoom after press")
        _ = await press(both.id)
        check(document.zoom.presses == 1 && document.minimise.presses == 0, "consume exactly once")
        let single = await prepare { document.zoom.actions = [] }!
        check(single.frames.count == 1 && single.frames[.minimise] != nil, "preserve numbering without zoom")
        check(await press(single.id, .minimise) == "TextEdit minimised", "verify minimise")
        check(document.minimise.presses == 1 && document.zoom.presses == 0, "only press the selected button")

        let old = await prepare()!
        let newer = await prepare()!
        _ = await press(old.id)
        check(document.presses == 0, "never apply stale choice to a newer window")
        check(await valid(newer.id), "stale choice does not consume a new snapshot")
        desktop.cancel()
        _ = await press(newer.id)
        check(document.presses == 0, "Stop revokes pending action")

        func reject(_ label: String, _ mutate: () -> Void) async {
            let snapshot = await prepare()!
            mutate()
            _ = await press(snapshot.id)
            check(document.presses == 0, label)
        }
        await reject("moved window") { document.window.move(document.bounds.offsetBy(dx: 1, dy: 0)) }
        await reject("moved control") { document.zoom.move(document.zoomBounds.offsetBy(dx: 1, dy: 0)) }
        await reject("disabled control") { document.zoom.attributes["AXEnabled"] = NSNumber(value: false) }
        await reject("lost press capability") { document.zoom.actions = [] }
        await reject("Stop during a button query") { document.onEnabledRead = { desktop.cancel() } }
        check(document.onEnabledRead == nil, "Stop ran during the AXEnabled query")
        await reject("permission revoked") { document.trusted = false }
        await reject("expired snapshot") { ProcessInfo.processInfo.systemUptime = 115 }
        await reject("sheet appeared") { document.window.attributes["AXSheets"] = [AXUIElement()] as NSArray }
        await reject("front app changed") { NSWorkspace.shared.frontmostApplication?.processIdentifier = 7 }
        await reject("focus changed") { document.app.attributes["AXFocusedUIElement"] = AXUIElement() }
        await reject("same geometry, replacement button") {
            let replacement = AXUIElement()
            replacement.attributes = document.zoom.attributes
            replacement.actions = document.zoom.actions
            document.window.attributes["AXZoomButton"] = replacement
        }
        let mixed = await prepare { document.minimise.move(document.zoomBounds) }
        check(mixed == nil, "do not display overlapping controls")
        let timeout = await prepare { document.pressStatus = .cannotComplete }!
        check(await press(timeout.id) == "Could not verify the change. Check TextEdit.", "unknown press outcome")
        _ = await press(timeout.id)
        check(document.presses == 1, "do not retry a timed out press")
        print("\(checks) synthetic Desktop window integration checks passed")
        checks = 0

        let text = "Hi Mia,\n" + String(repeating: "🌊", count: 510) + "\nOpen Finder"
        let caret = NSRange(location: 2, length: 0)
        func stage(_ selection: NSRange = NSRange(location: 2, length: 0)) async -> Bool {
            document = Document()
            document.field.allowsText = true
            document.field.load("A BC", selection: selection)
            desktop.capture(42)
            return await withCheckedContinuation { continuation in
                desktop.prepareWrite(text, pid: 42, isDraft: true) { continuation.resume(returning: $0) }
            }
        }
        func execute(_ command: Command) async -> String {
            await withCheckedContinuation { continuation in
                desktop.execute(command, pid: 42) { continuation.resume(returning: $0) }
            }
        }
        check(await stage(), "prepare a long multiline draft at the caret")
        check(await execute(.write(text)) == "Inserted · text verified", "read back the exact insertion")
        check(document.field.contents == "A " + text + "BC", "preserve neighbouring text and literal commands")
        _ = await execute(.write(text))
        check(document.field.writes == 1, "consume the prepared target once")
        desktop.capture(42)
        check(await execute(.undo) == "Restored · text verified", "verify undo after fresh capture")
        check(document.field.contents == "A BC" && document.field.writes == 2, "restore the exact original")
        check(await stage(NSRange(location: 1, length: 1)) == false, "never overwrite selected text")

        func refuse(_ name: String, _ change: () -> Void) async {
            let ready = await stage()
            precondition(ready, name)
            change()
            _ = await execute(.write(text))
            check(document.field.writes == 0, name)
        }
        await refuse("same length document edit") { document.field.load("A XY", selection: caret) }
        await refuse("replacement window") { document.app.attributes["AXFocusedWindow"] = AXUIElement() }
        await refuse("different field owner") { document.field.attributes["AXWindow"] = AXUIElement() }
        await refuse("modal sheet") { document.window.attributes["AXSheets"] = [AXUIElement()] as NSArray }
        await refuse("Stop after preparation") { desktop.cancel() }
        await refuse("revoked permission") { document.trusted = false }
        document.trusted = true
        _ = await execute(.write(text))
        check(document.field.writes == 0, "restoring trust cannot revive a failed attempt")
        await refuse("moved caret") { document.field.load("A BC",selection:NSRange(location:1,length:0)) }
        await refuse("expired target") { ProcessInfo.processInfo.systemUptime += 25 }
        check(await stage(), "prepare before testing substituted payload")
        _ = await execute(.write(text + "x"))
        check(document.field.writes == 0, "changed payload refused")
        check(await stage(), "prepare before unsupported attribute")
        document.field.writeStatus = .attributeUnsupported
        check(await execute(.write(text)) != "Inserted · text verified", "unsupported writes never report success")
        _ = await execute(.write(text))
        check(document.field.writes == 1 && document.field.contents == "A BC", "do not retry a failed write")

        check(await stage(), "prepare for unexpected readback")
        document.field.alterWrite = true
        check(await execute(.write(text)) == "Check insertion · undo unavailable", "do not claim success after altered write")
        desktop.capture(42)
        check(await execute(.undo) == "Cannot safely undo" && document.field.writes == 1, "no undo after altered write")
        check(await stage(), "prepare for stale undo")
        check(await execute(.write(text)) == "Inserted · text verified", "insert before external edit")
        document.field.load("Z " + text + "BC", selection: caret)
        desktop.capture(42)
        check(await execute(.undo) == "Cannot safely undo", "refuse undo after same length edit")
        check(document.field.writes == 1, "leave edited document untouched")
        print("\(checks) synthetic Desktop draft transfer checks passed")

        // Dictation insert (`proxa.dictation.insert`): the same lease, identity checks, write and readback, for the
        // listed native apps, with the pure gate deciding in between.
        checks = 0
        let notes = WritingContext(bundle: "com.apple.Notes", fieldRole: "AXTextArea")
        let onsetTarget = InsertTarget(pid: 42, context: notes)
        let dictated = "Plan: launch on 12 May"
        func front(_ bundle: String, _ path: String) {
            var app = RunningFixture()
            app.bundleIdentifier = bundle
            app.bundleURL = URL(fileURLWithPath: path)
            NSWorkspace.shared.frontmostApplication = app
        }
        func read(_ bound: Desktop.DictationBinding?, context: WritingContext? = notes) async -> InsertField? {
            await withCheckedContinuation { continuation in
                desktop.captureDictation(42, context: context, bound: bound) { continuation.resume(returning: $0) }
            }
        }
        func prepared(_ text: String) async -> Bool {
            await withCheckedContinuation { continuation in
                desktop.prepareWrite(text, pid: 42, isDraft: true) { continuation.resume(returning: $0) }
            }
        }
        func notesDocument() {
            document = Document()
            document.field.allowsText = true
            document.field.load("A BC", selection: NSRange(location: 2, length: 0))
            front("com.apple.Notes", "/System/Applications/Notes.app")
            ProcessInfo.processInfo.systemUptime = 100
        }
        func gateNow(_ reading: InsertField?) -> DictationInsert.Gate {
            DictationInsert.gate(text: dictated, format: .document, onset: onsetTarget, now: reading)
        }
        notesDocument()
        let bound = desktop.bindDictation(42)
        check(bound != nil, "bind the field at speech onset in a listed app")
        let reading = await read(bound)
        check(reading?.role == "AXTextArea" && reading?.sameField == true && reading?.sameWindow == true, "read the same field")
        check(gateNow(reading) == .insert(dictated), "the gate allows an ordinary Notes field")
        check(await prepared(dictated), "prepare the existing verified write")
        check(await execute(.write(dictated)) == "Inserted · text verified", "read back the exact insertion")
        check(document.field.contents == "A " + dictated + "BC", "the text is at the caret and nothing else changed")
        desktop.capture(42)
        check(await execute(.undo) != "Restored · text verified", "TextEdit capture alone is not widened to Notes")
        let undoRead = await read(nil)
        check(undoRead != nil, "read the field again for undo")
        check(await execute(.undo) == "Restored · text verified" && document.field.contents == "A BC", "the existing undo restores the text")

        notesDocument()
        _ = await read(desktop.bindDictation(42))
        desktop.cancel()
        _ = await prepared(dictated)
        _ = await execute(.write(dictated))
        check(document.field.writes == 0, "Stop after the read means nothing is inserted")

        notesDocument()
        let stopBound = desktop.bindDictation(42)
        _ = await read(stopBound)
        check(await prepared(dictated), "prepare before Stop")
        desktop.cancel()
        _ = await execute(.write(dictated))
        check(document.field.writes == 0, "Stop between the card and the write means nothing is inserted")

        notesDocument()
        let first = desktop.bindDictation(42)
        let impostor = AXUIElement()
        impostor.allowsText = true
        impostor.attributes = document.field.attributes
        document.app.attributes["AXFocusedUIElement"] = impostor
        let other = await read(first)
        check(other?.sameField == false && gateNow(other) != .insert(dictated), "another field is refused by the gate")
        check(await prepared(dictated) == false, "and no target is held for it")

        notesDocument()
        let windowBound = desktop.bindDictation(42)
        document.app.attributes["AXFocusedWindow"] = AXUIElement()
        let otherWindow = await read(windowBound)
        check(otherWindow == nil || otherWindow?.sameWindow == false, "another window is refused")
        check(await prepared(dictated) == false, "no target for another window")

        notesDocument()
        document.field.attributes["AXDOMTag"] = "TEXTAREA" as NSString
        let web = await read(nil)
        check(web?.web == true && kindOf(gateNow(web)) == "refuse", "a web text box is refused")
        check(await prepared(dictated) == false, "no write path for a web text box")

        notesDocument()
        document.window.attributes["AXSheets"] = [AXUIElement()] as NSArray
        let sheet = await read(nil)
        check(sheet?.sheet == true && kindOf(gateNow(sheet)) == "refuse", "a sheet refuses")

        notesDocument()
        document.field.attributes["AXSubrole"] = "AXSecureTextField" as NSString
        let secure = await read(nil)
        check(secure?.secure == true && kindOf(gateNow(secure)) == "refuse", "a secure field refuses")
        check(await prepared(dictated) == false, "no write path for a secure field")

        notesDocument()
        document.field.attributes["AXSelectedText"] = nil
        let readOnly = await read(nil)
        check(readOnly?.writable == false && kindOf(gateNow(readOnly)) == "refuse", "a field that cannot be written refuses")

        notesDocument()
        document.field.attributes["AXRole"] = "AXStaticText" as NSString
        let notText = await read(nil)
        check(kindOf(gateNow(notText)) == "refuse", "a non-text role refuses")

        notesDocument()
        front("com.google.Chrome", "/Applications/Google Chrome.app")
        check(await read(nil) == nil && kindOf(gateNow(nil)) == "refuse", "Chrome is not in scope")
        check(await prepared(dictated) == false, "nothing is held for Chrome")

        notesDocument()
        front("com.apple.Notes", "/Applications/Notes.app")
        check(await read(nil) == nil, "a copy of Notes outside the system folder is not trusted")

        notesDocument()
        _ = await read(nil)
        check(await prepared(dictated), "prepare before an altered readback")
        document.field.alterWrite = true
        check(await execute(.write(dictated)) == Desktop.unverified, "a mismatch says it could not confirm the text")
        let afterMismatch = await read(nil)
        check(afterMismatch != nil, "read the field after a mismatch")
        check(await execute(.undo) == "Cannot safely undo" && document.field.writes == 1, "the existing undo refuses a field that does not match")
        print("\(checks) synthetic Desktop dictation insert checks passed")

        checks = 0
        let original = "🌊 Tuesday then TUESDAY."
        let start = NSRange(location: 0, length: 0)
        func search(_ query: String = "tuesday") async -> SearchSnapshot {
            document = Document()
            NSWorkspace.shared.frontmostApplication = RunningFixture()
            ProcessInfo.processInfo.systemUptime = 100
            document.field.allowsText = true
            document.field.load(original, selection: start)
            desktop.capture(42)
            let snapshot: SearchSnapshot? = await withCheckedContinuation { continuation in
                desktop.prepareSearch(query, pid: 42) { continuation.resume(returning: $0) }
            }
            precondition(document.field.selectionWrites == 0 && document.field.writes == 0, "review must not mutate a document")
            return snapshot!
        }
        func selectMatch(_ id: UUID, _ index: Int = 0) async -> Bool {
            let verified: Bool = await withCheckedContinuation { continuation in
                desktop.selectMatch(id: id, index: index) { continuation.resume(returning: $0) }
            }
            precondition(document.field.writes == 0, "search must never write document text")
            return verified
        }
        func validateSearch(_ id: UUID) async -> Bool {
            await withCheckedContinuation { continuation in
                desktop.validateSearch(id:id) { continuation.resume(returning:$0) }
            }
        }
        let watched = await search()
        document.field.allowsText = false
        check(await validateSearch(watched.id), "validate focus without reading the document")
        document.app.attributes["AXFocusedWindow"] = AXUIElement()
        check(await validateSearch(watched.id) == false, "dismiss on same-app document switch")
        document.app.attributes["AXFocusedWindow"] = document.window
        document.field.allowsText = true
        check(await selectMatch(watched.id) == false, "returning to the window cannot revive the match")
        let found = await search()
        check(found.matches.map(\.text) == ["Tuesday", "TUESDAY"], "preserve original casing and occurrence order")
        check(await selectMatch(found.id, 1), "verify the second occurrence after a surrogate pair")
        var selected = CFRange()
        precondition(AXValueGetValue(document.field.attributes["AXSelectedTextRange"] as! AXValue, .cfRange, &selected))
        check(selected.location == "🌊 Tuesday then ".utf16.count && selected.length == 7, "select the exact UTF16 range")
        check(document.field.contents == original && document.field.selectionWrites == 1, "leave the original text intact")
        check(await selectMatch(found.id, 1) == false && document.field.selectionWrites == 1, "consume the selection once")
        let absent = await search("Wednesday")
        check(absent.matches.isEmpty, "no matches is distinct from an unavailable target")
        check(await selectMatch(absent.id) == false && document.field.selectionWrites == 0, "never select from an empty result")
        let stale = await search()
        let current = await search()
        check(await selectMatch(stale.id) == false && document.field.selectionWrites == 0, "stale search cannot select a new target")
        check(await selectMatch(current.id), "a stale ID cannot consume another search")
        func rejectMatch(_ name: String, index: Int = 0, _ mutate: () -> Void = {}) async {
            let reviewed = await search()
            mutate()
            check(await selectMatch(reviewed.id, index) == false && document.field.selectionWrites == 0, name)
        }
        await rejectMatch("reject a negative choice", index: -1)
        await rejectMatch("reject an out-of-bounds choice", index: 2)
        await rejectMatch("same-length change outside matched phrase") {
            document.field.load("🌊 Tuesday when TUESDAY.", selection: start)
        }
        await rejectMatch("moved caret invalidates review") {
            document.field.load(original, selection: NSRange(location: 2, length: 0))
        }
        await rejectMatch("sheet appeared during review") { document.window.attributes["AXSheets"] = [AXUIElement()] as NSArray }
        await rejectMatch("focused field changed during review") { document.app.attributes["AXFocusedUIElement"] = AXUIElement() }
        await rejectMatch("expired search target") { ProcessInfo.processInfo.systemUptime += 25 }
        await rejectMatch("Stop cancels the reviewed search") { desktop.cancel() }
        let revoked = await search()
        document.trusted = false
        check(await selectMatch(revoked.id) == false && document.field.selectionWrites == 0, "permission revoked")
        document.trusted = true
        check(await selectMatch(revoked.id) == false && document.field.selectionWrites == 0, "permission restoration cannot revive approval")
        let altered = await search()
        document.field.alterSelection = true
        check(await selectMatch(altered.id) == false && document.field.selectionWrites == 1, "false success fails range verification")
        check(await selectMatch(altered.id) == false && document.field.selectionWrites == 1, "do not retry an unverified selection")
        print("\(checks) synthetic Desktop search and selection checks passed")
    }
}
