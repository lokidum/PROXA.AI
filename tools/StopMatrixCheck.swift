import Foundation

/// Stop at every stage of the real pure plan loop. Each scenario runs once
/// undisturbed to record its events (live checks, reads, model calls, performs
/// and announcements). It then runs again once per event and per variant of
/// that event, with Stop arriving at exactly that point: a live check answers
/// false, or the read, model call, perform or announcement is in flight when
/// Stop lands. After Stop the loop must end as cancelled, announce nothing,
/// perform nothing and make no further model call.
///
/// Events at or after the loop's own decision to end (its final live check and
/// announcement) are checked for the same silence, but the reason is already
/// settled there, so it must equal the undisturbed one.
///
/// No model, network, screen, microphone or Accessibility access is used. This
/// covers the loop, not the executor or the speech recogniser.
@main struct StopMatrixCheck {
    typealias S = ScreenSnapshot
    static let window = ScreenBinding.Window(id:9,bounds:CGRect(x:0,y:0,width:640,height:480))
    nonisolated(unsafe) static var failures:[String] = []
    static func expect(_ ok:Bool,_ name:String) { if !ok { failures.append(name) } }

    static func screen(_ labels:[String]) -> S {
        S(app:"Editor",bundle:"test.editor",pid:37,window:window,candidates:labels.enumerated().map { i,label in
            .init(role:.button,label:label,enabled:true,focused:false,
                  frame:CGRect(x:10,y:10+i*20,width:120,height:16),source:.ax,path:[i])
        },partial:false)!
    }
    /// A window with a plain checkbox, the target of a real wide press.
    static let boldScreen = S(app:"Editor",bundle:"test.editor",pid:37,window:window,candidates:[
        .init(role:.checkbox,label:"Bold",enabled:true,focused:false,frame:CGRect(x:10,y:10,width:60,height:16),source:.ax,path:[0]),
        .init(role:.button,label:"Back",enabled:true,focused:false,frame:CGRect(x:10,y:30,width:60,height:16),source:.ax,path:[1])
    ],partial:false)!

    /// A window with a scroll area, a pop-up and a checkbox, for the wider steps. Each index is a new screen.
    static func rich(_ i:Int) -> S {
        let items:[(S.Role,String)] = [(.button,"Back"),(.scrollArea,"List"),(.popup,"Font Size"),(.checkbox,"Bold"),
                                       (.button,"Page " + String(repeating:"x",count:i + 1))]
        return S(app:"Editor",bundle:"test.editor",pid:37,window:window,candidates:items.enumerated().map { n,item in
            .init(role:item.0,label:item.1,enabled:true,focused:false,
                  frame:CGRect(x:10,y:10+n*20,width:120,height:16),source:.ax,path:[n])
        },partial:false)!
    }

    /// The executor's wide press, as values: the decision reviews it and the
    /// observation finds no change, so the outcome is unverified.
    static func wideOutcome() -> AgentOutcome {
        guard let item = boldScreen.elements.first(where:{ $0.role == .checkbox }),
              case .review = AgentWide.press(AgentWide.control(role:"AXCheckBox",item:item,in:boldScreen,live:.init())) else {
            return .refused
        }
        let seen = AgentWide.Observation(present:true,label:"b",value:"0",enabled:true,bound:true,windows:1,sheets:0,popovers:0)
        let verdict = AgentWide.pressOutcome(role:"AXCheckBox",verdict:AgentWide.effect(seen,seen).map { .effect($0) } ?? .none)
        return verdict == .none ? .unverified(AgentWide.pressedNoChange) : .verified("ok")
    }

    static func wire(_ s:S,_ op:String,_ args:[Any]) -> String {
        String(decoding:try! JSONSerialization.data(withJSONObject:[s.generation.uuidString,op] + args),as:UTF8.self)
    }

    enum Kind { case live, read, model, perform, tell }
    enum Failure:Error { case down }
    static let outcomes:[AgentOutcome] = [.verified("ok"),.cancelled,.refused,.uncertain,.unverified(AgentWide.pressedNoChange)]
    static func variants(_ kind:Kind) -> Int {
        switch kind { case .live,.tell: return 1; case .read,.model: return 2; case .perform: return outcomes.count }
    }

