import Foundation
import Synchronization
@main struct GuideCancellationCheck {
    @MainActor static func main() async throws {
        let doc = LessonReference(pages:[(0..<512).map { "The magnetic timeline is part of editing surface " + String($0) + "." }.joined(separator:"\n")],pdf:false)!
        let catalogue = BundledManual.Catalogue(documents:(0..<4).map { (doc, "Guide " + String($0)) },incomplete:false)
        let research = GuideResearch()
        let url = URL(fileURLWithPath:"/Applications/Synthetic.app")
        var timings = [Double]()
        for n in 0..<200 {
            let entered = Atomic<Bool>(false)
            let task = Task { @MainActor in
                await research.evidence(question:"What is the magnetic timeline?",appURL:url,publisher:PublisherChapter(.blender),authorised:{ true },current:{ true },
                    local:{ _ in entered.store(true,ordering:.releasing); return catalogue },
                    download:{ _ in fatalError("Unexpected network") })
            }
            while !entered.load(ordering:.acquiring) { await Task.yield() }
            try await Task.sleep(for:.microseconds(100 + n * 3))
            let start = ContinuousClock.now
            research.clear()
            task.cancel()
            let elapsed = start.duration(to:.now).components
            timings.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15)
            let result = await task.value
            precondition(result == nil)
        }
        print("200 cancelled searches, zero stale results. Software invalidation p95 ms",timings.sorted()[189],"max",timings.max()!)
    }
}
