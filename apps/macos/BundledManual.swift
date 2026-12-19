import Darwin
import Foundation

/// Call on a worker. Only inspect recognised documentation below the selected app's Resources.
enum BundledManual {
    private struct Folder {
        let url: URL
        let depth: Int
        let book: URL?
    }

    struct Catalogue: Sendable {
        let documents: [(reference: LessonReference, name: String)]
        let incomplete: Bool
    }

    private struct Candidate {
        let url: URL
        let size: Int
        let book: URL?
        let name: String
    }

    private struct Inventory {
        var files: [Candidate] = []
        var incomplete = false
    }

    private static func discover(in appURL: URL, deadline: ContinuousClock.Instant) throws -> Inventory {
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
        var inventory = Inventory()
        var entries = 0
        var visited = 0
        while visited < 96, !queue.isEmpty, entries < 3_000 {
            try check()
            let current = queue.removeFirst()
            visited += 1
            let fd = open(current.url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
            guard fd >= 0 else {
                if current.depth == 0 && errno != ENOENT { throw LessonFile.Failure.local }
                if current.depth > 0 { inventory.incomplete = true }
                continue
            }
            var volume = statfs()
            guard fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0, let stream = fdopendir(fd) else {
                close(fd)
                throw LessonFile.Failure.local
            }
            defer { closedir(stream) }
            var children: [Folder] = []
            while entries < 3_000 {
                try check()
                // readdir returns nil both at end of stream and on error.
                errno = 0
                guard let entry = readdir(stream) else {
                    if errno != 0 { inventory.incomplete = true }
                    break
                }
                entries += 1
                let length = Int(entry.pointee.d_namlen)
                let name = withUnsafeBytes(of: entry.pointee.d_name) { String(bytes: $0.prefix(length), encoding: .utf8) }
                guard let name, !name.hasPrefix("."), !name.contains("/"),
                      name.rangeOfCharacter(from: .controlCharacters) == nil,
                      !name.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint }) else { continue }
                let key = name.lowercased()
                guard !["cloudstorage", "mobile documents"].contains(key) else { continue }
                var info = stat()
                guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                    inventory.incomplete = true
                    continue
                }
                let unavailable = info.st_flags & UInt32(SF_DATALESS) != 0
                let directory = info.st_mode & S_IFMT == S_IFDIR
                let url = current.url.appendingPathComponent(name, isDirectory: directory)
                let ext = url.pathExtension.lowercased()
                if directory {
                    guard current.depth < 7 else { inventory.incomplete = true; continue }
                    if ext == "lproj" && !["en.lproj","en_au.lproj","en-au.lproj","en_gb.lproj","en-us.lproj","en_us.lproj","english.lproj","base.lproj"].contains(key) { continue }
                    guard current.book != nil || ["help", "lproj"].contains(ext) ||
                            ["help","docs","documentation","manual","manuals","guides","user guide"].contains(key)
                    else { continue }
                    guard !unavailable else { inventory.incomplete = true; continue }
                    children.append(Folder(url: url, depth: current.depth + 1, book: current.book ?? (ext == "help" ? url : nil)))
                } else if info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 {
                    let manual = ["pdf","txt","md"].contains(ext) &&
                        ["manual","user guide","userguide","getting started","gettingstarted","quick start","quickstart",
                         "handbook","tutorial","guide"].contains(where: key.contains)
                    let topic = current.book != nil && ["html","htm","xhtml"].contains(ext)
                    guard manual || topic else { continue }
                    let maxSize = topic ? 256_000 : ext == "pdf" ? 8_388_608 : 1_048_576
                    guard !unavailable, info.st_size > 0, info.st_size <= maxSize else { inventory.incomplete = true; continue }
                    let parts = url.pathComponents.dropFirst(resources.pathComponents.count)
                    // Display provenance separately. File names are never lesson text.
                    let safe = parts.allSatisfy { part in
                        part.utf8.count <= 120 && part.allSatisfy { $0.isLetter || $0.isNumber || " ._-()".contains($0) }
                    }
                    let relative = parts.joined(separator: "/")
                    let label = safe && relative.utf8.count <= 256 ? relative : "Bundled guide \(inventory.files.count + 1)"
                    inventory.files.append(Candidate(url: url, size: Int(info.st_size), book: topic ? current.book : nil, name: label))
                }
            }
            queue.append(contentsOf: children.sorted { $0.url.path < $1.url.path })
        }
        if !queue.isEmpty || entries >= 3_000 { inventory.incomplete = true }
        return inventory
    }

    /// Alternate article and manual lanes, then rotate folders within each lane.
    /// A large help book cannot spend the entire file budget ahead of other books.
    private static func interleaved(_ files: [Candidate]) -> [Candidate] {
        func rotate(_ items: [Candidate]) -> [Candidate] {
            let groups = Dictionary(grouping: items, by: { $0.book ?? $0.url.deletingLastPathComponent() })
            let lanes = groups.keys.sorted { $0.path < $1.path }.map { key in
                (groups[key] ?? []).sorted { $0.url.path < $1.url.path }
            }
            var result = [Candidate]()
            for index in 0..<min(32, lanes.map(\.count).max() ?? 0) {
                for lane in lanes where lane.indices.contains(index) {
                    result.append(lane[index])
                    if result.count == 32 { return result }
                }
            }
            return result
        }
        let manuals = rotate(files.filter { $0.book == nil })
        let topics = rotate(files.filter { $0.book != nil })
        var result = [Candidate]()
        for index in 0..<max(manuals.count, topics.count) {
            if manuals.indices.contains(index) { result.append(manuals[index]) }
            if topics.indices.contains(index) { result.append(topics[index]) }
        }
        return result
    }

    static func catalogue(in appURL: URL) throws -> Catalogue {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        var documents: [(reference: LessonReference, name: String)] = []
        var incomplete = false
        var bytes = 12 * 1_048_576
        var passages = 2048
        var seen = Set<[String]>()
        do {
            let inventory = try discover(in: appURL, deadline: deadline)
            incomplete = inventory.incomplete || inventory.files.count > 32
            for file in interleaved(inventory.files).prefix(32) {
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline, passages > 0 else { incomplete = true; break }
                guard file.size <= bytes else { incomplete = true; continue }
                // Charge before opening. A replacement cannot exceed the size reserved at discovery.
                bytes -= file.size
                do {
                    let reference: LessonReference
                    if file.book != nil {
                        let html = try LessonFile.bundledHTML(file.url, byteLimit: file.size, deadline: deadline)
                        guard let text = try inertText(html), let topic = LessonReference(pages: [text], pdf: false)
                        else { incomplete = true; continue }
                        reference = topic
                    } else {
                        reference = try LessonFile.read(file.url, byteLimit: file.size, deadline: deadline)
                    }
                    try Task.checkCancellation()
                    guard ContinuousClock.now < deadline else { incomplete = true; break }
                    if reference.truncated { incomplete = true }
                    guard reference.passages.count <= passages else { incomplete = true; continue }
                    guard seen.insert(reference.passages.map(\.text)).inserted else { continue }
                    passages -= reference.passages.count
                    documents.append((reference, file.name))
                } catch is CancellationError { throw CancellationError() }
                catch { incomplete = true }
            }
        } catch LessonFile.Failure.timeout { incomplete = true }
        try Task.checkCancellation()
        return Catalogue(documents: documents, incomplete: incomplete)
    }

    /// Explicit attachment retains the first manual or the first help book as a single source.
    static func find(in appURL: URL) throws -> (reference: LessonReference, name: String)? {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        let files = try discover(in: appURL, deadline: deadline).files.sorted { $0.url.path < $1.url.path }
        func check() throws {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw LessonFile.Failure.timeout }
        }
        for file in files.filter({ $0.book == nil }).prefix(4) {
            try check()
            if let reference = try? LessonFile.read(file.url, byteLimit: file.size, deadline: deadline) {
                try check()
                return (reference, file.url.lastPathComponent)
            }
            try check()
        }
        let books = Dictionary(grouping: files.filter { $0.book != nil }, by: { $0.book! })
        for book in books.keys.sorted(by: { $0.path < $1.path }).prefix(3) {
            var pages: [String] = []
            var budget = 1_048_576
            for file in (books[book] ?? []).prefix(48) {
                try check()
                guard file.size <= budget else { continue }
                budget -= file.size
                guard let html = try? LessonFile.bundledHTML(file.url, byteLimit: file.size, deadline: deadline),
                      let text = try inertText(html), !text.isEmpty else { continue }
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

    /// A bounded text scanner, never a web view or a document importer. No URLs are resolved.
    static func inertText(_ html: String, joinParagraphLines: Bool = false) throws -> String? {
        let hidden: Set<String> = ["head","script","style","template","noscript","iframe","object","svg","canvas"]
        let blocks: Set<String> = ["p","div","br","li","h1","h2","h3","h4","h5","section","article","tr"]
        var rest = html[...]
        var result = ""
        var inParagraph = false
        var skip: String?
        var tags = 0
        while !rest.isEmpty {
            try Task.checkCancellation()
            tags += 1
            guard tags <= 8_192 else { return nil }
            let chunk = rest.prefix { $0 != "<" }
            if skip == nil {
                if joinParagraphLines && inParagraph {
                    result.append(contentsOf: chunk.map { $0.isNewline ? " " : $0 })
                } else { result.append(contentsOf: chunk) }
            }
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
                if tag == "p" { inParagraph = !closing }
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
