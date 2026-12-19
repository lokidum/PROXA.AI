import Foundation

func runRunningAppsTests() {
    let date = Date(timeIntervalSinceReferenceDate: 1000)
    let origin = AppIdentity(pid: 1, path: "/Applications/Example.app", bundle: "example", launched: date)
    let catalogue = [
        ("Calculator", "calculator"), ("Calendar", "iCal"), ("Contacts", "AddressBook"),
        ("Finder", "finder"), ("Maps", "Maps"), ("Music", "Music"), ("Notes", "Notes"),
        ("Photos", "Photos"), ("Preview", "Preview"), ("Reminders", "reminders"),
        ("Safari", "Safari"), ("TextEdit", "TextEdit")
    ]
    let apps = catalogue.enumerated().map { index, pair in
        let directory = pair.0 == "Finder" ? "/System/Library/CoreServices" :
            pair.0 == "Safari" ? "/Applications" : "/System/Applications"
        return AppIdentity(pid: pid_t(index + 10), path: "\(directory)/\(pair.0).app",
                           bundle: "com.apple." + pair.1, launched: date)
    }
    let finder = apps[3]
    func menu(_ entries: [AppIdentity], _ expiry: TimeInterval = 25) -> RunningApps? {
        RunningApps(origin: origin, candidates: entries, deadline: expiry)
    }
    guard let all = menu([origin] + apps.reversed()), let single = menu([finder]) else {
        preconditionFailure("Supported apps missing")
    }
    check(all.choices == apps, "stable alphabetical order excluding the origin")
    check(Set(apps.compactMap(\.name)) == Set(Command.apps.values), "match supported launch catalogue")
    check(all.id != menu(apps)?.id, "fresh chooser identity")
    let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    for (index, pair) in catalogue.enumerated() {
        for phrase in ["Choose \(pair.0)!", "choose \(index + 1)", "choose number \(words[index])."] {
            check(all.choice(phrase) == index, "exact running app selection")
        }
    }
    check(all.choice("Choose text edit.") == 11, "spoken TextEdit")
    for phrase in ["choose two", "choose to", "choose for", "choose 0", "choose 01", "choose -1", "choose 13",
                   "choose 1 and send", "open Finder", "choose number Finder", "Finder", "1", "stop",
                   "choose\nFinder", "choose Finder\u{200b}", "choose Safari", "choose Finder.."] {
        check(single.choice(phrase) == nil, "reject unlisted, hidden or ambiguous choices")
    }
    check(menu([origin]) == nil && menu([]) == nil, "nothing to switch to")
    check(menu([finder, finder]) == nil, "duplicate identities unavailable")
    check(menu([finder, finder, apps[0]])?.choices == [apps[0]], "ambiguity only removes affected apps")
    for expiry in [0.0, -1, .nan, .infinity] {
        check(menu([finder], expiry) == nil, "invalid deadline")
    }
    let wrongPath = AppIdentity(pid: finder.pid, path: "/tmp/Finder.app", bundle: finder.bundle, launched: date)
    let wrongBundle = AppIdentity(pid: finder.pid, path: finder.path, bundle: "com.apple.Finder", launched: date)
    let noPID = AppIdentity(pid: 0, path: finder.path, bundle: finder.bundle, launched: date)
    let invalidDate = AppIdentity(pid: 3, path: finder.path, bundle: finder.bundle, launched: Date(timeIntervalSinceReferenceDate: .nan))
    for invalid in [wrongPath, wrongBundle, noPID, invalidDate] {
        check(invalid.name == nil && menu([invalid]) == nil, "reject invalid system identity")
    }
    let replacement = AppIdentity(pid: finder.pid, path: finder.path, bundle: finder.bundle, launched: date.addingTimeInterval(1))
    let another = AppIdentity(pid: 90, path: finder.path, bundle: finder.bundle, launched: date)
    for entries in [[], [replacement], [another], [wrongPath], [wrongBundle], [finder, another], [finder, wrongBundle]] {
        check(!single.valid(0, front: origin, candidates: entries, now: 2), "never retarget a selection")
    }
    check(all.valid(3, front: origin, candidates: [finder], now: 24.99), "stable after other apps quit")
    check(single.valid(0, front: origin, candidates: apps, now: 1), "stable after other apps appear")
    for now in [-1.0, 25, 26, .infinity, .nan] {
        check(!single.valid(0, front: origin, candidates: apps, now: now), "reject stale or invalid clock")
    }
    for index in [-1, 1, Int.max] {
        check(!single.valid(index, front: origin, candidates: apps, now: 1), "reject out-of-bounds number")
    }
    let reused = AppIdentity(pid: origin.pid, path: origin.path, bundle: origin.bundle, launched: date.addingTimeInterval(1))
    for changed in [reused, finder] {
        check(!single.valid(0, front: changed, candidates: apps, now: 1), "focus changed")
    }
}
