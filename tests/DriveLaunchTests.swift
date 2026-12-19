import Foundation

func checkDriveLaunch() {
    for phrase in ["open result two", "open result four", "open result 01", "open the second link"] {
        check(ActionPolicy.navigation(phrase) == nil, "never launch a result phrase as an app")
    }
    for phrase in ["Show results.", "Show search results", "list results"] {
        check(ResultCommand.parse(phrase) == .show, "request a visible result list")
    }
    for phrase in ["open link", "Open the link!"] {
        check(ResultCommand.parse(phrase) == .single, "unqualified link is not a numbered choice")
    }
    for phrase in ["hide results", "Dismiss results."] {
        check(ResultCommand.parse(phrase) == .dismiss, "dismiss results")
    }
    for (index, cardinal, ordinal, digit) in [(1,"one","first","1st"), (2,"two","second","2nd"), (3,"three","third","3rd")] {
        for phrase in ["Open result \(cardinal)", "open result \(index).", "open the \(ordinal) link",
                       "Click the \(ordinal) result", "open \(ordinal) result", "open the \(digit) link", "click link \(index)"] {
            check(ResultCommand.parse(phrase) == .open(index), "bounded one-based result number")
        }
    }
    for phrase in ["open result", "open results", "open result zero", "open result 4", "open result -1",
                   "open result 01", "open result two then send", "open the fourth link", "open result1", "open link2", "open the first",
                   "open the first result again", "open result 1.2", "show results then click", "open result two or three",
                   "open result to", "open result\n1", "open result \u{202E}1", "open link now", "click the link"] {
        check(ResultCommand.parse(phrase) == .invalid, "malformed result commands cannot become app launches")
    }
    for phrase in ["open Chrome", "open the Canva link", "open Canva", "search for links", "draft open result one",
                   "Proxa show results", "click here", "show grid", "Open Chrome and search Canva then open link"] {
        check(ResultCommand.parse(phrase) == nil, "leave unrelated routes alone")
    }
    let search = UUID()
    let wrongID = UUID()
    func app(_ pid: pid_t = 101, path: String = "/Applications/Google Chrome.app",
             bundle: String = "com.google.Chrome", born: TimeInterval = 1) -> AppIdentity {
        AppIdentity(pid:pid, path:path, bundle:bundle, launched:Date(timeIntervalSince1970:born))
    }
    let chrome = app()
    let impostors = [app(path:"/tmp/Google Chrome.app"), app(bundle:"example.chrome")]
    let others = impostors + [app(202), app(born:2)]
    func pending(_ command: BrowserCommand?) -> DriveLaunch {
        DriveLaunch(id:search, browser:command, deadline:12)
    }
    for page in CanvaPage.allCases {
        for combined in [false, true] {
            var launch = pending(.searchCanva(page,follow:combined))
            check(launch.requested == combined, "initial intent belongs to search")
            check(launch.requestFollow(now:1), "accept early link")
            check(launch.requestFollow(now:2) && launch.deadline == 12, "duplicate does not extend deadline")
            check(launch.acceptsActivation(chrome), "expected activation")
            check(launch.beginValidation(id:search,chrome:chrome,now:3), "validation takes ownership")
            check(launch.requestFollow(now:4), "duplicate while validating coalesces")
            check(launch.consume(id:search,active:chrome,now:5) == page, "preserve exact official collection")
            check(launch.consume(id:search,active:chrome,now:6) == nil, "one-use follow request")
        }
    }
    for command: BrowserCommand? in [nil,.newTab,.news,.search("canva unofficial"),.youtube("Canva"),.canva(.home)] {
        var launch = pending(command)
        check(!launch.requestFollow(now:1), "unrelated launch never receives a link")
        check(launch.consume(id:search,active:chrome,now:2) == nil, "no cross-provider dispatch")
    }
    var early = pending(.searchCanva(.home,follow:false))
    check(!early.requestFollow(now:12), "deadline is exclusive")
    for other in impostors {
        var launch = pending(.searchCanva(.home,follow:true))
        check(!launch.acceptsActivation(other), "reject wrong Chrome location or bundle")
    }
    for other in others {
        var launch = pending(.searchCanva(.posters,follow:true))
        check(launch.acceptsActivation(chrome) && !launch.acceptsActivation(other), "activation pins Chrome process")
        var validation = pending(.searchCanva(.templates,follow:true))
        check(validation.beginValidation(id:search,chrome:chrome,now:1), "start validation")
        check(validation.consume(id:search,active:other,now:2) == nil, "reject different process at dispatch")
    }
    var late = pending(.searchCanva(.home,follow:true))
    check(!late.beginValidation(id:wrongID,chrome:chrome,now:1), "stale launch cannot approve replacement")
    check(!late.beginValidation(id:search,chrome:chrome,now:12), "late callback ignored")
    var expiry = pending(.searchCanva(.home,follow:true))
    check(expiry.beginValidation(id:search,chrome:chrome,now:11), "before deadline")
    check(expiry.consume(id:search,active:chrome,now:12) == nil, "never extend lifetime during signature validation")
    var duplicate = pending(.searchCanva(.home,follow:true))
    check(duplicate.beginValidation(id:search,chrome:chrome,now:1), "first callback")
    check(!duplicate.beginValidation(id:search,chrome:chrome,now:2), "duplicate callback cannot restart validation")
    check(duplicate.consume(id:wrongID,active:chrome,now:3) == nil, "ignore stale validation")
}
