import SwiftUI

// The plain property wrapper, not the State macro, whose plugin the test package build cannot load.
private typealias WaveState<Value> = SwiftUI.State<Value>

/// The update panel's water. It rises with the download, turns (a curling crest rolls across) while the
/// update is checked, then crashes, splashes and calms to a flat full surface with a tick when it is ready
/// or installing. Every moving value is a pure function of seconds since the phase began, so the motion is
/// testable without a display. The picture is never the only signal: the state and percentage are always
/// written beside it and spoken to VoiceOver.
enum UpdateWavePhase: String, CaseIterable, Sendable {
    case checking, downloading, verifying, ready, installing, failed

    var title: String {
        switch self {
        case .checking: "Checking for updates"
        case .downloading: "Downloading the update"
        case .verifying: "Checking the update is genuine"
        case .ready: "Ready to install"
        case .installing: "Installing"
        case .failed: "Update stopped"
        }
    }

    var crashes: Bool { self == .ready || self == .installing }
    var showsPercent: Bool { self == .downloading || self == .verifying || crashes }
}

struct UpdateCrash: Equatable, Sendable {
    /// 0 to 1 while the crest falls onto the surface.
    var fall: Double
    /// 0 to 1 while droplets arc out and land.
    var splash: Double
    /// 0 to 1 while the surface settles flat and full.
    var calm: Double
    var tick: Bool
}

enum UpdateWaveMotion {
    /// The timeline never asks for more than 30 frames a second.
    static let frameInterval = 1.0 / 30
    static let swellPeriod = 3.2
    static let curlPeriod = 2.4
    static let fallEnd = 0.6
    static let splashEnd = 1.6
    static let calmEnd = 2.6
    static let droplets = 9
    static let layers = 3

    static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    static func percent(_ progress: Double) -> Int { Int((clamp(progress) * 100).rounded(.down)) }

    /// The gentle swell, between -1 and 1.
    static func swell(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return sin(2 * .pi * seconds / swellPeriod)
    }

    static func crash(_ seconds: Double) -> UpdateCrash {
        let t = seconds.isFinite ? max(0, seconds) : 0
        let fall = clamp(t / fallEnd)
        let splash = clamp((t - fallEnd) / (splashEnd - fallEnd))
        let calm = clamp((t - splashEnd) / (calmEnd - splashEnd))
        return UpdateCrash(fall: fall, splash: splash, calm: calm, tick: t >= calmEnd)
    }

    /// The mean water height as a share of the panel, 0 at the bottom and 1 at the top.
    static func level(progress: Double, phase: UpdateWavePhase, seconds: Double) -> Double {
        let filled = 0.08 + 0.84 * clamp(progress)
        switch phase {
        case .checking: return 0.06
        case .downloading, .failed: return filled
        case .verifying: return 0.92
        case .ready, .installing:
            let calm = crash(seconds).calm
            return 0.92 + 0.08 * calm
        }
    }

    /// Wave height as a share of the panel. Zero once the surface has calmed.
    static func amplitude(phase: UpdateWavePhase, seconds: Double) -> Double {
        switch phase {
        case .checking: return 0.02
        case .downloading: return 0.035
        case .verifying: return 0.045
        case .failed: return 0.008
        case .ready, .installing:
            return 0.06 * (1 - crash(seconds).calm)
        }
    }

    /// Where the curling crest is, 0 at the left edge and 1 at the right. It rolls across and wraps.
    static func crest(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        let turns = max(0, seconds) / curlPeriod
        return turns - turns.rounded(.down)
    }

    /// The crest's height above the surface, as a share of the panel. It collapses as the wave crashes.
    static func crestHeight(phase: UpdateWavePhase, seconds: Double) -> Double {
        switch phase {
        case .verifying: return 0.14
        case .ready, .installing: return 0.14 * (1 - crash(seconds).fall)
        default: return 0
        }
    }

    /// The surface height at `x` (0 to 1) for one layer, as a share of the panel from the bottom.
    static func surface(x: Double, layer: Int, progress: Double, phase: UpdateWavePhase, seconds: Double) -> Double {
        let base = level(progress: progress, phase: phase, seconds: seconds)
        let amp = amplitude(phase: phase, seconds: seconds)
        guard amp > 0, x.isFinite, seconds.isFinite else { return clamp(base) }
        let k = Double(layer)
        let speed = 0.6 + 0.25 * k
        let wavelength = 1.0 - 0.18 * k
        let offset = 1.3 * k
        let along = 2 * .pi * (x / wavelength - seconds * speed / 4) + offset
        let swell = 0.4 * self.swell(seconds + k)
        let height = amp * (sin(along) * (1 - 0.2 * k) + swell)
        return clamp(base + height)
    }

