import AppKit
import Carbon
import AVFoundation
import Speech
import SwiftUI

/// Permission-loss recovery. It reads the four permission states with status calls that never prompt, keeps the
/// last reading, and on a loss stops Drive and shows one recovery page per lost permission. It never asks macOS
/// for anything itself. Asking stays with the existing buttons.
@MainActor final class PermissionWatch {
    /// The last reading. Nil until Drive has started once in this run.
    var baseline: PermissionSnapshot? { didSet { changeAnnounced = false; setupLossPending = false } }
    /// A loss setup said and left pending for the recovery page. Any new baseline clears it.
    var setupLossPending = false
    /// True once "A permission changed" was said for this baseline, so a busy page is not announced on every activation.
    var changeAnnounced = false
    /// True once the Guide loop switch line has been said in this Drive session.
    var guideSwitchHinted = false
    private var observers: [NSObjectProtocol] = []

    /// Read-only. `AXIsProcessTrusted`, the authorisation status calls and the screen preflight never show a prompt.
    static func sample(analyzer: Bool) -> PermissionSnapshot {
        PermissionSnapshot(
            microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            speech: analyzer || SFSpeechRecognizer.authorizationStatus() == .authorized,
            accessibility: AXIsProcessTrusted(),
            screenRecording: CGPreflightScreenCaptureAccess())
    }

    func observe(_ app: App) {
        guard observers.isEmpty else { return }
        let centre = NotificationCenter.default
        observers.append(centre.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak app] _ in
            MainActor.assumeIsolated { app?.permissionsMayHaveChanged() }
        })
        // The floating panel can become key without activating the app.
        observers.append(centre.addObserver(forName: NSWindow.didBecomeKeyNotification, object: app.panel, queue: .main) { [weak app] _ in
            MainActor.assumeIsolated { app?.permissionsMayHaveChanged() }
        })
    }
}

@MainActor extension App {
    func openAccessibilitySettings() {
        if let url = URL(string: PermissionChange.accessibilityURL) { NSWorkspace.shared.open(url) }
    }

    /// Called as Drive starts. Records the reading that later changes are compared with, and offers the
    /// Accessibility card without blocking anything when Accessibility is off.
    func noteDriveStart() {
        permissions.guideSwitchHinted = false
        let now = PermissionWatch.sample(analyzer: model.usesAnalyzer)
        if permissions.setupLossPending {
            // A loss setup said and left pending: handle it first rather than forget it under a new baseline.
            permissionsMayHaveChanged(injected: now)
            // Still pending (setup still shows, or a busy page waits), or the recovery page ended Drive.
            if permissions.setupLossPending || !model.continuous { return }
        }
        permissions.baseline = now
        island.accessNotice = false
        if !now.accessibility { showAccessNeeded() }
    }

    /// The one card and line for "Accessibility is off". Drive keeps listening. The card has a button that opens
    /// the Accessibility pane and one that dismisses it. Nothing is requested here.
    func showAccessNeeded() {
        island.accessNotice = true
        report(DriveRefusal.accessibilityMissing.sentence)
        position()
    }

    /// For a branch that would act in another app. True when it answered with the one line and the card, so the
    /// caller returns. The line is shown as the result and the card (with its button) stays until dismissed.
    /// The Accessibility sentence for a flow that has its own way to stop, with the same card as everywhere else.
    func accessMissingLine() -> String {
        island.accessNotice = true
        return DriveRefusal.accessibilityMissing.sentence
    }

    func holdForAccessibility() -> Bool {
        guard !AXIsProcessTrusted() else { return false }
        holdAccess()
        return true
    }

    private func holdAccess() {
        island.accessNotice = true
        report(DriveRefusal.accessibilityMissing.sentence)
        finish(DriveRefusal.accessibilityMissing.sentence, outcome: .failed)
    }

