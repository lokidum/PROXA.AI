import Foundation

func checkDriveLaunch() {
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
