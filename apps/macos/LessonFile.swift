import Darwin
import Foundation
import PDFKit

/// Read a single selection on a worker task. No bookmarks, recent items or file URLs
/// are passed to PDFKit. Cancellation is checked between synchronous PDFKit calls.
enum LessonFile {
    enum Failure: LocalizedError {
        case local, format, size, locked, empty, timeout

        var errorDescription: String? {
            switch self {
            case .local: "Choose a regular file saved on this Mac, outside cloud folders."
            case .format: "Choose a PDF with selectable text or a UTF-8 text or Markdown file."
            case .size: "Try a shorter file. Use up to 100 PDF pages and 8 MB, or 1 MB of text."
            case .locked: "Choose an unprotected PDF that allows copying."
            case .empty: "I couldn’t find readable text. Try a document with selectable text."
            case .timeout: "Reading took too long. Try a shorter document."
            }
        }
    }

    private static let textLimit = 1_048_576

    static func read(_ url: URL) throws -> LessonReference {
        try read(url, byteLimit: 8 * textLimit, deadline: .now.advanced(by: .seconds(6)))
    }

    static func read(_ url: URL, byteLimit: Int, deadline: ContinuousClock.Instant) throws -> LessonReference {
        func check() throws {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
        }
        try check()
        guard url.isFileURL, (url.host ?? "").isEmpty, url.path.hasPrefix("/"),
              !url.path.utf8.contains(0), !url.pathComponents.contains("..") else { throw Failure.local }
        let ext = url.pathExtension.lowercased()
        guard ["txt", "md", "pdf"].contains(ext) else { throw Failure.format }
        let pdf = ext == "pdf"
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try bytes(url, limit: min(byteLimit, pdf ? 8 * textLimit : textLimit), deadline: deadline)
        try check()

        var pages = [String]()
        if pdf {
            guard data.starts(with: "%PDF-".utf8), let document = PDFDocument(data: data) else { throw Failure.format }
            guard !document.isEncrypted, !document.isLocked, document.allowsCopying else { throw Failure.locked }
            let count = document.pageCount
            guard count <= 100 else { throw Failure.size }
            var remaining = textLimit
            for number in 0..<count {
                try check()
                let text = try autoreleasepool {
                    guard let page = document.page(at: number) else { throw Failure.format }
                    guard page.numberOfCharacters <= remaining else { throw Failure.size }
                    return page.string ?? ""
                }
                remaining -= text.utf8.count
                guard remaining >= 0 else { throw Failure.size }
                pages.append(text) // Preserve empty pages so citations keep their page numbers.
            }
        } else {
            guard !data.starts(with: "%PDF-".utf8),
                  let text = String(data: data, encoding: .utf8),
                  !text.unicodeScalars.contains(where: {
                      $0.properties.generalCategory == .control && ![9, 10, 13].contains($0.value)
                  }) else { throw Failure.format }
            pages = [text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text]
        }
        try check()
        guard let reference = LessonReference(pages: pages, pdf: pdf) else { throw Failure.empty }
        try check()
        return reference
    }

    static func bundledHTML(_ url: URL, byteLimit: Int, deadline: ContinuousClock.Instant) throws -> String {
        guard url.isFileURL, (url.host ?? "").isEmpty, url.path.hasPrefix("/"),
              !url.path.utf8.contains(0), !url.pathComponents.contains(".."),
              ["html", "htm", "xhtml"].contains(url.pathExtension.lowercased()) else { throw Failure.local }
        let data = try bytes(url, limit: min(byteLimit, 256_000), deadline: deadline)
        guard let text = String(data: data, encoding: .utf8), !data.contains(0) else { throw Failure.format }
        return text
    }

    private static func bytes(_ url: URL, limit: Int, deadline: ContinuousClock.Instant) throws -> Data {
        // Expand only macOS system aliases. Reject links in every other path component.
        let path = url.path.hasPrefix("/var/") || url.path.hasPrefix("/tmp/") ? "/private" + url.path : url.path
        let parts = url.pathComponents.map { $0.lowercased() }
        guard !parts.contains("cloudstorage"), !parts.contains("mobile documents") else { throw Failure.local }
        var before = stat()
        var volume = statfs()
        guard lstat(path, &before) == 0, before.st_mode & S_IFMT == S_IFREG, before.st_nlink == 1,
              before.st_flags & UInt32(SF_DATALESS) == 0,
              statfs(path, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0,
              let metadata = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isAliasFileKey, .isUbiquitousItemKey]),
              metadata.isAliasFile == false, metadata.isUbiquitousItem != true else { throw Failure.local }
        try Task.checkCancellation()
        let fd = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.local }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_dev == before.st_dev, info.st_ino == before.st_ino,
              info.st_flags & UInt32(SF_DATALESS) == 0,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else { throw Failure.local }
        guard info.st_size > 0 else { throw Failure.empty }
        guard info.st_size <= limit else { throw Failure.size }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var data = Data(capacity: Int(info.st_size))
        while data.count < info.st_size {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            guard let chunk = try? file.read(upToCount: min(65_536, Int(info.st_size) - data.count)),
                  !chunk.isEmpty else { throw Failure.local }
            data.append(chunk)
        }
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_nlink == 1, after.st_size == info.st_size,
              after.st_ctimespec.tv_sec == info.st_ctimespec.tv_sec,
              after.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec else { throw Failure.local }
        return data
    }
}
