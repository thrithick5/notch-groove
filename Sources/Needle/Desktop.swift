import AppKit
import Combine
import IOKit.pwr_mgt
import SwiftUI

// MARK: - Screen Keep Awake (IOPMAssertion)

/// Prevents idle display sleep via `IOPMAssertionCreateWithName` (`kIOPMAssertionTypePreventUserIdleDisplaySleep`)
/// strictly while `Settings.shared.lyricKeepScreenOn` is true AND an active lyrics stage is visible.
final class ScreenKeepAwake {
    static let shared = ScreenKeepAwake()

    private var assertionID: IOPMAssertionID = 0
    private var hasAssertion = false
    private var activeConsumers = Set<String>()
    private let lock = NSLock()

    private init() {}

    func setActive(_ active: Bool, consumer: String) {
        lock.lock()
        defer { lock.unlock() }
        if active {
            activeConsumers.insert(consumer)
        } else {
            activeConsumers.remove(consumer)
        }
        syncAssertionLocked()
    }

    func releaseAll() {
        lock.lock()
        defer { lock.unlock() }
        activeConsumers.removeAll()
        syncAssertionLocked()
    }

    var isHoldingAssertion: Bool {
        lock.lock()
        defer { lock.unlock() }
        return hasAssertion
    }

    private func syncAssertionLocked() {
        let shouldHold = !activeConsumers.isEmpty && Settings.shared.lyricKeepScreenOn
        if shouldHold && !hasAssertion {
            var newID: IOPMAssertionID = 0
            let reason = "Needle is displaying active lyrics" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &newID
            )
            if result == kIOReturnSuccess {
                assertionID = newID
                hasAssertion = true
            }
        } else if !shouldHold && hasAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            hasAssertion = false
        }
    }
}

/// Builds a `LyricTheme` from all `Settings` lyric customization keys.
func makeConfiguredLyricTheme(tint: Color, settings: Settings) -> LyricTheme {
    let onDark = settings.lyricBackground != 1
    let base: Color = settings.lyricColorMode == 1
        ? colorFromHex(settings.lyricHex)
        : (onDark ? .white : .black)
    return LyricTheme(
        base: base,
        accent: tint,
        onDark: onDark,
        scatter: settings.lyricScatter,
        coverInsideWords: settings.lyricCoverInsideWords,
        fontFamily: LyricFontFamily(rawValue: settings.lyricFontFamily) ?? .rounded,
        fontSizeMultiplier: settings.lyricFontSize,
        fontWeight: LyricFontWeight(rawValue: settings.lyricFontWeight) ?? .semibold,
        textAlignment: LyricTextAlignment(rawValue: settings.lyricAlignment) ?? .center,
        lineSpacing: settings.lyricLineSpacing,
        wordSpacing: settings.lyricWordSpacing,
        letterSpacing: settings.lyricLetterSpacing,
        animationSpeed: settings.effectiveReduceMotion ? 0.35 : settings.lyricAnimationSpeed,
        rotation: settings.effectiveReduceMotion ? 0.0 : settings.lyricRotation,
        backgroundOpacity: settings.lyricBackgroundOpacity
    )
}

/// Shared 5-mode lyrics backdrop (`0: Black`, `1: White`, `2: Cover`, `3: Aura`, `4: Live`).
struct LyricStageBackdropView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    var size: CGSize

    var body: some View {
        let opacity = min(max(settings.lyricBackgroundOpacity, 0.0), 1.0)
        Group {
            switch settings.lyricBackground {
            case 1: // White
                Color.white
            case 2: // Cover
                ZStack {
                    Color.black
                    if let art = model.track.artwork {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size.width, height: size.height)
                            .blur(radius: 36)
                            .opacity(0.72)
                    } else {
                        LinearGradient(colors: [model.tint.opacity(0.65), .black],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    Color.black.opacity(0.24)
                }
            case 3: // Aura
                RadialGradient(
                    colors: [model.tint.opacity(0.68), model.secondaryTint.opacity(0.38), .black],
                    center: .center,
                    startRadius: 30,
                    endRadius: max(size.width, size.height) * 0.72
                )
            case 4: // Live
                let reduced = settings.effectiveReduceMotion
                LiveWallpaperView(
                    kind: settings.liveWallpaper,
                    playing: model.track.isPlaying && !reduced,
                    tint: model.tint,
                    intensity: reduced ? min(settings.liveWallpaperIntensity, 0.25) : settings.liveWallpaperIntensity,
                    beatSync: reduced ? false : settings.liveWallpaperBeatSync
                )
            default: // Black
                Color.black
            }
        }
        .opacity(opacity)
    }
}

