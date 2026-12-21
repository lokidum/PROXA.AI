import Foundation

/// Fixed event names only. No app identifiers, queries, document contents or undo handles.
@MainActor final class ActivityHistory {
    private let preferences: UserDefaults
    private let key = "proxa.events.v1"
    private struct Record: Codable {
        let date: Date
        let event: ActivityItem.Event
    }
    init(_ preferences: UserDefaults) { self.preferences = preferences }
    var enabled: Bool {
        get { preferences.object(forKey:"proxa.history.enabled") as? Bool ?? true }
        set {
            preferences.set(newValue,forKey:"proxa.history.enabled")
            if !newValue { preferences.removeObject(forKey:key) }
        }
    }
    /// Removes every stored event now. Used by "Forget everything" when the person ticked the history box.
    func clear() { preferences.removeObject(forKey:key) }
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
        let cutoff = now.addingTimeInterval(-7*86400)
        let retained = enabled ? Array(items.lazy.filter { $0.date > cutoff && $0.date <= now }.prefix(2000)) : []
        if retained.isEmpty { preferences.removeObject(forKey:key) }
        else if let data = try? JSONEncoder().encode(retained.map { Record(date:$0.date,event:$0.event) }) {
            preferences.set(data,forKey:key)
        }
        return retained
    }
}

@MainActor extension App {
    func persistActivity() {
        if let historyStore { model.activity = historyStore.save(model.activity) }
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
        store.enabled = false
        precondition(store.load().isEmpty && store.save([fresh]).isEmpty)
        store.enabled = true
        precondition(store.load().isEmpty)
    }
}
