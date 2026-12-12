import AppKit
import Combine
import CoreGraphics
import SwiftUI

enum BeatGlowStyleName {
    static let all = ["Rim", "Edges", "Corners", "Sides"]
    static let descriptions = [
        "A lush glow around the entire screen",
        "Soft light along the top and bottom",
        "Ambient bloom in all four corners",
        "Soft volumetric glow down both sides"
    ]

    static let islandRimTitle = "Island Rim"
    static let islandRimDescription = "Beat-reactive luminous rim hugging the Notch Island"
    static let allWithIsland = all + [islandRimTitle]
    static let descriptionsWithIsland = descriptions + [islandRimDescription]
}

/// Local Beat Glow speed config until Model.swift wires `@Published var beatGlowSpeed`.
enum BeatGlowConfig {
    private static let speedKey = "beatGlowSpeed"

    /// Responsiveness / decay speed multiplier (`0.25 ... 2.0`, default `1.0`).
    static var speed: Double {
        get {
            let stored = UserDefaults.standard.object(forKey: speedKey) as? Double
            return min(max(stored ?? 1.0, 0.25), 2.0)
        }
        set {
            UserDefaults.standard.set(min(max(newValue, 0.25), 2.0), forKey: speedKey)
        }
    }
}

/// Lush, diffused volumetric screen-edge aura that pulses with live audio.
/// It sits above the wallpaper and below your windows, the menu bar and the
/// Dock, so it lights the desktop without washing over anything you are using.
final class BeatGlowController {
    static let shared = BeatGlowController()

    private var panels: [CGDirectDisplayID: BeatGlowPanel] = [:]
    private var bag = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    private var accessibilityObserver: NSObjectProtocol?

    static func shouldDisplay(settings: Settings = .shared, track: Track = AppModel.shared.track) -> Bool {
        settings.beatGlow && track.isPlaying
    }

    static func windowLevel(overApps: Bool) -> NSWindow.Level {
        if overApps {
            return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 2)
        }
        return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
    }

    func start() {
        AudioCaptureManager.shared.startMonitoring()

        let s = Settings.shared
        let isPlayingPublisher = AppModel.shared.$track
            .map(\.isPlaying)
            .removeDuplicates()

        Publishers.CombineLatest(s.$beatGlow, isPlayingPublisher)
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled, isPlaying in
                self?.apply(enabled && isPlaying)
                AudioCaptureManager.shared.evaluateCaptureState(promptIfNeeded: false)
            }
            .store(in: &bag)

        Publishers.CombineLatest4(s.$showOnAllDisplays, s.$desktopDisplay, s.$beatGlowStyle, s.$beatGlowOverApps)
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                if Self.shouldDisplay() {
                    self?.apply(true)
                }
            }
            .store(in: &bag)

        s.$beatGlowDisplay
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                if Self.shouldDisplay() {
                    self?.apply(true)
                }
            }
            .store(in: &bag)

        Publishers.CombineLatest(s.$beatGlowColorMode, s.$beatGlowHex)
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                if Self.shouldDisplay() {
                    self?.updateViews()
                }
            }
            .store(in: &bag)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.apply(Self.shouldDisplay())
        }

        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            if Self.shouldDisplay() {
                self?.updateViews()
            }
        }
    }

    private func apply(_ enabled: Bool) {
        guard enabled else {
            teardownAllPanels()
            return
        }

        let level = Self.windowLevel(overApps: Settings.shared.beatGlowOverApps)
        let screens = targetScreens()
        var desiredIDs = Set<CGDirectDisplayID>()

        for screen in screens {
            guard let id = displayID(for: screen) else { continue }
            desiredIDs.insert(id)

            let panel: BeatGlowPanel
            if let existing = panels[id] {
                panel = existing
                if panel.level != level {
                    panel.level = level
                }
            } else {
                panel = makePanel(for: screen)
                panels[id] = panel
            }

            if panel.frame != screen.frame {
                panel.setFrame(screen.frame, display: true)
            }
            panel.contentView = NSHostingView(rootView: BeatGlowView(notchMetrics: NotchMetrics.measure(screen)))
            panel.orderFrontRegardless()
        }

        // Remove panels for displays no longer targeted or disconnected
        for (id, panel) in panels where !desiredIDs.contains(id) {
            panel.orderOut(nil)
            panel.close()
            panels.removeValue(forKey: id)
        }
    }

    private func updateViews() {
        let screens = targetScreens()
        for screen in screens {
            guard let id = displayID(for: screen), let panel = panels[id] else { continue }
            if panel.frame != screen.frame {
                panel.setFrame(screen.frame, display: true)
            }
            panel.contentView = NSHostingView(rootView: BeatGlowView(notchMetrics: NotchMetrics.measure(screen)))
        }
    }

    private func teardownAllPanels() {
        for panel in panels.values {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
    }

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return [] }
        if Settings.shared.showOnAllDisplays {
            return screens
        }
        let idx = min(max(Settings.shared.beatGlowDisplay, 0), screens.count - 1)
        return [screens[idx]]
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }

    private func makePanel(for screen: NSScreen) -> BeatGlowPanel {
        let w = BeatGlowPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.level = Self.windowLevel(overApps: Settings.shared.beatGlowOverApps)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return w
    }
}

