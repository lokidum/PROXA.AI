import Foundation

enum CoachPlacement {
    // Adapted from Clicky, CompanionResponseOverlay.repositionPanelNearCursor
    // Copyright (c) 2026 Farza, MIT. Use the independent Proxa tip instead of the mouse.
    static func frame(at point: CGPoint, size: CGSize, in visible: CGRect,
                      fixed: Bool, avoiding obstacles: [CGRect]) -> CGRect? {
        let area = visible.insetBy(dx: 10, dy: 10)
        guard point.x.isFinite, point.y.isFinite, size.width > 0, size.height > 0,
              visible.width >= size.width + 20, visible.height >= size.height + 20 else { return nil }
        let right = point.x + 42, left = point.x - 42 - size.width
        let below = point.y - 24 - size.height, above = point.y + 24
        let x = right + size.width > area.maxX ? left : right
        let y = below < area.minY ? above : below
        let otherX = x == left ? right : left
        let otherY = y == above ? below : above
        let near = [(x, y), (x, otherY), (otherX, y), (otherX, otherY)]
        let corners = [(area.minX, area.maxY - size.height), (area.minX, area.minY),
                       (area.maxX - size.width, area.maxY - size.height), (area.maxX - size.width, area.minY)]
        let tip = CGRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40)
        for (originX, originY) in fixed ? corners : near + corners {
            let panel = CGRect(x: max(area.minX, min(originX, area.maxX - size.width)),
                               y: max(area.minY, min(originY, area.maxY - size.height)),
                               width: size.width, height: size.height)
            if !panel.intersects(tip) && !obstacles.contains(where: { panel.intersects($0.insetBy(dx: -6, dy: -6)) }) {
                return panel
            }
        }
        return nil
    }
}
