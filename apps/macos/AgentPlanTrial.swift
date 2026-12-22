#if DEBUG
import AppKit
import Carbon

@MainActor extension App {
    /// Reads the front app with the real snapshot reader, asks the local
    /// planner for one step and prints it. Nothing is pressed, typed or
    /// opened. Output goes to the developer's terminal only.
    func agentPlanTrial(_ goal:String) async -> Never {
        func fail(_ code:Int32,_ stage:String) -> Never { print("Plan trial stopped:",stage); exit(code) }
        if !AXIsProcessTrusted() {
            // Shows the system's own request. Only the person can grant it, in System Settings.
            if CommandLine.arguments.contains("--request-access") {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                try? await Task.sleep(for:.seconds(2))
            }
            fail(4,"Accessibility is not granted to this build")
        }
        guard !IsSecureEventInputEnabled() else { fail(4,"secure input is active") }
        guard let origin = MacWorkspace().active, origin.pid != getpid() else { fail(5,"no front app") }
        guard !DirectControl.isProtected(origin.bundle) else { fail(5,"protected app") }
        await GuideOnset.prepare(origin)?.value
        guard let window = ScreenBinding.frontWindow(origin.pid),
              let binding = ScreenBinding(window:window,displays:ScreenBinding.currentDisplays(),pointer:.zero,visible:false)
        else { fail(6,"window binding") }
        // The first contact with an app can be slow, so sample a few times. Gate, not confirmed: a Chrome page stamp
        // comes from the shared gate, as in the app.
        var captured:GuideOnset?
        for attempt in 0..<8 where captured == nil || (origin.bundle == "com.google.Chrome" && captured?.pageStamp == nil) {
            if attempt > 0 { try? await Task.sleep(for:.milliseconds(300)) }
            captured = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(80))) ?? captured
        }
        guard let onset = captured else { fail(7,"focus") }
        if origin.bundle == "com.google.Chrome" {
            // Presence only. No address or page text is printed.
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(600)),timeout:0.05)
            let flags = ["AXPrivateBrowsing","AXIncognito"].map { key in
                key + " " + ((try? tree.attribute(onset.focus.window,key)).map { $0 == nil ? "absent" : "present" } ?? "unreadable")
            }.joined(separator:", ")
            let address = onset.focus.area.map { (try? tree.text($0,"AXURL")).map { $0 == nil ? "absent" : "present" } ?? "unreadable" } ?? "no web area"
            print("Chrome onset: web area \(onset.focus.area != nil), page stamp \(onset.pageStamp != nil), \(flags), address \(address)")
        }
        let clock = ContinuousClock()
        var started = clock.now
        guard let screen = await SnapshotReader.read(origin,binding:binding,onset:onset) else { fail(8,"no snapshot for " + origin.bundle) }
        func seconds(_ d:Duration) -> String { String(format:"%.2f",Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18) }
        let read = seconds(clock.now - started)
        guard let built = AgentPrompt.build(goal:goal,snapshot:screen,history:[]) else { fail(9,"prompt") }
        let roles = Dictionary(grouping:screen.elements,by:\.role).map { "\($0.value.count) \($0.key.rawValue)" }.sorted().joined(separator:", ")
        print("App \(origin.bundle): \(screen.elements.count) controls (\(roles)), partial \(screen.partial), shown \(built.visible), prompt \(built.text.utf8.count) bytes, read \(read)s")
        let planner = OllamaPlanner()
        guard await planner.available() else { fail(10,planner.name + " is not available") }
        var prompt = built.text, repairs = 0
        started = clock.now
        while true {
            let reply:String
            do { reply = try await planner.next(prompt:prompt,deadline:.seconds(12)) }
            catch { fail(11,"planner \(error)") }
            switch AgentPlan.decide(reply,built:built,snapshot:screen,repairs:repairs) {
            case .accept(let step):
                let twin = AgentPlan.twin(step,goal:goal,snapshot:screen).map { " [twin: \($0.count) called \($0.label)]" } ?? ""
                let grounded = AgentPlan.grounded(step,goal:goal,snapshot:screen)
                print("Step: \(AgentPlan.describe(step,in:screen))\(twin), grounded \(grounded), repairs \(repairs), planned in \(seconds(clock.now - started))s")
                exit(0)
            case .repair(let next): prompt = next; repairs += 1
            case .invalid: fail(12,"reply rejected twice")
            }
        }
    }
}
#endif
