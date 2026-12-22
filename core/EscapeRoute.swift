import Foundation

/// Where an Escape key down inside a Proxa window goes (apps/macos/Stop.swift). Pure values.
///
/// Option Escape is the global Stop and always stops. The spoken Stop is elsewhere and is not affected.
/// Plain Escape stops too, with one exception: when a sheet, or a Proxa window with its own cancel action (the
/// update window's Later or Close, the switch confirmation's Cancel), is key and nothing is running that Stop would
/// stop, Escape goes to that window's cancel. If anything is running, Stop wins.
enum EscapeRoute: Equatable, Sendable {
    /// Run Stop now and keep the event.
    case stop
    /// Let the key window have the event, so its cancel action runs.
    case window
    /// Keep the event and do nothing (a held key repeating).
    case swallow
    /// Not an Escape Proxa handles: Command, Control or Shift is held, or Proxa sent it itself.
    case pass

    static let text = "Escape cancels this window when Proxa is not busy. While Proxa is working, Escape stops that work first. Option Escape always stops."

    /// `option` and `otherModifiers` are the modifier keys held. `own` is true for an Escape Proxa posted itself.
    /// `cancels` is true when the key window is a sheet or has its own cancel action. `running` is true when Stop
    /// would stop anything at all.
    static func route(option: Bool, otherModifiers: Bool, repeating: Bool, own: Bool, cancels: Bool,
                      running: Bool) -> EscapeRoute {
        if otherModifiers || own { return .pass }
        if !option && cancels && !running { return .window }
        return repeating ? .swallow : .stop
    }
}
