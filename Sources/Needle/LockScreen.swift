import AppKit
import Combine
import SwiftUI

enum ClockStyleName {
    static let all = ["Glass", "Serif", "Mono", "Script", "Neue", "Digits", "Stack"]
}

// MARK: - Clock faces

struct ClockFace: View {
    var style: Int
    var glass: Bool

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMMM"
        return f
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            content(date: ctx.date)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
    }

    @ViewBuilder
    private func content(date: Date) -> some View {
        let f = Self.dayFormatter
        Group {
            switch style {
            case 1:
                VStack(spacing: -6) {
                    Text(Fmt.clock(date))
                        .font(.system(size: 104, weight: .regular, design: .serif))
                    Text(f.string(from: date).uppercased())
                        .font(.system(size: 11, weight: .medium, design: .serif))
                        .tracking(3)
                        .opacity(0.6)
                }
            case 2:
                Text(Fmt.clock(date))
                    .font(.system(size: 92, weight: .medium, design: .monospaced))
                    .tracking(-4)
            case 3:
                Text(Fmt.clock(date))
                    .font(.system(size: 108, weight: .regular, design: .serif))
                    .italic()
            case 4:
                Text(Fmt.clock(date))
                    .font(.system(size: 110, weight: .black, design: .rounded))
                    .tracking(-6)
            case 5:
                Text(Fmt.clock(date))
                    .font(.system(size: 96, weight: .light, design: .rounded))
                    .tracking(10)
            case 6:
                VStack(alignment: .leading, spacing: 0) {
                    Text(f.string(from: date))
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.55)
                    Text(Fmt.clock(date))
                        .font(.system(size: 88, weight: .semibold, design: .rounded))
                }
            default:
                VStack(spacing: -6) {
                    Text(f.string(from: date))
                        .font(.system(size: 13, weight: .medium))
                        .opacity(0.72)
                    Text(Fmt.clock(date))
                        .font(.system(size: 106, weight: .thin, design: .rounded))
                        .tracking(-3)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .environment(\.colorScheme, .dark)
                                .opacity(glass ? 1 : 0)
                        )
                }
            }
        }
    }
}

// MARK: - Overlay

struct LockOverlayView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject var state: LockUIState

    var body: some View {
        GeometryReader { geo in
            ZStack {
                background(size: geo.size)

                if settings.beatGlow && settings.beatGlowOnLockScreen && model.track.isPlaying {
                    BeatGlowView()
                        .allowsHitTesting(false)
                }

                VStack(spacing: 0) {
                    ClockFace(style: settings.clockStyle, glass: settings.clockGlass)
                        .padding(.top, geo.size.height * 0.11)
                        .opacity(state.mode == .lyrics ? 0.35 : 1)

                    Spacer(minLength: 0)

                    switch state.mode {
                    case .cover:
                        VStack(spacing: 16) {
                            BigCover(model: model, size: 256)
                                .contentShape(Rectangle())
                                .onTapGesture { state.mode = .lyrics }
                                .gesture(
                                    DragGesture(minimumDistance: 16)
                                        .onEnded { value in
                                            if value.translation.height > 40 { state.mode = .player }
                                        }
                                )
                            LockMediaPill(model: model, settings: settings,
                                          showsArtwork: false,
                                          onCoverTap: { state.mode = .player })
                        }
                    case .lyrics:
                        ZStack {
                            LockLyrics(model: model, settings: settings, size: geo.size)
                                .contentShape(Rectangle())
                                .onTapGesture { state.mode = .player }
                            LockLyricsAccessories(model: model, settings: settings, state: state)
                        }
                    case .player:
                        LockPlayer(model: model, settings: settings,
                                   onCoverTap: {
                                       state.mode = settings.bigCover ? .cover : .lyrics
                                   },
                                   onExpand: {
                                       state.mode = settings.bigCover ? .cover : .lyrics
                                   })
                    }

                    Spacer(minLength: 0)
                }
                .padding(.bottom, 34)

                VStack {
                    HStack {
                        Spacer()
                        Button {
                            LockScreenController.shared.hide()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Close Preview (Esc)")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            .foregroundStyle(.white.opacity(0.78))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(.ultraThinMaterial).environment(\.colorScheme, .dark))
                            .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 38)
                        .padding(.trailing, 20)
                    }
                    Spacer()
                }
            }
        }
        .ignoresSafeArea()
        .animation(settings.effectiveReduceMotion ? nil : .easeInOut(duration: 0.28), value: state.mode)
        .onTapGesture(count: 2) {
            LockScreenController.shared.hide()
        }
    }

    @ViewBuilder
    private func background(size: CGSize) -> some View {
        if state.mode == .lyrics {
            LyricStageBackdropView(model: model, settings: settings, size: size)
        } else if settings.lockLayoutStyle == 1 {
            // Cover layout: clean dark stage so the centered cover leads
            ZStack {
                Color.black
                RadialGradient(
                    colors: [model.tint.opacity(0.32), .black],
                    center: .center,
                    startRadius: 30,
                    endRadius: max(size.width, size.height) * 0.72
                )
            }
        } else {
            // Mural layout: full-bleed blurred album artwork wash
            let reduced = settings.effectiveReduceMotion
            ZStack {
                Color.black
                if let art = model.track.artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 70)
                        .opacity(0.55)
                }
                LinearGradient(colors: [model.tint.opacity(0.45), .black.opacity(0.85)],
                               startPoint: .top, endPoint: .bottom)
                if settings.liveWallpaperEnabled {
                    LiveWallpaperView(
                        kind: settings.liveWallpaper,
                        playing: model.track.isPlaying && !reduced,
                        tint: model.tint,
                        intensity: reduced ? min(settings.liveWallpaperIntensity, 0.25) : settings.liveWallpaperIntensity,
                        beatSync: reduced ? false : settings.liveWallpaperBeatSync
                    )
                    .opacity(0.35)
                    .blendMode(.overlay)
                }
            }
        }
    }
}

