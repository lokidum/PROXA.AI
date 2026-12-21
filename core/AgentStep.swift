import Foundation

/// One untrusted proposal, encoded as [generation, operation, ...arguments].
/// Decoding establishes shape only. A fresh snapshot, policy and authority are
/// still required before acting. No coordinate or executable operation exists.
struct AgentStep: Codable, Equatable, Sendable {
    enum Op: String, Codable, CaseIterable, Sendable {
        case open, quit, hide, switchTo, listApps
        case moveWindow, resizeWindow, minimise, zoomWindow, fullScreen, closeWindow, nextWindow, chooseWindow
        case desktop, missionControl, moveToDisplay
        case press, doublePress, secondaryPress, hover, drag, point
        case menu, scroll, zoom, pageZoom
        case key, type, select, clear, choose
        case selectObject, moveObject, resizeObject, nudge
        case findInApp, findFile, openFile, revealInFinder, searchWeb, openURL, openResult, readPage, findOnPage
        case read, describeScreen, readSelection
        case lookupManual, recallRoutine
        case ask, wait, undo, done
    }

    /// Operations that move the front app, window or desktop on purpose. After
    /// one of these is verified the screen the loop was bound to is gone, by
    /// design, and the loop may bind to the new one. No other change qualifies.
    var changesFront: Bool {
        switch op {
        case .open, .switchTo, .nextWindow, .chooseWindow, .desktop: return true
        default: return false
        }
    }

    enum Argument: Equatable, Sendable {
        case element(Int), number(Int), word(String), text(String), list([String])
    }

    let generation: UUID
    let op: Op
    let arguments: [Argument]

    var target: Int? {
        if case .element(let index) = arguments.first { return index }
        return nil
    }
    var destination: Int? {
        if op == .drag, case .element(let index) = arguments[1] { return index }
        return nil
    }
    var text: String? {
        for case .text(let value) in arguments { return value }
        return nil
    }
    var path: [String] {
        if op == .menu, case .list(let labels) = arguments.first { return labels }
        return []
    }

    private enum Failure: Error { case invalid }