enum DesktopStyleName {
    static let all = ["Turntable", "Sleeve", "Aura", "Lyrics", "Live"]
    static let symbols = ["opticaldisc", "square.stack.fill", "sparkles", "text.quote", "play.rectangle.fill"]
}

final class DesktopController {
    static let shared = DesktopController()
    private var widgets: [CGDirectDisplayID: NSWindow] = [:]
    private var lyricWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var wallpapers: [CGDirectDisplayID: NSWindow] = [:]

    private let model = AppModel.shared
    private let settings = Settings.shared
    private var bag = Set<AnyCancellable>()
    private var hoverMonitor: Any?

    private var displayLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }
    private var wallpaperLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
    }

    func start() {
        observe()
        installHoverMonitor()
        refresh()
    }

    private func observe() {
        settings.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            }
            .store(in: &bag)

        model.$track
            .map { "\($0.title)|\($0.source.rawValue)|\($0.artKey)" }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
    }

    private var lastWidgetHoverCheck: CFAbsoluteTime = 0

    private func installHoverMonitor() {
        guard hoverMonitor == nil else { return }
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.updateWidgetMouseInteractivity()
        }
    }

    private func updateWidgetMouseInteractivity() {
        guard settings.desktopEnabled, (settings.desktopStyle == 0 || settings.desktopStyle == 1) else {
            for w in widgets.values where w.isVisible && !w.ignoresMouseEvents {
                w.ignoresMouseEvents = true
            }
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastWidgetHoverCheck >= 0.06 else { return }
        lastWidgetHoverCheck = now

        let loc = NSEvent.mouseLocation
        for w in widgets.values where w.isVisible {
            let shouldAcceptClicks = w.frame.contains(loc)
            if w.ignoresMouseEvents == shouldAcceptClicks {
                w.ignoresMouseEvents = !shouldAcceptClicks
            }
        }
    }

    private func targetScreens(displayIndex: Int) -> [NSScreen] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return [] }
        if settings.showOnAllDisplays {
            return screens
        }
        let idx = min(max(displayIndex, 0), screens.count - 1)
        return [screens[idx]]
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }

    private func makeWindow(_ level: NSWindow.Level) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                         styleMask: [.borderless],
                         backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = level
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        return w
    }

    private func widgetFrame(in screen: NSScreen) -> NSRect {
        let frame = screen.visibleFrame
        let s = min(max(settings.desktopSize, 0.5), 1.8)
        let base: NSRect
        switch settings.desktopStyle {
        case 1: // Sleeve centered
            let sz = CGSize(width: 540 * s, height: 420 * s)
            base = NSRect(x: frame.midX - sz.width / 2, y: frame.midY - sz.height / 2,
                          width: sz.width, height: sz.height)
        case 2, 3, 4: // Aura, Lyrics, Live fill desktop
            return screen.frame
        default: // Turntable with leaning album sleeve centered
            let sz = CGSize(width: 780 * s, height: 470 * s)
            base = NSRect(x: frame.midX - sz.width / 2 + 20, y: frame.midY - sz.height / 2,
                          width: sz.width, height: sz.height)
        }
        let rawX = base.origin.x + CGFloat(settings.desktopPositionX)
        let rawY = base.origin.y + CGFloat(settings.desktopPositionY)
        let clampedX = min(max(rawX, frame.minX - base.width * 0.25), frame.maxX - base.width * 0.75)
        let clampedY = min(max(rawY, frame.minY - base.height * 0.25), frame.maxY - base.height * 0.75)
        return NSRect(x: clampedX.rounded(), y: clampedY.rounded(), width: base.width, height: base.height)
    }

    static func shouldShowWallpaperWindow(settings: Settings) -> Bool {
        settings.liveWallpaperEnabled || settings.paintedWallpaperEnabled
    }

    func saveOriginalWallpaperIfNeeded() {
        guard UserDefaults.standard.string(forKey: "needle.originalWallpaperURL") == nil,
              let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
        UserDefaults.standard.set(url.absoluteString, forKey: "needle.originalWallpaperURL")
    }

    func turnOffWallpapers() {
        settings.liveWallpaperEnabled = false
        settings.paintedWallpaperEnabled = false
        for w in wallpapers.values {
            w.orderOut(nil)
        }
        if let saved = UserDefaults.standard.string(forKey: "needle.originalWallpaperURL"),
           let url = URL(string: saved),
           let screen = NSScreen.main {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    func refresh() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        // 1. Desktop Widget Windows (Turntable, Sleeve, Aura, Full Lyrics, Live)
        let widgetScreens = settings.desktopEnabled
            ? targetScreens(displayIndex: settings.desktopStyle == 3 ? settings.lyricDisplay : settings.desktopDisplay)
            : []
        var activeWidgetIDs = Set<CGDirectDisplayID>()
        let allowsHoverDrag = (settings.desktopStyle == 0 || settings.desktopStyle == 1)
        let mouseLoc = NSEvent.mouseLocation

        for screen in widgetScreens {
            guard let id = displayID(for: screen) else { continue }
            activeWidgetIDs.insert(id)
            let w: NSWindow
            if let existing = widgets[id] {
                w = existing
            } else {
                w = makeWindow(displayLevel)
                w.contentView = NSHostingView(rootView: DesktopWidgetView(model: model, settings: settings))
                widgets[id] = w
            }
            let wf = widgetFrame(in: screen)
            if w.frame != wf {
                w.setFrame(wf, display: true)
            }
            w.ignoresMouseEvents = !(allowsHoverDrag && wf.contains(mouseLoc))
            if !w.isVisible {
                w.orderFrontRegardless()
            }
        }
        for (id, w) in widgets where !activeWidgetIDs.contains(id) {
            w.orderOut(nil)
            w.close()
            widgets.removeValue(forKey: id)
        }

        // 2. Wallpaper Windows (Live or Painted)
        let wallpaperScreens = Self.shouldShowWallpaperWindow(settings: settings)
            ? targetScreens(displayIndex: settings.desktopDisplay)
            : []
        var activeWallpaperIDs = Set<CGDirectDisplayID>()
        for screen in wallpaperScreens {
            guard let id = displayID(for: screen) else { continue }
            activeWallpaperIDs.insert(id)
            let p: NSWindow
            if let existing = wallpapers[id] {
                p = existing
            } else {
                p = makeWindow(wallpaperLevel)
                p.ignoresMouseEvents = true
                p.contentView = NSHostingView(rootView: WallpaperView(model: model, settings: settings))
                wallpapers[id] = p
            }
            if p.frame != screen.frame {
                p.setFrame(screen.frame, display: true)
            }
            if !p.isVisible {
                p.orderFrontRegardless()
            }
        }
        for (id, p) in wallpapers where !activeWallpaperIDs.contains(id) {
            p.orderOut(nil)
            p.close()
            wallpapers.removeValue(forKey: id)
        }

        // 3. Desktop Overlay Lyrics Windows
        let overlayLyricsActive = settings.lyricsOnDesktop && settings.desktopStyle != 3 && !model.track.isEmpty
        let lyricScreens = overlayLyricsActive
            ? targetScreens(displayIndex: settings.lyricDisplay)
            : []
        var activeLyricIDs = Set<CGDirectDisplayID>()
        for screen in lyricScreens {
            guard let id = displayID(for: screen) else { continue }
            activeLyricIDs.insert(id)
            let l: NSWindow
            if let existing = lyricWindows[id] {
                l = existing
            } else {
                l = makeWindow(displayLevel)
                l.ignoresMouseEvents = true
                l.contentView = NSHostingView(rootView: DesktopLyricView(model: model, settings: settings))
                lyricWindows[id] = l
            }
            let frame = screen.visibleFrame
            let w = frame.width * 0.62
            let h: CGFloat = 190
            let lf = NSRect(x: frame.midX - w / 2, y: frame.minY + 70, width: w, height: h)
            if l.frame != lf {
                l.setFrame(lf, display: true)
            }
            if !l.isVisible {
                l.orderFrontRegardless()
            }
        }
        for (id, l) in lyricWindows where !activeLyricIDs.contains(id) {
            l.orderOut(nil)
            l.close()
            lyricWindows.removeValue(forKey: id)
        }

        // 4. Screen Keep-Awake Assertion (active ONLY when lyricKeepScreenOn && a desktop lyrics stage is showing)
        let fullLyricsActive = settings.desktopEnabled && settings.desktopStyle == 3 && !model.track.isEmpty
        ScreenKeepAwake.shared.setActive(settings.lyricKeepScreenOn && (fullLyricsActive || overlayLyricsActive),
                                          consumer: "desktop")
    }

    func stop() {
        for w in widgets.values { w.orderOut(nil) }
        for l in lyricWindows.values { l.orderOut(nil) }
        for p in wallpapers.values { p.orderOut(nil) }
        ScreenKeepAwake.shared.setActive(false, consumer: "desktop")
    }
}

