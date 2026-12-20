import AppKit

/// Local diagnostic only. Never launch an application or enumerate personal documents.
@main struct PairPreflight {
    static func main() {
        var missing = 0
        for name in Command.apps.values.sorted() + ["Chrome"] {
            let before = ProcessInfo.processInfo.systemUptime
            let target = LaunchTarget.resolve(name)
            let expected = name == "Chrome" ? target?.isChrome == true : target?.url.path == AppIdentity.systemPath(name)
            let valid = expected && target?.valid() == true
            if !valid { missing += 1 }
            print(name,valid ? "verified" : "unavailable",Int((ProcessInfo.processInfo.systemUptime-before)*1000),"ms")
        }
        if missing > 0 { exit(1) }
    }
}
