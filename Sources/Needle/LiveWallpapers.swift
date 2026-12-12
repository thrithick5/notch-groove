import AppKit
import SwiftUI

enum LiveWallpaperName {
    static let all = [
        "Neon Sea", "Glass Bust", "Vortex", "School of Fish", "Black Hole", "Eclipse",
        "Moon Sea", "Rain", "Meadow", "Vinyl", "Snow Night", "Koi Pond",
        "Kaleidoscope", "Ink Bloom"
    ]
    static let symbols = [
        "water.waves", "person.crop.square", "tornado", "fish", "circle.circle", "moonphase.waxing.crescent",
        "moon.stars", "cloud.rain", "leaf", "opticaldisc", "snowflake", "drop",
        "sparkles", "paintbrush"
    ]
}

/// Persisted configuration for live wallpaper intensity and optional music beat sync.
final class LiveWallpaperConfig: ObservableObject {
    static let shared = LiveWallpaperConfig()
    private let d = UserDefaults.standard

    @Published var intensity: Double {
        didSet { d.set(intensity, forKey: "needle.liveWallpaperIntensity") }
    }
    @Published var beatSync: Bool {
        didSet { d.set(beatSync, forKey: "needle.liveWallpaperBeatSync") }
    }

    private init() {
        intensity = d.object(forKey: "needle.liveWallpaperIntensity") as? Double ?? 1.0
        beatSync = d.object(forKey: "needle.liveWallpaperBeatSync") as? Bool ?? true
    }
}

/// Lightweight beat signal receiver for live wallpapers (wired to `BeatDetector` in Wave 2).
final class LiveWallpaperBeatSource: ObservableObject {
    static let shared = LiveWallpaperBeatSource()

    @Published private(set) var beatPulse: Double = 0.0
    @Published private(set) var bass: Double = 0.0
    private var lastSignalDate: Date = .distantPast
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("needleAudioSpectrumUpdate"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, let info = note.userInfo else { return }
            if let pulse = info["beatPulse"] as? Double {
                self.beatPulse = min(max(pulse, 0), 1)
            }
            if let bass = info["bass"] as? Double {
                self.bass = min(max(bass, 0), 1)
            }
            self.lastSignalDate = Date()
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func pulse(at date: Date, playing: Bool, beatSync: Bool, reduceMotion: Bool) -> Double {
        if reduceMotion {
            return 0.12
        }
        if beatSync && Date().timeIntervalSince(lastSignalDate) < 1.2 {
            return min(max(beatPulse * 0.7 + bass * 0.4, 0), 1)
        }
        if playing && beatSync {
            let t = date.timeIntervalSince1970 * (104.0 / 60.0)
            return 1.0 - t.truncatingRemainder(dividingBy: 1.0)
        }
        let slow = date.timeIntervalSince1970 * 0.18
        return 0.35 * (0.5 + 0.5 * sin(slow * .pi * 2))
    }
}

/// The live wallpapers: 14 GPU-backed scenes drawn behind the desktop that adapt
/// to album tint, intensity, optional music beat sync, and Reduce Motion.
struct LiveWallpaperView: View {
    var kind: Int
    var playing: Bool
    var tint: Color
    var intensity: Double? = nil
    var beatSync: Bool? = nil

