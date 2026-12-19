import AppKit
import SwiftUI

// Original Hurricane P from the supplied Proxa AI logo exploration, page 1.
// Coordinates are in tenths of a unit on the designer's 64 unit grid.
struct WaveRibbons: Shape {
    var winding: CGFloat = 0
    var reach: CGFloat = 0
    var pointing: CGFloat = 0

    private static func contour(_ coordinates: [Int16]) -> Path {
        var path = Path()
        for index in stride(from: 0, to: coordinates.count, by: 2) {
            let point = CGPoint(x: CGFloat(coordinates[index]) / 10, y: CGFloat(coordinates[index + 1]) / 10)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private static let arms = [
        contour([
            388,262, 391,258, 394,253, 396,247, 397,241, 399,235, 399,228, 400,221,
            399,214, 398,206, 396,198, 394,191, 390,183, 386,175, 381,167, 375,160,
            367,153, 359,147, 350,141, 339,137, 327,133, 315,131, 303,131, 290,131,
            277,133, 265,137, 252,141, 240,147, 229,154, 218,162, 207,172, 198,182,
            189,194, 182,207, 176,220, 171,234, 167,249, 166,265, 165,280, 165,296,
            165,313, 165,330, 166,348, 167,367, 168,385, 169,404, 170,424, 172,443,
            173,462, 175,481, 176,499, 178,518, 179,536, 180,553, 182,569, 183,585,
            184,600, 184,601, 185,602, 185,603, 186,604, 187,604, 188,604, 189,604,
            190,603, 191,603, 192,602, 192,601, 192,600, 191,585, 191,569, 190,552,
            190,535, 191,517, 191,499, 192,480, 193,462, 194,443, 195,424, 197,405,
            199,386, 201,368, 203,350, 205,333, 208,316, 211,300, 214,286, 217,273,
            220,263, 224,254, 229,246, 234,238, 240,231, 246,225, 252,219, 259,214,
            266,209, 273,204, 280,200, 287,197, 294,194, 301,191, 308,189, 314,188,
            321,187, 327,187, 333,187, 339,188, 345,190, 350,192, 356,194, 361,197,
            365,201, 370,205, 374,209, 377,214, 380,219, 383,224, 385,229, 386,235,
            386,240, 386,245, 385,250, 384,254, 382,258, 381,259, 381,260, 381,261,
            381,262, 382,263, 383,263, 384,264, 385,264, 386,264, 387,264, 388,263
        ]),
        contour([
            314,301, 315,304, 317,307, 319,311, 322,314, 324,317, 327,320, 330,324,
            333,327, 337,330, 341,333, 345,335, 350,338, 355,340, 360,342, 365,344,
            371,345, 377,346, 384,346, 390,346, 397,345, 404,344, 410,341, 417,339,
            423,336, 429,332, 435,328, 441,323, 447,318, 452,312, 456,306, 460,299,
            464,292, 467,284, 469,277, 471,269, 473,261, 473,252, 474,244, 473,235,
            472,227, 470,219, 468,210, 466,202, 462,194, 459,186, 455,179, 450,171,
            445,164, 440,157, 435,150, 429,144, 422,138, 416,132, 409,126, 401,121,
            393,116, 392,115, 391,115, 390,115, 389,116, 389,116, 388,117, 387,118,
            387,119, 387,120, 388,121, 388,122, 389,122, 396,127, 403,133, 409,139,
            415,145, 420,151, 424,158, 428,165, 431,172, 434,179, 436,187, 438,194,
            439,201, 439,208, 440,215, 439,222, 439,228, 438,234, 436,240, 434,246,
            432,251, 430,256, 427,260, 425,265, 422,269, 419,273, 416,277, 413,280,
            410,284, 407,287, 404,290, 401,293, 397,296, 394,298, 391,301, 388,303,
            384,305, 381,307, 378,309, 374,310, 371,312, 367,313, 363,313, 360,314,
            356,314, 352,314, 349,314, 345,313, 342,313, 338,312, 335,310, 332,309,
            329,307, 327,305, 324,302, 323,300, 321,297, 321,296, 320,296, 319,295,
            318,295, 317,295, 316,295, 315,296, 314,297, 314,298, 314,299, 314,300
        ]),
        contour([
            318,217, 314,217, 310,217, 307,217, 303,217, 298,218, 294,219, 290,220,
            286,221, 281,223, 277,224, 272,227, 268,229, 263,233, 259,236, 255,240,
            251,245, 247,249, 244,255, 241,261, 238,267, 236,273, 234,280, 233,287,
            233,294, 233,301, 234,309, 235,316, 237,323, 239,331, 242,338, 246,345,
            251,351, 255,358, 261,364, 267,369, 273,374, 280,379, 287,384, 295,388,
            303,391, 311,394, 319,396, 327,398, 336,399, 344,400, 353,400, 362,400,
            370,399, 379,398, 388,397, 396,395, 405,392, 413,390, 422,386, 430,383,
            438,378, 439,378, 440,377, 440,376, 440,375, 440,374, 440,373, 439,372,
            439,372, 438,371, 437,371, 436,371, 435,371, 427,375, 419,378, 411,381,
            402,382, 394,383, 386,384, 378,384, 370,383, 363,382, 356,380, 349,378,
            342,375, 335,372, 329,369, 324,365, 318,361, 314,357, 309,353, 305,349,
            302,344, 299,340, 296,335, 293,331, 291,326, 289,322, 288,318, 286,313,
            285,309, 283,304, 282,300, 281,296, 280,292, 280,288, 279,284, 279,280,
            279,276, 279,272, 279,268, 279,264, 280,261, 281,257, 282,254, 283,250,
            285,247, 287,244, 289,241, 291,238, 294,235, 296,233, 299,231, 302,229,
            305,227, 308,226, 311,225, 314,225, 317,225, 318,225, 319,225, 320,224,
            321,223, 321,222, 321,221, 321,220, 321,219, 321,218, 320,218, 319,217
        ])
    ]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 30.9, rect.height / 48.9)
        let eye = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: 2.05, y: -9.95)
        var result = Path()
        for (index, arm) in Self.arms.enumerated() {
            // Keep the eye still. The stem has less travel so the P remains legible.
            let shift = index == 0 ? winding * 0.28 : winding
            let stretch = index == 0 ? 1 + pointing * 0.1 : 1 + reach
            let transform = eye.rotated(by: shift)
                .scaledBy(x: index == 0 ? 1 - pointing * 0.12 : stretch, y: stretch)
                .translatedBy(x: -34, y: -26)
            result.addPath(arm, transform: transform)
        }
        result.addEllipse(in: CGRect(x: -2.7, y: -2.7, width: 5.4, height: 5.4), transform: eye)
        return result
    }
}