/// Smoothly drags the Turntable or Sleeve widget across the desktop using global mouse coordinates.
struct DesktopDraggableModifier: ViewModifier {
    @ObservedObject var settings: Settings
    @State private var startMouse: NSPoint?
    @State private var startOffset: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { _ in
                        let loc = NSEvent.mouseLocation
                        if startMouse == nil {
                            startMouse = loc
                            startOffset = CGSize(width: settings.desktopPositionX, height: settings.desktopPositionY)
                        }
                        if let start = startMouse {
                            settings.desktopPositionX = Double(startOffset.width + (loc.x - start.x))
                            settings.desktopPositionY = Double(startOffset.height + (loc.y - start.y))
                        }
                    }
                    .onEnded { _ in
                        startMouse = nil
                    }
            )
    }
}

// MARK: - Widget root

struct DesktopWidgetView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings

    var body: some View {
        Group {
            switch settings.desktopStyle {
            case 1:
                SleeveStyleView(model: model)
                    .modifier(DesktopDraggableModifier(settings: settings))
            case 2: AuraStyleView(model: model)
            case 3: DesktopFullLyricsView(model: model, settings: settings)
            case 4: Color.clear // Live wallpaper handled by wallpaper window
            default:
                TurntableView(model: model)
                    .modifier(DesktopDraggableModifier(settings: settings))
            }
        }
    }
}

