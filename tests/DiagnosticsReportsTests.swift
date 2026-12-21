import Foundation

func checkDiagnosticsReports() {
    checkDiagnosticsNames()
    checkDiagnosticsRetention()
    checkDiagnosticsScrub()
}

private func checkDiagnosticsNames() {
    // 2026-12-21 03:15:00 UTC
    let stamp = 1_797_822_900
    let name = DiagnosticsReports.fileName(kind: .crash, stamp: stamp)
    check(name == "crash-20261221T031500Z.json", "crash name from the time")
    check(DiagnosticsReports.fileName(kind: .hang, stamp: stamp, sequence: 3) == "hang-20261221T031500Z-3.json", "sequence suffix")
    check(DiagnosticsReports.fileName(kind: .hang, stamp: stamp, sequence: 1) == "hang-20261221T031500Z.json", "first report has no suffix")
    let parsed = DiagnosticsReports.parse(name)
    check(parsed == DiagnosticsReports.Name(kind: .crash, stamp: stamp, sequence: 1), "name round trips")
    let second = DiagnosticsReports.parse("hang-20261221T031500Z-2.json")
    check(second?.sequence == 2 && second?.kind == .hang, "suffix round trips")
    let bad = ["notes.json", "crash.json", "crash-20261221T031500Z.txt", "crash-20261340T031500Z.json",
               "crash-20261221T031500Z-1.json", "crash-20261221T031500Z-02.json", "crash-20261221T031500Z-x.json",
               "cpu-20261221T031500Z.json", "crash-2026-12-21.json", ".DS_Store", "", "crash-20261221T256100Z.json"]
    for item in bad { check(DiagnosticsReports.parse(item) == nil, "not ours: \(item)") }
    let later = DiagnosticsReports.freshName(kind: .crash, stamp: stamp, existing: [name])
    check(later == "crash-20261221T031500Z-2.json", "second report in a second gets a suffix")
    let third = DiagnosticsReports.freshName(kind: .crash, stamp: stamp, existing: [name, later])
    check(third == "crash-20261221T031500Z-3.json", "third report gets the next suffix")
    check(DiagnosticsReports.freshName(kind: .hang, stamp: stamp, existing: [name]) == "hang-20261221T031500Z.json", "other kind is free")
    check(DiagnosticsReports.fits(byteCount: 1) && !DiagnosticsReports.fits(byteCount: 0), "empty report refused")
    check(DiagnosticsReports.fits(byteCount: DiagnosticsReports.maxBytes) && !DiagnosticsReports.fits(byteCount: DiagnosticsReports.maxBytes + 1), "size cap")
}

private func checkDiagnosticsRetention() {
    let base = 1_797_822_900
    var names: [String] = []
    for index in 0..<12 {
        let kind: DiagnosticsReports.Kind = index % 2 == 0 ? .crash : .hang
        names.append(DiagnosticsReports.fileName(kind: kind, stamp: base + index * 60))
    }
    check(DiagnosticsReports.cap == 10, "cap is ten")
    let removed = DiagnosticsReports.excess(names: names.shuffled())
    check(removed.count == 2, "twelve files leave two to remove")
    check(removed == [names[0], names[1]], "the oldest two go first, whatever the listing order")
    check(DiagnosticsReports.excess(names: Array(names.prefix(10))).isEmpty, "exactly ten is kept")
    check(DiagnosticsReports.excess(names: []).isEmpty, "empty folder")
    check(DiagnosticsReports.excess(names: names, limit: 0).count == 12, "limit zero removes all of ours")
    check(DiagnosticsReports.excess(names: names, limit: -3).count == 12, "negative limit is zero")

    let sameSecond = [DiagnosticsReports.fileName(kind: .crash, stamp: base, sequence: 2),
                      DiagnosticsReports.fileName(kind: .crash, stamp: base, sequence: 1)]
    check(DiagnosticsReports.excess(names: sameSecond, limit: 1) == [sameSecond[1]], "sequence orders within a second")

    let mixed = names + ["notes.txt", "README", "crash-latest.json"]
    let both = DiagnosticsReports.excess(names: mixed)
    check(Set(both) == Set(removed), "files that are not ours are never counted or removed")
    check(DiagnosticsReports.ours(names: mixed).count == 12, "delete lists only our files")
    check(!DiagnosticsReports.ours(names: mixed).contains("notes.txt"), "delete skips a person's file")
}

private func checkDiagnosticsScrub() {
    let inner: [String: Any] = ["objectiveCexceptionReason": ["composedMessage": "Could not open Dear Jane"],
                                "signal": "11", "exceptionType": "1"]
    let tree: [String: Any] = ["callStackPerThread": true, "callStacks": [["threadAttributed": true]]]
    let source: [String: Any] = ["callStackTree": tree, "diagnosticMetaData": inner,
                                 "freeText": "typed words", "applicationVersion": "0.119.2"]
    let result = DiagnosticsReports.scrub(source)
    check(Set(result.keys) == DiagnosticsReports.keptKeys, "only the stack and metadata survive")
    let meta = result["diagnosticMetaData"] as? [String: Any]
    check(meta?["signal"] as? String == "11", "metadata is kept")
    check(meta?["objectiveCexceptionReason"] == nil, "exception reason text is removed")
    let data = (try? JSONSerialization.data(withJSONObject: result)) ?? Data()
    let text = String(decoding: data, as: UTF8.self)
    check(!text.contains("Jane") && !text.contains("typed words"), "no free text in the saved report")
    check(DiagnosticsReports.scrub([:]).isEmpty, "empty diagnostic stays empty")
}