    struct Scenario {
        let name:String
        var goal = "Go back"
        /// The screen the planner sees after this many verified performs.
        let screens:(Int) -> S
        /// Replies by model call number, last one repeated.
        let replies:[(S) -> String]
        var outcome:(Int) -> AgentOutcome = { _ in .verified("ok") }
        var clock:((Int) -> ContinuousClock.Instant)? = nil
        /// The screen read just before acting differs, so the step never rebinds.
        var drifting = false
        /// The model never answers.
        var failing = false
        /// Model calls, counted from zero, that are repairs of an unusable reply.
        var repairs:Set<Int> = []
        /// The reply is a question, so the loop ends by asking it.
        var asks = false
    }

    struct Trigger { let seq:Int; let variant:Int }

    struct Log {
        var kinds:[Kind] = []
        var result:AgentLoopResult?
        var flipped:Int?
        var told:[String] = []
        var modelsAfter = 0, performsAfter = 0, tellsAfter = 0, readsAfter = 0
        var overBudget = false
    }

    @MainActor static func drive(_ sc:Scenario,_ trigger:Trigger?) async -> Log {
        var log = Log()
        var stopped = false
        var turn = 0, performs = 0, verified = 0, ticks = 0
        var planned:S?
        let base = ContinuousClock.now
        /// Notes one event. Returns the variant when Stop lands on this event.
        func hit(_ kind:Kind) -> Int? {
            log.kinds.append(kind)
            let seq = log.kinds.count
            if let flip = log.flipped, seq > flip {
                switch kind {
                case .model: log.modelsAfter += 1
                case .perform: log.performsAfter += 1
                case .tell: log.tellsAfter += 1
                case .read: log.readsAfter += 1
                case .live: break
                }
            }
            if let trigger, trigger.seq == seq { stopped = true; log.flipped = seq; return trigger.variant }
            return nil
        }
        let effects = AgentLoopEffects(
            live:{ _ = hit(.live); return !stopped },
            now:{ ticks += 1; return sc.clock?(ticks) ?? base },
            read:{ op in
                let variant = hit(.read)
                if variant == 1 { return nil }
                if op == nil {
                    planned = sc.screens(verified)
                    return planned
                }
                return sc.drifting ? screen(["Back","Drift \(log.kinds.count)"]) : planned
            },
            model:{ prompt,deadline in
                let variant = hit(.model)
                if deadline <= .zero || deadline > .seconds(12) { log.overBudget = true }
                if variant == 1 || sc.failing { throw Failure.down }
                let reply = sc.replies[min(turn,sc.replies.count-1)]
                turn += 1
                return reply(planned!)
            },
            perform:{ _,_,_ in
                let variant = hit(.perform)
                performs += 1
                let outcome = variant.map { outcomes[$0] } ?? sc.outcome(performs)
                if case .verified = outcome { verified += 1 }
                return outcome
            },
            tell:{ text in _ = hit(.tell); log.told.append(text) })
        log.result = await AgentPlanLoop.run(goal:sc.goal,effects:effects)
        return log
    }

