import CoreGraphics
import Foundation

/// These numbers are stable even when only one window control is available.
/// Never reuse the more permissive speech aliases from Proxa's navigation panel.
enum WindowChoice: Int, CaseIterable {
    case zoom = 1, minimise = 2

    var key: String {
        switch self {
        case .zoom: "AXZoomButton"
        case .minimise: "AXMinimizeButton"
        }
    }

    var title: String {
        switch self {
        case .zoom: "Zoom"
        case .minimise: "Minimise"
        }
    }

    static func parse(_ text: String) -> WindowChoice? {
        guard !text.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint }) else { return nil }
        var phrase = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        return switch phrase {
        case "choose the zoom button", "choose zoom", "choose one", "choose 1", "choose number one", "choose number 1": .zoom
        case "choose the minimise button", "choose the minimize button", "choose minimise", "choose minimize", "choose two", "choose 2", "choose number two", "choose number 2": .minimise
        default: nil
        }
    }
}

struct WindowNumbers {
    let id: UUID
    let pid: pid_t
    let deadline: TimeInterval
    let frames: [WindowChoice: CGRect]

    /// AX reports points in global coordinates. Displays above or to the left
    /// of the primary display can legitimately have a negative origin.
    static func validFrame(_ frame: CGRect) -> Bool {
        frame.origin.x.isFinite && frame.origin.y.isFinite &&
        (4...64).contains(frame.size.width) && (4...64).contains(frame.size.height) &&
        frame.maxX > frame.minX && frame.maxY > frame.minY
    }

    var hasValidGeometry: Bool {
        guard !frames.isEmpty, frames.values.allSatisfy(Self.validFrame) else { return false }
        if let zoom = frames[.zoom], let minimise = frames[.minimise] {
            return zoom.intersection(minimise).isEmpty
        }
        return true
    }

    /// The desktop executor must still recheck the original AX elements and
    /// their current positions immediately before pressing a button.
    func accepts(_ choice: WindowChoice, id: UUID, pid: pid_t, now: TimeInterval) -> Bool {
        self.id == id && self.pid == pid && pid > 0 &&
        now.isFinite && now >= 0 && deadline.isFinite && now < deadline &&
        hasValidGeometry && frames[choice] != nil
    }
}
