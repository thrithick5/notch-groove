import AppKit
import Combine
import CoreGraphics
import SwiftUI

enum VolumeBrightnessHUDKind: Equatable {
    case volume
    case brightness
}

struct DisplayBrightnessTarget: Identifiable, Equatable {
    let id: CGDirectDisplayID
    var name: String
    var isMain: Bool
    var supportsBrightness: Bool
}

final class VolumeBrightnessHUDState: ObservableObject {
    @Published var kind: VolumeBrightnessHUDKind = .volume
    @Published var volume: Double = 0.5
    @Published var brightness: Double = 0.6
    @Published var selectedDisplayID: CGDirectDisplayID = CGMainDisplayID()
    @Published var displays: [DisplayBrightnessTarget] = []
    @Published var selectedDisplaySupportsBrightness: Bool = true
    @Published var isVisible: Bool = false
    @Published var isHovering: Bool = false
    @Published var isDragging: Bool = false
}

final class VolumeBrightnessHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Edge-positioned floating HUD panels for Volume and Multi-Display Brightness.
/// Slides in smoothly on the right edge of the active display, supports real-time
/// drag-to-adjust and display switching, auto-dismisses after ~1.8s of inactivity,
/// and remains completely non-blocking (`ignoresMouseEvents = true`, ordered out) when hidden.
final class VolumeBrightnessHUDController: NSObject, ObservableObject {
    static let shared = VolumeBrightnessHUDController()

    let state = VolumeBrightnessHUDState()

    private var panel: VolumeBrightnessHUDPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private let dismissDelay: TimeInterval = 1.8

    private let panelWidth: CGFloat = 76
    private let panelHeightCompact: CGFloat = 224
    private let panelHeightMultiDisplay: CGFloat = 264
    private let edgeInset: CGFloat = 14

    private override init() {
        super.init()
    }

    func showVolume(_ level: Double? = nil) {
        let targetLevel = min(max(level ?? Hardware.shared.readVolume(), 0), 1)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.state.kind = .volume
            self.state.volume = targetLevel
            self.presentPanel()
        }
    }

    func showBrightness(_ level: Double? = nil, displayID: CGDirectDisplayID = CGMainDisplayID()) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshDisplays(preferredID: displayID)
            self.state.kind = .brightness
            if let level {
                self.state.brightness = min(max(level, 0), 1)
                self.state.selectedDisplaySupportsBrightness = true
            } else if let current = Hardware.shared.readBrightness(for: self.state.selectedDisplayID) {
                self.state.brightness = current
                self.state.selectedDisplaySupportsBrightness = true
            } else {
                self.state.selectedDisplaySupportsBrightness = false
            }
            self.presentPanel()
        }
    }

    func selectDisplay(_ displayID: CGDirectDisplayID) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.state.selectedDisplayID = displayID
            if let value = Hardware.shared.readBrightness(for: displayID) {
                self.state.brightness = value
                self.state.selectedDisplaySupportsBrightness = true
            } else {
                self.state.selectedDisplaySupportsBrightness = false
            }
            self.scheduleDismiss()
        }
    }

    func setVolumeFromHUD(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        state.volume = clamped
        Hardware.shared.setVolume(clamped)
        scheduleDismiss()
    }

    func setBrightnessFromHUD(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        let ok = Hardware.shared.setBrightness(clamped, for: state.selectedDisplayID)
        state.selectedDisplaySupportsBrightness = ok
        if ok {
            state.brightness = clamped
        }
        scheduleDismiss()
    }

    func setDragging(_ dragging: Bool) {
        state.isDragging = dragging
        if dragging {
            cancelDismiss()
        } else {
            scheduleDismiss()
        }
    }

    func setHovering(_ hovering: Bool) {
        state.isHovering = hovering
        if hovering {
            cancelDismiss()
        } else {
            scheduleDismiss()
        }
    }

    func dismiss(animated: Bool = true) {
        cancelDismiss()
        guard let panel else {
            state.isVisible = false
            return
        }
        state.isVisible = false
        panel.ignoresMouseEvents = true

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, !reduceMotion, panel.isVisible else {
            panel.alphaValue = 0
            panel.orderOut(nil)
            return
        }

        let targetScreen = targetScreenForHUD()
        let offscreenOrigin = hiddenOrigin(for: panel.frame.size, on: targetScreen)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrameOrigin(offscreenOrigin)
        }, completionHandler: { [weak self] in
            guard let self, !self.state.isVisible else { return }
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        })
    }

    // MARK: Private presentation & layout

    private func refreshDisplays(preferredID: CGDirectDisplayID) {
        let all = Hardware.shared.availableDisplays()
        state.displays = all
        if all.contains(where: { $0.id == preferredID }) {
            state.selectedDisplayID = preferredID
        } else if let first = all.first {
            state.selectedDisplayID = first.id
        } else {
            state.selectedDisplayID = CGMainDisplayID()
        }
        if let active = all.first(where: { $0.id == state.selectedDisplayID }) {
            state.selectedDisplaySupportsBrightness = active.supportsBrightness
        }
    }

    private func ensurePanel() -> VolumeBrightnessHUDPanel {
        if let panel { return panel }
        let initialRect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeightCompact)
        let p = VolumeBrightnessHUDPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.alphaValue = 0
        p.contentView = NSHostingView(rootView: VolumeBrightnessHUDView(controller: self, state: state))
        self.panel = p
        return p
    }

    private func currentPanelSize() -> NSSize {
        let showDisplaySelector = state.kind == .brightness && state.displays.count > 1
        let height = showDisplaySelector ? panelHeightMultiDisplay : panelHeightCompact
        return NSSize(width: panelWidth, height: height)
    }

    private func targetScreenForHUD() -> NSScreen {
        if state.kind == .brightness {
            if let matching = NSScreen.screens.first(where: { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == state.selectedDisplayID
            }) {
                return matching
            }
        }
        let mouseLoc = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })
            ?? NSScreen.main
            ?? NSScreen.screens.first!
    }

    private func visibleFrame(size: NSSize, on screen: NSScreen) -> NSRect {
        let vf = screen.visibleFrame
        let x = vf.maxX - size.width - edgeInset
        let y = vf.midY - size.height * 0.5
        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }

    private func hiddenOrigin(for size: NSSize, on screen: NSScreen) -> NSPoint {
        let vf = screen.visibleFrame
        return NSPoint(x: vf.maxX + 18, y: vf.midY - size.height * 0.5)
    }

    private func presentPanel() {
        let p = ensurePanel()
        let screen = targetScreenForHUD()
        let size = currentPanelSize()
        let destFrame = visibleFrame(size: size, on: screen)
        let wasVisible = state.isVisible && p.isVisible

        state.isVisible = true
        p.ignoresMouseEvents = false

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !wasVisible {
            if reduceMotion {
                p.setFrame(destFrame, display: true)
                p.alphaValue = 0
                p.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    p.animator().alphaValue = 1
                }
            } else {
                let startOrigin = hiddenOrigin(for: size, on: screen)
                p.setFrame(NSRect(origin: startOrigin, size: size), display: true)
                p.alphaValue = 0
                p.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    p.animator().setFrame(destFrame, display: true)
                    p.animator().alphaValue = 1
                }
            }
        } else {
            p.setFrame(destFrame, display: true, animate: !reduceMotion)
            p.alphaValue = 1
            p.orderFrontRegardless()
        }

        scheduleDismiss()
    }

    private func cancelDismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
    }

    private func scheduleDismiss() {
        cancelDismiss()
        guard !state.isDragging, !state.isHovering else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.dismiss(animated: true)
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + dismissDelay, execute: item)
    }
}

