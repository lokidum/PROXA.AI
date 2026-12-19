import Foundation

func runSwitchScanTests() {
    for command in ["Scan window controls.", "Scan TextEdit controls", "Scan Text Edit controls"] {
        check(Command.parse(command) == .scanWindow, "explicit scan entry")
    }
    for command in ["scan window controls then press zoom", "scan all controls", "scan window controls and send"] {
        check(Command.parse(command) == nil, "reject unsupported or chained scan commands")
    }
    var scan = SwitchScan()
    check(scan.speed == 2 && !scan.paused && scan.target == .panel(.draft), "default scan")
    let order: [SwitchTarget] = [.panel(.draft), .panel(.words), .panel(.activity), .panel(.commands),
                                 .panel(.settings), .speed, .pause, .exit]
    for target in order + order {
        check(scan.target == target, "scan order wraps")
        var frozen = scan
        frozen.togglePause()
        for _ in 0..<3 { frozen.advance() }
        check(frozen.paused && frozen.target == target, "pause holds the current target")
        frozen.togglePause()
        check(!frozen.paused && frozen.target == .panel(.draft) && frozen.speed == 2, "resume starts at Draft")
        scan.advance()
    }
    for value in [Int.min, -1, 0, 4, 6, Int.max] {
        check(SwitchScan(speed: value).speed == 2, "invalid speed safely defaults")
    }
    scan = SwitchScan(speed: 1)
    for expected in [2, 3, 5, 1, 2] {
        for _ in 0..<5 { scan.advance() }
        check(scan.target == .speed, "speed follows settings")
        scan.changeSpeed()
        check(scan.target == .panel(.draft) && scan.speed == expected, "cycle seconds and reset highlight")
        check(SwitchScan(speed: expected) == scan, "restore supported speed")
    }
    scan.togglePause()
    scan.changeSpeed()
    scan.advance()
    check(scan.paused && scan.speed == 3 && scan.target == .panel(.draft), "speed change does not resume")

    check(scan.windowID == nil && scan.windowChoices.isEmpty, "panel scan has no document target")
    let zoom = CGRect(x: 60, y: 50, width: 12, height: 12)
    let minimise = zoom.offsetBy(dx: -20, dy: 0)
    func snapshot(_ frames: [WindowChoice: CGRect]) -> WindowNumbers {
        WindowNumbers(id: UUID(), pid: 42, deadline: 15, frames: frames)
    }
    for frames: [WindowChoice: CGRect] in [[:], [.zoom: .zero], [.zoom: zoom, .minimise: zoom]] {
        check(SwitchScan(window: snapshot(frames)) == nil, "reject malformed window scan")
    }
    for choices: [WindowChoice] in [[.minimise], [.zoom], [.zoom, .minimise]] {
        let window = snapshot(Dictionary(uniqueKeysWithValues: choices.reversed().map { ($0, $0 == .zoom ? zoom : minimise) }))
        var windowScan = SwitchScan(window: window, speed: 5)!
        check(windowScan.windowID == window.id && windowScan.windowChoices == choices, "bind available controls in stable order")
        let rows = choices.map(SwitchTarget.window) + [.exit]
        for row in rows + rows {
            windowScan.changeSpeed()
            windowScan.togglePause()
            check(windowScan.target == row && !windowScan.paused && windowScan.speed == 5, "window scan has only available choices and exit")
            windowScan.advance()
        }
        check(SwitchScan(window: window, speed: 4)?.speed == 2, "window speed uses safe default")
    }

    var key = SwitchKey()
    func edge(_ down: Bool, _ repeating: Bool, _ eligible: Bool) -> SwitchKey.Result {
        key.handle(down: down, repeating: repeating, eligible: eligible)
    }
    check(edge(false, false, true) == .pass, "unmatched release passes")
    check(edge(true, false, false) == .pass, "ordinary typing passes")
    check(edge(true, true, false) == .pass && edge(false, false, false) == .pass, "ordinary repeats pass")
    check(edge(true, false, true) == .select, "one selection on press")
    check(edge(true, true, true) == .consume, "no repeated selection")
    check(edge(true, true, false) == .consume, "repeat cannot type into destination")
    check(edge(false, false, false) == .consume, "release belongs to old page")
    check(edge(false, false, false) == .pass, "only consume one release")
    check(edge(true, true, true) == .consume, "already held as scanner opens")
    check(edge(false, false, false) == .consume, "held repeat owns its release")
    check(edge(true, false, true) == .select && edge(true, false, true) == .select, "recover missing release")
    check(edge(true, false, false) == .pass && edge(false, false, false) == .pass, "fresh typing after lost release")
}