    static let scenarios:[Scenario] = {
        func labels(_ i:Int) -> [String] { ["Back","Forward","Page " + String(repeating:"x",count:i + 1)] }
        let point:(Int) -> (S) -> String = { i in { wire($0,"point",[i % 2]) } }
        let done:(S) -> String = { wire($0,"done",["Finished the task"]) }
        let longRun = (0...14).map { screen(labels($0)) }
        let jumpy = (0...5).map { screen(["Back","Page " + String(repeating:"z",count:$0 + 1)]) }
        return [
            Scenario(name:"one step then done",screens:{ [screen(["Back","Open"]),screen(["Back","Open","Later"])][min($0,1)] },
                     replies:[{ wire($0,"point",[0]) },done]),
            Scenario(name:"four steps then done",screens:{ screen(labels($0)) },
                     replies:(0..<4).map(point) + [done]),
            Scenario(name:"repair then act",screens:{ screen(labels($0)) },
                     replies:[{ _ in "Sure!" },{ wire($0,"point",[0]) },done],repairs:[1]),
            Scenario(name:"repair never fixed",screens:{ screen(labels($0)) },replies:[{ _ in "I would press Back." }],repairs:[1]),
            Scenario(name:"ask a question",screens:{ screen(labels($0)) },
                     replies:[{ wire($0,"ask",["Which button?",["First","Second"]]) }],asks:true),
            Scenario(name:"done straight away",screens:{ screen(labels($0)) },replies:[done]),
            Scenario(name:"model unavailable",screens:{ screen(labels($0)) },replies:[{ _ in "" }],failing:true),
            Scenario(name:"step limit",screens:{ longRun[min($0,14)] },replies:(0..<20).map(point)),
            Scenario(name:"time limit",screens:{ jumpy[min($0,5)] },replies:(0..<9).map { _ in { wire($0,"point",[0]) } },
                     clock:{ _ in ContinuousClock.now }),
            Scenario(name:"failure limit",screens:{ _ in screen(["Back"]) },replies:[{ wire($0,"point",[0]) }]),
            Scenario(name:"screen drifts before acting",screens:{ _ in screen(["Back"]) },
                     replies:[{ wire($0,"point",[0]) }],drifting:true),
            Scenario(name:"review declined",screens:{ screen(labels($0)) },replies:[{ wire($0,"point",[0]) },done],
                     outcome:{ _ in .cancelled }),
            Scenario(name:"refused then done",screens:{ screen(labels($0)) },replies:[{ wire($0,"point",[0]) },done],
                     outcome:{ $0 == 1 ? .refused : .verified("ok") }),
            Scenario(name:"uncertain then done",screens:{ screen(labels($0)) },replies:[{ wire($0,"point",[0]) },done],
                     outcome:{ $0 == 1 ? .uncertain : .verified("ok") }),
            // The wider steps: scroll with no id, zoom, choose, openURL (always unverified) and the read only steps.
            Scenario(name:"scroll then read then done",screens:{ rich(min($0,8)) },
                     replies:[{ wire($0,"scroll",["down","page"]) },{ wire($0,"readSelection",[]) },
                              { wire($0,"describeScreen",[]) },done]),
            Scenario(name:"zoom choose and open link then done",screens:{ rich(min($0,8)) },
                     replies:[{ wire($0,"zoom",["in"]) },{ wire($0,"choose",[2,"Large"]) },
                              { wire($0,"openURL",["https://example.org"]) },done],
                     outcome:{ $0 == 3 ? .unverified(AgentReach.linkSent) : .verified("ok") }),
            Scenario(name:"read and find then done",screens:{ rich(min($0,8)) },
                     replies:[{ wire($0,"read",[3]) },{ wire($0,"findOnPage",["bold"]) },done]),
            // Read this page and the manual lookup: read only steps whose outcome is data. Stop at any event ends each.
            Scenario(name:"read page and manual then done",screens:{ rich(min($0,8)) },
                     replies:[{ wire($0,"readPage",[]) },{ wire($0,"lookupManual",["Pages","Draw shapes"]) },done]),
            // The pointer steps: hover reads help text, a right click leaves a menu that the next choose uses, and a
            // drag and a double click are reviewed. Stop at any event ends each one as cancelled.
            Scenario(name:"hover right click then choose then done",screens:{ rich(min($0,8)) },
                     replies:[{ wire($0,"hover",[0]) },{ wire($0,"secondaryPress",[3]) },{ wire($0,"choose",[3,"Copy"]) },done]),
            Scenario(name:"double click and drag then done",screens:{ rich(min($0,8)) },
                     replies:[{ wire($0,"doublePress",[0]) },{ wire($0,"drag",[0,3]) },
                              { wire($0,"drag",[3,"offset",40,0]) },done],
                     outcome:{ $0 == 2 ? .unverified(AgentPointer.dragUnmoved) : .verified("ok") }),
            Scenario(name:"unverified then done",screens:{ _ in boldScreen },
                     replies:[{ wire($0,"press",[$0.elements.firstIndex { $0.role == .checkbox } ?? 0]) },done],
                     outcome:{ $0 == 1 ? wideOutcome() : .verified("ok") }),
        ]
    }()

    enum Wait { case live, sleep, sample }

