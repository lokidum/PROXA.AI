import SwiftUI
import AppKit
import Contacts

/// The one place Proxa asks for Contacts access, and only when the person clicks the button. It is shown under
/// the "Email by voice" switch once that switch is on. Reading Contacts later is in EmailComposeFlow.swift, which
/// never asks. Names and addresses are read on this Mac only, are not sent anywhere and are not stored.
@MainActor final class EmailContactsModel: ObservableObject {
    @Published var access = SystemContacts().access
    @Published var asking = false

    func refresh() { access = SystemContacts().access }

    /// The one request for Contacts access in Proxa. Called only from the button below.
    func allow() {
        asking = true
        CNContactStore().requestAccess(for: .contacts) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.asking = false
                self?.refresh()
            }
        }
    }
}

@MainActor struct EmailContactsRow: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var model = EmailContactsModel()
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    private var status: String {
        switch model.access {
        case .allowed: return "Contacts: allowed. Proxa looks a name up on this Mac only, when you ask it to email someone."
        case .notAsked: return "Contacts: not allowed yet. Without it, Proxa asks you to say or type the address. Nothing is asked until you click the button."
        case .denied: return "Contacts: turned off for Proxa. Proxa asks you to say or type the address. To change it, use System Settings, Privacy and Security, Contacts."
        case .restricted: return "Contacts: restricted on this Mac. Proxa asks you to say or type the address."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(status).font(.callout.weight(.semibold)).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.access == .notAsked {
                Button("Allow Contacts access") { model.allow() }
                    .disabled(model.asking)
                    .accessibilityHint("Shows the macOS question about Contacts. Proxa reads names on this Mac only.")
                    .help("Shows the macOS question about Contacts. Nothing is asked until you press this.")
            }
            if model.access == .denied {
                Button("Open Contacts privacy settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
    }
}
