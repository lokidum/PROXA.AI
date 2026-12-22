import Foundation

func checkUpdateUnknownLaunches() {
    var count = 0
    var shown = [Bool]()
    for unknown in [true, true, true, true] {
        count = UpdateUnknownLaunches.next(count, unknown: unknown)
        shown.append(UpdateUnknownLaunches.shouldShow(count))
    }
    check(shown == [false, false, true, true], "the line appears at the third unknown launch in a row, not before")
    check(UpdateUnknownLaunches.next(count, unknown: false) == 0 && !UpdateUnknownLaunches.shouldShow(0), "one known launch clears it")
    check(UpdateUnknownLaunches.next(2, unknown: false) == 0, "an interrupted run starts again from none")
    check(UpdateUnknownLaunches.limit == 3, "three launches")
    let line = UpdateUnknownLaunches.line
    check(line.contains("could not be checked") && line.contains("nothing was changed"), "the line says what happened and that nothing changed")
    check(!line.contains("\u{2014}") && !line.contains("\u{2013}"), "no long dash in the line")
    let source = (try? String(contentsOfFile: "apps/macos/UpdateController.swift", encoding: .utf8)) ?? ""
    check(source.contains("await engine.sweepInBackground()") && !source.contains("engine.sweep()"), "launch sweeps off the main thread")
    check(source.contains("UpdateUnknownLaunches.line") && source.contains("controller.couldNotCheck"), "Settings shows the line")
}
