import AppKit
import UniformTypeIdentifiers

@MainActor @Observable final class VideoSession {
    var line = "" { didSet { if line != oldValue { invalidateReview() } } }
    var start = "0" { didSet { if start != oldValue { invalidateReview() } } }
    var end = "" { didSet { if end != oldValue { invalidateReview() } } }
    var duration = 0.0
    var source: URL?
    var image: NSImage?
    var notice = "Select a local MOV or MP4. Your original stays untouched."
    var progress = 0.0
    var position = 0.0
    var busy = false
    var exporting = false
    var capture: Voice?
    var saved: URL?
    private var reviewed: VideoCaption?
    private var revision = UUID()
    private var picker: NSSavePanel?
    @ObservationIgnored private var work: Task<Void,Never>?
    @ObservationIgnored private var exports: [UUID:Task<Void,Never>] = [:]
    var draining: [Task<Void,Never>] { Array(exports.values) }
    private var stamp: Stamp?

    private struct Stamp: Equatable {
        let inode: UInt64
        let device: UInt64
        let bytes: UInt64
        let date: Date
        init?(_ url: URL) {
            guard url.isFileURL, let info = try? FileManager.default.attributesOfItem(atPath:url.path),
                  info[.type] as? FileAttributeType == .typeRegular,
                  let inode = info[.systemFileNumber] as? NSNumber, let device = info[.systemNumber] as? NSNumber,
                  let size = info[.size] as? NSNumber, let date = info[.modificationDate] as? Date else { return nil }
            self.inode = inode.uint64Value
            self.device = device.uint64Value
            bytes = size.uint64Value
            self.date = date
        }
    }
    var cue: VideoCaption? { VideoCaption.checked(line,start:start,end:end,duration:duration) }
    var canSave: Bool { reviewed != nil && reviewed == cue && image != nil && !busy && capture == nil }
    private func invalidateReview() {
        reviewed = nil
        image = nil
        saved = nil
        if source != nil { notice = "Preview your changes before saving." }
    }
    func cancel() {
        revision = UUID()
        work?.cancel()
        work = nil
        let old = picker
        picker = nil
        old?.cancel(nil)
        capture?.cancel()
        capture = nil
        source = nil
        stamp = nil
        duration = 0
        line = ""
        start = "0"
        end = ""
        invalidateReview()
        busy = false
        exporting = false
        progress = 0
        position = 0
        notice = "Select a local MOV or MP4. Your original stays untouched."
    }
    func choose(_ owner: App) {
        guard !busy, capture == nil, owner.island.page == .video, owner.panel.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie,.quickTimeMovie]
        panel.resolvesAliases = false
        panel.canDownloadUbiquitousContents = false
        panel.canResolveUbiquitousConflicts = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose video"
        let id = revision
        picker = panel
        busy = true
        panel.beginSheetModal(for:owner.panel) { [weak self, weak panel] response in
            guard let self, self.revision == id else { return }
            self.picker = nil
            self.busy = false
            guard response == .OK, let url = panel?.url else { return }
            self.load(url)
        }
    }
    func load(_ url: URL) {
        guard !busy, capture == nil else { return }
        let id = UUID()
        revision = id
        busy = true
        notice = "Checking the video…"
        work = Task { [weak self] in
            do {
                let fingerprint = await Task.detached { Stamp(url) }.value
                guard let fingerprint, !Task.isCancelled else { throw VideoExporter.Failure.local }
                let length = try await VideoExporter.inspect(url)
                guard let self, self.revision == id else { return }
                self.busy = false
                guard Stamp(url) == fingerprint else { self.notice = "The clip changed. Choose it again."; return }
                self.invalidateReview()
                self.line = ""
                self.start = "0"
                self.position = 0
                self.duration = length
                self.stamp = fingerprint
                self.end = String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),floor(min(3,length)*1000)/1000)
                self.source = url
                self.notice = "Type a caption or use the microphone."
            } catch {
                guard let self, self.revision == id else { return }
                self.busy = false
                self.notice = (error as? VideoExporter.Failure)?.errorDescription ?? "Choose a supported local MOV or MP4 with one video track."
            }
        }
    }
    func preview(at time: Double? = nil) {
        guard !busy, capture == nil, let source, let cue, let stamp else { return }

        let id = UUID()
        revision = id
        let instant = time ?? (cue.start + cue.end) / 2
        busy = true
        notice = "Preparing preview…"
        work = Task { [weak self] in
            do {
                guard await Task.detached(operation:{ Stamp(source) }).value == stamp else { throw VideoExporter.Failure.local }
                let frame = try await VideoExporter.preview(source,caption:cue,at:instant)
                guard let self, self.revision == id else { return }
                self.busy = false
                guard self.cue == cue, Stamp(source) == stamp else {
                    self.invalidateReview()
                    self.notice = "The clip changed. Choose it again."
                    return
                }
                self.position = instant
                self.image = frame
                if time == nil { self.reviewed = cue }
                self.notice = "Preview at " + String(format:"%.2f",instant) + " seconds"
            } catch {
                guard let self, self.revision == id else { return }
                self.busy = false
                self.invalidateReview()
                self.notice = "Couldn’t render this caption. Try shorter text or another clip."
            }
        }
    }
    func save(_ owner: App) {
        guard canSave, let source, owner.island.page == .video, owner.panel.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + " captioned.mp4"
        panel.prompt = "Save copy"
        panel.message = "Choose a new name. Existing files will stay untouched."
        let id = UUID()
        revision = id
        busy = true
        picker = panel
        panel.beginSheetModal(for:owner.panel) { [weak self, weak panel] response in
            guard let self, self.revision == id else { return }
            self.picker = nil
            self.busy = false
            guard response == .OK, let destination = panel?.url else { return }
            self.exportReviewed(to:destination)
        }
    }

    fileprivate func exportReviewed(to destination:URL) {
        guard canSave, let source, let stamp, let cue else { return }
        let id = UUID()
        revision = id
        self.progress = 0
        self.exporting = true
        self.busy = true
        self.notice = "Saving a new video…"
        let job = Task { @MainActor [weak self] in
            defer { self?.exports.removeValue(forKey:id) }
            let valid = { @MainActor [weak self] in
                self?.revision == id && self?.cue == cue
            }
            do {
                guard await Task.detached(operation:{ Stamp(source) }).value == stamp, valid() else { throw CancellationError() }
                try await VideoExporter.export(source,caption:cue,to:destination,progress:{ [weak self] fraction in
                    if self?.revision == id { self?.progress = fraction }
                },valid:{
                    guard valid() else { return false }
                    return (self?.progress ?? 0) < 0.99 || Stamp(source) == stamp
                })
                guard let self, self.revision == id else { return }
                self.saved = destination
                self.notice = "Saved a new video. Your original is unchanged."
            } catch {
                guard let self, self.revision == id else { return }
                self.notice = (error as? VideoExporter.Failure)?.errorDescription ?? "Couldn’t save the copy. Check the clip, name and available space."
            }
            self?.busy = false
            self?.exporting = false
        }
        self.work = job
        self.exports[id] = job
    }
}

