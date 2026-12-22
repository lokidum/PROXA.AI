import Foundation

private final class FakeSink: CorrectionSink {
    var stored: [MemorySnapshot.Correction]
    var usable = true
    var writes = 0
    init(_ stored: [MemorySnapshot.Correction] = []) { self.stored = stored }
    func corrections() -> [MemorySnapshot.Correction]? { usable ? stored : nil }
    func save(app: String, heard: String, spelling: String) -> Bool {
        guard usable else { return false }
        var snapshot = MemorySnapshot()
        snapshot.corrections = stored
        guard snapshot.saveCorrection(app: app, heard: heard, spelling: spelling) else { return false }
        stored = snapshot.corrections
        writes += 1
        return true
    }
}

func checkCorrectionLearning() {
    checkPairs()
    checkRecords()
    checkLearn()
    checkForget()
    checkForgetOptions()
    checkLoginOffer()
}

private func checkPairs() {
    let cases: [(String, String, String?, String?)] = [
        ("meet me at teh cafe", "meet me at the cafe", "teh", "the"),
        ("send it to nick today", "send it to Nunik today", "nick", "Nunik"),
        ("we met at new nick studio.", "we met at Nunik studio.", "new nick", "Nunik"),
        ("teh.", "the.", "teh", "the"),
        ("same words here", "same words here", nil, nil),
        ("hello there", "hello there.", nil, nil),
        ("teh cat and teh dog", "the cat and the dog", nil, nil),
        ("one two three four five", "uno dos tres cuatro five", nil, nil),
        ("a b", "", nil, nil)
    ]
    for (before, after, heard, spelling) in cases {
        let pair = CorrectionLearning.pair(original: before, revised: after)
        if let heard, let spelling {
            check(pair?.heard == heard && pair?.spelling == spelling, "pair \(heard) to \(spelling)")
        } else {
            check(pair == nil, "no pair for \(before)")
        }
    }
    // The surrounding sentence never appears in the pair.
    let secret = "my password is hunter two and the cafe is open"
    let pair = CorrectionLearning.pair(original: secret, revised: secret.replacingOccurrences(of: "cafe", with: "Café"))
    check(pair?.heard == "cafe" && pair?.spelling == "Café", "only the changed word is kept")
    check(!(pair?.heard ?? "").contains("password") && !(pair?.spelling ?? "").contains("hunter"), "no surrounding words are kept")
}

private func checkRecords() {
    let ok = CorrectionLearning.record(enabled: true, app: "com.apple.Notes", heard: "teh", spelling: "the")
    check(ok == CorrectionLearning.Record(app: "com.apple.Notes", heard: "teh", spelling: "the"), "a valid correction shapes a record")
    check(CorrectionLearning.record(enabled: false, app: "com.apple.Notes", heard: "teh", spelling: "the") == nil, "key off stores nothing")
    check(CorrectionLearning.record(enabled: true, app: nil, heard: "teh", spelling: "the") == nil, "no app stores nothing")
    check(CorrectionLearning.record(enabled: true, app: "co.nunik.proxa.local", heard: "teh", spelling: "the") == nil, "Proxa's own window never counts")
    check(CorrectionLearning.record(enabled: true, app: "bad app", heard: "teh", spelling: "the") == nil, "a bad bundle is refused")
    check(CorrectionLearning.record(enabled: true, app: String(repeating: "a", count: 300), heard: "teh", spelling: "the") == nil, "an oversized bundle is refused")
    check(CorrectionLearning.record(enabled: true, app: "com.apple.Notes", heard: "teh", spelling: "teh") == nil, "no change is no correction")
    check(CorrectionLearning.record(enabled: true, app: "com.apple.Notes", heard: "teh 123", spelling: "the") == nil, "heard words are letters only")
    check(CorrectionLearning.record(enabled: true, app: "com.apple.Notes", heard: "a b c d", spelling: "x") == nil, "four heard words is too many")
    check(CorrectionLearning.record(enabled: true, app: "com.apple.Notes", heard: "teh", spelling: String(repeating: "x", count: 81)) == nil, "an oversized spelling is refused")
    check(CorrectionLearning.record(enabled: true, app: "com.apple.Notes", heard: "nunik", spelling: "Nunik")?.spelling == "Nunik", "a case only change is a correction")
}

