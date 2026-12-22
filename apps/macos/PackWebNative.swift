import AppKit
import Carbon

/// The live facts for a pack recipe's press of a web control (core/PackWeb.swift decides; this only reads). Every
/// read here is bounded and Accessibility only, and a read that fails is `unknown`, which refuses.
@MainActor enum PackWebMac {
    /// Whether the front Chrome window is an ordinary one showing the page whose host the snapshot named. A private
    /// signal is `.privateWindow`. A window that could not be fully checked, or that shows another page, is `.unknown`.
    /// Chrome publishes no flag for a private window, so `.ordinary` means "no private signal in a complete read".
    static func privacy(origin: AppIdentity, host: String?) async -> PackWeb.Privacy {
        guard origin.bundle == PackWeb.browser, let host else { return .unknown }
        let look = await BrowserManual.readPage(pid: origin.pid, chromeOnly: true) { tree -> PackWeb.Privacy? in
            switch try BrowserManual.pageArea(tree) {
            case .privateWindow: return .privateWindow
            case .unreadable: return .unknown
            case .page(_, _, let address): return BrowserManual.host(address) == host ? .ordinary : .unknown
            }
        }
        return look ?? .unknown
    }

    /// The facts for this control on this screen, read now.
    static func facts(_ item: ScreenSnapshot.Element, screen: ScreenSnapshot, origin: AppIdentity, pack: AppPack) async -> PackWeb.Facts {
        let seen = await privacy(origin: origin, host: screen.host)
        let legacy = PackWeb.legacyKey(for: pack).map { ExperimentalFlags.legacyOn($0) }
        return PackWeb.Facts(bundle: origin.bundle, host: screen.host, source: item.source, role: item.role,
                             enabled: item.enabled, label: item.label, objectsOn: ExperimentalFlags.effective(PackWeb.objectsKey),
                             legacyOn: legacy, privacy: seen, secureInput: IsSecureEventInputEnabled())
    }

    /// The same control on a fresh snapshot of the same page, or nil when it moved, changed or went.
    static func same(_ item: ScreenSnapshot.Element, in fresh: ScreenSnapshot, host: String?) -> ScreenSnapshot.Element? {
        guard fresh.host == host else { return nil }
        let found = fresh.elements.filter { $0.source == .web && $0.path == item.path && $0.role == item.role && $0.label == item.label }
        return found.count == 1 ? found[0] : nil
    }
}
