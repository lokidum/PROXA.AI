import Foundation

/// One pack file that could not be used: its name and the first thing wrong with it, in plain words. The text
/// never holds anything from inside the file beyond a short, plain field name.
struct PackProblem: Error, Equatable, Sendable {
    let file: String
    let message: String
    var line: String { file + ": " + message }
}

/// Strict reading of a pack file (`packs/apps/*.json`, or one in the person's `packs-user` folder).
/// Pure Foundation: the caller reads the bytes, so tests can feed any bytes.
///
/// A pack is data. It can name an app, its menu paths, shortcuts from Swift's allow-list, canvas hints, recipes as
/// typed steps and fixed lessons. It has no field that could hold a command, a script, a risk level or a
/// permission, and a file with any field this schema does not list is refused whole.
enum PackFile {
    /// The version of the file format. A file with another number is refused.
    static let version = 1
    static let maxBytes = AppPack.maxBytes
    static let maxFileName = 64

    private indirect enum Node {
        case leaf
        case list(Node)
        case map(Node)
        case object([String: Node])
    }

    private static let step: Node = .object(["op": .leaf, "role": .leaf, "label": .leaf, "alternates": .list(.leaf),
                                              "path": .list(.leaf), "keys": .leaf, "slot": .leaf, "url": .leaf, "seconds": .leaf,
                                              "dialog": .leaf])
    private static let schema: Node = .object([
        "version": .leaf, "id": .leaf, "bundles": .list(.leaf), "hosts": .list(.leaf), "name": .leaf,
        "menus": .map(.list(.leaf)), "shortcuts": .map(.leaf), "hints": .list(.leaf),
        "recipes": .list(.object(["goal": .leaf, "aliases": .list(.leaf), "steps": .list(.leaf), "source": .leaf])),
        "arrowNudge": .leaf,
        "scan": .object(["groups": .list(.object(["name": .leaf, "controls": .list(.leaf)])), "skip": .list(.leaf)]),
        "canvas": .object(["arrowNudge": .leaf, "nudgeStep": .leaf, "moveStep": .leaf,
                           "inspector": .object(["x": .leaf, "y": .leaf, "width": .leaf, "height": .leaf])]),
        "traps": .list(.leaf),
        "typedRecipes": .list(.object(["id": .leaf, "goal": .leaf, "aliases": .list(.leaf), "steps": .list(step)])),
        "lessons": .list(.object(["guide": .leaf, "section": .leaf, "steps": .list(.leaf), "targets": .map(.list(.leaf))]))
    ])

    /// A field name worth showing: short, letters and digits only.
    private static func shown(_ key: String) -> String {
        (1...24).contains(key.utf8.count) && key.utf8.allSatisfy({ (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) })
            ? "\u{201C}" + key + "\u{201D}" : "a field with an odd name"
    }

    private static func unknownField(_ value: Any, _ node: Node, depth: Int = 0) -> String? {
        guard depth <= 8 else { return "nested too deeply" }
        switch node {
        case .leaf: return nil
        case .list(let inner):
            guard let items = value as? [Any] else { return nil }
            for item in items { if let why = unknownField(item, inner, depth: depth + 1) { return why } }
            return nil
        case .map(let inner):
            guard let entries = value as? [String: Any] else { return nil }
            for key in entries.keys.sorted() { if let why = unknownField(entries[key]!, inner, depth: depth + 1) { return why } }
            return nil
        case .object(let allowed):
            guard let entries = value as? [String: Any] else { return nil }
            for key in entries.keys.sorted() {
                guard let inner = allowed[key] else { return "unknown field " + shown(key) }
                if let why = unknownField(entries[key]!, inner, depth: depth + 1) { return why }
            }
            return nil
        }
    }

    /// The file name as shown: plain, short, never a path.
    static func displayName(_ name: String) -> String {
        let base = (name as NSString).lastPathComponent
        guard base.utf8.count <= maxFileName, PackText.plain(base, limit: maxFileName) else { return "a file with an odd name" }
        return base
    }

    /// The pack id a file name gives: its name without ".json", when that is a plain slug.
    static func idFor(fileName: String) -> String? {
        guard fileName.hasSuffix(".json") else { return nil }
        let id = String(fileName.dropLast(5))
        return PackPolicy.validID(id) ? id : nil
    }

    enum Origin: Sendable { case bundled, user }

