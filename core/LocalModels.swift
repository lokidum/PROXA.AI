import Foundation

/// One installed local model as the picker shows it.
struct LocalModel: Equatable {
    let name: String
    let sizeBytes: Int64
    let digest: String

    var sizeText: String { LocalModels.sizeText(sizeBytes) }
}

/// A model name with the digest the owner has checked it against.
struct PinnedModel: Equatable {
    let name: String
    /// Lower-case hex SHA-256 as Ollama reports it, without a prefix. Empty means not pinned yet.
    let digest: String
}

enum PinStatus: Equatable {
    case pinned
    /// Listed by name, but no digest has been recorded yet.
    case digestNotPinned
    /// Listed, and the installed digest differs from the recorded one.
    case digestChanged
    case notListed

    static var allMessages: [String] { [PinStatus.pinned, .digestNotPinned, .digestChanged, .notListed].map(\.message) }

    var warns: Bool { self != .pinned }

    var message: String {
        switch self {
        case .pinned: return "This model matches the pinned list."
        case .digestNotPinned: return "This model is on the pinned list, but its digest has not been pinned yet, so Proxa cannot tell whether it is the model you checked."
        case .digestChanged: return "This model's digest differs from the pinned one. It may have been replaced or updated since you checked it."
        case .notListed: return "This model is not on the pinned list. Proxa will still use it, but it has not been checked."
        }
    }
}

/// Pure parts of the local model picker: reading Ollama's tag list, filtering it and matching the pinned list.
/// Nothing here touches the network.
enum LocalModels {
    /// qwen3:8b by name only. Its digest is to be pinned on the owner's machine: run `ollama list` there
    /// and paste the digest. It is deliberately empty here and never guessed.
    static let pinned: [PinnedModel] = [PinnedModel(name: "qwen3:8b", digest: "")]

    /// Installed models from a tags response. Entries with `remote_host` or `remote_model`, and names the
    /// caller's check refuses (pass `OllamaPlanner.validName`, which rejects any name containing "cloud"),
    /// are dropped. Sorted by name; duplicates removed.
    static func parse(_ data: Data, isValidName: (String) -> Bool) -> [LocalModel] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        var found: [LocalModel] = []
        for entry in models {
            guard entry["remote_host"] == nil, entry["remote_model"] == nil,
                  let name = entry["name"] as? String, isValidName(name), !seen.contains(name) else { continue }
            if let model = entry["model"] as? String, !isValidName(model) { continue }
            let size = (entry["size"] as? NSNumber)?.int64Value ?? 0
            let digest = (entry["digest"] as? String) ?? ""
            seen.insert(name)
            found.append(LocalModel(name: name, sizeBytes: max(size, 0), digest: normalise(digest)))
        }
        return found.sorted { $0.name < $1.name }
    }

    static func normalise(_ digest: String) -> String {
        var text = digest.lowercased()
        if text.hasPrefix("sha256:") { text.removeFirst(7) }
        return text
    }

    static func status(_ model: LocalModel, in list: [PinnedModel] = pinned) -> PinStatus {
        guard let entry = list.first(where: { $0.name == model.name }) else { return .notListed }
        let recorded = normalise(entry.digest)
        if recorded.isEmpty { return .digestNotPinned }
        return recorded == model.digest ? .pinned : .digestChanged
    }

    /// For example 4.9 GB. Decimal units, as Ollama prints them.
    static func sizeText(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "size unknown" }
        let units: [(String, Double)] = [("GB", 1e9), ("MB", 1e6), ("KB", 1e3)]
        let value = Double(bytes)
        for (unit, scale) in units where value >= scale {
            let scaled = value / scale
            let tenths = Int((scaled * 10).rounded())
            return "\(tenths / 10).\(tenths % 10) \(unit)"
        }
        return "\(bytes) bytes"
    }
}
