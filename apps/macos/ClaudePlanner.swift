import Foundation

// The optional cloud planner (B4). Off by default and never silent: the plan loop reaches it only through
// `PlannerRouter.resolve(cloud:context:)`, and every request waits for a click on its own preview card.
// It returns untrusted text like every other planner. `AgentPlan` parses it with the strict decoder and
// every executor gate still applies, so Claude can only ever propose one step from the closed vocabulary.
// Nothing here logs a goal, a snapshot or a reply.

struct CloudHTTPRequest: Sendable {
    let url: URL
    let headers: [String: String]
    let body: Data
}

struct CloudHTTPResponse: Sendable {
    let status: Int
    let body: Data
}

/// The network, injected. The app uses URLSession; the checks use a fake and never open a socket.
protocol CloudTransport: Sendable {
    func send(_ request: CloudHTTPRequest, timeout: Duration) async throws -> CloudHTTPResponse
}

/// The API key, injected. The app reads the Keychain; the checks use a fake and never touch it.
protocol CloudKeyProvider: Sendable {
    var exists: Bool { get }
    func read() -> String?
}

/// Shows the preview and waits for a click. True only for a real click on Send.
protocol CloudApproval: Sendable {
    func approve(_ preview: CloudPreview) async -> Bool
}

protocol CloudSwitches: Sendable {
    var on: Bool { get }
    var never: Bool { get }
    var model: String { get }
}

/// The real switches: the experimental flag (which also needs the agent loop on), the never switch, the model id.
struct DefaultsCloudSwitches: CloudSwitches {
    var on: Bool { ExperimentalFlags.effective(CloudKeys.enabled) }
    var never: Bool { UserDefaults.standard.bool(forKey: CloudKeys.never) }
    var model: String {
        let stored = UserDefaults.standard.string(forKey: CloudKeys.model) ?? ""
        return CloudModels.valid(stored) ? stored : CloudModels.defaultID
    }
}

/// Requests and tokens as the API reported them, for this run of the app only. Never written to disk.
final class CloudUsage: @unchecked Sendable {
    static let shared = CloudUsage()
    private let lock = NSLock()
    private var requests = 0, input = 0, output = 0

    func record(_ reply: CloudReply?) {
        lock.lock(); defer { lock.unlock() }
        requests += 1
        if let reply { input += reply.inputTokens; output += reply.outputTokens }
    }

    var totals: (requests: Int, input: Int, output: Int) {
        lock.lock(); defer { lock.unlock() }
        return (requests, input, output)
    }

    var line: String {
        let t = totals
        return "This session: \(t.requests) request\(t.requests == 1 ? "" : "s"), \(t.input) input and \(t.output) output tokens, as the API reported them."
    }
}

/// What the router knows about the task in front of it. `live` is read again before and after the preview.
struct CloudContext: Sendable {
    var explicit = false
    var purpose: CloudPurpose = .agentPlan
    var live: @MainActor @Sendable () -> CloudLive
}

struct CloudLive: Equatable, Sendable {
    var meetingLive = false
    var protectedApp = false
    var privateWindow = false
    var authorised = true
}

/// Transport rules in one place so the checks can run them without a socket.
enum CloudTransportPolicy {
    /// A 200 from the fixed URL, no redirect, and a declared length within the limit.
    static func accepts(status: Int, finalURL: URL?, expectedLength: Int64, requested: URL, limit: Int) -> Bool {
        status == 200 && finalURL == requested && CloudEndpoint.allowed(requested) && expectedLength <= Int64(limit)
    }
}

struct ClaudePlanner: PlannerModel {
    static let limit: Duration = .seconds(12)
    let switches: any CloudSwitches
    let keys: any CloudKeyProvider
    let transport: any CloudTransport
    let approval: any CloudApproval
    let usage: CloudUsage
    var context: CloudContext
    var localAvailable = false

    var name: String { "Claude (cloud)" }