final class BeatGlowPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

// MARK: - Reactive Envelope Helper

private struct BeatGlowDynamics {
    let pulse: Double
    let bassExpansion: Double
    let travelAngle: Angle
    let sweepPhase: Double
    let primary: Color
    let secondary: Color
    let spread: Double
    let bloom: Double
    let alpha: Double

    static func compute(
        now: TimeInterval,
        model: AppModel,
        settings: Settings,
        beat: BeatDetector,
        reduceMotion: Bool
    ) -> BeatGlowDynamics {
        let speed = min(max(settings.beatGlowSpeed, 0.25), 2.0)
        let sens = min(max(settings.beatGlowSensitivity, 0.4), 2.0)
        let primary = settings.beatGlowColorMode == 0
            ? model.tint
            : colorFromHex(settings.beatGlowHex)
        let secondary = settings.beatGlowColorMode == 0
            ? model.secondaryTint
            : primary.opacity(0.85)

        let pulse: Double
        let bassExpansion: Double
        let travelDegrees: Double
        let sweepPhase: Double

        if settings.beatGlowMotion == 1 {
            // Steady mode: calm, symmetrical luminous ambient glow
            travelDegrees = 0
            sweepPhase = 0
            if reduceMotion {
                pulse = 0.78
                bassExpansion = 0.04
            } else {
                let breath = 0.5 + 0.5 * sin(now * 1.15 * speed)
                pulse = 0.76 + 0.14 * breath
                bassExpansion = 0.06 * breath
            }
        } else if beat.isLiveAudioActive {
            // Live audio mode driven by Accelerate/vDSP BeatDetector + sensitivity multiplier
            let sAmp = min(beat.amplitude * sens, 1.35)
            let sBass = min(beat.bass * sens, 1.35)
            let sBeat = min(beat.beatPulse * sens, 1.35)
            let audioSpeedBoost = 1.0 + sBass * 0.42 + sBeat * 0.35
            travelDegrees = reduceMotion ? 0 : (now * 72.0 * speed * audioSpeedBoost).truncatingRemainder(dividingBy: 360.0)
            sweepPhase = reduceMotion ? 0 : (now * 0.55 * speed).truncatingRemainder(dividingBy: 1.0)
            if reduceMotion {
                pulse = min(1.0, 0.42 + sAmp * 0.36 + sBass * 0.18)
                bassExpansion = 0
            } else {
                let speedBoost = 0.85 + 0.25 * speed
                let rawPulse = 0.34 + sAmp * 0.38 + sBass * 0.30 + sBeat * 0.42 * speedBoost
                pulse = min(max(rawPulse, 0.28), 1.0)
                bassExpansion = min(1.0, sBass * 0.68 + sBeat * 0.45)
            }
        } else {
            // Audio capture not yet granted/active: keep smooth travelling glow while playing
            let activeMusic = model.track.isPlaying
            travelDegrees = reduceMotion ? 0 : (now * (activeMusic ? 64.0 : 34.0) * speed).truncatingRemainder(dividingBy: 360.0)
            sweepPhase = reduceMotion ? 0 : (now * (activeMusic ? 0.42 : 0.22) * speed).truncatingRemainder(dividingBy: 1.0)
            if reduceMotion {
                pulse = activeMusic ? 0.62 : 0.38
                bassExpansion = 0
            } else if activeMusic {
                let wave = 0.5 + 0.5 * sin(now * 2.2 * speed)
                pulse = min(1.0, 0.58 + 0.34 * wave * min(sens, 1.25))
                bassExpansion = 0.18 * wave * min(sens, 1.25)
            } else {
                pulse = 0.38 + 0.14 * (0.5 + 0.5 * sin(now * 1.1 * speed))
                bassExpansion = 0.04
            }
        }

        let thickness = settings.beatGlowThickness
        let baseSpread = 42.0 + thickness * 108.0
        let baseBloom = 28.0 + thickness * 92.0
        let spread = baseSpread * (1.0 + bassExpansion * 0.32)
        let bloom = baseBloom * (1.0 + bassExpansion * 0.28)
        let alpha = min(1.0, (0.36 + settings.beatGlowBrightness * 0.64) * pulse)

        return BeatGlowDynamics(
            pulse: pulse,
            bassExpansion: bassExpansion,
            travelAngle: Angle.degrees(travelDegrees),
            sweepPhase: sweepPhase,
            primary: primary,
            secondary: secondary,
            spread: spread,
            bloom: bloom,
            alpha: alpha
        )
    }
}

