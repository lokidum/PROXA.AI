import Foundation

/// One window's private-window verdict, kept for a few seconds so the tight capture paths (16 ms for
/// `GuideOnset.capture`, 35 ms for agent window moves) can issue a page stamp without the full window read, which
/// cannot finish in that time. A window's private state does not change during its life, so the verdict from one full
/// read stays true for that window; what can change is which window is in front, and that is the key.
///
/// The cache can only ever make a read refuse more or equally: it holds a verdict only from a read that finished
/// with every call answered (or one that already said private), every use takes a fresh cheap read of the window's
/// own flags, title and identifier, and any private signal there refuses whatever the cache says. Pure: the caller
/// supplies the clock and the window identity, and the app layer keeps one on the main actor only.
struct WindowPrivacyCache: Equatable, Sendable {
    /// How long a verdict is reused. Long enough to cover one spoken request from onset to the last check of its
    /// step, short enough that a window closed and another opened under the same identity is unlikely to meet it.
    static let lifetime: TimeInterval = 5
    /// Windows kept at once. Older entries are dropped first.
    static let capacity = 4

    /// A window: its process and an identity token from the app layer (the hash of its Accessibility element, which
    /// the app layer also compares as a whole before any use).
    struct Key: Hashable, Sendable {
        var pid: Int32
        var window: Int
    }

    struct Entry: Equatable, Sendable {
        var key: Key
        var bundle: String
        var verdict: PrivateWindow.Verdict
        var install: PrivateWindow.Install
        var at: TimeInterval
    }

    /// The cheap read the tight path takes every time: the window's own flags, title and identifier, and whether
    /// every one of those calls was answered.
    struct Fresh: Equatable, Sendable {
        var privateFlag: Bool?
        var incognitoFlag: Bool?
        var title = ""
        var identifier = ""
        var read = true
    }

    private(set) var entries: [Entry] = []

    /// Keeps a verdict when it is safe to reuse: a read where every call was answered and nothing was cut, or one
    /// that already found a private signal (a refusal is always safe). A "may read" answer from an incomplete or
    /// failed read is never kept. Returns whether it was kept.
    @discardableResult
    mutating func store(_ key: Key, bundle: String, verdict: PrivateWindow.Verdict, install: PrivateWindow.Install,
                        read: Bool, at: TimeInterval) -> Bool {
        let refusal: Bool = verdict.signal == .privateWindow
        guard refusal || (read && verdict.complete) else { return false }
        entries.removeAll { $0.key == key }
        entries.append(Entry(key: key, bundle: bundle, verdict: verdict, install: install, at: at))
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        return true
    }

    /// The kept verdict for this window of this app, or nil when there is none, it has expired, the clock went
    /// backwards, or the app's bundle differs.
    func lookup(_ key: Key, bundle: String, at now: TimeInterval) -> Entry? {
        guard let entry = entries.last(where: { $0.key == key }), entry.bundle == bundle else { return nil }
        guard now >= entry.at, now - entry.at <= Self.lifetime else { return nil }
        return entry
    }

    /// Stop, a change of app and a change of window all clear the cache.
    mutating func clear() { entries.removeAll() }

    /// The page stamp rule on the tight path. No kept verdict, or a fresh read that failed, issues nothing. Any
    /// private signal in the fresh read refuses whatever was kept. A window kept as confirmed (Safari) stays confirmed
    /// only while a fresh flag still says false; otherwise it falls back to unknown, which never stamps Safari.
    static func stamp(_ entry: Entry?, fresh: Fresh) -> PrivateWindow.Stamp {
        guard fresh.read, let entry else { return .none }
        let evidence = PrivateWindow.Evidence(privateFlag: fresh.privateFlag, incognitoFlag: fresh.incognitoFlag,
                                              title: fresh.title, identifier: fresh.identifier)
        if PrivateWindow.windowSaysPrivate(evidence, PrivateWindow.browser(entry.bundle)) { return .none }
        var verdict = entry.verdict
        let flagFalse: Bool = fresh.privateFlag == false || fresh.incognitoFlag == false
        if verdict.signal == .notPrivate, !flagFalse {
            verdict = PrivateWindow.Verdict(signal: .unknown, sources: verdict.sources, complete: verdict.complete,
                                            unknownBrowser: verdict.unknownBrowser)
        }
        return PrivateWindow.stamp(verdict, bundle: entry.bundle, install: entry.install, read: true)
    }
}
