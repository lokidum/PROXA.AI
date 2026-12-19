import Foundation

/// A dispatched launch can outlive one listening session. Only a specific
/// Canva search may acquire one follow-up, with no raw query or arbitrary URL.
struct DriveLaunch {
    let id: UUID
    let deadline: TimeInterval
    let page: CanvaPage?
    private(set) var requested: Bool
    private(set) var validating = false
    private(set) var chrome: AppIdentity?
    private var closed = false

    init(id: UUID, browser: BrowserCommand?, deadline: TimeInterval) {
        self.id = id
        self.deadline = deadline
        if case .searchCanva(let page, let follow) = browser {
            self.page = page
            requested = follow
        } else {
            page = nil
            requested = false
        }
    }

    mutating func requestFollow(now: TimeInterval) -> Bool {
        guard page != nil, !closed, now < deadline else { return false }
        requested = true
        return true
    }

    /// Pin the first Chrome process and reject switching away and back.
    mutating func acceptsActivation(_ app: AppIdentity?) -> Bool {
        guard !closed else { return false }
        guard page != nil else { return true }
        guard let app, app.pid > 0, app.bundle == "com.google.Chrome",
              app.path == "/Applications/Google Chrome.app",
              chrome == nil || chrome == app else {
            closed = true
            return false
        }
        chrome = app
        return true
    }

    mutating func beginValidation(id: UUID, chrome: AppIdentity, now: TimeInterval) -> Bool {
        guard id == self.id, page != nil, requested, !validating, now < deadline,
              acceptsActivation(chrome) else { return false }
        validating = true
        return true
    }

    mutating func consume(id: UUID, active: AppIdentity?, now: TimeInterval) -> CanvaPage? {
        guard id == self.id, !closed, validating else { return nil }
        closed = true
        guard now < deadline, let chrome, active == chrome else { return nil }
        return page
    }
}
