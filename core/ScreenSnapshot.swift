import Foundation

/// A short-lived inventory for discovery. An ID is meaningful only in its
/// generation. Neither a label nor an index is permission to dispatch.
struct ScreenSnapshot: Sendable {
    enum Source:String, Sendable { case ax, menu, web, vision }
    enum Role:String, Sendable {
        case button, menuButton, checkbox, radio, tab, popup, slider, field, link
        case row, scrollArea, menu, item
    }
    struct Element: Equatable, Sendable {
        let role:Role
        let label:String
        let enabled:Bool
        let focused:Bool
        let frame:CGRect
        let source:Source
        let path:[Int]
        // A masked title can still describe a payment. Keep only its risk tier.
        var labelRisk:RiskTier = .read
        // Never collect field contents. State can be added as a typed enum
        // when a verified action needs it.
        var value:String? { nil }
    }
    struct ID:Hashable, Sendable {
        let generation:UUID
        let index:Int
    }
    struct Difference:Equatable, Sendable {
        let added:[ID]
        let removed:[ID]
        let changed:[ID]
    }
    private struct Key:Hashable { let source:Source; let path:[Int] }

    let generation = UUID()
    let app:String
    let bundle:String
    let pid:Int32
    let window:ScreenBinding.Window
    let host:String?
    let takenAt:ContinuousClock.Instant
    let elements:[Element]
    let partial:Bool
    // A verified frame is complete evidence for geometry alone. It says
    // nothing about controls, so it cannot be reused as an inventory.
    let windowOnly:Bool

    init?(app:String,bundle:String,pid:Int32,window:ScreenBinding.Window,host:String? = nil,
          candidates:[Element],partial:Bool,takenAt:ContinuousClock.Instant = .now,windowOnly:Bool = false) {
        guard !windowOnly || (candidates.isEmpty && host == nil && !partial) else { return nil }
        self.windowOnly = windowOnly
        guard !DirectControl.isProtected(bundle), pid > 0, window.id != 0,
              Self.usable(window.bounds), candidates.count <= 4096,
              bundle.utf8.count <= 255, bundle.utf8.allSatisfy({ (33...126).contains($0) }),
              host.map(Self.validHost) ?? true else { return nil }
        self.app = Self.mask(app)
        self.bundle = bundle
        self.pid = pid
        self.window = window
        self.host = host
        self.takenAt = takenAt
        var keys = Set<Key>()
        var valid = [Element]()
        var truncated = partial
        for item in candidates {
            guard !item.path.isEmpty, item.path.count <= 32,
                  item.path.allSatisfy({ (0..<100_000).contains($0) }),
                  keys.insert(Key(source:item.source,path:item.path)).inserted,
                  item.source != .web || host != nil else { return nil }
            guard Self.usable(item.frame),
                  item.source == .menu || window.bounds.intersects(item.frame)
            else { truncated = true; continue }
            valid.append(Element(role:item.role,label:[.row,.field].contains(item.role) ? "" : Self.mask(item.label),
                                 enabled:item.enabled,focused:item.focused,frame:item.frame,
                                 source:item.source,path:item.path,labelRisk:max(item.labelRisk,RiskTier.label(item.label,role:item.role.rawValue))))
        }
        let focus = valid.first(where: { $0.focused })?.frame
        func rank(_ e:Element) -> Int {
            var score = e.focused ? 32 : 0
            if e.source == .menu { score += 16 }
            if e.enabled { score += 8 }
            if !e.label.isEmpty { score += 4 }
            if window.bounds.contains(e.frame) { score += 2 }
            return score
        }
        func distance(_ e:Element) -> CGFloat {
            guard let focus else { return 0 }
            return hypot(e.frame.midX-focus.midX,e.frame.midY-focus.midY)
        }
        valid.sort { a,b in
            let l = rank(a), r = rank(b)
            if l != r { return l > r }
            let x = distance(a), y = distance(b)
            if x != y { return x < y }
            if a.source != b.source { return a.source.rawValue < b.source.rawValue }
            return a.path.lexicographicallyPrecedes(b.path)
        }
        self.elements = Array(valid.prefix(150))
        self.partial = truncated || valid.count > 150
    }

    private static func usable(_ r:CGRect) -> Bool {
        [r.origin.x,r.origin.y,r.width,r.height].allSatisfy { $0.isFinite && abs($0) <= 1_000_000 }
            && r.size.width > 0 && r.size.height > 0
    }

