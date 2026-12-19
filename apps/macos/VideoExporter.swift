import AppKit
@preconcurrency import AVFoundation
import CoreImage
import Darwin

@MainActor enum VideoExporter {
    enum Failure: LocalizedError {
        case local, media, caption, collision, render
        var errorDescription: String? {
            switch self {
            case .local: "Choose a regular file in a local folder on this Mac."
            case .media: "Choose a self-contained MP4 or MOV up to one hour and 4K with one video and at most one audio track."
            case .caption: "Use a shorter caption with start and end times inside the clip."
            case .collision: "Choose a new MP4 file name. Existing files are kept."
            case .render: "Couldn’t render this clip. Check available storage or try another video."
            }
        }
    }

    private struct Clip {
        let asset: AVURLAsset
        let duration: Double
        let size: CGSize
        let hasAudio: Bool
    }

    nonisolated private static func path(_ url: URL) throws -> String {
        guard url.isFileURL, (url.host ?? "").isEmpty, url.path.hasPrefix("/"),
              !url.path.utf8.contains(0), !url.pathComponents.contains(".."), url.query == nil, url.fragment == nil,
              !url.absoluteString.lowercased().contains("%2f"),
              !url.pathComponents.contains(where: { ["mobile documents","cloudstorage"].contains($0.lowercased()) })
        else { throw Failure.local }
        return url.path.hasPrefix("/tmp/") || url.path.hasPrefix("/var/") ? "/private" + url.path : url.path
    }