    /// Stop during the bounded wait after a wide dispatch (AgentWide.verify),
    /// with and without a menu open. Stop at each live check, sleep and sample
    /// must end the wait as cancelled with no later sample, and a menu step must
    /// close its menu exactly once.
    @MainActor static func waits() async -> Int {
        var count = 0
        let before = AgentWide.Observation(present:true,label:"t",value:"0",enabled:true,bound:true,windows:1,sheets:0,popovers:0)
        for effectAt in [nil,1,4] as [Int?] {
            for menu in [false,true] {
                func drive(_ stop:Int?) async -> (kinds:[Wait],verdict:AgentWide.Verdict,closed:Int,after:Int) {
                    var kinds:[Wait] = [], stopped = false, closed = 0, after = 0, samples = 0
                    func hit(_ kind:Wait) {
                        if stopped && kind == .sample { after += 1 }
                        kinds.append(kind)
                        if kinds.count == stop { stopped = true }
                    }
                    let close:(() -> Void)? = menu ? { closed += 1 } : nil
                    let verdict = await AgentWide.verify(before:before,delays:[.zero,.zero,.zero,.zero,.zero],
                        live:{ hit(.live); return !stopped },
                        sleep:{ _ in hit(.sleep); return !stopped },
                        sample:{
                            hit(.sample)
                            samples += 1
                            // Every other read fails, which is skipped and never evidence.
                            if samples % 2 == 0 && samples != effectAt { return nil }
                            var o = before
                            if samples == effectAt { o.value = "1" }
                            return o
                        },
                        close:close)
                    return (kinds,verdict,closed,after)
                }
                let base = await drive(nil)
                let expected:AgentWide.Verdict = effectAt == nil ? .none : .effect(.value)
                expect(base.verdict == expected,"wait baseline \(String(describing:effectAt)) menu \(menu)")
                expect(base.closed == (menu ? 1 : 0),"wait baseline closes the menu once on every outcome")
                for seq in 1...base.kinds.count {
                    let run = await drive(seq)
                    count += 1
                    let tag = "wait effect \(String(describing:effectAt)) menu \(menu) stop at \(seq) \(base.kinds[seq-1])"
                    expect(run.verdict == .cancelled,tag + ": ended as \(run.verdict)")
                    expect(run.after == 0,tag + ": sampled after Stop")
                    expect(run.closed == (menu ? 1 : 0),tag + ": menu closed \(run.closed) times")
                }
            }
        }
        count += await menuWaits()
        return count
    }

    /// Stop during the bounded wait for a right click's menu (AgentPointer.verifyMenu). Every Stop point ends it as
    /// cancelled with no later sample, and the menu is closed exactly once, except when it opened and the ledger
    /// then owns it.
    @MainActor static func menuWaits() async -> Int {
        var count = 0
        for openAt in [nil,1,3] as [Int?] {
            func drive(_ stop:Int?) async -> (kinds:[Wait],verdict:AgentPointer.MenuVerdict,closed:Int,after:Int) {
                var kinds:[Wait] = [], stopped = false, closed = 0, after = 0, samples = 0
                func hit(_ kind:Wait) {
                    if stopped && kind == .sample { after += 1 }
                    kinds.append(kind)
                    if kinds.count == stop { stopped = true }
                }
                let verdict = await AgentPointer.verifyMenu(delays:[.zero,.zero,.zero,.zero],
                    live:{ hit(.live); return !stopped },sleep:{ _ in hit(.sleep); return !stopped },
                    sample:{ hit(.sample); samples += 1; return samples == openAt ? true : (samples % 2 == 0 ? nil : false) },
                    close:{ closed += 1 })
                return (kinds,verdict,closed,after)
            }
            let base = await drive(nil)
            expect(base.verdict == (openAt == nil ? .none : .opened),"menu wait baseline \(String(describing:openAt))")
            expect(base.closed == (openAt == nil ? 1 : 0),"menu wait baseline closes once unless it opened")
            for seq in 1...base.kinds.count {
                let run = await drive(seq)
                count += 1
                let tag = "menu wait open \(String(describing:openAt)) stop at \(seq) \(base.kinds[seq-1])"
                expect(run.verdict == .cancelled || run.verdict == .opened || run.verdict == .none,tag)
                expect(run.after == 0,tag + ": sampled after Stop")
                expect(run.closed == (run.verdict == .opened ? 0 : 1),tag + ": menu closed \(run.closed) times")
            }
        }
        return count
    }

    /// Every way a pointer step can end releases what it holds exactly once: a drag's button at its origin, an
    /// open context menu through the ledger. Stop, a failed check, the loop ending, another step and a changed
    /// target each at every point of a drag.
    /// A fake event poster that records every event with its coordinates.
    final class Poster:AgentPointer.Poster {
        enum Event:Equatable { case move(CGPoint),down(CGPoint),up(CGPoint) }
        var events = [Event]()
        func move(to point:CGPoint) { events.append(.move(point)) }
        func down(at point:CGPoint,clicks:Int) { events.append(.down(point)) }
        func up(at point:CGPoint,clicks:Int) { events.append(.up(point)) }
    }

