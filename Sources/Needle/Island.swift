import AppKit
import Combine
import SwiftUI

// MARK: - Metrics

struct NotchMetrics {
    var hasNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var menuBarHeight: CGFloat
    var notchCenterX: CGFloat
    var screen: NSScreen

    static func measure(_ screen: NSScreen) -> NotchMetrics {
        let inset = screen.safeAreaInsets.top
        let visibleGap = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        if inset > 0.5, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let w = right.minX - left.maxX
            let center = (left.maxX + right.minX) / 2
            let barH = visibleGap > 0.5 ? min(max(inset, visibleGap), inset + 4) : inset
            return NotchMetrics(hasNotch: true,
                                notchWidth: max(w, 120),
                                notchHeight: inset,
                                menuBarHeight: barH,
                                notchCenterX: center,
                                screen: screen)
        }
        let barH = visibleGap > 0.5 ? visibleGap : 28
        return NotchMetrics(hasNotch: false, notchWidth: 0, notchHeight: 0, menuBarHeight: barH, notchCenterX: screen.frame.midX, screen: screen)
    }
}

enum IslandState: Equatable {
    case idle, peek, open
}

enum BigIslandPage: Int, CaseIterable {
    case calendar = 0
    case weather = 1
    case notes = 2
    case timer = 3
    case tasks = 4

    var title: String {
        switch self {
        case .calendar: return "Calendar"
        case .weather: return "Weather"
        case .notes: return "Notes"
        case .timer: return "Timer"
        case .tasks: return "Tasks"
        }
    }

    var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .weather: return "cloud.sun"
        case .notes: return "note.text"
        case .timer: return "timer"
        case .tasks: return "checklist"
        }
    }
}

final class IslandUI: ObservableObject {
    @Published var state: IslandState = .idle
    @Published var page: BigIslandPage = .calendar
    @Published var showOutputPicker: Bool = false
    @Published var selectedDayOffset: Int = 0
    @Published var newTaskTitle: String = ""
    @Published var connectedHeadphoneBanner: HeadphoneDeviceInfo? = nil
}

// MARK: - Shape

struct IslandShape: Shape {
    var topRadius: CGFloat = 0
    var bottomRadius: CGFloat = 22
    var concaveEars: Bool = false
    var earRadius: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let b = min(bottomRadius, min(rect.width, rect.height) / 2)

        if concaveEars && topRadius == 0 {
            let ear = min(earRadius, rect.width * 0.05)
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear),
                           control: CGPoint(x: rect.maxX - ear, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - ear, y: rect.maxY - b))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - ear - b, y: rect.maxY),
                           control: CGPoint(x: rect.maxX - ear, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + ear + b, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.minX + ear, y: rect.maxY - b),
                           control: CGPoint(x: rect.minX + ear, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + ear, y: rect.minY + ear))
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY),
                           control: CGPoint(x: rect.minX + ear, y: rect.minY))
            p.closeSubpath()
            return p
        }

        let t = min(topRadius, min(rect.width, rect.height) / 2)
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + t))
        if t > 0 {
            p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY),
                           control: CGPoint(x: rect.minX, y: rect.minY))
        }
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY))
        if t > 0 {
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + t),
                           control: CGPoint(x: rect.maxX, y: rect.minY))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - b, y: rect.maxY),
                       control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - b),
                       control: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Controller

final class IslandController: NSObject {
    static let shared = IslandController()

    private var panels: [CGDirectDisplayID: IslandPanel] = [:]
    let ui = IslandUI()
    private let model = AppModel.shared
    private let settings = Settings.shared
    private var outsideMonitor: Any?
    private var scrollMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var lastScrollSwitchDate: Date = .distantPast
    private var lastHoverCheckTime: CFAbsoluteTime = 0
    private var cachedTriggerRects: [NSRect] = []
    private var cachedTriggerMinY: CGFloat = .greatestFiniteMagnitude
    private var bannerDismissWorkItem: DispatchWorkItem?
    private var openAutoCloseWorkItem: DispatchWorkItem?
    private var openHoverTimer: Timer?
    private let autoCloseDelay: TimeInterval = 1.0
    private var screenObserver: NSObjectProtocol?
    private var headphoneObserver: NSObjectProtocol?
    private var workspaceActivationObserver: NSObjectProtocol?
    private var appResignObserver: NSObjectProtocol?
    private var bag = Set<AnyCancellable>()