private func checkLearn() {
    let record = CorrectionLearning.Record(app: "com.apple.Notes", heard: "teh", spelling: "the")
    let sink = FakeSink()
    check(CorrectionLearning.learn(record, into: sink) == .saved && sink.stored.count == 1, "a correction is stored")
    check(CorrectionLearning.learn(record, into: sink) == .saved && sink.stored.count == 1, "the same correction replaces itself")
    let changed = CorrectionLearning.Record(app: "com.apple.Notes", heard: "teh", spelling: "The")
    check(CorrectionLearning.learn(changed, into: sink) == .saved && sink.stored.count == 1 && sink.stored[0].spelling == "The", "a new spelling replaces the old one")
    check(CorrectionLearning.learn(record, into: nil) == .unavailable, "no store is unavailable")
    sink.usable = false
    check(CorrectionLearning.learn(record, into: sink) == .unavailable, "an unusable store is unavailable")
    // Per app cap.
    let words = (0..<CorrectionLearning.perAppLimit).map { "word" + String(UnicodeScalar(97 + $0 / 26)!) + String(UnicodeScalar(97 + $0 % 26)!) }
    let full = FakeSink(words.map { MemorySnapshot.Correction(app: "com.apple.Notes", heard: $0, spelling: "Word") })
    check(CorrectionLearning.learn(.init(app: "com.apple.Notes", heard: "extra", spelling: "Extra"), into: full) == .full, "an app at its cap refuses a new one")
    check(CorrectionLearning.learn(.init(app: "com.apple.Notes", heard: words[0], spelling: "Other"), into: full) == .saved, "an app at its cap still replaces one")
    check(CorrectionLearning.learn(.init(app: "com.apple.mail", heard: "extra", spelling: "Extra"), into: full) == .saved, "another app is not held back")
    // Whole record cap.
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    var many: [MemorySnapshot.Correction] = []
    var index = 0
    while many.count < MemorySnapshot.maxCorrections {
        let app = "com.example.app\(index / CorrectionLearning.perAppLimit)"
        let word = "w" + String(letters[(index / 26) % 26]) + String(letters[index % 26])
        many.append(.init(app: app, heard: word, spelling: "W"))
        index += 1
    }
    let packed = FakeSink(many)
    check(CorrectionLearning.learn(.init(app: "com.example.fresh", heard: "zzz", spelling: "Z"), into: packed) == .full && packed.writes == 0, "the whole record at its cap refuses a new one")
    // What reaches the store is the three strings and nothing else.
    check(Mirror(reflecting: record).children.compactMap(\.label).sorted() == ["app", "heard", "spelling"], "a record holds only app, heard and spelling")
}

private func checkForget() {
    for phrase in ["Proxa, forget everything", "proxa forget everything", "Proxa forget everything.", "PROXA, Forget Everything!"] {
        check(ForgetEverything.matches(phrase), "matches \(phrase)")
        check(ForgetEverything.shouldAsk(phrase, enabled: true, source: .microphone, meetingLive: false), "asks for \(phrase)")
    }
    for phrase in ["forget everything", "Proxy forget everything", "Proxa, forget everything now", "Proxa, forget everything about Bob",
                   "Proxa forget", "I said Proxa forget everything", "Proxa, please forget everything", "Proxa, forget my spelling",
                   "Proxa, forget everything and delete files", "", "Proxa forget everything\nProxa forget everything"] {
        check(!ForgetEverything.matches(phrase), "does not match \(phrase.replacingOccurrences(of: "\n", with: " "))")
    }
    let phrase = "Proxa, forget everything"
    check(!ForgetEverything.shouldAsk(phrase, enabled: false, source: .microphone, meetingLive: false), "key off never asks")
    check(!ForgetEverything.shouldAsk(phrase, enabled: true, source: .meeting, meetingLive: false), "meeting audio never asks")
    check(!ForgetEverything.shouldAsk(phrase, enabled: true, source: .screen, meetingLive: false), "screen text never asks")
    check(!ForgetEverything.shouldAsk(phrase, enabled: true, source: .microphone, meetingLive: true), "a live meeting never asks")
    for text in [ForgetEverything.title, ForgetEverything.detail(.init()), ForgetEverything.confirm, LoginOffer.title, LoginOffer.detail, LoginOffer.skipNote] {
        check(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "no dashes in card wording")
    }
}

