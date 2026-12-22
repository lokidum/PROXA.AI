#if DEBUG
import AppKit
import Carbon
import Security

@MainActor extension App {
    /// Exercises the real query policy and reads only a dedicated child. The
    /// profile-bound launch is a test transport, never an agent permission.
    func agentChromeTrial() async -> Never {
        let code = await ChromeSearchTrial.run()
        exit(code)
    }
}

@MainActor private enum ChromeSearchTrial {
    private struct Sample: @unchecked Sendable, Equatable {
        let focus:BrowserManual.GuideFocus<AXUIElement>
        let address:String
        let privacy:String
    }

    // This test always launches the executable with a fresh profile. The
    // production resolver intentionally rejects multiple running instances.
    private nonisolated static func signature(_ executable:URL) -> Data? {
        let bundle = URL(fileURLWithPath:"/Applications/Google Chrome.app",isDirectory:true)
        guard executable.path == bundle.appendingPathComponent("Contents/MacOS/Google Chrome").path,
              executable.resolvingSymlinksInPath().path == executable.path,
              Bundle(url:bundle)?.executableURL?.path == executable.path,
              let rule = BrowserManual.requirement(for:"com.google.Chrome") else { return nil }
        var code:SecStaticCode?
        var requirement:SecRequirement?
        var details:CFDictionary?
        guard SecStaticCodeCreateWithPath(executable as CFURL,[],&code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString,[],&requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSDoNotValidateResources),requirement) == errSecSuccess,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&details) == errSecSuccess,
              let info = details as? [String:Any],
              info[kSecCodeInfoIdentifier as String] as? String == "com.google.Chrome" else { return nil }
        return info[kSecCodeInfoUnique as String] as? Data
    }

    static func run() async -> Int32 {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let route = ContextSearch.chromeSearch("Search for dogs with Chrome",currentChrome:false),
              route == .search("dogs"),
              ContextSearch.chromeSearch("Search for dogs",currentChrome:true) == route,
              route.destination.absoluteString == "https://www.google.com/search?q=dogs"
        else { print("Chrome trial preflight failed"); return 2 }
        let executable = URL(fileURLWithPath:"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        guard let signature = await Task.detached(priority:.userInitiated,operation:{
            Self.signature(executable)
        }).value, !Task.isCancelled else { print("Chrome trial signature unavailable"); return 2 }
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        let start = root.appendingPathComponent("start.html")
        let profile = root.appendingPathComponent("Profile",isDirectory:true)
        let flags = ["--user-data-dir="+profile.path,
                     "--no-first-run","--no-default-browser-check","--disable-background-networking",
                     "--disable-sync","--force-renderer-accessibility"]
        func process(_ url:URL) -> Process {
            let task = Process()
            task.executableURL = executable
            task.arguments = flags + [url.absoluteString]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            return task
        }
        let chrome = process(start)
        let launch = process(route.destination)
        do {
            try files.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        } catch { print("Chrome trial temporary directory unavailable"); return 3 }
        let code:Int32
        do {
            try "<title>Proxa trial</title><button autofocus>Example</button>".write(to:start,atomically:true,encoding:.utf8)
            try files.createDirectory(at:profile,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            let identifier = try files.attributesOfItem(atPath:profile.path)[.systemFileNumber] as? NSNumber
            guard let identifier, profile.resolvingSymlinksInPath().path == profile.path else { throw CocoaError(.fileReadUnknown) }
            try chrome.run()
            code = try await observe(chrome,launch:launch,start:start,signature:signature,profile:profile,inode:identifier)
        } catch { print("Chrome trial launch or observation failed"); code = 4 }
        // Only the two Process instances created above belong to this trial.
        for child in [launch,chrome] where child.isRunning { child.terminate() }
        for _ in 0..<60 {
            if !chrome.isRunning && !launch.isRunning { break }
            try? await Task.sleep(for:.milliseconds(50))
        }
        guard !chrome.isRunning, !launch.isRunning else { print("Chrome trial cleanup pending"); return 8 }
        do { try files.removeItem(at:root) }
        catch { print("Chrome trial profile cleanup failed"); return 9 }
        return code
    }

    private static func sample(pid:pid_t,window:ScreenBinding.Window) async -> Sample? {
        await BrowserManual.readPage(pid:pid,chromeOnly:true) { tree in
            // Judge the window first, by the shared rule, and read the address only after.
            let front = try tree.focused().window
            let judged = BrowserManual.windowPrivacy(tree,window:front)
            guard judged.read, PrivateWindow.mayRead(judged.verdict,bundle:tree.bundle,install:BrowserManual.install(tree)),
                  let focus = try BrowserManual.guideFocus(tree,chrome:true), focus.window == front,
                  let area = focus.area, try tree.owned(area),
                  try tree.frame(focus.window)?.integral == window.bounds.integral,
                  try tree.sheetFree(focus.window), try !tree.flag(area,"AXBusy"),
                  let address = try tree.text(area,"AXURL") else { return nil }
            // Chrome is never confirmed not private: "unknown" means no private signal after a complete read.
            let privacy = judged.verdict.signal.rawValue
            guard try BrowserManual.guideFocus(tree,chrome:true) == focus,
                  try tree.text(area,"AXURL") == address else { return nil }
            return Sample(focus:focus,address:address,privacy:privacy)
        }
    }

    private static func exactSearch(_ address:String) -> Bool {
        guard let parts = URLComponents(string:address), parts.scheme == "https",
              parts.host == "www.google.com", parts.port == nil, parts.user == nil, parts.password == nil,
              parts.percentEncodedPath == "/search", parts.fragment == nil,
              let terms = parts.queryItems?.filter({ $0.name == "q" }) else { return false }
        return terms.count == 1 && terms.first?.value == "dogs"
    }

    private static func observe(_ chrome:Process,launch:Process,start:URL,signature:Data,profile:URL,inode:NSNumber) async throws -> Int32 {
        let pid = chrome.processIdentifier
        func front() -> AppIdentity? {
            guard chrome.isRunning, pid > 0, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  let origin = MacWorkspace().active, origin.pid == pid, origin.bundle == "com.google.Chrome",
                  origin.path == "/Applications/Google Chrome.app" else { return nil }
            return origin
        }
        var original:Sample?
        var pinned:ScreenBinding.Window?
        for _ in 0..<100 {
            try await Task.sleep(for:.milliseconds(100))
            guard chrome.isRunning else { return 4 }
            guard front() != nil, let window = ScreenBinding.frontWindow(pid),
                  let page = await sample(pid:pid,window:window), page.focus.role == "AXButton",
                  let local = URL(string:page.address), local.isFileURL,
                  local.resolvingSymlinksInPath() == start.resolvingSymlinksInPath() else { continue }
            if page == original { pinned = window; break }
            original = page
        }
        guard let original, let window = pinned,
              let binding = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),pointer:.zero,visible:false),
              let origin = front(), binding.isCurrent(for:pid),
              let exe = launch.executableURL, exe == chrome.executableURL,
              await Task.detached(priority:.userInitiated,operation:{ Self.signature(exe) }).value == signature,
              let running = NSRunningApplication(processIdentifier:pid), running.isFinishedLaunching,
              running.executableURL?.path == exe.path, MacWorkspace.identity(running) == origin,
              !Task.isCancelled, await sample(pid:pid,window:window) == original,
              profile.resolvingSymlinksInPath().path == profile.path,
              try FileManager.default.attributesOfItem(atPath:profile.path)[.systemFileNumber] as? NSNumber == inode,
              front() == origin, binding.isCurrent(for:pid) else { print("Chrome trial start unverified"); return 5 }
        let began = ContinuousClock.now
        try launch.run()
        print("Chrome route verified, isolated navigation requested")
        var previous:Sample?
        var changed = false
        for _ in 0..<80 {
            try await Task.sleep(for:.milliseconds(150))
            guard front() == origin, binding.isCurrent(for:pid) else { print("Chrome trial lost foreground window"); return 6 }
            guard let page = await sample(pid:pid,window:window),
                  page.focus.window == original.focus.window, page.focus.area != original.focus.area
            else { previous = nil; continue }
            changed = true
            guard exactSearch(page.address) else { previous = nil; continue }
            guard page == previous else { previous = page; continue }
            guard front() == origin, binding.isCurrent(for:pid) else { return 6 }
            let elapsed = began.duration(to:.now)
            let onset = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(16)))
            var inventory:ScreenSnapshot?
            if let onset, onset.focus == page.focus {
                inventory = await SnapshotReader.read(origin,binding:binding,onset:onset)
            }
            guard front() == origin, binding.isCurrent(for:pid),
                  await sample(pid:pid,window:window) == page, front() == origin else { return 6 }
            print("Chrome same process and window, changed tab, exact query stable",elapsed)
            print("Privacy metadata",page.privacy,"onset",onset?.focus == page.focus,
                  // Gate, not confirmed: the trial reports whether the shared gate issued the same stamp.
                  "page stamp",onset?.pageStamp == page.address.hashValue,
                  "snapshot",inventory != nil,"partial",inventory?.partial == true)
            return 0
        }
        print("Chrome stable query unverified, changed tab",changed)
        return 7
    }
}
#endif
