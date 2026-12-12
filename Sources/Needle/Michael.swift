import AppKit
import ApplicationServices
import AVFoundation
import Combine
import SwiftUI

enum KeySoundName {
    static let all = ["Office", "Retro", "Off"]
}

enum MichaelStyleName {
    static let all = ["Keycap", "Retro", "Minimal"]
}

/// Michael: counts typing speed (WPM) and plays synthesized mechanical key sounds.
/// Privacy: never inspects, logs, or stores keycodes or typed characters — only
/// counts non-repeat `keyDown` events in memory over a 10-second sliding window.
final class Michael: ObservableObject {
    static let shared = Michael()

    private var window: NSPanel?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var bag = Set<AnyCancellable>()
    private var keystrokeTimes: [Date] = []
    private var permissionCheckTick = 0

    @Published var wpm: Int = 0
    @Published var lastKey: Date = Date.distantPast
    @Published var permissionGranted: Bool = false

    private let sounds: KeySounds?
    private var ticker: Timer?

    var isTapInstalled: Bool { eventTap != nil }

    init(enableAudio: Bool = true) {
        self.sounds = enableAudio ? KeySounds() : nil
        self.permissionGranted = Self.checkPermissions()
    }

    deinit {
        removeTap()
        ticker?.invalidate()
    }

    func start() {
        sounds?.style = Settings.shared.keySound
        sounds?.volume = Float(Settings.shared.keyVolume)
        refreshPermissionStatus()

        Publishers.CombineLatest(Settings.shared.$michaelEnabled, Settings.shared.$keyboardSoundsEnabled)
            .receive(on: RunLoop.main)
            .sink { [weak self] michaelOn, soundsOn in
                self?.syncState(michaelEnabled: michaelOn, keyboardSoundsEnabled: soundsOn)
            }
            .store(in: &bag)

        Settings.shared.$keySound
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] style in
                self?.sounds?.style = style
                if style != 2, Settings.shared.keyboardSoundsEnabled {
                    self?.sounds?.play()
                }
            }
            .store(in: &bag)

        Settings.shared.$keyVolume
            .receive(on: RunLoop.main)
            .sink { [weak self] v in
                self?.sounds?.volume = Float(min(max(v, 0), 1))
            }
            .store(in: &bag)

        Settings.shared.$michaelStyle
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] style in
                self?.resizeWindow(forStyle: style)
            }
            .store(in: &bag)

        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.recomputeWPM()
            self.permissionCheckTick += 1
            if self.permissionCheckTick % 4 == 0 {
                let needsTap = Settings.shared.michaelEnabled || Settings.shared.keyboardSoundsEnabled
                if needsTap && self.eventTap == nil {
                    self.refreshPermissionStatus()
                    if self.permissionGranted {
                        self.installTap()
                    }
                }
            }
        }
        if let ticker { RunLoop.main.add(ticker, forMode: .common) }
    }

    @discardableResult
    func refreshPermissionStatus() -> Bool {
        let granted = Self.checkPermissions() || eventTap != nil
        if permissionGranted != granted {
            permissionGranted = granted
        }
        return granted
    }

    private static func checkPermissions() -> Bool {
        AXIsProcessTrusted() || CGPreflightListenEventAccess()
    }

    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if !CGPreflightListenEventAccess() {
            CGRequestListenEventAccess()
        }
        refreshPermissionStatus()
        if Settings.shared.michaelEnabled || Settings.shared.keyboardSoundsEnabled {
            installTap()
        }
    }

    func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func syncState(michaelEnabled: Bool, keyboardSoundsEnabled: Bool) {
        let needsTap = michaelEnabled || keyboardSoundsEnabled
        if needsTap {
            refreshPermissionStatus()
            installTap()
        } else {
            removeTap()
        }

        if michaelEnabled {
            showWindow()
        } else {
            window?.orderOut(nil)
        }
    }

    func registerKeystroke() {
        let now = Date()
        keystrokeTimes.append(now)
        lastKey = now
        if Settings.shared.keyboardSoundsEnabled && Settings.shared.keySound != 2 {
            sounds?.style = Settings.shared.keySound
            sounds?.volume = Float(min(max(Settings.shared.keyVolume, 0), 1))
            sounds?.play()
        }
        recomputeWPM()
    }

    private func recomputeWPM() {
        let cutoff = Date().addingTimeInterval(-10)
        keystrokeTimes.removeAll { $0 < cutoff }
        // Five keystrokes make a word; the window is ten seconds.
        let nextWPM = Int(Double(keystrokeTimes.count) / 5.0 * 6.0)
        if wpm != nextWPM {
            wpm = nextWPM
        }
    }

    private func installTap() {
        guard eventTap == nil else { return }
        let mask = (1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let michael = Unmanaged<Michael>.fromOpaque(refcon).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = michael.eventTap,
                   Settings.shared.michaelEnabled || Settings.shared.keyboardSoundsEnabled {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            guard type == .keyDown else { return Unmanaged.passUnretained(event) }
            // Never inspect keycodes or characters — only count non-repeat keyDown events.
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if !isRepeat {
                DispatchQueue.main.async { michael.registerKeystroke() }
            }
            return Unmanaged.passUnretained(event)
        }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                          place: .headInsertEventTap,
                                          options: .listenOnly,
                                          eventsOfInterest: CGEventMask(mask),
                                          callback: callback,
                                          userInfo: refcon) else {
            permissionGranted = false
            NSLog("Needle: Michael needs Accessibility or Input Monitoring permission to hear keystrokes")
            return
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        permissionGranted = true
    }

    private func removeTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func panelSize(forStyle style: Int) -> NSSize {
        switch style {
        case 2: return NSSize(width: 196, height: 64)
        case 1: return NSSize(width: 242, height: 170)
        default: return NSSize(width: 236, height: 164)
        }
    }

    private func resizeWindow(forStyle style: Int) {
        guard let window else { return }
        let target = panelSize(forStyle: style)
        var frame = window.frame
        let dy = target.height - frame.height
        frame.size = target
        frame.origin.y -= dy
        window.setFrame(frame, display: true, animate: true)
    }

    private func showWindow() {
        let size = panelSize(forStyle: Settings.shared.michaelStyle)
        if window == nil {
            let w = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
            w.isMovableByWindowBackground = true
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: MichaelView())
            if let screen = NSScreen.main {
                w.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - size.width - 20,
                                         y: screen.visibleFrame.minY + 24))
            }
            window = w
        } else {
            resizeWindow(forStyle: Settings.shared.michaelStyle)
        }
        window?.orderFrontRegardless()
    }
}

