import Cocoa
import Carbon

/// Carbon dispatches application hotkeys on the main event loop. Deliver the
/// stop edge synchronously, ahead of any subsequently queued UI callbacks.
@MainActor private enum Shortcuts {
    static let signature: OSType = 0x50525841
    static var state = ShortcutState()
    static var action: ((UInt32, Bool) -> Void)?
    static var monitor: Any?
    static var installed = false
    static var registrations: [EventHotKeyRef] = []

    static func handle(_ id: UInt32, _ down: Bool) {
        switch state.event(id:id,down:down) {
        case .begin: action?(1,true)
        case .finish: action?(1,false)
        case .stop: action?(2,true)
        case nil: break
        }
    }
}

func stopHeldShortcut() {
    MainActor.assumeIsolated { Shortcuts.state.interrupt() }
}

@MainActor func resetShortcutState() {
    Shortcuts.state.reset()
}

@MainActor func installKeys(global: Bool = true, _ action: @escaping (UInt32,Bool)->Void) -> [UInt32] {
    Shortcuts.action = action
    // A local Escape works in the field editor even if a different app owns
    // the global shortcut. No system-wide keyboard monitoring is required.
    Shortcuts.monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
        let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
        guard event.keyCode == kVK_Escape, flags.isEmpty || flags == .option else { return event }
        // Proxa's own Escape, sent to cancel a drag (core/AgentDrag.swift), is never the person's Stop.
        guard AgentDrag.personsEscape(mark:event.cgEvent?.getIntegerValueField(.eventSourceUserData)) else { return event }
        if !event.isARepeat {
            MainActor.assumeIsolated {
                stopHeldShortcut()
                Shortcuts.action?(2,true)
            }
        }
        return nil
    }
    guard global else { return [] }
    var events = [kEventHotKeyPressed,kEventHotKeyReleased].map {
        EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))
    }
    let result = InstallEventHandler(GetApplicationEventTarget(), { _,event,_ in
        var key = EventHotKeyID()
        guard GetEventParameter(event,EventParamName(kEventParamDirectObject),
                                EventParamType(typeEventHotKeyID),nil,
                                MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr,
              key.signature == Shortcuts.signature, key.id == 1 || key.id == 2 else {
            return OSStatus(eventNotHandledErr)
        }
        let id = key.id
        let down = GetEventKind(event) == kEventHotKeyPressed
        MainActor.assumeIsolated { Shortcuts.handle(id,down) }
        return noErr
    },2,&events,nil,nil)
    guard result == noErr else { return [1,2] }
    Shortcuts.installed = true
    return registerShortcuts([1,2])
}

@MainActor func registerShortcuts(_ requested: [UInt32]) -> [UInt32] {
    guard Shortcuts.installed else { return requested }
    var failed = [UInt32]()
    for (id,key) in [(1,kVK_Space),(2,kVK_Escape)] {
        guard requested.contains(UInt32(id)) else { continue }
        var ref: EventHotKeyRef?
        let code = RegisterEventHotKey(UInt32(key),UInt32(optionKey),
                                       EventHotKeyID(signature:Shortcuts.signature,id:UInt32(id)),
                                       GetApplicationEventTarget(),0,&ref)
        if code == noErr, let ref {
            Shortcuts.registrations.append(ref)
        } else {
            failed.append(UInt32(id))
        }
    }
    return failed
}