// MARK: - Full-Screen Beat Glow View

struct BeatGlowView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var settings = Settings.shared
    @ObservedObject var beat = BeatDetector.shared
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    var notchMetrics: NotchMetrics? = nil

    private var reduceMotion: Bool {
        envReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var shouldAnimateTimeline: Bool {
        if reduceMotion && settings.beatGlowMotion == 1 { return false }
        return true
    }

    var body: some View {
        // Render BeatGlow inside a downsampled ~360x225 offscreen GPU buffer and scale up smoothly.
        // Only run the glow & timeline while music is actively playing.
        if settings.beatGlow && model.track.isPlaying {
            let fps = reduceMotion ? 6.0 : (beat.isLiveAudioActive && settings.beatGlowMotion == 0 ? 24.0 : 20.0)
            TimelineView(.animation(minimumInterval: 1.0 / fps, paused: !shouldAnimateTimeline)) { ctx in
                GeometryReader { geo in
                    let d = BeatGlowDynamics.compute(
                        now: ctx.date.timeIntervalSince1970,
                        model: model,
                        settings: settings,
                        beat: beat,
                        reduceMotion: reduceMotion
                    )
                    let renderW: CGFloat = 360
                    let renderH: CGFloat = max(180, renderW * (geo.size.height / max(geo.size.width, 1)))
                    let scaleFactor = renderW / max(geo.size.width, 1)

                    glowContent(d: d, size: CGSize(width: renderW, height: renderH), scaleFactor: scaleFactor, fullSize: geo.size)
                        .frame(width: renderW, height: renderH)
                        .drawingGroup(opaque: false)
                        .scaleEffect(x: geo.size.width / renderW, y: geo.size.height / renderH, anchor: .topLeading)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        .clipped()
                }
            }
            .ignoresSafeArea()
        } else {
            Color.clear
                .allowsHitTesting(false)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func glowContent(d: BeatGlowDynamics, size: CGSize, scaleFactor: CGFloat, fullSize: CGSize) -> some View {
        let scaledSpread = d.spread * scaleFactor
        let scaledBloom = d.bloom * scaleFactor
        let crisp = max(1.4, (2.2 + settings.beatGlowThickness * 4.2 + d.bassExpansion * 2.2) * scaleFactor * 1.35)
        let isSteady = settings.beatGlowMotion == 1
        ZStack {
            switch settings.beatGlowStyle {
            case 1: // Edges (top & bottom unclipped volumetric bloom + counter-travelling bezel beams)
                dualEdgeGlow(
                    size: size,
                    verticalEdges: false,
                    d: d,
                    scaledSpread: scaledSpread,
                    scaledBloom: scaledBloom,
                    crisp: crisp,
                    steady: isSteady
                )

            case 2: // Corners (4 lush radial blooms + corner rim arcs)
                let radius = max(size.width, size.height)
                    * (0.24 + settings.beatGlowThickness * 0.24 + d.bassExpansion * 0.06)
                let c1 = isSteady ? 0.90 : (0.72 + 0.28 * sin(d.sweepPhase * .pi * 2))
                let c2 = isSteady ? 0.90 : (0.72 + 0.28 * cos(d.sweepPhase * .pi * 2))
                ZStack {
                    cornerBloom(color: d.primary, alpha: d.alpha * c1, radius: radius, point: .topLeading)
                    cornerBloom(color: d.secondary, alpha: d.alpha * c2, radius: radius, point: .topTrailing)
                    cornerBloom(color: d.secondary, alpha: d.alpha * c2, radius: radius, point: .bottomLeading)
                    cornerBloom(color: d.primary, alpha: d.alpha * c1, radius: radius, point: .bottomTrailing)
                }

            case 3: // Sides (left & right unclipped volumetric bloom + counter-travelling bezel beams)
                dualEdgeGlow(
                    size: size,
                    verticalEdges: true,
                    d: d,
                    scaledSpread: scaledSpread,
                    scaledBloom: scaledBloom,
                    crisp: crisp,
                    steady: isSteady
                )

            case 4: // Island Rim (rendered directly on IslandPanel)
                Color.clear

            default: // Rim (travelling luminous beam chasing around the screen edges)
                let rimGrad = AngularGradient(
                    gradient: Gradient(stops: [
                        .init(color: d.primary.opacity(isSteady ? 0.72 : 0.16), location: 0.00),
                        .init(color: d.primary.opacity(0.95), location: 0.14),
                        .init(color: .white.opacity(0.95), location: 0.22),
                        .init(color: d.secondary.opacity(0.88), location: 0.32),
                        .init(color: d.primary.opacity(isSteady ? 0.72 : 0.14), location: 0.48),
                        .init(color: d.secondary.opacity(0.85), location: 0.66),
                        .init(color: .white.opacity(0.88), location: 0.74),
                        .init(color: d.primary.opacity(0.90), location: 0.84),
                        .init(color: d.primary.opacity(isSteady ? 0.72 : 0.16), location: 1.00)
                    ]),
                    center: .center,
                    angle: d.travelAngle
                )
                ZStack {
                    edgeStroke(color: d.primary, alpha: d.alpha * 0.20,
                               lineWidth: max(4, scaledBloom * 0.85), blur: max(2, scaledBloom * 0.55))
                    Rectangle()
                        .strokeBorder(rimGrad, lineWidth: max(5, scaledBloom * 1.15))
                        .opacity(d.alpha * 0.58)
                        .blur(radius: max(2.5, scaledBloom * 0.55))
                    Rectangle()
                        .strokeBorder(rimGrad, lineWidth: crisp * 2.4)
                        .opacity(max(d.alpha, 0.48) * 0.90)
                        .blur(radius: max(1.5, crisp * 1.1))
                    Rectangle()
                        .strokeBorder(rimGrad, lineWidth: crisp)
                        .opacity(max(d.alpha, 0.54))
                        .blur(radius: 0.5)
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func edgeStops(primary: Color, secondary: Color, steady: Bool, phase: Double) -> [Gradient.Stop] {
        if steady {
            return [
                .init(color: primary.opacity(0.82), location: 0.00),
                .init(color: secondary.opacity(0.92), location: 0.28),
                .init(color: .white.opacity(0.92), location: 0.50),
                .init(color: secondary.opacity(0.92), location: 0.72),
                .init(color: primary.opacity(0.82), location: 1.00)
            ]
        }
        let c = 0.14 + 0.72 * (0.5 + 0.5 * sin(phase * .pi * 2.0))
        return [
            .init(color: primary.opacity(0.24), location: 0.00),
            .init(color: secondary.opacity(0.68), location: max(0.01, c - 0.22)),
            .init(color: primary.opacity(0.96), location: max(0.02, c - 0.08)),
            .init(color: .white.opacity(0.96), location: c),
            .init(color: primary.opacity(0.96), location: min(0.98, c + 0.08)),
            .init(color: secondary.opacity(0.68), location: min(0.99, c + 0.22)),
            .init(color: primary.opacity(0.24), location: 1.00)
        ]
    }

    private func edgeLinePath(in size: CGSize, inset: CGFloat, firstEdge: Bool, vertical: Bool) -> Path {
        var p = Path()
        if vertical {
            let x = firstEdge ? inset : max(inset, size.width - inset)
            p.move(to: CGPoint(x: x, y: 0))
            p.addLine(to: CGPoint(x: x, y: size.height))
        } else {
            let y = firstEdge ? inset : max(inset, size.height - inset)
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: size.width, y: y))
        }
        return p
    }

    @ViewBuilder
    private func dualEdgeGlow(
        size: CGSize,
        verticalEdges: Bool,
        d: BeatGlowDynamics,
        scaledSpread: CGFloat,
        scaledBloom: CGFloat,
        crisp: CGFloat,
        steady: Bool
    ) -> some View {
        let dim = verticalEdges ? max(size.width, 1) : max(size.height, 1)
        let depthFrac = min(max((scaledSpread * 2.2) / dim, 0.14), 0.44)
        let gradFirst = LinearGradient(
            gradient: Gradient(stops: edgeStops(primary: d.primary, secondary: d.secondary, steady: steady, phase: d.sweepPhase)),
            startPoint: verticalEdges ? .top : .leading,
            endPoint: verticalEdges ? .bottom : .trailing
        )
        let gradSecond = LinearGradient(
            gradient: Gradient(stops: edgeStops(primary: d.secondary, secondary: d.primary, steady: steady, phase: d.sweepPhase + 0.5)),
            startPoint: verticalEdges ? .top : .leading,
            endPoint: verticalEdges ? .bottom : .trailing
        )

        ZStack {
            // 1. Unclipped inward volumetric washes fading smoothly to .clear before center
            LinearGradient(
                stops: [
                    .init(color: d.primary.opacity(d.alpha * 0.58), location: 0.0),
                    .init(color: d.secondary.opacity(d.alpha * 0.24), location: depthFrac * 0.45),
                    .init(color: .clear, location: depthFrac)
                ],
                startPoint: verticalEdges ? .leading : .top,
                endPoint: verticalEdges ? .trailing : .bottom
            )
            LinearGradient(
                stops: [
                    .init(color: d.secondary.opacity(d.alpha * 0.58), location: 0.0),
                    .init(color: d.primary.opacity(d.alpha * 0.24), location: depthFrac * 0.45),
                    .init(color: .clear, location: depthFrac)
                ],
                startPoint: verticalEdges ? .trailing : .bottom,
                endPoint: verticalEdges ? .leading : .top
            )

            // 2. Wide blurred bezel glow inset slightly inside the screen edge so light spills inward
            edgeLinePath(in: size, inset: max(2.0, scaledBloom * 0.25), firstEdge: true, vertical: verticalEdges)
                .stroke(gradFirst, style: StrokeStyle(lineWidth: max(6.0, scaledBloom * 1.15), lineCap: .round))
                .opacity(d.alpha * 0.62)
                .blur(radius: max(3.0, scaledBloom * 0.60))
            edgeLinePath(in: size, inset: max(2.0, scaledBloom * 0.25), firstEdge: false, vertical: verticalEdges)
                .stroke(gradSecond, style: StrokeStyle(lineWidth: max(6.0, scaledBloom * 1.15), lineCap: .round))
                .opacity(d.alpha * 0.62)
                .blur(radius: max(3.0, scaledBloom * 0.60))

            // 3. Hot tight beam along the screen edge
            edgeLinePath(in: size, inset: max(1.2, crisp * 0.9), firstEdge: true, vertical: verticalEdges)
                .stroke(gradFirst, lineWidth: crisp * 2.4)
                .opacity(max(d.alpha, 0.48) * 0.92)
                .blur(radius: max(1.4, crisp * 1.05))
            edgeLinePath(in: size, inset: max(1.2, crisp * 0.9), firstEdge: false, vertical: verticalEdges)
                .stroke(gradSecond, lineWidth: crisp * 2.4)
                .opacity(max(d.alpha, 0.48) * 0.92)
                .blur(radius: max(1.4, crisp * 1.05))

            // 4. Crisp luminous edge line
            edgeLinePath(in: size, inset: max(0.8, crisp * 0.55), firstEdge: true, vertical: verticalEdges)
                .stroke(gradFirst, lineWidth: crisp)
                .opacity(max(d.alpha, 0.55))
                .blur(radius: 0.5)
            edgeLinePath(in: size, inset: max(0.8, crisp * 0.55), firstEdge: false, vertical: verticalEdges)
                .stroke(gradSecond, lineWidth: crisp)
                .opacity(max(d.alpha, 0.55))
                .blur(radius: 0.5)
        }
    }

    /// A stroke hugging the screen border; the blur turns it into light that
    /// falls off smoothly toward the middle of the display.
    private func edgeStroke(color: Color, alpha: Double, lineWidth: CGFloat, blur: CGFloat) -> some View {
        Rectangle()
            .strokeBorder(color.opacity(alpha), lineWidth: lineWidth)
            .blur(radius: blur)
    }

    private func cornerBloom(color: Color, alpha: Double, radius: CGFloat, point: UnitPoint) -> some View {
        RadialGradient(
            stops: [
                .init(color: color.opacity(alpha * 0.92), location: 0.0),
                .init(color: color.opacity(alpha * 0.42), location: 0.4),
                .init(color: .clear, location: 1.0)
            ],
            center: point,
            startRadius: 2,
            endRadius: radius
        )
    }
}

// MARK: - Island Rim Overlay (attachable to Island.swift or rendered as style 4)

struct IslandRimOverlayView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var settings = Settings.shared
    @ObservedObject var beat = BeatDetector.shared
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    var topRadius: CGFloat = 0
    var bottomRadius: CGFloat = 22
    var concaveEars: Bool = false

    private var reduceMotion: Bool {
        envReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        if settings.beatGlow && model.track.isPlaying {
            let fps = reduceMotion ? 10.0 : (beat.isLiveAudioActive && settings.beatGlowMotion == 0 ? 60.0 : 30.0)
            TimelineView(.animation(minimumInterval: 1.0 / fps)) { ctx in
                let d = BeatGlowDynamics.compute(
                    now: ctx.date.timeIntervalSince1970,
                    model: model,
                    settings: settings,
                    beat: beat,
                    reduceMotion: reduceMotion
                )

                let shape = IslandShape(topRadius: topRadius, bottomRadius: bottomRadius, concaveEars: concaveEars)
                let crisp = 1.4 + settings.beatGlowThickness * 2.4 + d.bassExpansion * 1.4
                let halo = 6.0 + settings.beatGlowThickness * 14.0 + d.bassExpansion * 8.0
                let islandGrad = AngularGradient(
                    gradient: Gradient(stops: [
                        .init(color: d.primary.opacity(0.20), location: 0.0),
                        .init(color: d.primary.opacity(0.95), location: 0.18),
                        .init(color: .white.opacity(0.95), location: 0.25),
                        .init(color: d.secondary.opacity(0.88), location: 0.36),
                        .init(color: d.primary.opacity(0.18), location: 0.55),
                        .init(color: d.secondary.opacity(0.90), location: 0.74),
                        .init(color: .white.opacity(0.85), location: 0.82),
                        .init(color: d.primary.opacity(0.20), location: 1.0)
                    ]),
                    center: .center,
                    angle: d.travelAngle
                )

                ZStack {
                    shape
                        .stroke(islandGrad, lineWidth: halo)
                        .opacity(d.alpha * 0.55)
                        .blur(radius: halo * 0.65)

                    shape
                        .stroke(islandGrad, lineWidth: crisp * 1.8)
                        .opacity(d.alpha * 0.90)
                        .blur(radius: crisp * 0.8)

                    shape
                        .stroke(islandGrad, lineWidth: max(1.0, crisp * 0.75))
                        .opacity(max(d.alpha, 0.40) * 0.85)
                        .blur(radius: 0.6)
                }
                .allowsHitTesting(false)
            }
        }
    }
}