    init(switches: any CloudSwitches, keys: any CloudKeyProvider, transport: any CloudTransport,
         approval: any CloudApproval, usage: CloudUsage = .shared,
         context: CloudContext = CloudContext(live: { CloudLive() })) {
        self.switches = switches
        self.keys = keys
        self.transport = transport
        self.approval = approval
        self.usage = usage
        self.context = context
    }

    func bound(to context: CloudContext, localAvailable: Bool) -> ClaudePlanner {
        var copy = self
        copy.context = context
        copy.localAvailable = localAvailable
        return copy
    }

    func conditions(live: CloudLive, approved: Bool) -> CloudConditions {
        CloudConditions(purpose: context.purpose, switchOn: switches.on, keyPresent: keys.exists, neverOn: switches.never,
                        localAvailable: localAvailable, explicit: context.explicit, meetingLive: live.meetingLive,
                        protectedApp: live.protectedApp, privateWindow: live.privateWindow, authorised: live.authorised,
                        approved: approved)
    }

    /// Cheap and local: no network, no card.
    func available() async -> Bool {
        let live = await context.live()
        return CloudGate.mayAsk(conditions(live: live, approved: false))
    }

    func next(prompt: String, deadline: Duration) async throws -> String {
        try Task.checkCancellation()
        // No key, no switch, a never switch, a meeting, a protected app: nothing is built, shown or sent.
        guard CloudGate.mayAsk(conditions(live: await context.live(), approved: false)) else { throw PlannerFailure.unavailable }
        guard let request = CloudRequest.make(prompt: prompt, model: switches.model) else { throw PlannerFailure.unavailable }
        // The approval wait is the person's time and is not counted against the 12 second deadline.
        let approved = await approval.approve(request.preview)
        try Task.checkCancellation()
        guard approved else { throw PlannerFailure.refused }
        // Everything is checked again after the click: the world may have changed while the card was up.
        guard CloudGate.permits(conditions(live: await context.live(), approved: true)) else { throw PlannerFailure.unavailable }
        guard let key = keys.read(), CloudKeyShape.valid(key) else { throw PlannerFailure.unavailable }
        var headers = ["content-type": "application/json", "x-api-key": key, "anthropic-version": CloudEndpoint.version]
        if request.usesFallbacks { headers["anthropic-beta"] = CloudEndpoint.fallbackBeta }
        let http = CloudHTTPRequest(url: CloudEndpoint.url, headers: headers, body: request.body)
        let transport = self.transport, usage = self.usage
        let wait = min(deadline, Self.limit)
        return try await PlannerDeadline.run(wait) {
            let response = try await transport.send(http, timeout: wait)
            try Task.checkCancellation()
            // One attempt. Any failure is a plain unavailable result, never a retry.
            guard response.status == 200 else { throw PlannerFailure.unavailable }
            do {
                let reply = try CloudResponse.parse(response.body)
                usage.record(reply)
                return reply.text
            } catch CloudResponse.Failure.refused {
                usage.record(nil)
                throw PlannerFailure.refused
            } catch {
                usage.record(nil)
                throw PlannerFailure.unavailable
            }
        }
    }
}

extension PlannerRouter {
    /// Local first. The cloud planner is offered only when a local planner is not ready or the person said
    /// "use Claude for this", and only if every other condition in `CloudGate` holds. The planner it returns
    /// still shows a preview card for each request and sends nothing without a click. `resolve()` alone
    /// (guide mode, and every other caller) never returns the cloud planner.
    func resolve(cloud: ClaudePlanner?, context: CloudContext) async -> (any PlannerModel)? {
        let local = await resolve()
        if Task.isCancelled { return nil }
        guard let cloud else { return local }
        if local != nil && !context.explicit { return local }
        let bound = cloud.bound(to: context, localAvailable: local != nil)
        let live = await context.live()
        return CloudGate.mayAsk(bound.conditions(live: live, approved: false)) ? bound : local
    }
}