final class LockUIState: ObservableObject {
    enum Mode: Equatable { case player, cover, lyrics }
    @Published var mode: Mode = .player
}

struct LockPlayer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    var onCoverTap: () -> Void
    var onExpand: () -> Void
    @State private var pullDistance: CGFloat = 0

    var body: some View {
        VStack(spacing: 20) {
            if settings.lockLayoutStyle == 1 {
                ArtworkView(image: model.track.artwork, tint: model.tint)
                    .frame(width: 224, height: 224)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 32, y: 16)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onCoverTap()
                    }
                    .gesture(
                        DragGesture(minimumDistance: 16)
                            .onChanged { value in
                                guard settings.bigCover else { return }
                                pullDistance = hypot(value.translation.width, value.translation.height)
                            }
                            .onEnded { value in
                                let dist = hypot(value.translation.width, value.translation.height)
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    pullDistance = 0
                                }
                                if dist > 22 { onExpand() }
                            }
                    )
            } else if settings.lockRecordEnabled {
                LockVinylDisc(model: model)
                    .frame(width: 132, height: 132)
                    .scaleEffect(1 + min(pullDistance, 140) / 1100)
                    .contentShape(Circle())
                    .onTapGesture {
                        onCoverTap()
                    }
                    .gesture(
                        DragGesture(minimumDistance: 16)
                            .onChanged { value in
                                guard settings.bigCover else { return }
                                pullDistance = hypot(value.translation.width, value.translation.height)
                            }
                            .onEnded { value in
                                let dist = hypot(value.translation.width, value.translation.height)
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    pullDistance = 0
                                }
                                if dist > 22 { onExpand() }
                            }
                    )
            }

            LockMediaPill(model: model, settings: settings,
                          showsArtwork: settings.lockLayoutStyle == 0,
                          onCoverTap: {
                              onExpand()
                          })
        }
        .animation(settings.effectiveReduceMotion ? nil : .easeInOut(duration: 0.25), value: model.track.isPlaying)
    }
}

/// The record on the lock screen: black vinyl, grooves and the cover as the
/// label, spinning while the music plays.
struct LockVinylDisc: View {
    @ObservedObject var model: AppModel
    @State private var anchor = Date()
    @State private var baseAngle: Double = 0

    var body: some View {
        let spinPlaying = model.track.isPlaying && !Settings.shared.effectiveReduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !spinPlaying)) { ctx in
            GeometryReader { geo in
                let d = min(geo.size.width, geo.size.height)
                ZStack {
                    staticVinylBody(diameter: d)
                    centerLabel(diameter: d)
                        .rotationEffect(.degrees(angle(at: ctx.date)))
                }
                .frame(width: d, height: d)
                .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: spinPlaying) { _, _ in
            baseAngle = angle(at: Date())
            anchor = Date()
        }
    }

    private func angle(at date: Date) -> Double {
        guard model.track.isPlaying && !Settings.shared.effectiveReduceMotion else { return baseAngle }
        return baseAngle + date.timeIntervalSince(anchor) * 90
    }

    private func staticVinylBody(diameter d: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.13), Color(white: 0.05), .black],
                                     center: .center, startRadius: 2, endRadius: d / 2))
            Circle()
                .fill(AngularGradient(colors: [.clear, .white.opacity(0.1), .clear, .clear,
                                               .white.opacity(0.07), .clear],
                                      center: .center))
            ForEach(0..<11, id: \.self) { i in
                Circle()
                    .stroke(.white.opacity(i % 3 == 0 ? 0.055 : 0.028), lineWidth: 0.7)
                    .padding(CGFloat(i) * d * 0.032 + d * 0.035)
            }
        }
        .drawingGroup()
    }

    private func centerLabel(diameter d: CGFloat) -> some View {
        ZStack {
            Circle().fill(model.tint.opacity(0.85))
            if let art = model.track.artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
            Circle().fill(Color(white: 0.82))
                .frame(width: d * 0.055, height: d * 0.055)
        }
        .frame(width: d * 0.44, height: d * 0.44)
        .clipShape(Circle())
        .drawingGroup()
    }
}

