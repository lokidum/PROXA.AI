import Cocoa

// Compile this file only in the separate Desktop integration test executable.
// The local type cannot be passed to any system Accessibility API. AXValue is
// used only to encode and decode in-memory points, sizes and selection ranges.
final class AXUIElement: NSObject {
    var attributes: [String: AnyObject] = [:]
    var actions = [String]()
    var presses = 0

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
        fatalError("Window actions must not request document text")
    }
    if key as String == "AXEnabled", let invalidate = document.onEnabledRead {
        document.onEnabledRead = nil
        invalidate()
    }
    result = node.attributes[key as String]
    return result == nil ? .attributeUnsupported : .success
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
    fatalError("Window actions must never write document attributes")
}
func AXUIElementCopyParameterizedAttributeValue(_ node: AXUIElement, _ key: CFString,
                                               _ input: CFTypeRef, _ result: inout CFTypeRef?) -> AXError {
    fatalError("Window actions must never read document content")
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
    }
}