@MainActor extension App {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        video.cancel()
        let jobs = video.draining
        guard !jobs.isEmpty else { return .terminateNow }
        Task { @MainActor in
            for job in jobs { await job.value }
            sender.reply(toApplicationShouldTerminate:true)
        }
        return .terminateLater
    }

    @objc func openVideo() {
        guard !island.exclusive, !model.guided, !model.checking, !model.practice,
              !model.recovered, model.input.isEmpty, !voice.active, island.request == nil,
              island.imageImport == nil, island.numbersID == nil, !pointerDriver.active,
              island.phase != .working, island.phase != .approval, panel.attachedSheet == nil else { return }
        stop()
        model.refresh()
        present(.idle,page:.video)
        panel.makeKeyAndOrderFront(nil)
    }

    func videoCapture() -> Voice {
        let mic = Voice()
        video.capture = mic
        mic.installed = voice.installed
        mic.localFailure = voice.localFailure
        mic.pause = model.pause
        let current = { [weak self, weak mic] in
            guard let self, let mic else { return false }
            return self.island.page == .video && self.video.capture === mic
        }
        let close = { [weak self] (message: String) in
            guard let self, current() else { return }
            self.video.capture?.cancel()
            self.video.capture = nil
            self.video.notice = message
            self.report(message)
        }
        mic.spokenStop = { [weak self] in if current() { self?.stop() } }
        mic.unconfirmedStop = mic.spokenStop
        mic.report = { [weak self, weak mic] message in
            guard let self, current(), let mic else { return }
            if !mic.active { close(message); return }
            self.video.notice = message
            self.report(message)
        }
        mic.review = { _ in close("Incomplete speech. The caption hasn’t changed.") }
        mic.execute = { [weak self] text in
            guard let self, current() else { return }
            if Command.parse(text) == .stop || VoiceSession.interrupts(text) { self.stop(); return }
            guard let cue = VideoCaption.spoken(text,duration:self.video.duration) else {
                close("Say “Caption”, your text and the start and end times.")
                return
            }
            close("Caption received")
            self.video.line = cue.text
            self.video.start = String(cue.start)
            self.video.end = String(cue.end)
            self.video.preview()
        }
        return mic
    }

    func listenForCaption(held: Bool = false) {
        guard island.page == .video, !video.busy, video.source != nil else { return }
        if let mic = video.capture {
            if !held { mic.release() }
            return
        }
        model.refresh()
        if !model.ready {
            if model.probing { video.notice = "Checking speech availability…"; return }
            voice.enable()
            return
        }
        startedByKey = held
        videoCapture().begin(handsFree:!held,limit:20)
    }

    func checkVideoStudio() {
        stop()
        model.practice = false
        run("caption a video",pid:front)
        precondition(island.page == .video && !voice.active && !model.continuous)
        openMeeting()
        openDrive()
        show()
        start()
        run("open Chrome",pid:front)
        precondition(island.page == .video && !voice.active && island.launchPlan == nil)
        video.duration = 4
        let old = videoCapture()
        old.execute("Open Chrome")
        precondition(video.line.isEmpty && video.capture == nil && island.launchPlan == nil)
        videoCapture().review("Add text secret from 0 to 3")
        precondition(video.capture == nil && video.line.isEmpty)
        videoCapture().execute("Add text Available now from one to three seconds")
        precondition(video.cue == VideoCaption(text:"Available now",start:1,end:3))
        videoCapture().execute("Proxa stop")
        old.execute("Add text late from 1 to 2")
        precondition(video.source == nil && video.capture == nil && island.page == .compact && video.line.isEmpty)
        model.continuous = true
        driveHeard("Proxa caption a video")
        precondition(island.page == .video && !model.continuous && driveTask == nil)
        stop()
        print("Video caption isolation, timing, incomplete speech, Stop and stale callbacks passed")
    }
}

