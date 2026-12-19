import CoreGraphics
import Foundation

func runWindowChoiceTests() {
    check(WindowChoice.allCases == [.zoom, .minimise], "only zoom and minimise are numbered")
    for (digit, word, title, key, choice) in [
        (1, "one", "Zoom", "AXZoomButton", WindowChoice.zoom),
        (2, "two", "Minimise", "AXMinimizeButton", WindowChoice.minimise)
    ] {
        check(choice.rawValue == digit && choice.title == title && choice.key == key, "stable AX command mapping")
        check(Command.parse("press " + title) == .button(key), "same AX role as named action")
        for prefix in ["choose ", "choose number "] {
            for value in [word, String(digit)] {
                for suffix in ["", ".", "!", "?"] {
                    let phrase = "  " + (prefix + value).uppercased() + suffix + "\n"
                    check(WindowChoice.parse(phrase) == choice, "explicit numbered window choice")
                }
            }
        }
    }
    for (phrase, choice) in [("Choose Zoom.", WindowChoice.zoom), ("Choose the Zoom button.", .zoom), ("Choose the minimise button", .minimise), ("Choose the minimize button", .minimise), ("choose minimise", .minimise), ("Choose minimize!", .minimise)] {
        check(WindowChoice.parse(phrase) == choice, "explicit named window choice")
        check(Command.parse(phrase) == nil, "named choices are confined to the window menu")
    }
    for invalid in ["zoom", "She's Zoom.", "choose the zoom button then minimise", "choose zoom then minimise", "choose zoom and send", "choose zoom\u{200b}", "choose close", "choose number zoom", "1", "two", "number 1", "choose 0", "choose three", "choose 01",
                    "choose won", "choose to", "choose too", "choose for", "choose number to",
                    "choose 1.0", "choose number 2 and 1", "please choose 1", "choose 1 then stop",
                    "draft choose one", "choose\ntwo", "choose  one", "choose 2\u{200B}", "choose 1!!"] {
        check(WindowChoice.parse(invalid) == nil, "reject aliases and ambiguous window actions")
    }

    let id = UUID()
    let zoom = CGRect(x: -700, y: -120, width: 14, height: 14)
    let minimise = zoom.offsetBy(dx: -20, dy: 0)
    let both = WindowNumbers(id: id, pid: 42, deadline: 10, frames: [.zoom: zoom, .minimise: minimise])
    check(both.hasValidGeometry, "negative display coordinates are valid")
    check(both.accepts(.zoom, id: id, pid: 42, now: 9.9), "fresh matching selection")
    check(!both.accepts(.zoom, id: UUID(), pid: 42, now: 9), "reject a different overlay")
    check(!both.accepts(.zoom, id: id, pid: 43, now: 9), "reject a different process")
    for instant in [10, 11, -1, .nan, .infinity, -.infinity] as [TimeInterval] {
        check(!both.accepts(.minimise, id: id, pid: 42, now: instant), "expired or invalid clock")
    }
    let single = WindowNumbers(id: id, pid: 42, deadline: 10, frames: [.minimise: minimise])
    check(single.accepts(.minimise, id: id, pid: 42, now: 5), "one available button keeps number two")
    check(!single.accepts(.zoom, id: id, pid: 42, now: 5), "do not renumber a missing button")
    check(!WindowNumbers(id: id, pid: 42, deadline: 10, frames: [:]).hasValidGeometry, "empty overlay")
    check(!WindowNumbers(id: id, pid: 42, deadline: .infinity, frames: [.zoom: zoom])
        .accepts(.zoom, id: id, pid: 42, now: 1), "reject unbounded deadline")
    for bad in [CGRect.zero, .null, .infinite,
                CGRect(x: CGFloat.nan, y: 0, width: 12, height: 12),
                CGRect(x: 1, y: CGFloat.infinity, width: 12, height: 12),
                CGRect(x: 0, y: 0, width: -12, height: 12),
                CGRect(x: 0, y: 0, width: 12, height: 500),
                CGRect(x: 0, y: 0, width: 12, height: CGFloat.nan),
                CGRect(x: 0, y: 0, width: 1, height: 1)] {
        check(!WindowNumbers.validFrame(bad), "reject malformed or implausibly sized controls")
    }
    let overlap = WindowNumbers(id: id, pid: 42, deadline: 10, frames: [.zoom: zoom, .minimise: zoom.offsetBy(dx: 5, dy: 0)])
    check(!overlap.accepts(.zoom, id: id, pid: 42, now: 1), "reject overlapping button targets")
}
