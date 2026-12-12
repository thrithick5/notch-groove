import AppKit
import SwiftUI

enum LyricStyleName {
    static let all = [
        "Lines", "Big Words", "Lens", "Stars", "Terminal",
        "Chrome", "Fly-Through", "Tunnel", "Spiral", "Globe",
        "Zoom", "Waveform", "Collage", "Wave"
    ]
    static let symbols = [
        "text.alignleft", "textformat.size.larger", "circle.dotted", "sparkles", "terminal",
        "wand.and.stars", "paperplane", "scope", "tornado", "globe",
        "arrow.up.left.and.arrow.down.right", "waveform", "rectangle.3.group", "water.waves"
    ]
}

enum LyricBackgroundName {
    static let all = ["Black", "White", "Cover", "Aura", "Live"]
}

enum LyricFontFamily: Int, CaseIterable, Codable, Identifiable {
    case rounded = 0
    case system = 1
    case serif = 2
    case monospaced = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .system: return "Sans"
        case .serif: return "Serif"
        case .monospaced: return "Mono"
        }
    }

    var design: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .system: return .default
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }
}

enum LyricFontWeight: Int, CaseIterable, Codable, Identifiable {
    case light = 0
    case regular = 1
    case medium = 2
    case semibold = 3
    case bold = 4
    case heavy = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .light: return "Light"
        case .regular: return "Regular"
        case .medium: return "Medium"
        case .semibold: return "Semibold"
        case .bold: return "Bold"
        case .heavy: return "Heavy"
        }
    }

    var swiftUIWeight: Font.Weight {
        switch self {
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        }
    }
}

enum LyricTextAlignment: Int, CaseIterable, Codable, Identifiable {
    case leading = 0
    case center = 1
    case trailing = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        }
    }

    var multiline: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var horizontal: HorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

/// Optional persisted lyric typography/motion customizations layered cleanly on
/// top of `Settings` so Wave 2 UI can bind without breaking existing callers.
final class LyricCustomization: ObservableObject {
    static let shared = LyricCustomization()
    private let d = UserDefaults.standard

    @Published var fontFamily: LyricFontFamily {
        didSet { d.set(fontFamily.rawValue, forKey: "needle.lyricFontFamily") }
    }
    @Published var fontSizeMultiplier: Double {
        didSet { d.set(fontSizeMultiplier, forKey: "needle.lyricFontSizeMultiplier") }
    }
    @Published var fontWeight: LyricFontWeight {
        didSet { d.set(fontWeight.rawValue, forKey: "needle.lyricFontWeight") }
    }
    @Published var textAlignment: LyricTextAlignment {
        didSet { d.set(textAlignment.rawValue, forKey: "needle.lyricTextAlignment") }
    }
    @Published var lineSpacing: Double {
        didSet { d.set(lineSpacing, forKey: "needle.lyricLineSpacing") }
    }
    @Published var wordSpacing: Double {
        didSet { d.set(wordSpacing, forKey: "needle.lyricWordSpacing") }
    }
    @Published var letterSpacing: Double {
        didSet { d.set(letterSpacing, forKey: "needle.lyricLetterSpacing") }
    }
    @Published var animationSpeed: Double {
        didSet { d.set(animationSpeed, forKey: "needle.lyricAnimationSpeed") }
    }
    @Published var rotation: Double {
        didSet { d.set(rotation, forKey: "needle.lyricRotation") }
    }
    @Published var backgroundOpacity: Double {
        didSet { d.set(backgroundOpacity, forKey: "needle.lyricBackgroundOpacity") }
    }

    private init() {
        fontFamily = LyricFontFamily(rawValue: d.object(forKey: "needle.lyricFontFamily") as? Int ?? 0) ?? .rounded
        fontSizeMultiplier = d.object(forKey: "needle.lyricFontSizeMultiplier") as? Double ?? 1.0
        fontWeight = LyricFontWeight(rawValue: d.object(forKey: "needle.lyricFontWeight") as? Int ?? 3) ?? .semibold
        textAlignment = LyricTextAlignment(rawValue: d.object(forKey: "needle.lyricTextAlignment") as? Int ?? 1) ?? .center
        lineSpacing = d.object(forKey: "needle.lyricLineSpacing") as? Double ?? 8.0
        wordSpacing = d.object(forKey: "needle.lyricWordSpacing") as? Double ?? 8.0
        letterSpacing = d.object(forKey: "needle.lyricLetterSpacing") as? Double ?? 0.0
        animationSpeed = d.object(forKey: "needle.lyricAnimationSpeed") as? Double ?? 1.0
        rotation = d.object(forKey: "needle.lyricRotation") as? Double ?? 0.0
        backgroundOpacity = d.object(forKey: "needle.lyricBackgroundOpacity") as? Double ?? 0.92
    }

    func reset() {
        fontFamily = .rounded
        fontSizeMultiplier = 1.0
        fontWeight = .semibold
        textAlignment = .center
        lineSpacing = 8.0
        wordSpacing = 8.0
        letterSpacing = 0.0
        animationSpeed = 1.0
        rotation = 0.0
        backgroundOpacity = 0.92
    }
}

struct LyricTheme {
    var base: Color
    var accent: Color
    var onDark: Bool = true
    var scatter: Double = 0.25
    var coverInsideWords: Bool = false

    // Expanded customization parameters with defaults preserving backward compatibility
    var fontFamily: LyricFontFamily = .rounded
    var fontSizeMultiplier: Double = 1.0
    var fontWeight: LyricFontWeight = .semibold
    var textAlignment: LyricTextAlignment = .center
    var lineSpacing: Double = 8.0
    var wordSpacing: Double = 8.0
    var letterSpacing: Double = 0.0
    var animationSpeed: Double = 1.0
    var rotation: Double = 0.0
    var backgroundOpacity: Double = 0.92