/// The compact glass player that sits under the record.
struct LockMediaPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject private var clock = PlaybackClockModel.shared
    var showsArtwork: Bool
    var onCoverTap: () -> Void
    @State private var showInlineOutputs = false

    private var activePos: Double { clock.duration > 0 ? clock.position : model.track.position }
    private var activeDur: Double { clock.duration > 0 ? clock.duration : model.track.duration }
    private var activeProg: Double { activeDur > 0 ? min(max(activePos / activeDur, 0), 1) : model.track.progress }

    private var remaining: String {
        guard activeDur > 0 else { return "--:--" }
        return "-" + Fmt.time(max(0, activeDur - activePos))
    }

    var body: some View {
        VStack(spacing: 13) {
            HStack(alignment: .center, spacing: 12) {
                if showsArtwork {
                    Button {
                        onCoverTap()
                    } label: {
                        ArtworkView(image: model.track.artwork, tint: model.tint)
                            .frame(width: 46, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(model.track.isEmpty ? "Nothing playing" : model.track.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if !model.track.isEmpty && model.track.isExplicit {
                                    Text("E")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 3)
                                        .padding(.vertical, 0.5)
                                        .background(RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(.white.opacity(0.78)))
                                }
                            }
                            Text(model.track.isEmpty ? "Open Music or Spotify" : model.track.artist)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                        }
                        if !showsArtwork {
                            Spacer(minLength: 4)
                            Waveform(active: model.track.isPlaying && !settings.effectiveReduceMotion, tint: .white.opacity(0.85))
                                .frame(width: 22, height: 14)
                        }
                    }
                    HStack(spacing: 7) {
                        Text(Fmt.time(activePos))
                            .frame(width: 26, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.16))
                                Capsule().fill(.white.opacity(0.9))
                                    .frame(width: max(2, geo.size.width * activeProg))
                            }
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                                MusicMonitor.shared.seek(to: value.location.x / max(geo.size.width, 1))
                            })
                        }
                        .frame(height: 3)
                        Text(remaining)
                            .frame(width: 32, alignment: .trailing)
                    }
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, 1)
                }
            }

            if showInlineOutputs {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("AUDIO OUTPUT")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.42))
                        Spacer()
                        Button("Done") { showInlineOutputs = false }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(model.availableOutputs, id: \.self) { output in
                                Button {
                                    Hardware.shared.selectOutputDevice(named: output)
                                    showInlineOutputs = false
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: output.lowercased().contains("airpod") ? "airpodspro" : "hifispeaker")
                                            .font(.system(size: 10))
                                        Text(output)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                        Spacer()
                                        if model.selectedOutputName == output {
                                            Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold))
                                        }
                                    }
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.vertical, 2)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 96)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)))
            }

            HStack(spacing: 0) {
                if settings.lockLeftButton == 0 {
                    Button { MusicMonitor.shared.toggleLike() } label: {
                        Image(systemName: model.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 12.5))
                            .foregroundStyle(model.isLiked ? Color.pink : .white.opacity(0.68))
                            .frame(width: 24, height: 20)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        Hardware.shared.refreshOutputDevices()
                        showInlineOutputs.toggle()
                    } label: {
                        Image(systemName: "airplayaudio")
                            .font(.system(size: 12.5))
                            .foregroundStyle(showInlineOutputs ? Color.accentColor : .white.opacity(0.68))
                            .frame(width: 24, height: 20)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                HStack(spacing: 26) {
                    TransportButton(symbol: "backward.fill", size: 13) { MusicMonitor.shared.send(.previous) }
                    Button { MusicMonitor.shared.send(.playPause) } label: {
                        Image(systemName: model.track.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 20)
                    }
                    .buttonStyle(.plain)
                    TransportButton(symbol: "forward.fill", size: 13) { MusicMonitor.shared.send(.next) }
                }

                Spacer(minLength: 0)

                if settings.lockLeftButton == 0 {
                    Button {
                        Hardware.shared.refreshOutputDevices()
                        showInlineOutputs.toggle()
                    } label: {
                        Image(systemName: "airplayaudio")
                            .font(.system(size: 12.5))
                            .foregroundStyle(showInlineOutputs ? Color.accentColor : .white.opacity(0.68))
                            .frame(width: 24, height: 20)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { MusicMonitor.shared.toggleLike() } label: {
                        Image(systemName: model.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 12.5))
                            .foregroundStyle(model.isLiked ? Color.pink : .white.opacity(0.68))
                            .frame(width: 24, height: 20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: 304)
        .background(pillBackground)
    }

    private var pillBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return shape
            .fill(settings.lockGlassStyle == 2
                  ? AnyShapeStyle(Color.black.opacity(0.72))
                  : AnyShapeStyle(.ultraThinMaterial))
            .environment(\.colorScheme, .dark)
            .overlay(
                shape.fill(
                    LinearGradient(colors: [model.tint.opacity(0.16), .clear],
                                   startPoint: .topLeading, endPoint: .center)
                )
            )
            .overlay(
                shape.stroke(.white.opacity(settings.lockGlassStyle == 0 ? 0.22 : 0.12), lineWidth: 1)
            )
            .overlay(
                shape.stroke(
                    LinearGradient(colors: [.white.opacity(0.28), .clear],
                                   startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
                .padding(0.5)
            )
            .shadow(color: .black.opacity(0.36), radius: 18, y: 10)
    }
}

struct BigCover: View {
    @ObservedObject var model: AppModel
    var size: CGFloat = 256

    var body: some View {
        ArtworkView(image: model.track.artwork, tint: model.tint)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.42), radius: 24, y: 12)
            .shadow(color: model.tint.opacity(0.24), radius: 28, y: 4)
    }
}

struct LockLyricsAccessories: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject var state: LockUIState
    @State private var shownStyleLabel: String?
    @State private var badgeTask: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            HStack {
                Spacer()
                Button {
                    state.mode = .player
                } label: {
                    ArtworkView(image: model.track.artwork, tint: model.tint)
                        .frame(width: 46, height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(.white.opacity(0.24), lineWidth: 0.8)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
                }
                .buttonStyle(.plain)
            }
            .padding(.trailing, 28)
            .padding(.bottom, 96)

            HStack(spacing: 8) {
                Spacer()
                if let label = shownStyleLabel {
                    Text(label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.ultraThinMaterial).environment(\.colorScheme, .dark))
                        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8))
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
                Button {
                    let next = (settings.lyricStyle + 1) % LyricStyleName.all.count
                    settings.lyricStyle = next
                    shownStyleLabel = LyricStyleName.all[next]
                    badgeTask?.cancel()
                    let work = DispatchWorkItem {
                        withAnimation(.easeOut(duration: 0.25)) { shownStyleLabel = nil }
                    }
                    badgeTask = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
                } label: {
                    Text("Aa")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark))
                        .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
            .padding(.trailing, 24)
            .padding(.bottom, 22)
        }
    }
}

