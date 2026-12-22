import AppKit
import AVFoundation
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
    enum Section: String, CaseIterable { case captions = "Captions", trim = "Trim", music = "Music" }
    var section = Section.captions
    var trimIn = "0" { didSet { if trimIn != oldValue { invalidateReview() } } }
    var trimOut = "" { didSet { if trimOut != oldValue { invalidateReview() } } }
    var gain = 0.2 { didSet { if gain != oldValue { invalidateReview() } } }
    private(set) var music: URL?
    private(set) var musicLength = 0.0
    private var musicStamp: Stamp?
    private var others = [VideoCaption]()
    private var reviewed: VideoEdit?
    private(set) var player: AVPlayer?
    @ObservationIgnored private var playbackObservers: [NSObjectProtocol] = []
    func endPlayback() {
        playbackObservers.forEach { NotificationCenter.default.removeObserver($0) }
        playbackObservers.removeAll()
        player?.pause()
        player?.replaceCurrentItem(with:nil)
        player = nil
    }
    private func watchPlayback(_ item: AVPlayerItem) {
        for signal in [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification] {
            let token = NotificationCenter.default.addObserver(forName:signal,object:item,queue:.main) { [weak self, weak item] _ in
                Task { @MainActor in
                    guard let self, let item, self.player?.currentItem === item else { return }
                    self.endPlayback()
                    self.notice = signal == AVPlayerItem.didPlayToEndTimeNotification ? "Playback finished." : "Playback interrupted."
                }
            }
            playbackObservers.append(token)
        }
    }
    func play(muted: Bool = false) {
        guard canSave, let source, let stamp, let edit else { return }
        let sound = musicStamp
        let id = UUID()
        revision = id
        endPlayback()
        busy = true
        notice = "Preparing playback…"
        work = Task { [weak self] in
            do {
                let item = try await VideoExporter.playerItem(source,edit:edit)
                guard let self, self.revision == id else { return }
                self.busy = false
                guard self.edit == edit, Stamp(source) == stamp, edit.music.flatMap(Stamp.init) == sound else {
                    self.invalidateReview()
                    self.notice = "A file changed. Choose it again."
                    return
                }
                self.player = AVPlayer(playerItem:item)
                self.watchPlayback(item)
                self.player?.isMuted = muted
                self.player?.play()
                self.notice = "Playback starts at the beginning of your cut."
            } catch {
                guard let self, self.revision == id else { return }
                self.busy = false
                self.notice = "Couldn’t play this edit."
            }
        }
    }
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
    var captions: [VideoCaption] {
        (others + (cue.map { [$0] } ?? [])).sorted { $0.start < $1.start }
    }
    var keepStart: Double? { VideoCaption.seconds(trimIn) }
    var keepEnd: Double? { VideoCaption.seconds(trimOut) }
    var edit: VideoEdit? {
        guard line.isEmpty || cue != nil, let a = keepStart, let b = keepEnd else { return nil }
        let result = VideoEdit(start:a,end:b,captions:captions,music:music,gain:gain)
        return result.isValid(duration:duration) ? result : nil
    }
    var hasEdit: Bool {
        guard let edit else { return false }
        return !edit.captions.isEmpty || edit.music != nil || edit.start > 0 || duration - edit.end >= 0.001
    }
    var canSave: Bool { hasEdit && reviewed == edit && image != nil && !busy && capture == nil }
    var guidance: String {
        guard source != nil, !busy, capture == nil else { return notice }
        if !line.isEmpty && cue == nil { return "Use up to 80 characters and a range inside the video." }
        guard let a = keepStart, let b = keepEnd, a >= 0, b - a >= 0.099999, b <= duration else {
            return "Keep at least 0.1 seconds within the original duration."
        }
        if captions.contains(where:{ $0.start < a || $0.end > b }) { return "A caption falls outside the trim. Adjust it or reset the trim." }
        if edit == nil { return "Captions overlap. Change the times before previewing." }
        return notice
    }
    private func show(_ item: VideoCaption?) {
        line = item?.text ?? ""
        start = String(item?.start ?? min(others.last?.end ?? keepStart ?? 0,keepEnd ?? duration))
        end = String(item?.end ?? min((VideoCaption.seconds(start) ?? 0) + 3,keepEnd ?? duration))
        section = .captions
    }
    func select(_ item: VideoCaption) {
        guard !busy, capture == nil, line.isEmpty || cue != nil, item != cue else { return }
        var all = captions
        guard let index = all.firstIndex(of:item) else { return }
        all.remove(at:index)
        let approved = canSave
        others = all
        show(item)
        if approved { preview() } else { invalidateReview() }
    }
    func addCaption() {
        guard !busy, capture == nil, cue != nil, let edit, captions.count < VideoEdit.limit else { return }
        var position = edit.start
        var gaps = [(Double, Double)]()
        for item in edit.captions {
            if item.start - position >= 0.099999 { gaps.append((position,item.start)) }
            position = item.end
        }
        if edit.end - position >= 0.099999 { gaps.append((position,edit.end)) }
        guard let gap = gaps.last else { notice = "Shorten a caption to make room for another."; return }
        others = edit.captions
        show(nil)
        start = String(gap.0)
        end = String(min(gap.0 + 3,gap.1))
        notice = "Enter the next caption."
    }
    func removeCaption() {
        guard !busy, capture == nil, !line.isEmpty else { return }
        show(others.isEmpty ? nil : others.removeLast())
        invalidateReview()
        notice = "Caption removed."
    }
    func resetRange() {
        trimIn = "0"
        trimOut = String(duration)
    }
    func removeMusic() {
        guard !busy, capture == nil else { return }
        music = nil
        musicStamp = nil
        musicLength = 0
        gain = 0.2
        invalidateReview()
    }
    func apply(_ instruction: VideoInstruction, owner: App) {
        guard !busy, capture == nil, owner.island.page == .video else { return }
        switch instruction {
        case .caption(let item,let replacing):
            if !replacing && !line.isEmpty {
                guard let edit, edit.captions.count < VideoEdit.limit else { notice = "Check the current caption first."; return }
                guard !edit.captions.contains(where:{ item.start < $0.end && item.end > $0.start }) else {
                    notice = "Times overlap. Say “Replace caption” to change the selected one."
                    return
                }
                others = edit.captions
            }
            show(item)
        case .trim(let a,let b):
            trimIn = String(a)
            trimOut = String(b)
            section = .trim
        case .resetTrim: resetRange()
        case .preview: break
        case .play:
            if canSave { play() } else { notice = "Preview the edit before playing it." }
            return
        case .next, .previous:
            let list = captions
            let index = cue.flatMap { list.firstIndex(of:$0) } ?? list.count
            let target = index + (instruction == .next ? 1 : -1)
            guard list.indices.contains(target) else { notice = "No further caption in that direction."; return }
            select(list[target])
        case .newCaption: addCaption(); return
        case .chooseMusic: section = .music; choose(owner,musicOnly:true); return
        case .volume(let percent):
            guard music != nil else { notice = "Choose music first."; return }
            gain = Double(percent) / 100
            section = .music
        }
        if hasEdit && !busy { preview() }
    }
    private func resetTimeline() {
        section = .captions
        trimIn = "0"
        trimOut = ""
        others = []
        music = nil
        musicStamp = nil
        musicLength = 0
        gain = 0.2
    }
    private func invalidateReview() {
        endPlayback()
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
        capture?.cancel()
        capture = nil
        old?.cancel(nil)
        source = nil
        stamp = nil
        duration = 0
        resetTimeline()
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
    func choose(_ owner: App, musicOnly: Bool = false) {
        guard !busy, capture == nil, owner.island.page == .video, owner.panel.attachedSheet == nil else { return }
        endPlayback()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = musicOnly ? [.wav,.mpeg4Audio,.mp3] : [.mpeg4Movie,.quickTimeMovie]
        panel.resolvesAliases = false
        panel.canDownloadUbiquitousContents = false
        panel.canResolveUbiquitousConflicts = false
        panel.allowsMultipleSelection = false
        panel.prompt = musicOnly ? "Choose music" : "Choose video"
        let id = revision
        picker = panel
        busy = true
        panel.beginSheetModal(for:owner.panel) { [weak self, weak panel] response in
            guard let self, self.revision == id else { return }
            self.picker = nil
            self.busy = false
            guard response == .OK, let url = panel?.url else { return }
            if musicOnly { self.loadMusic(url) } else { self.load(url) }
        }
    }
    func loadMusic(_ url: URL) {
        guard source != nil, !busy, capture == nil else { return }
        let id = UUID()
        revision = id
        busy = true
        notice = "Checking audio…"
        work = Task { [weak self] in
            do {
                let fingerprint = await Task.detached { Stamp(url) }.value
                guard let fingerprint, !Task.isCancelled else { throw VideoExporter.Failure.local }
                let length = try await VideoExporter.inspectMusic(url)
                guard let self, self.revision == id else { return }
                self.busy = false
                guard Stamp(url) == fingerprint else { self.notice = "The audio changed. Choose it again."; return }
                self.music = url
                self.musicStamp = fingerprint
                self.musicLength = length
                self.invalidateReview()
                self.notice = "Music starts at the cut and plays once."
            } catch {
                guard let self, self.revision == id else { return }
                self.busy = false
                self.notice = self.music == nil ? "Choose local WAV, M4A or MP3 audio." : "Couldn’t load that track. Your previous music is still selected."
            }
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
                self.resetTimeline()
                self.duration = length
                self.resetRange()
                self.stamp = fingerprint
                self.end = String(format:"%.3f",locale:Locale(identifier:"en_US_POSIX"),floor(min(3,length)*1000)/1000)
                self.source = url
                self.notice = "Try “Caption hello from one to two seconds” or choose Trim or Music."
            } catch {
                guard let self, self.revision == id else { return }
                self.busy = false
                self.notice = self.source == nil ? ((error as? VideoExporter.Failure)?.errorDescription ?? "Choose a local MOV or MP4.") : "Couldn’t load that file. Your previous clip is still selected."
            }
        }
    }
    func preview(at time: Double? = nil) {
        guard !busy, capture == nil, let source, let edit, hasEdit, let stamp else { return }
        let sound = musicStamp

        let id = UUID()
        revision = id
        let instant = time ?? (cue ?? edit.captions.first).map { ($0.start + $0.end)/2 } ?? (edit.start + edit.end)/2
        busy = true
        notice = "Preparing preview…"
        work = Task { [weak self] in
            do {
                guard await Task.detached(operation:{ Stamp(source) }).value == stamp else { throw VideoExporter.Failure.local }
                let frame = try await VideoExporter.preview(source,edit:edit,at:instant)
                guard let self, self.revision == id else { return }
                self.busy = false
                guard self.edit == edit, Stamp(source) == stamp, edit.music.flatMap(Stamp.init) == sound else {
                    self.invalidateReview()
                    self.notice = "The clip changed. Choose it again."
                    return
                }
                self.position = instant
                self.image = frame
                if time == nil { self.reviewed = edit }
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
        endPlayback()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + " edited.mp4"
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
        guard canSave, let source, let stamp, let edit else { return }
        let sound = musicStamp
        let id = UUID()
        revision = id
        self.progress = 0
        self.exporting = true
        self.busy = true
        self.notice = "Saving a new video…"
        let job = Task { @MainActor [weak self] in
            defer { self?.exports.removeValue(forKey:id) }
            let valid = { @MainActor [weak self] in
                self?.revision == id && self?.edit == edit
            }
            do {
                guard await Task.detached(operation:{ Stamp(source) == stamp && edit.music.flatMap(Stamp.init) == sound }).value, valid() else { throw CancellationError() }
                try await VideoExporter.export(source,edit:edit,to:destination,progress:{ [weak self] fraction in
                    if self?.revision == id { self?.progress = fraction }
                },valid:{
                    guard valid() else { return false }
                    return (self?.progress ?? 0) < 0.99 || (Stamp(source) == stamp && edit.music.flatMap(Stamp.init) == sound)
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
        // A deletion the person asked for is not cut off: the quit waits, for a short bounded time, until memory work
        // is idle. If it runs out, the note on disk (`PendingRemoval`) finishes the deletion at the next launch.
        // The updater's own quit waits the same way (`UpdateQuit`), and if memory work is still running when the wait
        // ends it does not restart: the update is put back and Proxa stays open to finish the work.
        let update = UpdateController.shared
        // One wait and one reply however often AppKit asks (`UpdateQuitGate`). The updater's own quit is the call that
        // consumes its token; a later call from the person is an ordinary quit.
        switch update.quitGate.enter(deferred: UpdateQuit.deferred(draining: !jobs.isEmpty, memoryWorking: MemoryWork.shared.working)) {
        case .terminateNow: return .terminateNow
        case .alreadyPending: return .terminateLater
        case .wait: break
        }
        Task { @MainActor in
            for job in jobs { await job.value }
            await MemoryWork.shared.idle()
            guard let reply = update.quitGate.finish(memoryWorking: MemoryWork.shared.working) else { return }
            let proceed = reply == .quit
            sender.reply(toApplicationShouldTerminate:proceed)
            // A deferred quit answered with cancel must undo a pending update swap.
            update.quitAnswered(proceed)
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
            guard let command = VideoInstruction.parse(text,duration:self.video.duration) else {
                close("Say “Caption”, your text and the start and end times.")
                return
            }
            close("Video instruction received")
            self.video.apply(command,owner:self)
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
        if video.player != nil {
            video.endPlayback()
            video.notice = "Playback stopped. Select the microphone to speak."
            return
        }
        startedByKey = held
        videoCapture().begin(handsFree:!held,limit:20)
    }

    func checkVideoStudio() {
        stop()
        model.practice = false
        run("caption a video",pid:front)
        precondition(subtitles.phase == .consent && !voice.active)
        stop()
        openVideo()
        precondition(island.page == .video && !voice.active && !model.continuous)
        openMeeting()
        openDrive()
        show()
        start()
        run("open Chrome",pid:front)
        precondition(island.page == .video && !voice.active && island.launchPlan == nil)
        video.duration = 91.0 / 30
        video.resetRange()
        precondition(video.edit?.end == video.duration)
        video.duration = 4
        video.resetRange()
        let old = videoCapture()
        old.execute("Open Chrome")
        precondition(video.line.isEmpty && video.capture == nil && island.launchPlan == nil)
        videoCapture().review("Add text secret from 0 to 3")
        precondition(video.capture == nil && video.line.isEmpty)
        videoCapture().execute("Add text Available now from one to three seconds")
        precondition(video.cue == VideoCaption(text:"Available now",start:1,end:3))
        videoCapture().execute("Caption next from three to four seconds")
        precondition(video.captions.count == 2 && video.edit?.captions.last?.text == "next")
        videoCapture().execute("Caption wrong from two to four seconds")
        precondition(video.captions.count == 2 && video.cue?.text == "next")
        videoCapture().execute("Previous caption")
        precondition(video.cue?.text == "Available now")
        videoCapture().execute("Replace caption first from one to two seconds")
        precondition(video.captions.count == 2 && video.cue?.text == "first")
        videoCapture().execute("Trim from two to four seconds")
        precondition(video.edit == nil && video.captions.count == 2)
        videoCapture().execute("Reset trim")
        precondition(video.edit?.captions.count == 2)
        video.addCaption()
        precondition(video.line.isEmpty && video.start == "2.0" && video.end == "3.0")
        video.line = "middle"
        precondition(video.captions.map(\.text) == ["first","middle","next"])
        video.removeCaption()
        precondition(video.captions.count == 2)
        videoCapture().execute("Proxa stop")
        old.execute("Add text late from 1 to 2")
        precondition(video.captions.isEmpty && video.music == nil && video.player == nil)
        precondition(video.source == nil && video.capture == nil && island.page == .compact && video.line.isEmpty)
        model.continuous = true
        driveHeard("Proxa caption a video")
        precondition(subtitles.phase == .consent && !model.continuous && driveTask == nil)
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
        if let option = CommandLine.arguments.firstIndex(of:"--music-fixture"), CommandLine.arguments.indices.contains(option+1) {
            let music = URL(fileURLWithPath:CommandLine.arguments[option+1])
            videoCapture().execute("Caption second from two to three seconds")
            await ready()
            precondition(video.captions.count == 2 && video.canSave)
            videoCapture().execute("Trim from zero point five to three seconds")
            await ready()
            precondition(video.canSave && video.edit?.start == 0.5)
            video.loadMusic(music)
            await ready()
            precondition(video.music == music && !video.canSave)
            videoCapture().execute("Music volume twenty five percent")
            await ready()
            precondition(video.canSave && video.gain == 0.25)
            video.play(muted:true)
            await ready()
            precondition(video.player?.isMuted == true)
            for _ in 0..<120 where video.player != nil { try? await Task.sleep(for:.milliseconds(50)) }
            precondition(video.player == nil && video.notice == "Playback finished." && video.canSave)
            video.select(video.captions[0])
            await ready()
            precondition(video.canSave && video.cue?.start == 0.5)
            print("Multiple captions, trim, music gain, muted playback completion and selection passed")
        }
        try? await Task.sleep(for:.milliseconds(350))
        let view = panel.contentView!
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        if let directory = ProcessInfo.processInfo.environment["PROXA_VIDEO_PREVIEW"] {
            let target = URL(fileURLWithPath:directory,isDirectory:true).appendingPathComponent("review.png")
            try! bitmap.representation(using:.png,properties:[:])!.write(to:target,options:.withoutOverwriting)
        }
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
