import Foundation

/// Table tests for core/WindowPrivacyCache.swift: the kept private-window verdict behind the page stamp's tight path.
func checkWindowPrivacyCache() {
    let chrome = "com.google.Chrome"
    let install = PrivateWindow.Install(version: PrivateWindow.chromium["chrome"]?.version,
                                        locales: PrivateWindow.chromiumLocales("chrome"))
    let key = WindowPrivacyCache.Key(pid: 70, window: 1234)
    let ordinary = PrivateWindow.Verdict(signal: .unknown, sources: [:], complete: true)
    let plain = WindowPrivacyCache.Fresh(privateFlag: nil, incognitoFlag: nil, title: "Example Domain - Google Chrome")

    var cache = WindowPrivacyCache()
    check(cache.store(key, bundle: chrome, verdict: ordinary, install: install, read: true, at: 100), "cache: a complete read is kept")
    let kept = cache.lookup(key, bundle: chrome, at: 101)
    check(kept != nil, "cache: found within its lifetime")
    check(WindowPrivacyCache.stamp(kept, fresh: plain) == .gate, "cache: a kept Chrome verdict and a plain fresh read stamp on the gate")

    // Expiry, a clock that went backwards, another window, another process, another app.
    check(cache.lookup(key, bundle: chrome, at: 100 + WindowPrivacyCache.lifetime + 0.01) == nil, "cache: expired")
    check(cache.lookup(key, bundle: chrome, at: 99) == nil, "cache: a clock that went backwards")
    check(cache.lookup(.init(pid: 70, window: 999), bundle: chrome, at: 101) == nil, "cache: another window")
    check(cache.lookup(.init(pid: 71, window: 1234), bundle: chrome, at: 101) == nil, "cache: another process")
    check(cache.lookup(key, bundle: "com.brave.Browser", at: 101) == nil, "cache: another app under the same key")
    check(WindowPrivacyCache.stamp(nil, fresh: plain) == .none, "cache: nothing kept issues nothing")

    // A private fresh signal beats a kept ordinary verdict, in every cheap source.
    let privateFresh: [(String, WindowPrivacyCache.Fresh)] = [
        ("an incognito flag", .init(privateFlag: nil, incognitoFlag: true)),
        ("a private flag", .init(privateFlag: true, incognitoFlag: false)),
        ("an English title", .init(title: "Example (Incognito)")),
        ("a German title", .init(title: "Beispiel (anonym)")),
        ("a Czech title", .init(title: "Příklad (Anonymní režim)")),
        ("an identifier", .init(identifier: "incognito-window")),
    ]
    for (name, fresh) in privateFresh {
        check(WindowPrivacyCache.stamp(kept, fresh: fresh) == .none, "cache: a fresh private signal refuses: " + name)
    }
    var failed = plain
    failed.read = false
    check(WindowPrivacyCache.stamp(kept, fresh: failed) == .none, "cache: a fresh read that failed refuses")

    // Never keep a "may read" answer from an incomplete or failed read; a refusal may always be kept.
    var strict = WindowPrivacyCache()
    let cut = PrivateWindow.Verdict(signal: .unknown, sources: [:], complete: false)
    check(!strict.store(key, bundle: chrome, verdict: cut, install: install, read: true, at: 100), "cache: an incomplete read is not kept")
    check(!strict.store(key, bundle: chrome, verdict: ordinary, install: install, read: false, at: 100), "cache: a failed read is not kept")
    check(strict.lookup(key, bundle: chrome, at: 100) == nil, "cache: nothing kept after refused stores")
    let refused = PrivateWindow.Verdict(signal: .privateWindow, sources: [:], complete: false)
    check(strict.store(key, bundle: chrome, verdict: refused, install: install, read: false, at: 100), "cache: a private verdict is kept")
    check(WindowPrivacyCache.stamp(strict.lookup(key, bundle: chrome, at: 101), fresh: plain) == .none,
          "cache: a kept private verdict never stamps, whatever the fresh read says")
    // A kept verdict that would not stamp stays that way: uncovered install, Edge.
    var uncovered = WindowPrivacyCache()
    uncovered.store(key, bundle: chrome, verdict: ordinary, install: .init(version: nil, locales: nil), read: true, at: 100)
    check(WindowPrivacyCache.stamp(uncovered.lookup(key, bundle: chrome, at: 101), fresh: plain) == .none,
          "cache: an uncovered install never stamps")
    var edge = WindowPrivacyCache()
    edge.store(key, bundle: "com.microsoft.edgemac", verdict: ordinary, install: install, read: true, at: 100)
    check(WindowPrivacyCache.stamp(edge.lookup(key, bundle: "com.microsoft.edgemac", at: 101), fresh: plain) == .none,
          "cache: Edge never stamps")

    // Safari kept as confirmed stays confirmed only while the fresh flag still says false.
    let safari = SafariWeb.bundle
    let confirmed = PrivateWindow.Verdict(signal: .notPrivate, sources: [:], complete: true)
    var safariCache = WindowPrivacyCache()
    safariCache.store(key, bundle: safari, verdict: confirmed, install: install, read: true, at: 100)
    let safariKept = safariCache.lookup(key, bundle: safari, at: 101)
    check(WindowPrivacyCache.stamp(safariKept, fresh: .init(privateFlag: false, incognitoFlag: nil, title: "Example")) == .confirmed,
          "cache: Safari confirmed with a fresh false flag")
    check(WindowPrivacyCache.stamp(safariKept, fresh: .init(privateFlag: nil, incognitoFlag: nil, title: "Example")) == .none,
          "cache: Safari without a fresh false flag falls back to unknown")
    check(WindowPrivacyCache.stamp(safariKept, fresh: .init(privateFlag: false, title: "Example, Private Browsing")) == .none,
          "cache: Safari with a private title refuses")

    // Stop clears.
    cache.clear()
    check(cache.lookup(key, bundle: chrome, at: 101) == nil && cache.entries.isEmpty, "cache: Stop clears")
    // Capacity: the oldest window goes first.
    var many = WindowPrivacyCache()
    for index in 0..<(WindowPrivacyCache.capacity + 2) {
        many.store(.init(pid: 70, window: index), bundle: chrome, verdict: ordinary, install: install, read: true, at: 100)
    }
    check(many.entries.count == WindowPrivacyCache.capacity, "cache: bounded")
    check(many.lookup(.init(pid: 70, window: 0), bundle: chrome, at: 101) == nil, "cache: the oldest is dropped")
    // Storing again replaces, so the newer reading wins.
    many.store(.init(pid: 70, window: 5), bundle: chrome, verdict: refused, install: install, read: true, at: 102)
    check(WindowPrivacyCache.stamp(many.lookup(.init(pid: 70, window: 5), bundle: chrome, at: 103), fresh: plain) == .none,
          "cache: a newer private reading replaces an ordinary one")
}
