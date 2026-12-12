import AppKit
import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case connectMusic = 1
    case permissions = 2
    case pointAtNotch = 3
    case clickIsland = 4
    case dragCoverOut = 5
    case andTheresMore = 6
}

/// Needle 2 onboarding & interactive notch tour.
final class SetupWindowController: NSObject, NSWindowDelegate {
    static let shared = SetupWindowController()
    private var window: NSWindow?
    private(set) var isWindowVisible = false

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 390, height: 520),
                             styleMask: [.titled, .closable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Welcome to NotchGroove"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            w.backgroundColor = .clear
            w.isOpaque = false
            w.center()
            w.contentView = NSHostingView(rootView: SetupView { [weak self] in self?.finish() })
            w.delegate = self
            window = w
        }
        PermissionsManager.shared.refreshAll()
        isWindowVisible = true
        DockVisibility.update()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: "needle.setupDone")
        SettingsWindowController.shared.show(tab: 0)
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        isWindowVisible = false
        UserDefaults.standard.set(true, forKey: "needle.setupDone")
        DispatchQueue.main.async {
            DockVisibility.update()
        }
    }
}

struct SetupView: View {
    var onFinish: () -> Void
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var access = MusicAccessModel.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @State private var step: OnboardingStep = .welcome

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 26)
                .padding(.top, 26)

            // Page indicator dots
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.rawValue) { s in
                    Circle()
                        .fill(s == step ? Color.white : Color.white.opacity(0.22))
                        .frame(width: s == step ? 6 : 5, height: s == step ? 6 : 5)
                }
            }
            .padding(.bottom, 18)
        }
        .frame(width: 390, height: 520)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(white: 0.08).opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(.white.opacity(0.12), lineWidth: 1)
                )
        )
        .preferredColorScheme(.dark)
        .onChange(of: model.tourHoveredNotch) { _, ok in
            if ok && step == .pointAtNotch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    if step == .pointAtNotch { step = .clickIsland }
                }
            }
        }
        .onChange(of: model.tourClickedIsland) { _, ok in
            if ok && step == .clickIsland {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    if step == .clickIsland { step = .dragCoverOut }
                }
            }
        }
        .onChange(of: model.tourDraggedCover) { _, ok in
            if ok && step == .dragCoverOut {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if step == .dragCoverOut { step = .andTheresMore }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: welcomeView
        case .connectMusic: connectMusicView
        case .permissions: permissionsView
        case .pointAtNotch:
            tourCard(
                symbol: "cursorarrow.motionlines",
                done: model.tourHoveredNotch,
                title: "Point at the Notch",
                subtitle: "Move the pointer up to the island around your notch. It peeks open.",
                skipTitle: "Skip Step",
                onSkip: { step = .clickIsland }
            )
        case .clickIsland:
            tourCard(
                symbol: "hand.tap",
                done: model.tourClickedIsland,
                title: "Click the Island",
                subtitle: "Click it, and it opens into a mini player.",
                skipTitle: "Skip Step",
                onSkip: { step = .dragCoverOut }
            )
        case .dragCoverOut:
            tourCard(
                symbol: "arrow.down.right.square",
                done: model.tourDraggedCover,
                title: "Drag the Cover Out",
                subtitle: "Pull the cover out of the open island and drop it on your desktop.",
                skipTitle: "Skip",
                onSkip: { step = .andTheresMore }
            )
        case .andTheresMore: andTheresMoreView
        }
    }

    // MARK: Step 0 — Welcome

    private var welcomeView: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 8)
            SpinningRecord(playing: true, art: model.track.artwork, tint: model.tint, diameter: 112)
            Spacer(minLength: 4)
            Text("Welcome to NotchGroove")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
            Text("Your music, around the notch. Let's set it up and try it. It takes a minute.")
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            primaryButton("Get Started") { step = .connectMusic }
            Button("Skip the Tour") { onFinish() }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.45))
                .padding(.bottom, 8)
        }
    }

    // MARK: Step 1 — Connect Your Music

    private var connectMusicView: some View {
        VStack(spacing: 14) {
            iconBadge("music.note")
            Text("Choose Your Music App")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
            Text("Pick whether you use Apple Music, Spotify, or both. NotchGroove stays connected automatically whenever you reopen the app.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)

            Picker("Player", selection: $settings.musicApp) {
                Text("Apple Music").tag(1)
                Text("Spotify").tag(2)
                Text("Both").tag(0)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(spacing: 8) {
                if settings.musicApp == 1 || settings.musicApp == 0 {
                    PlayerAccessRow(source: .music)
                }
                if settings.musicApp == 0 {
                    Divider().opacity(0.1)
                }
                if settings.musicApp == 2 || settings.musicApp == 0 {
                    PlayerAccessRow(source: .spotify)
                }
                Divider().opacity(0.1)
                HStack {
                    Image(systemName: "arrow.up.right.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.65))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Open at Login").font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                        Text("So the island is always there.").font(.system(size: 10)).foregroundStyle(.white.opacity(0.42))
                    }
                    Spacer()
                    Toggle("", isOn: $settings.launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.05)))
            .onAppear {
                MusicMonitor.shared.probeAutomationConnections()
            }

            Spacer(minLength: 0)
            primaryButton("Continue") {
                permissions.refreshAll()
                step = .permissions
            }
            .padding(.bottom, 10)
        }
    }

    // MARK: Step 2 — Allow Needle

    private let onboardingPermissions: [NeedlePermissionKind] = [
        .automation,
        .location,
        .screenCapture,
        .calendar,
        .camera
    ]

    private var permissionsView: some View {
        VStack(spacing: 12) {
            iconBadge("lock.shield")
            Text("Allow NotchGroove")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
            Text("A few optional permissions. Every one powers a feature — skip any you don't need.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                ForEach(onboardingPermissions) { kind in
                    permissionRow(kind)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.05)))

            Spacer(minLength: 0)
            primaryButton("Continue") {
                model.tourHoveredNotch = false
                model.tourClickedIsland = false
                model.tourDraggedCover = false
                step = .pointAtNotch
            }
            .padding(.bottom, 10)
        }
    }

    private func permissionRow(_ kind: NeedlePermissionKind) -> some View {
        let state = permissions.state(for: kind)
        return HStack(spacing: 10) {
            Image(systemName: kind.systemImage)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                Text(kind.subtitle).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
            }
            Spacer(minLength: 6)
            switch state {
            case .granted:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.green)
                    Text("Allowed")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.green)
                }
            case .denied, .restricted:
                Button("Settings") {
                    permissions.openSystemSettings(for: kind)
                }
                .buttonStyle(.link)
                .font(.system(size: 10.5))
            case .unavailable:
                Text("Unavailable")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.4))
            case .notDetermined:
                Button("Allow") {
                    permissions.request(kind)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(.white))
            }
        }
    }

    // MARK: Interactive Tour Cards (Steps 3, 4, 5)

    private func tourCard(symbol: String, done: Bool, title: String, subtitle: String, skipTitle: String, onSkip: @escaping () -> Void) -> some View {
        VStack(spacing: 16) {
            Spacer()
            ZStack {
                Circle()
                    .fill(done ? Color.green.opacity(0.22) : Color.white.opacity(0.08))
                    .frame(width: 64, height: 64)
                Image(systemName: done ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(done ? .green : .white)
            }
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(skipTitle, action: onSkip)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(Capsule().stroke(.white.opacity(0.22), lineWidth: 1))
                .padding(.top, 6)
            Spacer()
        }
    }

    // MARK: Step 6 — And There's More

    private var andTheresMoreView: some View {
        VStack(spacing: 12) {
            Text("And There's More")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
            Text("Turn on what you like now, or later in Settings.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                featureToggleRow("lock.rectangle", "Lock Screen", "Control Apple Music or Spotify right from your lock screen.", $settings.lockOverlayEnabled)
                featureToggleRow("sparkles", "Beat Glow", "Your screen edges glow to live music.", $settings.beatGlow)
                featureToggleRow("book.closed", "Listening Diary", "Keep a private local log on this Mac.", $settings.diaryEnabled)
                HStack(spacing: 10) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Local Weather").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        Text("Use your current location for accurate 6-hour forecasts.")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                    Spacer()
                    Button("Set Location") { WeatherService.shared.useCoreLocation() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.white))
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.05)))

            Spacer(minLength: 0)
            primaryButton("Continue") { onFinish() }
                .padding(.bottom, 10)
        }
    }

    private func featureToggleRow(_ icon: String, _ title: String, _ detail: String, _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.42))
            }
            Spacer()
            Toggle("", isOn: binding).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }

    private func iconBadge(_ symbol: String) -> some View {
        ZStack {
            Circle().fill(.white.opacity(0.08)).frame(width: 44, height: 44)
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Capsule().fill(.white))
    }
}