    /// Parses one file. `origin` decides only what a person's own file may not do.
    static func parse(_ data: Data, fileName: String, origin: Origin) -> Result<AppPack, PackProblem> {
        let shownName = displayName(fileName)
        func fail(_ message: String) -> Result<AppPack, PackProblem> { .failure(PackProblem(file: shownName, message: message)) }
        guard let id = idFor(fileName: fileName) else { return fail("the file name must be a plain lowercase name ending in .json") }
        guard !data.isEmpty else { return fail("the file is empty") }
        guard data.count <= maxBytes else { return fail("the file is larger than \(maxBytes / 1024) KB") }
        guard var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return fail("the file is not a JSON object")
        }
        if let why = unknownField(object, schema) { return fail(why) }
        // Only the version and the name are required. The other lists start empty.
        for key in ["bundles", "hosts", "hints", "recipes"] where object[key] == nil { object[key] = [Any]() }
        for key in ["menus", "shortcuts"] where object[key] == nil { object[key] = [String: Any]() }
        guard let version = object["version"] as? Int, version == Self.version else {
            return fail("the version must be \(Self.version)")
        }
        if let named = object["id"] {
            guard let text = named as? String, text == id else { return fail("the id must match the file name") }
        }
        object["id"] = id
        guard JSONSerialization.isValidJSONObject(object),
              let clean = try? JSONSerialization.data(withJSONObject: object),
              var pack = try? JSONDecoder().decode(AppPack.self, from: clean) else {
            return fail("a field has the wrong kind of value, or one is missing")
        }
        // A person's file never names a control that reads as risky, whatever site it lists: the short list of labels
        // that a bundled pack for a trusted site may name (core/PackWeb.swift) is for bundled packs alone.
        if origin == .user, namesRiskyControl(pack) { return fail("a recipe has a control name that is not plain or is not allowed") }
        // Reading a control inside a page's dialog is for the notes that ship with Proxa alone (core/PackWebDialog.swift).
        // A person's file that asks for it is refused whole, not stripped.
        if origin == .user, expectsDialog(pack) { return fail(PackWebDialog.userFile) }
        if let why = problem(in: pack) { return fail(why) }
        // A person's file is data that adds hints, traps, recipes (run by name) and lessons. Anything Swift trusts to
        // act, such as menu paths, shortcuts, zoom routes and canvas settings, comes from bundled packs only.
        if origin == .user { pack.canvas = nil; pack.scan = nil; pack.arrowNudge = nil; pack.menus = [:]; pack.shortcuts = [:] }
        guard pack.isValid else { return fail("the notes do not pass the checks") }
        return .success(pack)
    }

    private static func expectsDialog(_ pack: AppPack) -> Bool {
        (pack.typedRecipes ?? []).contains { recipe in recipe.steps.contains { $0.dialog != nil } }
    }

    private static func namesRiskyControl(_ pack: AppPack) -> Bool {
        for recipe in pack.typedRecipes ?? [] {
            for step in recipe.steps {
                let names = [step.label].compactMap { $0 } + (step.alternates ?? [])
                if names.contains(where: { PackRisk.risky($0) || PackWeb.namesConsequentialWord($0) }) { return true }
            }
        }
        return false
    }

    /// The first thing wrong in a pack that decoded, in plain words, or nil. Mirrors `AppPack.isValid`.
    static func problem(in pack: AppPack) -> String? {
        guard pack.version >= 1 else { return "the version must be \(version)" }
        guard !pack.name.isEmpty, PackText.plain(pack.name) else { return "the name is empty or not plain text" }
        guard !PackPolicy.forging(pack.name) else { return "the name could pass for an instruction" }
        guard pack.bundles.count <= 20, pack.hosts.count <= 20 else { return "too many app or site names" }
        guard pack.menus.count <= 100, pack.shortcuts.count <= 100, pack.hints.count <= 40, pack.recipes.count <= 60 else {
            return "too many menu paths, shortcuts, hints or recipes"
        }
        for bundle in pack.bundles {
            guard PackPolicy.validBundle(bundle) else { return "an app bundle id is not valid" }
            guard !PackPolicy.protectedBundle(bundle) else { return "it describes an app that Proxa never works in" }
        }
        for host in pack.hosts {
            guard AppPack.validHost(host) else { return "a web site name is not valid" }
        }
        for hint in pack.hints {
            guard !hint.isEmpty, PackText.plain(hint) else { return "a hint is empty or not plain text" }
            guard !PackPolicy.forging(hint) else { return "a hint could pass for an instruction" }
        }
        for (intent, path) in pack.menus.sorted(by: { $0.key < $1.key }) {
            guard AppPack.validIntent(intent) else { return "a menu name is not allowed" }
            guard AppPack.validPath(path), !path.contains(where: { PackPolicy.securityWording($0) }) else {
                return "a menu path is not allowed"
            }
        }
        for (intent, keys) in pack.shortcuts.sorted(by: { $0.key < $1.key }) {
            guard AppPack.validIntent(intent) else { return "a shortcut name is not allowed" }
            guard AppPack.validShortcut(keys) else { return "a shortcut is one that packs may not list" }
        }
        for recipe in pack.recipes {
            guard !recipe.goal.isEmpty, PackText.plain(recipe.goal), (1...20).contains(recipe.steps.count),
                  recipe.steps.allSatisfy({ !$0.isEmpty && PackText.plain($0) }), recipe.aliases.count <= 20,
                  recipe.aliases.allSatisfy({ PackText.plain($0) && PackText.normalised($0).split(separator: " ").count >= 2 }),
                  recipe.source.map({ PackText.plain($0) }) ?? true else { return "a plain recipe is not valid" }
            guard !PackPolicy.forging(recipe.goal), !recipe.steps.contains(where: PackPolicy.forging),
                  !recipe.aliases.contains(where: PackPolicy.forging) else { return "a plain recipe could pass for an instruction" }
        }
        if let canvas = pack.canvas, !canvas.isValid { return "the canvas section is not allowed" }
        if let scan = pack.scan, !scan.isValid { return "the scan section is not allowed" }
        if let traps = pack.traps, traps.count > 20 || !traps.allSatisfy({ !$0.isEmpty && PackText.plain($0) }) {
            return "a trap note is empty, not plain text, or there are too many"
        }
        if let traps = pack.traps, traps.contains(where: PackPolicy.forging) { return "a trap note could pass for an instruction" }
        if let recipes = pack.typedRecipes {
            guard recipes.count <= 40, Set(recipes.map(\.id)).count == recipes.count else { return "too many recipes, or two share an id" }
            for recipe in recipes { if let why = recipe.problem(hosts: pack.hosts) { return "a recipe has " + why } }
        }
        if let lessons = pack.lessons {
            guard lessons.count <= 40 else { return "too many lessons" }
            for lesson in lessons { if let why = lesson.problem() { return "a lesson has " + why } }
        }
        return nil
    }

    /// A pack as pretty, sorted JSON, for "export as a starting template". Round-trips through `parse`.
    static func export(_ pack: AppPack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var copy = pack
        copy.id = nil
        return try? encoder.encode(copy)
    }
}


