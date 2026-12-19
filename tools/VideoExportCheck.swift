import AppKit

@main @MainActor struct VideoExportCheck {
    static func main() async throws {
        if CommandLine.arguments.count == 5 {
            let arguments = CommandLine.arguments
            let source = URL(fileURLWithPath:arguments[1])
            let output = URL(fileURLWithPath:arguments[2])
            let music = arguments[3] == "none" ? nil : URL(fileURLWithPath:arguments[3])
            let cues = [VideoCaption(text:"Hi",start:0.7,end:0.8), VideoCaption(text:"Second caption",start:1,end:2)]
            let edit = VideoEdit(start:0.5,end:2.5,captions:arguments[4] == "mix" ? cues : [],music:music,gain:0.25)
            let item = try await VideoExporter.playerItem(source,edit:edit)
            precondition(item.videoComposition != nil && (music == nil || item.audioMix != nil))
            for instant in [0.75,1.8] {
                let image = try await VideoExporter.preview(source,edit:edit,at:instant)
                precondition(image.size.width > 0)
            }
            try await VideoExporter.export(source,edit:edit,to:output,progress:{ _ in },valid:{ true })
            print("Edited timeline rendered")
            return
        }
        guard CommandLine.arguments.count == 3 else { exit(64) }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = URL(fileURLWithPath: CommandLine.arguments[2])
        let caption = VideoCaption(text: "Available now", start: 0.5, end: 1.5)
        let duration = try await VideoExporter.inspect(source)
        let frame = try await VideoExporter.preview(source, caption: caption, at: 1)
        precondition(duration > 1.5 && frame.size.width > 0)
        let parent = output.deletingLastPathComponent()
        func partials() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: parent.path).filter { $0.hasPrefix(".Proxa-") })
        }
        let before = try partials()
        let bogus = parent.appendingPathComponent(UUID().uuidString + ".mp4")
        try Data("not a movie".utf8).write(to:bogus,options:.withoutOverwriting)
        do {
            _ = try await VideoExporter.inspect(bogus)
            fatalError("Invalid media accepted")
        } catch VideoExporter.Failure.media {}
        try FileManager.default.removeItem(at:bogus)
        guard !FileManager.default.fileExists(atPath: output.path) else { exit(3) }
        do {
            try await VideoExporter.export(source, caption: caption, to: URL(string: "https://example.invalid/output.mp4")!,
                                           progress: { _ in }, valid: { true })
            fatalError("Remote destination accepted")
        } catch VideoExporter.Failure.local {}
        let tail = VideoCaption(text: "Final frame", start: duration - 0.1, end: duration)
        let late = try await VideoExporter.preview(source, caption: tail, at: duration - 0.05)
        precondition(late.size == frame.size)
        let collision = parent.appendingPathComponent(UUID().uuidString + ".mp4")
        let marker = Data(UUID().uuidString.utf8)
        do {
            try await VideoExporter.export(source, caption: tail, to: collision, progress: { value in
                if value == 0.99 { try! marker.write(to: collision, options: .withoutOverwriting) }
            }, valid: { true })
            fatalError("Late collision replaced")
        } catch VideoExporter.Failure.collision {}
        let kept = try Data(contentsOf: collision)
        precondition(kept == marker)
        try FileManager.default.removeItem(at: collision)
        var valid = true
        do {
            try await VideoExporter.export(source, caption: caption, to: output,
                progress: { if $0 >= 0.99 { valid = false } }, valid: { valid })
            fatalError("Cancelled export was published")
        } catch is CancellationError {}
        let cancelled = try partials()
        precondition(!valid && !FileManager.default.fileExists(atPath: output.path) && cancelled == before)
        var cancel: (() -> Void)?
        var started = false
        let interrupted = Task { @MainActor in
            try await VideoExporter.export(source, caption: caption, to: output, progress: { fraction in
                if fraction < 0.99 { started = true; cancel?() }
            }, valid: { true })
        }
        cancel = { interrupted.cancel() }
        do {
            try await interrupted.value
            fatalError("Cancelled task published")
        } catch is CancellationError {}
        cancel = nil
        let leftovers = try partials()
        precondition(started && leftovers == before && !FileManager.default.fileExists(atPath:output.path))
        var progress: Double = 0
        try await VideoExporter.export(source, caption: caption, to: output, progress: { progress = $0 }, valid: { true })
        precondition(progress == 1)
        do {
            try await VideoExporter.export(source, caption: caption, to: output, progress: { _ in }, valid: { true })
            fatalError("Existing file replaced")
        } catch VideoExporter.Failure.collision {}
        let after = try partials()
        precondition(after == before)
        print("Caption preview", frame.size, "export, cancellation and collision checks passed")
    }
}