private func checkForgetOptions() {
    let both = ForgetEverything.Options()
    check(both.spellings && both.history, "both boxes are ticked by default")
    check(ForgetEverything.targets(both) == [.memoryFile, .spellings, .history], "default deletes the memory file, spellings and history")
    check(ForgetEverything.targets(.init(spellings: false, history: true)) == [.memoryFile, .history], "history only")
    check(ForgetEverything.targets(.init(spellings: true, history: false)) == [.memoryFile, .spellings], "spellings only")
    check(ForgetEverything.targets(.init(spellings: false, history: false)) == [.memoryFile], "neither box leaves only the memory file")
    for options in [both, .init(spellings: false, history: true), .init(spellings: true, history: false), .init(spellings: false, history: false)] {
        check(ForgetEverything.targets(options).first == .memoryFile, "the memory file is always included")
        let words = ForgetEverything.detail(options)
        check(words.hasSuffix("This cannot be undone."), "the card says it cannot be undone")
        check(!words.contains("\u{2014}") && !words.contains("\u{2013}"), "no dashes in the card detail")
    }
    check(ForgetEverything.detail(.init(spellings: false, history: false)).contains("kept"), "unticked boxes say the data is kept")
    check(ForgetEverything.detail(both).contains("saved spellings") && ForgetEverything.detail(both).contains("activity history"), "ticked boxes name both")
    check(ForgetEverything.spellingsLabel == "Also delete my saved spellings", "spellings label")
    check(ForgetEverything.historyLabel == "Also delete the seven-day activity history", "history label")
    check(ForgetEverything.notice([(.memoryFile, true)]).contains("every saved meeting"), "memory only notice names saved meetings")
    check(ForgetEverything.notice([(.memoryFile, true)]).hasSuffix("Your saved spellings were kept."), "memory only notice says the spellings were kept")
    check(ForgetEverything.notice([(.memoryFile, true), (.history, true)]).hasSuffix("Your saved spellings were kept."), "a kept spellings note when history goes")
    check(ForgetEverything.detail(.init(spellings: false, history: true)).contains("Saved meetings are still deleted"), "the card says meetings go even when spellings are kept")
    for options in [both, .init(spellings: false, history: false)] {
        check(ForgetEverything.detail(options).contains("saved meeting"), "the card says saved meetings go with the memory file")
    }
    let all: [(target: ForgetEverything.Target, removed: Bool)] = [(.memoryFile, true), (.spellings, true), (.history, true)]
    check(ForgetEverything.notice(all) == "Forgot the memory file (with saved meetings), saved spellings and the activity history.", "all done notice")
    let partial: [(target: ForgetEverything.Target, removed: Bool)] = [(.memoryFile, true), (.spellings, false), (.history, true)]
    check(ForgetEverything.notice(partial) == "Some could not be removed: saved spellings.", "a failure is named")
    let none: [(target: ForgetEverything.Target, removed: Bool)] = [(.memoryFile, false), (.history, false)]
    check(ForgetEverything.notice(none) == "Some could not be removed: the memory file (with saved meetings) and the activity history." + MeetingSaveWording.forgetRetry, "two failures are named")
    // Forgetting is still only proposed by the exact spoken phrase, and meeting audio still cannot ask.
    check(!ForgetEverything.shouldAsk("Proxa, forget everything", enabled: true, source: .meeting, meetingLive: false), "meeting audio still cannot ask")
}

private func checkLoginOffer() {
    for state in LoginItemState.allCases {
        check(LoginOffer.shows(state) == (state == .off || state == .notFound), "login offer shows for \(state) only when it can help")
        check(!LoginOffer.note(after: state).isEmpty, "a note for \(state)")
    }
}
