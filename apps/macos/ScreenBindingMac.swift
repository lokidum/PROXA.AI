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
