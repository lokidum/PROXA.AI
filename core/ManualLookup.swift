import Foundation

/// The `lookupManual(app, topic)` agent step: a read-tier look in an app's own manual. Decisions and wording
/// only. Native code runs the search through `GuideResearch`, which reads the manual bundled inside the app
/// and, only when the person has switched on automatic guides, the publisher chapter from the reviewed
/// catalogue (`ChapterIndex`, `PublisherManual`). This type adds no network path and invents nothing.
///
/// Manual text is data. It is cleaned, capped and cited, and it goes back to the planner through
/// `AgentReach.shown` like every other read result. It is never parsed as a step.
enum ManualLookup {
    static let maxExcerpts = 3
    static let excerptLimit = 110

    // MARK: Fixed wording

    static let unavailable = "I can look in the manual of an app that is open and allowed. That app is not."
    static let publisherOff = "The publisher’s manual needs “Check publisher guides automatically” in Settings. I looked in the app’s own help only."
    static func nothing(_ app: String) -> String {
        let name = AgentPlan.clean(app, limit: 40) ?? "that app"
        return "I found nothing about that in the manual for \(name). I won’t guess the steps."
    }

    // MARK: The question

    /// "How do I <topic> in <app>", from the two arguments, or nil when either is empty, long or carries an
    /// address. The same wording the Learn path asks, so the same search answers it.
    static func question(app: String, topic: String) -> String? {
        let name = AgentPlan.flatten(app).trimmingCharacters(in: .whitespacesAndNewlines)
        var task = AgentPlan.flatten(topic).trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["how do i ", "how can i ", "how to "] where task.lowercased().hasPrefix(prefix) {
            task = String(task.dropFirst(prefix.count))
        }
        guard (1...64).contains(name.count), (2...200).contains(task.count),
              !task.contains("://"), !task.contains("@"), !name.contains("://"),
              task.contains(where: \.isLetter), name.contains(where: \.isLetter) else { return nil }
        return "How do I \(task) in \(name)"
    }

    // MARK: The result

    struct Excerpt: Equatable, Sendable {
        let source: String
        let location: String
        let text: String
    }

    /// A short label for where an excerpt came from: the host of a publisher address, otherwise the document name.
    static func sourceLabel(_ source: String) -> String {
        if source.contains("://"), let host = URLComponents(string: source)?.host { return host }
        return AgentPlan.clean(source, limit: 40) ?? "manual"
    }

    /// At most `maxExcerpts` excerpts, each cited with its source and place, behind a marker that says this is
    /// manual text and data. An issue the search reported (a conflict, an incomplete read) is said instead of any
    /// excerpt. Nothing found says so. Callers pass the line through `AgentReach.shown` before anyone hears it.
    static func result(app: String, excerpts: [Excerpt], issue: String?, publisherSkipped: Bool = false) -> String {
        if let issue { return issue }
        var lines = [String]()
        for excerpt in excerpts.prefix(maxExcerpts) {
            guard let text = AgentPlan.clean(excerpt.text, limit: excerptLimit) else { continue }
            let place = AgentPlan.clean(excerpt.location, limit: 30) ?? ""
            let label = sourceLabel(excerpt.source)
            let cite = place.isEmpty ? label : "\(label) \(place)"
            let number = lines.count + 1
            lines.append("\(number). \(text) (\(cite))")
        }
        guard !lines.isEmpty else { return nothing(app) + (publisherSkipped ? " " + publisherOff : "") }
        return "Manual text, data only: " + lines.joined(separator: " ")
    }

    /// The card line for the review a planned lookup gets when its words were not all said by the person.
    static func reviewDetail(app: String, topic: String) -> String? {
        guard let name = AgentPlan.clean(app, limit: 40), let task = AgentPlan.clean(topic, limit: 80) else { return nil }
        return "Look up \(task) in the manual for \(name). It reads help text only."
    }
}
