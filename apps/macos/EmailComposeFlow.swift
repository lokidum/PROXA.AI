import Cocoa
import Contacts

/// "Proxa, email Sam that Thursday works" for `proxa.dictation.email` (off by default). This file is glue only.
/// Every decision is in core/EmailCompose.swift. Here: look a name up in Contacts if access is already allowed,
/// show a review card with To, Subject and Body exactly as they will be written, and on a click open the
/// compose window through the default mail app's mailto: link. Nothing here presses Send, types into another
/// app, asks for any permission or writes a recipient, subject or body to a log, a file or the history.

/// Contacts behind the core protocol. It reads the authorisation status first and only fetches names when that
/// status is already "authorised". It never asks for access: the one button that does is in Settings.
struct SystemContacts: EmailContactsLookup {
    var access: EmailContactsAccess {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: return .allowed
        case .notDetermined: return .notAsked
        case .restricted: return .restricted
        default: return .denied
        }
    }

    func candidates(matching name: String) -> [EmailCompose.Candidate] {
        guard CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return [] }
        let keys: [CNKeyDescriptor] = [CNContactGivenNameKey as CNKeyDescriptor, CNContactFamilyNameKey as CNKeyDescriptor,
                                       CNContactEmailAddressesKey as CNKeyDescriptor]
        let predicate = CNContact.predicateForContacts(matchingName: name)
        let found = (try? CNContactStore().unifiedContacts(matching: predicate, keysToFetch: keys)) ?? []
        var list: [EmailCompose.Candidate] = []
        for contact in found.prefix(50) {
            let full = (contact.givenName + " " + contact.familyName).trimmingCharacters(in: .whitespaces)
            let addresses = contact.emailAddresses.map { $0.value as String }
            if !full.isEmpty, !addresses.isEmpty { list.append(EmailCompose.Candidate(name: full, addresses: addresses)) }
        }
        return list
    }
}

/// A button that runs a closure. Plain AppKit, so VoiceOver, Switch Control and the keyboard all reach it.
private final class EmailButton: NSButton {
    var handler: (() -> Void)?
    convenience init(_ title: String, hint: String, handler: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.handler = handler
        target = self
        action = #selector(fire)
        bezelStyle = .rounded
        setAccessibilityLabel(title)
        setAccessibilityHelp(hint)
    }
    @objc private func fire() { handler?() }
}

private final class EmailPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

@MainActor final class EmailComposeFlow: NSObject, NSWindowDelegate {
    private(set) var session: EmailSession?
    private var panel: EmailPanel?
    private var token = UUID()
    private var closing = false
    /// Said or shown to the person. The recipient is in it, so it goes to no log.
    var tell: ((String) -> Void)?
    private var fields: [NSTextField] = []
    /// What was typed in the editor, kept so a refused edit does not lose it.
    private var typed: (to: String, subject: String, body: String)?

    var active: Bool { session.map { !$0.finished } ?? false }

    // MARK: Start and Stop