/// One player and whether macOS is letting Needle talk to it.
struct PlayerAccessRow: View {
    var source: MusicSource
    @ObservedObject private var access = MusicAccessModel.shared
    @Environment(\.colorScheme) private var colorScheme

    private var name: String { source == .spotify ? "Spotify" : "Apple Music" }
    private var state: PlayerAccess { access.value(for: source) }
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: source == .spotify ? "dot.radiowaves.left.and.right" : "music.note")
                .font(.system(size: 13))
                .foregroundStyle(isDark ? Color.white.opacity(0.75) : Color.black.opacity(0.7))
                .frame(width: 20)
            Text(name)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isDark ? Color.white : Color.black.opacity(0.88))
            Spacer(minLength: 8)
            switch state {
            case .granted:
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.green)
                    Text("Connected")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.green)
                }
            case .denied:
                Button("Open Settings") { MusicMonitor.shared.openAutomationSettings() }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
            case .missing:
                Text("Not installed")
                    .font(.system(size: 10.5))
                    .foregroundStyle(isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.45))
            case .unknown:
                Button("Allow") { MusicMonitor.shared.authorize(source) }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isDark ? Color.black : Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(isDark ? Color.white : Color.black.opacity(0.85)))
            }
        }
        .padding(.vertical, 2)
        .onAppear {
            if state == .unknown {
                MusicMonitor.shared.probeAutomationConnections()
            }
        }
    }
}
