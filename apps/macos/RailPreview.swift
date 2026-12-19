#if DEBUG
import AppKit
import AVFoundation

@MainActor extension App {
    /// Only our dock is rasterised. No desktop pixels, external actions or audio.
    func renderRailPreview(in directory: URL) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        setupPanels()
        model.mic = .authorized
        model.ready = true
        island.expanded = true
        rail.ignoresMouseEvents = true
        rail.sharingType = .none
        let outside = (NSScreen.screens.map { $0.frame.maxX }.max() ?? 0) + 100
        rail.setFrame(NSRect(x:outside,y:0,width:70,height:356),display:true)
        rail.orderFrontRegardless()
        defer { rail.orderOut(nil) }
        guard let view = rail.contentView else { throw CocoaError(.coderInvalidValue) }
        RunLoop.current.run(until:Date().addingTimeInterval(0.25))
        let fps = 30
        let begin = ProcessInfo.processInfo.systemUptime
        for (index,state) in ProxaState.allCases.enumerated() {
            applyRailSample(state)
            precondition(bubbleState == state)
            let start = ProcessInfo.processInfo.systemUptime
            print(String(format:"%04d  %.3f s  %@",index*fps,start-begin,state.label))
            for frame in 0..<fps {
                if state == .listening {
                    let t = Double(frame)/Double(fps)
                    model.samples[model.samples.count-1] = 0.52 + 0.44*sin(4*Double.pi*t)
                    if frame == 8 { bubble.confirm() }
                }
                let deadline = start + Double(frame+1)/Double(fps)
                let wait = max(0.001,deadline-ProcessInfo.processInfo.systemUptime)
                RunLoop.current.run(until:Date().addingTimeInterval(wait))
                try autoreleasepool {
                    view.layoutSubtreeIfNeeded()
                    guard view.bounds.size == CGSize(width:70,height:356),
                          let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)
                    else { throw CocoaError(.coderInvalidValue) }
                    view.cacheDisplay(in:view.bounds,to:rep)
                    guard let data = rep.representation(using:.png,properties:[:])
                    else { throw CocoaError(.fileWriteUnknown) }
                    let name = String(format:"%04d.png",index*fps+frame)
                    try data.write(to:directory.appendingPathComponent(name),options:.withoutOverwriting)
                }
            }
        }
        print(String(format:"%d frames in %.3f s",ProxaState.allCases.count*fps,
                     ProcessInfo.processInfo.systemUptime-begin))
    }

    private func applyRailSample(_ state:ProxaState) {
        bubble.clearConfirmation()
        bubble.offline = state == .offline
        bubble.partial = state == .transcribing
        tutor.reading = state == .researching
        model.recording = state == .listening || state == .transcribing
        model.continuous = model.recording
        model.active = model.recording
        island.paused = state == .paused
        island.reading = state == .working || state == .paused
        island.outcome = state == .done ? .verified : state == .stuck ? .failed : .notice
        switch state {
        case .idle, .offline: island.phase = .idle
        case .listening, .transcribing: island.phase = .listening
        case .thinking, .researching: island.phase = .thinking
        case .driving, .working, .paused: island.phase = .working
        case .waiting: island.phase = .approval
        case .stuck, .done:
            island.phase = .completed
            if state == .done { bubble.confirm() }
        }
    }
}
#endif