    func begin(_ request: EmailCompose.Request, contacts: EmailContactsLookup = SystemContacts()) {
        stop()
        token = UUID()
        let id = token
        session = EmailSession(request: request)
        render()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = EmailCompose.lookup(request, using: contacts)
            DispatchQueue.main.async {
                guard let self, self.token == id, self.session?.stage == .lookingUp else { return }
                self.session?.resolved(result)
                self.render()
            }
        }
    }

    /// Stop works at every stage: the lookup, the choice, the address, the review and the editor.
    func stop() {
        token = UUID()
        typed = nil
        session?.stop()
        close()
    }

    private func close() {
        closing = true
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        closing = false
        fields = []
    }

    func windowWillClose(_ notification: Notification) {
        guard !closing, active else { return }
        token = UUID()
        session?.stop()
        panel = nil
    }

    // MARK: Speech

    /// A choice or an address said aloud while the card is up. True when it was used.
    func handleSpeech(_ spoken: String) -> Bool {
        guard let current = session, active else { return false }
        switch current.stage {
        case .choosing:
            guard let option = EmailCompose.pick(spoken, from: current.options) else { return false }
            session?.choose(option)
            render()
            return true
        case .askingAddress:
            let text = spoken.lowercased()
            guard text.contains("@") || (text.contains(" at ") && text.contains(" dot ")) else { return false }
            session?.address(spoken)
            render()
            return true
        default:
            return false
        }
    }

    // MARK: Card

    private func render() {
        guard let current = session else { return }
        if current.stage == .cancelled || current.stage == .opened { close(); return }
        let window = panel ?? makePanel()
        panel = window
        fields = []
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        let title = label(headline(current.stage), bold: true)
        stack.addArrangedSubview(title)
        if !current.message.isEmpty { stack.addArrangedSubview(label(current.message)) }
        switch current.stage {
        case .lookingUp: stack.addArrangedSubview(label("Looking up the name."))
        case .choosing: addChoices(current, to: stack)
        case .askingAddress: addAddressField(to: stack)
        case .reviewing: addReview(current, to: stack)
        case .editing: addEditor(current, to: stack)
        default: break
        }
        stack.addArrangedSubview(cancelRow(current.stage))
        window.contentView = stack
        stack.layoutSubtreeIfNeeded()
        window.setContentSize(NSSize(width: 460, height: max(stack.fittingSize.height, 120)))
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        NSAccessibility.post(element: window, notification: .layoutChanged)
    }

    private func makePanel() -> EmailPanel {
        let made = EmailPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200),
                              styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        made.title = "Proxa: email"
        made.level = .floating
        made.hidesOnDeactivate = false
        made.isReleasedWhenClosed = false
        made.delegate = self
        made.onEscape = { [weak self] in self?.stop() }
        return made
    }

    private func headline(_ stage: EmailSession.Stage) -> String {
        switch stage {
        case .lookingUp: return "Finding who to email"
        case .choosing: return "Which one?"
        case .askingAddress: return "Who should it go to?"
        case .reviewing: return "Check this email"
        case .editing: return "Edit the email"
        default: return "Email"
        }
    }

    private func label(_ text: String, bold: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: 15) : .systemFont(ofSize: 13)
        field.isSelectable = true
        field.preferredMaxLayoutWidth = 420
        return field
    }

    private func addChoices(_ current: EmailSession, to stack: NSStackView) {
        for option in current.options {
            let title = "\(option.number)  \(option.name), \(option.address)"
            let button = EmailButton(title, hint: "Choose this address for the email.") { [weak self] in
                self?.session?.choose(option)
                self?.render()
            }
            stack.addArrangedSubview(button)
        }
    }

    private func addAddressField(to stack: NSStackView) {
        let field = NSTextField(string: "")
        field.placeholderString = "name@example.com"
        field.setAccessibilityLabel("Email address")
        field.widthAnchor.constraint(equalToConstant: 420).isActive = true
        fields = [field]
        stack.addArrangedSubview(field)
        stack.addArrangedSubview(EmailButton("Use this address", hint: "Checks the address, then shows the email for review.") { [weak self] in
            self?.session?.address(field.stringValue)
            self?.render()
        })
    }

    private func addReview(_ current: EmailSession, to stack: NSStackView) {
        guard let draft = current.draft else { return }
        let card = label(draft.cardText)
        card.setAccessibilityLabel("The email as it will be written: " + draft.cardText)
        stack.addArrangedSubview(card)
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8
        row.addArrangedSubview(EmailButton("Edit", hint: "Change the address, subject or body.") { [weak self] in
            self?.session?.edit()
            self?.render()
        })
        row.addArrangedSubview(EmailButton("Open in Mail", hint: "Opens a new email in your mail app. Nothing is sent.") { [weak self] in
            self?.openApproved()
        })
        stack.addArrangedSubview(row)
    }

    private func addEditor(_ current: EmailSession, to stack: NSStackView) {
        guard let draft = current.draft else { return }
        let to = NSTextField(string: typed?.to ?? draft.address)
        let subject = NSTextField(string: typed?.subject ?? draft.subject)
        let body = NSTextField(string: typed?.body ?? draft.body)
        body.usesSingleLineMode = false
        body.cell?.wraps = true
        body.cell?.isScrollable = false
        body.maximumNumberOfLines = 6
        for (field, name) in [(to, "To"), (subject, "Subject"), (body, "Body")] {
            field.setAccessibilityLabel(name)
            field.widthAnchor.constraint(equalToConstant: 420).isActive = true
            stack.addArrangedSubview(label(name))
            stack.addArrangedSubview(field)
        }
        body.heightAnchor.constraint(equalToConstant: 96).isActive = true
        fields = [to, subject, body]
        stack.addArrangedSubview(EmailButton("Save changes", hint: "Checks the address, then shows the email for review.") { [weak self] in
            guard let self else { return }
            self.typed = (to.stringValue, subject.stringValue, body.stringValue)
            let saved = self.session?.applyEdit(to: to.stringValue, subject: subject.stringValue, body: body.stringValue) == true
            if saved { self.typed = nil }
            self.render()
        })
    }

    private func cancelRow(_ stage: EmailSession.Stage) -> NSView {
        let title = stage == .editing ? "Discard changes" : "Cancel"
        return EmailButton(title, hint: stage == .editing ? "Goes back to the review without saving." : "Closes this card. Nothing is opened.") { [weak self] in
            guard let self else { return }
            if stage == .editing { self.typed = nil; self.session?.cancelEdit(); self.render() } else { self.stop() }
        }
    }

    // MARK: Open

    private func openApproved() {
        guard let plan = session?.open(), let current = session else { return }
        let words = current.message
        let id = token
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        close()
        NSWorkspace.shared.open(plan.url, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                let said = error == nil ? words : "Proxa could not open your mail app. Nothing was sent."
                self.announce(said)
            }
        }
    }

    private func announce(_ text: String) {
        tell?(text)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

@MainActor extension App {
    var emailByVoiceOn: Bool { ExperimentalFlags.effective(EmailCompose.key) }

    /// A heard command that is an email request. True when this took it: started the flow, or said plainly why not.
    /// With the key off the phrase gets a hint that names the switch, and nothing starts.
    func handleEmailCommand(_ command: String) -> Bool {
        switch EmailCompose.decide(command, enabled: emailByVoiceOn) {
        case .ignore:
            return false
        case .off(let words), .reply(let words):
            report(words)
            // Already announced by report: shown only, so it is said once.
            bubble.showRetryCue(words, duration: .seconds(8), told: nil)
            waitForDrive()
            return true
        case .start(let request):
            emailFlow.tell = { [weak self] words in self?.bubble.showRetryCue(words, duration: .seconds(10)) }
            emailFlow.begin(request)
            waitForDrive()
            return true
        }
    }
}