// MARK: - Spinning record

struct SpinningRecord: View {
    var playing: Bool
    var art: NSImage?
    var tint: Color
    var diameter: CGFloat
    @State private var anchorDate = Date()
    @State private var anchorAngle: Double = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !playing)) { ctx in
            let currentAngle = angle(at: ctx.date)
            ZStack {
                staticPlatterAndGrooves
                centerLabel
                    .rotationEffect(.degrees(currentAngle))
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
        }
        .onChange(of: playing) { _, _ in
            anchorAngle = angle(at: Date())
            anchorDate = Date()
        }
    }

    private func angle(at date: Date) -> Double {
        guard playing else { return anchorAngle }
        return anchorAngle + date.timeIntervalSince(anchorDate) * 140
    }

    private var staticPlatterAndGrooves: some View {
        ZStack {
            // Outer metallic platter rim
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.14)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: diameter + 10, height: diameter + 10)

            // Black vinyl body
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.14), Color(white: 0.04), .black],
                                     center: .center, startRadius: 4, endRadius: diameter / 2))

            // Specular vinyl light sheen
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.clear, .white.opacity(0.09), .clear, .clear, .white.opacity(0.07), .clear],
                        center: .center, angle: .degrees(32)
                    )
                )

            // Grooves
            ForEach(0..<12, id: \.self) { i in
                Circle()
                    .stroke(.white.opacity(i % 3 == 0 ? 0.06 : 0.03), lineWidth: 0.8)
                    .padding(CGFloat(i) * diameter * 0.026 + 8)
            }

            // Strobe dots around the platter rim
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = size.width / 2 - 2.5
                let count = diameter > 140 ? 96 : 24
                let dot: CGFloat = diameter > 140 ? 1.3 : 0.9
                for i in 0..<count {
                    let a = Double(i) / Double(count) * 2 * Double.pi
                    let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot / 2, y: p.y - dot / 2,
                                                    width: dot, height: dot)),
                             with: .color(.white.opacity(0.3)))
                }
            }
        }
        .drawingGroup()
    }

    private var centerLabel: some View {
        ZStack {
            Circle().fill(tint.opacity(0.9))
            if let art {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipShape(Circle())
            }
            Circle().fill(Color(white: 0.78)).frame(width: 7, height: 7)
            Circle().fill(.black.opacity(0.85)).frame(width: 3, height: 3)
        }
        .frame(width: diameter * 0.35, height: diameter * 0.35)
        .drawingGroup()
    }
}

