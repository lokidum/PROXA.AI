func runSwitchScanTests() {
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
