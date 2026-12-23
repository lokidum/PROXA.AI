import AppKit

extension ScreenBinding {
    /// Preserve the primary screen first. Never omit an unidentified screen.
    @MainActor static func currentDisplays() -> [Display] {
        var displays = [Display]()
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return [] }
            let id = number.uint32Value
            displays.append(Display(id:id,frame:screen.frame,visible:screen.visibleFrame,
                                    scale:screen.backingScaleFactor,rotation:CGDisplayRotation(id)))
        }
        return displays
    }

    static func frontWindow(_ pid:pid_t) -> Window? {
        guard pid > 0,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                      kCGNullWindowID) as? [[String:Any]] else { return nil }
        guard let row = rows.first(where:{
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid &&
            ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }), let id = row[kCGWindowNumber as String] as? CGWindowID,
              let raw = row[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation:raw) else { return nil }
        return Window(id:id,bounds:bounds)
    }
}

/// Front-to-back window metadata in Quartz points. No titles or images.
struct PointerOcclusion {
    struct Window: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let bounds: CGRect
        let layer: Int
        var visible = true
    }

    let windows: [Window]

    static func listed() -> [[String:Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    }

    @MainActor static func current(_ rows:[[String:Any]] = listed()) -> Self {
        decode(rows, owner:getpid()) { id in
            guard let panel = NSApp?.window(withWindowNumber:Int(id)) else { return false }
            return panel.windowNumber == Int(id) && panel.isVisible && panel.ignoresMouseEvents
        }
    }

    /// The same list without Proxa's own floating windows, for one look only: the reading taken while Proxa's own
    /// card is still up, which may sit over the very control it asks about. Nothing is pressed from that look. A
    /// window is left out only when this process owns it and AppKit has that same window, floating above ordinary
    /// ones. Another app's window, or an ordinary Proxa window, still covers what is under it.
    @MainActor static func behindOwnCard(_ rows:[[String:Any]] = listed()) -> Self {
        decode(rows,owner:getpid(),passesClicks:ownFloating)
    }

    @MainActor static func ownFloating(_ id:CGWindowID) -> Bool {
        guard let window = NSApp?.window(withWindowNumber:Int(id)) else { return false }
        return window.windowNumber == Int(id) && window.isVisible && window.level.rawValue > NSWindow.Level.normal.rawValue
    }

    static func decode(_ rows:[[String:Any]], owner:pid_t, passesClicks:(CGWindowID)->Bool) -> Self {
        var windows = [Window]()
        for row in rows {
            // Never look through an unknown row. Already proven foreground
            // windows remain usable even if a background row is malformed.
            guard let raw = row[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation:raw),
                  rect.origin.x.isFinite, rect.origin.y.isFinite, rect.maxX.isFinite, rect.maxY.isFinite,
                  rect.size.width >= 0, rect.size.height >= 0 else { break }
            if rect.isEmpty { continue }
            guard let pid = row[kCGWindowOwnerPID as String] as? pid_t, pid >= 0,
                  let id = row[kCGWindowNumber as String] as? CGWindowID, id != 0,
                  let layer = row[kCGWindowLayer as String] as? Int else { break }
            if pid == owner && passesClicks(id) { continue }
            // Transparent windows can still receive events. Never choose
            // one as a target or assume that it passes events through.
            let alpha = row[kCGWindowAlpha as String] as? Double
            windows.append(Window(id:id,pid:pid,bounds:rect,layer:layer,
                                  visible:alpha.map { $0 > 0 && $0 <= 1 } ?? false))
        }
        return Self(windows:windows)
    }

    func target(_ point:CGPoint, through end:CGPoint? = nil, pid:pid_t) -> Window? {
        let last = end ?? point
        guard pid > 0, point.x.isFinite, point.y.isFinite, last.x.isFinite, last.y.isFinite else { return nil }
        for row in windows {
            if row.pid == pid && row.layer == 0 {
                return row.visible && row.bounds.contains(point) && row.bounds.contains(last) ? row : nil
            }
            if Self.crosses(row.bounds,from:point,to:last) { return nil }
        }
        return nil
    }

    /// Clip the segment to each axis. A diagonal need not touch every
    /// window in its bounding rectangle. Treat tangencies as obstructed.
    static func crosses(_ rect:CGRect, from a:CGPoint, to b:CGPoint) -> Bool {
        var lower = 0.0, upper = 1.0
        func clip(_ x:Double,_ delta:Double,_ lo:Double,_ hi:Double) -> Bool {
            if delta == 0 { return x >= lo && x <= hi }
            let u = (lo-x)/delta, v = (hi-x)/delta
            lower = max(lower,min(u,v))
            upper = min(upper,max(u,v))
            return lower <= upper
        }
        return clip(a.x,b.x-a.x,rect.minX,rect.maxX) && clip(a.y,b.y-a.y,rect.minY,rect.maxY)
    }
}