    nonisolated private static func local(_ url: URL, directory: Bool = false) throws {
        let path = try path(url)
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK | (directory ? O_DIRECTORY : 0))
        guard fd >= 0 else { throw Failure.local }
        defer { close(fd) }
        var info = stat()
        var volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
              info.st_flags & UInt32(SF_DATALESS) == 0, fstatfs(fd, &volume) == 0,
              volume.f_flags & UInt32(MNT_LOCAL) != 0,
              let metadata = try? url.resourceValues(forKeys: [.isAliasFileKey, .isUbiquitousItemKey]),
              metadata.isAliasFile != true, metadata.isUbiquitousItem != true else { throw Failure.local }
        if directory { return }
        // Reject disguised playlists before AVFoundation examines any media references.
        var header = [UInt8](repeating: 0, count: 8)
        guard info.st_size > 8, info.st_size <= 16_000_000_000, read(fd, &header, 8) == 8,
              ["ftyp","moov","wide","mdat","free"].contains(String(decoding: header.suffix(4), as: UTF8.self))
        else { throw Failure.media }
    }

    private static func clip(_ url: URL) async throws -> Clip {
        try Task.checkCancellation()
        guard ["mov","mp4"].contains(url.pathExtension.lowercased()) else { throw Failure.media }
        try await Task.detached { try local(url) }.value
        try Task.checkCancellation()
        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
            AVURLAssetShouldSupportAliasDataReferencesKey: false,
            AVURLAssetPreferPreciseDurationAndTimingKey: true
        ])
        let tracks = try await asset.load(.tracks)
        let videos = tracks.filter { $0.mediaType == .video }
        let audio = tracks.filter { $0.mediaType == .audio }
        guard videos.count == 1, audio.count <= 1, tracks.count <= 12,
              try await asset.load(.isExportable), try await !asset.load(.hasProtectedContent)
        else { throw Failure.media }
        for track in tracks {
            guard try await track.load(.isSelfContained) else { throw Failure.media }
        }
        let duration = try await asset.load(.duration).seconds
        let (dimensions, transform) = try await videos[0].load(.naturalSize, .preferredTransform)
        let size = CGRect(origin: .zero, size: dimensions).applying(transform).standardized.size
        guard duration.isFinite, duration > 0, duration <= 3600,
              [dimensions, size].allSatisfy({ (64...4096).contains($0.width) &&
                  (64...4096).contains($0.height) && $0.width * $0.height <= 4096 * 2160 })
        else { throw Failure.media }
        try Task.checkCancellation()
        return Clip(asset: asset, duration: duration, size: size, hasAudio: !audio.isEmpty)
    }

    static func inspect(_ url: URL) async throws -> Double {
        try await clip(url).duration
    }

    /// Draw one immutable transparent overlay. AppKit never runs on the frame processing queue.
    private static func overlay(_ text: String, size: CGSize) throws -> CIImage {
        let width = Int(size.width.rounded()), height = Int(size.height.rounded())
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw Failure.render }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.clear(CGRect(origin: .zero, size: size))
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        let available = CGSize(width: size.width * 0.84, height: .greatestFiniteMagnitude)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        var font = max(8, min(size.width, size.height) * 0.073)
        while true {
            let label = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: font, weight: .semibold), .foregroundColor: NSColor.white,
                .paragraphStyle: style
            ])
            let bounds = label.boundingRect(with: available, options: options).integral
            if bounds.height <= size.height * 0.34 && bounds.width <= available.width + 1 {
                let line = CGRect(x: size.width * 0.08, y: size.height * 0.09,
                                  width: available.width, height: bounds.height + 1)
                let plate = CGRect(x: (size.width - bounds.width) / 2, y: line.minY,
                                   width: bounds.width, height: line.height).insetBy(dx: -font * 0.46, dy: -font * 0.24)
                NSColor.black.withAlphaComponent(0.78).setFill()
                NSBezierPath(roundedRect: plate, xRadius: font * 0.34, yRadius: font * 0.34).fill()
                label.draw(with: line, options: options)
                break
            }
            font *= 0.9
            guard font >= max(7, min(size.width, size.height) * 0.032) else { throw Failure.caption }
        }
        guard let image = bitmap.cgImage else { throw Failure.render }
        return CIImage(cgImage: image)
    }

    private static func composition(_ clip: Clip, _ caption: VideoCaption) throws -> AVVideoComposition {
        guard caption.start >= 0, caption.end - caption.start >= 0.1 - 0.000001, caption.end <= clip.duration,
              (1...80).contains(caption.text.count), caption.text.utf8.count <= 640,
              caption.text.rangeOfCharacter(from: .controlCharacters) == nil,
              !caption.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.caption }
        let title = try overlay(caption.text, size: clip.size)
        let base = AVVideoComposition(asset: clip.asset, applyingCIFiltersWithHandler: { request in
            let source = request.sourceImage
            let time = request.compositionTime.seconds
            let visible = time >= caption.start && time < caption.end
            let image = visible ? title.composited(over: source).cropped(to: source.extent) : source
            request.finish(with: image, context: nil)
        })
        guard let plan = base.mutableCopy() as? AVMutableVideoComposition else { throw Failure.render }
        // Set a known frame clock so short cues are also rendered over still or low-rate footage.
        plan.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        if !(1.0 / 120...1.0 / 24).contains(plan.frameDuration.seconds) {
            plan.frameDuration = CMTime(value: 1, timescale: 30)
        }
        return plan
    }

    static func preview(_ url: URL, caption: VideoCaption, at: Double) async throws -> NSImage {
        let input = try await clip(url)
        guard at.isFinite, at >= 0, at < input.duration else { throw Failure.caption }
        let generator = AVAssetImageGenerator(asset: input.asset)
        let plan = try composition(input, caption)
        generator.videoComposition = plan
        generator.requestedTimeToleranceAfter = .zero
        generator.requestedTimeToleranceBefore = .zero
        let tick = plan.frameDuration
        var number = Int32(floor(at / tick.seconds))
        if at >= caption.start && Double(number) * tick.seconds < caption.start { number += 1 }
        if at >= caption.end && Double(number) * tick.seconds < caption.end { number += 1 }
        let instant = CMTimeMultiply(tick, multiplier: number)
        guard instant.seconds < input.duration else { throw Failure.caption }
        let frame = try await generator.image(at: instant)
        try Task.checkCancellation()
        return NSImage(cgImage: frame.image, size: .zero)
    }

    static func export(_ url: URL, caption: VideoCaption, to destination: URL,
                       progress: @escaping @MainActor (Double) -> Void, valid: @escaping @MainActor () -> Bool) async throws {
        func check() throws {
            try Task.checkCancellation()
            guard valid() else { throw CancellationError() }
        }
        try check()
        _ = try path(destination)
        let parent = destination.deletingLastPathComponent()
        let name = destination.lastPathComponent
        guard destination.pathExtension.lowercased() == "mp4", !destination.hasDirectoryPath,
              !name.isEmpty, !name.contains("/"), !name.utf8.contains(0) else { throw Failure.local }
        try await Task.detached { try local(parent, directory:true) }.value
        try check()
        let folder = open(try path(parent), O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard folder >= 0 else { throw Failure.local }
        defer { close(folder) }
        var existing = stat()
        guard fstatat(folder, name, &existing, AT_SYMLINK_NOFOLLOW) != 0, errno == ENOENT else { throw Failure.collision }
        let input = try await clip(url)
        try check()
        let stage = ".Proxa-" + UUID().uuidString
        let directory = parent.appendingPathComponent(stage, isDirectory: true)
        guard mkdirat(folder, stage, 0o700) == 0 else { throw Failure.local }
        let handle = openat(folder, stage, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard handle >= 0 else { throw Failure.local }
        let file = "captioned.mp4"
        let output = directory.appendingPathComponent(file)
        func sameDirectory() -> Bool {
            var pinned = stat(), current = stat()
            return fstat(handle, &pinned) == 0 && lstat(directory.path, &current) == 0 &&
                pinned.st_dev == current.st_dev && pinned.st_ino == current.st_ino
        }
        defer {
            unlinkat(handle, file, 0)
            if sameDirectory() { unlinkat(folder, stage, AT_REMOVEDIR) }
            close(handle)
        }
        guard sameDirectory() else { throw Failure.local }
        guard let session = AVAssetExportSession(asset: input.asset, presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mp4) else { throw Failure.media }
        session.outputURL = output
        session.outputFileType = .mp4
        session.videoComposition = try composition(input, caption)
        try check()
        let monitor = Task { @MainActor in
            while !Task.isCancelled {
                guard valid() else { session.cancelExport(); return }
                progress(min(0.97, Double(session.progress)))
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        defer { monitor.cancel() }
        await withTaskCancellationHandler {
            await session.export()
        } onCancel: {
            session.cancelExport()
        }
        monitor.cancel()
        try check()
        guard session.status == .completed else { throw Failure.render }
        var rendered = stat()
        guard sameDirectory(), fstatat(handle, file, &rendered, AT_SYMLINK_NOFOLLOW) == 0,
              rendered.st_mode & S_IFMT == S_IFREG, rendered.st_nlink == 1 else { throw Failure.local }
        let finished = try await clip(output)
        guard finished.hasAudio == input.hasAudio, abs(finished.duration - input.duration) < 0.15,
              abs(finished.size.width - input.size.width) <= 2, abs(finished.size.height - input.size.height) <= 2
        else { throw Failure.render }
        progress(0.99)
        try check()
        var staged = stat()
        guard sameDirectory(), fstatat(handle, file, &staged, AT_SYMLINK_NOFOLLOW) == 0,
              staged.st_mode & S_IFMT == S_IFREG, staged.st_nlink == 1,
              staged.st_dev == rendered.st_dev, staged.st_ino == rendered.st_ino,
              staged.st_size == rendered.st_size,
              staged.st_ctimespec.tv_sec == rendered.st_ctimespec.tv_sec,
              staged.st_ctimespec.tv_nsec == rendered.st_ctimespec.tv_nsec else { throw Failure.local }
        guard renameatx_np(handle, file, folder, name, UInt32(RENAME_EXCL)) == 0 else {
            throw errno == EEXIST ? Failure.collision : Failure.render
        }
        progress(1)
    }
}
