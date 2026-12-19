import AppKit
import Carbon
import ScreenCaptureKit
import Vision

/// A lesson may point at a control, never authorise a click. No window titles,
/// field values, raw OCR strings or images leave this reader.
struct LearningSnapshot: Sendable {
    let app: String
    let labels: [String]
    let status: String
    let pid: pid_t
    let targets: [String:CGPoint]
    fileprivate var window: LearningWindow? = nil
    fileprivate var usedVision = false
}

fileprivate struct LearningWindow: Equatable, Sendable {
    let id: CGWindowID
    let frame: CGRect
    let top: CGFloat
    let owner: AppIdentity
}

@MainActor enum LearningScreen {
    private static let visionKey = "proxa.learning.vision"

    /// The editor list is deliberately narrower for pixels than Accessibility.
    nonisolated private static func supportsVision(_ bundle:String) -> Bool {
        let name = bundle.lowercased()
        return ["com.image-line.flstudio","com.image-line.flstudio20","com.image-line.flstudio21",
                "com.image-line.flstudio24","com.image-line.flstudio25","com.apple.dt.xcode","com.microsoft.vscode",
                "com.microsoft.vscodeinsiders","com.todesktop.230313mzl4w4u92","com.sublimetext.4",
                "com.apple.logic10","com.apple.garageband10","com.apple.imovieapp","com.lemon.lvoverseas",
                "com.apple.finalcut","com.adobe.photoshop","com.adobe.illustrator",
                "com.adobe.premierepro","com.blackmagic-design.davinciresolve","com.figma.desktop"].contains(name)
            || EditorApp.premiere.matches(bundle:bundle) || name.hasPrefix("com.jetbrains.")
    }

    nonisolated private static let vocabulary: [String:String] = {
        let labels = [
            "File","Edit","View","Tools","Window","Help","New","New project","Open","Open folder",
            "Open file","New file","Save","Save as","Undo","Redo","Find","Search","Replace","Back",
            "Forward","Zoom in","Zoom out","Home","New tab","Show sidebar","Hide sidebar","Preferences",
            "Settings","Import","Export","Add","Insert","Share","Format","Play","Pause","Stop","Record",
            "Loop","Mute","Solo","Channel rack","Mixer","Playlist","Browser","Piano roll","Piano roll options",
            "View piano roll","View channel rack","Kick","Snare","Import media","Source editor","Console",
            "Snap","Tempo","Song","Pattern","Pattern mode","Song mode","Metronome","Step sequencer",
            "Transport","Audio settings","Options","Add channel","Automation","Effects","Plugins",
            "Run","Build","Test","Debug","Run and debug","Debug console","Source control","Explorer",
            "Extensions","Navigator","Show navigator","Hide navigator","Project navigator","Inspector",
            "Show inspector","Hide inspector","Terminal","Problems","Output","Editor","Preview",
            "Split Editor","Media Pool","Project panel","Titles","Deliver","Share file","Timeline","Media","Cut","Trim","Effects library","Transitions","Captions","Colour","Color",
            "Audio","Video","Text","Add text","Layers","Properties","Design","Uploads","Elements",
            "Brush","Eraser","Crop","Transform","Move","Select","Mask","Opacity","Canvas","Artboard"
        ]
        return Dictionary(uniqueKeysWithValues:labels.map { ($0.lowercased(),$0) })
    }()

    nonisolated private static func label(_ raw:String) -> String? {
        guard raw.utf8.count <= 48 else { return nil }
        var key = raw.trimmingCharacters(in:.whitespaces)
        if key.hasSuffix("…") { key.removeLast() }
        if key.hasSuffix("...") { key.removeLast(3) }
        return vocabulary[key.lowercased()]
    }

