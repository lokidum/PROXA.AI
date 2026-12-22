import Foundation

func checkSaveDebounce() {
    var wait = SaveDebounce(delay: 1, maxWait: 10)
    check(!wait.dirty && wait.wait(at: 0) == nil && !wait.due(at: 100), "nothing waiting means nothing due")
    wait.changed(at: 0)
    check(wait.dirty && wait.wait(at: 0) == 1 && !wait.due(at: 0.5), "a change waits for a quiet moment")
    check(wait.due(at: 1) && wait.due(at: 5), "a quiet second makes the save due")
    wait.changed(at: 0.9)
    check(!wait.due(at: 1.5) && wait.due(at: 1.9), "a newer change pushes the save back")
    wait.saved()
    check(!wait.dirty && wait.wait(at: 9) == nil, "a save clears the wait")

    var steady = SaveDebounce(delay: 1, maxWait: 10)
    var t = 0.0
    steady.changed(at: t)
    while t < 9.5 {
        t += 0.5
        steady.changed(at: t)
    }
    check(!steady.due(at: 9.5), "a steady stream keeps waiting")
    check(steady.due(at: 10), "a steady stream is still written by the maximum wait")
    check((steady.wait(at: 10) ?? 1) <= 0, "the wait is zero or less at the maximum")
    steady.saved()
    steady.changed(at: 20)
    check(steady.wait(at: 20) == 1, "the maximum is counted from the first unsaved change after a save")

    check(ActivityLimit.records == 2000, "the history cap is 2,000 records")
    check(ActivityLimit.excess(0) == 0 && ActivityLimit.excess(2000) == 0, "a list at the cap loses nothing")
    check(ActivityLimit.excess(2001) == 1 && ActivityLimit.excess(2600) == 600, "a list past the cap loses its oldest")
    var list = Array(0..<2000)
    for n in 0..<50 {
        list.insert(n + 5000, at: 0)
        let drop = ActivityLimit.excess(list.count)
        if drop > 0 { list.removeLast(drop) }
    }
    check(list.count == 2000 && list.first == 5049 && list.last == 1949, "adding keeps the newest 2,000, newest first")

    let words = (try? String(contentsOfFile: "apps/macos/Words.swift", encoding: .utf8)) ?? ""
    check(words.contains("scheduleActivitySave()") && !words.contains("if historyStore != nil { persistActivity() }"),
          "a command is stored on a debounce, never on every command")
    let main = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
    let terminate = main.components(separatedBy: "func applicationWillTerminate").dropFirst().first?.components(separatedBy: "\n").first ?? ""
    check(terminate.contains("persistActivity()"), "quitting stores the history")
    check(main.contains("Task { @MainActor in self?.persistActivity(); self?.expireSavedMeetings() }"), "the hourly timer stores the history")
    check(main.contains("hourly.tolerance = 300"), "the hourly timer has a tolerance")
    let history = (try? String(contentsOfFile: "apps/macos/ActivityHistory.swift", encoding: .utf8)) ?? ""
    check(history.contains("settle()") && history.contains("fire.tolerance"), "a save clears the wait and the debounce timer has a tolerance")
    let updates = (try? String(contentsOfFile: "apps/macos/UpdateController.swift", encoding: .utf8)) ?? ""
    check(updates.contains("hourly.tolerance = 300") && updates.contains("first.tolerance = 30"), "the update timers have a tolerance")
}
