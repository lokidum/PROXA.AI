import Foundation

func checkNetworkStatus() {
    // The bubble shows offline only for an unsatisfied path, as the old handler did.
    let table: [(NetworkSnapshot.Reachability, Bool, Bool, Bool)] = [
        (.satisfied, false, false, false),
        (.satisfied, true, false, false),
        (.satisfied, false, true, false),
        (.unsatisfied, false, false, true),
        (.unsatisfied, true, true, true),
        (.requiresConnection, false, false, false),
    ]
    for (reach, expensive, constrained, offline) in table {
        let snapshot = NetworkSnapshot(reachability: reach, expensive: expensive, constrained: constrained)
        check(snapshot.offline == offline, "offline is true only for an unsatisfied path: \(reach)")
        check(snapshot.expensive == expensive && snapshot.constrained == constrained, "the cost flags pass through unchanged")
    }

    var roster = NetworkRoster()
    check(roster.isEmpty, "a new roster is empty")
    let first = roster.add()
    check(first.start && roster.count == 1, "the first listener starts the monitor")
    let second = roster.add()
    check(!second.start && roster.count == 2 && second.id != first.id, "a second listener shares the running monitor")
    check(!roster.remove(first.id) && roster.count == 1, "removing one of two keeps the monitor running")
    check(!roster.remove(first.id) && roster.count == 1, "removing the same listener twice changes nothing")
    check(!roster.remove(999) && roster.count == 1, "removing an unknown listener changes nothing")
    check(roster.remove(second.id) && roster.isEmpty, "the last listener leaving stops the monitor")
    check(!roster.remove(second.id), "a stopped roster is not stopped twice")
    let again = roster.add()
    check(again.start && again.id != first.id && again.id != second.id, "a later listener restarts the monitor with a fresh id")
}
