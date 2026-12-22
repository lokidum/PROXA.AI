import SwiftUI

/// A single drawing pass keeps frame ticks local to the small waveform.
struct VoiceRibbon: View {
    enum Mode { case ready, listening, thinking, held }
    let mode: Mode
    let model: ConsoleState
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    @AppStorage("proxa.coach.reduce") private var quiet = false
    private var reduceMotion: Bool { systemReduced || quiet }
    @Environment(\.colorScheme) private var scheme
    private var edge: Color { scheme == .dark ? Ink.haze : Ink.blue }
    private var centre: Color { scheme == .dark ? Ink.seaGlass : Ink.accent }
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let animated = !reduceMotion && (mode == .thinking || mode == .listening)
        let samples = animated && mode == .listening ? model.samples : []
        // The listening meter is redrawn about 20 times a second. The thinking ribbons keep the smoother rate.
        TimelineView(.animation(minimumInterval: mode == .listening ? 1.0 / 20 : 1.0 / 60, paused: !animated)) { context in
            let t = animated ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 240) : 0
            Canvas { drawing, size in
                if mode == .listening || mode == .held {
                    meter(&drawing, size: size, samples: samples, time: t)
                } else {
                    ribbons(&drawing, size: size, time: t)
                }
            }
        }.accessibilityHidden(true)
    }

    private func ribbons(_ drawing: inout GraphicsContext, size: CGSize, time: Double) {
        let dark = contrast == .increased
        let colour = Gradient(colors: [edge.opacity(0.28), edge, centre, edge, edge.opacity(0.28)])
        let shading = GraphicsContext.Shading.linearGradient(colour, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
        let count = Int(size.width.rounded(.up))
        guard count > 0 else { return }
        let phase = time * .pi
        for band in 0..<6 {
            var path = Path()
            for i in 0...count {
                let u = Double(i) / Double(count)
                let envelope = pow(max(0, sin(.pi * u)), 1.65)
                let angle = u * .pi * 3.4 - phase + Double(band) * 0.34
                let ripple = 0.16 * sin(u * .pi * 6 + phase)
                let amplitude = (0.88 * sin(angle) + ripple) * (0.43 - Double(band) * 0.038)
                let point = CGPoint(x: u * size.width, y: (0.5 + envelope * amplitude) * size.height)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            drawing.opacity = max(dark ? 0.65 : 0.18, 1 - 0.17 * Double(band))
            drawing.stroke(path, with: shading, style: StrokeStyle(lineWidth: band == 0 ? 2.3 : 1.35, lineCap: .round))
        }
    }

    private func meter(_ drawing: inout GraphicsContext, size: CGSize, samples: [Double], time: Double) {
        let bars = size.width < 120 ? 11 : 35
        let pitch = size.width / Double(bars)
        let colours = Gradient(colors: [edge, centre, edge])
        let fill = GraphicsContext.Shading.linearGradient(colours, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
        let peak = samples.suffix(6).max() ?? 0
        for i in 0..<bars {
            let position = Double(i) / Double(bars - 1)
            let envelope = 0.20 + 0.80 * sin(position * .pi)
            let offset = bars - 1 - i
            let sample = samples.count > offset ? samples[samples.count - 1 - offset] : 0
            let energy = 0.84 * sample + 0.16 * peak
            let response = reduceMotion ? (mode == .listening ? 0.56 : 0) : min(1, max(0, energy))
            let shimmer = 0.91 + 0.09 * cos(time * .pi * 4 - Double(i) * 0.58)
            let height = 3 + (size.height - 3) * response * envelope * shimmer
            let rect = CGRect(x: (Double(i) + 0.22) * pitch, y: (size.height - height) / 2, width: pitch * 0.56, height: height)
            drawing.fill(Path(roundedRect: rect, cornerRadius: pitch * 0.28), with: fill)
        }
    }
}