    func start() {
        rebuildPanels()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.rebuildPanels()
            self?.layout(animated: false)
        }
        headphoneObserver = NotificationCenter.default.addObserver(
            forName: .needleHeadphoneConnected,
            object: nil, queue: .main) { [weak self] note in
            self?.handleHeadphoneConnected(note.object as? HeadphoneDeviceInfo)
        }
        installMonitors()
        observe()
        layout(animated: false)
        applyVisibility()
    }

    private func observe() {
        ui.$state.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.layout(animated: true)
        }.store(in: &bag)

        ui.$page.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.layout(animated: true)
        }.store(in: &bag)

        ui.$connectedHeadphoneBanner.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.layout(animated: true)
        }.store(in: &bag)

        Publishers.CombineLatest3(settings.$islandDisplay, settings.$showOnAllDisplays, settings.$islandEnabled)
            .debounce(for: .milliseconds(40), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.rebuildPanels()
                self?.applyVisibility()
            }.store(in: &bag)

        settings.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.ensureValidPage()
                self?.applyVisibility()
            }
        }.store(in: &bag)

        model.$wantsOpenIsland.receive(on: RunLoop.main).sink { [weak self] wants in
            guard let self, wants else { return }
            self.open()
            self.model.wantsOpenIsland = false
        }.store(in: &bag)

        Publishers.CombineLatest(
            model.$track.map(\.isEmpty).removeDuplicates(),
            model.$timerRunning.removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _ in
            self?.layout(animated: true)
        }
        .store(in: &bag)
    }

    private func installMonitors() {
        if outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                guard let self, self.ui.state == .open else { return }
                let loc = NSEvent.mouseLocation
                let insideAny = self.panels.values.contains { $0.isVisible && $0.frame.contains(loc) }
                if !insideAny {
                    self.close()
                }
            }
        }
        if workspaceActivationObserver == nil {
            workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, self.ui.state == .open else { return }
                let loc = NSEvent.mouseLocation
                let insideAny = self.panels.values.contains { $0.isVisible && $0.frame.contains(loc) }
                if !insideAny {
                    self.close()
                }
            }
        }
        if appResignObserver == nil {
            appResignObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, self.ui.state == .open else { return }
                let loc = NSEvent.mouseLocation
                let insideAny = self.panels.values.contains { $0.isVisible && $0.frame.contains(loc) }
                if !insideAny {
                    self.close()
                }
            }
        }
        if scrollMonitor == nil {
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                self?.handleScrollWheel(event)
                return event
            }
        }
        if globalMouseMonitor == nil {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                self?.evaluatePointerHover()
            }
        }
        if localMouseMonitor == nil {
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                if event.type == .leftMouseDown || event.type == .rightMouseDown {
                    let isIslandWindow = event.window.map { win in
                        self.panels.values.contains { $0 === win }
                    } ?? false
                    if self.ui.state == .open && !isIslandWindow {
                        self.close()
                    } else if event.type == .leftMouseDown && self.ui.state != .open && isIslandWindow,
                              MusicAccessModel.shared.music != .denied {
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.ui.state != .open else { return }
                            self.open()
                        }
                    }
                } else {
                    self.evaluatePointerHover()
                }
                return event
            }
        }
    }

    private func rebuildTriggerRectCache() {
        var rects: [NSRect] = []
        var minY = CGFloat.greatestFiniteMagnitude
        for screen in targetScreens() {
            let notch = NotchMetrics.measure(screen)
            let triggerW = notch.hasNotch ? max(notch.notchWidth + 44, 224) : 240 * settings.islandScale
            let triggerH = notch.hasNotch ? max(notch.notchHeight, 32) + 20 : 28
            let centerX = notch.notchCenterX + CGFloat(settings.islandPositionOffset)
            let rect = NSRect(
                x: centerX - triggerW / 2,
                y: screen.frame.maxY - triggerH,
                width: triggerW,
                height: triggerH + 4
            )
            rects.append(rect)
            minY = min(minY, rect.minY)
        }
        cachedTriggerRects = rects
        cachedTriggerMinY = minY
    }

    private func isPointerInsideOpenPanel(_ loc: NSPoint = NSEvent.mouseLocation) -> Bool {
        panels.values.contains { p in
            p.isVisible && p.frame.insetBy(dx: -12, dy: -12).contains(loc)
        }
    }

    private func startOpenHoverTracking() {
        cancelOpenAutoClose()
        openHoverTimer?.invalidate()
        openHoverTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.evaluateOpenAutoClose()
        }
        if let timer = openHoverTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func stopOpenHoverTracking() {
        cancelOpenAutoClose()
        openHoverTimer?.invalidate()
        openHoverTimer = nil
    }

    private func cancelOpenAutoClose() {
        openAutoCloseWorkItem?.cancel()
        openAutoCloseWorkItem = nil
    }

    private func scheduleOpenAutoCloseIfNeeded() {
        guard ui.state == .open, openAutoCloseWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.openAutoCloseWorkItem = nil
            guard self.ui.state == .open else { return }
            guard NSEvent.pressedMouseButtons == 0, !self.isPointerInsideOpenPanel() else { return }
            self.close()
        }
        openAutoCloseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + autoCloseDelay, execute: work)
    }

    private func evaluateOpenAutoClose() {
        guard ui.state == .open else {
            stopOpenHoverTracking()
            return
        }
        if isPointerInsideOpenPanel() || NSEvent.pressedMouseButtons != 0 {
            cancelOpenAutoClose()
        } else {
            scheduleOpenAutoCloseIfNeeded()
        }
    }

    private func evaluatePointerHover() {
        guard settings.islandEnabled else { return }
        if ui.state == .open {
            evaluateOpenAutoClose()
            return
        }
        guard settings.hoverPeek else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastHoverCheckTime >= 0.04 else { return }
        lastHoverCheckTime = now

        let loc = NSEvent.mouseLocation
        if ui.state == .idle {
            guard loc.y >= cachedTriggerMinY else { return }
            if cachedTriggerRects.contains(where: { $0.contains(loc) }) {
                hover(true)
            }
        } else if ui.state == .peek, ui.connectedHeadphoneBanner == nil {
            let insideAny = panels.values.contains { p in
                p.isVisible && p.frame.insetBy(dx: -12, dy: -12).contains(loc)
            }
            if !insideAny {
                hover(false)
            }
        }
    }

    private func handleScrollWheel(_ event: NSEvent) {
        guard ui.state == .open,
              settings.islandSizeMode == 1,
              let window = event.window,
              panels.values.contains(where: { $0 === window }) else { return }

        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        guard abs(dx) > abs(dy), abs(dx) > 14 else { return }
        let now = Date()
        guard now.timeIntervalSince(lastScrollSwitchDate) > 0.35 else { return }
        lastScrollSwitchDate = now
        stepPage(by: dx < 0 ? 1 : -1)
    }

    func enabledBigIslandPages() -> [BigIslandPage] {
        BigIslandPage.allCases.filter { page in
            switch page {
            case .calendar: return settings.islandShowsCalendar
            case .weather: return settings.islandShowsWeather
            case .notes: return settings.islandShowsNotes
            case .timer: return settings.islandShowsTimer
            case .tasks: return settings.islandShowsTasks
            }
        }
    }

    func stepPage(by delta: Int) {
        let pages = enabledBigIslandPages()
        guard pages.count > 1 else { return }
        let currentIdx = pages.firstIndex(of: ui.page) ?? 0
        let nextIdx = (currentIdx + delta + pages.count) % pages.count
        ui.page = pages[nextIdx]
    }

    private func ensureValidPage() {
        let pages = enabledBigIslandPages()
        if let first = pages.first, !pages.contains(ui.page) {
            ui.page = first
        }
    }

    private func handleHeadphoneConnected(_ info: HeadphoneDeviceInfo?) {
        guard settings.headphonesShowInIsland, settings.islandEnabled else { return }
        let resolved = info ?? Hardware.shared.lastConnectedHeadphone
        guard let device = resolved else { return }

        bannerDismissWorkItem?.cancel()
        ui.connectedHeadphoneBanner = device
        if ui.state == .idle {
            ui.state = .peek
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.ui.connectedHeadphoneBanner = nil
            if self.ui.state == .peek {
                self.ui.state = .idle
            }
        }
        bannerDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4, execute: work)
    }

    private func targetWindowLevel() -> NSWindow.Level {
        if settings.islandOnTop == 0 {
            return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        }
        return settings.islandShape == 1 ? .normal : .floating
    }

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return [] }
        if settings.showOnAllDisplays {
            return screens
        }
        let idx = min(max(settings.islandDisplay, 0), screens.count - 1)
        return [screens[idx]]
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }

    private func rebuildPanels() {
        let screens = targetScreens()
        var desiredIDs = Set<CGDirectDisplayID>()
        let level = targetWindowLevel()

        for screen in screens {
            guard let id = displayID(for: screen) else { continue }
            desiredIDs.insert(id)

            if let existing = panels[id] {
                existing.level = level
            } else {
                let p = makePanel(for: id, level: level)
                panels[id] = p
            }
        }

        for (id, panel) in panels where !desiredIDs.contains(id) {
            panel.orderOut(nil)
            panel.close()
            panels.removeValue(forKey: id)
        }
    }

    private func makePanel(for displayID: CGDirectDisplayID, level: NSWindow.Level) -> IslandPanel {
        let p = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 34),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovable = false
        p.ignoresMouseEvents = false
        p.level = level
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.appearance = NSAppearance(named: .darkAqua)

        let host = IslandHostingView(rootView:
            IslandView(ui: ui, model: model, settings: settings, targetDisplayID: displayID)
                .environmentObject(model)
        )
        host.frame = p.contentLayoutRect
        p.contentView = host
        return p
    }

    // MARK: Geometry

    func anchoredTop(for s: NSScreen, notch: NotchMetrics) -> CGFloat {
        // Classic (0) is ALWAYS flush to the top bezel (s.frame.maxY); Floating (1) sits 10pt below
        return settings.islandShape == 1 ? (s.frame.maxY - 10) : s.frame.maxY
    }

    func computedSize(notch: NotchMetrics) -> CGSize {
        let scale = settings.islandScale
        let wScale = min(max(settings.islandWidthScale, 0.75), 1.5)
        let hScale = min(max(settings.islandHeightScale, 0.75), 1.5)
        let topInset = max(notch.menuBarHeight, max(notch.notchHeight, 32))
        let classicNotch = notch.hasNotch && settings.islandShape == 0
        switch ui.state {
        case .idle:
            if classicNotch {
                // Keep idle island tucked completely behind the physical MacBook notch until hovered.
                if !model.timerRunning && ui.connectedHeadphoneBanner == nil {
                    return CGSize(
                        width: max(120, notch.notchWidth),
                        height: max(24, notch.notchHeight)
                    )
                }
                return CGSize(
                    width: max(notch.notchWidth + 48, (notch.notchWidth + 104) * wScale),
                    height: max(notch.menuBarHeight, notch.notchHeight * hScale)
                )
            }
            // Non-notch / external monitors hide unobtrusively at 1pt height unless timer/banner active.
            if !model.timerRunning && ui.connectedHeadphoneBanner == nil {
                return CGSize(width: 210 * scale * wScale, height: 2)
            }
            return CGSize(width: 210 * scale * wScale, height: 28 * scale * hScale)
        case .peek:
            let bannerBoost: CGFloat = ui.connectedHeadphoneBanner != nil ? 44 : 0
            if classicNotch {
                if model.track.isEmpty && ui.connectedHeadphoneBanner == nil && !model.timerRunning {
                    // Empty peek flanks the 13" physical notch flush with the menu bar using equal left & right wings.
                    return CGSize(
                        width: max(notch.notchWidth + 196, 424 * scale * wScale),
                        height: max(notch.menuBarHeight, notch.notchHeight) * hScale
                    )
                }
                // Playing peek or headphone banner provides a clean 42pt media row directly beneath notchHeight.
                return CGSize(
                    width: max(notch.notchWidth + 150, (376 + bannerBoost) * scale * wScale),
                    height: (notch.notchHeight + (ui.connectedHeadphoneBanner != nil ? 48 : 42) * scale) * hScale
                )
            }
            return CGSize(
                width: (316 + bannerBoost) * scale * wScale,
                height: (ui.connectedHeadphoneBanner != nil ? 48 : 40) * scale * hScale
            )
        case .open:
            if settings.islandSizeMode == 1 {
                let sliderExtra: CGFloat = settings.islandShowsSliders ? 18 : 0
                return CGSize(
                    width: 676 * scale * wScale,
                    height: (176 + sliderExtra + topInset) * scale * hScale
                )
            }
            let sliderExtra: CGFloat = settings.islandShowsSliders ? 24 : 0
            let bannerExtra: CGFloat = ui.connectedHeadphoneBanner != nil ? 28 : 0
            return CGSize(
                width: 382 * scale * wScale,
                height: (132 + sliderExtra + bannerExtra + (classicNotch ? topInset : 8)) * scale * hScale
            )
        }
    }

    private func layout(animated: Bool) {
        rebuildTriggerRectCache()
        let screens = targetScreens()
        let level = targetWindowLevel()
        let shouldAnimate = animated && !settings.effectiveReduceMotion
        let intensity = max(0.35, min(settings.islandAnimationIntensity * settings.animationIntensity, 2.5))
        let duration = min(max(0.32 / intensity, 0.12), 0.72)

        for screen in screens {
            guard let id = displayID(for: screen), let p = panels[id] else { continue }
            if p.level != level {
                p.level = level
            }
            let notch = NotchMetrics.measure(screen)
            let isHiddenIdle = ui.state == .idle && !model.timerRunning && ui.connectedHeadphoneBanner == nil
            let sz = computedSize(notch: notch)
            let top = anchoredTop(for: screen, notch: notch)
            let rawX = notch.notchCenterX - sz.width / 2 + CGFloat(settings.islandPositionOffset)
            let clamped = min(max(rawX, screen.frame.minX + 8), screen.frame.maxX - sz.width - 8)
            let clampedX = (clamped * 2.0).rounded() / 2.0
            let frame = NSRect(x: clampedX,
                               y: top - sz.height,
                               width: sz.width, height: sz.height)
            p.hasShadow = false
            p.ignoresMouseEvents = isHiddenIdle && !notch.hasNotch
            let targetAlpha: CGFloat = isHiddenIdle ? (notch.hasNotch ? 0.001 : 0.0) : 1.0
            if p.frame == frame {
                if abs(p.alphaValue - targetAlpha) > 0.01 {
                    p.alphaValue = targetAlpha
                }
                continue
            }
            if shouldAnimate {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = duration
                    if self.ui.state == .open {
                        ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.15, 0.34, 1.0)
                    } else {
                        ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.3, 1.0)
                    }
                    p.animator().setFrame(frame, display: true)
                    p.animator().alphaValue = targetAlpha
                }
            } else {
                p.setFrame(frame, display: true)
                p.alphaValue = targetAlpha
            }
        }
    }

    private func applyVisibility() {
        let level = targetWindowLevel()
        for p in panels.values {
            p.level = level
            if settings.islandEnabled {
                if !p.isVisible { p.orderFrontRegardless() }
            } else {
                p.orderOut(nil)
            }
        }
        if settings.islandEnabled {
            layout(animated: false)
        }
    }

    // MARK: State

    func open(page: BigIslandPage? = nil) {
        if let page {
            ui.page = page
        } else {
            ensureValidPage()
        }
        ui.state = .open
        model.tourClickedIsland = true
        for p in panels.values where settings.islandEnabled {
            p.orderFrontRegardless()
        }
        if settings.islandSizeMode == 1 {
            CameraMirrorController.shared.startSession()
        }
        startOpenHoverTracking()
    }

    func close() {
        stopOpenHoverTracking()
        ui.showOutputPicker = false
        ui.state = .idle
        CameraMirrorController.shared.stopSession()
    }

    func toggle() {
        if ui.state == .open { close() } else { open() }
    }

    func hover(_ inside: Bool) {
        if inside {
            model.tourHoveredNotch = true
            if ui.state == .idle, settings.hoverPeek {
                ui.state = .peek
            }
        } else if ui.state == .peek, ui.connectedHeadphoneBanner == nil {
            ui.state = .idle
        }
    }
}

