import Foundation

/// Fixed event names only. No app identifiers, queries, document contents or undo handles.
@MainActor final class ActivityHistory {
    private let preferences: UserDefaults
    private let key = "proxa.events.v1"
    private struct Record: Codable {
        let date: Date
        let event: ActivityItem.Event
    }
    private var debounce = SaveDebounce()
    private var timer: Timer?
    private var write: (() -> Void)?
    init(_ preferences: UserDefaults) { self.preferences = preferences }

    /// A change happened. The write waits for a quiet moment (SaveDebounce) instead of encoding and storing
    /// up to 2,000 records on every command. `write` must call `save`, which clears the wait.
    func changed(write: @escaping () -> Void) {
        self.write = write
        debounce.changed(at: ProcessInfo.processInfo.systemUptime)
        arm()
    }

    var unsaved: Bool { debounce.dirty }

    private func arm() {
        timer?.invalidate()
        guard let seconds = debounce.wait(at: ProcessInfo.processInfo.systemUptime) else { timer = nil; return }
        let fire = Timer(timeInterval: max(0.05, seconds), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.fire() }
        }
        fire.tolerance = 0.25
        RunLoop.main.add(fire, forMode: .common)
        timer = fire
    }

    private func fire() {
        timer = nil
        guard debounce.dirty else { return }
        if debounce.due(at: ProcessInfo.processInfo.systemUptime) { write?() } else { arm() }
    }

    /// Drops a waiting write. Called by `save`, which has just stored everything.
    private func settle() {
        timer?.invalidate()
        timer = nil
        debounce.saved()
    }
    var enabled: Bool {
        get { preferences.object(forKey:"proxa.history.enabled") as? Bool ?? true }
        set {
            preferences.set(newValue,forKey:"proxa.history.enabled")
            if !newValue {
                settle()
                preferences.removeObject(forKey:key)
            }
        }
    }
    /// Removes every stored event now. Used by "Forget everything" when the person ticked the history box.
    func clear() {
        settle()
        preferences.removeObject(forKey:key)
    }
    func load(now:Date = Date()) -> [ActivityItem] {
        guard enabled, let data = preferences.data(forKey:key), data.count < 1_000_000,
              let records = try? JSONDecoder().decode([Record].self,from:data) else {
            preferences.removeObject(forKey:key)
            return []
        }
        let items = records.map { ActivityItem(date:$0.date,event:$0.event,revision:nil) }
        return save(items,now:now)
    }
    @discardableResult func save(_ items:[ActivityItem], now:Date = Date()) -> [ActivityItem] {
        settle()
        let cutoff = now.addingTimeInterval(-7*86400)
        let retained = enabled ? Array(items.lazy.filter { $0.date > cutoff && $0.date <= now }.prefix(ActivityLimit.records)) : []
        if retained.isEmpty { preferences.removeObject(forKey:key) }
        else if let data = try? JSONEncoder().encode(retained.map { Record(date:$0.date,event:$0.event) }) {
            preferences.set(data,forKey:key)
        }
        return retained
    }
}

@MainActor extension App {
    /// Stores the history now: the hourly timer, quitting, opening the history page and every explicit edit.
    func persistActivity() {
        if let historyStore { model.activity = historyStore.save(model.activity) }
    }
    /// A command was noted. Stored on a short debounce, not on every command.
    func scheduleActivitySave() {
        historyStore?.changed { [weak self] in self?.persistActivity() }
    }
    func checkHistory() {
        let suite = "co.nunik.proxa.history.test." + UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        let store = ActivityHistory(prefs)
        let now = Date()
        let fresh = ActivityItem(date:now,event:.opened,revision:UUID())
        let expired = ActivityItem(date:now.addingTimeInterval(-7*86400),event:.stopped,revision:nil)
        store.save([fresh,expired],now:now)
        let rows = store.load(now:now)
        precondition(rows.count == 1 && rows[0].revision == nil && rows[0].event == .opened)
        store.changed { }
        precondition(store.unsaved)
        store.save([fresh],now:now)
        precondition(!store.unsaved)
        store.enabled = false
        precondition(store.load().isEmpty && store.save([fresh]).isEmpty)
        store.enabled = true
        precondition(store.load().isEmpty)
    }
}
