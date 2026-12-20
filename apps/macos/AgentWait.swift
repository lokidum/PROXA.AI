import AppKit
import Carbon

/// Read-only observation. A successful wait is not a lease to press the result.
@MainActor enum AgentWait {
    private enum Status:Equatable { case invalid, pending, visible }
    private struct Probe {
        let baseline:ScreenSnapshot
        let original:ScreenSnapshot.Element?
        let name:String?
        let deadline:ContinuousClock.Instant
        private var last:ContinuousClock.Instant
        private var generation:UUID
        private(set) var candidate:ScreenSnapshot.Element?

        init?(_ step:AgentStep,_ screen:ScreenSnapshot,now:ContinuousClock.Instant) {
            guard step.op == .wait, step.generation == screen.generation,
                  !screen.partial, !screen.windowOnly, screen.takenAt <= now,
                  case .number(let seconds) = step.arguments.last else { return nil }
            // A wait cannot renew the caller's original authority.
            deadline = min(now.advanced(by:.seconds(seconds)),screen.takenAt.advanced(by:.seconds(8)))
            guard now < deadline else { return nil }
            if let index = step.target {
                guard let item = screen.element(screen.id(index)), item.source == .ax,
                      item.enabled, item.labelRisk == .read else { return nil }
                original = item
                name = nil
            } else {
                guard let text = step.text, !text.isEmpty, ScreenSnapshot.mask(text) == text,
                      RiskTier.label(text) == .read,
                      !screen.elements.contains(where:{ $0.label.caseInsensitiveCompare(text) == .orderedSame })
                else { return nil }
                name = text
                original = nil
            }
            baseline = screen
            generation = screen.generation
            last = screen.takenAt
        }

        mutating func observe(_ next:ScreenSnapshot,now:ContinuousClock.Instant) -> Status {
            guard now < deadline, next.takenAt <= now, next.takenAt > last,
                  next.generation != generation, next.generation != baseline.generation,
                  !next.partial, !next.windowOnly, next.pid == baseline.pid,
                  next.bundle == baseline.bundle, next.host == baseline.host,
                  next.window == baseline.window else { return .invalid }
            generation = next.generation
            last = next.takenAt
            let found:ScreenSnapshot.Element
            if let original {
                // Ordering can change. Never look up the old index in a different generation.
                guard next.elements.contains(original) else { return .invalid }
                found = original
            } else if let name {
                let matches = next.elements.filter { $0.label.caseInsensitiveCompare(name) == .orderedSame }
                guard let only = matches.first else { candidate = nil; return .pending }
                guard matches.count == 1, only.source == .ax || only.source == .web,
                      only.labelRisk == .read else { return .invalid }
                guard only.enabled else { candidate = nil; return .pending }
                found = only
            } else { return .invalid }
            let stable = found == candidate
            candidate = found
            return stable ? .visible : .pending
        }
    }

