import Foundation

/// Chrome's and Brave's own private and guest strings in every locale they ship (generated data in
/// core/ChromiumPrivateStrings.swift, by tools/chromium-private-strings.sh), and the rule that refuses a Chromium
/// browser whose languages or version the table does not cover.
///
/// Matching uses every locale at once, so a window in any language the table holds gives its private signal whatever
/// the Mac's language is. Proceeding on unknown is stricter: Chrome, Brave and Edge are never confirmed ordinary, so
/// a read that found no private signal is only trusted when every locale the running copy of the browser ships is in
/// the table, and the table was made from a version no more than `chromiumMargin` majors older than the running
/// copy. Edge has no table, so every Edge read refuses.
extension PrivateWindow {
    /// What the Chromium rule needs from outside the window: the version of the running browser
    /// (`CFBundleShortVersionString`) and the locale folders its own bundle ships (`*.lproj` holding a
    /// `locale.pak`, gender packs counted as their base locale), each nil when it could not be read.
    struct Install: Equatable, Sendable {
        var version: String?
        var locales: Set<String>?

        init(version: String?, locales: Set<String>?) {
            self.version = version
            self.locales = locales
        }
    }

    /// How many majors the running browser may be ahead of the table's recorded version. Chrome and Brave ship a
    /// major about every four weeks, so two majors is about eight weeks: time to regenerate the table, which the
    /// release check compares with the installed browsers. These strings rarely change, but when they do the window
    /// would read as unknown, so a larger gap refuses rather than trusts an old table.
    static let chromiumMargin = 2

    struct ChromiumTable: Sendable {
        var version = ""
        /// Locale folder, then our name for the string, then its values.
        var rows: [String: [String: [String]]] = [:]
    }

    /// Browser key ("chrome", "brave"), then its table.
    static let chromium: [String: ChromiumTable] = parseChromium(ChromiumPrivateStrings.table)

