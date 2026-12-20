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
