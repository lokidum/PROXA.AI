import AppKit

/// Reading the app's own pack files and the person's `packs-user` folder, and installing the result. The
/// rules (what a file may say, how it merges, what wins) are in core/PackFile.swift and core/PackRegistry.swift.
/// This file only reads bytes. Pack text is never logged or sent anywhere: a skipped file is named in Settings
/// with its first problem, and nothing from inside it is written down.
@MainActor enum PackStore {
    static let folderName = "packs-user"
    static let bundledFolder = "packs/apps"

    /// What the last load found, for Settings.
    private(set) static var library = PackLibrary.builtIn
    /// True when every bundled app pack file was read, so no compiled-in fallback was used for an app.
    private(set) static var bundledOK = false
    private(set) static var loadedAt: Date?

    /// The person's folder: `~/Library/Application Support/co.nunik.proxa.local/packs-user`.
    static var userFolder: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("co.nunik.proxa.local", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// Bundled files only, read at launch. Small, local and part of the signed app.
    @discardableResult
    static func load(includeUser: Bool = false) -> PackLibrary {
        var bundled: [(name: String, data: Data)]?
        if let resources = Bundle.main.resourceURL {
            bundled = PackFolder.read(resources.appendingPathComponent(bundledFolder, isDirectory: true), limit: PackRegistry.maxBundledFiles)
        }
        var user = [(name: String, data: Data)]()
        var unread = 0
        if includeUser, let folder = userFolder, let read = PackFolder.scan(folder, limit: PackRegistry.maxUserFiles) {
            user = read.files
            unread = read.unread
        }
        return install(PackRegistry.build(bundled: bundled, user: user, unreadUser: unread), bundledPresent: bundled != nil)
    }

    private static func install(_ built: PackLibrary, bundledPresent: Bool) -> PackLibrary {
        bundledOK = bundledPresent && !built.statuses.contains { $0.source == .builtInFallback }
        library = built
        loadedAt = Date()
        PackRegistry.install(built)
        applyLessonFlag()
        return built
    }

    /// Whether fixed lessons read their words from the data. Off until the legacy lessons key is turned off.
    static func applyLessonFlag() {
        PackRegistry.lessonData = !ExperimentalFlags.legacyOn("proxa.legacy.lessons") && bundledOK
    }

    /// Reads both folders on a background task, so a slow disk never holds up the main thread or Stop, then
    /// installs the result on the main thread.
    @discardableResult
    static func reloadAll() async -> PackLibrary {
        let folder = userFolder
        let resources = Bundle.main.resourceURL?.appendingPathComponent(bundledFolder, isDirectory: true)
        let read = await Task.detached(priority: .utility) { () -> (bundled: [(name: String, data: Data)]?, user: [(name: String, data: Data)], unread: Int) in
            let bundled = resources.flatMap { PackFolder.read($0, limit: PackRegistry.maxBundledFiles) }
            let user = folder.flatMap { PackFolder.scan($0, limit: PackRegistry.maxUserFiles) }
            return (bundled, user?.files ?? [], user?.unread ?? 0)
        }.value
        return install(PackRegistry.build(bundled: read.bundled, user: read.user, unreadUser: read.unread), bundledPresent: read.bundled != nil)
    }

    /// "Proxa, reload packs" and the Settings button. Returns a short plain line for the bubble.
    static func reload() async -> String {
        let built = await reloadAll()
        let skipped = built.problems.count
        return skipped == 0 ? "Reloaded app notes" :
            "Reloaded app notes. \(skipped) file\(skipped == 1 ? " was" : "s were") skipped. See Settings"
    }

    /// Opens the person's folder in Finder, creating it first. Nothing in it is read until a reload.
    static func openFolder() {
        guard let folder = userFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    /// Writes one bundled pack as a starting template into `packs-user/templates`, which is never read as a pack.
    /// The person edits it and moves it up one folder. Returns the file name, or nil.
    static func exportTemplate(id: String) -> String? {
        guard let folder = userFolder?.appendingPathComponent("templates", isDirectory: true),
              PackPolicy.validID(id), let pack = library.packs.pack(id: id),
              let data = PackFile.export(pack) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = id + ".json"
        do { try data.write(to: folder.appendingPathComponent(name), options: .atomic) } catch { return nil }
        NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent(name)])
        return name
    }
}