    static func parseChromium(_ table: String) -> [String: ChromiumTable] {
        var out = [String: ChromiumTable]()
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4 else { continue }
            let key = parts[0]
            let value = decode(parts[3])
            var entry = out[key] ?? ChromiumTable()
            if parts[1] == "_version" {
                entry.version = value
            } else {
                entry.rows[parts[1], default: [:]][parts[2], default: []].append(value)
            }
            out[key] = entry
        }
        return out
    }

    /// The names whose strings are whole labels: the avatar, its badge, the guest button and the new tab headlines.
    static let chromiumLabelNames = ["avatar", "badge", "guest", "headline", "guestHeadline", "window"]
    /// The names whose strings are window title templates with one `$1`.
    static let chromiumTemplateNames = ["titleTemplate", "guestTemplate"]

    /// The names whose strings are plural branches, with `#` standing for a window count: the toolbar button
    /// ("Incognito (#)", "Gäste (#)") and the count of open windows ("# open Incognito windows").
    static let chromiumPluralNames = ["avatarPlural", "guestPlural", "openPlural"]
    /// The names whose strings are markers found anywhere in a title, such as the standalone "(Incognito)".
    static let chromiumMarkerNames = ["marker"]

    /// Folded text with every run of white space (a no-break space, a narrow no-break space or a thin space
    /// included) made one plain space, and trimmed. Every comparison here goes through it, on both sides.
    static func squash(_ text: String) -> String {
        var out = ""
        var gap = false
        for character in text {
            if character.isWhitespace {
                gap = true
                continue
            }
            if gap, !out.isEmpty { out.append(" ") }
            gap = false
            out.append(character)
        }
        return out
    }

    /// Folded and squashed text with every run of digits (in any script) made one `#`, so "Anonymní (2)" and the
    /// plural branch "Anonymní (#)" compare equal.
    static func counting(_ text: String) -> String {
        var out = ""
        var inNumber = false
        for character in squash(fold(text)) {
            if character.isNumber {
                if !inNumber { out.append("#") }
                inNumber = true
                continue
            }
            inNumber = false
            out.append(character)
        }
        return out
    }

    private static func collect(_ key: String, _ names: [String]) -> [String] {
        guard let table = chromium[key] else { return [] }
        var found = Set<String>()
        for values in table.rows.values {
            for name in names {
                for value in values[name] ?? [] {
                    let folded = squash(fold(value))
                    if !folded.isEmpty { found.insert(folded) }
                }
            }
        }
        return found.sorted()
    }

    /// Whole labels from every locale, per browser, folded and squashed with digit runs as `#`: the plain labels
    /// and every plural branch.
    static let chromiumLabels: [String: [String]] = {
        var out = [String: [String]]()
        for key in chromium.keys {
            let all = collect(key, chromiumLabelNames + chromiumPluralNames).map(counting)
            out[key] = Array(Set(all.filter { !$0.isEmpty && $0 != "#" })).sorted()
        }
        return out
    }()

    /// A title template split at its `$1`, folded and trimmed: "(anonym)" after, or "„" before and "“ (svečias)" after.
    struct Marker: Equatable, Sendable {
        let head: String
        let tail: String
    }

    /// Title markers from every locale, per browser.
    static let chromiumMarkers: [String: [Marker]] = {
        var out = [String: [Marker]]()
        for key in chromium.keys {
            var found = [Marker]()
            for marker in collect(key, chromiumMarkerNames) where marker.count >= 3 {
                let whole = Marker(head: "", tail: marker)
                if !found.contains(whole) { found.append(whole) }
            }
            for template in collect(key, chromiumTemplateNames) {
                guard let mark = template.range(of: "$1") else { continue }
                let head = squash(String(template[template.startIndex..<mark.lowerBound]))
                let tail = squash(String(template[mark.upperBound...]))
                let marker = Marker(head: head, tail: tail)
                if head.count + tail.count >= 3, !found.contains(marker) { found.append(marker) }
            }
            out[key] = found
        }
        return out
    }()

    /// Characters that may follow a long label as an Accessibility suffix ("Anonymní režim, tlačítko"). Written as
    /// escapes: a hyphen, a middle dot, a bullet, an en dash, an em dash, a comma, a semicolon, a colon, a bar.
    static let suffixSeparators: Set<Character> = ["\u{2D}", "\u{B7}", "\u{2022}", "\u{2013}", "\u{2014}",
                                                   ",", ";", ":", "|"]

    /// Whether a label is long enough to match as a prefix with a separator after it: two words or six characters.
    /// A short word such as "Gość" or "Host" matches only whole or with a window count.
    static func prefixable(_ label: String) -> Bool {
        label.count >= 6 || label.contains(" ")
    }

    /// A label that is one of the browser's own strings: the whole label, or the string and a window count in
    /// brackets ("Incognito (2)"), or a plural branch with any count ("Gäste (11)", "11 open Incognito windows").
    /// A long label (`prefixable`) may also be followed by a separator and anything ("Anonymní režim, tlačítko"),
    /// as Accessibility suffixes are. Never a word inside a longer label: "Samaran dan cerita" and "Gość honorowy"
    /// are not private windows, since a space alone is not a separator.
    /// `short` lets a short label take a separator suffix too ("Gość, przycisk"): only for a button outside the page.
    static func chromiumLabel(_ text: String, key: String, short: Bool = false) -> Bool {
        let counted = counting(text)
        guard !counted.isEmpty, let labels = chromiumLabels[key] else { return false }
        for label in labels where counted.hasPrefix(label) {
            let long: Bool = short || prefixable(label)
            if labelEnds(String(counted.dropFirst(label.count)), long: long) { return true }
        }
        return false
    }

    /// What may follow a label: nothing, a bracketed count, and for a long label a separator and anything.
    private static func labelEnds(_ rest: String, long: Bool) -> Bool {
        var tail = Substring(rest)
        if tail.first == " " { tail = tail.dropFirst() }
        if tail.isEmpty { return true }
        if tail.hasPrefix("(#)") {
            tail = tail.dropFirst(3)
            if tail.isEmpty { return true }
            if tail.first == " " { tail = tail.dropFirst() }
        } else if rest.first != " ", let first = rest.first, first.isLetter || first.isNumber || first == "#" {
            return false
        }
        guard long, let first = tail.first else { return false }
        return suffixSeparators.contains(first)
    }

    /// A title or label holding a title marker such as "(Incognito)" or "(anonym)".
    static func chromiumTitle(_ text: String, key: String) -> Bool {
        let folded = squash(fold(text))
        guard let markers = chromiumMarkers[key] else { return false }
        for marker in markers {
            var rest = Substring(folded)
            if !marker.head.isEmpty {
                guard let found = folded.range(of: marker.head) else { continue }
                rest = folded[found.upperBound...]
            }
            if marker.tail.isEmpty || rest.contains(marker.tail) { return true }
        }
        return false
    }

    /// The table's locale folder for one preferred language, or nil when the browser's table has none.
    static func chromiumLocale(_ preference: String, key: String) -> String? {
        guard let rows = chromium[key]?.rows else { return nil }
        let parts = preference.replacingOccurrences(of: "-", with: "_").split(separator: "_").map(String.init)
        guard let first = parts.first, !first.isEmpty else { return nil }
        var language = first.lowercased()
        if language == "no" || language == "nn" { language = "nb" }
        if language == "iw" { language = "he" }
        if language == "tl" { language = "fil" }
        let script = parts.dropFirst().first { $0.count == 4 }?.lowercased()
        let region = parts.dropFirst().last { $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }?.uppercased()
        var tries = [String]()
        switch language {
        case "zh":
            let hant: Bool = script == "hant"
            let traditionalRegions: Set<String> = ["TW", "HK", "MO"]
            let inRegion: Bool = traditionalRegions.contains(region ?? "")
            tries.append(hant || inRegion ? "zh_TW" : "zh_CN")
        case "pt":
            tries.append(region == "PT" ? "pt_PT" : "pt_BR")
        case "es":
            if let region, region != "ES" { tries.append("es_419") }
            tries.append("es")
        default:
            if let region { tries.append(language + "_" + region) }
            tries.append(language)
        }
        return tries.first { rows[$0] != nil }
    }

    static func major(_ version: String?) -> Int? {
        guard let head = version?.split(separator: ".").first else { return nil }
        return Int(head)
    }

    /// The locale folders a browser's table covers.
    static func chromiumLocales(_ key: String) -> Set<String> {
        Set(chromium[key]?.rows.keys.map(baseLocale) ?? [])
    }

    /// A gender pack ("de_FEMININE") is an overlay on its base locale ("de").
    static func baseLocale(_ folder: String) -> String {
        for suffix in ["_FEMININE", "_MASCULINE", "_NEUTER"] where folder.hasSuffix(suffix) {
            return String(folder.dropLast(suffix.count))
        }
        return folder
    }

    /// Whether the table covers this copy of the browser: every locale its own bundle ships is in the table, so
    /// whatever language the browser shows its strings in, the table holds them; and the recorded version is no more
    /// than `chromiumMargin` majors behind the running one, nor more than `chromiumMargin` majors ahead of it (an old
    /// copy may show strings the table no longer holds). A locale set or version that could not be read refuses.
    static func chromiumCovered(_ key: String, install: Install) -> Bool {
        guard let table = chromium[key], let locales = install.locales, !locales.isEmpty,
              let recorded = major(table.version), let running = major(install.version) else { return false }
        guard running <= recorded + chromiumMargin, running >= recorded - chromiumMargin else { return false }
        let covered = chromiumLocales(key)
        return locales.allSatisfy { covered.contains(baseLocale($0)) }
    }

    /// The locale folders a Chromium browser bundle ships, read from disk: every `*.lproj` holding a `locale.pak`
    /// in a framework's current resources. Nil when none could be read.
    static func bundleLocales(app: URL) -> Set<String>? {
        let files = FileManager.default
        let frameworks = app.appendingPathComponent("Contents/Frameworks")
        guard let names = try? files.contentsOfDirectory(atPath: frameworks.path) else { return nil }
        var found = Set<String>()
        for name in names where name.hasSuffix(".framework") {
            let resources = frameworks.appendingPathComponent(name).appendingPathComponent("Versions/Current/Resources")
            guard let folders = try? files.contentsOfDirectory(atPath: resources.path) else { continue }
            for folder in folders where folder.hasSuffix(".lproj") {
                let pak = resources.appendingPathComponent(folder).appendingPathComponent("locale.pak")
                guard files.fileExists(atPath: pak.path) else { continue }
                found.insert(baseLocale(String(folder.dropLast(6))))
            }
        }
        return found.isEmpty ? nil : found
    }

    /// The app bundle whose Info.plist judges a process, and that Info.plist. Walking outwards from the process's
    /// bundle, the outermost ".app" with a readable Info.plist wins: a helper at ".../Foo.app/Contents/Frameworks/
    /// Helper.app" is judged by Foo.app. An app's Info.plist is `Contents/Info.plist`, or for an iPhone or iPad app
    /// installed on the Mac the iOS-style `Info.plist` at the bundle root, or under `Wrapper/<Name>.app/` when the
    /// outer wrapper has none. With no ".app" that has one, the process's own bundle and its `Contents/Info.plist`.
    /// `exists` and `list` are the file system, replaced in tests.
    static func outermostApp(_ url: URL, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
                             list: (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] })
        -> (app: URL, info: URL) {
        let parts = url.standardizedFileURL.pathComponents
        for index in parts.indices where parts[index].lowercased().hasSuffix(".app") {
            let path: String = NSString.path(withComponents: Array(parts[...index]))
            if let info = appInfo(path, exists: exists, list: list) {
                return (URL(fileURLWithPath: path, isDirectory: true), URL(fileURLWithPath: info))
            }
        }
        return (url, url.appendingPathComponent("Contents/Info.plist"))
    }

    private static func appInfo(_ app: String, exists: (String) -> Bool, list: (String) -> [String]) -> String? {
        let mac: String = app + "/Contents/Info.plist"
        if exists(mac) { return mac }
        let ios: String = app + "/Info.plist"
        if exists(ios) { return ios }
        let wrapper: String = app + "/Wrapper"
        for name in list(wrapper).sorted() where name.lowercased().hasSuffix(".app") {
            let inner: String = wrapper + "/" + name + "/Info.plist"
            if exists(inner) { return inner }
        }
        return nil
    }

    /// The text of a heading inside the page, for the new tab headline only: its title or description, else the
    /// value of its first static text. Compared once and dropped.
    static func headingText<T: WebAXReading>(_ tree: T, _ node: T.Node) -> String {
        for key in ["AXTitle", "AXDescription"] {
            if let text = tree.string(node, key), !text.isEmpty { return text }
        }
        for kid in tree.someChildren(node, limit: 4) where tree.string(kid, "AXRole") == "AXStaticText" {
            if let text = tree.string(kid, "AXValue"), !text.isEmpty { return text }
        }
        return ""
    }
}