    /// One droplet's position (x across, y up from the bottom, both 0 to 1), or nil before it leaves the
    /// water or after it has landed.
    static func droplet(_ index: Int, seconds: Double) -> CGPoint? {
        guard index >= 0, index < droplets, seconds.isFinite else { return nil }
        let t = seconds - fallEnd
        guard t > 0, t < splashEnd - fallEnd else { return nil }
        let share = Double(index) / Double(droplets - 1)
        let angle = (0.3 + 0.4 * share) * .pi
        let speed = 0.9 + 0.25 * sin(Double(index) * 2.1)
        let gravity = 3.2
        let x = 0.62 + cos(angle) * speed * t * 0.5
        let y = 0.92 + sin(angle) * speed * t - gravity * t * t / 2
        guard y >= 0.9, x > 0, x < 1 else { return nil }
        return CGPoint(x: x, y: min(1, y))
    }

    /// True when nothing on screen moves any more, so the timeline can stop.
    static func settled(phase: UpdateWavePhase, seconds: Double) -> Bool {
        if phase == .failed { return true }
        return phase.crashes && crash(seconds).tick
    }
}

/// What VoiceOver says and when.
enum UpdateWaveSpeech {
    static func label(phase: UpdateWavePhase, progress: Double) -> String {
        guard phase.showsPercent else { return phase.title }
        return "\(phase.title), \(UpdateWaveMotion.percent(progress)) per cent"
    }

    static func quarter(_ progress: Double) -> Int { UpdateWaveMotion.percent(progress) / 25 }

    /// An announcement when the phase changes, or when the download crosses 25, 50, 75 or 100 per cent.
    static func announcement(from old: (UpdateWavePhase, Double)?, to new: (UpdateWavePhase, Double)) -> String? {
        let (phase, progress) = new
        if let old, old.0 == phase {
            guard phase == .downloading else { return nil }
            let before = quarter(old.1), after = quarter(progress)
            guard after > before, after > 0 else { return nil }
            return "Downloaded \(after * 25) per cent"
        }
        switch phase {
        case .checking: return "Checking for updates"
        case .downloading: return "Downloading the update"
        case .verifying: return "Checking the update is genuine"
        case .ready: return "Update ready"
        case .installing: return "Installing the update"
        case .failed: return "Update failed"
        }
    }
}

struct UpdateWaveView: View {
    let progress: Double
    let phase: UpdateWavePhase
    /// False while the window is hidden, which stops the timeline.
    var live = true
    var forceStill = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @WaveState private var start = Date()
    @WaveState private var settled = false

    private var still: Bool { reduced || forceStill }

    var body: some View {
        content
            .onChange(of: phase) { _, _ in start = Date(); settled = false }
            .task(id: phase) {
                // Once the crash has calmed, or after a failure, the timeline stops for good.
                let wait = phase.crashes ? UpdateWaveMotion.calmEnd : 0
                guard phase.crashes || phase == .failed else { return }
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                settled = true
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(UpdateWaveSpeech.label(phase: phase, progress: progress)))
    }

    @ViewBuilder private var content: some View {
        if still {
            frame(seconds: UpdateWaveMotion.calmEnd)
        } else {
            TimelineView(.animation(minimumInterval: UpdateWaveMotion.frameInterval, paused: !live || settled)) { tick in
                frame(seconds: settled ? UpdateWaveMotion.calmEnd : max(0, tick.date.timeIntervalSince(start)))
            }
        }
    }

    private func frame(seconds: Double) -> UpdateWaveFrame {
        UpdateWaveFrame(progress: progress, phase: phase, seconds: seconds, still: still,
                        opaque: solid, high: contrast == .increased)
    }
}

/// One drawn frame. Reduce Motion draws a plain level with no wave, crest or droplets.
struct UpdateWaveFrame: View {
    let progress: Double
    let phase: UpdateWavePhase
    let seconds: Double
    var still = false
    var opaque = false
    var high = false
    @Environment(\.colorScheme) private var scheme

    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    private var done: Bool { phase.crashes && (still || UpdateWaveMotion.crash(seconds).tick) }

