import Foundation

func checkEfficiency() {
    // ShortLivedCache: a copy is served only while young, never after invalidate, never from a clock that went back.
    var cache = ShortLivedCache<[Int]>(lifetime:0.04)
    check(cache.isEmpty && cache.fresh(at:1) == nil,"an empty cache serves nothing")
    var loads = 0
    func load() -> [Int]? { loads += 1; return [loads] }
    check(cache.value(at:10,load:load) == [1] && loads == 1,"the first read loads")
    check(cache.value(at:10.039,load:load) == [1] && loads == 1,"a read under 40 ms old is reused")
    check(cache.value(at:10.05,load:load) == [2] && loads == 2,"a read older than 40 ms is loaded again")
    cache.invalidate()
    check(cache.fresh(at:10.051) == nil && cache.isEmpty,"invalidate forgets the copy at once")
    check(cache.value(at:20,load:load) == [3],"a read after invalidate loads")
    check(cache.value(at:19.9,load:load) == [4],"a clock that went back never serves a copy")
    check(cache.value(at:30,load:{ nil }) == nil && cache.isEmpty,"a failed load stores nothing")
    check(cache.value(at:30.001,load:load) == [5],"a read after a failed load loads again")

    // LevelGate: about 20 a second, peaks kept, small changes and hidden meters dropped, silence always through.
    var gate = LevelGate()
    check(gate.offer(0.5,at:100,visible:true) == 0.5,"the first level goes through")
    check(gate.offer(0.9,at:100.01,visible:true) == nil,"a second level inside 50 ms waits")
    check(gate.offer(0.3,at:100.02,visible:true) == nil,"still waiting")
    check(gate.offer(0.2,at:100.06,visible:true) == 0.9,"the next one carries the loudest level since the last")
    check(gate.offer(0.905,at:100.12,visible:true) == nil,"a change under 0.02 is not drawn")
    check(gate.offer(0.4,at:100.19,visible:true) == 0.4,"a visible change is drawn")
    check(gate.offer(0.8,at:100.2,visible:false) == nil && gate.offer(0.8,at:100.3,visible:false) == nil,
          "nothing is drawn while the meter is hidden")
    check(gate.offer(0,at:100.31,visible:false) == 0 && gate.published == 0,"silence goes through even while hidden")
    check(gate.offer(0,at:100.32,visible:true) == nil,"repeated silence is not drawn")
    check(gate.offer(0.6,at:100.4,visible:true) == 0.6,"sound after silence is drawn")
    check(gate.offer(0,at:100.401,visible:true) == 0,"silence is not held back by the 50 ms rule")
    var a = LevelGate()
    check(a.offer(0.5,at:0,visible:true) == 0.5 && a.offer(0,at:0.01,visible:true) == 0 &&
          a.offer(0.7,at:0.02,visible:true) == nil && a.offer(0,at:0.08,visible:true) == nil,
          "silence never publishes a louder level held before it")
    var b = LevelGate()
    check(b.offer(0.9,at:0.021,visible:true) == 0.9,"first level")
    for (v,t) in [(0.4,0.03),(0.7,0.04),(0.8,0.05),(0.1,0.06)] { check(b.offer(v,at:t,visible:true) == nil,"inside 50 ms") }
    check(b.offer(0,at:0.062,visible:true) == 0,"silence goes through")
    for (v,t) in [(0.5,0.07),(0.8,0.08),(0.7,0.09)] { check(b.offer(v,at:t,visible:true) == nil,"inside 50 ms after silence") }
    check(b.offer(0,at:0.125,visible:true) == nil,"a second silence does not publish the held 0.8")
    var spaced = LevelGate()
    var shown = 0
    for i in 0..<1000 { if spaced.offer(0.5+0.45*sin(Double(i)*0.9),at:5+Double(i)*0.01,visible:true) != nil { shown += 1 } }
    check(shown <= 201 && shown >= 100,"ten seconds of 100 buffers a second draw about 20 a second")
    check(spaced.offer(.nan,at:50,visible:true) == nil || spaced.published == 0,"a NaN level is treated as silence")

    // QuietDebounce: one waiter for a burst, the wait ends 100 ms after the last notification.
    var quiet = QuietDebounce(quiet:0.1)
    var starts = 0
    for i in 0..<100 { if quiet.note(at:1+Double(i)*0.001) { starts += 1 } }
    check(starts == 1,"a hundred notifications start one waiter")
    let left = quiet.remaining(at:1.1)
    check(left != nil && abs((left ?? 0)-0.099) < 0.0001,"the wait runs to 100 ms after the last notification")
    check(quiet.note(at:1.15) == false,"a notification during the wait does not start another")
    check(quiet.remaining(at:1.2) != nil,"it moved the quiet point")
    check(quiet.remaining(at:1.26) == nil,"the wait ends once the burst is quiet")
    check(quiet.note(at:2) == true,"a later burst starts a new waiter")
    quiet.cancel()
    check(quiet.remaining(at:3) == nil && quiet.note(at:3) == true,"cancel forgets a pending wait")

    // AXBudget: the watch's call timeout sits under the focus check and inside its whole start.
    check(AXBudget.observerAddSeconds > 0.006 && AXBudget.observerAddSeconds <= AXBudget.focusCheckSeconds,
          "one watch call may wait longer than 6 ms but never longer than a focus check")
    check(AXBudget.observerAddSeconds < AXBudget.observerStartSeconds && AXBudget.observerStartSeconds <= 0.05,
          "the whole watch start stays at 50 ms")
    check(AXBudget.observerQuietSeconds == 0.1,"a burst must stay quiet for 100 ms")

    // TimerPolicy.
    check(abs(TimerPolicy.tolerance(forInterval:0.05)-0.01) < 1e-9,"dwell sampling may slip by 10 ms")
    check(TimerPolicy.tolerance(forInterval:0.001) == 0.005,"never under 5 ms")
    check(TimerPolicy.tolerance(forInterval:60) == 0.25,"never over a quarter of a second")
    check(TimerPolicy.tolerance(forInterval:0) == 0 && TimerPolicy.tolerance(forInterval:.nan) == 0,"no slack without an interval")
}
