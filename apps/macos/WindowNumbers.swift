import SwiftUI

@MainActor final class WindowBadges {
    private var panels = [NSPanel]()
    func lock() {
        for panel in panels {
            panel.contentView = NSHostingView(rootView:Image(systemName:"lock.fill")
                .font(.system(size:10,weight:.bold)).foregroundStyle(.white)
                .frame(width:18,height:18).background(Color.indigo,in:Circle()))
        }
    }
    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    static func layout(_ snapshot:WindowNumbers, top:CGFloat, screens:[CGRect], avoid:[CGRect]) -> [WindowChoice:CGRect]? {
        guard snapshot.hasValidGeometry else { return nil }
        var result = [WindowChoice:CGRect]()
        for (choice,button) in snapshot.frames {
            let rect = CGRect(x:button.midX.rounded()-9,y:(top-button.midY).rounded()-9,width:18,height:18)
            guard screens.contains(where:{ $0.contains(rect) }),
                  !avoid.contains(where:{ $0.intersects(rect) }),
                  !result.values.contains(where:{ $0.intersects(rect) }) else { return nil }
            result[choice] = rect
        }
        return result
    }

    func show(_ snapshot:WindowNumbers, avoid:[CGRect], select:@escaping (WindowChoice) -> Void) -> Bool {
        hide()
        guard let top = NSScreen.screens.first?.frame.maxY,
              let frames = Self.layout(snapshot,top:top,screens:NSScreen.screens.map(\.visibleFrame),avoid:avoid)
        else { return false }
        for (choice,rect) in frames {
            let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.ignoresMouseEvents = false
            panel.setAccessibilityElement(false)
            panel.collectionBehavior = [.ignoresCycle,.fullScreenAuxiliary]
            let host = NSHostingView(rootView:Button { select(choice) } label: {
                WindowBadge(choice:choice,size:18).contentShape(.rect)
            }.buttonStyle(.plain))
            host.sizingOptions = []
            panel.contentView = host
            panel.setFrame(rect,display:true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        return true
    }
}

@MainActor extension App {
    @objc func openWindowScan() {
        guard !model.recovered, !model.active, !model.checking, !model.guided, !model.practice,
              island.phase == .idle, island.numbersID == nil, island.imageImport == nil else { return }
        run("scan window controls",pid:front)
    }

    func discoverWindow(pid:pid_t,ticket id:UUID, requested:WindowChoice? = nil, scanning:Bool = false) {
        guard AXIsProcessTrusted() else {
            dismissWindow("In Proxa Settings, choose Allow TextEdit control. No action ran.")
            return
        }
        present(.thinking)
        desktop.prepareNumbers(pid:pid) { [weak self] snapshot in
            guard let self, self.ticket == id, self.island.phase == .thinking else { return }
            guard let snapshot, self.front == pid, snapshot.pid == pid, snapshot.hasValidGeometry,
                  snapshot.deadline > ProcessInfo.processInfo.systemUptime + 1.6 else {
                self.dismissWindow("Place the caret in a TextEdit document and try again.")
                return
            }
            self.displayWindow(snapshot,scanning:scanning)
            guard self.island.numbersID == snapshot.id else { return }
            if let requested {
                guard snapshot.frames[requested] != nil else {
                    self.dismissWindow("Control unavailable in this TextEdit window.")
                    return
                }
                self.chooseWindow(requested,id:snapshot.id)
            } else if !self.windowBadges.show(snapshot,avoid:[self.panel.frame,self.rail.frame],select:{ [weak self] choice in
                self?.chooseWindow(choice,id:snapshot.id)
            }) {
                self.dismissWindow("Move TextEdit so both window controls are visible.")
                return
            }
            self.watchWindow(snapshot)
        }
    }

    func displayWindow(_ snapshot:WindowNumbers, scanning:Bool = false) {
        if scanning {
            guard let scan = SwitchScan(window:snapshot,speed:scanSpeed),
                  snapshot.pid == front, snapshot.deadline > ProcessInfo.processInfo.systemUptime + 1.6 else {
                dismissWindow("Window controls unavailable. Try again.")
                return
            }
            island.scan = scan
        }
        island.windowNumbers = snapshot
        island.numbersID = snapshot.id
        island.numbersDeadline = snapshot.deadline - 1.6
        report("Choose a window control")
        present(.idle,page:.numbers)
        panel.makeKeyAndOrderFront(nil)
        if scanning { scheduleScan(snapshot.id) }
        // Never wait on an Accessibility response to close a live microphone.
        let remaining = max(0,island.numbersDeadline - ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline:.now()+remaining) { [weak self] in
            guard let self, self.island.numbersID == snapshot.id else { return }
            self.dismissWindow("Window controls expired. Try again.")
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+remaining+1.6) { [weak self] in
            guard let self, self.island.windowNumbers?.id == snapshot.id else { return }
            self.dismissWindow("Window controls expired. Try again.")
        }
    }

    private func dismissWindow(_ message:String) {
        stop()
        report(message)
        present(.idle,page:.inspector)
    }

    private func watchWindow(_ snapshot:WindowNumbers) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) { [weak self] in
            guard let self, self.island.windowNumbers?.id == snapshot.id else { return }
            let limit = self.island.numbersID == nil ? snapshot.deadline : self.island.numbersDeadline
            guard self.front == snapshot.pid, ProcessInfo.processInfo.systemUptime < limit else {
                self.dismissWindow("Window controls expired. Try again.")
                return
            }
            self.desktop.validateNumbers(id:snapshot.id) { [weak self] valid in
                guard let self, self.island.windowNumbers?.id == snapshot.id else { return }
                if valid { self.watchWindow(snapshot) }
                else { self.dismissWindow("TextEdit changed. Show window controls again.") }
            }
        }
    }

