import Foundation

/// The one place the cloud planner may talk to. The host is a constant, not a setting.
enum CloudEndpoint {
    static let host = "api.anthropic.com"
    static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    /// The API version header the claude-api skill documents for raw HTTP.
    static let version = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    static func allowed(_ candidate: URL) -> Bool {
        candidate.scheme == "https" && candidate.host == host && (candidate.port == nil || candidate.port == 443) &&
            candidate.user == nil && candidate.password == nil && candidate.query == nil && candidate.fragment == nil &&
            candidate.path == "/v1/messages"
    }
}

/// Model ids are a setting, but only plain `claude-...` names are accepted.
enum CloudModels {
    /// Claude Opus 5.5, the default the claude-api skill documents.
    static let defaultID = "claude-opus-5-5"

    static func valid(_ id: String) -> Bool {
        guard (8...64).contains(id.utf8.count), id.hasPrefix("claude-"), !id.hasSuffix("-"), !id.contains("--") else { return false }
        return id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    /// `output_config.effort` is accepted by the current families only. Haiku 4.5 and older reject it.
    static func supportsEffort(_ id: String) -> Bool {
        ["claude-fable-5", "claude-mythos-5", "claude-opus-5", "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6",
         "claude-sonnet-5", "claude-sonnet-4-6", "claude-haiku-5"].contains { id.hasPrefix($0) }
    }

    /// Server-side refusal fallback (`fallbacks: "default"`) is documented for these ids only.
    static func supportsFallbacks(_ id: String) -> Bool {
        ["claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"].contains(id)
    }
}

/// Best effort removal of things that should not leave the Mac. It is applied to everything sent. It is a
/// pattern filter, not a guarantee: see docs/Security.md for what it misses.
enum CloudRedaction {
    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are constants in this file, so a failure here is a programming error caught by the check.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let uuid = re("[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")
    private static let userInfo = re(#"\b([a-z][a-z0-9+.\-]*://)[^/\s"'<>@]+@"#, .caseInsensitive)
    private static let query = re(#"(\b[a-z][a-z0-9+.\-]*://[^\s"'<>?#]*)[?#](?!\[query removed\])[^\s"'<>]*"#, .caseInsensitive)
    private static let bareQuery = re(#"(?<![\w@.:/\-])((?:[a-z0-9\-]+\.)+[a-z]{2,}(?::\d{1,5})?(?:/[^\s"'<>?#]*)?)[?#](?!\[query removed\])[^\s"'<>]+"#, .caseInsensitive)
    // Paths. A path that runs through /Users/<name>, ~, /Volumes, /var/folders or a Windows user folder keeps only
    // its last component. Folder names in the middle may contain spaces; the file name may not.
    private static let rooted = #"(?:file://)?(?:(?:/[A-Za-z0-9._\-]+)*?/Users/[^/\s"'<>]+|~|/Volumes/[^/\s"'<>]+(?: [^/\s"'<>]+){0,3}|(?:/private)?/var/folders/[^/\s"'<>]+)"#
    private static let pathFile = re(#"(?<![A-Za-z0-9_.\-/~])"# + rooted + #"(?:/[^/\s"'<>]+(?: [^/\s"'<>]+){0,3}){0,6}/([^/\s"'<>]+)"#)
    private static let pathBare = re(#"(?<![A-Za-z0-9_.\-/~])(?:file://)?(?:(?:/[A-Za-z0-9._\-]+)*?/Users/[^/\s"'<>]+)/?(?=[\s"'<>]|$)"#)
    private static let windowsPath = re(#"\b[A-Za-z]:\\Users\\[^\\\s"'<>]+\\(?:[^\\\s"'<>]*\\)*([^\\\s"'<>]+)"#)
    private static let email = re(#"[\p{L}\p{N}._%+\-]+@[\p{L}\p{N}\-]+(?:\.[\p{L}\p{N}\-]+)*\.\p{L}{2,}"#)
    private static let assignment = re(#"\b((?:token|key|secret|apikey|api[_\-]key|access[_\-]token|auth)\s*=\s*)(?!\[key removed\])("[^"]*"|'[^']*'|\S+)"#, .caseInsensitive)
    private static let passwordAssignment = re(#"\b((?:password|passwd|pwd|passcode|pin)\s*[:=]\s*)(?!\[key removed\])("[^"]*"|'[^']*'|\S+)"#, .caseInsensitive)
    private static let passwordSpoken = re(#"\b((?:pw|pwd|pass|password|passcode)\s+)(?=\S*\d)(?=\S*[A-Za-z])(?!\[key removed\])\S+"#, .caseInsensitive)
    private static let tokens: [NSRegularExpression] = [
        re(#"\bsk-ant-[A-Za-z0-9_\-]{6,}"#),
        re(#"\b(?:sk|pk|rk)-[A-Za-z0-9_\-]{12,}"#),
        re(#"\b(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{6,}"#),
        re(#"\bgh[pousr]_[A-Za-z0-9]{10,}"#),
        re(#"\bgithub_pat_[A-Za-z0-9_]{10,}"#),
        re(#"\bglpat-[A-Za-z0-9_\-]{10,}"#),
        re(#"\bnpm_[A-Za-z0-9]{20,}"#),
        re(#"\bxox[a-z]-[A-Za-z0-9\-]{6,}"#),
        re(#"\b(?:AKIA|ASIA|AGPA|AIDA|AROA)[0-9A-Z]{12,}\b"#),
        re(#"\bAIza[0-9A-Za-z_\-]{30,}"#),
        re(#"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]*"#),
        re(#"\bbearer\s+[A-Za-z0-9._~+/=\-]{16,}"#, .caseInsensitive),
        re(#"\b[0-9a-fA-F]{32,}\b"#)
    ]
    private static let generic = re(#"\b[A-Za-z0-9_\-]{24,}\b"#)
    private static let mac = re(#"(?<![\w:\-])[0-9A-Fa-f]{2}(?:[:\-][0-9A-Fa-f]{2}){5}(?![\w:\-])"#)
    private static let ipv6: [NSRegularExpression] = [
        re(#"(?<![\w:])(?:(?:[0-9A-Fa-f]{1,4}:){1,7}|:):[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){0,6}(?:%[A-Za-z0-9]+)?(?![\w:])"#),
        re(#"(?<![\w:])(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}(?:%[A-Za-z0-9]+)?(?![\w:])"#)
    ]
    private static let ipv4 = re(#"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?(?![\w]|\.\d)"#)
    private static let number = re(#"(?<![\w.])\+?\(?\d[\d \t().\-]{4,}\d(?![\w])"#)

    private static func replace(_ expression: NSRegularExpression, in text: String, _ transform: (String) -> String?) -> String {
        let whole = NSRange(text.startIndex..., in: text)
        var out = ""
        var cursor = text.startIndex
        for match in expression.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            out += text[cursor..<range.lowerBound]
            let hit = String(text[range])
            out += transform(hit) ?? hit
            cursor = range.upperBound
        }
        out += text[cursor...]
        return out
    }

    private static func template(_ expression: NSRegularExpression, in text: String, _ template: String) -> String {
        expression.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func dateLike(_ hit: String) -> Bool {
        hit.range(of: #"^\d{4}-\d{1,2}-\d{1,2}$"#, options: .regularExpression) != nil ||
            hit.range(of: #"^\d{1,2}[./-]\d{1,2}[./-]\d{2,4}$"#, options: .regularExpression) != nil
    }

    private static func decimalLike(_ hit: String) -> Bool {
        hit.range(of: #"^\d+\.\d+$"#, options: .regularExpression) != nil
    }

    /// What a spaced or hyphenated run of digits looks like to a person reading it.
    private static func numberLabel(_ hit: String) -> String? {
        let digits = hit.filter(\.isNumber).count
        guard !dateLike(hit), !decimalLike(hit) else { return nil }
        if digits >= 13 { return "[long number removed]" }
        // Digits of any script are read as their value, so full width and Arabic-Indic numbers are judged the same.
        let compact = (hit.hasPrefix("+") ? "+" : "") + hit.compactMap { $0.wholeNumberValue.map(String.init) }.joined()
        if digits >= 8 {
            let phoneLike = compact.hasPrefix("+") || hit.hasPrefix("(") || compact.hasPrefix("0") ||
                compact.hasPrefix("13") || compact.hasPrefix("18")
            return phoneLike ? "[phone removed]" : "[number removed]"
        }
        // Six or seven digits in short groups: 13 12 34, 123 456, 12-34-56.
        let separated = hit.contains(where: { $0 == " " || $0 == "-" || $0 == "." })
        guard digits >= 6, separated else { return nil }
        let groups = hit.split(whereSeparator: { !$0.isNumber })
        guard groups.count >= 2, groups.allSatisfy({ (2...4).contains($0.count) }) else { return nil }
        return compact.hasPrefix("13") || compact.hasPrefix("18") ? "[phone removed]" : "[number removed]"
    }

    /// `keep` is the one UUID that stays: the snapshot's own generation, which the strict decoder needs back.
    /// Every other UUID is treated as a key. Only that exact string, standing alone, is kept.
    static func redact(_ input: String, keep: String? = nil) -> String {
        var kept: [String] = []
        var text = String(String.UnicodeScalarView(input.unicodeScalars.map { (0xE000...0xE001).contains($0.value) ? " " : $0 }))
        if let keep, !keep.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: keep)
            let exact = re("(?<![A-Za-z0-9_\\-])" + escaped + "(?![A-Za-z0-9_\\-])")
            text = replace(exact, in: text) { hit in kept.append(hit); return "\u{E000}\(kept.count - 1)\u{E001}" }
        }
        text = template(userInfo, in: text, "$1")
        text = template(query, in: text, "$1?[query removed]")
        text = template(bareQuery, in: text, "$1?[query removed]")
        text = template(windowsPath, in: text, "$1")
        text = template(pathFile, in: text, "$1")
        text = template(pathBare, in: text, "[home folder]")
        text = template(email, in: text, "[email removed]")
        text = template(uuid, in: text, "[key removed]")
        text = template(assignment, in: text, "$1[key removed]")
        text = template(passwordAssignment, in: text, "$1[key removed]")
        text = template(passwordSpoken, in: text, "$1[key removed]")
        for expression in tokens { text = template(expression, in: text, "[key removed]") }
        text = replace(generic, in: text) { hit in
            hit.contains(where: \.isNumber) && hit.contains(where: \.isLetter) ? "[key removed]" : nil
        }
        text = template(mac, in: text, "[address removed]")
        for expression in ipv6 { text = template(expression, in: text, "[address removed]") }
        text = template(ipv4, in: text, "[address removed]")
        text = replace(number, in: text) { numberLabel($0) }
        for (index, original) in kept.enumerated() {
            text = text.replacingOccurrences(of: "\u{E000}\(index)\u{E001}", with: original)
        }
        return text
    }
}

/// Exactly what a request will send, in plain words, for the person to read before clicking Send.
struct CloudPreview: Equatable, Sendable {
    let model: String
    let goal: String
    /// Every control in the snapshot sent, and the labels among them that are not empty, in order.
    let controlCount: Int
    let controlLabels: [String]
    let historyLines: [String]
    let referenceLines: Int
    /// A fixed note added by the repair step after a rejected reply, if any.
    let note: String?
    /// Bytes of fixed instructions that every request carries.
    let fixedBytes: Int
    /// Bytes of the whole request body.
    let totalBytes: Int
    let limit: Int
    /// The redacted text of the user message, character for character.
    let sentText: String

    var lines: [String] {
        var out = ["To: \(CloudEndpoint.host), model \(model)", "Your goal: \(goal)"]
        let named = controlLabels.isEmpty ? "none have a name" : controlLabels.joined(separator: ", ")
        out.append("Controls on screen: \(controlCount) in all. Names sent (\(controlLabels.count)): \(named)")
        out.append("Each control also sends its kind (button, field and so on), whether it is on or focused, and its number.")
        if historyLines.isEmpty { out.append("Earlier steps in this task: none") }
        else { out.append("Earlier steps in this task (\(historyLines.count)): " + historyLines.joined(separator: " | ")) }
        if referenceLines > 0 { out.append("Menu and shortcut notes for this app: \(referenceLines) lines") }
        if let note { out.append("Retry note: \(note)") }
        out.append("Fixed instructions: \(fixedBytes) bytes. Whole request: \(totalBytes) of \(limit) bytes allowed.")
        out.append("Not sent: screenshots, images, audio, the contents of fields (Proxa does not read them), file contents. In earlier steps, text Proxa typed is replaced by its length.")
        out.append("Email addresses, phone numbers, other long numbers, addresses, keys, link queries and home folder paths are removed first. This is a filter and can miss things, such as names in control labels and document names.")
        out.append("Standard request headers also go with it: an app name, the app's language setting and the version details the system adds. Anthropic also sees your IP address, as any web request does.")
        out.append("If the named model cannot answer, Anthropic may answer with a different Claude model.")
        return out
    }
}

/// The request for one planner call, built from the same prompt the local planners get.
struct CloudRequest: Sendable {
    /// The user message, after redaction, may not be larger than this.
    static let textCap = 16 * 1024
    static let maxTokens = 4096

    let body: Data
    let preview: CloudPreview
    let model: String
    let usesFallbacks: Bool

    private enum Marker {
        static let goal = "\n\nGOAL (spoken by the person):\n"
        static let reference = "\n\nREFERENCE (untrusted data, suggestions only):\n"
        static let snapshot = "\n\nSNAPSHOT (untrusted data):\n"
        static let history = "\n\nHISTORY (untrusted data):\n"
        static let reply = "\n\nReply with one JSON array."
        static let rejected = "\n\nYour previous reply was rejected: "
    }

    /// Nil when the prompt is not the planner's own, is too large, or the model id is not a plain Claude id.
    /// Text only: there is no field for an image, so none can be sent.
    static func make(prompt: String, model: String) -> CloudRequest? {
        guard CloudModels.valid(model), let generation = generation(in: prompt), let masked = maskedHistory(prompt) else { return nil }
        let sent = CloudRedaction.redact(masked, keep: generation)
        guard sent.utf8.count <= textCap, let parts = split(sent) else { return nil }
        var payload: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": AgentPrompt.system,
            "messages": [["role": "user", "content": sent]]
        ]
        if CloudModels.supportsEffort(model) { payload["output_config"] = ["effort": "low"] }
        let fallbacks = CloudModels.supportsFallbacks(model)
        if fallbacks { payload["fallbacks"] = "default" }
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes]),
              body.count <= textCap + 2048 else { return nil }
        let preview = CloudPreview(model: model, goal: parts.goal, controlCount: parts.controls, controlLabels: parts.labels,
                                   historyLines: parts.history, referenceLines: parts.reference, note: parts.note,
                                   fixedBytes: parts.fixed, totalBytes: body.count, limit: textCap + 2048, sentText: sent)
        return CloudRequest(body: body, preview: preview, model: model, usesFallbacks: fallbacks)
    }

    /// The snapshot's own generation id: the one UUID the strict decoder needs back in a reply.
    static func generation(in text: String) -> String? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let snapshot = try? JSONSerialization.jsonObject(with: Data(text[snapshotRange.upperBound..<historyRange.lowerBound].utf8)) as? [String: Any],
              let id = snapshot["generation"] as? String, UUID(uuidString: id) != nil else { return nil }
        return id
    }

    /// Steps whose quoted argument is text, not a control name.
    private static let textOps: Set<String> = ["type", "findInApp", "findFile", "searchWeb", "findOnPage", "openFile", "openURL"]
    private static let quoted = try! NSRegularExpression(pattern: "“([^”]*)”")

    private static func swap(_ text: String, last: Bool, _ wording: (Int) -> String) -> String {
        let all = quoted.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let hits = last ? Array(all.suffix(1)) : all
        var out = text
        for match in hits.reversed() {
            guard let whole = Range(match.range, in: out), let inner = Range(match.range(at: 1), in: out) else { continue }
            out.replaceSubrange(whole, with: wording(out[inner].count))
        }
        return out
    }

    /// History lines can carry text Proxa typed for the person. The text is replaced by its length before anything else.
    static func maskedStep(_ step: String) -> String {
        guard let op = step.split(separator: " ").first.map(String.init), textOps.contains(op) else { return step }
        return swap(step, last: true) { op == "type" ? "typed \($0) characters" : "\($0) characters of text" }
    }

    static func maskedOutcome(_ outcome: String, step: String) -> String {
        guard let op = step.split(separator: " ").first.map(String.init), textOps.contains(op) else { return outcome }
        return swap(outcome, last: false) { "\($0) characters" }
    }

    /// The prompt with its HISTORY rows masked. Nil when the prompt is not the planner's own.
    static func maskedHistory(_ text: String) -> String? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let replyRange = text.range(of: Marker.reply, range: historyRange.upperBound..<text.endIndex),
              let rows = try? JSONSerialization.jsonObject(with: Data(text[historyRange.upperBound..<replyRange.lowerBound].utf8)) as? [[String: String]]
        else { return nil }
        let masked = rows.map { row -> [String: String] in
            let step = row["step"] ?? ""
            return ["step": maskedStep(step), "outcome": maskedOutcome(row["outcome"] ?? "", step: step)]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: masked, options: [.sortedKeys, .withoutEscapingSlashes]),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return String(text[..<historyRange.upperBound]) + json + String(text[replyRange.lowerBound...])
    }

    private struct Parts {
        let goal: String, labels: [String], history: [String], note: String?
        let controls: Int, reference: Int, fixed: Int
    }

    private static func split(_ text: String) -> Parts? {
        guard let goalRange = text.range(of: Marker.goal),
              let snapshotRange = text.range(of: Marker.snapshot, range: goalRange.upperBound..<text.endIndex),
              let historyRange = text.range(of: Marker.history, range: snapshotRange.upperBound..<text.endIndex),
              let replyRange = text.range(of: Marker.reply, range: historyRange.upperBound..<text.endIndex) else { return nil }
        var goalEnd = snapshotRange.lowerBound
        var reference = 0
        if let notes = text.range(of: Marker.reference, range: goalRange.upperBound..<snapshotRange.lowerBound) {
            goalEnd = notes.lowerBound
            reference = text[notes.upperBound..<snapshotRange.lowerBound].split(separator: "\n").count
        }
        let goal = String(text[goalRange.upperBound..<goalEnd])
        let snapshotText = text[snapshotRange.upperBound..<historyRange.lowerBound]
        let historyText = text[historyRange.upperBound..<replyRange.lowerBound]
        guard let snapshot = try? JSONSerialization.jsonObject(with: Data(snapshotText.utf8)) as? [String: Any],
              let controls = snapshot["controls"] as? [[String: Any]],
              let rows = try? JSONSerialization.jsonObject(with: Data(historyText.utf8)) as? [[String: String]] else { return nil }
        let labels = controls.compactMap { $0["label"] as? String }.filter { !$0.isEmpty }
        let history = rows.map { (($0["step"] ?? "") + " -> " + ($0["outcome"] ?? "")) }
        var note: String?
        let tail = text[replyRange.upperBound...]
        if let rejected = tail.range(of: Marker.rejected) {
            note = String(tail[rejected.upperBound...].prefix(160)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let fixed = text[..<goalRange.lowerBound].utf8.count + AgentPrompt.system.utf8.count
        return Parts(goal: goal, labels: labels, history: history, note: note, controls: controls.count, reference: reference, fixed: fixed)
    }
}

struct CloudReply: Equatable, Sendable {
    let text: String
    let inputTokens: Int
    let outputTokens: Int
}

/// Reads a Messages API response. The text still goes through the same `AgentPlan` parser and strict decoder as
/// a local planner's, so this only finds the text. Nothing from the body is kept, logged or echoed.
enum CloudResponse {
    static let limit = 64 * 1024
    enum Failure: Error, Equatable { case unavailable, refused }

    static func parse(_ data: Data) throws -> CloudReply {
        guard data.count <= limit,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "message", object["role"] as? String == "assistant",
              let stop = object["stop_reason"] as? String else { throw Failure.unavailable }
        if stop == "refusal" { throw Failure.refused }
        guard stop == "end_turn", let blocks = object["content"] as? [[String: Any]] else { throw Failure.unavailable }
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw Failure.unavailable }
        let usage = object["usage"] as? [String: Any]
        func count(_ key: String) -> Int { min(max(usage?[key] as? Int ?? 0, 0), 100_000_000) }
        return CloudReply(text: text, inputTokens: count("input_tokens"), outputTokens: count("output_tokens"))
    }
}

/// What a saved key must look like before it is used in a header. Stops header injection and obvious paste errors.
enum CloudKeyShape {
    static func valid(_ key: String) -> Bool {
        (20...512).contains(key.utf8.count) && key.utf8.allSatisfy { (33...126).contains($0) }
    }
}
