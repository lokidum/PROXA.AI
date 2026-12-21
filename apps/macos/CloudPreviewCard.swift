import AppKit

extension ClaudePlanner {
    /// The planner as the app builds it. Real Keychain, real HTTPS, and the click-only preview card.
    static let app = ClaudePlanner(switches: DefaultsCloudSwitches(), keys: KeychainCloudKey(),
                                   transport: URLSessionCloudTransport(), approval: CloudPreviewCard())
}

/// The per-request card: what will be sent, with Send and Cancel. Cancel is the default button, so Return and
/// Escape both cancel. Send has no key equivalent and acts only on a fresh mouse click inside it, so speech,
/// text on screen, the keyboard and an Accessibility press cannot approve. Closing the card cancels.
struct CloudPreviewCard: CloudApproval {
    func approve(_ preview: CloudPreview) async -> Bool {
        await CloudCardController.show(preview)
    }
}

@MainActor private final class CloudCardController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var finished = false
    private weak var send: NSButton?

    static func show(_ preview: CloudPreview) async -> Bool {
        let controller = CloudCardController()
        return await withTaskCancellationHandler {
            await controller.present(preview)
        } onCancel: {
            Task { @MainActor in controller.finish(false) }
        }
    }

    private func present(_ preview: CloudPreview) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            if finished { continuation.resume(returning: false); return }
            self.continuation = continuation
            build(preview)
            // A card nobody answers does not stay up for ever.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(120))
                self?.finish(false)
            }
        }
    }

    private func label(_ text: String, bold: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 12)
        field.preferredMaxLayoutWidth = 520
        return field
    }

    private func build(_ preview: CloudPreview) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled, .closable],
                            backing: .buffered, defer: false)
        panel.title = "Send to Claude?"
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.addArrangedSubview(label("Your goal and the names of controls on screen will leave this Mac and go to Anthropic. Nothing is sent unless you click Send.", bold: true))
        for line in preview.lines { stack.addArrangedSubview(label(line)) }
        stack.addArrangedSubview(label("The exact text sent:", bold: true))
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 150))
        text.isEditable = false
        text.isSelectable = true
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.string = preview.sentText
        text.setAccessibilityLabel("The exact text that would be sent")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 150))
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: 150).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(scroll)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelled))
        cancel.keyEquivalent = "\r"
        cancel.setAccessibilityHelp("Sends nothing. This is the default.")
        let send = NSButton(title: "Send", target: self, action: #selector(sent(_:)))
        send.keyEquivalent = ""
        send.setAccessibilityHelp("Sends this request to Anthropic. It works only when clicked with the mouse.")
        self.send = send
        let row = NSStackView(views: [NSView(), cancel, send])
        row.orientation = .horizontal
        row.spacing = 12
        row.widthAnchor.constraint(equalToConstant: 520).isActive = true
        stack.addArrangedSubview(row)
        panel.contentView = stack
        panel.setContentSize(stack.fittingSize)
        panel.center()
        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(cancel)
    }

    @objc private func cancelled() { finish(false) }

    @objc private func sent(_ sender: NSButton) {
        let event = NSApp.currentEvent
        var inside = false
        if let event, event.window === panel { inside = sender.bounds.contains(sender.convert(event.locationInWindow, from: nil)) }
        let source = CloudApprovalRule.source(isMouseUp: event?.type == .leftMouseUp,
                                              isKey: event?.type == .keyDown || event?.type == .keyUp,
                                              insideButton: inside,
                                              age: event.map { ProcessInfo.processInfo.systemUptime - $0.timestamp })
        // Anything but a fresh real click is ignored and the card stays up.
        if CloudApprovalRule.grants(source) { finish(true) }
    }

    func windowWillClose(_ notification: Notification) { finish(false) }

    private func finish(_ approved: Bool) {
        guard !finished else { return }
        finished = true
        let waiting = continuation
        continuation = nil
        let window = panel
        panel = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        waiting?.resume(returning: approved)
    }
}
