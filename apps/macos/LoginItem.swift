import Foundation
import ServiceManagement

/// The small surface of SMAppService that Proxa uses, so tests can substitute a fake.
protocol LoginItemService {
    var state: LoginItemState { get }
    func register() throws
    func unregister() throws
    func openSettings()
}

struct SystemLoginItem: LoginItemService {
    var state: LoginItemState {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        case .notRegistered: .off
        @unknown default: .off
        }
    }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// "Open Proxa at login". Off by default. It changes only when a person flips the switch, and the
/// status shown is always the one macOS reports now.
struct LoginItem {
    enum Failure: Error, Equatable { case blockedInCheckMode, system }

    var service: LoginItemService = SystemLoginItem()
    /// True in smoke mode, a benchmark or any other command-line check. Registering is refused there.
    var checkMode: Bool = CommandLine.arguments.dropFirst().contains { $0.hasPrefix("--") }

    var state: LoginItemState { service.state }

    /// Opens System Settings at Login Items. Harmless in check mode, so it is not blocked.
    func openSettings() { service.openSettings() }

    /// Applies the person's choice and returns the status read back afterwards.
    @discardableResult
    func set(_ enabled: Bool) throws -> LoginItemState {
        guard !checkMode else { throw Failure.blockedInCheckMode }
        let current = service.state
        do {
            if enabled && current != .on && current != .requiresApproval { try service.register() }
            if !enabled && (current == .on || current == .requiresApproval) { try service.unregister() }
        } catch { throw Failure.system }
        return service.state
    }
}
