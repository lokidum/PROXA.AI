import AppKit
import Carbon

extension BrowserManual.LiveTree: BrowserManual.PointerTree {
    // Store offsets only. Unsupported is distinct from unreadable or ambiguous.
    func selectionRange(_ node:Node) throws -> NSRange? {
        let single = try attribute(node,"AXSelectedTextRange")
        let multiple = try attribute(node,"AXSelectedTextRanges")
        if single == nil && multiple == nil { return nil }
        guard let single, let range = Self.range(single) else { throw BrowserManual.Failure.rejected }
        if let multiple {
            guard let ranges = multiple as? [AnyObject], ranges.count == 1,
                  Self.range(ranges[0]) == range else { throw BrowserManual.Failure.rejected }
        }
        return range
    }

    static func range(_ raw:CFTypeRef) -> NSRange? {
        var range = CFRange()
        guard CFGetTypeID(raw) == AXValueGetTypeID(),
              AXValueGetValue(raw as! AXValue,.cfRange,&range),
              range.location >= 0, range.length >= 0,
              range.location < NSNotFound, range.length < NSNotFound - range.location else { return nil }
        return NSRange(location:range.location,length:range.length)
    }
}

typealias PointerProof = BrowserManual.PointerEvidence<AXUIElement>

extension BrowserManual.PointerEvidence where Node == AXUIElement {
    @MainActor static func read(pid:pid_t,point:CGPoint,deadline:ContinuousClock.Instant) -> Self? {
        guard ContinuousClock.now < deadline, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return nil }
        let tree = BrowserManual.LiveTree(pid:pid,deadline:deadline,timeout:0.003)
        let app = AXUIElementCreateApplication(pid)
        do {
            try tree.prepare(app)
            var hit:AXUIElement?
            guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success,
                  let hit, let proof = try BrowserManual.pointerEvidence(tree,hit:hit,point:point) else { return nil }
            try tree.prepare(app)
            var finalHit:AXUIElement?
            guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&finalHit) == .success,
                  finalHit == proof.hit, !Task.isCancelled, !IsSecureEventInputEnabled(), AXIsProcessTrusted(),
                  ContinuousClock.now < deadline else { return nil }
            return proof
        } catch { return nil }
    }

    @MainActor func current(pid:pid_t) -> Bool {
        Self.read(pid:pid,point:point,deadline:.now.advanced(by:.milliseconds(24))) == self
    }
}