    /// The last step of Drive speech: say why an open-ended request did not start, instead of "Try show grid".
    /// Only wake-addressed requests in Self-drive. Returns false when nothing here explains it, so the old line stays.
    func explainRefusal(addressed: String, raw: String) -> Bool {
        guard AgentPlan.startsGoal(raw), Drive.validWake(raw), model.mode == .selfDrive else { return false }
        let guide = GuideLoop.goal(from: addressed) != nil
        // A guide request with its own switch off keeps the old behaviour.
        if guide && !GuideLoop.enabled { return false }
        var current = false
        if let origin = speechOrigin, speechScreen != nil, guideOnset != nil {
            current = speechScreenMatches(origin) && appWorkspace.active == origin
        }
        let facts = DriveRefusal.Facts(
            agentSwitchOn: guide || AgentLoop.enabled,
            accessibilityTrusted: AXIsProcessTrusted(),
            meetingLive: model.meetingLive,
            secureTyping: IsSecureEventInputEnabled(),
            protectedApp: speechOrigin.map { DirectControl.isProtected($0.bundle) } ?? false,
            windowCurrent: current,
            pairAllowed: pairAllowed)
        guard let reason = DriveRefusal.reason(facts) else { return false }
        if reason == .accessibilityMissing {
            holdAccess()
            return true
        }
        // The Agent switch line is short, so it is said every time rather than falling back to "Try show grid".
        say(reason.sentence)
        return true
    }

    /// One refusal sentence: announced for VoiceOver and shown as the result, while Drive keeps listening.
    func say(_ sentence: String) {
        report(sentence)
        finish(sentence, outcome: .failed)
    }

    /// "Proxa, guide me through ..." said outside Self-drive, with the guide switch on. Says which mode to use.
    func explainGuideMode(addressed: String, raw: String) -> Bool {
        guard GuideLoop.enabled, AgentPlan.startsGoal(raw), model.mode != .selfDrive, GuideLoop.goal(from: addressed) != nil else { return false }
        say(DriveRefusal.guideNeedsSelfDrive.sentence)
        return true
    }

    /// "Proxa, guide me through ..." with the Guide loop switch off. Says once per Drive session where the switch
    /// is, shown and announced but not ending the turn: the request still goes on to the built-in lessons.
    func hintGuideSwitch(addressed: String) {
        guard !GuideLoop.enabled, !permissions.guideSwitchHinted, GuideGoal.goal(from: addressed) != nil else { return }
        permissions.guideSwitchHinted = true
        report(DefaultCommand.guideSwitchOff)
        bubble.showRetryCue(DefaultCommand.guideSwitchOff, duration: .seconds(8))
    }

    /// No local model could be used. Names what is missing and where to choose one.
    func explainNoPlanner() async -> String {
        let apple = await FoundationPlanner().available()
        let ollama = await OllamaPlanner().available()
        let reason = DriveRefusal.noPlanner(apple: apple, ollama: ollama)
        return reason.sentence + " " + DriveRefusal.modelPickerHint
    }

    func dismissAccessNotice() {
        island.accessNotice = false
        position()
    }

