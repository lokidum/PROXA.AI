import AppKit
import Security

/// Lookup and signing checks run on the launch worker. Only a display name is
/// accepted from speech. The URL always comes from a known installation root.
struct LaunchTarget: Equatable, Sendable {
    let name: String
    let url: URL
    let bundle: String
    private let signingHash: Data

    private static let chromePath = "/Applications/Google Chrome.app"
    private static let chromeBundle = "com.google.Chrome"
    var isChrome: Bool { bundle == Self.chromeBundle && url.path == Self.chromePath }

    private static let prohibited = [
        "terminal", "iterm", "script editor", "scripteditor", "automator", "shortcuts",
        "system settings", "systempreferences", "passwords", "installer", "uninstall",
        "disk utility", "diskutility", "admin", "keychain", "activity monitor", "console",
        "time machine", "screen sharing", "screensharing", "proxa"
    ]

    static func resolve(_ name: String) -> LaunchTarget? {
        guard !name.isEmpty, name.utf8.count <= 100,
              name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) &&
                  !$0.properties.isDefaultIgnorableCodePoint }),
              !name.contains("/"), !name.contains(":"), !name.contains("\\"),
              !name.hasPrefix("."), !name.lowercased().hasSuffix(".app") else { return nil }
        let key = name.lowercased()
        let chrome = key == "chrome" || key == "google chrome"
        let builtIn = chrome ? nil : Command.apps[key == "text edit" ? "textedit" : key]
        let url: URL
        if chrome {
            url = URL(fileURLWithPath:chromePath,isDirectory:true)
        } else if let builtIn {
            url = URL(fileURLWithPath:AppIdentity.systemPath(builtIn),isDirectory:true)
        } else {
            guard let found = installed(key) else { return nil }
            url = found
        }
        let title = url.deletingPathExtension().lastPathComponent
        // Safari is a system-provided link into the signed OS cryptex.
        guard builtIn == "Safari" || url.resolvingSymlinksInPath().path == url.path,
              let info = Bundle(url:url)?.infoDictionary,
              let bundle = info["CFBundleIdentifier"] as? String, !bundle.isEmpty,
              info["CFBundlePackageType"] as? String == (builtIn == "Finder" ? "FNDR" : "APPL"),
              disabledOrAbsent(info["LSUIElement"]), disabledOrAbsent(info["LSBackgroundOnly"]),
              !prohibited.contains(where:{ key.contains($0) || bundle.lowercased().contains($0) }),
              chrome == (bundle == chromeBundle),
              let hash = signature(url,bundle:bundle,apple:builtIn != nil || url.path.hasPrefix("/System/")) else { return nil }
        let target = LaunchTarget(name:title,url:url,bundle:bundle,signingHash:hash)
        let running = NSRunningApplication.runningApplications(withBundleIdentifier:bundle).filter { !$0.isTerminated }
        guard running.count <= 1, running.allSatisfy({ $0.activationPolicy == .regular && target.sameLocation($0) }) else { return nil }
        return target
    }

    /// Re-resolve after approval to catch replacements and new ambiguities.
    func valid() -> Bool { Self.resolve(name) == self }

    func matches(_ app:NSRunningApplication) -> Bool {
        !app.isTerminated && app.isFinishedLaunching && app.activationPolicy == .regular && sameLocation(app)
    }

    private func sameLocation(_ app:NSRunningApplication) -> Bool {
        guard app.bundleIdentifier == bundle, let actual = app.bundleURL else { return false }
        if bundle == "com.apple.Safari" {
            return actual.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path
        }
        return actual.path == url.path
    }

    private static func disabledOrAbsent(_ value:Any?) -> Bool {
        guard let value else { return true }
        if let number = value as? NSNumber { return !number.boolValue }
        if let text = value as? String { return ["0","false","no"].contains(text.lowercased()) }
        return false
    }

    private static func installed(_ key:String) -> URL? {
        let files = FileManager.default
        let roots = [URL(fileURLWithPath:"/Applications"), URL(fileURLWithPath:"/System/Applications"),
                     files.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var match: URL?
        for root in roots {
            guard files.fileExists(atPath:root.path) else { continue }
            var failed = false
            guard let items = files.enumerator(at:root,includingPropertiesForKeys:[],
                                               options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles],
                                               errorHandler:{ _,_ in failed = true; return false }) else { return nil }
            for (index,item) in items.enumerated() {
                guard index < 1024 else { return nil }
                guard let file = item as? URL, file.lastPathComponent.lowercased() == key + ".app" else { continue }
                guard match == nil else { return nil }
                match = file
            }
            guard !failed else { return nil }
        }
        return match
    }

    private static func signature(_ url:URL,bundle:String,apple:Bool) -> Data? {
        let rule: String
        if bundle == chromeBundle {
            rule = #"anchor apple generic and identifier "com.google.Chrome" and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
        } else {
            rule = apple ? "anchor apple" : "anchor apple generic"
        }
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var details: CFDictionary?
        // Check the signed executable and identity, without traversing nested
        // frameworks or doing a recursive resource audit on every command.
        guard SecStaticCodeCreateWithPath(url as CFURL,[],&code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString,[],&requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code,SecCSFlags(rawValue:kSecCSDoNotValidateResources),requirement) == errSecSuccess,
              SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&details) == errSecSuccess,
              let info = details as? [String:Any],
              info[kSecCodeInfoIdentifier as String] as? String == bundle else { return nil }
        return info[kSecCodeInfoUnique as String] as? Data
    }
}