struct MichaelView: View {
    @ObservedObject var michael = Michael.shared
    @ObservedObject var settings = Settings.shared
    @State private var typed = ""
    @State private var bounce: CGFloat = 0

    var body: some View {
        Group {
            switch settings.michaelStyle {
            case 2:
                minimalBody
            case 1:
                retroBody
            default:
                keycapBody
            }
        }
        .onChange(of: michael.lastKey) { _, _ in
            triggerBounce()
        }
    }

    private var keycapBody: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                KeycapFace(bounce: bounce)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(michael.wpm)")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text("words a minute")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)

            if !michael.permissionGranted {
                permissionBanner
            } else {
                testField
            }

            soundProfileRow
        }
        .padding(.top, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(0.1), lineWidth: 1))
        )
    }

    private var retroBody: some View {
        let phosphor = Color(red: 0.45, green: 0.98, blue: 0.56)
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(white: 0.14))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(phosphor.opacity(0.45), lineWidth: 1))
                    Text(bounce > 0.2 ? "▼" : "⌨")
                        .font(.system(size: 18, design: .monospaced))
                        .foregroundStyle(phosphor)
                }
                .frame(width: 42, height: 42)
                .scaleEffect(1 - bounce * 0.08)

                VStack(alignment: .leading, spacing: 1) {
                    Text(String(format: "%03d WPM", michael.wpm))
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundStyle(phosphor)
                        .contentTransition(.numericText())
                    Text(KeySoundName.all.indices.contains(settings.keySound) ? "PROFILE: \(KeySoundName.all[settings.keySound].uppercased())" : "READY")
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(phosphor.opacity(0.65))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)

            if !michael.permissionGranted {
                permissionBanner
            } else {
                testField
            }

            soundProfileRow
        }
        .padding(.top, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(red: 0.06, green: 0.08, blue: 0.07).opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(phosphor.opacity(0.28), lineWidth: 1.5))
        )
    }

    private var minimalBody: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(bounce > 0.15 ? Color.green : Color.white.opacity(0.45))
                .frame(width: 8, height: 8)
                .scaleEffect(1 + bounce * 0.35)

            Text("\(michael.wpm) WPM")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())

            Spacer(minLength: 0)

            Button {
                settings.keySound = (settings.keySound + 1) % 3
            } label: {
                Text(KeySoundName.all.indices.contains(settings.keySound) ? KeySoundName.all[settings.keySound] : "Off")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
        )
    }

    private var testField: some View {
        TextField("Type here to hear the keys", text: $typed)
            .textFieldStyle(.plain)
            .font(.system(size: 10))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08)))
            .onChange(of: typed) { _, _ in
                if !michael.isTapInstalled {
                    Michael.shared.registerKeystroke()
                }
            }
            .padding(.horizontal, 12)
    }

    private var permissionBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            Text("Needs Accessibility")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            Spacer(minLength: 0)
            Button("Allow") {
                Michael.shared.requestPermission()
            }
            .buttonStyle(.plain)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(.white))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.15)))
        .padding(.horizontal, 12)
    }

    private var soundProfileRow: some View {
        HStack(spacing: 6) {
            ForEach(Array(KeySoundName.all.enumerated()), id: \.offset) { pair in
                Button {
                    settings.keySound = pair.offset
                } label: {
                    Text(pair.element)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(settings.keySound == pair.offset ? .black : .white.opacity(0.6))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(settings.keySound == pair.offset ? .white : .white.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func triggerBounce() {
        withAnimation(.spring(response: 0.16, dampingFraction: 0.5)) { bounce = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { bounce = 0 }
        }
    }
}

struct KeycapFace: View {
    var bounce: CGFloat

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.16)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(
                        RoundedRectangle(cornerRadius: s * 0.26, style: .continuous)
                            .stroke(.white.opacity(0.18), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 5, y: 3)
                VStack(spacing: s * 0.1) {
                    HStack(spacing: s * 0.16) {
                        Circle().fill(.white.opacity(0.9)).frame(width: s * 0.10, height: s * 0.10)
                        Circle().fill(.white.opacity(0.9)).frame(width: s * 0.10, height: s * 0.10)
                    }
                    Smile()
                        .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: s * 0.045, lineCap: .round))
                        .frame(width: s * 0.32, height: s * 0.14)
                }
            }
            .scaleEffect(1 - bounce * 0.06)
        }
    }
}