    @ObservedObject private var config = LiveWallpaperConfig.shared
    @ObservedObject private var beatSource = LiveWallpaperBeatSource.shared
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private var reduceMotion: Bool {
        envReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        let activeIntensity = min(max(intensity ?? config.intensity, 0.15), 2.0)
        let activeBeatSync = beatSync ?? config.beatSync
        let interval = reduceMotion ? (1.0 / 6.0) : (playing ? (1.0 / 30.0) : (1.0 / 15.0))

        TimelineView(.animation(minimumInterval: interval)) { ctx in
            Canvas { context, size in
                let rawTime = ctx.date.timeIntervalSince1970
                // Calm slow drift when Reduce Motion is enabled
                let time = reduceMotion ? rawTime * 0.08 : rawTime * (0.7 + 0.3 * activeIntensity)
                let pulse = beatSource.pulse(
                    at: ctx.date,
                    playing: playing,
                    beatSync: activeBeatSync,
                    reduceMotion: reduceMotion
                ) * activeIntensity

                let scene = ((kind % 14) + 14) % 14
                switch scene {
                case 0: neonSea(context, size, time, pulse, tint, activeIntensity)
                case 1: glassBust(context, size, time, pulse, tint, activeIntensity)
                case 2: vortex(context, size, time, pulse, tint, activeIntensity)
                case 3: schoolOfFish(context, size, time, pulse, tint, activeIntensity)
                case 4: blackHole(context, size, time, pulse, tint, activeIntensity)
                case 5: eclipse(context, size, time, pulse, tint, activeIntensity)
                case 6: moonSea(context, size, time, pulse, tint, activeIntensity)
                case 7: rain(context, size, time, pulse, tint, activeIntensity)
                case 8: meadow(context, size, time, pulse, tint, activeIntensity)
                case 9: vinyl(context, size, time, pulse, tint, activeIntensity)
                case 10: snowNight(context, size, time, pulse, tint, activeIntensity)
                case 11: koiPond(context, size, time, pulse, tint, activeIntensity)
                case 12: kaleidoscope(context, size, time, pulse, tint, activeIntensity)
                default: inkBloom(context, size, time, pulse, tint, activeIntensity)
                }
            }
            .drawingGroup()
        }
        .ignoresSafeArea()
    }

    // MARK: - 0: Neon Sea

