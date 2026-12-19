import Darwin
import Foundation

/// Stores only explicitly saved spellings, never audio, transcripts or session rules.
/// The caller supplies the private Application Support directory used by Proxa.
struct VocabularyStore {
    let directory: URL
    private let filename = "vocabulary.json"
    private let byteLimit = 256 * 1024
    private enum Failure: Error { case unsafePath, invalidData, io }
    private struct Record: Codable {
        let heard: String
        let spelling: String
    }
    private struct FileContents: Codable {
        let version: Int
        let entries: [Record]
    }

    private func folder(create: Bool) throws -> Int32? {
        guard directory.isFileURL, !directory.path.utf8.contains(0) else { throw Failure.unsafePath }
        if create && mkdir(directory.path, 0o700) != 0 && errno != EEXIST { throw Failure.io }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 && errno == ENOENT && !create { return nil }
        guard fd >= 0 else { throw Failure.unsafePath }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            close(fd)
            throw Failure.unsafePath
        }
        return fd
    }

    private func encode(_ contents: FileContents) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(contents)
    }

    private func decode(_ data: Data) throws -> Vocabulary {
        guard !data.isEmpty, data.count <= byteLimit else { throw Failure.invalidData }
        let contents = try JSONDecoder().decode(FileContents.self, from:data)
        // Reject ambiguous duplicate keys, unknown fields and unexpected formats.
        guard contents.version == 1, !contents.entries.isEmpty,
              try encode(contents) == data else { throw Failure.invalidData }
        var vocabulary = Vocabulary()
        for pair in contents.entries {
            guard let entry = Vocabulary.Entry(heard:pair.heard, spelling:pair.spelling, saved:true),
                  entry.heard.utf8.elementsEqual(pair.heard.utf8),
                  entry.spelling.utf8.elementsEqual(pair.spelling.utf8),
                  vocabulary.lookup(entry.heard) == nil, vocabulary.put(entry) else { throw Failure.invalidData }
        }
        return vocabulary
    }

    private func existing(in folder: Int32) throws -> Vocabulary? {
        let fd = openat(folder, filename, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw Failure.unsafePath }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_nlink == 1, info.st_mode & 0o077 == 0,
              info.st_size > 0, info.st_size <= byteLimit else { throw Failure.unsafePath }
        let file = FileHandle(fileDescriptor:fd, closeOnDealloc:false)
        guard let bytes = try file.read(upToCount:Int(info.st_size) + 1),
              bytes.count == info.st_size else { throw Failure.io }
        return try decode(bytes)
    }

    func load() throws -> Vocabulary {
        guard let fd = try folder(create:false) else { return Vocabulary() }
        defer { close(fd) }
        return try existing(in:fd) ?? Vocabulary()
    }

    func save(_ vocabulary: Vocabulary) throws {
        let entries = vocabulary.entries.filter(\.saved).map { Record(heard:$0.heard, spelling:$0.spelling) }
        guard let fd = try folder(create:!entries.isEmpty) else { return }
        defer { close(fd) }
        // Never silently overwrite a corrupt or inaccessible existing store.
        let present = try existing(in:fd) != nil
        guard !entries.isEmpty else {
            if present && unlinkat(fd, filename, 0) != 0 { throw Failure.io }
            return
        }
        let bytes = try encode(FileContents(version:1, entries:entries))
        _ = try decode(bytes)
        let temporary = ".vocabulary-" + UUID().uuidString
        let out = openat(fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard out >= 0 else { throw Failure.io }
        defer { close(out); unlinkat(fd, temporary, 0) }
        let file = FileHandle(fileDescriptor:out, closeOnDealloc:false)
        try file.write(contentsOf:bytes)
        try file.synchronize()
        guard renameat(fd, temporary, fd, filename) == 0 else { throw Failure.io }
    }
}
