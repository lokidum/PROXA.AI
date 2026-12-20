#if DEBUG
import AppKit

@MainActor extension App {
    func checkAgentActions(_ args:[String]) async {
        guard args.count == 4, args[1] == "--agent-action-check",let pid = Int32(args[2]) else { print("Invalid fixture invocation"); exit(2) }
        for _ in 0..<30 {
            if MacWorkspace().active?.pid == pid && ScreenBinding.frontWindow(pid) != nil { break }
            try? await Task.sleep(for:.milliseconds(50))
        }
        guard let origin = MacWorkspace().active, origin.pid == pid else { print("Fixture lost focus"); exit(2) }
        guard let resolved = realpath(origin.path,nil) else { exit(2) }
        defer { free(resolved) }
        let path = String(cString:resolved)
        guard origin.bundle == "co.nunik.proxa.controlfixture", path == args[3],
              path.hasPrefix("/private/tmp/proxa-controls."),path.hasSuffix("/ControlFixture.app"),
              path.split(separator:"/").count == 4 else { print("Unexpected fixture bundle"); exit(2) }
        guard let original = ScreenBinding.frontWindow(pid) else { print("Fixture has no window"); exit(2) }
        let root = URL(fileURLWithPath:origin.path).deletingLastPathComponent()
        func file(_ name:String) -> URL { root.appendingPathComponent(name+"-"+String(pid)) }
        func signal(_ name:String,_ reply:String) async {
            do { try Data().write(to:file(name),options:.withoutOverwriting) } catch { exit(3) }
            for _ in 0..<100 {
                if FileManager.default.fileExists(atPath:file(reply).path) { return }
                try? await Task.sleep(for:.milliseconds(10))
            }
            print("No fixture acknowledgement",name)
            exit(4)
        }
        checkDeveloperSteps()
        await GuideOnset.prepare(origin)?.value
        var preparationMisses = 0
        func trial(_ op:AgentStep.Op,_ values:[Any] = [],hook:(@MainActor () async -> Void)? = nil) async -> AgentExecutor.Result {
            for attempt in 0..<5 {
                if attempt > 0 {
                    preparationMisses += 1
                    try? await Task.sleep(for:.milliseconds(120))
                }
                guard let window = ScreenBinding.frontWindow(pid),window.id == original.id,
                      let binding = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),pointer:.zero,visible:false),
                      let onset = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(50))),
                      let screen = await SnapshotReader.forAction(op,origin:origin,binding:binding,onset:onset) else { continue }
                guard !screen.partial else { continue }
                var args = values
                if op == .press || op == .point || op == .wait {
                    guard let index = screen.elements.firstIndex(where:{ $0.label == "Back" && $0.role == .button })
                    else { print("Missing Back"); exit(6) }
                    args = op == .wait ? [index,3] : [index]
                }
                let step = try! AgentStep.local(op,args,in:screen)
                var reached = false
                let outcome = await agentExecutor.perform(step,screen:screen,origin:origin,binding:binding,onset:onset,
                    app:self,authorised:{ MacWorkspace().active == origin },beforeRecheck:{
                        reached = true
                        await hook?()
                    })
                // Retry only a missed setup before the test event. Once the hook
                // runs the executor may have acted, so never repeat it.
                if reached || outcome != .refused { return outcome }
            }
            print("Could not prepare trial",op)
            exit(5)
        }
        func verify(_ op:AgentStep.Op,_ values:[Any] = []) async {
            let outcome = await trial(op,values)
            guard case .verified = outcome else { print("Failed",op,outcome); exit(7) }
            print("Verified",op)
        }
        await verify(.wait)
        await verify(.point)
        let cancelled = await trial(.press) { self.agentExecutor.cancel() }
        guard cancelled == .cancelled else { print("Stop did not cancel",cancelled); exit(8) }
        var replaced = false
        let stale = await trial(.press) { await signal("replace","replaced"); replaced = true }
        guard replaced, stale == .refused else { print("Replacement accepted"); exit(9) }
        print("Stop and identical replacement rejected")
        for i in 1...100 {
            try? await Task.sleep(for:.milliseconds(75))
            guard let before = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(50))) else { exit(14) }
            var changed = false
            let result = await trial(.press) {
                await signal("focus-"+String(i),"focused-"+String(i))
                for _ in 0..<25 {
                    if let fresh = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(50))),
                       fresh.focus.window == before.focus.window, fresh.focus.focus != before.focus.focus {
                        changed = true
                        break
                    }
                    try? await Task.sleep(for:.milliseconds(10))
                }
            }
            guard changed, result == .refused else { print("Focus trial failed",i,result); exit(10) }
        }
        guard (try? String(contentsOf:file("count"),encoding:.utf8)) == "0" else { exit(11) }
        print("100 live focus changes, zero stale presses, setup retries",preparationMisses)
        await verify(.moveWindow,["left"])
        await verify(.undo)
        guard ScreenBinding.frontWindow(pid) == original else { exit(12) }
        await verify(.resizeWindow,["size",540,260])
        await verify(.undo)
        guard ScreenBinding.frontWindow(pid) == original else { exit(13) }
        if ProcessInfo.processInfo.environment["PROXA_TEST_ZOOM"] == "1" {
            await verify(.zoomWindow)
            await verify(.undo)
            guard ScreenBinding.frontWindow(pid) == original else { exit(15) }
        }
        await verify(.press)
        exit(0)
    }
}
#endif
