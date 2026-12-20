import Foundation

/// AppKit points and frames from one lesson snapshot. A label without a target
/// records ambiguous evidence and cannot regain a location during this snapshot.
struct LessonTargets<Node: Equatable & Sendable>: Sendable {
    private(set) var labels: [String] = []
    private(set) var targets: [String:CGPoint] = [:]
    private(set) var nodes: [String:Node] = [:]
    private var frames: [String:CGRect] = [:]
    private var corroborated = Set<String>()
    private var overflow = false

    init() {}

    private mutating func invalidate(_ name:String) {
        targets[name] = nil
        nodes[name] = nil
        frames[name] = nil
        corroborated.remove(name)
    }

    mutating func add(_ name:String, point:CGPoint, node:Node? = nil, frame:CGRect? = nil) {
        guard !name.isEmpty, name.utf8.count <= 256 else { return }
        if labels.contains(name) {
            // A repeated visit to one unchanged AX control is not another control.
            guard let node, nodes[name] == node, targets[name] == point, frames[name] == frame else {
                invalidate(name)
                return
            }
            return
        }
        guard labels.count < 32 else { overflow = true; return }
        labels.append(name)
        guard point.x.isFinite, point.y.isFinite else { return }
        if let frame {
            guard !frame.isNull, !frame.isInfinite, frame.origin.x.isFinite, frame.origin.y.isFinite,
                  frame.size.width > 0, frame.size.height > 0, frame.maxX.isFinite, frame.maxY.isFinite,
                  frame.contains(point) else { return }
        }
        targets[name] = point
        nodes[name] = node
        if node != nil { frames[name] = frame }
    }

    mutating func mergeOptical(_ optical:Self) {
        // A truncated optical scan may have omitted a conflicting label.
        if optical.overflow {
            for name in labels where !optical.labels.contains(name) { invalidate(name) }
        }
        for name in optical.labels {
            if !labels.contains(name) {
                guard labels.count < 32 else { overflow = true; continue }
                labels.append(name)
                targets[name] = optical.targets[name]
                continue
            }
            guard let point = optical.targets[name], nodes[name] != nil,
                  frames[name]?.contains(point) == true, corroborated.insert(name).inserted else {
                invalidate(name)
                continue
            }
            // Keep the AX centre and identity. OCR is never a source of authority.
        }
    }
}