    var accentColor: Color {
        get { accent }
        set { accent = newValue }
    }

    func font(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font {
        let scaled = max(8, size * CGFloat(max(0.5, min(fontSizeMultiplier, 2.2))))
        return .system(size: scaled, weight: weight ?? fontWeight.swiftUIWeight, design: design ?? fontFamily.design)
    }

    func animDuration(_ baseSeconds: Double) -> Double {
        let speed = max(0.25, min(animationSpeed, 3.0))
        return baseSeconds / speed
    }

    static func make(tint: Color, settings: Settings) -> LyricTheme {
        let onDark = settings.lyricBackground != 1
        let base: Color
        if settings.lyricColorMode == 1 {
            base = colorFromHex(settings.lyricHex)
        } else {
            base = onDark ? .white : .black
        }
        let custom = LyricCustomization.shared
        return LyricTheme(
            base: base,
            accent: tint,
            onDark: onDark,
            scatter: settings.lyricScatter,
            coverInsideWords: settings.lyricCoverInsideWords,
            fontFamily: custom.fontFamily,
            fontSizeMultiplier: custom.fontSizeMultiplier,
            fontWeight: custom.fontWeight,
            textAlignment: custom.textAlignment,
            lineSpacing: custom.lineSpacing,
            wordSpacing: custom.wordSpacing,
            letterSpacing: custom.letterSpacing,
            animationSpeed: custom.animationSpeed,
            rotation: custom.rotation,
            backgroundOpacity: custom.backgroundOpacity
        )
    }
}

/// Self-contained audio spectrum bridge for Waveform lyrics. Listens for optional
/// `needleAudioSpectrumUpdate` notifications (wired in Wave 2 to `BeatDetector.shared`)
/// and falls back smoothly when live capture is not active.
final class LyricAudioReactiveSource: ObservableObject {
    static let shared = LyricAudioReactiveSource()
    static let updateNotification = Notification.Name("needleAudioSpectrumUpdate")

    @Published private(set) var bars: [Double] = Array(repeating: 0.25, count: 24)
    @Published private(set) var amplitude: Double = 0.3
    @Published private(set) var beatPulse: Double = 0.0
    @Published private(set) var hasLiveSignal: Bool = false

    private var lastSignalDate: Date = .distantPast
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: Self.updateNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self, let info = note.userInfo else { return }
            if let bars = info["bars"] as? [Double], !bars.isEmpty {
                self.bars = bars
            }
            if let amp = info["amplitude"] as? Double {
                self.amplitude = min(max(amp, 0), 1)
            }
            if let pulse = info["beatPulse"] as? Double {
                self.beatPulse = min(max(pulse, 0), 1)
            }
            self.lastSignalDate = Date()
            self.hasLiveSignal = true
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func effectiveBars(at time: Double, progress: Double, reduceMotion: Bool) -> [Double] {
        if hasLiveSignal && Date().timeIntervalSince(lastSignalDate) < 1.2 {
            return bars
        }
        let motion = reduceMotion ? 0.15 : 1.0
        return (0..<24).map { i in
            let norm = Double(i) / 23.0
            let env = sin(norm * .pi)
            let wave1 = sin(time * 4.2 * motion + Double(i) * 0.55)
            let wave2 = cos(time * 2.7 * motion - Double(i) * 0.35 + progress * 4.0)
            let val = 0.22 + (0.28 + 0.35 * env) * (0.5 + 0.3 * wave1 + 0.2 * wave2)
            return min(max(val, 0.08), 1.0)
        }
    }

    func effectivePulse(at time: Double, reduceMotion: Bool) -> Double {
        if hasLiveSignal && Date().timeIntervalSince(lastSignalDate) < 1.2 {
            return beatPulse
        }
        if reduceMotion { return 0.2 }
        return 0.35 + 0.35 * (0.5 + 0.5 * sin(time * 3.4))
    }
}

/// Renders the current line in the chosen Needle 2 / Needle 3 style:
/// 0: Lines, 1: Big Words, 2: Lens, 3: Stars, 4: Terminal,
/// 5: Chrome, 6: Fly-Through, 7: Tunnel, 8: Spiral, 9: Globe,
/// 10: Zoom, 11: Waveform, 12: Collage, 13: Wave
struct LyricLineView: View {
    var style: Int
    var lines: [LyricLine]
    var index: Int
    var position: Double
    var theme: LyricTheme
    var scale: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private var reduceMotion: Bool {
        envReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var line: LyricLine? {
        guard lines.indices.contains(index) else { return nil }
        return lines[index]
    }

    private var progress: Double {
        guard let line else { return 0 }
        let span = max(line.end - line.time, 0.2)
        return min(max((position - line.time) / span, 0), 1)
    }

    static func activeWordIndex(in words: [LyricWord], position: Double, fallbackProgress: Double) -> Int {
        guard !words.isEmpty else { return 0 }
        if let first = words.first, position < first.time {
            return min(max(0, Int(Double(words.count) * fallbackProgress)), words.count - 1)
        }
        var idx = 0
        for (i, w) in words.enumerated() where w.time <= position + 0.04 {
            idx = i
        }
        return idx
    }

    var body: some View {
        let activeIdx = Self.activeWordIndex(in: line?.words ?? [], position: position, fallbackProgress: progress)
        Group {
            switch ((style % 14) + 14) % 14 {
            case 1: BigWordsLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale)
            case 2: LensLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale)
            case 3: StarsLine(lines: lines, index: index, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale)
            case 4: TerminalLine(lines: lines, index: index, progress: progress, theme: theme, scale: scale)
            case 5: ChromeLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale)
            case 6: FlyThroughLine(lines: lines, index: index, progress: progress, theme: theme, scale: scale, reduceMotion: reduceMotion)
            case 7: TunnelLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale, reduceMotion: reduceMotion)
            case 8: SpiralLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale, reduceMotion: reduceMotion)
            case 9: GlobeLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale, reduceMotion: reduceMotion)
            case 10: ZoomLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale, reduceMotion: reduceMotion)
            case 11: WaveformLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale, reduceMotion: reduceMotion)
            case 12: CollageLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale)
            case 13: WaveLine(line: line, progress: progress, activeWordIndex: activeIdx, theme: theme, scale: scale, reduceMotion: reduceMotion)
            default: LinesView(lines: lines, index: index, progress: progress, theme: theme, scale: scale)
            }
        }
        .rotationEffect(.degrees(theme.rotation))
        .animation(reduceMotion ? nil : .easeInOut(duration: theme.animDuration(0.22)), value: index)
    }
}