final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Prevent AppKit from pushing the notch panel down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

// MARK: - View

struct IslandView: View {
    @ObservedObject var ui: IslandUI
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    var targetDisplayID: CGDirectDisplayID? = nil
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var camera = CameraMirrorController.shared
    @ObservedObject var hardware = Hardware.shared
    @ObservedObject var musicMonitor = MusicMonitor.shared
    @State private var coverDragOffset: CGSize = .zero
    @State private var idleCoverFlip: Double = 0

    private var notch: NotchMetrics {
        if let targetDisplayID,
           let match = NSScreen.screens.first(where: {
               ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == targetDisplayID
           }) {
            return NotchMetrics.measure(match)
        }
        return IslandController.sharedSupplement
    }

    private var isClassicAttached: Bool {
        settings.islandShape == 0
    }

    private var topCorner: CGFloat {
        isClassicAttached ? 0 : min(CGFloat(settings.islandCornerRadius), 22)
    }

    private var bottomCorner: CGFloat {
        switch ui.state {
        case .idle: return 11
        case .peek: return min(CGFloat(settings.islandCornerRadius), 18)
        case .open: return CGFloat(settings.islandCornerRadius)
        }
    }

    private var enabledPages: [BigIslandPage] {
        IslandController.shared.enabledBigIslandPages()
    }

