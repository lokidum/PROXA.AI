import Foundation

/// The model picker's pure parts against the real `OllamaPlanner.validName`, with no network. A cloud model,
/// a remote tag and an odd name must never be listed, and the shipped pinned list must hold qwen3:8b with no digest.
@main struct ModelPickerCheck {
    nonisolated(unsafe) static var failures: [String] = []
    static func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }

    static func main() {
        let json = """
        {"models":[
        {"name":"qwen3:8b","model":"qwen3:8b","size":5225388164,"digest":"AA"},
        {"name":"kimi-k2:1t-cloud","model":"kimi-k2:1t-cloud","size":1,"digest":"bb"},
        {"name":"Cloud-thing:1","model":"Cloud-thing:1","size":1,"digest":"cc"},
        {"name":"far:7b","model":"far:7b","size":1,"digest":"dd","remote_host":"https://x.example"},
        {"name":"far2:7b","model":"far2:7b","size":1,"digest":"ee","remote_model":"far2"},
        {"name":"-flag","size":1,"digest":"ff"},
        {"name":"has space","size":1,"digest":"gg"},
        {"name":"mistral:7b","model":"mistral:7b","size":4113301824,"digest":"sha256:11"}
        ]}
        """
        let models = LocalModels.parse(Data(json.utf8), isValidName: OllamaPlanner.validName)
        expect(models.map(\.name) == ["mistral:7b", "qwen3:8b"], "only valid local models are listed: \(models.map(\.name))")
        expect(models.allSatisfy { OllamaPlanner.validName($0.name) }, "every listed name passes validName")
        expect(LocalModels.pinned.first?.name == OllamaPlanner.fallback, "the pinned list starts with the planner's default model")
        expect(LocalModels.pinned.allSatisfy { $0.digest.isEmpty }, "no digest is shipped")
        if let qwen = models.first(where: { $0.name == "qwen3:8b" }) {
            expect(LocalModels.status(qwen) == .digestNotPinned, "the default warns until the owner pins its digest")
        } else { expect(false, "qwen3:8b listed") }
        guard failures.isEmpty else { for line in failures { FileHandle.standardError.write(Data(("FAIL " + line + "\n").utf8)) }; exit(1) }
        print("model picker check passed")
    }
}