    struct Boom:Error {}

    /// Stop at every stage of a double click and a hover, and a thrown recheck at every call: the real
    /// AgentPointer.runDoubleClick and runHover behind a recording poster. No button is ever held across a stage,
    /// every up is at its own down, and no up is ever posted without one.
    @MainActor static func clickStops() async -> Int {
        var count = 0
        let frame = CGRect(x:100,y:100,width:80,height:24)
        let point = CGPoint(x:frame.midX,y:frame.midY)
        let origin = CGPoint(x:4,y:4)
        for stop in 0...12 {
            for kind in 0..<3 {
                var calls = 0
                var thrown = 0
                let poster = Poster()
                func tick() -> Bool { calls += 1; return !(kind == 0 && calls == stop) }
                let outcome = await AgentPointer.runDoubleClick(at:point,poster:poster,live:{ tick() },
                    recheck:{ calls += 1; if kind == 1 && calls == stop { thrown += 1; throw Boom() }; return !(kind == 2 && calls == stop) },
                    changed:{ false },sleep:{ _ in tick() })
                var held = false, paired = true
                for event in poster.events {
                    switch event {
                    case .down: if held { paired = false }; held = true
                    case .up(let at): if !held || at != point { paired = false }; held = false
                    case .move: break
                    }
                }
                count += 1
                let tag = "double click stop \(stop) kind \(kind)"
                expect(paired && !held,tag + ": a button was left held or an up was stray")
                expect(poster.events.allSatisfy { if case .down(let at) = $0 { return frame.contains(at) }; return true },tag + ": a click left the control")
                let downs = poster.events.filter { if case .down = $0 { return true }; return false }.count
                expect(downs <= 2 && (outcome == .done) == (downs == 2),tag + ": outcome and clicks disagree")
                expect(outcome != .refused || downs == 0,tag + ": refused after a click")
            }
        }
        for stop in 0...6 {
            for kind in 0..<2 {
                var calls = 0
                let poster = Poster()
                func tick() -> Bool { calls += 1; return !(kind == 0 && calls == stop) }
                _ = await AgentPointer.runHover(name:"Save",at:point,original:origin,poster:poster,live:{ tick() },
                    recheck:{ calls += 1; if kind == 1 && calls == stop { throw Boom() }; return true },help:{ nil },sleep:{ _ in tick() })
                count += 1
                let tag = "hover stop \(stop) kind \(kind)"
                let presses = poster.events.filter { if case .move = $0 { return false }; return true }
                expect(presses.isEmpty,tag + ": a hover pressed a button")
                if let first = poster.events.first, first == .move(point) { expect(poster.events.last == .move(origin),tag + ": the pointer was not put back") }
            }
        }
        // The menu close: a menu that ignores everything is bounded and reported, one that closes is left alone after.
        for ignores in 0..<4 {
            var open = true, cancels = 0, escapes = 0
            let result = await AgentPointer.closeMenu(isOpen:{ open },cancel:{ cancels += 1; if ignores == 0 { open = false } },
                                                      escape:{ escapes += 1; if ignores == 1 { open = false } },sleep:{ _ in true },tries:4)
            count += 1
            expect(result == (ignores < 2 ? .closed : .stuck),"menu close ignoring \(ignores)")
            expect(cancels == 1 && escapes <= 4,"menu close ignoring \(ignores): cancels \(cancels) escapes \(escapes)")
        }
        return count
    }

    /// A fake drag poster for core/AgentDrag.swift's Grip: records every event, posts nothing.
    final class DragPoster:AgentDrag.Poster {
        enum Event:Equatable { case move(CGPoint),down(CGPoint),dragged(CGPoint),up(CGPoint),escape }
        var events = [Event]()
        func escape() { events.append(.escape) }
        func move(to point:CGPoint) { events.append(.move(point)) }
        func down(at point:CGPoint) { events.append(.down(point)) }
        func dragged(to point:CGPoint) { events.append(.dragged(point)) }
        func up(at point:CGPoint) { events.append(.up(point)) }
    }

