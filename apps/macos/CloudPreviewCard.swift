import AppKit

extension ClaudePlanner {
    /// The planner as the app builds it. Real Keychain, real HTTPS, and the click-only preview card.
    static let app = ClaudePlanner(switches: DefaultsCloudSwitches(), keys: KeychainCloudKey(),
                                   transport: URLSessionCloudTransport(), approval: CloudPreviewCard())
}

/// The per-request card: what will be sent, with Send and Cancel. It is a non activating panel shown without
/// activating Proxa (as AgentReview does), so the app the task started in stays in front and the loop's
/// front app check still holds after Send. Cancel is the default button and Escape cancels once the card has
/// been clicked; before that the keyboard belongs to the front app, and Stop still ends the task. Send has no
/// key equivalent, is disabled for 0.8 seconds, and acts only on a real mouse press and release on it that
/// both came after that moment (`CloudApprovalRule`), so speech, text on screen, the keyboard, an
/// Accessibility press and Proxa's own pointer events cannot approve. Closing the card cancels. The card is
/// excluded from screen sharing and capture.
struct CloudPreviewCard: CloudApproval {
    func approve(_ preview: CloudPreview) async -> Bool {
        await decide(preview, lead: nil) != .cancel
    }

    /// With a `lead` preview the card carries one tick box, off, for this request only: "Also send the first 80
    /// characters of the page". The text box and the counts always show the variant that would be sent.
    func decide(_ preview: CloudPreview, lead: CloudPreview?) async -> CloudDecision {
        await CloudCardController.show(preview, lead: lead)
    }
}

@MainActor private final class CloudCardController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var continuation: CheckedContinuation<CloudDecision, Never>?
    private var plain: CloudPreview?
    private var withLead: CloudPreview?
    private var tick: NSButton?
    private var info: NSStackView?
    private var text: NSTextView?
    private var finished = false
    private weak var send: CloudSendButton?
    private var shownAt = 0.0

    static func show(_ preview: CloudPreview, lead: CloudPreview?) async -> CloudDecision {
        let controller = CloudCardController()
        return await withTaskCancellationHandler {
            await controller.present(preview, lead: lead)
        } onCancel: {
            Task { @MainActor in controller.finish(.cancel) }
        }
    }

    private func present(_ preview: CloudPreview, lead: CloudPreview?) async -> CloudDecision {
        await withCheckedContinuation { (continuation: CheckedContinuation<CloudDecision, Never>) in
            if finished { continuation.resume(returning: .cancel); return }
            self.continuation = continuation
            plain = preview
            withLead = lead
            build(preview)
            // A card nobody answers does not stay up for ever.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(120))
                self?.finish(.cancel)
            }
        }
    }

    /// The variant the card shows now: the one with the page start only while the box is ticked.
    private var active: CloudPreview? {
        if tick?.state == .on, let withLead { return withLead }
        return plain
    }

    private func fillInfo(_ preview: CloudPreview) {
        guard let info else { return }
        for view in info.arrangedSubviews { info.removeArrangedSubview(view); view.removeFromSuperview() }
        for line in preview.lines { info.addArrangedSubview(label(line)) }
    }

    @objc private func ticked() {
        guard let shown = active else { return }
        fillInfo(shown)
        text?.string = shown.sentText
        if let panel, let content = panel.contentView { panel.setContentSize(content.fittingSize) }
    }

    private func label(_ text: String, bold: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 12)
        field.preferredMaxLayoutWidth = 520
        return field
    }

    private func build(_ preview: CloudPreview) {
        let panel = CloudPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                               styleMask: [.nonactivatingPanel, .titled, .closable], backing: .buffered, defer: false)
        panel.title = "Send to Claude?"
        panel.onEscape = { [weak self] in self?.finish(.cancel) }
        panel.sharingType = .none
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
        let info = NSStackView()
        info.orientation = .vertical
        info.alignment = .leading
        info.spacing = 8
        self.info = info
        stack.addArrangedSubview(info)
        fillInfo(preview)
        if withLead != nil {
            let box = NSButton(checkboxWithTitle: "Also send the first 80 characters of the page, for this request only", target: self, action: #selector(ticked))
            box.state = .off
            box.setAccessibilityHelp("Off by default. When on, the text below changes to include the start of the page.")
            self.tick = box
            stack.addArrangedSubview(box)
        }
        stack.addArrangedSubview(label("The exact text sent:", bold: true))
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 150))
        text.isEditable = false
        text.isSelectable = true
        text.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        text.string = preview.sentText
        text.setAccessibilityLabel("The exact text that would be sent")
        self.text = text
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
        let send = CloudSendButton(title: "Send", target: self, action: #selector(sent(_:)))
        send.keyEquivalent = ""
        send.setAccessibilityHelp("Sends this request to Anthropic. It works only when clicked with the mouse, a moment after the card appears.")
        send.isEnabled = false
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
        // No activation: the app the task started in stays in front. The panel can still take a click.
        shownAt = ProcessInfo.processInfo.systemUptime
        panel.orderFrontRegardless()
        panel.makeFirstResponder(cancel)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(CloudApprovalRule.delay * 1000) + 50))
            guard let self, !self.finished else { return }
            self.send?.isEnabled = CloudApprovalRule.sendEnabled(shownAt: self.shownAt, now: ProcessInfo.processInfo.systemUptime)
        }
    }

    @objc private func cancelled() { finish(.cancel) }

    @objc private func sent(_ sender: NSButton) {
        let event = NSApp.currentEvent
        var up: CloudClickSample?
        if let event {
            let inside = event.window === panel && sender.bounds.contains(sender.convert(event.locationInWindow, from: nil))
            let kind: CloudClickSample.Kind = event.type == .leftMouseUp ? .mouseUp :
                (event.type == .keyDown || event.type == .keyUp) ? .key : .other
            up = CloudClickSample(event, kind: kind, inside: inside)
        }
        let down = send?.lastDown
        send?.lastDown = nil
        let source = CloudApprovalRule.source(shownAt: shownAt, now: ProcessInfo.processInfo.systemUptime, down: down, up: up)
        // Anything but a fresh real click is ignored and the card stays up.
        guard CloudApprovalRule.grants(source) else { return }
        let withPage: Bool = tick?.state == .on && withLead != nil
        finish(withPage ? CloudDecision.sendWithPageLead : CloudDecision.send)
    }

    func windowWillClose(_ notification: Notification) { finish(.cancel) }

    private func finish(_ answer: CloudDecision) {
        guard !finished else { return }
        finished = true
        let waiting = continuation
        continuation = nil
        let window = panel
        panel = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        waiting?.resume(returning: answer)
    }
}

/// Records the mouse press that began a click, so the action can check both halves.
private final class CloudSendButton: NSButton {
    var lastDown: CloudClickSample?

    override func mouseDown(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        lastDown = CloudClickSample(event, kind: .mouseDown, inside: inside)
        super.mouseDown(with: event)
    }
}

/// Escape cancels once the card has been clicked. It never approves.
private final class CloudPanel: NSPanel {
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

private extension CloudClickSample {
    init(_ event: NSEvent, kind: Kind, inside: Bool) {
        let cg = event.cgEvent
        self.init(kind: kind, time: event.timestamp, inside: inside,
                  userData: cg?.getIntegerValueField(.eventSourceUserData) ?? 0,
                  // 1 is the HID system state. An event with no CGEvent is not a hardware event.
                  hidSource: cg.map { $0.getIntegerValueField(.eventSourceStateID) == 1 } ?? false)
    }
}