#if DEBUG
import AVFoundation
@MainActor extension App {
    func checkVideoFixture(_ url: URL) async {
        func ready() async {
            for _ in 0..<400 {
                if !video.busy { return }
                try? await Task.sleep(for:.milliseconds(50))
            }
            fatalError("Video test timed out")
        }
        model.practice = false
        openVideo()
        video.load(url)
        await ready()
        precondition(video.source == url && video.duration > 1.5,video.notice)
        if let option = CommandLine.arguments.firstIndex(of:"--video-audio"), CommandLine.arguments.indices.contains(option+1) {
            let mic = videoCapture()
            mic.installed = await Voice.preferredLocale()
            let sample = URL(fileURLWithPath:CommandLine.arguments[option+1])
            do { try await mic.streamTestAudio(AVAudioFile(forReading:sample)) }
            catch { print("Generated audio unavailable"); exit(3) }
            for _ in 0..<90 where video.capture != nil { try? await Task.sleep(for:.milliseconds(100)) }
            guard let cue = video.cue, cue.start == 1, cue.end == 2,
                  Command.normal(cue.text) == "available now", mic.isClosed else {
                print("Generated caption did not match. Mic closed",mic.isClosed,"valid timing",video.cue != nil,"incomplete",video.notice.hasPrefix("Incomplete"))
                exit(4)
            }
            print("On-device generated caption and timing matched")
        } else {
            videoCapture().execute("Add text Available now from zero point five to one point five seconds")
        }
        await ready()
        precondition(video.canSave && video.image != nil,video.notice)
        try? await Task.sleep(for:.milliseconds(350))
        let view = panel.contentView!
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"/tmp/proxa-video-review.png"))
        video.load(url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString))
        await ready()
        precondition(video.canSave && video.source == url)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        video.exportReviewed(to:output)
        await ready()
        precondition(video.saved == output && FileManager.default.fileExists(atPath:output.path),video.notice)
        try! FileManager.default.removeItem(at:output)
        video.line = "Revised"
        precondition(!video.canSave && video.image == nil)
        video.preview()
        stop()
        try? await Task.sleep(for:.milliseconds(300))
        precondition(video.source == nil && video.line.isEmpty && !video.canSave && video.image == nil)
        print("Native video file, spoken timing, rendered preview, failed replacement, edit invalidation and Stop passed")
        exit(0)
    }
}
#endif