    /// A general drag (proxa.pointer.drag) stopped at every wait, failed at every live check, and refused before
    /// the press and before the release: the real AgentDrag.run behind a recording poster. Every press is let go
    /// exactly once, over the target only when the drag ran to the end, otherwise where it started, and Stop said
    /// again afterwards lets nothing more go. Every cancelled drag that has moved sends Escape while the button is
    /// still held, before it is let go, and one that has not moved sends none. Kinds: 0 Stop on the grip, 1 a failed live check, 2 refused before the press, 3 refused before the
    /// release, 4 Stop through AgentDrag.Hand (the object the app's cancel() calls), 5 a release check over its time
    /// budget. The app's own glue (event posting, monitors) is not run here: it is the same Grip and Hand.
    @MainActor static func dragStops() async -> Int {
        var count = 0
        let origin = CGPoint(x:60,y:20)
        let target = CGPoint(x:60,y:120)
        for stop in 0...12 {
            for kind in 0..<6 {
                let poster = DragPoster()
                let hand = AgentDrag.Hand()
                let grip = AgentDrag.Grip(poster:poster,origin:origin)
                expect(hand.take(grip),"drag stop \(stop) kind \(kind): the hand was not free")
                var sleeps = 0
                var lives = 0
                var now = ContinuousClock.now
                let outcome = await AgentDrag.run(grip,to:target,
                    live:{ lives += 1; return !(kind == 1 && lives == stop) },
                    beforePress:{ !(kind == 2 && stop == 0) },
                    beforeRelease:{
                        if kind == 5 { now = now.advanced(by:.milliseconds(stop * 25)) }
                        return !(kind == 3 && stop == 0)
                    },
                    sleep:{ _ in
                        sleeps += 1
                        if kind == 0 && sleeps == stop { grip.abandon() }
                        if kind == 4 && sleeps == stop { hand.cancel() }
                        return true
                    },
                    clock:{ now })
                // Stop said again after the drag ended, as the app's cancel and its clean-up would.
                hand.done(grip)
                hand.cancel()
                grip.abandon()
                expect(hand.grip == nil,"drag stop \(stop) kind \(kind): the hand still holds a grip")
                var held = false, paired = true, ups = [CGPoint](), escaped = false, moved = false, cancelOK = true
                for event in poster.events {
                    switch event {
                    case .down: if held { paired = false }; held = true; escaped = false; moved = false
                    case .escape: if !held || !moved { cancelOK = false }; escaped = true
                    case .up(let at):
                        if !held { paired = false }
                        if at == origin && moved != escaped { cancelOK = false }
                        if at == target && escaped { cancelOK = false }
                        held = false
                        ups.append(at)
                    case .dragged(let at):
                        let far:Bool = hypot(at.x - origin.x,at.y - origin.y) >= 4
                        if held && !escaped && far { moved = true }
                    case .move: break
                    }
                }
                let downs = poster.events.filter { if case .down = $0 { return true }; return false }.count
                count += 1
                let tag = "drag stop \(stop) kind \(kind)"
                expect(paired && !held,tag + ": a button was left held or an up was stray")
                expect(downs <= 1 && ups.count == downs,tag + ": pressed \(downs) and let go \(ups.count) times")
                expect(grip.releases == ups,tag + ": the grip's own record disagrees")
                if outcome == .dropped { expect(ups == [target],tag + ": dropped somewhere else") }
                else { expect(ups.allSatisfy { $0 == origin },tag + ": let go away from where it started") }
                expect(outcome != .refused || downs == 0,tag + ": refused after a press")
                expect(outcome != .stopped || ups == [origin],tag + ": Stop did not let go at the start")
                expect(cancelOK,tag + ": Escape missing after the pointer moved, sent before it moved, or outside the press")
                if (kind == 0 || kind == 4) && stop >= 1 && stop <= 9 { expect(outcome == .stopped,tag + ": Stop was not reported") }
                if kind == 5 { expect((stop * 25 <= 150) == (outcome == .dropped),tag + ": the release budget was not kept") }
            }
        }
        return count
    }