    var caption: String {
        guard phase.showsPercent else { return phase.title }
        return "\(phase.title) · \(UpdateWaveMotion.percent(progress))%"
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(opaque || high ? palette.surfaceRaised : palette.surfaceRaised.opacity(0.7))
                Canvas { context, size in draw(&context, size) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(high ? palette.textPrimary : Color.white)
                        .shadow(color: opaque ? .clear : .black.opacity(0.25), radius: 3)
                }
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(high ? palette.textPrimary : palette.separator, lineWidth: high ? 2 : 1)
            }
            .frame(minHeight: 96)
            Text(caption)
                .font(.callout.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var colours: [Color] {
        if high { return [Ink.accent, Color.proxaBlue, Ink.base] }
        return [Ink.haze, Color.proxaBlue, Color.proxaSeaGlass]
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let fills = colours
        let shares: [Double] = opaque || high ? [1, 1, 1] : [0.45, 0.6, 0.9]
        if still {
            let level = UpdateWaveMotion.level(progress: progress, phase: phase, seconds: done ? UpdateWaveMotion.calmEnd : 0)
            let top = size.height * (1 - level)
            let rect = CGRect(x: 0, y: top, width: size.width, height: size.height - top)
            context.fill(Path(rect), with: .color(fills[1].opacity(shares[1])))
            if high { context.stroke(Path(CGRect(x: 0, y: top, width: size.width, height: 0)), with: .color(palette.textPrimary), lineWidth: 2) }
            return
        }
        for layer in 0..<UpdateWaveMotion.layers {
            let path = water(layer: layer, size: size)
            context.fill(path, with: .color(fills[layer].opacity(shares[layer])))
            if high && layer == UpdateWaveMotion.layers - 1 {
                context.stroke(path, with: .color(palette.textPrimary), lineWidth: 2)
            }
        }
        curl(&context, size: size, colour: fills[2])
        splash(&context, size: size, colour: fills[2])
    }

    private func water(layer: Int, size: CGSize) -> Path {
        var path = Path()
        let steps = 48
        path.move(to: CGPoint(x: 0, y: size.height))
        for i in 0...steps {
            let x = Double(i) / Double(steps)
            let y = UpdateWaveMotion.surface(x: x, layer: layer, progress: progress, phase: phase, seconds: seconds)
            path.addLine(to: CGPoint(x: x * size.width, y: size.height * (1 - y)))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        return path
    }

    /// A breaking crest: up from the surface, over the top and curling back on itself.
    private func curl(_ context: inout GraphicsContext, size: CGSize, colour: Color) {
        let height = UpdateWaveMotion.crestHeight(phase: phase, seconds: seconds) * size.height
        guard height > 0.5 else { return }
        let position = phase == .verifying ? UpdateWaveMotion.crest(seconds) : 0.62
        let x = position * size.width
        let layer = UpdateWaveMotion.layers - 1
        let surface = UpdateWaveMotion.surface(x: position, layer: layer, progress: progress, phase: phase, seconds: seconds)
        let y = size.height * (1 - surface)
        let w = size.width * 0.12
        var crest = Path()
        crest.move(to: CGPoint(x: x - w * 1.6, y: y))
        crest.addCurve(to: CGPoint(x: x, y: y - height),
                       control1: CGPoint(x: x - w, y: y), control2: CGPoint(x: x - w * 0.5, y: y - height))
        crest.addCurve(to: CGPoint(x: x + w * 0.5, y: y - height * 0.35),
                       control1: CGPoint(x: x + w * 0.5, y: y - height), control2: CGPoint(x: x + w * 0.7, y: y - height * 0.6))
        crest.addCurve(to: CGPoint(x: x + w * 0.9, y: y),
                       control1: CGPoint(x: x + w * 0.2, y: y - height * 0.2), control2: CGPoint(x: x + w * 0.6, y: y))
        crest.closeSubpath()
        context.fill(crest, with: .color(colour.opacity(opaque || high ? 1 : 0.9)))
        context.stroke(crest, with: .color(high ? palette.textPrimary : Color.white.opacity(0.7)), lineWidth: high ? 2 : 1.2)
    }

    private func splash(_ context: inout GraphicsContext, size: CGSize, colour: Color) {
        guard phase.crashes else { return }
        for index in 0..<UpdateWaveMotion.droplets {
            guard let p = UpdateWaveMotion.droplet(index, seconds: seconds) else { continue }
            let r = 2.5 + Double(index % 3)
            let rect = CGRect(x: p.x * size.width - r, y: size.height * (1 - p.y) - r, width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: rect), with: .color(high ? palette.textPrimary : colour))
        }
    }
}
