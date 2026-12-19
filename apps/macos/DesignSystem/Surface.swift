import SwiftUI

enum ProxaFinish: String, CaseIterable {
    case liquid = "Liquid"
    case frosted = "Frosted"
    case contrast = "Contrast"

    static let key = "proxa.appearance.finish"
    static let transparencyKey = "proxa.appearance.transparency"
    static let fadeKey = "proxa.appearance.fade"
    static let defaultTransparency = 0.55
    static let defaultFade = 0.15
}

enum Ink {
    static let base = Color.proxaInk
    static let accent = Color(.sRGB, red: 62/255, green: 95/255, blue: 201/255)
    static let blue = Color.proxaBlue
    static let mist = Color(.sRGB, red: 245/255, green: 247/255, blue: 251/255)
    static let haze = MarkPalette.haze
    static let seaGlass = Color.proxaSeaGlass
    static let honey = MarkPalette.honey
    static let darkHoney = Color.proxaDarkHoney
    static let rose = Color.proxaInk
    static let soft = Color(.sRGB, red: 74/255, green: 85/255, blue: 104/255)
    static let primary = accent
}

struct SurfaceTokens {
    let scheme: ColorScheme
    var dark: Bool { scheme == .dark }
    var surface: Color { dark ? Ink.base : Ink.mist }
    var surfaceRaised: Color { dark ? Color(.sRGB, red:0.17,green:0.22,blue:0.30) : .white }
    var textPrimary: Color { dark ? Ink.mist : Ink.base }
    var textSecondary: Color { dark ? Color(.sRGB, red: 203/255, green: 211/255, blue: 224/255) : Ink.soft }
    var sliderTrack: Color {
        dark ? Color(.sRGB, red: 0.56, green: 0.61, blue: 0.69)
             : Color(.sRGB, red: 0.52, green: 0.55, blue: 0.61)
    }
    var separator: Color { textPrimary.opacity(0.18) }
    var accent: Color { dark ? Ink.haze : Ink.accent }
    var selectedFill: Color { Ink.haze }
    var selectedIcon: Color { Ink.base }
    var success: Color { Ink.seaGlass }
    var warning: Color { Ink.honey }
    var danger: Color { .red }
    var stopText: Color {
        dark ? Color(.sRGB, red: 1, green: 0.75, blue: 0.74)
             : Color(.sRGB, red: 0.61, green: 0.13, blue: 0.18)
    }

    // Protect the tint even where an AppKit backdrop is white or unavailable.
    func railOpacity(_ setting:Double) -> Double {
        let amount = setting.isFinite ? min(1,max(0,setting)) : 0.55
        return dark ? 0.98 - 0.08 * amount : 0.96 - 0.13 * amount
    }

    static func press(reduced: Bool) -> Animation {
        reduced ? .easeOut(duration:0.15) : .snappy(duration:0.2,extraBounce:0)
    }
}

struct RailSurface: View {
    let liquid, opaque: Bool
    @Environment(\.colorScheme) private var scheme
    @AppStorage("proxa.appearance.transparency") private var transparency = 0.55
    private var palette: SurfaceTokens { SurfaceTokens(scheme:scheme) }
    private let shell = Capsule(style:.continuous)

    var body: some View {
        ZStack {
            if opaque {
                shell.fill(palette.surface)
                shell.strokeBorder(palette.textPrimary,lineWidth:1.5)
            } else {
                material
                shell.fill(palette.surface.opacity(palette.railOpacity(transparency)))
                shell.fill(LinearGradient(colors:[palette.accent.opacity(0.09),.clear,.clear],
                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                shell.strokeBorder(
                    LinearGradient(colors:[.white.opacity(0.25),.white.opacity(0.05)],
                                   startPoint:.top,endPoint:.bottom),lineWidth:1)
            }
        }
    }

    @ViewBuilder private var material: some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *), liquid {
            Color.clear.glassEffect(.regular,in:shell)
        } else {
            shell.fill(.thinMaterial)
        }
        #else
        shell.fill(.thinMaterial)
        #endif
    }
}
