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
    /// `lead` is the same request with the first 80 characters of the page, offered only as a tick box that is off.
    /// The card shows the text of whichever variant is ticked, and the answer says which one may go.
    func decide(_ preview: CloudPreview, lead: CloudPreview?) async -> CloudDecision
}

extension CloudApproval {
    /// An approval that knows nothing of the page offer answers for the plain request only.
    func decide(_ preview: CloudPreview, lead: CloudPreview?) async -> CloudDecision {
        await approve(preview) ? .send : .cancel
    }
}

protocol CloudSwitches: Sendable {
    var on: Bool { get }
    var never: Bool { get }
    var model: String { get }
}

/// The real switches: the experimental flag (which also needs the agent loop on), the never switch, the model id.
struct DefaultsCloudSwitches: CloudSwitches {
    /// The app uses the standard defaults; the checks pass a throwaway suite.
    nonisolated(unsafe) var defaults: UserDefaults = .standard
    var on: Bool { ExperimentalFlags.effective(CloudKeys.enabled, defaults) }
    var never: Bool { defaults.bool(forKey: CloudKeys.never) }
    var model: String {
        let stored = defaults.string(forKey: CloudKeys.model) ?? ""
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
    /// What is known about the window a page was read from. Anything but `.ordinary` keeps page text at home.
    var privacy: PagePrivacy = .unknown
    var authorised = true
    /// The app the task started in is still the front app.
    var originFront = true
}

/// Why a cloud planner call ended without an answer, in words the person is told plainly. The plan loop treats
/// any thrown error as a refusal; the app also shows `message` so the task never ends silently.
enum CloudStop: Error, Equatable, Sendable {
    /// No card was approved, or the world changed after the click: nothing left the Mac.
    case notSent
    /// A gate failed or the request failed after sending.
    case notAvailable
    /// Claude declined the request.
    case declined

    var message: String {
        switch self {
        case .notSent: return "Nothing was sent to Claude."
        case .notAvailable: return "Claude was not available."
        case .declined: return "Claude would not do that."
        }
    }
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
        // Switches first: with the switch off or Never on, the Keychain is never asked about.
        let on = switches.on, never = switches.never
        return CloudConditions(purpose: context.purpose, switchOn: on, keyPresent: on && !never && keys.exists, neverOn: never,
                        localAvailable: localAvailable, explicit: context.explicit, meetingLive: live.meetingLive,
                        protectedApp: live.protectedApp, privateWindow: live.privateWindow, authorised: live.authorised,
                        originFront: live.originFront, approved: approved)
    }

    /// Cheap and local: no network, no card.
    func available() async -> Bool {
        guard switches.on, !switches.never else { return false }
        let live = await context.live()
        return CloudGate.mayAsk(conditions(live: live, approved: false))
    }

    func next(prompt: String, deadline: Duration) async throws -> String {
        try Task.checkCancellation()
        // Switch off or Never on: nothing is built, shown or sent, and the Keychain is not asked.
        guard switches.on, !switches.never else { throw CloudStop.notAvailable }
        // No key, a meeting, a protected app, another front app: nothing is built, shown or sent.
        let first = await context.live()
        let asked = conditions(live: first, approved: false)
        guard CloudGate.mayAsk(asked) else { throw CloudStop.notAvailable }
        guard let request = CloudRequest.make(prompt: prompt, model: switches.model) else { throw CloudStop.notAvailable }
        // The start of a page is offered only on the card, only when the spoken goal asks to read or summarise the
        // page, and only for a window known to be ordinary. The offer is a second request built from the same prompt.
        let spoken = CloudRequest.spokenGoal(in: prompt) ?? ""
        let offer = CloudGate.mayOfferPageLead(goal: spoken, privacy: first.privacy, leadPresent: request.pageLeadPresent)
        let lead = offer ? CloudRequest.make(prompt: prompt, model: switches.model, includePageLead: true) : nil
        // The approval wait is the person's time and is not counted against the 12 second deadline.
        let decision = await approval.decide(request.preview, lead: lead?.preview)
        try Task.checkCancellation()
        guard decision != .cancel else { throw CloudStop.notSent }
        // Everything is checked again after the click, with the origin app still in front.
        let after = await context.live()
        guard CloudGate.holdsAfterClick(asked: asked, now: conditions(live: after, approved: true)) else {
            throw CloudStop.notSent
        }
        var chosen = request
        if decision == .sendWithPageLead {
            // The tick counts only if the offer still holds: the same goal, a start of the page, a window still known ordinary.
            guard let lead, CloudGate.mayOfferPageLead(goal: spoken, privacy: after.privacy, leadPresent: true) else { throw CloudStop.notSent }
            chosen = lead
        }
        guard let key = keys.read(), CloudKeyShape.valid(key) else { throw CloudStop.notSent }
        var headers = ["content-type": "application/json", "x-api-key": key, "anthropic-version": CloudEndpoint.version]
        if chosen.usesFallbacks { headers["anthropic-beta"] = CloudEndpoint.fallbackBeta }
        let http = CloudHTTPRequest(url: CloudEndpoint.url, headers: headers, body: chosen.body)
        let transport = self.transport, usage = self.usage
        let wait = min(deadline, Self.limit)
        do {
            return try await PlannerDeadline.run(wait) {
                let response = try await transport.send(http, timeout: wait)
                try Task.checkCancellation()
                // One attempt. Any failure is a plain unavailable result, never a retry.
                guard response.status == 200 else { throw CloudStop.notAvailable }
                do {
                    let reply = try CloudResponse.parse(response.body)
                    usage.record(reply)
                    return reply.text
                } catch CloudResponse.Failure.refused {
                    usage.record(nil)
                    throw CloudStop.declined
                } catch {
                    usage.record(nil)
                    throw CloudStop.notAvailable
                }
            }
        } catch let stop as CloudStop {
            throw stop
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CloudStop.notAvailable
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
        guard let cloud, cloud.switches.on, !cloud.switches.never else { return local }
        if local != nil && !context.explicit { return local }
        let bound = cloud.bound(to: context, localAvailable: local != nil)
        let live = await context.live()
        return CloudGate.mayAsk(bound.conditions(live: live, approved: false)) ? bound : local
    }
}
