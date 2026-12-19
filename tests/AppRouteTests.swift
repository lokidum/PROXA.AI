import Foundation

func runAppRouteTests() {
    let parse = AppRoute.parse
    check(parse("Switch to Preview then Finder.") == ["Preview","Finder"], "two running apps")
    check(parse("  SWITCH TO   Notes then switch to Text Edit then Notes! ") == ["Notes","TextEdit","Notes"], "repeat explicit switch")
    check(parse("Switch to Calendar then Preview then Contacts then Safari") == ["Calendar","Preview","Contacts","Safari"], "four switches")
    for text in ["switch to Preview", "switch to Finder then Finder", "switch to Text Edit then TextEdit",
                 "switch to Finder then Preview then Finder then Music then Maps", "switch to Preview then",
                 "switch to Finder then launch Music", "switch to Finder then send", "show Finder then Music",
                 "draft switch to Preview then Music", "switch to Preview then Terminal", "switch to Notes then stop",
                 "switch to Music\nthen Notes", "switch to Pre\u{200B}view then Notes", "switch to Notes then Maps!!",
                 "switch to Notes then switch to switch to Preview", "switch to Finder then Notes" + String(repeating:" ", count:160)] {
        check(parse(text) == nil, "reject malformed route")
    }
    let date = Date(timeIntervalSinceReferenceDate: 900)
    let finder = AppIdentity(pid: 10, path: AppIdentity.systemPath("Finder"), bundle: "com.apple.finder", launched: date)
    let preview = AppIdentity(pid: 11, path: AppIdentity.systemPath("Preview"), bundle: "com.apple.Preview", launched: date)
    let music = AppIdentity(pid: 12, path: AppIdentity.systemPath("Music"), bundle: "com.apple.Music", launched: date)
    let restarted = AppIdentity(pid: finder.pid, path: finder.path, bundle: finder.bundle, launched: date.addingTimeInterval(1))
    let catalogue = [finder, music, preview]
    func route(_ names: [String], _ candidates: [AppIdentity], _ expiry: TimeInterval = 120) -> AppRoute? {
        AppRoute(names: names, origin: finder, candidates: candidates, deadline: expiry)
    }
    let order = ["Preview","Finder","Preview","Music"]
    guard let plan = route(order, catalogue) else { preconditionFailure("Return route missing") }
    check(plan.names == order && plan.legs.count == 4, "preserve full order")
    check(plan.legs.map(\.apps.origin) == [finder,preview,finder,preview], "bind each expected origin")
    check(plan.legs.map { $0.apps.choices[$0.index] } == [preview,finder,preview,music], "pin each target")
    check(Set(plan.legs.map(\.apps.id)).count == 4, "separate approval sessions")
    check(plan.legs.allSatisfy { $0.apps.deadline == plan.deadline }, "shared deadline")
    check(plan.id != route(order,catalogue)?.id, "unique route identity")
    let second = plan.legs[1]
    check(!second.apps.valid(second.index, front:preview, candidates:[preview,restarted], now:20), "reject a relaunched return target")
    check(!second.apps.valid(second.index, front:preview, candidates:catalogue, now:120), "second step cannot extend expiry")
    for bad in [[], ["Preview"], ["Finder","Preview"], ["Music","Music"], ["Preview","Terminal"],
                ["Preview","Finder","Music","Finder","Preview"], ["Preview","music"]] {
        check(route(bad, catalogue) == nil, "reject invalid route before first switch")
    }
    for candidates in [[preview,music], [preview,finder], [preview,music,restarted], catalogue + [music], catalogue + [preview]] {
        check(route(order,candidates) == nil, "reject missing or ambiguous future switch")
    }
    for expiry in [0.0, -1, .nan, .infinity] {
        check(route(order,catalogue,expiry) == nil, "reject invalid deadline")
    }
}