    private func neonSea(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.09), tint.opacity(0.32 * min(intensity, 1.4))]),
                startPoint: .zero,
                endPoint: CGPoint(x: s.width, y: s.height)
            )
        )
        let horizon = s.height * 0.56
        let sunCenter = CGPoint(x: s.width * 0.72, y: horizon - s.height * 0.08)
        let sunR = min(s.width, s.height) * 0.09 + CGFloat(p) * 6
        c.fill(
            Path(ellipseIn: CGRect(x: sunCenter.x - sunR, y: sunCenter.y - sunR, width: sunR * 2, height: sunR * 2)),
            with: .radialGradient(
                Gradient(colors: [tint.opacity(0.65), tint.opacity(0.05)]),
                center: sunCenter,
                startRadius: 2,
                endRadius: sunR * 1.4
            )
        )
        for i in 0..<10 {
            let y = horizon + CGFloat(i) * (s.height * 0.043)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: y))
            for x in stride(from: 0.0, through: s.width, by: 10) {
                let wave = sin(Double(x) * 0.012 + t * (1.1 + Double(i) * 0.12)) * (3 + Double(i) * 1.5) * intensity
                path.addLine(to: CGPoint(x: x, y: y + CGFloat(wave) * (0.65 + p * 0.65)))
            }
            c.stroke(path, with: .color(tint.opacity(0.10 + Double(i) * 0.045)), lineWidth: 1.4)
        }
    }

    // MARK: - 1: Glass Bust

    private func glassBust(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .linearGradient(
                Gradient(colors: [Color.black, tint.opacity(0.45)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: s.height)
            )
        )
        let cx = s.width / 2, cy = s.height * 0.58
        let head = CGRect(x: cx - s.width * 0.09, y: cy - s.height * 0.25,
                          width: s.width * 0.18, height: s.height * 0.30)
        c.stroke(Path(ellipseIn: head), with: .color(.white.opacity(0.45)), lineWidth: 1.3)
        let shoulders = Path { path in
            path.move(to: CGPoint(x: cx - s.width * 0.21, y: s.height))
            path.addQuadCurve(to: CGPoint(x: cx + s.width * 0.21, y: s.height),
                              control: CGPoint(x: cx, y: s.height * 0.60))
        }
        c.stroke(shoulders, with: .color(.white.opacity(0.32 + p * 0.28)), lineWidth: 1.4)
        for i in 0..<4 {
            let off = CGFloat(i) * CGFloat(sin(t * 0.45 + Double(i))) * 16 * CGFloat(intensity)
            c.stroke(
                Path(ellipseIn: head.insetBy(dx: CGFloat(i) * -22 - off * 0.2, dy: CGFloat(i) * -26)),
                with: .color(tint.opacity(0.22 - Double(i) * 0.04)),
                lineWidth: 1.1
            )
        }
        c.fill(
            Path(ellipseIn: head.insetBy(dx: 20, dy: 28)),
            with: .radialGradient(
                Gradient(colors: [.white.opacity(0.24 + p * 0.1), .clear]),
                center: CGPoint(x: cx, y: cy - s.height * 0.1),
                startRadius: 2,
                endRadius: s.height * 0.22
            )
        )
    }

    // MARK: - 2: Vortex

    private func vortex(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.black))
        let center = CGPoint(x: s.width / 2, y: s.height / 2)
        let minDim = Double(min(s.width, s.height))
        for i in 0..<14 {
            let base = Double(i) / 14.0
            var path = Path()
            for step in 0...55 {
                let a = base * .pi * 2 + Double(step) * 0.17 + t * (0.45 + base * 0.75)
                let r = minDim * 0.02 + Double(step) * minDim * 0.0082
                let pt = CGPoint(x: center.x + CGFloat(cos(a) * r), y: center.y + CGFloat(sin(a) * r * 0.72))
                if step == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            c.stroke(
                path,
                with: .color(tint.opacity((0.12 + base * 0.26) * min(intensity, 1.3))),
                style: StrokeStyle(lineWidth: 0.9 + base * 1.8, lineCap: .round)
            )
        }
        let glow = 58 + p * 24
        c.fill(
            Path(ellipseIn: CGRect(x: center.x - glow, y: center.y - glow * 0.7, width: glow * 2, height: glow * 1.4)),
            with: .radialGradient(Gradient(colors: [tint.opacity(0.75), .clear]), center: center, startRadius: 1, endRadius: glow)
        )
    }

    // MARK: - 3: School of Fish

    private func schoolOfFish(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.0, green: 0.09, blue: 0.18), .black]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: s.height)
            )
        )
        for i in 0..<20 {
            let seed = Double(i) * 37.13
            let baseY = (sin(seed) * 0.45 + 0.5) * Double(s.height)
            let speed = (18 + fmod(seed * 3, 38)) * intensity
            let x = (t * speed + seed * 40).truncatingRemainder(dividingBy: Double(s.width) + 160) - 80
            let y = baseY + sin(t * 1.2 + seed) * 24 * intensity
            let body = CGRect(x: x, y: y, width: 15 + fmod(seed, 10), height: 6 + fmod(seed, 5))
            c.fill(Path(ellipseIn: body.insetBy(dx: 2, dy: 1)), with: .color(tint.opacity(0.5 + p * 0.2)))
            let wag = sin(t * 7 + seed) * 3
            var tail = Path()
            tail.move(to: CGPoint(x: body.minX + 2, y: body.midY))
            tail.addLine(to: CGPoint(x: body.minX - 7, y: body.midY - 4 + wag))
            tail.addLine(to: CGPoint(x: body.minX - 7, y: body.midY + 4 + wag))
            c.fill(tail, with: .color(tint.opacity(0.36)))
        }
    }

    // MARK: - 4: Black Hole

    private func blackHole(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(red: 0.01, green: 0.01, blue: 0.02)))
        let center = CGPoint(x: s.width / 2, y: s.height / 2)
        let rCore = min(s.width, s.height) * 0.13

        // Accretion disk rings
        for ring in 0..<8 {
            let ratio = 1.3 + Double(ring) * 0.22
            let rx = rCore * CGFloat(ratio * 1.65)
            let ry = rCore * CGFloat(ratio * 0.46)
            let rect = CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)
            c.stroke(
                Path(ellipseIn: rect),
                with: .color(tint.opacity(max(0.06, (0.42 - Double(ring) * 0.04) * min(intensity, 1.4)))),
                lineWidth: 3.2 - CGFloat(ring) * 0.28
            )
        }
        // Gravitational lensing halo
        let haloR = rCore * (1.9 + CGFloat(p) * 0.18)
        c.fill(
            Path(ellipseIn: CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)),
            with: .radialGradient(
                Gradient(colors: [tint.opacity(0.45), tint.opacity(0.12), .clear]),
                center: center,
                startRadius: rCore * 0.85,
                endRadius: haloR
            )
        )
        // Event horizon void
        c.fill(
            Path(ellipseIn: CGRect(x: center.x - rCore, y: center.y - rCore, width: rCore * 2, height: rCore * 2)),
            with: .color(.black)
        )
        c.stroke(
            Path(ellipseIn: CGRect(x: center.x - rCore, y: center.y - rCore, width: rCore * 2, height: rCore * 2)),
            with: .color(.white.opacity(0.28 + p * 0.16)),
            lineWidth: 1.5
        )
        // Inward-spiraling starlight
        for i in 0..<32 {
            let seed = Double(i) * 17.3
            let cycle = (t * 0.25 + seed).truncatingRemainder(dividingBy: 1.0)
            let angle = seed + t * (0.9 + (1.0 - cycle) * 1.4)
            let dist = rCore * CGFloat(1.15 + (1.0 - cycle) * 2.5)
            let px = center.x + CGFloat(cos(angle)) * dist
            let py = center.y + CGFloat(sin(angle)) * dist * 0.72
            c.fill(Path(ellipseIn: CGRect(x: px - 1.5, y: py - 1.5, width: 3, height: 3)),
                   with: .color(.white.opacity(0.65 * (1.0 - cycle))))
        }
    }

    // MARK: - 5: Eclipse

    private func eclipse(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(Path(CGRect(origin: .zero, size: s)),
               with: .radialGradient(
                Gradient(colors: [Color(red: 0.05, green: 0.04, blue: 0.10), .black]),
                center: CGPoint(x: s.width / 2, y: s.height / 2),
                startRadius: 20,
                endRadius: max(s.width, s.height) * 0.75
               ))
        // Subtle background stars
        for i in 0..<36 {
            let seed = Double(i) * 29.3
            let x = fmod(seed * 97, Double(s.width))
            let y = fmod(seed * 53, Double(s.height))
            let twinkle = 0.25 + 0.45 * (0.5 + 0.5 * sin(t * 1.4 + seed))
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)),
                   with: .color(.white.opacity(twinkle)))
        }
        let center = CGPoint(x: s.width / 2, y: s.height * 0.48)
        let r = min(s.width, s.height) * 0.17
        // Solar corona
        let coronaR = r * (2.4 + CGFloat(p) * 0.22 * CGFloat(intensity))
        c.fill(
            Path(ellipseIn: CGRect(x: center.x - coronaR, y: center.y - coronaR, width: coronaR * 2, height: coronaR * 2)),
            with: .radialGradient(
                Gradient(colors: [.white.opacity(0.65), tint.opacity(0.45), .clear]),
                center: center,
                startRadius: r * 0.92,
                endRadius: coronaR
            )
        )
        // Rotating prominence arcs
        for i in 0..<6 {
            let a = t * 0.22 + Double(i) * (.pi / 3)
            let arcStart = center.x + CGFloat(cos(a)) * r * 1.02
            let arcY = center.y + CGFloat(sin(a)) * r * 1.02
            let flareR = r * (0.28 + CGFloat(p) * 0.08)
            c.fill(
                Path(ellipseIn: CGRect(x: arcStart - flareR, y: arcY - flareR, width: flareR * 2, height: flareR * 2)),
                with: .radialGradient(Gradient(colors: [tint.opacity(0.55), .clear]),
                                      center: CGPoint(x: arcStart, y: arcY), startRadius: 1, endRadius: flareR)
            )
        }
        // Moon disc
        c.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
               with: .color(.black))
        c.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                 with: .color(.white.opacity(0.6)), lineWidth: 1.2)
    }

    // MARK: - 6: Moon Sea

    private func moonSea(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        let horizon = s.height * 0.52
        c.fill(
            Path(CGRect(x: 0, y: 0, width: s.width, height: horizon)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.08), tint.opacity(0.22)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: horizon)
            )
        )
        let moonCenter = CGPoint(x: s.width * 0.5, y: horizon * 0.44)
        let moonR = min(s.width, s.height) * 0.09
        c.fill(
            Path(ellipseIn: CGRect(x: moonCenter.x - moonR * 2.2, y: moonCenter.y - moonR * 2.2, width: moonR * 4.4, height: moonR * 4.4)),
            with: .radialGradient(Gradient(colors: [.white.opacity(0.26 + p * 0.08), .clear]),
                                  center: moonCenter, startRadius: moonR * 0.6, endRadius: moonR * 2.2)
        )
        c.fill(Path(ellipseIn: CGRect(x: moonCenter.x - moonR, y: moonCenter.y - moonR, width: moonR * 2, height: moonR * 2)),
               with: .color(Color(white: 0.94)))

        // Sea base
        c.fill(
            Path(CGRect(x: 0, y: horizon, width: s.width, height: s.height - horizon)),
            with: .linearGradient(
                Gradient(colors: [tint.opacity(0.18), Color(red: 0.01, green: 0.02, blue: 0.05)]),
                startPoint: CGPoint(x: 0, y: horizon),
                endPoint: CGPoint(x: 0, y: s.height)
            )
        )
        // Shimmering moonlight column
        for row in 0..<24 {
            let norm = Double(row) / 24.0
            let y = horizon + CGFloat(norm) * (s.height - horizon)
            let halfW = CGFloat((16 + norm * 42) * (0.7 + 0.4 * sin(t * 1.8 + Double(row))))
            let drift = CGFloat(sin(t * 1.3 + Double(row) * 0.7) * 10 * intensity)
            let rect = CGRect(x: moonCenter.x - halfW + drift, y: y, width: halfW * 2, height: 2.5)
            c.fill(Path(roundedRect: rect, cornerRadius: 1.2),
                   with: .color(.white.opacity(0.32 * (1.0 - norm * 0.55) + p * 0.08)))
        }
    }

    // MARK: - 7: Rain

    private func rain(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.07), tint.opacity(0.24)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: s.height)
            )
        )
        // Soft bokeh glows
        for b in 0..<8 {
            let seed = Double(b) * 31.4
            let bx = fmod(seed * 73, Double(s.width))
            let by = s.height * 0.65 + CGFloat(fmod(seed * 19, Double(s.height) * 0.25))
            let br = CGFloat(18 + fmod(seed * 7, 26))
            c.fill(Path(ellipseIn: CGRect(x: CGFloat(bx) - br, y: by - br, width: br * 2, height: br * 2)),
                   with: .radialGradient(Gradient(colors: [tint.opacity(0.18 + p * 0.08), .clear]),
                                         center: CGPoint(x: bx, y: by), startRadius: 1, endRadius: br))
        }
        // Falling raindrops
        let dropCount = Int(45 + 25 * min(intensity, 1.5))
        for j in 0..<dropCount {
            let seed = Double(j) * 7.3
            let speed = (520 + fmod(seed * 11, 280)) * intensity
            let y = fmod(t * speed + seed * 40, Double(s.height) + 80)
            let rx = fmod(seed * 61, Double(s.width))
            var drop = Path()
            drop.move(to: CGPoint(x: rx, y: y))
            drop.addLine(to: CGPoint(x: rx - 2.5, y: y + 16))
            c.stroke(drop, with: .color(.white.opacity(0.22)), lineWidth: 1.0)
        }
        // Puddle ripples
        for r in 0..<7 {
            let seed = Double(r) * 19.1
            let phase = (t * 0.6 + seed * 0.13).truncatingRemainder(dividingBy: 1.0)
            let cx = fmod(seed * 89, Double(s.width))
            let cy = Double(s.height) * (0.72 + fmod(seed, 0.24))
            let rad = CGFloat(6 + phase * 38)
            c.stroke(
                Path(ellipseIn: CGRect(x: CGFloat(cx) - rad, y: CGFloat(cy) - rad * 0.35, width: rad * 2, height: rad * 0.7)),
                with: .color(tint.opacity((1.0 - phase) * 0.35)),
                lineWidth: 1.1
            )
        }
    }

    // MARK: - 8: Meadow

    private func meadow(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.04, green: 0.07, blue: 0.11), tint.opacity(0.32)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: s.height)
            )
        )
        // Rolling meadow hills
        for layer in 0..<3 {
            var hill = Path()
            let baseY = s.height * (0.58 + Double(layer) * 0.12)
            hill.move(to: CGPoint(x: 0, y: s.height))
            for x in stride(from: 0.0, through: s.width, by: 12) {
                let y = baseY + CGFloat(sin(Double(x) * 0.005 + Double(layer) * 1.5 + t * 0.12) * 26)
                hill.addLine(to: CGPoint(x: x, y: y))
            }
            hill.addLine(to: CGPoint(x: s.width, y: s.height))
            hill.closeSubpath()
            let green = Color(red: 0.08, green: 0.20 + Double(layer) * 0.05, blue: 0.14)
            c.fill(hill, with: .color(green.opacity(0.75)))
        }
        // Swaying grass blades
        let count = 65
        for i in 0..<count {
            let x = CGFloat(Double(i) / Double(count)) * s.width + CGFloat(sin(Double(i) * 3.1) * 6)
            let h = CGFloat(28 + (i % 5) * 10)
            let sway = CGFloat(sin(t * 1.4 + Double(i) * 0.35) * 12 * intensity)
            var blade = Path()
            blade.move(to: CGPoint(x: x, y: s.height))
            blade.addQuadCurve(
                to: CGPoint(x: x + sway, y: s.height - h),
                control: CGPoint(x: x + sway * 0.35, y: s.height - h * 0.5)
            )
            c.stroke(blade, with: .color(tint.opacity(0.28 + p * 0.15)), lineWidth: 1.3)
        }
        // Drifting fireflies
        for f in 0..<18 {
            let seed = Double(f) * 23.7
            let fx = fmod(seed * 67 + t * 14, Double(s.width))
            let fy = Double(s.height) * (0.45 + 0.45 * (0.5 + 0.5 * sin(t * 0.5 + seed)))
            let glow = 0.35 + 0.55 * (0.5 + 0.5 * sin(t * 2.2 + seed))
            c.fill(Path(ellipseIn: CGRect(x: fx - 3, y: fy - 3, width: 6, height: 6)),
                   with: .color(tint.opacity(glow)))
        }
    }

    // MARK: - 9: Vinyl

    private func vinyl(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .radialGradient(
                Gradient(colors: [tint.opacity(0.28 + p * 0.14), Color.black]),
                center: CGPoint(x: s.width / 2, y: s.height / 2),
                startRadius: 20,
                endRadius: max(s.width, s.height) * 0.72
            )
        )
        let center = CGPoint(x: s.width / 2, y: s.height / 2)
        let rMax = min(s.width, s.height) * 0.38
        c.fill(Path(ellipseIn: CGRect(x: center.x - rMax, y: center.y - rMax, width: rMax * 2, height: rMax * 2)),
               with: .color(Color(white: 0.06)))

        // Grooves
        for g in 0..<18 {
            let r = rMax * (0.36 + CGFloat(g) * 0.034)
            c.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                     with: .color(.white.opacity(g % 3 == 0 ? 0.10 : 0.04)), lineWidth: 0.9)
        }

        // Rotating specular light sheen
        let sheenAngle = t * 0.8 * intensity
        for k in 0..<2 {
            let a = sheenAngle + Double(k) * .pi
            var wedge = Path()
            wedge.move(to: center)
            wedge.addArc(center: center, radius: rMax, startAngle: .radians(a - 0.18), endAngle: .radians(a + 0.18), clockwise: false)
            wedge.closeSubpath()
            c.fill(wedge, with: .color(.white.opacity(0.06)))
        }

        // Center album label
        let labelR = rMax * 0.30
        c.fill(Path(ellipseIn: CGRect(x: center.x - labelR, y: center.y - labelR, width: labelR * 2, height: labelR * 2)),
               with: .color(tint.opacity(0.85)))
        let spindleR: CGFloat = 5
        c.fill(Path(ellipseIn: CGRect(x: center.x - spindleR, y: center.y - spindleR, width: spindleR * 2, height: spindleR * 2)),
               with: .color(.black))
    }

    // MARK: - 10: Snow Night

    private func snowNight(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.10), tint.opacity(0.28)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: s.height)
            )
        )
        // Soft winter horizon ridge
        var ridge = Path()
        ridge.move(to: CGPoint(x: 0, y: s.height))
        for x in stride(from: 0.0, through: s.width, by: 16) {
            let y = s.height * 0.80 + CGFloat(sin(Double(x) * 0.006) * 24)
            ridge.addLine(to: CGPoint(x: x, y: y))
        }
        ridge.addLine(to: CGPoint(x: s.width, y: s.height))
        ridge.closeSubpath()
        c.fill(ridge, with: .color(Color.white.opacity(0.10)))

        // Falling snowflakes with gentle wind drift
        let flakes = 64
        for i in 0..<flakes {
            let seed = Double(i) * 13.7
            let depth = 0.4 + fmod(seed, 0.8)
            let speed = (22 + fmod(seed * 3, 35)) * depth * intensity
            let y = fmod(t * speed + seed * 37, Double(s.height) + 20) - 10
            let x = fmod(seed * 71 + sin(t * 0.7 + seed) * 24 + t * 8, Double(s.width) + 20) - 10
            let r = CGFloat(1.2 + depth * 2.2 + p * 0.4)
            c.fill(
                Path(ellipseIn: CGRect(x: CGFloat(x) - r, y: CGFloat(y) - r, width: r * 2, height: r * 2)),
                with: .color(.white.opacity(0.35 + depth * 0.4))
            )
        }
    }

    // MARK: - 11: Koi Pond

    private func koiPond(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .radialGradient(
                Gradient(colors: [Color(red: 0.02, green: 0.14, blue: 0.16), Color(red: 0.01, green: 0.04, blue: 0.06)]),
                center: CGPoint(x: s.width * 0.5, y: s.height * 0.5),
                startRadius: 20,
                endRadius: max(s.width, s.height) * 0.75
            )
        )
        // Water ripples
        for r in 0..<4 {
            let phase = (t * 0.24 + Double(r) * 0.25).truncatingRemainder(dividingBy: 1.0)
            let cx = s.width * CGFloat(0.25 + Double(r) * 0.16)
            let cy = s.height * CGFloat(0.32 + Double(r % 2) * 0.34)
            let rad = CGFloat(12 + phase * 70)
            c.stroke(Path(ellipseIn: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2)),
                     with: .color(.white.opacity((1.0 - phase) * 0.14)), lineWidth: 1.0)
        }
        // Lily pads
        for pad in 0..<5 {
            let seed = Double(pad) * 41.2
            let px = s.width * CGFloat(0.15 + fmod(seed * 0.17, 0.72))
            let py = s.height * CGFloat(0.18 + fmod(seed * 0.23, 0.65))
            let r = CGFloat(18 + (pad % 3) * 8)
            c.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                   with: .color(Color(red: 0.09, green: 0.32, blue: 0.20).opacity(0.55)))
        }
        // Swimming koi
        for k in 0..<5 {
            let seed = Double(k) * 2.1
            let pathAngle = t * 0.35 * intensity + seed
            let rx = s.width * 0.28
            let ry = s.height * 0.24
            let kx = s.width * 0.5 + CGFloat(cos(pathAngle)) * rx
            let ky = s.height * 0.5 + CGFloat(sin(pathAngle * 1.3)) * ry
            let koiColor = (k % 2 == 0) ? tint.opacity(0.85) : Color(red: 0.96, green: 0.45, blue: 0.24).opacity(0.85)
            c.fill(Path(ellipseIn: CGRect(x: kx - 12, y: ky - 5, width: 24, height: 10)),
                   with: .color(koiColor))
            let wag = CGFloat(sin(t * 5 + seed) * 5)
            var tail = Path()
            tail.move(to: CGPoint(x: kx - 10, y: ky))
            tail.addLine(to: CGPoint(x: kx - 20, y: ky - 5 + wag))
            tail.addLine(to: CGPoint(x: kx - 20, y: ky + 5 + wag))
            c.fill(tail, with: .color(koiColor.opacity(0.65 + p * 0.15)))
        }
    }

    // MARK: - 12: Kaleidoscope

    private func kaleidoscope(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.black))
        let center = CGPoint(x: s.width / 2, y: s.height / 2)
        let maxR = min(s.width, s.height) * 0.48
        let symmetry = 10

        for ring in 1...5 {
            let ringR = maxR * CGFloat(ring) / 5.0
            let spin = t * (0.18 + Double(ring) * 0.05) * (ring % 2 == 0 ? 1 : -1)
            for sector in 0..<symmetry {
                let a0 = Double(sector) / Double(symmetry) * .pi * 2 + spin
                let a1 = a0 + .pi / Double(symmetry)
                let tipR = ringR * CGFloat(0.88 + 0.12 * sin(t * 1.4 + Double(ring)))
                var facet = Path()
                facet.move(to: center)
                facet.addLine(to: CGPoint(x: center.x + CGFloat(cos(a0)) * tipR,
                                          y: center.y + CGFloat(sin(a0)) * tipR))
                facet.addLine(to: CGPoint(x: center.x + CGFloat(cos(a1)) * ringR * 0.72,
                                          y: center.y + CGFloat(sin(a1)) * ringR * 0.72))
                facet.closeSubpath()
                let opacity = (0.09 + Double(5 - ring) * 0.04 + p * 0.06) * min(intensity, 1.3)
                c.fill(facet, with: .color(tint.opacity(opacity)))
                c.stroke(facet, with: .color(.white.opacity(0.08)), lineWidth: 0.7)
            }
        }
    }

    // MARK: - 13: Ink Bloom

    private func inkBloom(_ c: GraphicsContext, _ s: CGSize, _ t: Double, _ p: Double, _ tint: Color, _ intensity: Double) {
        c.fill(
            Path(CGRect(origin: .zero, size: s)),
            with: .radialGradient(
                Gradient(colors: [Color(red: 0.06, green: 0.05, blue: 0.09), .black]),
                center: CGPoint(x: s.width / 2, y: s.height / 2),
                startRadius: 10,
                endRadius: max(s.width, s.height) * 0.75
            )
        )
        let center = CGPoint(x: s.width / 2, y: s.height / 2)
        for blob in 0..<9 {
            let seed = Double(blob) * 1.83
            let angle = seed + t * 0.14
            let drift = CGFloat(30 + (blob % 4) * 26) * CGFloat(sin(t * 0.4 + seed) * 0.5 + 0.7)
            let bx = center.x + CGFloat(cos(angle)) * drift
            let by = center.y + CGFloat(sin(angle * 0.9)) * drift * 0.7
            let r = min(s.width, s.height) * CGFloat(0.14 + 0.06 * sin(t * 0.5 + seed)) * CGFloat(0.85 + p * 0.25)
            c.fill(
                Path(ellipseIn: CGRect(x: bx - r, y: by - r * 0.85, width: r * 2, height: r * 1.7)),
                with: .radialGradient(
                    Gradient(colors: [
                        tint.opacity(0.24 * min(intensity, 1.3)),
                        tint.opacity(0.08),
                        .clear
                    ]),
                    center: CGPoint(x: bx, y: by),
                    startRadius: 4,
                    endRadius: r
                )
            )
        }
    }
}
