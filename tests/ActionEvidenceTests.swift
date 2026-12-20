func checkActionEvidence() {
    typealias Sample = ActionEvidence.Sample
    let hidden = Sample.sidebar(showing:false)
    let shown = Sample.sidebar(showing:true)
    check(ActionEvidence(baseline:hidden,down:true) == nil,"sidebar needs no scroll direction")
    check(ActionEvidence(baseline:.scroll(0),down:nil) == nil,"scroll needs a direction")

    for invalid in [Double.nan, .infinity, -.infinity, -0.1, 1.1] {
        check(ActionEvidence(baseline:.scroll(invalid),down:false) == nil,"invalid scroll baseline")
    }
    var jitter = ActionEvidence(baseline:.scroll(0.5),down:true)!
    check(jitter.observe(.scroll(0.5.nextUp)) == nil && jitter.observe(.scroll(0.5.nextUp)) == nil,"tiny position jitter")
    for down in [true,false] {
        let baseline = Sample.scroll(0.5)
        let moved = Sample.scroll(down ? 0.6 : 0.4)
        let beyond = Sample.scroll(down ? 1 : 0)
        let opposite = Sample.scroll(down ? 0.4 : 0.6)
        let message = down ? "Scrolled down" : "Scrolled up"
        for next in [moved,beyond] {
            var receipt = ActionEvidence(baseline:baseline,down:down)!
            check(receipt.observe(baseline) == nil && receipt.observe(baseline) == nil,"stationary scroll")
            check(receipt.observe(moved) == nil,"wait for second scroll observation")
            check(receipt.observe(next) == message,"consistent directional movement")
            check(receipt.observe(next) == nil && receipt.observe(next) == nil,"single scroll receipt")
        }
        let invalid: [Sample?] = [nil, shown, opposite, .scroll(.nan), .scroll(.infinity), .scroll(-1), .scroll(2)]
        for bad in invalid {
            var receipt = ActionEvidence(baseline:baseline,down:down)!
            check(receipt.observe(bad) == nil && receipt.observe(moved) == nil &&
                  receipt.observe(moved) == nil,"invalid or opposite movement ends observation")
        }
        for reversal in [moved,baseline,opposite] {
            var receipt = ActionEvidence(baseline:baseline,down:down)!
            check(receipt.observe(beyond) == nil && receipt.observe(reversal) == nil &&
                  receipt.observe(beyond) == nil && receipt.observe(beyond) == nil,"scroll reversal ends observation")
        }
    }

    for (start,end,message) in [(hidden,shown,"Sidebar shown"),(shown,hidden,"Sidebar hidden")] {
        var receipt = ActionEvidence(baseline:start,down:nil)!
        check(receipt.observe(start) == nil && receipt.observe(start) == nil,"unchanged sidebar")
        check(receipt.observe(end) == nil && receipt.observe(end) == message,"stable inverse sidebar label")
        check(receipt.observe(end) == nil && receipt.observe(end) == nil,"single sidebar receipt")
        for bad in [nil,start,Sample.scroll(0.5)] {
            var stale = ActionEvidence(baseline:start,down:nil)!
            check(stale.observe(end) == nil && stale.observe(bad) == nil &&
                  stale.observe(end) == nil && stale.observe(end) == nil,"sidebar reversal or mismatch")
        }
    }
}
