import Foundation

enum EditorApp: String, Sendable, CaseIterable {
    case capcut = "CapCut"
    case premiere = "Premiere Pro"
    case resolve = "DaVinci Resolve"
    case finalCut = "Final Cut Pro"
    case iMovie = "iMovie"

    private var names: [String] {
        switch self {
        case .capcut: ["capcut", "cap cut"]
        case .premiere: ["adobe premiere pro", "adobe premiere", "premiere pro", "premiere"]
        case .resolve: ["davinci resolve studio", "davinci resolve", "da vinci resolve", "resolve"]
        case .finalCut: ["final cut pro", "final cut"]
        case .iMovie: ["imovie", "i movie"]
        }
    }

    static func named(_ name: String) -> Self? {
        let key = name.lowercased()
        if key.range(of: #"^adobe premiere pro [0-9]{4}$"#, options: .regularExpression) != nil { return .premiere }
        return allCases.first { $0.names.contains(key) }
    }

    func matches(bundle: String) -> Bool {
        let id = bundle.lowercased()
        switch self {
        case .capcut: return id == "com.lemon.lvoverseas"
        case .premiere:
            return id.range(of: #"^com\.adobe\.premierepro(\.[0-9]{1,3})?$"#, options: .regularExpression) != nil
        case .resolve: return ["com.blackmagic-design.davinciresolve", "com.blackmagic-design.davinciresolvestudio"].contains(id)
        case .finalCut: return id == "com.apple.finalcut"
        case .iMovie: return id == "com.apple.imovieapp"
        }
    }

    static func lessonSuffix(_ key: String) -> (app: Self, exercise: String)? {
        for word in [" in ", " with ", " using "] {
            guard let range = key.range(of: word, options: .backwards),
                  let app = named(String(key[range.upperBound...])) else { continue }
            return (app, String(key[..<range.lowerBound]))
        }
        return nil
    }

    enum Request: Equatable {
        case choose
        case open(EditorApp)
    }

    static func request(_ text: String) -> Request? {
        let key = Command.normal(text)
        if ["open video editor", "open my video editor", "edit video", "edit a video", "edit my video",
            "edit a clip", "video editors", "show video editors"].contains(key) { return .choose }
        for prefix in ["open ", "launch ", "edit in ", "edit video in ", "edit a video in ", "edit my video in "] where key.hasPrefix(prefix) {
            let app = String(key.dropFirst(prefix.count))
            // Never drop an explicitly requested version and launch another.
            if let item = allCases.first(where: { $0.names.contains(app) }) { return .open(item) }
        }
        return nil
    }
}
