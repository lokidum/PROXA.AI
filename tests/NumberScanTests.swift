import Foundation

/// "Proxa, scan numbers": a switch scan over the numbers showing (core/SwitchScan.swift, core/PackScan.swift). A stop
/// only moves the highlight. Choosing one asks for that one number, and only while the scan still walks exactly the
/// numbers showing. Hostile cases first: ended numbers, a turned page, a stop that is not the one highlighted, a
/// person's file, and Exit.
func checkNumberScanStart() {
    checkScanPhrase()
    checkScanChoice()
    checkScanPackOrder()
    checkCardSwitch()
}

/// The review card after a scan choice, answered by the switch (core/CardSwitch.swift).
private func checkCardSwitch() {
    check(CardSwitch(opened: 10, deadline: 10, speed: 2) == nil && CardSwitch(opened: 10, deadline: 30, speed: 0) == nil &&
          CardSwitch(opened: 10, deadline: 30, speed: .nan) == nil, "a card scan needs time and a speed")
    guard let fresh = CardSwitch(opened: 10, deadline: 30, speed: 2) else { return check(false, "a card scan") }
    check(CardSwitch.order == [.cancel, .proceed], "Cancel first, then Continue")
    // Cancel is the default: a fresh press as soon as the card shows declines.
    var card = fresh
    check(card.stop == .cancel, "the card opens on Cancel")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 10.4, now: 10.5) == .answer(false), "a fresh press on Cancel declines")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 11, now: 11) == .consume, "a card is answered once")
    // A held key: its repeats and its release answer nothing, whatever is highlighted.
    card = fresh
    check(card.key(down: true, repeating: true, bare: true, timestamp: 10.5, now: 10.5) == .consume, "a repeat is consumed")
    card.advance(now: 12)
    check(card.stop == .proceed, "the highlight moves to Continue")
    check(card.key(down: true, repeating: true, bare: true, timestamp: 12.5, now: 12.5) == .consume, "a held key never continues")
    check(card.key(down: false, repeating: false, bare: true, timestamp: 13, now: 13) == .consume, "a release is consumed")
    check(card.key(down: true, repeating: false, bare: false, timestamp: 13.1, now: 13.1) == .consume, "a press with a modifier is consumed and answers nothing")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 13.2, now: 13.2) == .answer(true), "a fresh press on Continue continues")
    // The press that chose the number, or one queued before the highlight moved, answers nothing.
    card = fresh
    check(card.key(down: true, repeating: false, bare: true, timestamp: 9.8, now: 10.1) == .consume, "the press that chose the number answers nothing")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 10, now: 10.1) == .consume, "a press at the very moment of the highlight answers nothing")
    card.advance(now: 12)
    check(card.key(down: true, repeating: false, bare: true, timestamp: 11.9, now: 12.05) == .consume, "a press queued under Cancel never continues")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 13, now: 12.5) == .consume, "a timestamp from the future answers nothing")
    // The highlight walks Cancel, Continue, Cancel; it never stops on Continue on its own.
    card = fresh
    var seen = [CardSwitch.Stop]()
    for step in 1...4 { card.advance(now: 10 + Double(step) * 2); seen.append(card.stop) }
    check(seen == [.proceed, .cancel, .proceed, .cancel], "the highlight takes turns")
    // Expiry: with no press the card answers nothing, and nothing moves or answers after the deadline.
    card = fresh
    check(!card.advance(now: 30) && card.stop == .cancel, "nothing moves at the deadline")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 29.9, now: 30) == .consume, "a press read at the deadline answers nothing")
    check(card.key(down: true, repeating: false, bare: true, timestamp: 31, now: 31) == .consume, "a press after the deadline answers nothing")
    check(!card.answered, "an expired card was never answered")
    check(!card.advance(now: 9), "the clock never runs backwards")
    // The dialog read's shape rules, as values.
    typealias H = PackWebDialog
    check(H.hidden(.plain, children: 3) == .walk && H.hidden(.plain, children: 0) == .leaf, "a plain hidden subtree is walked for shape, not refused")
    check(H.hidden(.dialog, children: 0) == .refuse && H.hidden(.dialog, children: 4) == .refuse, "a dialog in a hidden subtree refuses")
    check(H.hidden(.frame, children: 0) == .refuse && H.hidden(.refused, children: 2) == .refuse, "a frame, object or embed in a hidden subtree refuses")
    check(H.hidden(.plain, children: -1) == .refuse, "a hidden child count that cannot be read refuses")
    for (role, sub, tag) in [("AXGroup", "", "iframe"), ("AXGroup", "", "object"), ("AXGroup", "", "embed"), ("AXGroup", "", "frame"), ("AXWebArea", "AXFrame", "")] {
        check(H.hidden(H.kind(role: role, subrole: sub, tag: tag, modal: false), children: 0) == .refuse, "hidden " + tag + sub + " refuses")
    }
    check(H.hidden(H.kind(role: "AXGroup", subrole: "AXApplicationDialog", tag: "", modal: false), children: 2) == .refuse, "a hidden ARIA dialog refuses")
    check(PackWebDialog.nodeBudget == 4096 && PackWebDialog.settleWait == .seconds(2), "the dialog read's budget and wait")
}