// MARK: - 0: Lines

struct LinesView: View {
    var lines: [LyricLine]
    var index: Int
    var progress: Double
    var theme: LyricTheme
    var scale: CGFloat

    var body: some View {
        VStack(alignment: theme.textAlignment.horizontal, spacing: CGFloat(theme.lineSpacing) * scale) {
            ForEach(-1...1, id: \.self) { offset in
                let i = index + offset
                if lines.indices.contains(i) {
                    Text(lines[i].text)
                        .font(theme.font(size: (offset == 0 ? 24 : 16) * scale,
                                         weight: offset == 0 ? theme.fontWeight.swiftUIWeight : .regular))
                        .tracking(CGFloat(theme.letterSpacing))
                        .foregroundStyle(theme.base.opacity(offset == 0 ? 0.96 : 0.34))
                        .multilineTextAlignment(theme.textAlignment.multiline)
                        .lineLimit(2)
                        .blur(radius: offset == 0 ? 0 : 0.6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - Shared Lyric Icon Helper

private enum LyricWordIcon {
    private static let map: [String: String] = [
        "light": "lightbulb.fill",
        "lights": "lightbulb.fill",
        "time": "clock.fill",
        "hour": "clock.fill",
        "morning": "sunrise.fill",
        "dawn": "sunrise.fill",
        "sunrise": "sunrise.fill",
        "night": "moon.stars.fill",
        "moon": "moon.fill",
        "star": "sparkles",
        "stars": "sparkles",
        "down": "arrow.down",
        "low": "arrow.down",
        "up": "arrow.up",
        "high": "arrow.up",
        "song": "music.note",
        "music": "music.note",
        "sing": "music.note",
        "heart": "heart.fill",
        "love": "heart.fill",
        "fire": "flame.fill",
        "rain": "cloud.rain.fill",
        "sun": "sun.max.fill"
    ]

    static func symbol(for rawWord: String) -> String? {
        let cleaned = rawWord
            .lowercased()
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return map[cleaned]
    }
}

// MARK: - 1: Big Words (with 2D Scatter, Subtle Cue Icons & Cover-Inside-Words)

struct BigWordsLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int? = nil
    var theme: LyricTheme
    var scale: CGFloat
    var artwork: NSImage? = nil

    var body: some View {
        let words = line?.words ?? []
        let fallbackIdx = min(max(0, Int(Double(max(words.count, 1)) * progress)), max(words.count - 1, 0))
        let activeIdx = min(max(0, activeWordIndex ?? fallbackIdx), max(words.count - 1, 0))
        let prevWord = activeIdx > 0 && words.indices.contains(activeIdx - 1) ? words[activeIdx - 1].text : ""
        let curWord = words.indices.contains(activeIdx) ? words[activeIdx].text : (line?.text ?? "")
        let nextWord = words.indices.contains(activeIdx + 1) ? words[activeIdx + 1].text : ""
        let curSymbol = LyricWordIcon.symbol(for: curWord)
        let prevSymbol = LyricWordIcon.symbol(for: prevWord)

        let scatterPx = CGFloat(theme.scatter) * 68 * scale
        let xShift = CGFloat(sin(Double(activeIdx) * 2.1 + 0.5)) * scatterPx
        let yShift = CGFloat(cos(Double(activeIdx) * 1.7)) * scatterPx * 0.32
        let angle = Double(sin(Double(activeIdx) * 1.3)) * theme.scatter * 4.5

        VStack(alignment: theme.textAlignment.horizontal, spacing: max(6, CGFloat(theme.lineSpacing) * 0.85) * scale) {
            if !prevWord.isEmpty {
                HStack(spacing: 4 * scale) {
                    Text(prevWord)
                    if let prevSymbol {
                        Image(systemName: prevSymbol)
                            .font(.system(size: 13 * scale, weight: .semibold))
                    }
                }
                .font(theme.font(size: 18 * scale, weight: .semibold))
                .tracking(CGFloat(theme.letterSpacing))
                .foregroundStyle(theme.base.opacity(0.42))
                .offset(x: -xShift * 0.35)
            }

            HStack(spacing: 10 * scale) {
                wordText(curWord)
                if let curSymbol {
                    Image(systemName: curSymbol)
                        .font(.system(size: 32 * scale, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .shadow(color: theme.accent.opacity(0.45), radius: 10 * scale)
                }
            }
            .background(
                RadialGradient(
                    colors: [theme.accent.opacity(0.22), .clear],
                    center: .center,
                    startRadius: 4,
                    endRadius: 150 * scale
                )
                .frame(width: 300 * scale, height: 110 * scale)
                .allowsHitTesting(false)
            )
            .offset(x: xShift, y: yShift)
            .rotationEffect(.degrees(angle))
            .id("bw-\(activeIdx)-\(curWord)")
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
            .animation(.spring(response: theme.animDuration(0.28), dampingFraction: 0.74), value: activeIdx)

            if !nextWord.isEmpty {
                Text(nextWord)
                    .font(theme.font(size: 19 * scale, weight: .medium).italic())
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.base.opacity(0.68))
                    .offset(x: xShift * 0.35)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }

    @ViewBuilder
    private func wordText(_ word: String) -> some View {
        let baseText = Text(word)
            .font(theme.font(size: 54 * scale, weight: .heavy))
            .tracking(CGFloat(theme.letterSpacing))
            .multilineTextAlignment(theme.textAlignment.multiline)
        if theme.coverInsideWords, let art = artwork ?? AppModel.shared.track.artwork {
            Image(nsImage: art)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(maxWidth: 420 * scale, maxHeight: 90 * scale)
                .mask(baseText)
                .shadow(color: theme.accent.opacity(0.48), radius: 14 * scale)
        } else {
            baseText
                .foregroundStyle(theme.accent)
                .shadow(color: theme.accent.opacity(0.42), radius: 14 * scale)
        }
    }
}

// MARK: - 2: Lens (3-slot optical focus snap + queued word viewfinder box)

struct LensLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int? = nil
    var theme: LyricTheme
    var scale: CGFloat

    var body: some View {
        let words = line?.words ?? []
        let fallbackIdx = min(max(0, Int(Double(max(words.count, 1)) * progress)), max(words.count - 1, 0))
        let activeIdx = min(max(0, activeWordIndex ?? fallbackIdx), max(words.count - 1, 0))
        let prevWord = activeIdx > 0 && words.indices.contains(activeIdx - 1) ? words[activeIdx - 1].text : ""
        let curWord = words.indices.contains(activeIdx) ? words[activeIdx].text : (line?.text ?? "")
        let nextWord = words.indices.contains(activeIdx + 1) ? words[activeIdx + 1].text : ""
        let curSymbol = LyricWordIcon.symbol(for: curWord)
        let driftX = CGFloat(sin(Double(activeIdx) * 1.9)) * CGFloat(theme.scatter) * 32 * scale

        VStack(alignment: theme.textAlignment.horizontal, spacing: max(8, CGFloat(theme.lineSpacing) * 0.9) * scale) {
            if !prevWord.isEmpty {
                Text(prevWord)
                    .font(theme.font(size: 20 * scale, weight: .bold))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.base.opacity(0.55))
                    .blur(radius: 0.7 * scale)
            }

            HStack(spacing: 10 * scale) {
                if let curSymbol, activeIdx % 2 == 0 {
                    Image(systemName: curSymbol)
                        .font(.system(size: 28 * scale, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
                Text(curWord)
                    .font(theme.font(size: 48 * scale, weight: .heavy))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.accent)
                    .shadow(color: theme.accent.opacity(0.38), radius: 12 * scale)
                if let curSymbol, activeIdx % 2 == 1 {
                    Image(systemName: curSymbol)
                        .font(.system(size: 28 * scale, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
            .offset(x: driftX)
            .id("lens-\(activeIdx)-\(curWord)")
            .transition(.opacity.combined(with: .scale(scale: 0.93)))
            .animation(.spring(response: theme.animDuration(0.22), dampingFraction: 0.78), value: activeIdx)

            if !nextWord.isEmpty {
                Text(nextWord)
                    .font(theme.font(size: 21 * scale, weight: .bold).italic())
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.onDark ? Color.black.opacity(0.88) : Color.white)
                    .padding(.horizontal, 12 * scale)
                    .padding(.vertical, 3.5 * scale)
                    .background(
                        RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                            .fill(theme.accent.opacity(0.92))
                    )
                    .shadow(color: theme.accent.opacity(0.28), radius: 8 * scale)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 3: Stars (Scattered Star Constellation + Active Reticle)

struct StarsLine: View {
    var lines: [LyricLine] = []
    var index: Int = 0
    var progress: Double
    var activeWordIndex: Int? = nil
    var theme: LyricTheme
    var scale: CGFloat

    private struct StarNode: Identifiable {
        let id: String
        let text: String
        let nx: CGFloat
        let ny: CGFloat
        let isPast: Bool
        let isActive: Bool
    }

    private func fourPointStar(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        let inner = radius * 0.24
        p.move(to: CGPoint(x: center.x, y: center.y - radius))
        p.addLine(to: CGPoint(x: center.x + inner, y: center.y - inner))
        p.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        p.addLine(to: CGPoint(x: center.x + inner, y: center.y + inner))
        p.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        p.addLine(to: CGPoint(x: center.x - inner, y: center.y + inner))
        p.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        p.addLine(to: CGPoint(x: center.x - inner, y: center.y - inner))
        p.closeSubpath()
        return p
    }

    private func constellationNodes() -> [StarNode] {
        var rawWords: [(text: String, past: Bool, active: Bool, key: Int)] = []
        if lines.indices.contains(index - 1) {
            let prev = lines[index - 1].words.suffix(5)
            for (offset, w) in prev.enumerated() {
                rawWords.append((w.text, true, false, (index - 1) * 31 + offset))
            }
        }
        let curWords = lines.indices.contains(index) ? lines[index].words : []
        let fallbackActive = min(max(0, Int(Double(max(curWords.count, 1)) * progress)), max(curWords.count - 1, 0))
        let activeIdx = min(max(0, activeWordIndex ?? fallbackActive), max(curWords.count - 1, 0))
        for (i, w) in curWords.enumerated() {
            rawWords.append((w.text, i < activeIdx, i == activeIdx, index * 31 + i))
        }
        if lines.indices.contains(index + 1) {
            let next = lines[index + 1].words.prefix(3)
            for (offset, w) in next.enumerated() {
                rawWords.append((w.text, false, false, (index + 1) * 31 + offset))
            }
        }

        let capped = Array(rawWords.prefix(15))
        let count = max(capped.count, 1)
        let scatterAmp = CGFloat(0.45 + min(max(theme.scatter, 0), 1.5) * 0.45)

        return capped.enumerated().map { idx, item in
            let frac = count > 1 ? CGFloat(idx) / CGFloat(count - 1) : 0.5
            let hashX = CGFloat(sin(Double(item.key) * 1.91 + Double(idx) * 0.67)) * 0.06 * scatterAmp
            let nx = min(max(0.10 + frac * 0.80 + hashX, 0.08), 0.90)
            let waveY = CGFloat(sin(Double(item.key) * 2.37 + Double(idx) * 1.45))
            let bandY = (idx % 3 == 0 ? -0.18 : (idx % 3 == 1 ? 0.16 : 0.02)) * scatterAmp
            let ny = min(max(0.48 + waveY * 0.22 * scatterAmp + bandY, 0.16), 0.78)
            return StarNode(
                id: "star-\(item.key)-\(idx)",
                text: item.text,
                nx: nx,
                ny: ny,
                isPast: item.past,
                isActive: item.active
            )
        }
    }

    var body: some View {
        let nodes = constellationNodes()
        GeometryReader { geo in
            let w = max(geo.size.width, 120)
            let h = max(geo.size.height, 80)

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let pts = nodes.map { CGPoint(x: $0.nx * size.width, y: $0.ny * size.height) }
                    guard !pts.isEmpty else { return }

                    // Sequential constellation chain
                    if pts.count > 1 {
                        var chain = Path()
                        chain.move(to: pts[0])
                        for pt in pts.dropFirst() { chain.addLine(to: pt) }
                        ctx.stroke(
                            chain,
                            with: .color(theme.base.opacity(0.32)),
                            style: StrokeStyle(lineWidth: 0.9 * scale)
                        )

                        // Subtle geometric triangulation cross-links (Needle constellation style)
                        if pts.count > 3 {
                            var mesh = Path()
                            for i in 0..<(pts.count - 3) where i % 2 == 0 {
                                mesh.move(to: pts[i])
                                mesh.addLine(to: pts[i + 3])
                            }
                            ctx.stroke(
                                mesh,
                                with: .color(theme.base.opacity(0.16)),
                                style: StrokeStyle(lineWidth: 0.65 * scale)
                            )
                        }
                    }

                    // 4-point stars & glowing target reticle around active word
                    for (i, pt) in pts.enumerated() {
                        let node = nodes[i]
                        if node.isActive {
                            let reticleR = 16 * scale
                            let reticleRect = CGRect(x: pt.x - reticleR, y: pt.y - reticleR, width: reticleR * 2, height: reticleR * 2)
                            ctx.stroke(
                                Path(ellipseIn: reticleRect),
                                with: .color(theme.accent.opacity(0.68)),
                                style: StrokeStyle(lineWidth: 1.0 * scale)
                            )
                            var hair = Path()
                            let cross = 22 * scale
                            hair.move(to: CGPoint(x: pt.x - cross, y: pt.y))
                            hair.addLine(to: CGPoint(x: pt.x + cross, y: pt.y))
                            hair.move(to: CGPoint(x: pt.x, y: pt.y - cross))
                            hair.addLine(to: CGPoint(x: pt.x, y: pt.y + cross))
                            ctx.stroke(hair, with: .color(theme.accent.opacity(0.45)), style: StrokeStyle(lineWidth: 0.8 * scale))

                            let glowRect = CGRect(x: pt.x - 10 * scale, y: pt.y - 10 * scale, width: 20 * scale, height: 20 * scale)
                            ctx.fill(Path(ellipseIn: glowRect), with: .color(theme.accent.opacity(0.28)))
                            ctx.fill(fourPointStar(center: pt, radius: 7.5 * scale), with: .color(theme.accent))
                        } else {
                            let starR = (node.isPast ? 4.8 : 3.6) * scale
                            ctx.fill(
                                fourPointStar(center: pt, radius: starR),
                                with: .color(theme.base.opacity(node.isPast ? 0.62 : 0.30))
                            )
                        }
                    }
                }

                ForEach(nodes) { node in
                    starLabel(node, width: w, height: h)
                }
            }
        }
        .frame(height: max(110, 170 * scale))
    }

    @ViewBuilder
    private func starLabel(_ node: StarNode, width w: CGFloat, height h: CGFloat) -> some View {
        let fontSize: CGFloat = (node.isActive ? 26.0 : 12.5) * scale
        let weight: Font.Weight = node.isActive ? .heavy : .medium
        let textColor: Color = node.isActive
            ? theme.accent
            : theme.base.opacity(node.isPast ? 0.68 : 0.30)
        let shadowCol: Color = node.isActive ? theme.accent.opacity(0.50) : .clear
        let yOffset: CGFloat = (node.isActive ? 22.0 : 12.0) * scale
        let posX: CGFloat = node.nx * w
        let posY: CGFloat = min(h - 14.0 * scale, node.ny * h + yOffset)

        Text(node.text)
            .font(theme.font(size: fontSize, weight: weight))
            .tracking(CGFloat(theme.letterSpacing))
            .foregroundStyle(textColor)
            .shadow(color: shadowCol, radius: 10.0 * scale)
            .fixedSize()
            .position(x: posX, y: posY)
            .animation(.spring(response: theme.animDuration(0.28), dampingFraction: 0.78), value: node.isActive)
    }
}

// MARK: - 4: Terminal (Dotted History Lines + Coral Block Cursor)

struct TerminalLine: View {
    var lines: [LyricLine] = []
    var index: Int = 0
    var progress: Double
    var theme: LyricTheme
    var scale: CGFloat
    @State private var blink = true

    private func dotted(_ raw: String) -> String {
        raw.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: ".")
    }

    private var typedCurrent: String {
        guard lines.indices.contains(index) else { return "" }
        let raw = lines[index].text.lowercased()
        let count = Int(Double(raw.count) * min(1, max(0, progress * 1.12)))
        return String(raw.prefix(max(1, count)))
    }

    var body: some View {
        let prev2 = lines.indices.contains(index - 2) ? dotted(lines[index - 2].text) : ""
        let prev1 = lines.indices.contains(index - 1) ? dotted(lines[index - 1].text) : ""

        VStack(alignment: theme.textAlignment.horizontal, spacing: max(5, CGFloat(theme.lineSpacing) * 0.7) * scale) {
            if !prev2.isEmpty {
                Text(prev2)
                    .font(theme.font(size: 16 * scale, weight: .regular, design: .monospaced))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.base.opacity(0.32))
                    .lineLimit(1)
            }
            if !prev1.isEmpty {
                Text(prev1)
                    .font(theme.font(size: 18 * scale, weight: .medium, design: .monospaced))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.base.opacity(0.62))
                    .lineLimit(1)
            }
            HStack(spacing: 4 * scale) {
                Text(typedCurrent)
                    .font(theme.font(size: 24 * scale, weight: .semibold, design: .monospaced))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.accent)
                    .shadow(color: theme.accent.opacity(0.40), radius: 8 * scale)
                RoundedRectangle(cornerRadius: 2 * scale, style: .continuous)
                    .fill(Color(red: 1.0, green: 0.30, blue: 0.28).opacity(blink ? 0.96 : 0.25))
                    .frame(width: 11 * scale, height: 22 * scale)
                    .shadow(color: Color(red: 1.0, green: 0.30, blue: 0.28).opacity(0.55), radius: 6 * scale)
                    .onAppear {
                        withAnimation(.easeInOut(duration: theme.animDuration(0.48)).repeatForever()) { blink.toggle() }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 5: Chrome (liquid metallic gradient + specular sheen)

struct ChromeLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat

    var body: some View {
        let words = line?.words ?? []
        let sheen = progress

        FlowLayout(spacing: CGFloat(theme.wordSpacing) * scale) {
            ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                let isActive = idx <= activeWordIndex
                let isCurrent = idx == activeWordIndex
                let metallic = LinearGradient(
                    colors: [
                        theme.base.opacity(isActive ? 0.98 : 0.30),
                        theme.accent.opacity(isActive ? 0.95 : 0.25),
                        Color.white.opacity(isActive ? 0.95 : 0.22),
                        theme.base.opacity(isActive ? 0.85 : 0.25)
                    ],
                    startPoint: UnitPoint(x: max(0, sheen - 0.35), y: 0),
                    endPoint: UnitPoint(x: min(1, sheen + 0.35), y: 1)
                )
                Text(word.text)
                    .font(theme.font(size: (isCurrent ? 34 : 28) * scale, weight: .bold))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(metallic)
                    .shadow(color: theme.accent.opacity(isCurrent ? 0.55 : 0.15), radius: (isCurrent ? 10 : 3) * scale)
                    .scaleEffect(isCurrent ? 1.07 : 1.0)
                    .animation(.spring(response: theme.animDuration(0.26), dampingFraction: 0.78), value: activeWordIndex)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 6: Fly-Through (3D Z-depth perspective fly-through)

struct FlyThroughLine: View {
    var lines: [LyricLine]
    var index: Int
    var progress: Double
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        ZStack {
            ForEach(-1...1, id: \.self) { offset in
                let i = index + offset
                if lines.indices.contains(i) {
                    let zProgress = Double(offset) - progress * 0.5
                    let depthScale: CGFloat = reduceMotion
                        ? (offset == 0 ? 1.0 : 0.78)
                        : CGFloat(max(0.45, 1.05 - zProgress * 0.32))
                    let opacity: Double = offset == 0 ? 0.98 : max(0.14, 0.42 - abs(zProgress) * 0.15)
                    let yOff: CGFloat = CGFloat(offset) * 38 * scale - CGFloat(progress) * (reduceMotion ? 0 : 14 * scale)

                    Text(lines[i].text)
                        .font(theme.font(size: 27 * scale))
                        .tracking(CGFloat(theme.letterSpacing))
                        .foregroundStyle(offset == 0 ? theme.base : theme.accent.opacity(0.8))
                        .multilineTextAlignment(theme.textAlignment.multiline)
                        .lineLimit(2)
                        .scaleEffect(depthScale)
                        .opacity(opacity)
                        .offset(y: yOff)
                        .rotation3DEffect(
                            .degrees(reduceMotion ? 0 : Double(offset) * -14),
                            axis: (x: 1, y: 0, z: 0),
                            perspective: 0.65
                        )
                        .blur(radius: offset == 0 ? 0 : 1.4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 7: Tunnel (concentric geometric depth rings + emerging words)

struct TunnelLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let words = line?.words ?? []
        ZStack {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxR = min(size.width, size.height) * 0.48
                let phase = reduceMotion ? 0.0 : progress
                for ring in 0..<6 {
                    let norm = (Double(ring) / 6.0 + phase).truncatingRemainder(dividingBy: 1.0)
                    let r = max(8, maxR * CGFloat(norm))
                    let rect = CGRect(x: center.x - r, y: center.y - r * 0.58, width: r * 2, height: r * 1.16)
                    ctx.stroke(
                        Path(roundedRect: rect, cornerRadius: r * 0.28),
                        with: .color(theme.accent.opacity((1.0 - norm) * 0.32)),
                        lineWidth: (1.0 + CGFloat(norm) * 1.2) * scale
                    )
                }
            }
            .frame(height: 110 * scale)

            FlowLayout(spacing: CGFloat(theme.wordSpacing) * scale) {
                ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                    let isActive = idx == activeWordIndex
                    let isPast = idx < activeWordIndex
                    Text(word.text)
                        .font(theme.font(size: (isActive ? 30 : 22) * scale))
                        .tracking(CGFloat(theme.letterSpacing))
                        .foregroundStyle(isActive ? theme.base : theme.base.opacity(isPast ? 0.55 : 0.28))
                        .scaleEffect(isActive ? 1.12 : (isPast ? 0.96 : 0.86))
                        .shadow(color: isActive ? theme.accent.opacity(0.6) : .clear, radius: 8 * scale)
                        .animation(reduceMotion ? nil : .spring(response: theme.animDuration(0.28), dampingFraction: 0.75), value: activeWordIndex)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 8: Spiral (words orbiting an Archimedean spiral)

struct SpiralLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let words = line?.words ?? []
        let activeWord = words.indices.contains(activeWordIndex) ? words[activeWordIndex].text : (line?.text ?? "")

        ZStack {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let spin = reduceMotion ? 0.0 : progress * .pi * 2 * theme.animationSpeed
                var spiral = Path()
                for step in 0...90 {
                    let t = Double(step) * 0.14
                    let r = Double(min(size.width, size.height)) * 0.005 * Double(step)
                    let angle = t + spin
                    let pt = CGPoint(x: center.x + CGFloat(cos(angle) * r),
                                     y: center.y + CGFloat(sin(angle) * r * 0.55))
                    if step == 0 { spiral.move(to: pt) } else { spiral.addLine(to: pt) }
                }
                ctx.stroke(spiral, with: .color(theme.accent.opacity(0.28)), lineWidth: 1.2 * scale)

                for (i, _) in words.enumerated() {
                    let angle = Double(i - activeWordIndex) * 0.75 + spin
                    let radius = Double(min(size.width, size.height)) * (0.14 + Double(abs(i - activeWordIndex)) * 0.06)
                    let px = center.x + CGFloat(cos(angle) * radius)
                    let py = center.y + CGFloat(sin(angle) * radius * 0.52)
                    let r: CGFloat = (i == activeWordIndex ? 5.5 : 2.5) * scale
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                        with: .color((i == activeWordIndex ? theme.accent : theme.base).opacity(i <= activeWordIndex ? 0.85 : 0.25))
                    )
                }
            }
            .frame(height: 112 * scale)

            VStack(spacing: 4 * scale) {
                Text(activeWord)
                    .font(theme.font(size: 32 * scale, weight: .bold))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(theme.base)
                    .shadow(color: theme.accent.opacity(0.5), radius: 10 * scale)
                Text(line?.text ?? "")
                    .font(theme.font(size: 13 * scale, weight: .regular))
                    .foregroundStyle(theme.base.opacity(0.45))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 9: Globe (3D spherical latitude wrap)

struct GlobeLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let words = line?.words ?? []
        let count = max(words.count, 1)

        ZStack {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let rx = min(size.width, size.height) * 0.44
                let ry = rx * 0.56
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)),
                    with: .color(theme.accent.opacity(0.2)),
                    lineWidth: 1 * scale
                )
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: center.x - rx * 0.48, y: center.y - ry, width: rx * 0.96, height: ry * 2)),
                    with: .color(theme.base.opacity(0.12)),
                    lineWidth: 0.8 * scale
                )
            }
            .frame(height: 106 * scale)

            HStack(spacing: CGFloat(theme.wordSpacing) * scale) {
                ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                    let delta = Double(idx - activeWordIndex)
                    let norm = delta / Double(max(count, 3))
                    let yaw = reduceMotion ? 0 : max(-58, min(58, norm * 75))
                    let depth = max(0.62, 1.0 - abs(norm) * 0.45)
                    Text(word.text)
                        .font(theme.font(size: 25 * scale))
                        .tracking(CGFloat(theme.letterSpacing))
                        .foregroundStyle(idx == activeWordIndex ? theme.base : theme.base.opacity(0.38 * depth))
                        .scaleEffect(idx == activeWordIndex ? 1.15 : depth)
                        .rotation3DEffect(.degrees(yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                        .animation(reduceMotion ? nil : .easeOut(duration: theme.animDuration(0.25)), value: activeWordIndex)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 10: Zoom (kinetic punch-in zoom with trailing echo)

struct ZoomLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let words = line?.words ?? []
        let current = words.indices.contains(activeWordIndex) ? words[activeWordIndex].text : (line?.text ?? "")
        let prev = activeWordIndex > 0 && words.indices.contains(activeWordIndex - 1) ? words[activeWordIndex - 1].text : ""

        ZStack {
            if !prev.isEmpty && !reduceMotion {
                Text(prev)
                    .font(theme.font(size: 42 * scale, weight: .bold))
                    .foregroundStyle(theme.accent.opacity(0.18))
                    .scaleEffect(1.38)
                    .blur(radius: 3.5 * scale)
            }
            Text(current)
                .id("\(line?.id.uuidString ?? "none")-\(activeWordIndex)")
                .font(theme.font(size: 46 * scale, weight: .heavy))
                .tracking(CGFloat(theme.letterSpacing))
                .foregroundStyle(theme.base)
                .shadow(color: theme.accent.opacity(0.5), radius: 12 * scale)
                .scaleEffect(reduceMotion ? 1.0 : (1.02 + 0.08 * sin(progress * .pi)))
                .transition(reduceMotion ? .opacity : .scale(scale: 0.72).combined(with: .opacity))
                .animation(reduceMotion ? nil : .spring(response: theme.animDuration(0.24), dampingFraction: 0.68), value: activeWordIndex)
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 11: Waveform (audio-reactive spectrum bars behind active lyric)

struct WaveformLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    @ObservedObject private var audio = LyricAudioReactiveSource.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 6.0 : 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSince1970 * theme.animationSpeed
            let bars = audio.effectiveBars(at: t, progress: progress, reduceMotion: reduceMotion)
            let pulse = audio.effectivePulse(at: t, reduceMotion: reduceMotion)
            let words = line?.words ?? []

            ZStack {
                Canvas { ctx, size in
                    let count = max(bars.count, 1)
                    let gap: CGFloat = 3 * scale
                    let totalW = size.width * 0.86
                    let barW = max(2, (totalW - gap * CGFloat(count - 1)) / CGFloat(count))
                    let startX = (size.width - totalW) / 2

                    for (i, amp) in bars.enumerated() {
                        let h = max(4 * scale, CGFloat(amp) * size.height * 0.76)
                        let x = startX + CGFloat(i) * (barW + gap)
                        let y = (size.height - h) / 2
                        let rect = CGRect(x: x, y: y, width: barW, height: h)
                        ctx.fill(
                            Path(roundedRect: rect, cornerRadius: barW / 2),
                            with: .color(theme.accent.opacity(0.20 + amp * (0.28 + pulse * 0.16)))
                        )
                    }
                }
                .frame(height: 88 * scale)

                FlowLayout(spacing: CGFloat(theme.wordSpacing) * scale) {
                    ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                        let lit = idx <= activeWordIndex
                        Text(word.text)
                            .font(theme.font(size: 26 * scale, weight: lit ? .bold : .medium))
                            .tracking(CGFloat(theme.letterSpacing))
                            .foregroundStyle(lit ? theme.base : theme.base.opacity(0.34))
                            .shadow(color: lit ? theme.accent.opacity(0.35 + pulse * 0.25) : .clear, radius: 8 * scale)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 12: Collage (editorial layered word cards with scatter & tilt)

struct CollageLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat

    var body: some View {
        let words = line?.words ?? []
        FlowLayout(spacing: max(6, CGFloat(theme.wordSpacing)) * scale) {
            ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                let isCurrent = idx == activeWordIndex
                let isPast = idx < activeWordIndex
                let tilt = sin(Double(idx) * 2.3 + 0.7) * (2.5 + theme.scatter * 8.0)
                let yJitter = CGFloat(cos(Double(idx) * 1.9)) * CGFloat(theme.scatter) * 10 * scale

                Text(word.text)
                    .font(theme.font(size: (isCurrent ? 26 : 21) * scale,
                                     weight: isCurrent ? .heavy : (idx % 2 == 0 ? .semibold : .regular),
                                     design: idx % 3 == 0 ? .serif : theme.fontFamily.design))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(isCurrent ? (theme.onDark ? Color.black : Color.white) : theme.base.opacity(isPast ? 0.85 : 0.42))
                    .padding(.horizontal, 10 * scale)
                    .padding(.vertical, 5 * scale)
                    .background(
                        RoundedRectangle(cornerRadius: 7 * scale, style: .continuous)
                            .fill(isCurrent ? theme.accent : theme.base.opacity(isPast ? 0.14 : 0.06))
                    )
                    .rotationEffect(.degrees(tilt))
                    .offset(y: yJitter)
                    .animation(.spring(response: theme.animDuration(0.28), dampingFraction: 0.76), value: activeWordIndex)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - 13: Wave (sinusoidal traveling wave across words)

struct WaveLine: View {
    var line: LyricLine?
    var progress: Double
    var activeWordIndex: Int
    var theme: LyricTheme
    var scale: CGFloat
    var reduceMotion: Bool

    var body: some View {
        let words = line?.words ?? []
        let amplitude: CGFloat = reduceMotion ? 2 * scale : (8 + CGFloat(theme.scatter) * 14) * scale
        let phase = progress * .pi * 2.0 * theme.animationSpeed

        HStack(spacing: CGFloat(theme.wordSpacing) * scale) {
            ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                let waveY = CGFloat(sin(phase + Double(idx) * 0.85)) * amplitude
                let isCurrent = idx == activeWordIndex
                let lit = idx <= activeWordIndex

                Text(word.text)
                    .font(theme.font(size: (isCurrent ? 30 : 25) * scale, weight: lit ? .bold : .medium))
                    .tracking(CGFloat(theme.letterSpacing))
                    .foregroundStyle(lit ? theme.base : theme.base.opacity(0.30))
                    .shadow(color: isCurrent ? theme.accent.opacity(0.55) : .clear, radius: 9 * scale)
                    .offset(y: waveY)
                    .animation(reduceMotion ? nil : .easeOut(duration: theme.animDuration(0.2)), value: activeWordIndex)
            }
        }
        .frame(maxWidth: .infinity, alignment: theme.textAlignment.frameAlignment)
    }
}

// MARK: - Flow layout (wrapping words)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