struct Tonearm: View {
    var playing: Bool
    var size: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            // Tonearm pivot base
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.42), Color(white: 0.14)],
                                     center: .topLeading, startRadius: 2, endRadius: size * 0.12))
                .frame(width: size * 0.16, height: size * 0.16)
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.6), radius: 6, y: 3)

            // Arm tube + headshell
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(white: 0.45))
                    .frame(width: size * 0.045, height: size * 0.07)
                Capsule()
                    .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.42)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: size * 0.022, height: size * 0.56)
                // Headshell cartridge
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(white: 0.18))
                    .frame(width: size * 0.045, height: size * 0.095)
                    .overlay(alignment: .bottom) {
                        Circle().fill(Color.red.opacity(0.85)).frame(width: 4, height: 4).padding(.bottom, 2)
                    }
            }
            .offset(y: size * 0.04)
            .rotationEffect(.degrees(playing ? 22 : 4), anchor: .top)
            .animation(.spring(response: 0.7, dampingFraction: 0.8), value: playing)
        }
    }
}

// MARK: - 0: Turntable (matches Video 1 & 2 matte black deck + tilted album sleeve)

struct TurntableView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let deckW = w * 0.6
            let deckH = deckW * 0.78
            let sleeveSize = deckH * 0.88

            ZStack(alignment: .center) {
                // Tilted album sleeve tucked behind the left side of the turntable
                ArtworkView(image: model.track.artwork, tint: model.tint)
                    .frame(width: sleeveSize, height: sleeveSize)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(.white.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 22, x: -4, y: 12)
                    .rotationEffect(.degrees(-8))
                    .offset(x: -deckW * 0.42, y: 10)
                    .onTapGesture { IslandController.shared.open() }

                                    // Matte-black turntable plinth
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [Color(white: 0.14), Color(white: 0.09)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(.white.opacity(0.08), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.6), radius: 28, y: 14)

                    // Spinning vinyl platter
                    SpinningRecord(playing: model.track.isPlaying,
                                   art: model.track.artwork,
                                   tint: model.tint,
                                   diameter: deckH * 0.90)
                        .offset(x: -deckW * 0.10, y: 0)

                    // Counterweight behind the arm pivot
                    Capsule()
                        .fill(LinearGradient(colors: [Color(white: 0.58), Color(white: 0.24)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 10, height: 26)
                        .rotationEffect(.degrees(28))
                        .offset(x: deckW * 0.345, y: -deckH * 0.27)

                    // Tonearm (top right)
                    Tonearm(playing: model.track.isPlaying, size: deckH * 0.78)
                        .offset(x: deckW * 0.31, y: -deckH * 0.02)
                        .onTapGesture { MusicMonitor.shared.send(.playPause) }

                    // Pitch slider on far right, with its tick marks
                    HStack(spacing: 6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(.black.opacity(0.75))
                                .frame(width: 6, height: deckH * 0.32)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3)
                                        .stroke(.white.opacity(0.12), lineWidth: 0.8)
                                )
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.42)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 18, height: 10)
                                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                        }

                        VStack(spacing: 5) {
                            ForEach(0..<7, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 0.5)
                                    .fill(.white.opacity(i == 3 ? 0.35 : 0.18))
                                    .frame(width: i == 3 ? 8 : 5, height: 0.8)
                            }
                        }
                    }
                    .offset(x: deckW * 0.40, y: deckH * 0.20)

                    // Start/Stop button & power LED (bottom left)
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color.red.opacity(model.track.isPlaying ? 1 : 0.55))
                            .frame(width: 6, height: 6)
                            .shadow(color: .red.opacity(model.track.isPlaying ? 0.9 : 0.2), radius: 4)

                        Button {
                            MusicMonitor.shared.send(.playPause)
                        } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(LinearGradient(colors: [Color(white: 0.64), Color(white: 0.34)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 30, height: 15)
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.black.opacity(0.4), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    .offset(x: -deckW * 0.34, y: deckH * 0.39)
                }
                .frame(width: deckW, height: deckH)
                .offset(x: deckW * 0.15)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct MiniProgress: View {
    var progress: Double
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.15))
                Capsule().fill(.white.opacity(0.85)).frame(width: max(2, geo.size.width * progress))
            }
        }
    }
}

// MARK: - 1: Sleeve (matches Video 1 02:12 — album cover + vinyl peeking right + clean title/progress below)

struct SleeveProgressFooter: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var clock = PlaybackClockModel.shared

    private var pos: Double { clock.duration > 0 ? clock.position : model.track.position }
    private var dur: Double { clock.duration > 0 ? clock.duration : model.track.duration }
    private var prog: Double { dur > 0 ? min(max(pos / dur, 0), 1) : model.track.progress }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            MiniProgress(progress: prog, tint: model.tint)
                .frame(height: 3)
                .padding(.top, 6)
            HStack {
                Text(Fmt.time(pos))
                Spacer()
                Text(dur > 0 ? "-\(Fmt.time(max(0, dur - pos)))" : "--:--")
            }
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(.white.opacity(0.4))
        }
    }
}

