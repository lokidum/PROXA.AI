import CoreGraphics
import Foundation

/// AX and Window Server use top-left points. Convert screen frames once, never
/// applying the backing scale. Named displays follow the captured screen order.
enum AgentGeometry {
    static func destination(for step:AgentStep, in binding:ScreenBinding) -> CGRect? {
        let before = binding.window.bounds
        guard let top = binding.displays.first?.frame.maxY, ScreenBinding.valid(binding.displays) else { return nil }
        func quartz(_ rect:CGRect) -> CGRect {
            CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height)
        }
        let areas = binding.displays.map { display -> CGFloat in
            let overlap = before.intersection(quartz(display.frame))
            return overlap.isEmpty ? 0 : overlap.width * overlap.height
        }
        guard let largest = areas.max(), largest.isFinite, largest > 0,
              let source = areas.firstIndex(of:largest), source == areas.lastIndex(of:largest) else { return nil }
        var available = quartz(binding.displays[source].visible)
        var result = before
        func centre() {
            result.origin = CGPoint(x:available.minX + floor((available.width-result.width)/2),
                                    y:available.minY + floor((available.height-result.height)/2))
        }

        switch (step.op,step.arguments) {
        case (.moveToDisplay,_),
             (.moveWindow,_) where step.arguments.first == .word("display"):
            guard case .number(let number) = step.arguments.last,
                  binding.displays.indices.contains(number-1), number-1 != source else { return nil }
            available = quartz(binding.displays[number-1].visible)
            centre()
        case (.moveWindow,[.word("centre")]): centre()
        case (.moveWindow,[.word("left")]): result.origin.x = available.minX
        case (.moveWindow,[.word("right")]): result.origin.x = available.maxX-before.width
        case (.moveWindow,[.word("top")]): result.origin.y = available.minY
        case (.moveWindow,[.word("bottom")]): result.origin.y = available.maxY-before.height
        case (.resizeWindow,[.word("full")]), (.zoomWindow,[]): result = available
        case (.resizeWindow,[.word("half")]), (.resizeWindow,[.word("third")]):
            result = available
            result.size.width = floor(available.width / (step.arguments == [.word("half")] ? 2 : 3))
        case (.resizeWindow,_):
            guard step.arguments.count == 3, step.arguments[0] == .word("size"),
                  case .number(let w) = step.arguments[1], case .number(let h) = step.arguments[2] else { return nil }
            result.size = CGSize(width:w,height:h)
        default: return nil
        }
        guard !result.isEmpty, result.width <= available.width, result.height <= available.height else { return nil }
        result.origin.x = min(max(available.minX,result.origin.x),available.maxX-result.width)
        result.origin.y = min(max(available.minY,result.origin.y),available.maxY-result.height)
        return result != before && available.contains(result) ? result : nil
    }

    /// Each adjacent pair differs in exactly one AX attribute. Shrink first,
    /// then move, then grow, so intermediate frames fit at either end.
    static func stages(from before:CGRect,to after:CGRect) -> [CGRect] {
        let small = CGSize(width:min(before.width,after.width),height:min(before.height,after.height))
        var frames = [before]
        for frame in [CGRect(origin:before.origin,size:small),CGRect(origin:after.origin,size:small),after]
            where frame != frames.last { frames.append(frame) }
        return Array(frames.dropFirst())
    }
}