    /// The wire boundary accepts only UTF-8 tuples, integers and string lists.
    /// Foundation may otherwise accept trailing commas or round a JSON decimal
    /// to an integer. Check the bounded lexical surface before allocating a tree.
    static func decode(_ data: Data) throws -> AgentStep {
        guard (1...16_384).contains(data.count) else { throw Failure.invalid }
        var quoted = false, escaped = false
        var depth = 0
        var last: UInt8?
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
                continue
            }
            switch byte {
            case 9, 10, 13, 32: continue
            case 34: quoted = true
            case 91:
                depth += 1
                guard depth <= 2 else { throw Failure.invalid }
            case 93:
                guard last != 44, depth > 0 else { throw Failure.invalid }
                depth -= 1
            case 44, 45, 48...57: break
            default: throw Failure.invalid
            }
            last = byte
        }
        guard !quoted, depth == 0 else { throw Failure.invalid }
        return try JSONDecoder().decode(Self.self, from:data)
    }

    init(from decoder: Decoder) throws {
        var tuple = try decoder.unkeyedContainer()
        guard let count = tuple.count, (2...6).contains(count) else { throw Failure.invalid }
        let rawID = try tuple.decode(String.self)
        guard rawID.utf8.count == 36, let id = UUID(uuidString:rawID),
              id.uuidString == rawID.uppercased() else { throw Failure.invalid }
        generation = id
        op = try tuple.decode(Op.self)
        var args = [Argument]()

        func nextIsInteger() -> Bool {
            var probe = tuple
            return (try? probe.decode(Int.self)) != nil
        }
        func integer(_ range:ClosedRange<Int>, element:Bool = false) throws -> Int {
            let value = try tuple.decode(Int.self)
            guard range.contains(value) else { throw Failure.invalid }
            args.append(element ? .element(value) : .number(value))
            return value
        }
        func index() throws { _ = try integer(0...149,element:true) }
        func word(_ values:[String]) throws -> String {
            let value = try tuple.decode(String.self)
            guard values.contains(value) else { throw Failure.invalid }
            args.append(.word(value))
            return value
        }
        func string(_ limit:Int, literal:Bool = false) throws -> String {
            let value = try tuple.decode(String.self)
            guard Self.valid(value,limit:limit,literal:literal) else { throw Failure.invalid }
            args.append(.text(value))
            return value
        }
        func list(_ range:ClosedRange<Int>, limit:Int, unique:Bool) throws {
            var nested = try tuple.nestedUnkeyedContainer()
            guard let size = nested.count, range.contains(size) else { throw Failure.invalid }
            var labels = [String]()
            while !nested.isAtEnd {
                let label = try nested.decode(String.self)
                guard Self.valid(label,limit:limit,literal:false),
                      !unique || !labels.contains(where:{ $0.lowercased() == label.lowercased() })
                else { throw Failure.invalid }
                labels.append(label)
            }
            args.append(.list(labels))
        }

        let directions = ["up","down","left","right"]
        switch op {
        case .listApps, .minimise, .zoomWindow, .closeWindow, .nextWindow,
             .missionControl, .pageZoom, .revealInFinder, .readPage, .describeScreen, .readSelection, .undo:
            break
        case .fullScreen:
            // Entering takes no argument. "exit" leaves full screen.
            if !tuple.isAtEnd { _ = try word(["exit"]) }
        case .open, .quit, .hide, .switchTo:
            let app = try string(128)
            guard !app.contains(where:{ "/\\:".contains($0) }), app != ".", app != ".." else { throw Failure.invalid }
        case .moveWindow:
            if try word(["left","right","top","bottom","centre","display"]) == "display" { _ = try integer(1...32) }
        case .resizeWindow:
            if try word(["half","third","full","size"]) == "size" {
                _ = try integer(1...16_384)
                _ = try integer(1...16_384)
            }
        case .chooseWindow: _ = try integer(1...150)
        case .moveToDisplay: _ = try integer(1...32)
        case .desktop:
            if nextIsInteger() { _ = try integer(1...32) } else { _ = try word(["next","previous"]) }
        case .press, .doublePress, .secondaryPress, .hover, .point, .clear, .selectObject, .read:
            try index()
        case .drag:
            try index()
            if count == 4 {
                try index()
                guard args[0] != args[1] else { throw Failure.invalid }
            } else {
                _ = try word(["offset"])
                let dx = try integer(-4096...4096)
                let dy = try integer(-4096...4096)
                guard dx != 0 || dy != 0 else { throw Failure.invalid }
            }
        case .menu: try list(2...6,limit:96,unique:false)
        case .scroll:
            // No control id means the one scroll area the snapshot names. The
            // parser binds it to a real id before anything else sees the step.
            if nextIsInteger() { try index() }
            _ = try word(directions)
            if nextIsInteger() { _ = try integer(1...4096) } else { _ = try word(["top","bottom","line","page"]) }
        case .zoom: _ = try word(["in","out","actual","fit"])
        case .key:
            guard Shortcut.parse(try string(64)) != nil else { throw Failure.invalid }
        case .type:
            try index()
            _ = try string(1000,literal:true)
        case .select:
            try index()
            if count == 4 { _ = try word(["all"]) }
            else {
                let start = try integer(0...999_999)
                _ = try integer(1...(1_000_000-start))
            }
        case .choose:
            try index()
            _ = try string(96)
        case .moveObject, .resizeObject, .nudge:
            try index()
            _ = try word(directions)
            _ = try integer(1...4096)
        case .findInApp, .findFile, .searchWeb, .findOnPage: _ = try string(512)
        case .openFile:
            let path = try string(1024)
            guard path.first == "/", path.count > 1, !path.contains("\\"),
                  path.dropFirst().split(separator:"/",omittingEmptySubsequences:false)
                    .allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw Failure.invalid }
        case .openURL:
            let url = try string(2048)
            guard Self.validURL(url) else { throw Failure.invalid }
        case .openResult:
            if nextIsInteger() { _ = try integer(1...150) } else { _ = try string(256) }
        case .lookupManual:
            _ = try string(128)
            _ = try string(512)
        case .recallRoutine: _ = try string(128)
        case .ask:
            _ = try string(512)
            if !tuple.isAtEnd { try list(2...8,limit:128,unique:true) }
        case .wait:
            if nextIsInteger() { try index() } else { _ = try string(96) }
            _ = try integer(1...60)
        case .done: _ = try string(1000)
        }
        guard tuple.isAtEnd else { throw Failure.invalid }
        arguments = args
    }

    /// A key step carrying this shortcut text, if it decodes. For tests and risk checks.
    static func decodes(_ shortcut:String,generation:UUID) -> AgentStep? {
        guard let data = try? JSONSerialization.data(withJSONObject:[generation.uuidString,"key",shortcut]) else { return nil }
        return try? decode(data)
    }

    private static func valid(_ value:String,limit:Int,literal:Bool) -> Bool {
        guard value.utf16.count <= limit,
              value.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
              !value.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint }) else { return false }
        let trimmed = value.trimmingCharacters(in:.whitespacesAndNewlines)
        return !trimmed.isEmpty && (literal || value == trimmed)
    }

    private static func validURL(_ raw:String) -> Bool {
        guard !raw.contains("\\"), !raw.contains(where:\.isWhitespace),
              let parts = URLComponents(string:raw,encodingInvalidCharacters:false),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == (scheme == "https" ? 443 : 80), let host = parts.host, host.contains("."),
              let suffix = host.split(separator:".").last, suffix.first?.isLetter == true,
              !["localhost","local","internal"].contains(suffix.lowercased()),
              !suffix.lowercased().hasPrefix("0x"), host.utf8.count <= 253, !host.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        return host.split(separator:".",omittingEmptySubsequences:false).allSatisfy {
            (1...63).contains($0.utf8.count) && $0.first != "-" && $0.last != "-" &&
            $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    func encode(to encoder:Encoder) throws {
        var tuple = encoder.unkeyedContainer()
        try tuple.encode(generation)
        try tuple.encode(op)
        for argument in arguments {
            switch argument {
            case .element(let n), .number(let n): try tuple.encode(n)
            case .word(let s), .text(let s): try tuple.encode(s)
            case .list(let values): try tuple.encode(values)
            }
        }
    }
}
