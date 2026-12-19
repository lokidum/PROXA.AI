import Foundation

@main struct BrowserManualCheck {
    private final class Fixture: BrowserManual.Tree {
        var roles = [0:"AXWindow", 1:"AXToolbar", 2:"AXWebArea", 3:"AXGroup", 4:"AXStaticText", 5:"AXTextField",
                     6:"AXGroup", 7:"AXWebArea", 8:"AXStaticText", 9:"AXStaticText", 10:"AXStaticText",
                     11:"AXStaticText", 12:"AXStaticText", 13:"AXStaticText", 14:"AXGroup", 15:"AXStaticText"]
        var links = [0:[1,2], 1:[8], 2:[3,5,6,7,9,10,11,12,13,14,15], 3:[4], 5:[8], 6:[8], 7:[8], 14:[8]]
        var active = 2
        var title = "Practice"
        var url = "https://Guide.Example/tutorial?key=secret#fragment"
        var secondURL: String?
        var reads = 0
        var privateMode = false
        var changedWindow = false
        var values = [Int]()

        func focused() -> (window: Int, focus: Int) {
            reads += 1
            return (changedWindow && reads > 1 ? 99 : 0, active)
        }
        func text(_ node: Int, _ key: String) -> String? {
            switch key {
            case "AXRole": roles[node]
            case "AXTitle": title
            case "AXSubrole": node == 0 ? "AXStandardWindow" : node == 11 ? "AXSecureTextField" : nil
            case "AXDOMTag": node == 14 ? "form" : nil
            case "AXURL": reads > 1 ? secondURL ?? url : url
            case "AXValue": value(node)
            default: nil
            }
        }
        func value(_ node: Int) -> String {
            values.append(node)
            return node == 4 ? "Open the piano roll." : node == 9 ? "Adjust the notes." : "private"
        }
        func flag(_ node: Int, _ key: String) -> Bool {
            (key == "AXEditable" && node == 6) || (key == "AXHidden" && node == 12) ||
                (key == "AXPrivateBrowsing" && privateMode)
        }
        func parent(_ node: Int) -> Int? { node == 4 ? 3 : 2 }
        func children(_ node: Int, limit: Int) throws -> [Int] {
            let result = links[node] ?? []
            guard result.count <= limit else { throw BrowserManual.Failure.rejected }
            return result
        }
        func frame(_ node: Int) -> CGRect? { CGRect(x: node == 10 ? 500 : node == 15 ? 354 : 5, y: 5, width: 350, height: 250) }
        func writable(_ node: Int) -> Bool { node == 13 }
    }

    static func main() async throws {
        let example = Fixture()
        example.active = 4
        let result = try BrowserManual.collect(example)
        precondition(result?.name == "guide.example · Open the piano roll." && example.reads == 2)
        precondition(example.values == [4,9])
        precondition(result?.reference.passages.map(\.text) == ["Open the piano roll.", "Adjust the notes."])
        precondition(BrowserManual.requirement(for: "com.apple.Safari") != nil)
        precondition(BrowserManual.requirement(for: "com.google.Chrome") != nil)
        precondition(BrowserManual.requirement(for: "com.google.Chrome.fake") == nil)
        for raw in ["file:///tmp/a", "http://guide.example", "https://user:pass@guide.example",
                    "https://127.0.0.1", "https://localhost", "javascript:x", "https://bad..example"] {
            precondition(BrowserManual.host(raw) == nil)
        }
        func reject(_ mutate: (Fixture) -> Void) {
            let tree = Fixture()
            mutate(tree)
            let response = try? BrowserManual.collect(tree)
            precondition(response == nil)
        }
        reject { $0.active = 5 }
        reject { $0.active = 7 }
        reject { $0.active = 1 }
        reject { $0.active = 6 }
        reject { $0.privateMode = true }
        reject { $0.title = "New Incognito window" }
        reject { $0.title = "Private Browsing" }
        reject { $0.links[0] = [1,2,7] }
        reject { $0.links[0] = [1] }
        reject { $0.links[2] = Array(repeating: 3, count: 641) }
        reject { $0.secondURL = "https://guide.example/other" }
        reject { $0.changedWindow = true }
        reject { $0.links[3] = [3] }
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try BrowserManual.collect(Fixture()); fatalError("Cancellation ignored") }
            catch is CancellationError {}
        }
        try await cancelled.value
        print("Offline browser guide checks passed for focus, privacy, scope, bounds and cancellation")
    }
}