struct Smile: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.midX, y: rect.maxY * 1.9))
        return p
    }
}

// MARK: - Sound

final class KeySounds {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffers: [Int: AVAudioPCMBuffer] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var started = false

    var style: Int = 0
    var volume: Float = 0.7 {
        didSet {
            engine.mainMixerNode.outputVolume = min(max(volume, 0), 1)
        }
    }

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = volume
        start()
        buffers[0] = makeBuffer(kind: 0)
        buffers[1] = makeBuffer(kind: 1)
    }

    private func start() {
        guard !started else { return }
        do {
            try engine.start()
            player.play()
            started = true
        } catch {
            NSLog("Needle: key sounds could not start — \(error.localizedDescription)")
        }
    }

    func play() {
        guard style != 2 else { return }
        engine.mainMixerNode.outputVolume = min(max(volume, 0), 1)
        if !engine.isRunning { start() }
        guard let buffer = buffers[style] else { return }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    private func makeBuffer(kind: Int) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let duration = kind == 0 ? 0.075 : 0.05
        let frames = AVAudioFrameCount(rate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        var noiseState: UInt32 = 0x12345678
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            noiseState = noiseState &* 1664525 &+ 1013904223
            let noise = (Double(noiseState >> 9) / Double(1 << 23)) - 1
            let sample: Double
            if kind == 0 {
                // Office: a soft, low thock.
                let env = exp(-t * 46)
                sample = (noise * 0.35 + sin(2 * .pi * 180 * t) * 0.5) * env
            } else {
                // Retro: a sharp, bright click.
                let env = exp(-t * 90)
                sample = (noise * 0.75 + sin(2 * .pi * 720 * t) * 0.25) * env
            }
            channel[i] = Float(sample * 0.55)
        }
        return buffer
    }
}