/// Reading a folder of pack files without trusting it. Each file is opened with O_NOFOLLOW and O_NONBLOCK (so a link
/// is refused and a pipe never blocks), checked with fstat on the open descriptor (a plain file only, which closes the
/// gap between checking and reading), and read for at most the size cap plus one byte. There is a cap on the number
/// of files and on the bytes in all. Callers run this off the main thread.
enum PackFolder {
    static let maxFiles = 64
    static let maxTotalBytes = 2 * 1024 * 1024

    struct Scan {
        var files: [(name: String, data: Data)]
        /// Plain json files that were left unread because of the file or byte cap.
        var unread: Int
    }

    static func read(_ folder: URL, limit: Int = maxFiles) -> [(name: String, data: Data)]? {
        scan(folder, limit: limit)?.files
    }

    static func scan(_ folder: URL, limit: Int = maxFiles) -> Scan? {
        // The folder itself is never followed if it is a link.
        var folderInfo = stat()
        guard lstat(folder.path, &folderInfo) == 0, (folderInfo.st_mode & S_IFMT) == S_IFDIR,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        let eligible = names.sorted().filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") && !$0.contains("/") }
        var found = [(name: String, data: Data)]()
        var total = 0
        var unread = 0
        for (position, name) in eligible.enumerated() {
            guard found.count < min(limit, maxFiles), total < maxTotalBytes else { unread = eligible.count - position; break }
            let descriptor = open(folder.appendingPathComponent(name).path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            defer { close(descriptor) }
            var info = stat()
            guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { continue }
            let cap = PackFile.maxBytes + 1
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 8192)
            while data.count < cap {
                let got = Foundation.read(descriptor, &buffer, min(buffer.count, cap - data.count))
                if got <= 0 { break }
                data.append(buffer, count: got)
            }
            total += data.count
            found.append((name, data))
        }
        return Scan(files: found, unread: unread)
    }
}

/// The fixed sentences Settings shows about a person's own pack files, kept here so a test can hold them to the rule.
enum PackWording {
    static let intro = "Proxa learns what an app’s menus, shortcuts and controls are called from small text files that ship inside Proxa. They are only names and paths. They never run anything, never lower a safety check and never turn on a shortcut Proxa forbids."
    static let guide = "Your own files: put one .json file per app in the folder. The file name is the pack’s id. A file can add hints, traps, plain recipes and lessons. For an app Proxa has no notes for it can also describe the app, and its recipes are then yours to run by saying “Proxa, run recipe” and the recipe’s name. Proxa asks before every step of a recipe, whoever wrote it. Menus, shortcuts and canvas settings in your own files are ignored: only the notes inside Proxa can carry those. A rejected file is skipped with its first problem shown above. Say “Proxa, reload packs” to read your files again. Details are in docs/Packs.md."
    static let routesIgnored = "menus and shortcuts in your own files are ignored"
    static func unread(_ count: Int) -> String { "\(count) more file\(count == 1 ? " was" : "s were") not read" }
}