    static func resourceApp(_ pid:pid_t) -> URL? {
        guard pid > 0, pid != getpid(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              app.activationPolicy == .regular, let id = MacWorkspace.identity(app), allowed(id),
              let url = app.bundleURL, url.isFileURL,
              (try? url.resourceValues(forKeys:[.volumeIsLocalKey]).volumeIsLocal) == true else { return nil }
        return url
    }

    private static func allowed(_ identity:AppIdentity) -> Bool {
        let bundle = identity.bundle.lowercased()
        return !DirectControl.isProtected(bundle) &&
            !["mail","messages","ichat","facetime","contacts","addressbook","calendar","ical",
              "whatsapp","telegram","signal","slack","teams","zoom","proton","health","finance",
              "authenticator","vault","keeper","notes","journal"].contains(where:bundle.contains)
    }

    nonisolated private static func bounds(_ element:AXUIElement) -> CGRect? {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let p:AXValue = attribute(element,"AXPosition"), let s:AXValue = attribute(element,"AXSize"),
              AXValueGetValue(p,.cgPoint,&origin), AXValueGetValue(s,.cgSize,&size),
              origin.x.isFinite, origin.y.isFinite, (1...100_000).contains(size.width),
              (1...100_000).contains(size.height) else { return nil }
        return CGRect(origin:origin,size:size)
    }

    nonisolated private static func focused(_ pid:pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.025)
        guard let window:AXUIElement = attribute(app,"AXFocusedWindow") else { return nil }
        AXUIElementSetMessagingTimeout(window,0.025)
        guard attribute(window,"AXSubrole") as String? == "AXStandardWindow",
              attribute(window,"AXModal") as Bool? != true else { return nil }
        if let focus:AXUIElement = attribute(app,"AXFocusedUIElement") {
            AXUIElementSetMessagingTimeout(focus,0.025)
            if attribute(focus,"AXSubrole") as String? == "AXSecureTextField" { return nil }
        }
        var sheets: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window,"AXSheets" as CFString,&sheets) {
        case .success: guard (sheets as? [AXUIElement])?.isEmpty == true else { return nil }
        case .attributeUnsupported,.noValue: break
        default: return nil
        }
        return window
    }

    private static func currentWindow(_ owner:AppIdentity) -> LearningWindow? {
        guard allowed(owner), !IsSecureEventInputEnabled(), AXIsProcessTrusted(),
              let screen = NSScreen.screens.first,
              let window = focused(owner.pid), let frame = bounds(window),
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]],
              let first = rows.first(where: {
                  ($0[kCGWindowOwnerPID as String] as? pid_t) == owner.pid &&
                  ($0[kCGWindowLayer as String] as? Int) == 0 &&
                  ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
              }),
              let id = first[kCGWindowNumber as String] as? CGWindowID,
              let rect = first[kCGWindowBounds as String] as? NSDictionary,
              let actual = CGRect(dictionaryRepresentation:rect), actual.integral == frame.integral,
              MacWorkspace().active == owner else { return nil }
        return LearningWindow(id:id,frame:frame,top:screen.frame.maxY,owner:owner)
    }

    static func isCurrent(_ snapshot:LearningSnapshot) -> Bool {
        guard (NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1) == snapshot.pid else { return false }
        guard let window = snapshot.window else { return snapshot.labels.isEmpty && snapshot.targets.isEmpty }
        guard let owner = MacWorkspace().active, owner.pid == snapshot.pid else { return false }
        if snapshot.usedVision && (!UserDefaults.standard.bool(forKey:visionKey) || !CGPreflightScreenCaptureAccess()) { return false }
        return owner == window.owner && currentWindow(owner) == window
    }

    private struct Controls:Sendable {
        var labels:[String] = []
        var targets:[String:CGPoint] = [:]
        var allowPixels = true
        mutating func add(_ name:String, point:CGPoint) {
            if labels.contains(name) {
                if let old = targets[name], hypot(old.x-point.x,old.y-point.y) > 8 {
                    targets.removeValue(forKey:name)
                }
            } else if labels.count < 32 {
                labels.append(name)
                targets[name] = point
            }
        }
    }

    nonisolated private static func inspect(_ window:LearningWindow, strip:CGRect) async -> Controls? {
        guard let root = focused(window.owner.pid), bounds(root) == window.frame else { return nil }
        let limit = ProcessInfo.processInfo.systemUptime + 0.55
        var nodes = [root], index = 0
        var result = Controls()
        while index < nodes.count {
            guard !Task.isCancelled else { return nil }
            guard ProcessInfo.processInfo.systemUptime < limit else { result.allowPixels = false; break }
            let node = nodes[index]
            index += 1
            AXUIElementSetMessagingTimeout(node,0.018)
            guard let role:String = attribute(node,"AXRole") else { result.allowPixels = false; continue }
            if ["AXSheet","AXDialog","AXSystemDialog","AXSecureTextField"].contains(role) { return nil }
            if ["AXTextArea","AXTextField","AXComboBox","AXWebArea","AXDocument","AXSearchField"].contains(role) {
                if attribute(node,"AXSubrole") as String? == "AXSecureTextField" { return nil }
                if bounds(node)?.intersects(strip) != false { result.allowPixels = false }
                continue
            }
            if ["AXButton","AXRadioButton","AXCheckBox","AXPopUpButton","AXMenuButton","AXSlider",
                "AXDisclosureTriangle","AXTab"].contains(role) {
                guard let frame = bounds(node), window.frame.contains(frame),
                      let attached:AXUIElement = attribute(node,"AXWindow"), CFEqual(attached,root) else { continue }
                // Never use AXValue, AXHelp, file names, window titles or text content as instructions.
                for key in ["AXTitle","AXDescription"] {
                    guard let raw:String = attribute(node,key), let name = label(raw) else { continue }
                    result.add(name,point:CGPoint(x:frame.midX,y:window.top-frame.midY))
                    break
                }
                continue
            }
            guard ["AXWindow","AXGroup","AXToolbar","AXSplitGroup","AXTabGroup","AXRadioGroup",
                   "AXScrollArea","AXLayoutArea","AXUnknown"].contains(role) else { continue }
            var count = 0
            switch AXUIElementGetAttributeValueCount(node,"AXChildren" as CFString,&count) {
            case .success: break
            case .attributeUnsupported,.noValue: continue
            default: result.allowPixels = false; continue
            }
            if count == 0 { continue }
            guard count <= 450-nodes.count else { result.allowPixels = false; continue }
            var values:CFArray?
            guard AXUIElementCopyAttributeValues(node,"AXChildren" as CFString,0,count,&values) == .success,
                  let children = values as? [AXUIElement], children.count == count else {
                result.allowPixels = false
                continue
            }
            nodes += children
        }
        return result
    }

    nonisolated private static func recognise(_ image:CGImage, strip:CGRect, top:CGFloat) async -> Controls {
        var result = Controls()
        guard !Task.isCancelled else { return result }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do { try VNImageRequestHandler(cgImage:image,orientation:.up).perform([request]) }
        catch { return result }
        for observation in (request.results ?? []).prefix(100) {
            guard !Task.isCancelled, let candidate = observation.topCandidates(1).first,
                  candidate.confidence >= 0.75, let name = label(candidate.string) else { continue }
            let box = observation.boundingBox
            let point = CGPoint(x:strip.minX + box.midX * strip.width,
                                y:top - strip.maxY + box.midY * strip.height)
            result.add(name,point:point)
        }
        return result
    }

    @available(macOS 14.2, *)
    private static func readToolbar(_ window:LearningWindow, strip:CGRect) async throws -> Controls? {
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        guard let match = content.windows.first(where: {
            $0.windowID == window.id && $0.owningApplication?.processID == window.owner.pid &&
            $0.frame.integral == window.frame.integral && $0.windowLayer == 0
        }), !Task.isCancelled, currentWindow(window.owner) == window,
              UserDefaults.standard.bool(forKey:visionKey), CGPreflightScreenCaptureAccess() else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow:match)
        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.includeChildWindows = false
        config.ignoreShadowsSingleWindow = true
        config.sourceRect = strip.offsetBy(dx:-window.frame.minX,dy:-window.frame.minY)
        config.width = Int(strip.width * 2)
        config.height = Int(strip.height * 2)
        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        guard !Task.isCancelled, currentWindow(window.owner) == window,
              UserDefaults.standard.bool(forKey:visionKey), CGPreflightScreenCaptureAccess() else { return nil }
        return await recognise(image,strip:strip,top:window.top)
    }

    static func read() async -> LearningSnapshot {
        let active = NSWorkspace.shared.frontmostApplication
        let name = String((active?.localizedName ?? "Current app").prefix(64))
        let pid = active?.processIdentifier ?? -1
        func empty(_ status:String) -> LearningSnapshot {
            LearningSnapshot(app:name,labels:[],status:status,pid:pid,targets:[:])
        }
        guard let active, active.activationPolicy == .regular, pid != getpid(),
              let owner = MacWorkspace.identity(active), allowed(owner), !IsSecureEventInputEnabled() else {
            return empty("Screen details are private here.")
        }
        guard AXIsProcessTrusted() else { return empty("Accessibility is off. Using the app name only.") }
        guard !Task.isCancelled, let window = currentWindow(owner) else {
            return empty("Choose a standard window for screen guidance.")
        }
        let strip = CGRect(x:window.frame.minX,y:window.frame.minY,
                           width:min(window.frame.width,2400),height:min(window.frame.height*0.20,96)).integral
        guard var controls = await inspect(window,strip:strip),
              !Task.isCancelled, currentWindow(owner) == window else { return empty("Screen changed or private.") }
        var usedVision = false
        var status = controls.labels.isEmpty ? "No recognised controls. Using the app name." : "Accessible controls"
        if #available(macOS 14.2, *), UserDefaults.standard.bool(forKey:visionKey),
           supportsVision(owner.bundle), controls.allowPixels, strip.height >= 18 {
            if CGPreflightScreenCaptureAccess() {
                do {
                    if let optical = try await readToolbar(window,strip:strip) {
                        guard !Task.isCancelled, UserDefaults.standard.bool(forKey:visionKey),
                              CGPreflightScreenCaptureAccess(), currentWindow(owner) == window else {
                            return empty("Screen changed or private.")
                        }
                        for key in optical.labels where !controls.labels.contains(key) {
                            if let point = optical.targets[key] { controls.add(key,point:point); usedVision = true }
                        }
                        if !optical.labels.isEmpty { status = "Controls and local toolbar reading" }
                    }
                } catch { status = "Toolbar reading unavailable. Using accessible controls only." }
            } else { status = "Screen access is off. Using accessible controls only." }
        }
        guard !Task.isCancelled, currentWindow(owner) == window else { return empty("Screen changed or private.") }
        let screens = NSScreen.screens.map(\.visibleFrame)
        controls.targets = controls.targets.filter { item in screens.contains { $0.contains(item.value) } }
        var result = LearningSnapshot(app:name,labels:controls.labels,status:status,pid:pid,targets:controls.targets)
        result.window = window
        result.usedVision = usedVision
        return result
    }

    static func check() {
        precondition(label("Piano roll") == "Piano roll" && label("PLAY") == "Play")
        precondition(label("New File…") == "New file" && label("View Channel Rack") == "View channel rack")
        precondition(label("My project.flp") == nil && label("Send code 1234") == nil)
        precondition(label("Play\nStop") == nil && label("someone@example.org") == nil)
        precondition(supportsVision("com.image-line.FLStudio") && !supportsVision("com.apple.Safari"))
        var controls = Controls()
        controls.add("Play",point:.zero)
        controls.add("Play",point:CGPoint(x:120,y:0))
        precondition(controls.labels == ["Play"] && controls.targets["Play"] == nil)
        let privateApp = AppIdentity(pid:1,path:"/Example",bundle:"com.apple.Passwords",launched:.distantPast)
        precondition(!allowed(privateApp))
    }
}