    static func releases() -> Int {
        var count = 0
        let frame = CGRect(x:10,y:10,width:100,height:20)
        let items = [S.Element(role:.row,label:"",enabled:true,focused:false,frame:frame,source:.ax,path:[0])]
        guard let shot = S(app:"Editor",bundle:"test.editor",pid:37,window:window,candidates:items,partial:false) else {
            expect(false,"ledger fixture")
            return count
        }
        let now = ContinuousClock.now
        let hold = AgentPointer.Hold(bundle:"test.editor",pid:37,window:9,path:[0],frame:frame,role:.row,name:"x",titles:["Open"],openedAt:now)
        for why in [AgentPointer.MenuLedger.Why.stop,.loopEnded,.otherStep,.targetChanged,.expired,.chosen] {
            var ledger = AgentPointer.MenuLedger()
            _ = ledger.open(hold)
            let first = ledger.release(why), second = ledger.release(why)
            count += 1
            expect(first == hold && second == nil && ledger.released == [why],"menu ledger \(why) released once")
        }
        // Any step but a choose on the same control closes it, at every moment of its life.
        for ageSeconds in [0,10,19,21,60] {
            for op in ["press","hover","choose","done"] {
                var ledger = AgentPointer.MenuLedger()
                _ = ledger.open(hold)
                let data = try! JSONSerialization.data(withJSONObject:op == "done" ? [shot.generation.uuidString,op,"ok"] :
                                                        (op == "choose" ? [shot.generation.uuidString,op,0,"Open"] : [shot.generation.uuidString,op,0]))
                let step = try! AgentStep.decode(data)
                let admitted = ledger.admit(step,in:shot,now:now + .seconds(ageSeconds))
                count += 1
                let keeps = op == "choose" && ageSeconds <= 20
                if keeps { expect(admitted == .choose(hold) && ledger.hold != nil,"ledger keeps for a choose at \(ageSeconds)") }
                else { expect(ledger.hold == nil && ledger.released.count == 1,"ledger closes for \(op) at \(ageSeconds)") }
            }
        }
        return count
    }