private let scanWindow = ScreenBinding.Window(id: 12, bounds: CGRect(x: 0, y: 0, width: 1200, height: 800))

private func session(_ labels: [String], bundle: String = "com.apple.FinalCut", host: String? = nil,
                     source: ScreenSnapshot.Source = .ax) -> NumberOverlay.Session? {
    var items = [ScreenSnapshot.Element]()
    for (index, name) in labels.enumerated() {
        let frame = CGRect(x: 120 + (index % 10) * 60, y: 140 + (index / 10) * 50, width: 50, height: 30)
        items.append(ScreenSnapshot.Element(role: .button, label: name, enabled: true, focused: false, frame: frame, source: source, path: [index]))
    }
    guard let snapshot = ScreenSnapshot(app: "App", bundle: bundle, pid: 6, window: scanWindow, host: host, candidates: items, partial: false) else { return nil }
    return NumberOverlay.Session(snapshot: snapshot, items: NumberOverlay.select(snapshot), now: 0)
}

private func library(user: [(name: String, data: Data)] = []) -> PackLibrary {
    var files = [(name: String, data: Data)]()
    let folder = FileManager.default.currentDirectoryPath + "/packs/apps"
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() where name.hasSuffix(".json") {
        if let data = FileManager.default.contents(atPath: folder + "/" + name) { files.append((name, data)) }
    }
    return PackRegistry.build(bundled: files, user: user)
}

private func checkScanPhrase() {
    typealias O = NumberOverlay
    for phrase in ["scan numbers", "Scan numbers", "scan the numbers", "scan numbers please"] {
        check(O.parse(phrase, showing: true) == .scan && O.parse(phrase, showing: false) == .scan, "the scan phrase: " + phrase)
        check(DefaultCommand.parse(phrase, numbersShowing: true) == .numbers(.scan), "a fixed numbers command: " + phrase)
    }
    for near in ["scan numbers now", "scan number", "please scan numbers", "scan numbers and click 4", "scan 4"] {
        check(O.parse(near, showing: true) != .scan, "a near miss does not start a scan: " + near)
    }
    check(!O.isClean("scan numbers"), "the scan phrase is never a clean press")
    check(SafariWeb.spoken("scan numbers", enabled: false, numbersShowing: true) == .untouched, "a scan reads no app, so the Safari gate leaves it")
    for line in [O.scanNotNow, O.scanNoChoice] {
        check(!line.contains("\u{2013}") && !line.contains("\u{2014}"), "a scan line has no dash")
    }
}