    /// Proxa became active or its panel became key. Compares with the last reading, never prompts.
    /// `injected` is only for the smoke check, which supplies the reading instead of asking macOS.
    func permissionsMayHaveChanged(injected: PermissionSnapshot? = nil) {
        guard let before = permissions.baseline else { return }
        let now = injected ?? PermissionWatch.sample(analyzer: model.usesAnalyzer)
        if now.accessibility && island.accessNotice { island.accessNotice = false; position() }
        let change = PermissionChange.diff(before: before, after: now)
        // Screen Recording counts only while "Read creative app controls visually" is on (core/PermissionChange.swift).
        let lost = PermissionChange.relevant(change.lost, visionOn: UserDefaults.standard.bool(forKey: PermissionChange.visionKey))
        guard !lost.isEmpty else {
            permissions.baseline = now
            // Quiet while the page is simply on screen: only act once something is back.
            if island.page == .permission, let pending = island.recovery?.pending, pending.contains(where: now.granted) { recheckPermissions() }
            return
        }
        // Setup says any loss itself, once, on whatever page shows (`FirstRun.observe`). The recovery page never
        // replaces setup. A main voice capture that needed what was lost ends (its line goes to setup, which keeps
        // its page). The baseline is left as it was, so the loss stays pending: when setup ends
        // (`FirstRunHost.disappear`) this runs again and the recovery page shows if it is still lost.
        if island.page == .welcome || firstRun.holdsPage {
            if lost.contains(.microphone) || lost.contains(.speech) { voice.cancel() }
            firstRun.permissionsChanged(now)
            permissions.setupLossPending = true
            return
        }
        // A meeting, video or writing page holds work that stopping would discard. Say so and look again later.
        guard !island.exclusive else {
            if !permissions.changeAnnounced {
                permissions.changeAnnounced = true
                report(DriveSentences.permissionChanged)
            }
            return
        }
        permissions.baseline = now
        stopForPermissionLoss()
        // Pages closed by Stop or by the person are never revived. Only a page still showing keeps its queue.
        var queue = island.page == .permission ? (island.recovery ?? PermissionRecoveryQueue()) : PermissionRecoveryQueue()
        queue.add(lost)
        island.recovery = queue
        present(.idle, page: .permission)
        panel.makeKeyAndOrderFront(nil)
        if let kind = queue.current {
            let content = PermissionRecovery.content(for: kind)
            report(content.title + ". " + content.stopped)
        }
    }

    /// The same cancellation as Stop, minus the history note: invalidate queued work, release a held drag,
    /// end Drive and close the microphone.
    private func stopForPermissionLoss() {
        editorSession.cancel()
        revokeWork()
        pointerDriver.cancel()
        stopHeldShortcut()
        endDrive(reportClosure: false)
        voice.cancel()
        resetIsland(stopping: true)
        pointLesson.cancel()
        model.mode = .selfDrive
        model.heard = ""
        model.plan = ""
    }