    @MainActor static func main() async {
        var cases = 0
        let waitCases = await waits()
        let releaseCases = releases() + (await clickStops()) + (await dragStops())
        var stageCases:[String:Int] = [:]
        for sc in scenarios {
            // The clock scenario needs a fixed base so the undisturbed run repeats exactly.
            var sc = sc
            if sc.name == "time limit" {
                let base = ContinuousClock.now
                sc.clock = { base + .seconds(9) * $0 }
            }
            let baseline = await drive(sc,nil)
            guard let settled = baseline.result else { expect(false,"\(sc.name): no result"); continue }
            let total = baseline.kinds.count
            expect(total >= 3,"\(sc.name): baseline too short")
            // The final live check and announcement belong to the loop's own ending.
            let terminal = settled.reason == .cancelled ? total + 1 : total - 1
            for seq in 1...total {
                let kind = baseline.kinds[seq-1]
                for variant in 0..<variants(kind) {
                    let log = await drive(sc,Trigger(seq:seq,variant:variant))
                    cases += 1
                    let tag = "\(sc.name) stop at event \(seq) \(kind) variant \(variant)"
                    guard let result = log.result else { expect(false,tag + ": no result"); continue }
                    guard log.flipped == seq else {
                        // A variant changed the run so this event never happened. Not counted as a stage.
                        cases -= 1
                        continue
                    }
                    stageCases[stage(sc,kind,seq:seq,kinds:baseline.kinds),default:0] += 1
                    if seq < terminal {
                        expect(result.reason == .cancelled,tag + ": ended as \(result.reason), not cancelled")
                        expect(result.message == AgentStopReason.cancelled.message,tag + ": message")
                    } else {
                        expect(result.reason == settled.reason || result.reason == .cancelled,tag + ": reason changed to \(result.reason)")
                    }
                    expect(log.modelsAfter == 0,tag + ": \(log.modelsAfter) model calls after Stop")
                    expect(log.performsAfter == 0,tag + ": \(log.performsAfter) performs after Stop")
                    expect(log.tellsAfter == 0,tag + ": \(log.tellsAfter) announcements after Stop")
                    expect(log.readsAfter <= 1,tag + ": \(log.readsAfter) reads after Stop")
                    expect(result.steps <= AgentBudget.maxSteps,tag + ": step budget")
                    expect(!log.overBudget,tag + ": model deadline")
                }
            }
        }
        // Stop at every budget boundary: the cancellation check outranks every limit.
        let start = ContinuousClock.now
        var boundary = 0
        for steps in 0...(AgentBudget.maxSteps + 1) {
            for fails in 0...(AgentBudget.maxFailures + 1) {
                for seconds in [0.0,30.0,59.999,60.0,61.0] {
                    var budget = AgentBudget(now:start)
                    for _ in 0..<steps { budget.recordStep() }
                    for _ in 0..<fails { budget.recordFailure() }
                    let now = start + .milliseconds(Int(seconds * 1000))
                    boundary += 1
                    expect(budget.verdict(now:now,cancelled:true) == .stop(.cancelled),
                           "budget boundary steps \(steps) failures \(fails) at \(seconds)s: Stop did not win")
                }
            }
        }
        cases += boundary
        stageCases["budget boundary",default:0] += boundary
        for stage in ["before first read","reading","after reading","model call","after reply","repairing","before acting",
                      "performing","after acting","announcing","question","budget boundary"] {
            expect((stageCases[stage] ?? 0) > 0,"no cases for stage \(stage)")
        }
        // The reading and wheel state objects: Stop after every position must leave nothing more to speak or send.
        var stateCases = 0
        for count in 1...6 {
            for stopAt in 0..<count {
                var session = PageText.Session(count:count)
                var spoken = 0
                var action = session.begin()
                while case .speak(let index) = action {
                    spoken += 1
                    if index == stopAt { session.stop(); break }
                    action = session.unitFinished()
                }
                let later = session.unitFinished()
                let again = session.apply(.skipAhead)
                stateCases += 1
                expect(spoken == stopAt + 1,"reader stop at \(stopAt) of \(count): spoke \(spoken)")
                expect(later == .say(PageText.notReading) && again == .say(PageText.notReading),
                       "reader stop at \(stopAt) of \(count): spoke or moved after Stop")
            }
        }
        for edge in [ScrollEnd.Edge.top,.bottom] {
            for events in 0...8 {
                var run = ScrollEnd.Run(edge:edge)
                var step = run.start(.bar(0.5))
                var sent = 0
                while sent < events, case .again = step {
                    sent += 1
                    step = run.after(.bar(0.5 + Double(sent) / 100),elapsed:Double(sent) / 10)
                }
                run.cancel()
                let after = run.after(.bar(0.9),elapsed:5)
                stateCases += 1
                expect(after == .done(.cancelled),"wheel run \(edge) cancelled after \(events) events still asked for more")
            }
        }
        cases += stateCases
        expect(cases >= 200,"at least 200 cases (\(cases))")
        expect(waitCases >= 30,"at least 30 verification wait cases (\(waitCases))")
        expect(releaseCases >= 30,"at least 30 release cases (\(releaseCases))")
        if failures.isEmpty {
            print("Stop matrix: \(cases) cases across \(scenarios.count) scenarios and 12 stages, Stop ended each as cancelled, with nothing further told, performed or asked of the model, and \(waitCases) verification wait cases, each cancelled with no later sample and any open menu closed, and \(releaseCases) pointer release cases, each leaving no button held, every drag let go exactly once and every cancelled one sent Escape first once it had moved and never before, and every open menu closed or reported, and \(stateCases) reader and wheel state cases, each asking for no further speech or wheel event")
        } else {
            for f in failures.prefix(40) { print("FAIL " + f) }
            print("Stop matrix: \(failures.count) failures")
            exit(1)
        }
    }

    /// Names the stage a stop landed in from the event and what surrounds it.
    static func stage(_ sc:Scenario,_ kind:Kind,seq:Int,kinds:[Kind]) -> String {
        let before = Array(kinds[..<(seq-1)])
        let calls = before.filter { $0 == .model }.count
        let after = kinds.dropFirst(seq)
        if sc.asks, kind != .read, calls >= (kind == .model ? 0 : 1), !before.contains(.perform) && after.filter({ $0 == .model }).isEmpty,
           kind != .live || before.last == .model || before.last == .live && calls > 0 { return "question" }
        switch kind {
        case .read: return before.contains(.tell) && before.last == .tell ? "before acting" : "reading"
        case .model: return sc.repairs.contains(calls) ? "repairing" : "model call"
        case .perform: return "performing"
        case .tell: return after.contains(.perform) || after.contains(.read) ? "announcing" : "ending"
        case .live:
            switch before.last {
            case nil: return "before first read"
            case .read: return before.dropLast().last == .tell ? "before acting" : "after reading"
            case .model: return "after reply"
            case .perform: return "after acting"
            default: return "between steps"
            }
        }
    }
}
