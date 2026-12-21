import AppKit
import Carbon

/// The native half of `lookupManual(app, topic)`: find the one open, allowed app of that name and ask the same
/// `GuideResearch` the Learn path asks. It reads the manual bundled inside the app on a local volume, and the
/// publisher chapter only through the reviewed catalogue and only when Automatic guides is switched on. It adds
/// no network path of its own and sends nothing from the screen.
@MainActor enum ManualLookupMac {
    struct Found {
        let excerpts: [ManualLookup.Excerpt]
        let issue: String?
        let publisherSkipped: Bool
    }

    private static let research = GuideResearch()

    static func search(app name: String, question: String) async -> Found? {
        guard !IsSecureEventInputEnabled() else { return nil }
        var matches = [NSRunningApplication]()
        for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular && !running.isTerminated {
            if running.localizedName?.caseInsensitiveCompare(name) == .orderedSame { matches.append(running) }
        }
        guard matches.count == 1, let running = matches.first, running.processIdentifier != getpid(),
              let identity = MacWorkspace.identity(running), LearningScreen.allowed(identity),
              let url = running.bundleURL, url.isFileURL,
              (try? url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true else { return nil }
        let allowed = UserDefaults.standard.bool(forKey: GuideResearch.key)
        let guide = PublisherGuide.match(name)
        let chapter = allowed ? guide.flatMap { PublisherChapter.select($0, question: question) } : nil
        let skipped = guide != nil && !allowed
        let evidence = await research.evidence(question: question, appURL: url, appName: name, publisher: chapter,
                                               authorised: { UserDefaults.standard.bool(forKey: GuideResearch.key) },
                                               current: { !Task.isCancelled && !IsSecureEventInputEnabled() })
        guard !Task.isCancelled else { return nil }
        guard let evidence else { return Found(excerpts: [], issue: nil, publisherSkipped: skipped) }
        if let issue = evidence.issue { return Found(excerpts: [], issue: issue.message, publisherSkipped: skipped) }
        var excerpts = [ManualLookup.Excerpt]()
        for (source, passage) in zip(evidence.sources, evidence.passages) {
            excerpts.append(ManualLookup.Excerpt(source: source, location: passage.location, text: passage.text))
        }
        return Found(excerpts: excerpts, issue: nil, publisherSkipped: skipped)
    }
}