    private static func validHost(_ host:String) -> Bool {
        host.contains(".") && host.utf8.count <= 253 &&
        host.split(separator:".",omittingEmptySubsequences:false).allSatisfy { part in
            (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
            part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
        }
    }

    static func mask(_ raw:String) -> String {
        guard raw.utf8.count <= 96, !raw.contains("@"), !raw.contains("://"),
              !raw.contains("/"), !raw.contains("\\"), !raw.contains(where:{ $0.isNumber }),
              raw.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) &&
                  $0.properties.generalCategory != .format }) else { return "" }
        return raw.trimmingCharacters(in:.whitespacesAndNewlines)
    }

    func id(_ index:Int) -> ID { ID(generation:generation,index:index) }
    func element(_ id:ID) -> Element? {
        guard id.generation == generation, elements.indices.contains(id.index) else { return nil }
        return elements[id.index]
    }

    /// A partial inventory cannot prove absence or uniqueness. Changed entries
    /// use the new IDs. Removed entries use the previous generation.
    func difference(from old:Self) -> Difference? {
        guard !windowOnly, !old.windowOnly, !partial, !old.partial, old.pid == pid, old.bundle == bundle,
              old.window.id == window.id, old.host == host, takenAt >= old.takenAt else { return nil }
        func index(_ items:[Element]) -> [Key:Int] {
            Dictionary(uniqueKeysWithValues:items.enumerated().map { (Key(source:$1.source,path:$1.path),$0) })
        }
        let before = index(old.elements), after = index(elements)
        let added = after.keys.filter { before[$0] == nil }.compactMap { after[$0] }.sorted().map(id)
        let removed = before.keys.filter { after[$0] == nil }.compactMap { before[$0] }.sorted().map(old.id)
        let changed = after.compactMap { key,i -> Int? in
            guard let j = before[key], old.elements[j] != elements[i] else { return nil }
            return i
        }.sorted().map(id)
        return Difference(added:added,removed:removed,changed:changed)
    }

    /// Untrusted data only. No titles, URL paths, values, coordinates or AX handles.
    func modelJSON() throws -> String {
        struct Row:Encodable {
            let id:Int, role:String, label:String, source:String, enabled:Bool, focused:Bool
        }
        struct Context:Encodable {
            let generation:UUID, partial:Bool, controls:[Row]
        }
        let controls = elements.enumerated().map { i,e in
            Row(id:i,role:e.role.rawValue,label:e.label,source:e.source.rawValue,enabled:e.enabled,focused:e.focused)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding:try encoder.encode(Context(generation:generation,partial:partial,controls:controls)),as:UTF8.self)
    }
}

extension ScreenSnapshot {
    static func requestsOverview(_ phrase:String) -> Bool {
        ["describe this window","describe my screen","describe the screen","describe this screen",
         "describe the current window","what controls are available"].contains(Command.normal(phrase))
    }

    /// Only speak our own vocabulary. Labels stay separate from instructions.
    var overview:(speech:String,detail:String) {
        let controls = elements.filter { $0.enabled && $0.source != .menu }
        let nouns:[(Role,String,String)] = [
            (.button,"button","buttons"),(.field,"text field","text fields"),(.link,"link","links"),
            (.checkbox,"checkbox","checkboxes"),(.slider,"slider","sliders"),(.tab,"tab","tabs"),
            (.popup,"pop-up","pop-ups"),(.menuButton,"menu button","menu buttons"),
            (.radio,"option","options"),(.scrollArea,"scroll area","scroll areas"),(.row,"row","rows")
        ]
        let descriptions = nouns.compactMap { role,one,many -> String? in
            let count = controls.filter { $0.role == role }.count
            return count == 0 ? nil : String(count) + " " + (count == 1 ? one : many)
        }
        let focus = controls.contains { $0.focused && $0.role == .field } ? "A text field has focus. " : ""
        let prefix = partial ? "I can see part of this window. " : ""
        let summary = descriptions.isEmpty ? "I couldn’t identify any enabled controls." :
            "I found " + descriptions.prefix(4).joined(separator:", ") + "."
        let speech = prefix + focus + summary
        let labels = controls.filter { !$0.label.isEmpty }.prefix(4).map { "“" + $0.label + "”" }
        let menus = elements.filter { $0.source == .menu && !$0.label.isEmpty }.prefix(6).map(\.label)
        var lines = [speech]
        if !labels.isEmpty { lines.append("Control labels  " + labels.joined(separator:", ")) }
        if !menus.isEmpty { lines.append("Menus  " + menus.joined(separator:", ")) }
        return (speech,lines.joined(separator:"\n\n"))
    }
}