private struct VolumeBrightnessHUDView: View {
    unowned let controller: VolumeBrightnessHUDController
    @ObservedObject var state: VolumeBrightnessHUDState

    private var activeValue: Double {
        state.kind == .volume ? state.volume : state.brightness
    }

    private var activePercentText: String {
        if state.kind == .brightness && !state.selectedDisplaySupportsBrightness {
            return "N/A"
        }
        return "\(Int((activeValue * 100).rounded()))%"
    }

    private var symbolName: String {
        switch state.kind {
        case .volume:
            if state.volume <= 0.01 { return "speaker.slash.fill" }
            if state.volume < 0.35 { return "speaker.wave.1.fill" }
            if state.volume < 0.7 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .brightness:
            if !state.selectedDisplaySupportsBrightness { return "display.trianglebadge.exclamationmark" }
            return state.brightness < 0.45 ? "sun.min.fill" : "sun.max.fill"
        }
    }

    private var accentColor: Color {
        state.kind == .volume
            ? Color(red: 0.44, green: 0.76, blue: 1.0)
            : Color(red: 1.0, green: 0.80, blue: 0.36)
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(state.kind == .volume ? "VOL" : "BRI")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.5))

            GeometryReader { geo in
                let h = max(geo.size.height, 1)
                let fillFraction = (state.kind == .brightness && !state.selectedDisplaySupportsBrightness) ? 0 : activeValue
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.white.opacity(0.12))

                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.95), .white],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .frame(height: max(0, h * CGFloat(fillFraction)))
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if state.kind == .brightness && !state.selectedDisplaySupportsBrightness {
                                return
                            }
                            controller.setDragging(true)
                            let normalized = 1.0 - Double(value.location.y / h)
                            let clamped = min(max(normalized, 0), 1)
                            if state.kind == .volume {
                                controller.setVolumeFromHUD(clamped)
                            } else {
                                controller.setBrightnessFromHUD(clamped)
                            }
                        }
                        .onEnded { _ in
                            controller.setDragging(false)
                        }
                )
            }
            .frame(width: 28)
            .frame(maxHeight: .infinity)

            VStack(spacing: 3) {
                Image(systemName: symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.kind == .brightness && !state.selectedDisplaySupportsBrightness ? .orange : .white)
                Text(activePercentText)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.82))
            }

            if state.kind == .brightness && state.displays.count > 1 {
                displaySelector
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(white: 0.08).opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(.white.opacity(0.15), lineWidth: 1)
                )
        )
        .onHover { hovering in
            controller.setHovering(hovering)
        }
    }

    private var displaySelector: some View {
        Menu {
            ForEach(state.displays) { display in
                Button {
                    controller.selectDisplay(display.id)
                } label: {
                    HStack {
                        Text(display.name + (display.supportsBrightness ? "" : " (No DDC)"))
                        if display.id == state.selectedDisplayID {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "display")
                    .font(.system(size: 9))
                Text(shortDisplayLabel)
                    .font(.system(size: 9, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.12)))
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: true, vertical: true)
    }

    private var shortDisplayLabel: String {
        guard let active = state.displays.first(where: { $0.id == state.selectedDisplayID }) else {
            return "Display"
        }
        if active.isMain { return "Built-in" }
        let words = active.name.split(separator: " ")
        return words.first.map(String.init) ?? "Ext"
    }
}
