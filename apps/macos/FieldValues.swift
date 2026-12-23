import AppKit
import CryptoKit

/// Whether the text fields of a window hold what they held when a card was shown. A press such as Send acts on what
/// is in them, and the card does not show it. Only one digest of all the values is kept, in memory, for as long as
/// the card and its step last, and only compared. No value is kept, shown, logged or sent.
enum FieldValues {
    static let nodeLimit = 600
    static let byteLimit = 1_000_000
    private static let roles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private static let secure: Set<String> = ["AXSecureTextField", "AXSecureTextArea"]

    /// Nil when any part of the window could not be read, or there is too much of it. A password field is counted
    /// and never read.
    static func digest<T: BrowserManual.Tree>(_ tree: T, window: T.Node) -> SHA256.Digest? {
        var hash = SHA256()
        var bytes = 0, seen = 0
        func add(_ text: String) -> Bool {
            let data = Data(text.utf8)
            bytes += data.count
            guard bytes <= byteLimit else { return false }
            // The length first, so two values can never run together into the same bytes as two others.
            hash.update(data: Data(String(data.count).utf8 + [58]))
            hash.update(data: data)
            return true
        }
        do {
            var queue = [(node: window, path: "0")]
            var next = 0
            while next < queue.count {
                let (node, path) = queue[next]
                next += 1
                seen += 1
                guard seen <= nodeLimit else { return nil }
                let role = try tree.text(node, "AXRole") ?? ""
                if roles.contains(role) {
                    let kind = try tree.text(node, "AXSubrole") ?? ""
                    guard add(path), add(role) else { return nil }
                    if secure.contains(kind) || secure.contains(role) {
                        guard add("secure") else { return nil }
                    } else {
                        let value = try tree.text(node, "AXValue")
                        guard add(value == nil ? "none" : "value"), add(value ?? "") else { return nil }
                    }
                    continue
                }
                let list = try tree.childrenCapped(node, limit: nodeLimit)
                guard !list.cut, queue.count + list.nodes.count <= nodeLimit else { return nil }
                for (index, child) in list.nodes.enumerated() { queue.append((child, path + "." + String(index))) }
            }
        } catch { return nil }
        return hash.finalize()
    }

    /// Off the main thread, for `budget` at most.
    static func read(pid: pid_t, window: AXUIElement, budget: Duration) async -> SHA256.Digest? {
        let worker = Task.detached(priority: .userInitiated) { () -> SHA256.Digest? in
            let tree = BrowserManual.LiveTree(pid: pid, deadline: .now.advanced(by: budget), timeout: 0.012)
            guard (try? tree.owned(window)) == true else { return nil }
            return digest(tree, window: window)
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    /// False when the fields were read for the card and now differ or cannot be read.
    static func same(_ card: SHA256.Digest?, _ now: SHA256.Digest?) -> Bool { card == nil || card == now }
}