struct WaveMark: View {
    enum State {
        case idle, listening, thinking, researching, driving, teaching, meeting, attention, completed, stopped
    }

    var state: State = .idle
    var level: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast

    private var animated: Bool {
        !reduced && [.listening, .thinking, .researching, .meeting, .teaching].contains(state)
    }

    private var colour: Color {
        if contrast == .increased { return .proxaInk }
        switch state {
        case .attention: return .proxaDarkHoney
        case .stopped: return .proxaInk
        default: return .proxaBlue
        }
    }

    var body: some View {
        TimelineView(.animation(paused: !animated)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate
            let pulse = animated ? (1 - cos(phase * (state == .meeting ? 1.6 : 3.4))) * 0.5 : 0
            let energy = reduced ? 0 : min(1, max(0, level))
            let amount = state == .listening ? 0.1 * pulse + 0.18 * energy : 0.19 * pulse
            let outward = state == .researching
            WaveRibbons(winding: outward ? -amount : amount,
                        reach: outward ? 0.08 * pulse : -amount * 0.28,
                        pointing: state == .driving ? 1 : 0)
                .fill(colour)
                .background {
                    if [.listening, .meeting, .completed, .teaching].contains(state) {
                        Circle().fill(Color.proxaSeaGlass.opacity(0.26 + 0.18 * pulse))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if state == .completed || state == .stopped || state == .attention {
                        Image(systemName: state == .completed ? "checkmark.circle.fill" : state == .attention ? "exclamationmark.circle.fill" : "stop.circle.fill")
                            .resizable().scaledToFit().frame(width: 12, height: 12)
                            .foregroundStyle(colour).background(.white, in: Circle())
                    }
                }
        }
        .accessibilityHidden(true)
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let graphics = NSGraphicsContext.current?.cgContext else { return false }
            graphics.addPath(WaveRibbons().path(in: rect).cgPath)
            graphics.setFillColor(NSColor.black.cgColor)
            graphics.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Proxa"
        return image
    }
}

// Option A. Sora 500 outlines, 1000 units per em and tracking of -0.035 em.
// Keeping the artwork self-contained also allows the standalone icon tool to use it.
struct ProxaWordmark: View {
    var size: CGFloat = 22
    var letteringColour: Color = .proxaInk
    private static let lettering: Path = {
        var path = Path()
        path.move(to: .init(x: 86, y: 0))
        path.addLine(to: .init(x: 86, y: -538))
        path.addLine(to: .init(x: 178, y: -538))
        path.addLine(to: .init(x: 178, y: -314))
        path.addLine(to: .init(x: 175, y: -314))
        path.addQuadCurve(to: .init(x: 226, y: -488), control: .init(x: 175, y: -430))
        path.addQuadCurve(to: .init(x: 376, y: -545), control: .init(x: 276, y: -545))
        path.addLine(to: .init(x: 396, y: -545))
        path.addLine(to: .init(x: 396, y: -442))
        path.addLine(to: .init(x: 360, y: -442))
        path.addQuadCurve(to: .init(x: 244, y: -401), control: .init(x: 284, y: -442))
        path.addQuadCurve(to: .init(x: 203, y: -286), control: .init(x: 203, y: -361))
        path.addLine(to: .init(x: 203, y: 0))
        path.closeSubpath()
        path.move(to: .init(x: 718, y: 18))
        path.addQuadCurve(to: .init(x: 593, y: -5), control: .init(x: 647, y: 18))
        path.addQuadCurve(to: .init(x: 502, y: -68), control: .init(x: 539, y: -28))
        path.addQuadCurve(to: .init(x: 445, y: -157), control: .init(x: 465, y: -107))
        path.addQuadCurve(to: .init(x: 427, y: -259), control: .init(x: 427, y: -206))
        path.addLine(to: .init(x: 427, y: -278))
        path.addQuadCurve(to: .init(x: 446, y: -382), control: .init(x: 427, y: -332))
        path.addQuadCurve(to: .init(x: 503, y: -471), control: .init(x: 466, y: -432))
        path.addQuadCurve(to: .init(x: 595, y: -534), control: .init(x: 541, y: -511))
        path.addQuadCurve(to: .init(x: 718, y: -557), control: .init(x: 649, y: -557))
        path.addQuadCurve(to: .init(x: 840, y: -534), control: .init(x: 787, y: -557))
        path.addQuadCurve(to: .init(x: 932, y: -471), control: .init(x: 894, y: -511))
        path.addQuadCurve(to: .init(x: 989, y: -382), control: .init(x: 970, y: -432))
        path.addQuadCurve(to: .init(x: 1009, y: -278), control: .init(x: 1009, y: -332))
        path.addLine(to: .init(x: 1009, y: -259))
        path.addQuadCurve(to: .init(x: 990, y: -157), control: .init(x: 1009, y: -206))
        path.addQuadCurve(to: .init(x: 934, y: -68), control: .init(x: 971, y: -107))
        path.addQuadCurve(to: .init(x: 843, y: -5), control: .init(x: 897, y: -28))
        path.addQuadCurve(to: .init(x: 718, y: 18), control: .init(x: 789, y: 18))
        path.closeSubpath()
        path.move(to: .init(x: 718, y: -84))
        path.addQuadCurve(to: .init(x: 812, y: -108), control: .init(x: 773, y: -84))
        path.addQuadCurve(to: .init(x: 871, y: -175), control: .init(x: 851, y: -133))
        path.addQuadCurve(to: .init(x: 891, y: -269), control: .init(x: 891, y: -216))
        path.addQuadCurve(to: .init(x: 871, y: -364), control: .init(x: 891, y: -322))
        path.addQuadCurve(to: .init(x: 811, y: -430), control: .init(x: 850, y: -406))
        path.addQuadCurve(to: .init(x: 718, y: -454), control: .init(x: 772, y: -454))
        path.addQuadCurve(to: .init(x: 625, y: -430), control: .init(x: 664, y: -454))
        path.addQuadCurve(to: .init(x: 565, y: -364), control: .init(x: 586, y: -406))
        path.addQuadCurve(to: .init(x: 544, y: -269), control: .init(x: 544, y: -322))
        path.addQuadCurve(to: .init(x: 564, y: -175), control: .init(x: 544, y: -216))
        path.addQuadCurve(to: .init(x: 624, y: -108), control: .init(x: 585, y: -133))
        path.addQuadCurve(to: .init(x: 718, y: -84), control: .init(x: 663, y: -84))
        path.closeSubpath()
        path.move(to: .init(x: 1044, y: 0))
        path.addLine(to: .init(x: 1228, y: -285))
        path.addLine(to: .init(x: 1225, y: -264))
        path.addLine(to: .init(x: 1052, y: -538))
        path.addLine(to: .init(x: 1181, y: -538))
        path.addLine(to: .init(x: 1300, y: -342))
        path.addLine(to: .init(x: 1314, y: -342))
        path.addLine(to: .init(x: 1427, y: -538))
        path.addLine(to: .init(x: 1547, y: -538))
        path.addLine(to: .init(x: 1384, y: -268))
        path.addLine(to: .init(x: 1387, y: -287))
        path.addLine(to: .init(x: 1580, y: 0))
        path.addLine(to: .init(x: 1452, y: 0))
        path.addLine(to: .init(x: 1312, y: -211))
        path.addLine(to: .init(x: 1298, y: -211))
        path.addLine(to: .init(x: 1165, y: 0))
        path.closeSubpath()
        path.move(to: .init(x: 1972, y: 0))
        path.addLine(to: .init(x: 1972, y: -160))
        path.addLine(to: .init(x: 1953, y: -160))
        path.addLine(to: .init(x: 1953, y: -342))
        path.addQuadCurve(to: .init(x: 1927, y: -419), control: .init(x: 1953, y: -393))
        path.addQuadCurve(to: .init(x: 1850, y: -444), control: .init(x: 1901, y: -444))
        path.addQuadCurve(to: .init(x: 1788, y: -444), control: .init(x: 1822, y: -444))
        path.addQuadCurve(to: .init(x: 1721, y: -441), control: .init(x: 1754, y: -442))
        path.addQuadCurve(to: .init(x: 1663, y: -438), control: .init(x: 1689, y: -440))
        path.addLine(to: .init(x: 1663, y: -539))
        path.addQuadCurve(to: .init(x: 1713, y: -543), control: .init(x: 1686, y: -541))
        path.addQuadCurve(to: .init(x: 1768, y: -545), control: .init(x: 1739, y: -544))
        path.addQuadCurve(to: .init(x: 1821, y: -546), control: .init(x: 1796, y: -546))
        path.addQuadCurve(to: .init(x: 1958, y: -525), control: .init(x: 1904, y: -546))
        path.addQuadCurve(to: .init(x: 2039, y: -458), control: .init(x: 2012, y: -504))
        path.addQuadCurve(to: .init(x: 2065, y: -337), control: .init(x: 2065, y: -413))
        path.addLine(to: .init(x: 2065, y: 0))
        path.closeSubpath()
        path.move(to: .init(x: 1797, y: 14))
        path.addQuadCurve(to: .init(x: 1694, y: -7), control: .init(x: 1738, y: 14))
        path.addQuadCurve(to: .init(x: 1626, y: -66), control: .init(x: 1650, y: -27))
        path.addQuadCurve(to: .init(x: 1602, y: -160), control: .init(x: 1602, y: -106))
        path.addQuadCurve(to: .init(x: 1629, y: -257), control: .init(x: 1602, y: -219))
        path.addQuadCurve(to: .init(x: 1708, y: -314), control: .init(x: 1657, y: -295))
        path.addQuadCurve(to: .init(x: 1830, y: -333), control: .init(x: 1759, y: -333))
        path.addLine(to: .init(x: 1965, y: -333))
        path.addLine(to: .init(x: 1965, y: -256))
        path.addLine(to: .init(x: 1827, y: -256))
        path.addQuadCurve(to: .init(x: 1746, y: -230), control: .init(x: 1774, y: -256))
        path.addQuadCurve(to: .init(x: 1717, y: -164), control: .init(x: 1717, y: -204))
        path.addQuadCurve(to: .init(x: 1746, y: -98), control: .init(x: 1717, y: -123))
        path.addQuadCurve(to: .init(x: 1827, y: -74), control: .init(x: 1774, y: -74))
        path.addQuadCurve(to: .init(x: 1886, y: -85), control: .init(x: 1858, y: -74))
        path.addQuadCurve(to: .init(x: 1932, y: -124), control: .init(x: 1914, y: -96))
        path.addQuadCurve(to: .init(x: 1953, y: -200), control: .init(x: 1951, y: -151))
        path.addLine(to: .init(x: 1983, y: -161))
        path.addQuadCurve(to: .init(x: 1955, y: -65), control: .init(x: 1978, y: -104))
        path.addQuadCurve(to: .init(x: 1893, y: -6), control: .init(x: 1933, y: -26))
        path.addQuadCurve(to: .init(x: 1797, y: 14), control: .init(x: 1854, y: 14))
        path.closeSubpath()
        return path
    }()

    var body: some View {
        Canvas { context, _ in
            let mark = WaveRibbons().path(in: CGRect(x: 0, y: 0, width: size * 0.64375, height: size * 1.01875))
            context.fill(mark, with: .color(.proxaBlue))
            context.translateBy(x: size * 0.715, y: size * 0.63)
            context.scaleBy(x: size / 1000, y: size / 1000)
            context.fill(Self.lettering, with: .color(letteringColour))
        }
        .frame(width: size * 2.8, height: size * 1.02)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Proxa")
    }
}

extension Color {
    static let proxaInk = Color(.sRGB, red: 17/255, green: 27/255, blue: 46/255)
    static let proxaBlue = Color(.sRGB, red: 85/255, green: 119/255, blue: 232/255)
    static let proxaSeaGlass = Color(.sRGB, red: 134/255, green: 211/255, blue: 194/255)
    static let proxaDarkHoney = Color(.sRGB, red: 183/255, green: 121/255, blue: 31/255)
}