    private var activeAnimation: Animation? {
        guard !settings.effectiveReduceMotion else { return nil }
        let factor = max(0.35, min(settings.islandAnimationIntensity * settings.animationIntensity, 2.5))
        return .spring(response: 0.34 / factor, dampingFraction: 0.84)
    }

    private var pageAnimation: Animation? {
        guard !settings.effectiveReduceMotion else { return nil }
        let factor = max(0.35, min(settings.islandAnimationIntensity * settings.animationIntensity, 2.5))
        return .easeInOut(duration: 0.2 / factor)
    }

    var body: some View {
        GeometryReader { geo in
            let isTuckedEmpty = ui.state == .idle && !model.timerRunning && ui.connectedHeadphoneBanner == nil
            let useEars = isClassicAttached && !isTuckedEmpty
            let earR: CGFloat = ui.state == .idle ? 8 : 10
            let shape = IslandShape(topRadius: topCorner, bottomRadius: isTuckedEmpty ? 10 : bottomCorner, concaveEars: useEars, earRadius: earR)
            let bgOpacity = min(max(settings.islandOpacity, 0.25), 1.0)
            let showRimGlow = !isTuckedEmpty && settings.beatGlow && settings.beatGlowStyle == 4 && model.track.isPlaying
            ZStack(alignment: .top) {
                if ui.state != .open {
                    Color.black.opacity(0.001)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            IslandController.shared.open()
                        }
                }
                content(size: geo.size)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .background(
                ZStack {
                    if settings.islandLook == 1 {
                        shape.fill(.ultraThinMaterial)
                            .environment(\.colorScheme, .dark)
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.84 + settings.islandGlassTint * 0.14),
                                    Color.black.opacity(0.40 + settings.islandGlassTint * 0.45),
                                    Color.black.opacity(0.18 + settings.islandGlassTint * 0.52)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else {
                        shape.fill(Color.black)
                    }
                }
                .opacity(settings.islandLook == 0 ? 1.0 : bgOpacity)
            )
            .clipShape(shape)
            .overlay(
                ZStack {
                    if settings.islandLook == 1 && !isTuckedEmpty {
                        shape.stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.06),
                                    Color.white.opacity(0.24),
                                    Color.white.opacity(0.46)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.1
                        )
                        .clipShape(shape)
                    }
                    if showRimGlow {
                        IslandRimOverlayView(
                            topRadius: topCorner,
                            bottomRadius: bottomCorner,
                            concaveEars: useEars
                        )
                    }
                }
            )
            .contentShape(Rectangle())
            .onHover { IslandController.shared.hover($0) }
            .onChange(of: model.track.artKey) { _, key in
                guard !key.isEmpty, !settings.effectiveReduceMotion else { return }
                withAnimation(.spring(response: 0.46, dampingFraction: 0.72)) {
                    idleCoverFlip += 360
                }
            }
            .animation(activeAnimation, value: ui.state)
            .animation(pageAnimation, value: ui.page)
            .animation(pageAnimation, value: settings.islandSizeMode)
        }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        switch ui.state {
        case .idle: idle(size: size)
        case .peek: peek(size: size)
        case .open:
            if settings.islandSizeMode == 1 {
                bigOpen(size: size)
            } else {
                compactOpen(size: size)
            }
        }
    }

    // MARK: Idle

    private func idle(size: CGSize) -> some View {
        let spinPlaying = model.track.isPlaying && !settings.effectiveReduceMotion
        let wingInset = isClassicAttached && notch.hasNotch ? max((size.width - notch.notchWidth) / 2, 24) : 0
        return Group {
            if isClassicAttached && notch.hasNotch {
                HStack(spacing: 0) {
                    HStack {
                        if !model.track.isEmpty {
                            Group {
                                if settings.islandByNotch == 0 {
                                    IdleVinylThumb(playing: spinPlaying, art: model.track.artwork, tint: model.tint, diameter: 16)
                                } else {
                                    ArtworkView(image: model.track.artwork, tint: model.tint)
                                        .frame(width: 16, height: 16)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }
                            .rotation3DEffect(.degrees(idleCoverFlip), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                        }
                    }
                    .frame(width: wingInset, alignment: .center)

                    Color.clear.frame(width: notch.notchWidth, height: size.height)

                    HStack {
                        if model.timerRunning {
                            Text(Fmt.countdown(model.timerRemaining))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                        } else if !model.track.isEmpty {
                            Waveform(active: spinPlaying, tint: .white.opacity(0.88))
                                .frame(width: 22, height: 12)
                        }
                    }
                    .frame(width: wingInset, alignment: .center)
                }
            } else {
                HStack(spacing: 8) {
                    if !model.track.isEmpty {
                        Group {
                            if settings.islandByNotch == 0 {
                                IdleVinylThumb(playing: spinPlaying, art: model.track.artwork, tint: model.tint, diameter: 16)
                            } else {
                                ArtworkView(image: model.track.artwork, tint: model.tint)
                                    .frame(width: 16, height: 16)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                        }
                        .rotation3DEffect(.degrees(idleCoverFlip), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                    }
                    Spacer(minLength: 8)
                    if model.timerRunning {
                        Text(Fmt.countdown(model.timerRemaining))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.orange)
                    } else if !model.track.isEmpty {
                        Waveform(active: spinPlaying, tint: .white.opacity(0.88))
                            .frame(width: 22, height: 12)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Peek

    private func peek(size: CGSize) -> some View {
        let waveActive = model.track.isPlaying && !settings.effectiveReduceMotion
        let classicNotch = isClassicAttached && notch.hasNotch
        let useNotchWings = classicNotch && model.track.isEmpty && ui.connectedHeadphoneBanner == nil && !model.timerRunning

        return Group {
            if useNotchWings {
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))

                        Text("NotchGroove")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                    Color.clear.frame(width: notch.notchWidth, height: size.height)

                    HStack(spacing: 6) {
                        momentsPills(compact: true)

                        if MusicAccessModel.shared.music == .denied {
                            Button("Allow Music") {
                                MusicMonitor.shared.authorize(.music)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        } else if settings.islandShowsWeather && model.weather.valid {
                            HStack(spacing: 3.5) {
                                Image(systemName: WeatherIcon.symbol(model.weather.code))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.82))
                                Text("\(Int(model.weather.temp.rounded()))°")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.86))
                            }
                        }
                    }
                    .padding(.trailing, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: size.height, maxHeight: size.height, alignment: .center)
            } else {
                HStack(spacing: 9) {
                    if let banner = ui.connectedHeadphoneBanner, settings.headphonesShowInIsland {
                        headphoneBannerRow(banner, compact: true)
                    } else if model.track.isEmpty {
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))

                        Text("NotchGroove")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))

                        Spacer(minLength: 4)
                        momentsPills(compact: true)

                        if MusicAccessModel.shared.music == .denied {
                            Button("Allow Music") {
                                MusicMonitor.shared.authorize(.music)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        } else if model.timerRunning {
                            Text(Fmt.countdown(model.timerRemaining))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                        } else if settings.islandShowsWeather && model.weather.valid {
                            HStack(spacing: 4) {
                                Image(systemName: WeatherIcon.symbol(model.weather.code))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.78))
                                Text("\(Int(model.weather.temp.rounded()))°")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                        }
                    } else {
                        let artDim = min(28, max(22, size.height - (classicNotch ? notch.notchHeight + 14 : 14)))
                        ArtworkView(image: model.track.artwork, tint: model.tint)
                            .frame(width: artDim, height: artDim)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 4) {
                                Text(model.track.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .lineLimit(1)
                                if model.track.isExplicit {
                                    explicitBadge
                                }
                            }
                            if !model.track.artist.isEmpty {
                                Text(model.track.artist)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        momentsPills(compact: true)
                        if model.timerRunning {
                            Text(Fmt.countdown(model.timerRemaining))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                        } else {
                            Waveform(active: waveActive, tint: .white.opacity(0.88))
                                .frame(width: 34, height: 15)
                        }
                    }
                }
                .padding(.horizontal, classicNotch ? 20 : 12)
                .padding(.top, classicNotch ? notch.notchHeight : 0)
                .frame(maxWidth: .infinity, minHeight: size.height, maxHeight: size.height, alignment: .center)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            IslandController.shared.open()
        }
    }

    // MARK: Compact Open

    private func compactOpen(size: CGSize) -> some View {
        let waveActive = model.track.isPlaying && !settings.effectiveReduceMotion
        return VStack(spacing: 8) {
            if notch.hasNotch && settings.islandShape == 0 {
                HStack {
                    Spacer()
                    Button {
                        settings.islandSizeMode = 1
                        CameraMirrorController.shared.startSession()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.42))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                }
                .frame(height: max(20, notch.notchHeight - 8))
            }

            if let banner = ui.connectedHeadphoneBanner, settings.headphonesShowInIsland {
                headphoneBannerRow(banner, compact: false)
            }

            HStack(spacing: 12) {
                draggableCover(size: 46)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(model.track.isEmpty ? "Nothing playing" : model.track.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if !model.track.isEmpty && model.track.isExplicit {
                            explicitBadge
                        }
                    }
                    Text(trackSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                    if model.track.isEmpty && MusicAccessModel.shared.music == .denied {
                        Button("Allow Apple Music Access") {
                            MusicMonitor.shared.authorize(.music)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                        .padding(.top, 2)
                    }
                }

                Spacer(minLength: 6)

                momentsPills(compact: true)

                Waveform(active: waveActive, tint: .white.opacity(0.88))
                    .frame(width: 24, height: 15)

                if !notch.hasNotch || settings.islandShape != 0 {
                    Button {
                        settings.islandSizeMode = 1
                        CameraMirrorController.shared.startSession()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.48))
                            .padding(5)
                            .background(Circle().fill(.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }

            if ui.showOutputPicker {
                outputPickerInline
            } else {
                ProgressLine(model: model)

                if settings.islandShowsSliders {
                    inlineVolumeSlider
                }

                HStack {
                    Button {
                        if settings.islandLeftButton == 0 {
                            MusicMonitor.shared.toggleLike()
                        } else {
                            Hardware.shared.refreshOutputDevices()
                            ui.showOutputPicker.toggle()
                        }
                    } label: {
                        Image(systemName: settings.islandLeftButton == 0
                              ? (model.isLiked ? "heart.fill" : "heart")
                              : "airplayaudio")
                            .font(.system(size: 13))
                            .foregroundStyle(settings.islandLeftButton == 0 && model.isLiked ? .pink : .white.opacity(0.65))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    HStack(spacing: 24) {
                        TransportButton(symbol: "backward.fill", size: 15) {
                            MusicMonitor.shared.send(.previous)
                        }
                        Button {
                            MusicMonitor.shared.send(.playPause)
                        } label: {
                            Image(systemName: model.track.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        TransportButton(symbol: "forward.fill", size: 15) {
                            MusicMonitor.shared.send(.next)
                        }
                    }

                    Spacer()

                    Button {
                        Hardware.shared.refreshOutputDevices()
                        Hardware.shared.scanDevices(force: true)
                        ui.showOutputPicker.toggle()
                    } label: {
                        Image(systemName: settings.headphonesStyle == 0 ? "airpodspro" : "hifispeaker")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, isClassicAttached && notch.hasNotch ? 22 : 16)
        .padding(.top, isClassicAttached && notch.hasNotch ? 4 : 10)
        .padding(.bottom, 10)
    }

    private var trackSubtitle: String {
        if model.track.isEmpty {
            return "Play in Music or Spotify"
        }
        if model.track.source == .browser {
            let browserName = model.track.sourceName.isEmpty ? model.track.source.displayName : model.track.sourceName
            return model.track.artist.isEmpty ? browserName : "\(model.track.artist) • \(browserName)"
        }
        return model.track.artist
    }

    private var explicitBadge: some View {
        Text("E")
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 3.5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.white.opacity(0.78)))
    }

    private var inlineVolumeSlider: some View {
        let usesPlayerVolume = musicMonitor.extraState.canControlVolume
        let currentVal = usesPlayerVolume ? (musicMonitor.extraState.playerVolume ?? model.volume) : model.volume
        return HStack(spacing: 8) {
            Image(systemName: currentVal <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.55))
            Slider(
                value: Binding(
                    get: { currentVal },
                    set: { val in
                        if usesPlayerVolume {
                            MusicMonitor.shared.setPlayerVolume(val)
                        } else {
                            model.volume = val
                            Hardware.shared.setVolume(val)
                        }
                    }
                ),
                in: 0...1
            )
            .controlSize(.mini)
            .tint(model.tint)
            Text(usesPlayerVolume ? "Player" : "System")
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
                .frame(width: 36, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func momentsPills(compact: Bool) -> some View {
        HStack(spacing: 4) {
            if settings.islandMomentFocus && hardware.focusActive == true {
                HStack(spacing: 3) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: compact ? 8 : 9))
                    if !compact {
                        Text("Focus")
                            .font(.system(size: 9.5, weight: .medium))
                    }
                }
                .foregroundStyle(Color.purple.opacity(0.95))
                .padding(.horizontal, compact ? 5 : 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.purple.opacity(0.22)))
            }
            if settings.islandMomentCharging && hardware.isCharging {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: compact ? 8 : 9))
                    if let pct = hardware.macBatteryPercent {
                        Text("\(pct)%")
                            .font(.system(size: compact ? 8.5 : 9.5, weight: .semibold, design: .rounded))
                    } else if !compact {
                        Text("Charging")
                            .font(.system(size: 9.5, weight: .medium))
                    }
                }
                .foregroundStyle(Color.green.opacity(0.95))
                .padding(.horizontal, compact ? 5 : 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.green.opacity(0.20)))
            }
        }
    }

    private func headphoneBatterySummary(_ device: HeadphoneDeviceInfo) -> String {
        if device.isAirPods || device.leftBattery != nil || device.rightBattery != nil || device.caseBattery != nil {
            let l = device.leftBattery.map { "\($0)%" } ?? "Unavailable"
            let r = device.rightBattery.map { "\($0)%" } ?? "Unavailable"
            let c = device.caseBattery.map { "\($0)%" } ?? "Unavailable"
            return "L: \(l)  R: \(r)  Case: \(c)"
        }
        let m = device.mainBattery.map { "\($0)%" } ?? "Unavailable"
        return "Battery: \(m)"
    }

    private func headphoneBannerRow(_ device: HeadphoneDeviceInfo, compact: Bool) -> some View {
        let is3D = settings.headphonesStyle == 0
        return HStack(spacing: 8) {
            ZStack {
                if is3D {
                    Circle()
                        .fill(
                            RadialGradient(colors: [model.tint.opacity(0.5), .white.opacity(0.08)],
                                           center: .topLeading, startRadius: 1, endRadius: 16)
                        )
                        .frame(width: compact ? 22 : 26, height: compact ? 22 : 26)
                        .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 0.8))
                }
                Image(systemName: device.isAirPods ? "airpodspro" : "headphones")
                    .font(.system(size: compact ? 11 : 13, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("\(device.name) Connected")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(headphoneBatterySummary(device))
                    .font(.system(size: compact ? 8.5 : 9.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, compact ? 4 : 8)
        .padding(.vertical, compact ? 2 : 5)
        .background(
            Group {
                if !compact {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(is3D ? model.tint.opacity(0.22) : .white.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(.white.opacity(is3D ? 0.24 : 0.10), lineWidth: 0.8)
                        )
                }
            }
        )
    }

    private var outputPickerInline: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if settings.islandShowsDevices {
                    HStack {
                        Text("HEADPHONES & DEVICES")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.4))
                        Spacer()
                        Button("Done") { ui.showOutputPicker = false }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }

                    let connected = hardware.headphoneDevices.filter(\.isConnected)
                    if connected.isEmpty {
                        Text("No Bluetooth headphones connected")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.48))
                    } else {
                        ForEach(connected) { dev in
                            HStack(spacing: 8) {
                                ZStack {
                                    if settings.headphonesStyle == 0 {
                                        Circle()
                                            .fill(RadialGradient(colors: [model.tint.opacity(0.45), .white.opacity(0.06)],
                                                                 center: .topLeading, startRadius: 1, endRadius: 14))
                                            .frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.7))
                                    }
                                    Image(systemName: dev.isAirPods ? "airpodspro" : "headphones")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(dev.name)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                    Text(headphoneBatterySummary(dev))
                                        .font(.system(size: 9).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.55))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Divider().background(.white.opacity(0.1))
                }

                HStack {
                    Text("OUTPUT")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.4))
                    Spacer()
                    if !settings.islandShowsDevices {
                        Button("Done") { ui.showOutputPicker = false }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                ForEach(model.availableOutputs, id: \.self) { output in
                    Button {
                        Hardware.shared.selectOutputDevice(named: output)
                        ui.showOutputPicker = false
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: output.lowercased().contains("airpod") ? "airpodspro" : "laptopcomputer")
                                .font(.system(size: 11))
                            Text(output).font(.system(size: 11.5))
                            Spacer()
                            if model.selectedOutputName == output {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                            }
                        }
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxHeight: 115)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.06)))
    }

    // MARK: Big Open (3-column wide island with notch-safe ear bar)

    private func bigOpen(size: CGSize) -> some View {
        let topBarHeight = max(notch.notchHeight, 32)
        let notchGap = notch.hasNotch ? max(notch.notchWidth + 12, 180) : 120
        return VStack(spacing: 10) {
            // Top ear bar cleanly flanking the physical notch
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "house.fill")
                            .font(.system(size: 8.5))
                        Text("NotchGroove")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(.white.opacity(0.14)))

                    HStack(spacing: 4) {
                        Image(systemName: "music.note")
                            .font(.system(size: 8.5))
                        Text(model.track.isEmpty ? "Music" : model.track.source.displayName)
                            .font(.system(size: 10.5))
                    }
                    .foregroundStyle(.white.opacity(0.62))
                    momentsPills(compact: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: notchGap, height: topBarHeight)

                HStack(spacing: 5) {
                    if settings.islandShowsDevices {
                        Button {
                            Hardware.shared.refreshOutputDevices()
                            Hardware.shared.scanDevices(force: true)
                            ui.showOutputPicker.toggle()
                        } label: {
                            Image(systemName: settings.headphonesStyle == 0 ? "airpodspro" : "hifispeaker")
                                .font(.system(size: 10.5))
                                .foregroundStyle(ui.showOutputPicker ? .white : .white.opacity(0.48))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(ui.showOutputPicker ? .white.opacity(0.18) : .clear))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        settings.islandSizeMode = 0
                        CameraMirrorController.shared.stopSession()
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: topBarHeight)
            .padding(.top, isClassicAttached ? 2 : 6)

            if let banner = ui.connectedHeadphoneBanner, settings.headphonesShowInIsland {
                headphoneBannerRow(banner, compact: false)
            }

            // 3 symmetrically aligned columns: Music | Camera Mirror | Utility Page + Right Vertical Rail
            HStack(alignment: .center, spacing: 14) {
                bigMusicColumn
                    .frame(width: 220)

                cameraMirrorColumn
                    .frame(width: 94)

                HStack(alignment: .center, spacing: 8) {
                    bigRightPage
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 24)
                                .onEnded { value in
                                    guard !ui.showOutputPicker else { return }
                                    let dx = value.translation.width
                                    let dy = value.translation.height
                                    guard abs(dx) > 40, abs(dx) > abs(dy) * 1.2 else { return }
                                    IslandController.shared.stepPage(by: dx < 0 ? 1 : -1)
                                }
                        )

                    if !enabledPages.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(enabledPages, id: \.rawValue) { p in
                                let active = !ui.showOutputPicker && ui.page == p
                                Button {
                                    ui.showOutputPicker = false
                                    ui.page = p
                                } label: {
                                    Image(systemName: p.symbol)
                                        .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                        .foregroundStyle(active ? .white : .white.opacity(0.45))
                                        .frame(width: 24, height: 22)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(active ? Color.accentColor.opacity(0.85) : .clear)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 14)
        }
        .padding(.horizontal, isClassicAttached ? 24 : 18)
    }

    private var bigMusicColumn: some View {
        let waveActive = model.track.isPlaying && !settings.effectiveReduceMotion
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                draggableCover(size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(model.track.isEmpty ? "Nothing playing" : model.track.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if !model.track.isEmpty && model.track.isExplicit {
                            explicitBadge
                        }
                    }
                    Text(trackSubtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            ProgressLine(model: model)
            if settings.islandShowsSliders {
                inlineVolumeSlider
            }
            HStack(spacing: 16) {
                Button {
                    if settings.islandLeftButton == 0 {
                        MusicMonitor.shared.toggleLike()
                    } else {
                        Hardware.shared.refreshOutputDevices()
                        ui.showOutputPicker.toggle()
                    }
                } label: {
                    Image(systemName: settings.islandLeftButton == 0
                          ? (model.isLiked ? "heart.fill" : "heart")
                          : "airplayaudio")
                        .font(.system(size: 11.5))
                        .foregroundStyle(settings.islandLeftButton == 0 && model.isLiked ? .pink : .white.opacity(0.65))
                }
                .buttonStyle(.plain)

                TransportButton(symbol: "backward.fill", size: 12) { MusicMonitor.shared.send(.previous) }
                Button { MusicMonitor.shared.send(.playPause) } label: {
                    Image(systemName: model.track.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                TransportButton(symbol: "forward.fill", size: 12) { MusicMonitor.shared.send(.next) }
                Spacer()
                Waveform(active: waveActive, tint: model.tint)
                    .frame(width: 22, height: 12)
            }
        }
    }

    private var cameraMirrorColumn: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.06))
                if camera.authState == .authorized && camera.hasCamera {
                    if camera.isManuallyPaused {
                        Button {
                            camera.toggleManualPause()
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "video.slash")
                                    .font(.system(size: 16, weight: .light))
                                    .foregroundStyle(.white.opacity(0.45))
                                Text("Camera Off")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(.white.opacity(0.42))
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            camera.toggleManualPause()
                        } label: {
                            CameraMirrorPreviewView(camera: camera)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            camera.startSession()
                        }
                    }
                } else {
                    Button {
                        camera.toggleManualPause()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: camera.hasCamera ? "video" : "video.slash")
                                .font(.system(size: 18, weight: .light))
                                .foregroundStyle(.white.opacity(0.45))
                            Text(camera.authState == .notDetermined && camera.hasCamera ? "Allow Camera" : (camera.authState == .denied ? "Camera Denied" : "No Camera"))
                                .font(.system(size: 8.5))
                                .foregroundStyle(.white.opacity(0.38))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 82, height: 82)
            .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))
        }
    }

    @ViewBuilder
    private var bigRightPage: some View {
        if ui.showOutputPicker {
            outputPickerInline
        } else if enabledPages.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Utility Tabs Hidden")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Enable pages in Settings › Island.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            switch ui.page {
            case .calendar: calendarPage
            case .weather: weatherPage
            case .notes: notesPage
            case .timer: timerPage
            case .tasks: tasksPage
            }
        }
    }

    // MARK: Big Island Pages

    private var calendarPage: some View {
        let cal = Calendar.current
        let today = Date()
        let monthStr = DateFormatter().monthSymbols[cal.component(.month, from: today) - 1].prefix(3)
        let dayEvents = calendar.events(forDayOffset: ui.selectedDayOffset)
        return VStack(alignment: .leading, spacing: 7) {
            Text(String(monthStr))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            HStack(spacing: 0) {
                ForEach(-2...2, id: \.self) { offset in
                    let d = cal.date(byAdding: .day, value: offset, to: today) ?? today
                    let dayNum = cal.component(.day, from: d)
                    let selected = ui.selectedDayOffset == offset
                    Button {
                        ui.selectedDayOffset = offset
                    } label: {
                        Text("\(dayNum)")
                            .font(.system(size: 11, weight: selected ? .bold : .regular))
                            .foregroundStyle(selected ? .black : .white.opacity(0.72))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(selected ? .white : .clear))
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }
            if calendar.authState != .authorized {
                Button("Show my calendar") {
                    calendar.requestAccess()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.accentColor)
            } else if dayEvents.isEmpty {
                Text("Nothing on today")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(dayEvents.prefix(4)) { ev in
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(colorFromHex(ev.colorHex))
                                    .frame(width: 3, height: 14)
                                Text(ev.title)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(ev.timeLabel)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var weatherPage: some View {
        VStack(alignment: .leading, spacing: 5) {
            if model.weather.valid {
                let temps = [model.weather.temp] + model.weather.hours.map(\.temp)
                let hi = Int((temps.max() ?? model.weather.temp).rounded())
                let lo = Int((temps.min() ?? model.weather.temp).rounded())
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: WeatherIcon.symbol(model.weather.code))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(Int(model.weather.temp.rounded()))°")
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                            Text(WeatherIcon.label(model.weather.code))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(1)
                        }
                        Text("↑\(hi)°  ↓\(lo)° · \(model.weather.place)")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 4) {
                    ForEach(model.weather.hours.prefix(6)) { hour in
                        VStack(spacing: 2.5) {
                            Text(Fmt.clock(hour.date).replacingOccurrences(of: ":00", with: ""))
                                .font(.system(size: 8.5))
                                .foregroundStyle(.white.opacity(0.48))
                            Image(systemName: WeatherIcon.symbol(hour.code))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 11))
                            Text("\(Int(hour.temp.rounded()))°")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.80))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                HStack {
                    Spacer()
                    Text("Weather: MET Norway")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.white.opacity(0.34))
                }
            } else {
                Text("Weather")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                let weatherSvc = WeatherService.shared
                if weatherSvc.locationAuthStatus == .notDetermined {
                    Button("Share My Location") {
                        weatherSvc.useCoreLocation()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                } else if weatherSvc.locationAuthStatus == .denied || weatherSvc.locationAuthStatus == .restricted {
                    Button("Allow Location in Settings") {
                        PermissionsManager.shared.openSystemSettings(for: .location)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                } else {
                    Text("Finding the forecast…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notesPage: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Write a note…", text: $model.islandNote, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .lineLimit(5)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
    }

    private var timerPage: some View {
        HStack(alignment: .center, spacing: 10) {
            if model.timerRunning || model.timerRemaining > 0 {
                VStack(spacing: 6) {
                    Text(Fmt.countdown(model.timerRemaining))
                        .font(.system(size: 26, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.accentColor)
                    Button {
                        model.resetTimer()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 4) {
                    timerWheelColumn(value: $model.timerHours, maxVal: 23, unit: "h")
                    Text(":").font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                    timerWheelColumn(value: $model.timerMinutes, maxVal: 59, unit: "m")
                    Text(":").font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                    timerWheelColumn(value: $model.timerSeconds, maxVal: 59, unit: "s")
                }
                .frame(maxWidth: .infinity)
            }

            VStack(spacing: 6) {
                Button("1m") {
                    model.timerHours = 0
                    model.timerMinutes = 1
                    model.timerSeconds = 0
                    model.timerRemaining = 60
                    model.startTimer()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 22)
                .background(Capsule().fill(.white.opacity(0.12)))

                Button("5m") {
                    model.timerHours = 0
                    model.timerMinutes = 5
                    model.timerSeconds = 0
                    model.timerRemaining = 300
                    model.startTimer()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 22)
                .background(Capsule().fill(.white.opacity(0.12)))

                Button {
                    if model.timerRunning { model.pauseTimer() } else { model.startTimer() }
                } label: {
                    Image(systemName: model.timerRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.accentColor))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func timerWheelColumn(value: Binding<Int>, maxVal: Int, unit: String) -> some View {
        let mod = maxVal + 1
        let prev = (value.wrappedValue - 1 + mod) % mod
        let cur = value.wrappedValue
        let next = (value.wrappedValue + 1) % mod
        return VStack(spacing: 2) {
            Button {
                value.wrappedValue = prev
            } label: {
                Text("\(String(format: "%02d", prev))\(unit)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.28))
            }
            .buttonStyle(.plain)

            Text("\(String(format: "%02d", cur))\(unit)")
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.accentColor)
                .padding(.vertical, 2)

            Button {
                value.wrappedValue = next
            } label: {
                Text("\(String(format: "%02d", next))\(unit)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.28))
            }
            .buttonStyle(.plain)
        }
    }

    private var tasksPage: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                TextField("New task", text: $ui.newTaskTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white)
                    .onSubmit {
                        model.addTask(ui.newTaskTitle)
                        ui.newTaskTitle = ""
                    }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08)))

            if model.islandTasks.isEmpty {
                Text("Nothing to do")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.top, 4)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.islandTasks.prefix(5)) { task in
                            HStack(spacing: 6) {
                                Button {
                                    model.toggleTask(task.id)
                                } label: {
                                    Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 11))
                                        .foregroundStyle(task.completed ? .green : .white.opacity(0.5))
                                }
                                .buttonStyle(.plain)
                                Text(task.title)
                                    .font(.system(size: 11))
                                    .strikethrough(task.completed)
                                    .foregroundStyle(task.completed ? .white.opacity(0.35) : .white.opacity(0.9))
                                    .lineLimit(1)
                                Spacer()
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Draggable Cover Out to Desktop (Video 2 00:59–01:08)

    private func draggableCover(size: CGFloat) -> some View {
        Group {
            if settings.islandCoverStyle == 1 {
                SpinningRecord(playing: model.track.isPlaying, art: model.track.artwork,
                               tint: model.tint, diameter: size)
            } else {
                ArtworkView(image: model.track.artwork, tint: model.tint)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(.white.opacity(0.1), lineWidth: 1)
                    )
            }
        }
        .offset(coverDragOffset)
        .scaleEffect(coverDragOffset == .zero ? 1 : 0.86)
        .opacity(coverDragOffset == .zero ? 1 : 0.4)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    coverDragOffset = value.translation
                    let dist = hypot(value.translation.width, value.translation.height)
                    guard dist > 20 else { return }
                    // The art leaves the island and travels with the pointer.
                    CoverDragController.shared.update(image: model.track.artwork,
                                                      at: NSEvent.mouseLocation,
                                                      progress: min(1, dist / 150))
                }
                .onEnded { value in
                    let dist = hypot(value.translation.width, value.translation.height)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                        coverDragOffset = .zero
                    }
                    guard dist > 65 else {
                        CoverDragController.shared.cancel()
                        return
                    }
                    CoverDragController.shared.drop(at: NSEvent.mouseLocation)
                    settings.desktopEnabled = true
                    settings.desktopStyle = 0
                    model.tourDraggedCover = true
                    DesktopController.shared.refresh()
                    IslandController.shared.close()
                }
        )
    }
}

// MARK: - Small parts

struct ArtworkView: View {
    var image: NSImage?
    var tint: Color

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(colors: [Color(white: 0.16), Color(white: 0.09)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))
            }
        }
        .clipped()
    }
}

