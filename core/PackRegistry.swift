import Foundation

/// Where one app's notes came from, for the Settings list.
struct PackStatus: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        /// A file in the app's own Resources/packs/apps folder.
        case bundled
        /// The compiled-in table, used for an app whose bundled file is missing or invalid.
        case builtInFallback
        /// Only in the person's own packs-user folder.
        case user
    }
    let id: String
    let name: String
    let source: Source
    /// The person's files that added to this pack, in the order they were applied.
    var overriddenBy: [String] = []
    var notes: [String] = []

    var overridden: Bool { !overriddenBy.isEmpty }
    var summary: String {
        var parts: [String] = []
        switch source {
        case .bundled: parts.append("Bundled")
        case .builtInFallback: parts.append("Built in (the bundled file was not usable)")
        case .user: parts.append("Yours")
        }
        if overridden { parts.append("extended by " + overriddenBy.joined(separator: ", ")) }
        return parts.joined(separator: ", ")
    }
}

/// Everything the app knows about apps, with where each part came from and what was skipped.
struct PackLibrary: Equatable, Sendable {
    var packs: AppPacks
    /// The bundled packs and the compiled-in fallback only, before any of the person's files. Everything Swift
    /// trusts to act (menus, shortcuts, zoom routes, canvas settings, the recipes behind fixed phrases) reads this.
    var trusted: AppPacks
    var statuses: [PackStatus]
    var problems: [PackProblem]
    /// Files in the person's folder that were not read because of the file or byte cap.
    var unreadUser = 0

    /// Fallback only, as before any file was read.
    static let builtIn = PackLibrary(packs: .builtIn, trusted: .builtIn,
                                     statuses: AppPacks.builtIn.packs.map { PackStatus(id: PackRegistry.slug($0.name), name: $0.name, source: .builtInFallback) },
                                     problems: [])
}

/// Loads bundled pack files, merges the person's own over them, and keeps the one current table. Pure: the
/// caller reads the files. A bundled pack always wins on anything safety related (see `AppPacks.merged`).
enum PackRegistry {
    static let maxUserFiles = 40
    static let maxBundledFiles = 60

    static func slug(_ name: String) -> String {
        let words = PackText.normalised(name).split(separator: " ")
        let id = words.joined(separator: "-")
        return PackPolicy.validID(id) ? id : "app"
    }

    private static func key(_ pack: AppPack) -> String {
        (pack.bundles.first?.lowercased()).map { "b:" + $0 } ?? (pack.hosts.first).map { "h:" + $0 } ?? "n:" + pack.name.lowercased()
    }

    /// Reads `bundled` first, fills any app whose file is missing or invalid from `fallback`, then applies each of
    /// `user` in file name order. `bundled` nil means the folder is missing: the whole fallback is used.
    static func build(bundled: [(name: String, data: Data)]?, user: [(name: String, data: Data)],
                      fallback: AppPacks = .builtIn, unreadUser: Int = 0) -> PackLibrary {
        var packs = [AppPack]()
        var statuses = [PackStatus]()
        var problems = [PackProblem]()
        var seen = Set<String>()
        for file in (bundled ?? []).sorted(by: { $0.name < $1.name }).prefix(maxBundledFiles) {
            switch PackFile.parse(file.data, fileName: file.name, origin: .bundled) {
            case .failure(let problem): problems.append(problem)
            case .success(let pack):
                guard seen.insert(key(pack)).inserted else {
                    problems.append(PackProblem(file: PackFile.displayName(file.name), message: "another bundled file already covers this app"))
                    continue
                }
                packs.append(pack)
                statuses.append(PackStatus(id: pack.id ?? slug(pack.name), name: pack.name, source: .bundled))
            }
        }
        // The compiled-in table is only for an app whose file is missing or unusable.
        for old in fallback.packs where !seen.contains(key(old)) {
            var copy = old
            copy.id = slug(old.name)
            packs.append(copy)
            statuses.append(PackStatus(id: copy.id ?? slug(old.name), name: old.name, source: .builtInFallback))
            seen.insert(key(old))
        }
        var table = AppPacks(packs: packs)
        let trusted = table
        for file in user.sorted(by: { $0.name < $1.name }).prefix(maxUserFiles) {
            switch PackFile.parse(file.data, fileName: file.name, origin: .user) {
            case .failure(let problem): problems.append(problem)
            case .success(let pack):
                let shownName = PackFile.displayName(file.name)
                let before = table
                let merged = table.merged(with: pack)
                if merged.packs.count > before.packs.count, let added = merged.packs.last,
                   before.packs.contains(where: { $0.id != nil && $0.id == added.id }) {
                    problems.append(PackProblem(file: shownName, message: "another pack already uses this file name as its id"))
                    continue
                }
                guard merged != before else {
                    problems.append(PackProblem(file: shownName, message: ignoredRoutes(file.data) ? PackWording.routesIgnored
                                                                                                    : "nothing in it could be added to what Proxa already knows"))
                    continue
                }
                table = merged
                let ignored = ignoredCanvas(file.data)
                let routes = ignoredRoutes(file.data)
                if let at = merged.packs.indices.first(where: { index in
                    index < before.packs.count && merged.packs[index] != before.packs[index] }) {
                    statuses[at].overriddenBy.append(shownName)
                    if ignored { statuses[at].notes.append(shownName + ": object moving is only read from bundled notes") }
                    if routes { statuses[at].notes.append(shownName + ": menu paths and shortcuts are only read from bundled notes") }
                } else {
                    var status = PackStatus(id: pack.id ?? slug(pack.name), name: pack.name, source: .user)
                    if ignored { status.notes.append("Object moving is only read from bundled notes") }
                    if routes { status.notes.append("Menu paths and shortcuts are only read from bundled notes") }
                    statuses.append(status)
                }
            }
        }
        let beyond = max(0, user.count - maxUserFiles)
        return PackLibrary(packs: table, trusted: trusted, statuses: statuses, problems: problems, unreadUser: unreadUser + beyond)
    }

    /// True when a person's file carried menu paths or shortcuts, which are dropped.
    static func ignoredRoutes(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        let menus = (object["menus"] as? [String: Any])?.isEmpty == false
        let keys = (object["shortcuts"] as? [String: Any])?.isEmpty == false
        return menus || keys
    }

    /// True when a person's file carried canvas settings, which are dropped.
    static func ignoredCanvas(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return object["canvas"] != nil || object["arrowNudge"] != nil
    }

    // MARK: The one current table

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored = PackLibrary.builtIn
    nonisolated(unsafe) private static var lessonsFromData = false

    static var library: PackLibrary {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    static func install(_ library: PackLibrary) {
        lock.lock(); defer { lock.unlock() }
        stored = library
    }

    /// True when fixed lessons should take their steps and targets from pack data. Off by default.
    static var lessonData: Bool {
        get { lock.lock(); defer { lock.unlock() }; return lessonsFromData }
        set { lock.lock(); defer { lock.unlock() }; lessonsFromData = newValue }
    }
}

extension AppPacks {
    /// The table the app uses now: bundled files, then the person's own, or the compiled-in fallback.
    static var current: AppPacks { PackRegistry.library.packs }

    /// Bundled packs only. Zoom routes, shortcut evidence, menu authority, canvas settings and the recipes behind
    /// the fixed phrases all read this, never a person's file.
    static var trusted: AppPacks { PackRegistry.library.trusted }

    /// A pack by its id (the file name without .json).
    func pack(id: String) -> AppPack? { packs.first { $0.id == id } }
}