struct SleeveStyleView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let coverSize = min(w * 0.56, geo.size.height * 0.68)

            VStack(alignment: .leading, spacing: 18) {
                ZStack(alignment: .leading) {
                    SpinningRecord(playing: model.track.isPlaying,
                                   art: model.track.artwork,
                                   tint: model.tint,
                                   diameter: coverSize * 0.90)
                        .offset(x: coverSize * 0.46)

                    ArtworkView(image: model.track.artwork, tint: model.tint)
                        .frame(width: coverSize, height: coverSize)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(.white.opacity(0.14), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 22, y: 12)
                }
                .frame(width: coverSize * 1.4, height: coverSize, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    Text(model.track.isEmpty ? "NotchGroove" : model.track.title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(model.track.isEmpty ? "Nothing playing" : model.track.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                    SleeveProgressFooter(model: model)
                }
                .frame(width: coverSize * 1.38)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onTapGesture { IslandController.shared.open() }
    }
}

// MARK: - 2: Aura (matches Video 1 02:14 — ambient album color wash + centered glowing cover)

struct AuraStyleView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [model.tint.opacity(0.55), Color(white: 0.14).opacity(0.75)],
                center: .center, startRadius: 40, endRadius: 720
            )
            .ignoresSafeArea()

            ArtworkView(image: model.track.artwork, tint: model.tint)
                .frame(width: 260, height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 42, y: 20)
                .onTapGesture { IslandController.shared.open() }
        }
    }
}

// MARK: - 3: Full Desktop Lyrics (matches Video 1 02:18 — clean black/album backdrop + lyrics or Instrumental)

struct DesktopFullLyricsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject private var clock = PlaybackClockModel.shared

    var body: some View {
        let theme = makeConfiguredLyricTheme(tint: model.tint, settings: settings)
        let pos = clock.duration > 0 ? clock.position : model.track.position
        let idx = max(model.lineIndex(at: pos), 0)
        GeometryReader { geo in
            ZStack {
                LyricStageBackdropView(model: model, settings: settings, size: geo.size)
                if model.lyricLines.isEmpty {
                    Text("Instrumental")
                        .font(theme.font(size: 28, weight: .medium))
                        .foregroundStyle(theme.base.opacity(0.82))
                } else {
                    LyricLineView(style: settings.lyricStyle,
                                  lines: model.lyricLines,
                                  index: idx,
                                  position: pos,
                                  theme: theme,
                                  scale: 1.25)
                        .padding(.horizontal, 60)
                        .rotationEffect(.degrees(theme.rotation))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Desktop lyrics (overlay mode)

struct DesktopLyricView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject private var clock = PlaybackClockModel.shared

    var body: some View {
        let theme = makeConfiguredLyricTheme(tint: model.tint, settings: settings)
        let pos = clock.duration > 0 ? clock.position : model.track.position
        let idx = max(model.lineIndex(at: pos), 0)
        GeometryReader { geo in
            VStack {
                Spacer()
                Group {
                    if model.lyricLines.isEmpty {
                        Text("Instrumental")
                            .font(theme.font(size: 22, weight: .medium))
                            .foregroundStyle(theme.base.opacity(0.75))
                    } else {
                        LyricLineView(style: settings.lyricStyle,
                                      lines: model.lyricLines,
                                      index: idx,
                                      position: pos,
                                      theme: theme,
                                      scale: 0.9)
                            .rotationEffect(.degrees(theme.rotation))
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 20)
                .background(
                    LyricStageBackdropView(model: model, settings: settings, size: geo.size)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                )
                Spacer()
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - Wallpaper window

struct WallpaperView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings

    var body: some View {
        let reduced = settings.effectiveReduceMotion
        ZStack {
            if settings.paintedWallpaperEnabled && settings.desktopStyle != 4 {
                PaintedWallpaperView(index: settings.paintedWallpaper)
            } else {
                LiveWallpaperView(
                    kind: settings.liveWallpaper,
                    playing: model.track.isPlaying && !reduced,
                    tint: model.tint,
                    intensity: reduced ? min(settings.liveWallpaperIntensity, 0.25) : settings.liveWallpaperIntensity,
                    beatSync: reduced ? false : settings.liveWallpaperBeatSync
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}