private func checkScanChoice() {
    guard var showing = session(["Options", "Play", "Pause", "Zoom"]), var scan = SwitchScan(numbers: showing) else {
        return check(false, "a numbers scan")
    }
    check(scan.walks(showing), "the scan walks the numbers it was made from")
    check(scan.target == .control(1) && scan.numberChosen(.control(1), session: showing) == 1, "the highlighted stop asks for its number")
    check(scan.numberChosen(.control(2), session: showing) == nil, "a stop that is not highlighted asks for nothing")
    check(scan.numberChosen(.exit, session: showing) == nil, "Exit is never a number")
    scan.advance()
    check(scan.numberChosen(.control(2), session: showing) == 2, "the next stop")
    for _ in 0..<3 { scan.advance() }
    check(scan.target == .exit && scan.numberChosen(.exit, session: showing) == nil, "the scan's own Exit stop is last and unchanged")
    scan.advance()
    check(scan.target == .control(1), "the scan wraps to the first stop")
    check(scan.numberChosen(.control(1), session: nil) == nil && !scan.walks(nil), "no numbers showing, no choice")
    // Another showing of the same controls is not this scan's.
    if let other = session(["Options", "Play", "Pause", "Zoom"]) {
        check(!scan.walks(other) && scan.numberChosen(.control(1), session: other) == nil, "another showing asks for nothing")
    }
    // Numbers that ended, for any reason, end every choice.
    var ended = showing
    ended.note(.scroll)
    check(!scan.walks(ended) && scan.numberChosen(.control(1), session: ended) == nil, "ended numbers ask for nothing")
    // A page turn changes every number, so the scan made for the first page chooses nothing on the second.
    let many = (0..<120).map { "Button" + String(UnicodeScalar(97 + $0 % 26)!) + String(UnicodeScalar(97 + $0 / 26)!) }
    if var paged = session(many), paged.pages > 1, let first = SwitchScan(numbers: paged) {
        check(first.walks(paged), "the first page")
        _ = paged.turn(forward: true, now: 1)
        check(!first.walks(paged) && first.numberChosen(.control(1), session: paged) == nil, "a turned page asks for nothing")
        check(SwitchScan(numbers: paged)?.numbersPage == 1, "a new scan walks the new page")
    }
    // A panels, app or window scan never asks for a number.
    check(SwitchScan().numberChosen(.control(1), session: showing) == nil && !SwitchScan().walks(showing), "the panel scan has no numbers")
    check(SwitchScan(rows: 3).numberChosen(.control(1), session: showing) == nil, "a first run scan has no numbers")
    showing.touch(now: 5)
    check(scan.walks(showing), "activity keeps the same showing")
}

private func checkScanPackOrder() {
    let trusted = library().trusted
    // The front app's bundled notes order the scan; without notes the order is exactly as drawn.
    guard let editor = session(["Options", "Next Frame", "Play", "Pause"]) else { return check(false, "an editor scan") }
    let pack = PackScan.pack(bundle: editor.bundle, host: editor.host, in: trusted)
    check(pack?.id == "final-cut-pro", "the numbered window's bundle finds the editor's notes")
    var ordered = SwitchScan(numbers: editor, pack: pack)
    var seen = [SwitchTarget]()
    for _ in 0..<5 { if let target = ordered?.target { seen.append(target) }; ordered?.advance() }
    check(seen == [.control(3), .control(4), .control(2), .control(1), .exit], "Play, Pause and Next Frame first, the rest as drawn, then Exit")
    check(ordered?.numberChosen(.control(3), session: editor) == 3, "the first stop is Play's own number")
    // Canva in Chrome, by its page host: Share and Download are scanned last, never removed.
    if let canva = session(["Share", "Text", "Download"], bundle: "com.google.Chrome", host: "www.canva.com", source: .web) {
        let canvaPack = PackScan.pack(bundle: canva.bundle, host: canva.host, in: trusted)
        check(canvaPack?.id == "canva", "a Canva page finds the Canva notes")
        var walk = SwitchScan(numbers: canva, pack: canvaPack)
        var stops = [SwitchTarget]()
        for _ in 0..<4 { if let target = walk?.target { stops.append(target) }; walk?.advance() }
        check(stops == [.control(2), .control(1), .control(3), .exit], "skipped controls go last and stay reachable")
    } else { check(false, "a Canva scan") }
    // No pack, or a pack with no scan notes, is exactly today's order.
    if let plain = session(["One", "Two"], bundle: "com.apple.TextEdit") {
        check(PackScan.pack(bundle: plain.bundle, host: nil, in: trusted) == nil, "no notes for TextEdit")
        check(SwitchScan(numbers: plain, pack: nil) == SwitchScan(numbers: plain), "no pack is the old scan")
    }
}
