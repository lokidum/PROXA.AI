#if DEBUG
import AppKit
import Carbon

@MainActor extension App {
    /// A toolbar-only adapter trial. Do not route private apps through the
    /// general screen inventory or inspect any note, list entry or suggestion.
    func agentNotesTrial() async -> Never {
        let sample = "ProxaSampleCobalt462"
        let cutoff = ContinuousClock.now.advanced(by:.seconds(15))
        guard let origin = MacWorkspace().active, origin.name == "Notes",
              let window = LearningScreen.frontWindowSnapshot(origin.pid),
              AXIsProcessTrusted(), !IsSecureEventInputEnabled(), voice.isClosed,
              !model.continuous, !model.meetingLive else { print("Notes preflight refused"); exit(2) }

        func authorised() -> Bool {
            !Task.isCancelled && ContinuousClock.now < cutoff && AXIsProcessTrusted() &&
            !IsSecureEventInputEnabled() && MacWorkspace().active == origin && voice.isClosed &&
            !model.continuous && !model.meetingLive && NSEvent.pressedMouseButtons == 0 &&
            NSEvent.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty
        }
        guard authorised(), let location = await NativeSearch.location(in:origin,window:window.id),
              authorised(), let initial = NativeSearch.trialField(location,origin:origin,window:window,initial:true),
              (try? initial.text(location.target.node,"AXValue")) == "", authorised()
        else { print("Notes requires a verified empty toolbar search"); exit(3) }

        let result = await NativeSearch.$notesTrial.withValue(location) {
            await NativeSearch.enter(sample,in:origin,window:window.id,expectedWindow:window,diagnostic:true,authorised:authorised)
        }
        let confirmed:Bool
        switch result {
        case .unavailable,.occupied:
            print("Notes stopped before entry")
            exit(4)
        case .uncertain: confirmed = false; print("Notes adapter uncertain")
        case .entered,.count,.empty: confirmed = true; print("Notes adapter readback verified")
        }

        let node = location.target.node
        // Retry observations only. An uncertain write may already have landed.
        // Never clear a changed query, another window or a newly created field.
        func matches(_ value:String) async -> Bool {
            for delay in [80,160,320,480] {
                do { try await Task.sleep(for:.milliseconds(delay)) } catch { return false }
                guard authorised() else { print("Notes trial authorisation expired"); return false }
                guard let tree = NativeSearch.trialField(location,origin:origin,window:window,initial:false),
                      let actual = try? tree.text(node,"AXValue") else { continue }
                if actual.utf16.elementsEqual(value.utf16) { return authorised() }
                if !actual.isEmpty && !actual.utf16.elementsEqual(sample.utf16) {
                    print("Notes trial stopped because the search changed")
                    return false
                }
                print("Notes trial awaiting expected value")
            }
            return false
        }
        guard await matches(sample), authorised(),
              let final = NativeSearch.trialField(location,origin:origin,window:window,initial:false),
              let value = try? final.text(node,"AXValue"), value.utf16.elementsEqual(sample.utf16),
              authorised(), ContinuousClock.now < final.deadline
        else { print("Notes cleanup withheld. The original test field could not be verified"); exit(5) }
        let cleared = AXUIElementSetAttributeValue(node,kAXValueAttribute as CFString,"" as CFString)
        guard NativeSearch.shouldVerify(cleared), await matches("") else {
            print("Notes cleanup could not be verified")
            exit(6)
        }
        guard confirmed else { print("Notes late readback and cleanup verified. Adapter outcome uncertain"); exit(7) }
        print("Notes toolbar empty before entry, exact readback and empty after cleanup verified")
        exit(0)
    }
}
#endif