    func openRecoverySettings() {
        guard let kind = island.recovery?.current,
              let url = URL(string: PermissionRecovery.content(for: kind).settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    /// "Check again". Reads the states again and closes the pages whose permission is back. Drive is not restarted.
    func recheckPermissions() {
        guard var queue = island.recovery else { return }
        let now = PermissionWatch.sample(analyzer: model.usesAnalyzer)
        permissions.baseline = now
        let current = queue.current
        let back = queue.recheck(now)
        island.recovery = queue
        if now.accessibility { island.accessNotice = false }
        if queue.isEmpty {
            closeRecovery((current?.name ?? "Permission") + " is on again. Choose Start Drive when you are ready.")
        } else if back, let next = queue.current {
            report(PermissionRecovery.content(for: next).title)
        } else {
            report((current?.name ?? "Permission") + " is still off")
        }
    }

    /// "Continue without it". Only the permissions Proxa can work without offer it.
    func continueWithoutPermission() {
        guard var queue = island.recovery, let kind = queue.current else { return }
        let content = PermissionRecovery.content(for: kind)
        guard queue.continueWithout() else { return }
        island.recovery = queue
        if queue.isEmpty { closeRecovery(content.continueNote) }
        else if let next = queue.current { report(PermissionRecovery.content(for: next).title) }
    }

    private func closeRecovery(_ message: String?) {
        island.recovery = nil
        present(.idle)
        if let message { report(message) }
    }
}

/// One recovery page. The state is stated in words as well as a symbol. Stop stays on the rail.
@MainActor struct PermissionRecoveryPage: View {
    let owner: App
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        if let queue = owner.island.recovery, let kind = queue.current {
            let content = PermissionRecovery.content(for: kind)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    WaveMark().frame(width: 40, height: 24).accessibilityHidden(true)
                    Text(content.title).font(.title2.weight(.semibold)).tracking(-0.3)
                        .accessibilityAddTraits(.isHeader)
                    Label(queue.stillOff ? kind.name + " is still off" : kind.name + " is off",
                          systemImage: "xmark.circle.fill")
                        .font(.headline)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityElement(children: .combine)
                    Text(content.stopped).foregroundStyle(palette.textPrimary)
                    Text("Nothing was changed on your Mac. Proxa will not turn this back on by itself.")
                        .font(.callout).foregroundStyle(palette.textSecondary)
                    if content.canContinue {
                        Text(content.continueNote).font(.callout).foregroundStyle(palette.textSecondary)
                    }
                    VStack(spacing: 8) {
                        Button(action: owner.openRecoverySettings) {
                            Text("Open Settings").font(.headline).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(PanelActionStyle(.primary))
                        .keyboardShortcut(.defaultAction)
                        .accessibilityLabel("Open Settings")
                        .accessibilityHint("Opens the " + kind.name + " list in System Settings. You choose there.")
                        Button(action: owner.recheckPermissions) {
                            Text("Check again").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(PanelActionStyle(.secondary))
                        .accessibilityLabel("Check again")
                        .accessibilityHint("Reads the " + kind.name + " setting again. Nothing changes.")
                        if content.canContinue {
                            Button(action: owner.continueWithoutPermission) {
                                Text("Continue without it").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                            }
                            .buttonStyle(PanelActionStyle(.quiet))
                            .accessibilityLabel("Continue without " + kind.name)
                            .accessibilityHint("Closes this page. " + content.continueNote)
                        }
                    }
                    Text("Stop is always on the toolbar. You can also press Option Escape.")
                        .font(.callout).foregroundStyle(palette.textSecondary)
                }
                .padding(24)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 400, height: 460).glass(24, adaptive: true)
        }
    }
}

/// The non-blocking card shown while Drive runs without Accessibility.
@MainActor struct AccessNeededCard: View {
    let owner: App

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(DriveRefusal.accessibilityMissing.sentence, systemImage: "hand.raised.fill")
                .font(.headline).foregroundStyle(Ink.accent)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(action: owner.openAccessibilitySettings) {
                    Text("Open Accessibility settings").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.primary))
                .accessibilityLabel("Open Accessibility settings")
                .accessibilityHint("Opens the Accessibility list in System Settings. You choose there.")
                Button(action: owner.dismissAccessNotice) {
                    Text("Dismiss").frame(minHeight: 44).padding(.horizontal, 8).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.quiet))
                .accessibilityLabel("Dismiss")
                .accessibilityHint("Hides this card. Drive keeps listening.")
            }
        }
        .padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).glass(24)
    }
}

@MainActor extension App {
    /// Smoke check for the card and the recovery pages. It never samples or requests anything.
    func checkPermissionRecovery() {
        let notice = island.accessNotice, recovery = island.recovery
        present(.idle)
        showAccessNeeded()
        precondition(island.accessNotice && island.showsAccessNotice(model) && island.hasCard)
        precondition(panel.isVisible && panel.frame.width == 380)
        dismissAccessNotice()
        precondition(!island.accessNotice)
        showAccessNeeded()
        stop()
        precondition(!island.accessNotice && !island.showsAccessNotice(model))
        island.recovery = PermissionRecoveryQueue([.microphone, .accessibility])
        present(.idle, page: .permission)
        precondition(island.page == .permission && panel.frame.width == 400 && rail.isVisible)
        continueWithoutPermission()
        precondition(island.recovery?.current == .microphone && island.page == .permission)
        stop()
        precondition(island.page == .compact)
        island.recovery = PermissionRecoveryQueue([.screenRecording])
        present(.idle, page: .permission)
        continueWithoutPermission()
        precondition(island.recovery == nil && island.page == .compact)
        island.accessNotice = notice
        island.recovery = recovery
        present(.idle)
        print("Permission card and recovery pages passed")
    }
}