    /// Nil means an invalid or interrupted observation. False is expiry. The
    /// exact callback rechecks the executor's original AX handle for ID waits.
    static func perform(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,
                        onset:GuideOnset,current:@MainActor () -> Bool,exact:@MainActor () -> Bool) async -> Bool? {
        guard var probe = Probe(step,screen,now:.now), origin.pid == screen.pid, origin.bundle == screen.bundle,
              binding.window == screen.window, onset.pid == origin.pid else { return nil }
        let deadline = probe.deadline
        let byID = probe.original != nil
        func valid() -> Bool {
            !Task.isCancelled && current() && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
            MacWorkspace().active == origin && binding.isCurrent(for:origin.pid) &&
            onset.current(origin) && (!byID || exact()) && current()
        }
        let watch = SnapshotWatch()
        defer { watch.stop() }
        var settled = false
        guard valid(), watch.start(onset,invalidate:{},onSettled:{ settled = true }) else { return nil }
        while ContinuousClock.now < deadline {
            guard valid() else { return nil }
            settled = false
            let read = Task { @MainActor in
                await SnapshotReader.read(origin,binding:binding,onset:onset)
            }
            let expiry = Task {
                do { try await Task.sleep(until:deadline,clock:.continuous) } catch { return }
                read.cancel()
            }
            let fresh = await withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }
            expiry.cancel()
            if ContinuousClock.now >= deadline { return false }
            guard let fresh, valid() else { return nil }
            switch probe.observe(fresh,now:.now) {
            case .invalid: return nil
            case .visible:
                guard let item = probe.candidate, binding.window.bounds.contains(item.frame),
                      LearningScreen.guideFrame(origin:origin,id:binding.window.id,
                                                bounds:binding.window.bounds,rect:item.frame) != nil,
                      valid(), ContinuousClock.now < deadline else { return nil }
                return true
            case .pending: break
            }
            // Optional AX events are not reliable in every app. Resample after
            // a quiet change, after a first match, or on a bounded fallback.
            let pause = probe.candidate == nil ? 500 : 120
            let until = min(deadline,ContinuousClock.now.advanced(by:.milliseconds(pause)))
            while !settled, ContinuousClock.now < until {
                guard current(), !Task.isCancelled else { return nil }
                do { try await Task.sleep(until:min(until,ContinuousClock.now.advanced(by:.milliseconds(50))),clock:.continuous) }
                catch { return nil }
            }
        }
        return false
    }

    static func check() {
        let zero = ContinuousClock.now
        let window = ScreenBinding.Window(id:9,bounds:CGRect(x:0,y:0,width:700,height:600))
        func button(_ name:String,_ slot:Int) -> ScreenSnapshot.Element {
            .init(role:.button,label:name,enabled:true,focused:false,
                  frame:CGRect(x:slot*80,y:50,width:70,height:30),source:.ax,path:[slot])
        }
        let a = button("Ready",3), b = button("Help",1)
        func sample(_ items:[ScreenSnapshot.Element],_ ms:Int,partial:Bool = false,pid:Int32 = 5) -> ScreenSnapshot {
            ScreenSnapshot(app:"Fixture",bundle:"test.fixture",pid:pid,window:window,candidates:items,
                           partial:partial,takenAt:zero.advanced(by:.milliseconds(ms)))!
        }
        let start = sample([a],0)
        func proposal(_ value:Any) -> AgentStep { try! AgentStep.local(.wait,[value,1],in:start) }
        let now = zero.advanced(by:.milliseconds(900))
        var id = Probe(proposal(0),start,now:zero)!
        precondition(id.observe(sample([b,a],100),now:now) == .pending)
        precondition(id.observe(sample([b,a],200),now:now) == .visible)
        precondition(id.observe(sample([button("Ready",2)],300),now:now) == .invalid)
        var label = Probe(proposal("help"),start,now:zero)!
        precondition(label.observe(sample([a],100),now:now) == .pending)
        precondition(label.observe(sample([b,a],200),now:now) == .pending)
        precondition(label.observe(sample([b,a],300),now:now) == .visible)
        precondition(label.observe(sample([b,button("HELP",2)],400),now:now) == .invalid)
        precondition(Probe(proposal("Ready"),start,now:zero) == nil)
        precondition(Probe(proposal("Payment"),start,now:zero) == nil)
        precondition(Probe(proposal(2),start,now:zero) == nil)
        precondition(Probe(proposal(0),sample([a],0),now:zero) == nil)
        for bad in [start,sample([b],100,partial:true),sample([b],100,pid:6),sample([b],990)] {
            var changed = Probe(proposal("Help"),start,now:zero)!
            precondition(changed.observe(bad,now:now) == .invalid)
        }
        var expired = Probe(proposal(0),start,now:zero)!
        precondition(expired.observe(sample([a],500),now:zero.advanced(by:.seconds(1))) == .invalid)
    }
}
