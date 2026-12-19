import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum ImageReadError: Error { case invalid, tooLarge, empty, cancelled, failed }

/// Each box uses Vision's normalised coordinates with a bottom-left origin.
struct ImageLine: Sendable {
    let text: String
    let box: CGRect
}

/// Keep the exact oriented bitmap used for recognition. Never reopen the source for review.
struct ImageScan: Sendable {
    let image: CGImage
    let lines: [ImageLine]
}

/// One operation per picker result. Only cancellation crosses to the UI thread.
/// The lock protects publication of the running request, never decoding or OCR.
final class ImageReader: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var running: VNRecognizeTextRequest?

    nonisolated func cancel() {
        let needsCancellation = lock.withLock {
            guard !cancelled else { return false }
            cancelled = true
            return running != nil
        }
        guard needsCancellation else { return }
        // Revoke synchronously, but never wait on Vision from the Stop handler.
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            let request = lock.withLock { running }
            request?.cancel()
        }
    }

    private func checkCancellation() throws {
        if Task.isCancelled || lock.withLock({ cancelled }) { throw ImageReadError.cancelled }
    }

    nonisolated func read(_ url:URL) throws -> String {
        try scan(url).lines.map(\.text).joined(separator:"\n")
    }

    nonisolated func scan(_ url:URL) throws -> ImageScan {
        try checkCancellation()
        let image = try thumbnail(bytes(url))
        try checkCancellation()
        let request = VNRecognizeTextRequest()
        // The accurate model can block for over a minute on first-use compilation.
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        try lock.withLock {
            guard !cancelled else { throw ImageReadError.cancelled }
            guard running == nil else { throw ImageReadError.failed }
            running = request
        }
        defer { lock.withLock { running = nil } }
        do {
            try VNImageRequestHandler(cgImage:image,orientation:.up).perform([request])
        } catch {
            try checkCancellation()
            throw ImageReadError.failed
        }
        try checkCancellation()
        let observations = request.results ?? []
        guard observations.count <= 500 else { throw ImageReadError.tooLarge }
        var lines = [ImageLine]()
        var length = 0
        for observation in observations {
            try checkCancellation()
            guard let text = observation.topCandidates(1).first?.string,
                  !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { continue }
            length += text.utf16.count + (lines.isEmpty ? 0 : 1)
            guard length <= 30_000 else { throw ImageReadError.tooLarge }
            lines.append(ImageLine(text:text, box:observation.boundingBox))
        }
        guard !lines.isEmpty else { throw ImageReadError.empty }
        try checkCancellation()
        return ImageScan(image:image, lines:lines)
    }

    private func bytes(_ url:URL) throws -> Data {
        guard url.isFileURL, (url.host ?? "").isEmpty, !url.path.utf8.contains(0),
              ["png","jpg","jpeg"].contains(url.pathExtension.lowercased()) else { throw ImageReadError.invalid }
        // Expand only macOS system aliases. Do not resolve arbitrary user links.
        let path = url.path.hasPrefix("/var/") || url.path.hasPrefix("/tmp/") ? "/private" + url.path : url.path
        var before = stat()
        var volume = statfs()
        guard lstat(path,&before) == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_flags & UInt32(SF_DATALESS) == 0,
              statfs(path,&volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else { throw ImageReadError.invalid }
        let fd = open(path,O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw ImageReadError.invalid }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_dev == before.st_dev, info.st_ino == before.st_ino,
              info.st_flags & UInt32(SF_DATALESS) == 0, info.st_size > 0,
              fstatfs(fd,&volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else { throw ImageReadError.invalid }
        guard info.st_size <= 16 * 1024 * 1024 else { throw ImageReadError.tooLarge }
        try checkCancellation()
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:false)
        guard let data = try? file.read(upToCount:Int(info.st_size)+1),
              data.count == info.st_size else { throw ImageReadError.invalid }
        return data
    }

    private func thumbnail(_ data:Data) throws -> CGImage {
        try checkCancellation()
        let type: UTType
        if data.starts(with:[137,80,78,71,13,10,26,10]) { type = .png }
        else if data.starts(with:[255,216,255]) { type = .jpeg }
        else { throw ImageReadError.invalid }
        let options = [kCGImageSourceShouldCache:false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData,options),
              CGImageSourceGetType(source) as String? == type.identifier,
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source,0,options) as? [CFString:Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0 else { throw ImageReadError.invalid }
        guard width <= 12_000, height <= 12_000, width * height <= 32_000_000 else { throw ImageReadError.tooLarge }
        try checkCancellation()
        let settings: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:3072,
            kCGImageSourceShouldCacheImmediately:true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,settings as CFDictionary),
              max(image.width,image.height) <= 3072, CGImageSourceGetStatusAtIndex(source,0) == .statusComplete
        else { throw ImageReadError.invalid }
        return image
    }
}
