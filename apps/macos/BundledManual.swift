import Darwin
import Foundation

/// Call on a worker. Only inspect recognised documentation below the selected app's Resources.
enum BundledManual {
    private struct Folder {
        let url: URL
        let depth: Int
        let book: URL?
    }

    static func find(in appURL: URL) throws -> (reference: LessonReference, name: String)? {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        func check() throws {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw LessonFile.Failure.timeout }
        }
        try check()
        guard appURL.isFileURL, (appURL.host ?? "").isEmpty, appURL.pathExtension.lowercased() == "app",
              appURL.path.hasPrefix("/"), !appURL.path.utf8.contains(0), !appURL.pathComponents.contains(".."),
              !appURL.absoluteString.lowercased().contains("%2f"), appURL.query == nil, appURL.fragment == nil,
              !appURL.pathComponents.contains(where: { ["cloudstorage","mobile documents"].contains($0.lowercased()) })
        else { throw LessonFile.Failure.local }
        let path = appURL.path.hasPrefix("/var/") || appURL.path.hasPrefix("/tmp/") ? "/private" + appURL.path : appURL.path
        let resources = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("Contents/Resources", isDirectory: true)
        var queue = [Folder(url: resources, depth: 0, book: nil)]
        var manuals: [URL] = []
        var topics: [URL: [URL]] = [:]
        var entries = 0
        var visited = 0
        while visited < 96, !queue.isEmpty, entries < 3_000 {
            try check()
            let current = queue.removeFirst()
            visited += 1
            let fd = open(current.url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
            guard fd >= 0 else {
                if current.depth == 0 && errno != ENOENT { throw LessonFile.Failure.local }
                continue
            }
            var volume = statfs()
            guard fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0, let stream = fdopendir(fd) else {
                close(fd)
                throw LessonFile.Failure.local
            }
            defer { closedir(stream) }
            var children: [Folder] = []
            while entries < 3_000, let entry = readdir(stream) {
                try check()
                entries += 1
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of: entry.pointee.d_name) { String(bytes: $0.prefix(length), encoding: .utf8) }
                guard let name, !name.hasPrefix("."), !name.contains("/"),
                      name.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
                let key = name.lowercased()
                guard !["cloudstorage", "mobile documents"].contains(key) else { continue }
                var info = stat()
                guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { continue }
                let directory = info.st_mode & S_IFMT == S_IFDIR
                let url = current.url.appendingPathComponent(name, isDirectory: directory)
                let ext = url.pathExtension.lowercased()
                if directory {
                    guard current.depth < 7 else { continue }
                    if ext == "lproj" && !["en.lproj","en_au.lproj","en-au.lproj","en_gb.lproj","en-us.lproj","en_us.lproj","english.lproj","base.lproj"].contains(key) { continue }
                    guard current.book != nil || ["help", "lproj"].contains(ext) ||
                            ["help","docs","documentation","manual","manuals","guides","user guide"].contains(key)
                    else { continue }
                    children.append(Folder(url: url, depth: current.depth + 1, book: current.book ?? (ext == "help" ? url : nil)))
                } else if info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_size > 0 {
                    if ["pdf","txt","md"].contains(ext), ["manual","user guide","userguide","getting started","gettingstarted","quick start","quickstart","handbook","tutorial","guide"].contains(where: key.contains) {
                        manuals.append(url)
                    } else if let book = current.book, ["html","htm","xhtml"].contains(ext), info.st_size <= 256_000 {
                        topics[book,default: []].append(url)
                    }
                }
            }
            queue.append(contentsOf: children.sorted { $0.url.path < $1.url.path })
        }
        for manual in manuals.sorted(by: { $0.path < $1.path }).prefix(4) {
            try check()
            if let reference = try? LessonFile.read(manual) {
                try check()
                return (reference, manual.lastPathComponent)
            }
            try check()
        }
        for book in topics.keys.sorted(by: { $0.path < $1.path }).prefix(3) {
            var pages: [String] = []
            var budget = 1_048_576
            for url in topics[book,default: []].sorted(by: { $0.path < $1.path }).prefix(48) {
                try check()
                guard budget > 0 else { break }
                guard let text = try html(url, budget: &budget), !text.isEmpty else { continue }
                pages.append(text)
            }
            try check()
            if let reference = LessonReference(pages: pages, pdf: false) {
                try check()
                return (reference, book.lastPathComponent)
            }
        }
        return nil
    }

    private static func html(_ url: URL, budget: inout Int) throws -> String? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        var volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_size > 0, info.st_size <= min(budget, 256_000),
              info.st_flags & UInt32(SF_DATALESS) == 0, fstatfs(fd, &volume) == 0,
              volume.f_flags & UInt32(MNT_LOCAL) != 0 else { return nil }
        let length = Int(info.st_size)
        budget -= length
        guard let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: length),
              data.count == length, let html = String(data: data, encoding: .utf8), !html.utf8.contains(0) else { return nil }
        return try inertText(html)
    }

    /// A bounded text scanner, never a web view or a document importer. No URLs are resolved.
    private static func inertText(_ html: String) throws -> String? {
        let hidden: Set<String> = ["head","script","style","template","noscript","iframe","object","svg","canvas"]
        let blocks: Set<String> = ["p","div","br","li","h1","h2","h3","h4","h5","section","article","tr"]
        var rest = html[...]
        var result = ""
        var skip: String?
        var tags = 0
        while !rest.isEmpty {
            try Task.checkCancellation()
            tags += 1
            guard tags <= 8_192 else { return nil }
            let chunk = rest.prefix { $0 != "<" }
            if skip == nil { result.append(contentsOf: chunk) }
            rest = rest[chunk.endIndex...]
            if rest.isEmpty { break }
            if rest.hasPrefix("<!--") {
                guard let end = rest.range(of: "-->") else { return nil }
                rest = rest[end.upperBound...]
                continue
            }
            var quote: Character?
            guard let close = rest.firstIndex(where: { c in
                if c == quote { quote = nil }
                else if quote == nil && (c == "\"" || c == "'") { quote = c }
                return c == ">" && quote == nil
            }) else { return nil }
            let raw = rest[rest.index(after: rest.startIndex)..<close]
            rest = rest[rest.index(after: close)...]
            let closing = raw.first == "/"
            let tag = raw.dropFirst(closing ? 1 : 0).prefix { $0.isLetter || $0.isNumber }.lowercased()
            if let suppressed = skip {
                if closing && tag == suppressed { skip = nil }
            } else if hidden.contains(tag), !closing, raw.last != "/" {
                skip = tag
            } else if blocks.contains(tag) {
                result.append("\n")
            }
        }
        guard skip == nil else { return nil }
        let lines = result.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
    }
}