    func chooseWindow(_ choice:WindowChoice,id:UUID) {
        guard validNumbers(id), let snapshot = island.windowNumbers,
              snapshot.accepts(choice,id:id,pid:front,now:ProcessInfo.processInfo.systemUptime) else { return }
        endNumbers(keepingWindow:true)
        model.plan = choice.title + " TextEdit"
        ask(.init(action:.window(snapshot,choice),title:choice.title + " TextEdit?",
                  detail:"Control \(choice.rawValue) · Current document window",
                  symbol:"macwindow",confirm:choice.title))
    }

    func queueWindow(_ snapshot:WindowNumbers,_ choice:WindowChoice) {
        let id = ticket
        island.queued = { [weak self] in
            guard let self, self.ticket == id else { return }
            guard self.island.windowNumbers?.id == snapshot.id,
                  snapshot.accepts(choice,id:snapshot.id,pid:self.front,now:ProcessInfo.processInfo.systemUptime)
            else { self.dismissWindow("Window controls expired. Try again."); return }
            self.windowBadges.hide()
            self.island.windowNumbers = nil
            self.island.progress = 0.67
            self.report("Checking TextEdit")
            self.desktop.performNumber(id:snapshot.id,choice:choice) { [weak self] message in
                guard let self, self.ticket == id else { return }
                self.report(message)
                if message == "TextEdit minimised" || message == "TextEdit resized" { self.finish(message) }
                else { self.present(.idle,page:.inspector) }
            }
        }
        island.progress = 0.33
        present(.working)
        schedule()
    }
}

private struct WindowBadge:View {
    let choice:WindowChoice
    let size:CGFloat
    var body:some View {
        Text(String(choice.rawValue)).font(.system(size:size*0.58,weight:.bold))
            .foregroundStyle(.white).frame(width:size,height:size)
            .background(Color(red:0,green:0.34,blue:0.77).gradient,in:Circle())
            .overlay(Circle().strokeBorder(.white,lineWidth:1))
            .accessibilityHidden(true)
    }
}

@MainActor struct WindowNumbersView:View {
    let owner:App
    let window:WindowNumbers
    private var target: SwitchTarget? { owner.island.scan?.target }

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                WaveMark().frame(width:34,height:22)
                Text("TextEdit").font(.system(size:20,weight:.semibold))
                Spacer()
                Button(action:owner.stop) {
                    HStack(spacing:6) {
                        Image(systemName:"xmark")
                        if target != nil { Text("Exit").font(.headline) }
                    }
                    .frame(width:target == nil ? 44 : 74,height:44)
                    .modifier(WindowHighlight(selected:target == .exit, filled:target != nil))
                }
                .accessibilityLabel(target == nil ? "Close window controls and stop" : "Exit window scan")
                .accessibilityAddTraits(target == .exit ? .isSelected : [])
            }
            ForEach(WindowChoice.allCases,id:\.rawValue) { choice in
                if window.frames[choice] != nil {
                    let selected = target == .window(choice)
                    Button { owner.chooseWindow(choice,id:window.id) } label: {
                        HStack(spacing:12) {
                            WindowBadge(choice:choice,size:29)
                            Text(choice.title).font(.system(size:16,weight:.medium))
                            Spacer()
                            Image(systemName:choice == .zoom ? "arrow.up.left.and.arrow.down.right" : "minus")
                        }.padding(.horizontal,13).frame(height:47)
                            .modifier(WindowHighlight(selected:selected, filled:true))
                    }.keyboardShortcut(KeyEquivalent(Character(String(choice.rawValue))),modifiers:[])
                    .accessibilityLabel("Review control \(choice.rawValue), \(choice.title) TextEdit")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            VStack(spacing:5) {
                if let target {
                    if case .window(let choice) = target {
                        Text("Press Space to review \(choice.title).").font(.headline)
                    } else {
                        Text("Press Space to exit scanning.").font(.headline)
                    }
                    Text(owner.model.status == "Choose a window control" ?
                         "Up to 15 seconds including approval." : owner.model.status)
                } else {
                    Text(guidance)
                }
            }.font(.callout).frame(maxWidth:.infinity,minHeight:42).multilineTextAlignment(.center)
        }.padding(.horizontal,19).frame(maxWidth:.infinity,maxHeight:.infinity).buttonStyle(.plain).glass(26)
    }

    private var guidance:String {
        guard owner.model.status == "Choose a window control" else { return owner.model.status }
        guard owner.model.ready else { return "Click a number or select a row to review the action." }
        let name = window.frames[.zoom] == nil ? "minimise" : "the zoom button"
        return "Select a row or use Talk and say “choose \(name)”."
    }
}

private struct WindowHighlight: ViewModifier {
    let selected: Bool
    let filled: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:14)
        let blue = Color(red:0, green:0.32, blue:0.73)
        content
            .background(.white.opacity(selected || contrast == .increased ? 1 : filled ? 0.65 : 0),in:shape)
            .overlay {
                if selected { shape.strokeBorder(blue,lineWidth:3) }
                else if contrast == .increased { shape.strokeBorder(.primary,lineWidth:1) }
            }
            .overlay(alignment:.leading) {
                if selected {
                    Image(systemName:"arrowtriangle.right.fill")
                        .font(.caption.bold()).foregroundStyle(blue)
                        .offset(x:-12).accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
    }
}