struct Waveform: View {
    var active: Bool
    var tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.09, paused: !active)) { ctx in
            Canvas { context, size in
                let t = ctx.date.timeIntervalSince1970
                let bars = 4
                let w = size.width / CGFloat(bars * 2 - 1)
                for i in 0..<bars {
                    let s = sin(t * 6 + Double(i) * 1.3)
                    let h = active ? size.height * (0.35 + 0.6 * abs(s)) : size.height * 0.25
                    let rect = CGRect(x: CGFloat(i) * w * 2,
                                      y: (size.height - h) / 2,
                                      width: w, height: h)
                    context.fill(Path(roundedRect: rect, cornerRadius: w / 2),
                                 with: .color(tint.opacity(0.9)))
                }
            }
        }
    }
}

struct TransportButton: View {
    var symbol: String
    var size: CGFloat
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
        }
        .buttonStyle(.plain)
    }
}

struct IdleVinylThumb: View {
    var playing: Bool
    var art: NSImage?
    var tint: Color
    var diameter: CGFloat = 16
    @State private var anchorDate = Date()
    @State private var anchorAngle: Double = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !playing)) { ctx in
            let angle = playing ? (anchorAngle + ctx.date.timeIntervalSince(anchorDate) * 140) : anchorAngle
            disc
                .rotationEffect(.degrees(angle))
        }
        .frame(width: diameter, height: diameter)
        .onChange(of: playing) { _, _ in
            if playing {
                anchorDate = Date()
            } else {
                anchorAngle += Date().timeIntervalSince(anchorDate) * 140
            }
        }
    }

    private var disc: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.22), Color(white: 0.08), .black],
                                     center: .center, startRadius: 1, endRadius: diameter / 2))
            Circle()
                .stroke(.white.opacity(0.22), lineWidth: 0.6)
            ZStack {
                Circle().fill(tint.opacity(0.9))
                if let art {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .clipShape(Circle())
                }
                Circle().fill(.black).frame(width: 2.2, height: 2.2)
            }
            .frame(width: diameter * 0.45, height: diameter * 0.45)
        }
        .drawingGroup()
    }
}

struct ProgressLine: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var clock = PlaybackClockModel.shared

    private var activePosition: Double {
        clock.duration > 0 ? clock.position : model.track.position
    }

    private var activeDuration: Double {
        clock.duration > 0 ? clock.duration : model.track.duration
    }

    private var activeProgress: Double {
        guard activeDuration > 0 else { return model.track.progress }
        return min(max(activePosition / activeDuration, 0), 1)
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule()
                        .fill(.white.opacity(0.85))
                        .frame(width: max(2, geo.size.width * activeProgress))
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                    MusicMonitor.shared.seek(to: value.location.x / max(geo.size.width, 1))
                })
            }
            .frame(height: 3.5)

            HStack {
                Text(Fmt.time(activePosition))
                Spacer()
                Text(activeDuration > 0 ? Fmt.time(activeDuration) : "--:--")
            }
            .font(.system(size: 8.5).monospacedDigit())
            .foregroundStyle(.white.opacity(0.38))
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension IslandController {
    static var sharedSupplement: NotchMetrics {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        return NotchMetrics.measure(screen)
    }
}