/// Notch-hugging lock indicator shown at the top of the real macOS Lock Screen
/// (`lock.fill` on left wing, animated `Waveform` on right wing).
struct LockNotchStatusPill: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    var notch: NotchMetrics

    var body: some View {
        let waveActive = model.track.isPlaying && !settings.effectiveReduceMotion
        if notch.hasNotch {
            let h = max(notch.notchHeight, 32)
            let w = notch.notchWidth + 96
            HStack {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Waveform(active: waveActive, tint: .white.opacity(0.9))
                    .frame(width: 22, height: 12)
            }
            .padding(.horizontal, 14)
            .frame(width: w, height: h)
            .background(Color.black)
            .clipShape(IslandShape(topRadius: 0, bottomRadius: 11, concaveEars: true, earRadius: 8))
            .overlay(
                IslandShape(topRadius: 0, bottomRadius: 11, concaveEars: true, earRadius: 8)
                    .stroke(.white.opacity(0.14), lineWidth: 0.7)
            )
        } else {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                Waveform(active: waveActive, tint: .white.opacity(0.88))
                    .frame(width: 22, height: 12)
            }
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(.black.opacity(0.86)))
            .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 0.7))
            .padding(.top, 8)
        }
    }
}

/// Full-screen background layer for the real macOS lock screen: Beat Glow, Lock Notch Pill,
/// and synced Lyrics stage when in `.lyrics` mode, completely click-through so `Enter Password`,
/// user avatar, and lock screen clock remain visible and unobstructed.
struct LockBackdropOverlay: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject var state: LockUIState
    var notch: NotchMetrics? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if state.mode == .lyrics {
                    LyricStageBackdropView(model: model, settings: settings, size: geo.size)
                        .opacity(settings.lyricBackground == 1 ? 0.62 : 0.48)
                        .ignoresSafeArea()
                }

                if settings.beatGlow && settings.beatGlowOnLockScreen && model.track.isPlaying {
                    BeatGlowView(notchMetrics: notch)
                        .allowsHitTesting(false)
                }

                if let notch {
                    VStack {
                        LockNotchStatusPill(model: model, settings: settings, notch: notch)
                        Spacer()
                    }
                    .ignoresSafeArea()
                }

                if state.mode == .lyrics {
                    LockLyrics(model: model, settings: settings, size: geo.size)
                        .padding(.top, 12)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Centered interactive card floating over the real macOS lock screen (positioned between
/// the macOS clock and the user avatar / Enter Password prompt, never blocking password entry).
struct LockArtOverlay: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject var state: LockUIState

    var body: some View {
        ZStack {
            switch state.mode {
            case .cover:
                VStack(spacing: 14) {
                    BigCover(model: model, size: 244)
                        .contentShape(Rectangle())
                        .onTapGesture { state.mode = .lyrics }
                        .gesture(
                            DragGesture(minimumDistance: 16)
                                .onEnded { value in
                                    if value.translation.height > 40 { state.mode = .player }
                                }
                        )
                    LockMediaPill(model: model, settings: settings,
                                  showsArtwork: false,
                                  onCoverTap: { state.mode = .player })
                }
            case .lyrics:
                LockLyricsAccessories(model: model, settings: settings, state: state)
            case .player:
                LockPlayer(model: model, settings: settings,
                           onCoverTap: {
                               state.mode = settings.bigCover ? .cover : .lyrics
                           },
                           onExpand: {
                               state.mode = settings.bigCover ? .cover : .lyrics
                           })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(settings.effectiveReduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.84), value: state.mode)
    }
}

struct LockLyrics: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: Settings
    @ObservedObject private var clock = PlaybackClockModel.shared
    @ObservedObject private var lyricsService = LyricsService.shared
    var size: CGSize

    private static let demoLines: [LyricLine] = [
        LyricLine(time: 0, end: 3.5, text: "Turn the lights down low",
                  words: LRC.splitWords("Turn the lights down low", start: 0, end: 3.5)),
        LyricLine(time: 3.5, end: 7.5, text: "Stay until the morning",
                  words: LRC.splitWords("Stay until the morning", start: 3.5, end: 7.5)),
        LyricLine(time: 7.5, end: 11.5, text: "Let the needle find the song",
                  words: LRC.splitWords("Let the needle find the song", start: 7.5, end: 11.5))
    ]

    private func effectiveLines() -> [LyricLine] {
        if !model.lyricLines.isEmpty {
            return model.lyricLines
        }
        if !model.track.isEmpty && !lyricsService.plainLyrics.isEmpty {
            let raw = lyricsService.plainLyrics
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !raw.isEmpty {
                let dur = max(clock.duration > 0 ? clock.duration : model.track.duration, Double(raw.count) * 4.0)
                let step = dur / Double(raw.count)
                return raw.enumerated().map { idx, text in
                    let t = Double(idx) * step
                    let e = Double(idx + 1) * step
                    return LyricLine(time: t, end: e, text: text, words: LRC.splitWords(text, start: t, end: e))
                }
            }
        }
        return Self.demoLines
    }

    var body: some View {
        let theme = makeConfiguredLyricTheme(tint: model.tint, settings: settings)
        let interval = settings.effectiveReduceMotion ? (1.0 / 8.0) : (1.0 / 24.0)
        TimelineView(.animation(minimumInterval: interval)) { ctx in
            let hasLiveLines = !model.lyricLines.isEmpty || (!model.track.isEmpty && !lyricsService.plainLyrics.isEmpty)
            let lines = effectiveLines()
            let livePos = clock.duration > 0 ? clock.position : model.track.position
            let pos = hasLiveLines ? livePos : ctx.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 11.5)
            let idx: Int = {
                var found = 0
                for (i, l) in lines.enumerated() where l.time <= pos { found = i }
                return found
            }()

            VStack(spacing: 10) {
                LyricLineView(style: settings.lyricStyle,
                              lines: lines,
                              index: idx,
                              position: pos,
                              theme: theme,
                              scale: 1.45)
                    .frame(maxWidth: size.width * 0.68, alignment: .center)
                    .rotationEffect(.degrees(theme.rotation))
                    .shadow(color: .black.opacity(theme.onDark ? 0.45 : 0.1), radius: 18)

                if !model.track.isEmpty && model.lyricLines.isEmpty && lyricsService.plainLyrics.isEmpty {
                    Text(model.lyricsLoading ? "Fetching synced lyrics…" : (lyricsService.lyricsError ?? "No synced lyrics for this track"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle((theme.onDark ? Color.white : Color.black).opacity(0.45))
                }
            }
            .frame(height: size.height * 0.5)
        }
        .onAppear {
            if !model.track.isEmpty && model.lyricLines.isEmpty && !model.lyricsLoading && !model.lyricsMissing {
                LyricsService.shared.load(for: model.track)
            }
        }
    }
}

/// Hosting view that delivers mouse clicks immediately without needing window activation,
/// critical for non-activating panels above `loginwindow` on the macOS Lock Screen.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Runtime loader for macOS `SkyLight.framework` unmanaged space symbols so Needle's
/// lock-screen windows join a space above `loginwindow` (`LUIUnmanagedSpace` level 300)
/// while preserving `loginwindow`'s password & Touch ID handling cleanly.
final class SkyLightLockSpace {
    static let shared = SkyLightLockSpace()

    private typealias SLSMainConnectionIDFn = @convention(c) () -> Int32
    private typealias SLSSpaceCreateFn = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SLSSpaceDestroyFn = @convention(c) (Int32, UInt64) -> Int32
    private typealias SLSSpaceSetAbsoluteLevelFn = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SLSSpaceAddWindowsFn = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private typealias SLSShowSpacesFn = @convention(c) (Int32, CFArray) -> Int32
    private typealias SLSHideSpacesFn = @convention(c) (Int32, CFArray) -> Int32

    private var handle: UnsafeMutableRawPointer?
    private var fnMainCID: SLSMainConnectionIDFn?
    private var fnCreate: SLSSpaceCreateFn?
    private var fnDestroy: SLSSpaceDestroyFn?
    private var fnSetLevel: SLSSpaceSetAbsoluteLevelFn?
    private var fnAddWindows: SLSSpaceAddWindowsFn?
    private var fnShowSpaces: SLSShowSpacesFn?
    private var fnHideSpaces: SLSHideSpacesFn?
    private(set) var activeSpaceID: UInt64?

    var isAvailable: Bool {
        fnMainCID != nil && fnCreate != nil && fnDestroy != nil && fnSetLevel != nil && fnAddWindows != nil && fnShowSpaces != nil
    }

    private init() {
        handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        guard let h = handle else { return }
        if let p = dlsym(h, "SLSMainConnectionID") { fnMainCID = unsafeBitCast(p, to: SLSMainConnectionIDFn.self) }
        if let p = dlsym(h, "SLSSpaceCreate") { fnCreate = unsafeBitCast(p, to: SLSSpaceCreateFn.self) }
        if let p = dlsym(h, "SLSSpaceDestroy") { fnDestroy = unsafeBitCast(p, to: SLSSpaceDestroyFn.self) }
        if let p = dlsym(h, "SLSSpaceSetAbsoluteLevel") { fnSetLevel = unsafeBitCast(p, to: SLSSpaceSetAbsoluteLevelFn.self) }
        if let p = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") { fnAddWindows = unsafeBitCast(p, to: SLSSpaceAddWindowsFn.self) }
        if let p = dlsym(h, "SLSShowSpaces") { fnShowSpaces = unsafeBitCast(p, to: SLSShowSpacesFn.self) }
        if let p = dlsym(h, "SLSHideSpaces") { fnHideSpaces = unsafeBitCast(p, to: SLSHideSpacesFn.self) }
    }

    @discardableResult
    func attach(windows: [NSWindow], level: Int32 = 400) -> Bool {
        release()
        guard let cid = fnMainCID?(),
              let create = fnCreate,
              let setLevel = fnSetLevel,
              let addWindows = fnAddWindows,
              let showSpaces = fnShowSpaces else {
            return false
        }
        let numbers = windows.map(\.windowNumber).filter { $0 > 0 }.map { NSNumber(value: $0) }
        guard !numbers.isEmpty else { return false }

        let sid = create(cid, 1, 0)
        guard sid != 0 else { return false }
        let lvlErr = setLevel(cid, sid, level)
        let addErr = addWindows(cid, sid, numbers as CFArray, 7)
        let showErr = showSpaces(cid, [NSNumber(value: sid)] as CFArray)
        if lvlErr == 0 && addErr == 0 && showErr == 0 {
            activeSpaceID = sid
            return true
        }
        _ = fnDestroy?(cid, sid)
        return false
    }

    func reassert() {
        guard let sid = activeSpaceID, let cid = fnMainCID?() else { return }
        _ = fnShowSpaces?(cid, [NSNumber(value: sid)] as CFArray)
    }

    func release() {
        guard let sid = activeSpaceID, let cid = fnMainCID?() else {
            activeSpaceID = nil
            return
        }
        _ = fnHideSpaces?(cid, [NSNumber(value: sid)] as CFArray)
        _ = fnDestroy?(cid, sid)
        activeSpaceID = nil
    }
}

// MARK: - Controller

/// Plain borderless NSWindow (avoiding NSPanel floating-panel deactivation hiding) configured
/// for lock-screen visibility without ever stealing keyboard focus from Enter Password.
final class LockScreenPanel: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class LockScreenController {
    static let shared = LockScreenController()
    private var windows: [NSWindow] = []
    private var cardWindows: [NSWindow] = []
    let state = LockUIState()
    private var shown = false
    private var isPreviewMode = false
    private var bag = Set<AnyCancellable>()
    private var reassertWorkItems: [DispatchWorkItem] = []
    private var keyMonitor: Any?
    private var lockWatchdog: Timer?

    static func isSystemScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? ((dict["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false)
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            guard AppModel.shared.settings.lockOverlayEnabled else { return }
            self?.show()
        }
        center.addObserver(forName: .init("com.apple.shieldWindowRaised"), object: nil, queue: .main) { [weak self] _ in
            guard AppModel.shared.settings.lockOverlayEnabled else { return }
            self?.show()
        }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.hide()
        }
        center.addObserver(forName: .init("com.apple.shieldWindowLowered"), object: nil, queue: .main) { [weak self] _ in
            if !Self.isSystemScreenLocked() {
                self?.hide()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard AppModel.shared.settings.lockOverlayEnabled, Self.isSystemScreenLocked() else { return }
            self?.show()
        }
        wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard AppModel.shared.settings.lockOverlayEnabled, Self.isSystemScreenLocked() else { return }
            self?.show()
        }
        wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            if !Self.isSystemScreenLocked() && self?.isPreviewMode == false {
                self?.hide()
            }
        }

        AppModel.shared.settings.$lockOverlayEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                if !enabled { self?.hide() }
            }
            .store(in: &bag)

        Publishers.CombineLatest(state.$mode, AppModel.shared.settings.$lyricKeepScreenOn)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncKeepAwake()
                if self?.shown == true && self?.isPreviewMode == false {
                    self?.layoutCardWindows()
                }
            }
            .store(in: &bag)

        lockWatchdog?.invalidate()
        lockWatchdog = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            guard let self else { return }
            let locked = Self.isSystemScreenLocked()
            if locked && AppModel.shared.settings.lockOverlayEnabled && !self.shown {
                self.show()
            } else if !locked && self.shown && !self.isPreviewMode {
                self.hide()
            }
        }
        lockWatchdog?.tolerance = 0.25
        if let lockWatchdog { RunLoop.main.add(lockWatchdog, forMode: .common) }

        if AppModel.shared.settings.lockOverlayEnabled && Self.isSystemScreenLocked() {
            show()
        }
    }

    private func syncKeepAwake() {
        let settings = AppModel.shared.settings
        let lyricsVisible = shown && state.mode == .lyrics && settings.lyricKeepScreenOn
        ScreenKeepAwake.shared.setActive(lyricsVisible, consumer: "lockscreen")
    }

    func showOverlayPreview() {
        if shown { hide() } else { showPreview() }
    }

    func initialMode(for settings: Settings) -> LockUIState.Mode {
        settings.lyricsOnLock ? .lyrics : .player
    }

    /// The real lock screen: clear backdrop + Beat Glow (`canBecomeVisibleWithoutLogin = true`),
    /// with the floating Vinyl + Liquid Glass Pill positioned cleanly above the password prompt.
    /// Honors `settings.lyricsOnLock` ("Open When Locked") or transitions `.player -> .cover -> .lyrics` on cover tap.
    func show() {
        guard AppModel.shared.settings.lockOverlayEnabled else { return }
        state.mode = initialMode(for: AppModel.shared.settings)
        Hardware.shared.refreshOutputDevices()
        MusicMonitor.shared.setLockScreenActivity(true)
        present(preview: false)
    }

    /// The in-app preview from the menu: a full stage you can click through.
    func showPreview() {
        state.mode = initialMode(for: AppModel.shared.settings)
        Hardware.shared.refreshOutputDevices()
        MusicMonitor.shared.refresh()
        present(preview: true)
    }

    private func present(preview: Bool) {
        teardown()
        isPreviewMode = preview
        let screens = targetScreens()
        guard !screens.isEmpty else { return }

        let lockBackdropLevel = preview
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) + 1)
            : NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        let lockCardLevel = NSWindow.Level(rawValue: lockBackdropLevel.rawValue + 1)

        var newWindows: [NSWindow] = []
        var newCardWindows: [NSWindow] = []

        for screen in screens {
            let notch = NotchMetrics.measure(screen)
            let w = LockScreenPanel(contentRect: screen.frame,
                                    styleMask: [.borderless],
                                    backing: .buffered, defer: false)
            w.isOpaque = preview
            w.backgroundColor = preview ? .black : .clear
            w.hasShadow = false
            w.level = lockBackdropLevel
            w.canBecomeVisibleWithoutLogin = true
            w.hidesOnDeactivate = false
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            w.ignoresMouseEvents = !preview
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentView = preview
                ? FirstMouseHostingView(rootView: AnyView(
                    LockOverlayView(model: AppModel.shared, settings: AppModel.shared.settings, state: state)))
                : FirstMouseHostingView(rootView: AnyView(
                    LockBackdropOverlay(model: AppModel.shared, settings: AppModel.shared.settings, state: state, notch: notch)))
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            newWindows.append(w)

            if !preview {
                let cardFrame = lockCardFrame(in: screen, mode: state.mode)
                let card = LockScreenPanel(contentRect: cardFrame,
                                           styleMask: [.borderless],
                                           backing: .buffered, defer: false)
                card.isOpaque = false
                card.backgroundColor = .clear
                card.hasShadow = false
                card.level = lockCardLevel
                card.canBecomeVisibleWithoutLogin = true
                card.hidesOnDeactivate = false
                card.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
                card.ignoresMouseEvents = false
                card.appearance = NSAppearance(named: .darkAqua)
                card.isReleasedWhenClosed = false
                card.contentView = FirstMouseHostingView(rootView: AnyView(
                    LockArtOverlay(model: AppModel.shared, settings: AppModel.shared.settings, state: state)))
                card.setFrame(cardFrame, display: true)
                card.order(.above, relativeTo: w.windowNumber)
                card.orderFrontRegardless()
                newCardWindows.append(card)
            }
        }

        windows = newWindows
        cardWindows = newCardWindows
        shown = true
        syncKeepAwake()

        if preview {
            installPreviewKeyMonitor()
        } else {
            _ = SkyLightLockSpace.shared.attach(windows: newWindows + newCardWindows, level: 400)
            scheduleLockReassertions()
        }
    }

    private func installPreviewKeyMonitor() {
        removePreviewKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.hide()
                return nil
            }
            return event
        }
    }

    private func removePreviewKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    func lockCardFrame(in screen: NSScreen, mode: LockUIState.Mode) -> NSRect {
        let f = screen.frame
        switch mode {
        case .cover:
            let w: CGFloat = 400
            let h: CGFloat = 450
            let bottomY = max(f.minY + f.height * 0.21, f.minY + 195)
            return NSRect(x: (f.midX - w / 2).rounded(), y: bottomY.rounded(), width: w, height: h)
        case .lyrics:
            let w: CGFloat = 150
            let h: CGFloat = min(f.height * 0.38, 320)
            return NSRect(x: f.maxX - w, y: f.minY, width: w, height: h)
        case .player:
            let w: CGFloat = 400
            let h: CGFloat = 430
            let bottomY = max(f.minY + f.height * 0.21, f.minY + 195)
            return NSRect(x: (f.midX - w / 2).rounded(), y: bottomY.rounded(), width: w, height: h)
        }
    }

    private func layoutCardWindows() {
        let screens = targetScreens()
        for (idx, card) in cardWindows.enumerated() where screens.indices.contains(idx) {
            let targetFrame = lockCardFrame(in: screens[idx], mode: state.mode)
            card.setFrame(targetFrame, display: true)
            if windows.indices.contains(idx) {
                card.order(.above, relativeTo: windows[idx].windowNumber)
            }
            card.orderFrontRegardless()
        }
        SkyLightLockSpace.shared.reassert()
    }

    private func scheduleLockReassertions() {
        cancelReassertions()
        for delay in [0.15, 0.5, 1.2, 2.5] {
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.shown, !self.isPreviewMode else { return }
                SkyLightLockSpace.shared.reassert()
                self.windows.forEach { $0.orderFrontRegardless() }
                for (idx, card) in self.cardWindows.enumerated() {
                    if self.windows.indices.contains(idx) {
                        card.order(.above, relativeTo: self.windows[idx].windowNumber)
                    }
                    card.orderFrontRegardless()
                }
            }
            reassertWorkItems.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func cancelReassertions() {
        reassertWorkItems.forEach { $0.cancel() }
        reassertWorkItems.removeAll()
    }

    private func teardown() {
        removePreviewKeyMonitor()
        cancelReassertions()
        SkyLightLockSpace.shared.release()
        windows.forEach { $0.orderOut(nil); $0.close() }
        windows = []
        cardWindows.forEach { $0.orderOut(nil); $0.close() }
        cardWindows = []
    }

    private func targetScreens() -> [NSScreen] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return [] }
        if AppModel.shared.settings.showOnAllDisplays {
            return screens
        }
        let idx = min(max(AppModel.shared.settings.desktopDisplay, 0), screens.count - 1)
        return [screens[idx]]
    }

    func hide() {
        teardown()
        MusicMonitor.shared.setLockScreenActivity(false)
        shown = false
        isPreviewMode = false
        syncKeepAwake()
    }

    func stop() { hide() }
}
