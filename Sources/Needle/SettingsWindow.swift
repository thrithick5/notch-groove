import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Window & Navigation State

final class SettingsUI: ObservableObject {
    @Published var tab = 0
    @Published var searchQuery = ""
    static let shared = SettingsUI()
}

enum DockVisibility {
    static func update() {
        let showDock = SettingsWindowController.shared.isWindowVisible || SetupWindowController.shared.isWindowVisible
        let desired: NSApplication.ActivationPolicy = showDock ? .regular : .accessory
        if NSApp.activationPolicy() != desired {
            NSApp.setActivationPolicy(desired)
        }
    }
}

final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private let ui = SettingsUI.shared
    private var bag = Set<AnyCancellable>()
    private(set) var isWindowVisible = false

    private override init() {
        super.init()
        Settings.shared.$appearanceMode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in
                self?.applyAppearance(mode)
            }
            .store(in: &bag)
    }

    func show(tab: Int = 0) {
        ui.tab = tab
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 880, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            w.title = "NotchGroove"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 760, height: 560)
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            w.center()
            w.contentView = NSHostingView(rootView: PreferencesView(ui: ui))
            w.delegate = self
            window = w
        }
        isWindowVisible = true
        DockVisibility.update()
        applyAppearance(Settings.shared.appearanceMode)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        isWindowVisible = false
        DispatchQueue.main.async {
            DockVisibility.update()
        }
    }

    func applyAppearance(_ mode: Int) {
        switch mode {
        case 0:
            window?.appearance = NSAppearance(named: .darkAqua)
        case 1:
            window?.appearance = NSAppearance(named: .aqua)
        default:
            window?.appearance = nil
        }
    }
}

// MARK: - Adaptive Palette

struct SettingsPalette {
    let isDark: Bool

    init(colorScheme: ColorScheme) {
        self.isDark = (colorScheme == .dark)
    }

    var windowBackground: Color {
        isDark ? Color(white: 0.085) : Color(nsColor: .windowBackgroundColor)
    }

    var sidebarBackground: Color {
        isDark ? Color(white: 0.055) : Color.black.opacity(0.035)
    }

    var primaryText: Color {
        isDark ? .white : Color(white: 0.1)
    }

    var secondaryText: Color {
        isDark ? .white.opacity(0.58) : Color(white: 0.36)
    }

    var mutedText: Color {
        isDark ? .white.opacity(0.4) : Color(white: 0.48)
    }

    var cardBackground: Color {
        isDark ? .white.opacity(0.055) : .white.opacity(0.75)
    }

    var cardBorder: Color {
        isDark ? .white.opacity(0.08) : .black.opacity(0.08)
    }

    var controlFill: Color {
        isDark ? .white.opacity(0.065) : .black.opacity(0.055)
    }

    var selectedControlFill: Color {
        isDark ? .white.opacity(0.18) : Color.accentColor.opacity(0.16)
    }

    var selectedControlBorder: Color {
        isDark ? .white.opacity(0.35) : Color.accentColor.opacity(0.55)
    }

    var sidebarSelectedFill: Color {
        isDark ? .white.opacity(0.13) : Color.accentColor.opacity(0.15)
    }

    var pillFill: Color {
        isDark ? .white : Color(white: 0.12)
    }

    var pillText: Color {
        isDark ? .black : .white
    }

    var dividerOpacity: Double {
        isDark ? 0.14 : 0.1
    }
}

// MARK: - Sidebar Model & Search Index

struct SidebarTabItem: Identifiable {
    let id: Int
    let title: String
    let symbol: String
    var badge: String? = nil
    var group: Int = 0
    var searchableKeywords: [String] = []

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let haystack = (title + " " + searchableKeywords.joined(separator: " ")).lowercased()
        if haystack.contains(q) { return true }
        let tokens = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return !tokens.isEmpty && tokens.allSatisfy { haystack.contains($0) }
    }

    func matchingKeywordSnippet(for query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty, !title.lowercased().contains(q) else { return nil }
        return searchableKeywords.first { $0.lowercased().contains(q) }
    }
}

struct PreferencesView: View {
    @ObservedObject var ui: SettingsUI
    @ObservedObject var settings = Settings.shared
    @ObservedObject var model = AppModel.shared
    @Environment(\.colorScheme) private var systemScheme

    static let allTabs: [SidebarTabItem] = [
        SidebarTabItem(
            id: 0, title: "Now Playing", symbol: "music.note", group: 0,
            searchableKeywords: [
                "Track", "Artwork", "Explicit", "E badge", "Source", "Love", "Like", "Heart",
                "Player Volume", "Volume", "Play", "Pause", "Next", "Previous", "Quick Tiles"
            ]
        ),
        SidebarTabItem(
            id: 13, title: "Player & Music", symbol: "music.note.list", group: 0,
            searchableKeywords: [
                "Preferred Player", "Spotify", "Apple Music", "Automation", "Authorize", "Connected"
            ]
        ),
        SidebarTabItem(
            id: 1, title: "Island", symbol: "menubar.rectangle", group: 1,
            searchableKeywords: [
                "Notch Island", "Shape", "Classic", "Floating", "On Top", "Apps", "Display",
                "Show on All Displays", "Size", "Compact", "Big", "Scale", "Width", "Height",
                "Position Offset", "Look", "Black", "Glass", "Glass Tint", "Opacity", "Corner Radius",
                "Animation Intensity", "Hover Peek", "By the Notch", "Vinyl", "Cover", "Big Cover",
                "Small Vinyl", "Left Button", "Heart", "Output", "Pages", "Calendar", "Weather",
                "When Nothing Plays", "Notes", "Timer", "Tasks", "Devices", "Sliders",
                "Moments", "Volume & Brightness", "Brightness", "Show Volume HUD", "Show Brightness HUD",
                "HUD", "Focus", "Charging"
            ]
        ),
        SidebarTabItem(
            id: 2, title: "Lock Screen", symbol: "lock.rectangle", group: 1,
            searchableKeywords: [
                "Lock Overlay", "Vinyl Record", "Glass", "Liquid", "Frosted", "Dark", "Layout",
                "Mural", "Cover", "Left Button", "Heart", "Output", "Big Cover", "Click to Expand",
                "ClockFace", "Clock Style", "Serif", "Mono", "Script", "Neue", "Digits", "Stack",
                "Clock Glass", "Lyrics on Lock", "Beat Glow on Lock", "Preview Lock Screen",
                "loginwindow", "Security Boundary"
            ]
        ),
        SidebarTabItem(
            id: 3, title: "Desktop", symbol: "desktopcomputer", group: 1,
            searchableKeywords: [
                "Album on the Desktop", "Turntable", "Sleeve", "Aura", "Lyrics", "Live",
                "Display", "Show on All Displays", "Size", "Position", "X Position", "Y Position",
                "Reset Position", "Overlay Lyrics"
            ]
        ),
        SidebarTabItem(
            id: 4, title: "Lyrics", symbol: "text.quote", group: 1,
            searchableKeywords: [
                "Lines", "Big Words", "Lens", "Stars", "Terminal", "Chrome", "Fly-Through",
                "Tunnel", "Spiral", "Globe", "Zoom", "Waveform", "Collage", "Wave",
                "Background", "Black", "White", "Cover", "Aura", "Live", "Background Opacity", "Opacity",
                "Font Family", "Font Size", "Font Weight", "Text Alignment", "Line Spacing",
                "Word Spacing", "Letter Spacing", "Animation Speed", "Scatter", "Rotation",
                "Color Mode", "Album", "Custom", "Hex", "Cover Inside Words", "Keep Screen On",
                "Display", "LRCLIB", "Word-level", "Line-level", "Clear Lyrics Cache"
            ]
        ),
        SidebarTabItem(
            id: 6, title: "Beat Glow", symbol: "sparkles", group: 1,
            searchableKeywords: [
                "Screen Rim", "Rim", "Edges", "Corners", "Sides", "Island Rim",
                "Thickness", "Brightness", "Speed", "Sensitivity", "Motion", "To the Beat", "Steady",
                "Color Mode", "From the Album", "My Own", "Hex", "Lock Screen", "Display",
                "AudioCaptureManager", "ScreenCaptureKit", "System Audio", "Permission",
                "BeatDetector", "Level Meter", "Amplitude", "Bass", "Mid", "Treble", "Waveform"
            ]
        ),
        SidebarTabItem(
            id: 14, title: "Weather", symbol: "cloud.sun", group: 1,
            searchableKeywords: [
                "MET Norway", "Open-Meteo", "Provider", "Location Mode", "My Location", "Automatic IP",
                "CoreLocation", "One-shot", "Manual City Search", "City", "Units", "Celsius",
                "Fahrenheit", "°C", "°F", "Refresh Interval", "15m", "30m", "60m",
                "6-hour Forecast", "Refresh Now", "Ask Location"
            ]
        ),
        SidebarTabItem(
            id: 8, title: "Headphones", symbol: "airpodspro", group: 1,
            searchableKeywords: [
                "AirPods", "Bluetooth", "Show in Island", "3D", "Simple", "Battery",
                "Left Battery", "Right Battery", "Case Battery", "Main Battery", "Unavailable",
                "Scan Now", "Hardware"
            ]
        ),
        SidebarTabItem(
            id: 9, title: "Wallpapers", symbol: "photo.on.rectangle.angled", group: 2,
            searchableKeywords: [
                "Live Wallpapers", "Neon Sea", "Glass Bust", "Vortex", "School of Fish",
                "Black Hole", "Eclipse", "Moon Sea", "Rain", "Meadow", "Vinyl", "Snow Night",
                "Koi Pond", "Kaleidoscope", "Ink Bloom", "Intensity", "Beat Sync",
                "Painted Wallpapers", "Artworks", "Landscapes", "Abstract", "Nocturne",
                "Coastal", "Botanical", "Minimal", "Favorites", "Star", "Retina PNG",
                "Cache", "Clear Cache", "Apply Wallpaper", "Restore Original"
            ]
        ),
        SidebarTabItem(
            id: 15, title: "Listening Diary", symbol: "book.closed", group: 2,
            searchableKeywords: [
                "History", "Retention", "Forever", "7d", "30d", "90d", "Search",
                "Date Filter", "Today", "This Week", "This Month", "All Time",
                "Stats", "Total Tracks", "Total Listening Time", "Top Artists", "Top Tracks",
                "Delete", "Export JSON", "Export CSV", "NSSavePanel", "Clear All History"
            ]
        ),
        SidebarTabItem(
            id: 16, title: "Appearance", symbol: "circle.lefthalf.filled", group: 2,
            searchableKeywords: [
                "Dark", "Light", "Automatic", "System", "Island Glass", "Transparency",
                "Opacity", "Animation Intensity", "Reduce Motion", "Accessibility"
            ]
        ),
        SidebarTabItem(
            id: 17, title: "Privacy", symbol: "hand.raised.fill", group: 2,
            searchableKeywords: [
                "Permissions", "Camera", "Screen & Audio Capture", "Accessibility",
                "Input Monitoring", "Automation", "Location", "Calendar", "Notifications",
                "System Settings", "Local-first", "Privacy Policy"
            ]
        ),
        SidebarTabItem(
            id: 18, title: "Updates", symbol: "arrow.down.circle", group: 2,
            searchableKeywords: [
                "Version", "Automatic Updates", "Check for Updates", "Download",
                "Install", "Restart", "Relaunch", "Release Notes"
            ]
        ),
        SidebarTabItem(
            id: 11, title: "General", symbol: "gearshape", group: 2,
            searchableKeywords: [
                "Launch at Login", "Open at Login", "Start Minimized", "Reset All Settings",
                "Setup Tour", "Onboarding", "About", "Version", "Quit NotchGroove"
            ]
        )
    ]

    private var filteredTabs: [SidebarTabItem] {
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Self.allTabs }
        return Self.allTabs.filter { $0.matches(q) }
    }

    private var preferredScheme: ColorScheme? {
        switch settings.appearanceMode {
        case 0: return .dark
        case 1: return .light
        default: return nil
        }
    }

    private var effectiveColorScheme: ColorScheme {
        preferredScheme ?? systemScheme
    }

    var body: some View {
        let p = SettingsPalette(colorScheme: effectiveColorScheme)
        HStack(spacing: 0) {
            sidebar(palette: p)
            Divider().opacity(p.dividerOpacity)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if filteredTabs.isEmpty {
                        emptySearchView(palette: p)
                    } else {
                        content
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(p.windowBackground)
        }
        .frame(minWidth: 760, minHeight: 560)
        .background(p.windowBackground)
        .preferredColorScheme(preferredScheme)
        .onChange(of: ui.searchQuery) { _, newValue in
            let matches = filteredTabs
            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let first = matches.first,
               !matches.contains(where: { $0.id == ui.tab }) {
                ui.tab = first.id
            }
        }
        .onChange(of: settings.appearanceMode) { _, mode in
            SettingsWindowController.shared.applyAppearance(mode)
        }
    }

    private func sidebar(palette p: SettingsPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Search field
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(p.mutedText)
                TextField("Search settings…", text: $ui.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.primaryText)
                if !ui.searchQuery.isEmpty {
                    Button {
                        ui.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(p.mutedText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(p.controlFill))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.cardBorder, lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.top, 32)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(filteredTabs.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 && filteredTabs[idx - 1].group != item.group {
                            Divider()
                                .opacity(p.dividerOpacity)
                                .padding(.vertical, 6)
                                .padding(.horizontal, 12)
                        }
                        sidebarButton(item: item, palette: p)
                    }
                }
                .padding(.bottom, 12)
            }

            Spacer(minLength: 0)
        }
        .frame(width: 204)
        .background(p.sidebarBackground)
    }

    private func sidebarButton(item: SidebarTabItem, palette p: SettingsPalette) -> some View {
        let selected = ui.tab == item.id
        let matchedKeyword = item.matchingKeywordSnippet(for: ui.searchQuery)
        return Button {
            ui.tab = item.id
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 9) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 11.5))
                        .frame(width: 16)
                    Text(item.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let badge = item.badge {
                        Text(badge)
                            .font(.system(size: 7.5, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(p.controlFill))
                            .foregroundStyle(p.secondaryText)
                    }
                }
                if let matchedKeyword {
                    Text("Matches “\(matchedKeyword)”")
                        .font(.system(size: 9.5))
                        .foregroundStyle(p.mutedText)
                        .padding(.leading, 25)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(selected ? p.primaryText : p.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? p.sidebarSelectedFill : .clear)
            )
            .padding(.horizontal, 8)
        }
        .buttonStyle(.plain)
    }

    private func emptySearchView(palette p: SettingsPalette) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("No matching settings")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(p.primaryText)
                Text("No section matched “\(ui.searchQuery)”. Try keywords like MET Norway, Tunnel, Battery, Keychain, Brightness, Export, or Opacity.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.secondaryText)
                Button("Clear Search") {
                    ui.searchQuery = ""
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch ui.tab {
        case 0: NowPlayingSettings(settings: settings, model: model)
        case 13: MusicPlayerSettings(settings: settings, model: model)
        case 1: IslandSettings(settings: settings, model: model)
        case 2: LockSettings(settings: settings, model: model)
        case 3: DesktopSettings(settings: settings, model: model)
        case 4: WordSettings(settings: settings, model: model)
        case 6: BeatGlowSettings(settings: settings, model: model)
        case 14: WeatherSettings(model: model)
        case 8: HeadphonesSettings(settings: settings)
        case 9: WallpaperSettings(settings: settings, model: model)
        case 15: DiarySettings(settings: settings)
        case 16: AppearanceSettings(settings: settings)
        case 17: PrivacySettings()
        case 18: UpdatesSettings()
        case 11: GeneralSettings(settings: settings, model: model)
        default: NowPlayingSettings(settings: settings, model: model)
        }
    }
}

// MARK: - Shared Building Blocks

struct SettingsTitle: View {
    var title: String
    var subtitle: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(p.primaryText)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.secondaryText)
            }
        }
        .padding(.bottom, 6)
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(p.mutedText)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(p.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(p.cardBorder, lineWidth: 1)
                )
        )
    }
}

struct ToggleRow: View {
    var title: String
    var subtitle: String? = nil
    @Binding var value: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        Toggle(isOn: $value) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(p.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(p.mutedText)
                }
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

struct SegmentedCards: View {
    var options: [String]
    @Binding var index: Int
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        HStack(spacing: 8) {
            ForEach(Array(options.enumerated()), id: \.offset) { pair in
                let selected = index == pair.offset
                Button {
                    index = pair.offset
                } label: {
                    Text(pair.element)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(selected ? p.primaryText : p.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? p.selectedControlFill : p.controlFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(selected ? p.selectedControlBorder : p.cardBorder, lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct SliderRow: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var leftLabel: String = ""
    var rightLabel: String = ""
    var valueLabel: (Double) -> String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(p.primaryText)
                Spacer()
                Text(valueLabel(value))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(p.secondaryText)
            }
            Slider(value: $value, in: range)
                .controlSize(.small)
            if !leftLabel.isEmpty || !rightLabel.isEmpty {
                HStack {
                    Text(leftLabel)
                    Spacer()
                    Text(rightLabel)
                }
                .font(.system(size: 9.5))
                .foregroundStyle(p.mutedText)
            }
        }
    }
}

struct DisplayPickerRow: View {
    var title: String
    @Binding var selection: Int
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        let screens = NSScreen.screens
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.primaryText)
            Spacer()
            if screens.isEmpty {
                Text("Main Display")
                    .font(.system(size: 11))
                    .foregroundStyle(p.secondaryText)
            } else {
                Picker("", selection: $selection) {
                    ForEach(Array(screens.enumerated()), id: \.offset) { idx, screen in
                        let name = screen.localizedName.isEmpty ? "Display \(idx + 1)" : screen.localizedName
                        Text("\(name)\(idx == 0 ? " (Primary)" : "")").tag(idx)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220)
            }
        }
    }
}

struct StatusBadge: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(color.opacity(0.16)))
    }
}

struct NoticeBanner: View {
    var symbol: String
    var text: String
    var tint: Color = .orange
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(tint)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(p.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(tint.opacity(0.09))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(tint.opacity(0.22), lineWidth: 1))
        )
    }
}

// MARK: - 0: Now Playing

struct NowPlayingSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @ObservedObject private var monitor = MusicMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    private var activeTrackTitle: String {
        if !model.track.isEmpty { return model.track.title }
        if let snap = monitor.currentSnapshot, !snap.isEmpty { return snap.title }
        return "Nothing playing"
    }

    private var activeTrackArtist: String {
        if !model.track.isEmpty { return model.track.artist }
        if let snap = monitor.currentSnapshot, !snap.isEmpty { return snap.artist }
        return "Open Apple Music, Spotify, or a browser tab"
    }

    private var activeSourceLabel: String {
        if !model.track.sourceName.isEmpty { return model.track.sourceName }
        if !monitor.extraState.activeSourceName.isEmpty { return monitor.extraState.activeSourceName }
        if model.track.source != .none { return model.track.source.displayName }
        return "Idle"
    }

    private var activeIsExplicit: Bool {
        model.track.isExplicit || monitor.extraState.isExplicit
    }

    private var hasTrack: Bool {
        !model.track.isEmpty || (monitor.currentSnapshot?.isEmpty == false)
    }

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Now Playing", subtitle: "Live playback, controls, and quick toggles.")

            Card {
                HStack(spacing: 16) {
                    ArtworkView(image: model.track.artwork ?? monitor.currentSnapshot?.artwork, tint: model.tint)
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(activeTrackTitle)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(p.primaryText)
                                .lineLimit(1)
                            if activeIsExplicit {
                                Text("E")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(p.primaryText)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(p.controlFill))
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.cardBorder, lineWidth: 1))
                            }
                            Spacer()
                            StatusBadge(text: activeSourceLabel, color: hasTrack ? .accentColor : p.mutedText)
                        }
                        Text(activeTrackArtist)
                            .font(.system(size: 12))
                            .foregroundStyle(p.secondaryText)
                            .lineLimit(1)

                        ProgressLine(model: model)
                            .padding(.top, 4)

                        HStack {
                            Text(Fmt.time(model.track.position))
                            Spacer()
                            Text(Fmt.time(model.track.duration))
                        }
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(p.mutedText)
                    }
                }

                HStack(spacing: 24) {
                    Button {
                        MusicMonitor.shared.toggleLike()
                    } label: {
                        Image(systemName: model.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(model.isLiked ? .pink : p.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help(monitor.extraState.canLike ? "Love / Like track" : "Toggle local like state")

                    Spacer()

                    TransportButton(symbol: "backward.fill", size: 15) {
                        MusicMonitor.shared.send(.previous)
                    }
                    Button {
                        MusicMonitor.shared.send(.playPause)
                    } label: {
                        Image(systemName: (model.track.isPlaying || monitor.currentSnapshot?.isPlaying == true) ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(p.primaryText)
                    }
                    .buttonStyle(.plain)
                    TransportButton(symbol: "forward.fill", size: 15) {
                        MusicMonitor.shared.send(.next)
                    }

                    Spacer()

                    Color.clear.frame(width: 18, height: 18)
                }
                .padding(.top, 4)

                Divider().opacity(p.dividerOpacity)

                if monitor.extraState.canControlVolume {
                    let volumeBinding = Binding<Double>(
                        get: { monitor.extraState.playerVolume ?? model.volume },
                        set: { MusicMonitor.shared.setPlayerVolume($0) }
                    )
                    SliderRow(
                        title: "\(activeSourceLabel) Volume",
                        value: volumeBinding,
                        range: 0...1,
                        leftLabel: "Mute",
                        rightLabel: "Max"
                    ) {
                        String(format: "%.0f%%", $0 * 100)
                    }
                } else {
                    let sysVolBinding = Binding<Double>(
                        get: { model.volume },
                        set: { Hardware.shared.setVolume($0) }
                    )
                    SliderRow(
                        title: "System Volume",
                        value: sysVolBinding,
                        range: 0...1,
                        leftLabel: "Mute",
                        rightLabel: "Max"
                    ) {
                        String(format: "%.0f%%", $0 * 100)
                    }
                }

                if let err = monitor.extraState.providerError, !err.isEmpty {
                    NoticeBanner(symbol: "exclamationmark.triangle.fill", text: err, tint: .orange)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                quickTile("lock.rectangle", "Lock Screen", "Player on lock screen", on: $settings.lockOverlayEnabled, tab: 2, palette: p)
                quickTile("sparkles", "Beat Glow", "Glows to the beat", on: $settings.beatGlow, tab: 6, palette: p)
                quickTile("menubar.rectangle", "Notch Island", "Player around the notch", on: $settings.islandEnabled, tab: 1, palette: p)
                quickTile("desktopcomputer", "Desktop", "Album on desktop", on: $settings.desktopEnabled, tab: 3, palette: p)
                quickTile("text.quote", "Desktop Lyrics", "Synced words on desktop", on: $settings.lyricsOnDesktop, tab: 4, palette: p)
                quickTile("book.closed", "Listening Diary", "Local play history", on: $settings.diaryEnabled, tab: 15, palette: p)
            }
        }
    }

    private func quickTile(_ icon: String, _ title: String, _ sub: String, on: Binding<Bool>, tab: Int, palette p: SettingsPalette) -> some View {
        Button {
            SettingsUI.shared.tab = tab
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(on.wrappedValue ? p.primaryText : p.mutedText)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.primaryText)
                    Text(sub).font(.system(size: 10)).foregroundStyle(p.secondaryText)
                }
                Spacer()
                Toggle("", isOn: on).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            .padding(13)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(p.cardBackground)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.cardBorder, lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 13: Player & Music (incl. Sound Equalizer)

struct MusicPlayerSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @ObservedObject private var monitor = MusicMonitor.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Player & Music", subtitle: "Apple Music & Spotify selection and live connection status.")

            Card(title: "Preferred Player") {
                SegmentedCards(options: ["Both", "Apple Music", "Spotify"], index: $settings.musicApp)
            }

            Card(title: "Live Player Status") {
                PlayerAccessRow(source: .music)
                Divider().opacity(p.dividerOpacity)
                PlayerAccessRow(source: .spotify)

                if let err = monitor.extraState.providerError, !err.isEmpty {
                    NoticeBanner(symbol: "exclamationmark.triangle.fill", text: err, tint: .orange)
                }
            }
            .onAppear {
                MusicMonitor.shared.probeAutomationConnections()
            }
        }
    }
}

struct SoundEQSettings: View {
    @ObservedObject var settings: Settings
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        Card(title: "Sound Equalizer") {
            HStack {
                ToggleRow(title: "5-Band Equalizer", subtitle: "Sub, Low, Mid, Presence, and Air (-12 dB to +12 dB)", value: $settings.eqEnabled)
                Spacer()
                Button("Reset Flat") {
                    for i in 0..<5 { settings.resetEQBand(i) }
                }
                .buttonStyle(.link)
                .font(.system(size: 10.5))
            }

            HStack(spacing: 18) {
                ForEach(EqualizerEngine.bandSpecs, id: \.index) { spec in
                    let i = spec.index
                    VStack(spacing: 8) {
                        Text(String(format: "%+.0f dB", settings.eqBands[safe: i] ?? 0))
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(p.secondaryText)

                        GeometryReader { geo in
                            let val = settings.eqBands[safe: i] ?? 0
                            let norm = (val + 12.0) / 24.0
                            let yPos = geo.size.height * (1.0 - norm)
                            ZStack {
                                Capsule()
                                    .fill(p.controlFill)
                                    .frame(width: 4)
                                Rectangle()
                                    .fill(p.cardBorder)
                                    .frame(width: 14, height: 1)
                                Circle()
                                    .fill(settings.eqEnabled ? p.primaryText : p.mutedText)
                                    .frame(width: 14, height: 14)
                                    .position(x: geo.size.width / 2, y: yPos)
                            }
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0).onChanged { v in
                                    let ratio = 1.0 - min(max(Double(v.location.y / max(geo.size.height, 1)), 0), 1)
                                    settings.setEQBand(i, value: ratio * 24.0 - 12.0)
                                }
                            )
                            .onTapGesture(count: 2) {
                                settings.resetEQBand(i)
                            }
                        }
                        .frame(height: 120)

                        VStack(spacing: 1) {
                            Text(spec.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(p.primaryText)
                            Text(spec.frequency >= 1000 ? String(format: "%.1f kHz", spec.frequency / 1000) : String(format: "%.0f Hz", spec.frequency))
                                .font(.system(size: 9))
                                .foregroundStyle(p.mutedText)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 8)

            Text("Drag a band up or down; double-click any slider to reset it to 0 dB.")
                .font(.system(size: 10.5))
                .foregroundStyle(p.mutedText)

            NoticeBanner(
                symbol: "waveform.path.ecg",
                text: "HAL Driver Note: macOS sandboxing prevents third-party apps from modifying system-wide CoreAudio output without installing a separate virtual HAL audio driver. NotchGroove maintains this non-destructive 5-band profile without altering your macOS audio routing.",
                tint: .blue
            )
        }
    }
}

// MARK: - 1: Island

struct IslandSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Island", subtitle: "The music, the weather and more around the notch.")

            Card {
                ToggleRow(title: "Enable Notch Island", subtitle: "Show NotchGroove around your Mac's notch or top menu edge", value: $settings.islandEnabled)
                ToggleRow(title: "Hover Peek", subtitle: "Peek open gently when moving the pointer to the top edge", value: $settings.hoverPeek)
            }

            Card(title: "Shape & Placement") {
                SegmentedCards(options: ["Classic", "Floating"], index: $settings.islandShape)
                Text("On Top (Floating Mode)").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Island", "Apps"], index: $settings.islandOnTop)
                DisplayPickerRow(title: "Target Display", selection: $settings.islandDisplay)
                ToggleRow(title: "Show on All Displays", subtitle: "Mirror active surfaces across connected displays", value: $settings.showOnAllDisplays)
            }

            Card(title: "Size & Position") {
                SegmentedCards(options: ["Compact", "Big"], index: $settings.islandSizeMode)
                SliderRow(title: "Scale", value: $settings.islandScale, range: 0.8...1.25, leftLabel: "Smaller", rightLabel: "Larger") {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(title: "Width Scale", value: $settings.islandWidthScale, range: 0.8...1.3, leftLabel: "Narrower", rightLabel: "Wider") {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(title: "Height Scale", value: $settings.islandHeightScale, range: 0.8...1.3, leftLabel: "Shorter", rightLabel: "Taller") {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(title: "Horizontal Position Offset", value: $settings.islandPositionOffset, range: -160...160, leftLabel: "Left", rightLabel: "Right") {
                    String(format: "%+.0f pt", $0)
                }
            }

            Card(title: "Look & Motion") {
                SegmentedCards(options: ["Black", "Glass"], index: $settings.islandLook)
                if settings.islandLook == 1 {
                    SliderRow(title: "Glass Tint", value: $settings.islandGlassTint, range: 0...1, leftLabel: "Clear", rightLabel: "Dark") { v in
                        v < 0.25 ? "Clear glass" : (v < 0.65 ? "Lightly tinted" : "Dark glass")
                    }
                }
                SliderRow(title: "Island Opacity", value: $settings.islandOpacity, range: 0.45...1.0, leftLabel: "Translucent", rightLabel: "Solid") {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(title: "Corner Radius", value: $settings.islandCornerRadius, range: 10...34, leftLabel: "Crisp", rightLabel: "Pill") {
                    String(format: "%.0f pt", $0)
                }
                SliderRow(title: "Animation Intensity", value: $settings.islandAnimationIntensity, range: 0.0...1.5, leftLabel: "Calm", rightLabel: "Expressive") {
                    String(format: "%.0f%%", $0 * 100)
                }
            }

            Card(title: "Player Layout") {
                Text("By the Notch").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Vinyl", "Cover"], index: $settings.islandByNotch)
                Text("Cover Style").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Big Cover", "Small Vinyl"], index: $settings.islandCoverStyle)
                Text("Left Button").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Heart", "Output"], index: $settings.islandLeftButton)
            }

            Card(title: "Pages") {
                ToggleRow(title: "Calendar", value: $settings.islandShowsCalendar)
                ToggleRow(title: "Weather", value: $settings.islandShowsWeather)
                if settings.islandShowsWeather {
                    ToggleRow(title: "Weather When Idle", subtitle: "Show current weather in the idle island when nothing plays", value: $settings.islandWeatherWhenNothingPlays)
                }
                ToggleRow(title: "Notes", value: $settings.islandShowsNotes)
                ToggleRow(title: "Timer", value: $settings.islandShowsTimer)
                ToggleRow(title: "Tasks", value: $settings.islandShowsTasks)
                ToggleRow(title: "Devices", value: $settings.islandShowsDevices)
                ToggleRow(title: "Volume & Brightness Sliders", value: $settings.islandShowsSliders)
            }

            Card(title: "Moments & Edge HUD") {
                ToggleRow(title: "Right-Edge Volume & Brightness HUD", subtitle: "Optional slide-in edge bar when volume or brightness changes", value: $settings.edgeVolumeBrightnessHUD)
                ToggleRow(title: "Focus", subtitle: "Show Focus indicator when available", value: $settings.islandMomentFocus)
                ToggleRow(title: "Charging", subtitle: "Show battery & power status moments", value: $settings.islandMomentCharging)
                if settings.edgeVolumeBrightnessHUD {
                    HStack(spacing: 10) {
                        Button("Show Volume HUD") {
                            VolumeBrightnessHUDController.shared.showVolume()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Show Brightness HUD") {
                            VolumeBrightnessHUDController.shared.showBrightness()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }
}

// MARK: - 2: Lock Screen

struct LockSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Lock Screen", subtitle: "Music card, typography clocks, and synced lyrics on lock.")

            Card {
                ToggleRow(title: "Enable Lock Screen Overlay", subtitle: "Show NotchGroove's ambient art and music card when your Mac locks", value: $settings.lockOverlayEnabled)
            }

            // Live miniature Lock Screen preview (matching Needle Settings preview)
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                model.tint.opacity(0.65),
                                model.secondaryTint.opacity(0.42),
                                Color(red: 0.08, green: 0.10, blue: 0.15)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Group {
                            if settings.beatGlowOnLockScreen {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(
                                        LinearGradient(colors: [model.tint, model.secondaryTint], startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 2.5
                                    )
                                    .blur(radius: 3)
                            }
                        }
                    )

                VStack(spacing: 8) {
                    VStack(spacing: 1) {
                        Text(Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.86))
                        Text(Fmt.clock(Date.now))
                            .font(previewClockFont(style: settings.clockStyle).weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 2)
                            .background(
                                Group {
                                    if settings.clockGlass && settings.clockStyle == 0 {
                                        Capsule().fill(.ultraThinMaterial)
                                    }
                                }
                            )
                    }

                    if settings.lockLayoutStyle == 1 {
                        // Cover-forward preview
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.18))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Group {
                                        if let art = model.track.artwork {
                                            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        } else {
                                            Image(systemName: "music.note").foregroundStyle(.white.opacity(0.8))
                                        }
                                    }
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.track.isEmpty ? "Golden Hour" : model.track.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(model.track.isEmpty ? "Nova Lane" : model.track.artist)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    Image(systemName: "backward.fill")
                                    Image(systemName: "pause.fill")
                                    Image(systemName: "forward.fill")
                                }
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.top, 2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .frame(width: 210)
                        .background(lockPreviewCardFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.22), lineWidth: 0.7))
                    } else {
                        // Mural / Vinyl Glass Card preview
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().fill(Color.black.opacity(0.75)).frame(width: 34, height: 34)
                                if settings.lockRecordEnabled {
                                    Circle().stroke(.white.opacity(0.18), lineWidth: 1).frame(width: 24, height: 24)
                                }
                                if let art = model.track.artwork {
                                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                                        .frame(width: 16, height: 16).clipShape(Circle())
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.track.isEmpty ? "Golden Hour" : model.track.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(model.track.isEmpty ? "Nova Lane" : model.track.artist)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "pause.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(width: 210)
                        .background(lockPreviewCardFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.24), lineWidth: 0.7))
                    }
                }
            }
            .frame(height: 158)
            .contentShape(Rectangle())
            .onTapGesture {
                LockScreenController.shared.showOverlayPreview()
            }

            Card(title: "Player Card") {
                ToggleRow(title: "Vinyl Record", value: $settings.lockRecordEnabled)
                Text("Glass Style").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Liquid", "Frosted", "Dark"], index: $settings.lockGlassStyle)
                Text("Layout").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Mural", "Cover"], index: $settings.lockLayoutStyle)
                Text("Left Button").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Heart", "Output"], index: $settings.lockLeftButton)
                ToggleRow(title: "Big Cover Click-to-Expand", subtitle: "Clicking the album cover expands it over the wallpaper", value: $settings.bigCover)
            }

            Card(title: "Clock Face") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8)], spacing: 8) {
                    ForEach(Array(ClockStyleName.all.enumerated()), id: \.offset) { idx, name in
                        let selected = settings.clockStyle == idx
                        Button {
                            settings.clockStyle = idx
                        } label: {
                            VStack(spacing: 4) {
                                Text("9:41")
                                    .font(previewClockFont(style: idx))
                                    .foregroundStyle(selected ? p.primaryText : p.secondaryText)
                                Text(name)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(selected ? p.primaryText : p.mutedText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? p.selectedControlFill : p.controlFill)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(selected ? p.selectedControlBorder : p.cardBorder, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                ToggleRow(title: "Clock Glass Backdrop", subtitle: "Adds an ultra-thin glass pill behind the Glass clock face", value: $settings.clockGlass)
            }

            Card(title: "Lyrics & Glow on Lock") {
                ToggleRow(title: "Open Lyrics When Locked", subtitle: "Start directly on synced lyrics instead of the compact player", value: $settings.lyricsOnLock)
                ToggleRow(title: "Beat Glow on Lock Screen", subtitle: "React to music along the screen edges", value: $settings.beatGlowOnLockScreen)
                Button("Preview Lock Screen") {
                    LockScreenController.shared.showOverlayPreview()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 2)
            }

            Card(title: "Tips") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Click the cover")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text("The album becomes the wallpaper")
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.mutedText)
                    }
                    Spacer()
                }
                Divider().background(p.cardBorder)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Click it again")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text("The lyrics, line by line")
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.mutedText)
                    }
                    Spacer()
                }
            }

            NoticeBanner(
                symbol: "lock.shield",
                text: "Lock Screen Overlay: NotchGroove uses SkyLight unmanaged lock-screen space presentation (with AppKit CGShieldingWindowLevel fallback) so the record player, Big Cover, Beat Glow, and synced lyrics render cleanly during screen lock while loginwindow retains password and Touch ID authentication.",
                tint: .blue
            )
        }
    }

    private func previewClockFont(style: Int) -> Font {
        switch style {
        case 1: return .system(size: 18, weight: .regular, design: .serif)
        case 2: return .system(size: 17, weight: .medium, design: .monospaced)
        case 3: return .system(size: 18, weight: .regular, design: .serif).italic()
        case 4: return .system(size: 18, weight: .black, design: .rounded)
        case 5: return .system(size: 18, weight: .light, design: .rounded)
        case 6: return .system(size: 17, weight: .semibold, design: .rounded)
        default: return .system(size: 18, weight: .thin, design: .rounded)
        }
    }

    @ViewBuilder
    private var lockPreviewCardFill: some View {
        switch settings.lockGlassStyle {
        case 2: Color.black.opacity(0.55)
        case 1: Rectangle().fill(.regularMaterial)
        default:
            LinearGradient(
                colors: [Color.white.opacity(0.22), Color.white.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .background(.ultraThinMaterial)
        }
    }
}

// MARK: - 3: Desktop

struct DesktopSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Desktop", subtitle: "Drag the cover out of the open island or customize the desktop stage.")

            Card {
                ToggleRow(title: "Enable Desktop Album", subtitle: "Show the music player or ambient surface on your desktop", value: $settings.desktopEnabled)
                    .onChange(of: settings.desktopEnabled) { _, on in
                        if !on {
                            settings.liveWallpaperEnabled = false
                            DesktopController.shared.refresh()
                        }
                    }

                HStack(spacing: 8) {
                    ForEach(Array(DesktopStyleName.all.enumerated()), id: \.offset) { idx, name in
                        let selected = settings.desktopStyle == idx
                        Button {
                            settings.desktopStyle = idx
                            settings.desktopEnabled = true
                            settings.liveWallpaperEnabled = (idx == 4)
                            DesktopController.shared.refresh()
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: DesktopStyleName.symbols[idx])
                                    .font(.system(size: 17))
                                    .foregroundStyle(selected ? .white : p.secondaryText)
                                Text(name)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(selected ? .white : p.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.85) : p.controlFill)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Card(title: "Display, Size & Position") {
                DisplayPickerRow(title: "Target Display", selection: $settings.desktopDisplay)
                ToggleRow(title: "Show on All Displays", subtitle: "Render desktop surfaces across all connected screens", value: $settings.showOnAllDisplays)
                SliderRow(title: "Size", value: $settings.desktopSize, range: 0.6...1.5, leftLabel: "Compact", rightLabel: "Large") {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(title: "X Position", value: $settings.desktopPositionX, range: -400...400, leftLabel: "Left", rightLabel: "Right") {
                    String(format: "%+.0f pt", $0)
                }
                SliderRow(title: "Y Position", value: $settings.desktopPositionY, range: -300...300, leftLabel: "Down", rightLabel: "Up") {
                    String(format: "%+.0f pt", $0)
                }
                Button("Reset Position") {
                    settings.desktopPositionX = 0
                    settings.desktopPositionY = 0
                    DesktopController.shared.refresh()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Card(title: "Overlay") {
                ToggleRow(title: "Overlay Lyrics on Desktop", subtitle: "Display floating synced lyrics above the desktop widget", value: $settings.lyricsOnDesktop)
            }
        }
    }
}

// MARK: - 4: Lyrics

struct WordSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @ObservedObject private var lyricsService = LyricsService.shared
    @ObservedObject private var customization = LyricCustomization.shared
    @Environment(\.colorScheme) private var colorScheme

    private let swatches = ["#FFFFFF", "#FF5A5F", "#FF9500", "#FFCC00", "#34C759", "#30B0C7", "#007AFF", "#AF52DE", "#FF2D55"]
    @State private var cacheBytes: Int64 = LyricsService.shared.cacheSizeBytes()

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Lyrics", subtitle: "14 kinetic lyric styles, typography, LRCLIB sync, and display placement.")

            // Live animated preview
            TimelineView(.animation(minimumInterval: settings.effectiveReduceMotion ? 0.5 : 1.0 / 24.0)) { tl in
                let loopT = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10.0)
                let activeIdx = loopT < 3.0 ? 0 : (loopT < 7.0 ? 1 : 2)
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill((settings.lyricBackground == 1 ? Color.white : Color.black).opacity(settings.lyricBackgroundOpacity))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(settings.lyricBackground == 3 ? model.tint.opacity(0.45 * settings.lyricBackgroundOpacity) : .clear)
                        )
                    LyricLineView(
                        style: settings.lyricStyle,
                        lines: previewLines,
                        index: activeIdx,
                        position: loopT,
                        theme: LyricTheme.make(tint: model.tint, settings: settings),
                        scale: 0.58
                    )
                    .padding(16)
                }
            }
            .frame(height: 156)

            Card(title: "14 Lyric Styles") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                    ForEach(Array(LyricStyleName.all.enumerated()), id: \.offset) { idx, name in
                        let selected = settings.lyricStyle == idx
                        Button {
                            settings.lyricStyle = idx
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: LyricStyleName.symbols[idx])
                                    .font(.system(size: 14))
                                Text(name)
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? .white : p.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(selected ? Color.pink.opacity(0.85) : p.controlFill)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Card(title: "Background") {
                SegmentedCards(options: LyricBackgroundName.all, index: $settings.lyricBackground)
                SliderRow(
                    title: "Background Opacity",
                    value: Binding(
                        get: { settings.lyricBackgroundOpacity },
                        set: {
                            settings.lyricBackgroundOpacity = $0
                            customization.backgroundOpacity = $0
                        }
                    ),
                    range: 0.2...1.0,
                    leftLabel: "Sheer",
                    rightLabel: "Opaque"
                ) {
                    String(format: "%.0f%%", $0 * 100)
                }
            }

            Card(title: "Typography") {
                Text("Font Family").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(
                    options: LyricFontFamily.allCases.map(\.title),
                    index: Binding(
                        get: { settings.lyricFontFamily },
                        set: {
                            settings.lyricFontFamily = $0
                            customization.fontFamily = LyricFontFamily(rawValue: $0) ?? .rounded
                        }
                    )
                )

                SliderRow(
                    title: "Font Size",
                    value: Binding(
                        get: { settings.lyricFontSize },
                        set: {
                            settings.lyricFontSize = $0
                            customization.fontSizeMultiplier = $0
                        }
                    ),
                    range: 0.65...1.8,
                    leftLabel: "Small",
                    rightLabel: "Large"
                ) {
                    String(format: "%.0f%%", $0 * 100)
                }

                Text("Font Weight").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(
                    options: LyricFontWeight.allCases.map(\.title),
                    index: Binding(
                        get: { settings.lyricFontWeight },
                        set: {
                            settings.lyricFontWeight = $0
                            customization.fontWeight = LyricFontWeight(rawValue: $0) ?? .semibold
                        }
                    )
                )

                Text("Text Alignment").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(
                    options: LyricTextAlignment.allCases.map(\.title),
                    index: Binding(
                        get: { settings.lyricAlignment },
                        set: {
                            settings.lyricAlignment = $0
                            customization.textAlignment = LyricTextAlignment(rawValue: $0) ?? .center
                        }
                    )
                )
            }

            Card(title: "Spacing & Motion") {
                SliderRow(
                    title: "Line Spacing",
                    value: Binding(
                        get: { settings.lyricLineSpacing },
                        set: { settings.lyricLineSpacing = $0; customization.lineSpacing = $0 }
                    ),
                    range: 0...28
                ) { String(format: "%.0f pt", $0) }

                SliderRow(
                    title: "Word Spacing",
                    value: Binding(
                        get: { settings.lyricWordSpacing },
                        set: { settings.lyricWordSpacing = $0; customization.wordSpacing = $0 }
                    ),
                    range: 0...24
                ) { String(format: "%.0f pt", $0) }

                SliderRow(
                    title: "Letter Spacing",
                    value: Binding(
                        get: { settings.lyricLetterSpacing },
                        set: { settings.lyricLetterSpacing = $0; customization.letterSpacing = $0 }
                    ),
                    range: -2...10
                ) { String(format: "%.1f pt", $0) }

                SliderRow(
                    title: "Animation Speed",
                    value: Binding(
                        get: { settings.lyricAnimationSpeed },
                        set: { settings.lyricAnimationSpeed = $0; customization.animationSpeed = $0 }
                    ),
                    range: 0.4...2.0
                ) { String(format: "%.2fx", $0) }

                SliderRow(title: "Scatter", value: $settings.lyricScatter, range: 0...1, leftLabel: "Centered", rightLabel: "Wide") {
                    String(format: "%.0f%%", $0 * 100)
                }

                SliderRow(
                    title: "Rotation",
                    value: Binding(
                        get: { settings.lyricRotation },
                        set: { settings.lyricRotation = $0; customization.rotation = $0 }
                    ),
                    range: -20...20
                ) { String(format: "%+.0f°", $0) }

                Button("Reset Typography & Motion") {
                    settings.lyricScatter = 0.25
                    settings.lyricFontFamily = 0
                    settings.lyricFontSize = 1.0
                    settings.lyricFontWeight = 2
                    settings.lyricAlignment = 1
                    settings.lyricLineSpacing = 8.0
                    settings.lyricWordSpacing = 4.0
                    settings.lyricLetterSpacing = 0.0
                    settings.lyricAnimationSpeed = 1.0
                    settings.lyricRotation = 0.0
                    customization.reset()
                }
                .buttonStyle(.link)
                .font(.system(size: 10.5))
            }

            Card(title: "Text Color") {
                SegmentedCards(options: ["Album / Auto", "Custom Color"], index: $settings.lyricColorMode)
                if settings.lyricColorMode == 1 {
                    HStack(spacing: 10) {
                        ForEach(swatches, id: \.self) { hex in
                            Button {
                                settings.lyricHex = hex
                            } label: {
                                Circle()
                                    .fill(colorFromHex(hex))
                                    .frame(width: 20, height: 20)
                                    .overlay(Circle().stroke(p.primaryText, lineWidth: settings.lyricHex.uppercased() == hex ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        TextField("#FFFFFF", text: $settings.lyricHex)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(p.primaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(width: 86)
                            .background(RoundedRectangle(cornerRadius: 6).fill(p.controlFill))
                    }
                }
                ToggleRow(title: "Cover Inside Words", value: $settings.lyricCoverInsideWords)
            }

            Card(title: "Where & Display") {
                ToggleRow(title: "Open When Locked", value: $settings.lyricsOnLock)
                ToggleRow(title: "On the Desktop", value: $settings.lyricsOnDesktop)
                ToggleRow(title: "Keep Screen On", subtitle: "Prevents display sleep only while lyrics are actively shown", value: $settings.lyricKeepScreenOn)
                DisplayPickerRow(title: "Lyrics Display", selection: $settings.lyricDisplay)
            }

            Card(title: "LRCLIB Status & Cache") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lyricsService.lastSource.isEmpty ? "LRCLIB Ready" : "Source: \(lyricsService.lastSource)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.primaryText)
                        Text(lyricsService.lyricsError ?? (lyricsService.isOffline ? "Offline — using cached lyrics only" : "Fetches synced lyrics from lrclib.net and caches locally"))
                            .font(.system(size: 10))
                            .foregroundStyle(p.mutedText)
                    }
                    Spacer()
                    if lyricsService.hasSyncedLyrics {
                        StatusBadge(
                            text: lyricsService.lyricsAreWordSynced ? "Word-level <mm:ss.xx>" : "Line-level [mm:ss.xx]",
                            color: lyricsService.lyricsAreWordSynced ? .green : .blue
                        )
                    } else {
                        StatusBadge(text: lyricsService.plainLyrics.isEmpty ? "No Synced Data" : "Plain Text", color: p.mutedText)
                    }
                }

                HStack(spacing: 12) {
                    Text("Cache Size: \(ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                    Spacer()
                    Button("Retry") {
                        lyricsService.retry()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Clear Lyrics Cache") {
                        lyricsService.clearCache()
                        cacheBytes = lyricsService.cacheSizeBytes()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .onAppear {
            cacheBytes = lyricsService.cacheSizeBytes()
        }
    }

    private var previewLines: [LyricLine] {
        [
            LyricLine(time: 0, end: 3, text: "Turn the lights down low",
                      words: LRC.splitWords("Turn the lights down low", start: 0, end: 3)),
            LyricLine(time: 3, end: 7, text: "Stay until the morning",
                      words: LRC.splitWords("Stay until the morning", start: 3, end: 7)),
            LyricLine(time: 7, end: 10, text: "Let the needle find the song",
                      words: LRC.splitWords("Let the needle find the song", start: 7, end: 10))
        ]
    }
}

// MARK: - 6: Beat Glow

struct BeatGlowSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @ObservedObject private var audioCapture = AudioCaptureManager.shared
    @ObservedObject private var beatDetector = BeatDetector.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Beat Glow", subtitle: "Real-time system audio glow across your screen edges and Notch Island.")

            Card {
                ToggleRow(title: "Enable Beat Glow", subtitle: "Light on your screen, reacting to live audio via ScreenCaptureKit", value: $settings.beatGlow)
            }

            Card(title: "Style (5 Modes)") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 8)], spacing: 8) {
                    ForEach(Array(BeatGlowStyleName.allWithIsland.enumerated()), id: \.offset) { idx, rawName in
                        let displayName = idx == 0 ? "Screen Rim" : rawName
                        let selected = settings.beatGlowStyle == idx
                        let previewColor = settings.beatGlowColorMode == 1 ? colorFromHex(settings.beatGlowHex) : model.tint
                        Button {
                            settings.beatGlowStyle = idx
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(Color.black.opacity(0.65))
                                    beatGlowPreviewGlyph(style: idx, color: previewColor, secondary: model.secondaryTint)
                                }
                                .frame(height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(selected ? Color.pink : Color.white.opacity(0.15), lineWidth: selected ? 2 : 1)
                                )
                                Text(displayName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(p.primaryText)
                                Text(BeatGlowStyleName.descriptionsWithIsland[idx])
                                    .font(.system(size: 9))
                                    .foregroundStyle(p.secondaryText)
                                    .lineLimit(2)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(selected ? p.selectedControlFill : p.controlFill)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Card(title: "Light & Reactivity") {
                SliderRow(title: "Thickness", value: $settings.beatGlowThickness, range: 0...1) {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(title: "Brightness", value: $settings.beatGlowBrightness, range: 0...1) {
                    String(format: "%.0f%%", $0 * 100)
                }
                SliderRow(
                    title: "Speed",
                    value: Binding(
                        get: { settings.beatGlowSpeed },
                        set: {
                            settings.beatGlowSpeed = $0
                            BeatGlowConfig.speed = $0
                        }
                    ),
                    range: 0.25...2.0,
                    leftLabel: "Smooth",
                    rightLabel: "Snappy"
                ) {
                    String(format: "%.2fx", $0)
                }
                SliderRow(title: "Sensitivity", value: $settings.beatGlowSensitivity, range: 0.4...2.0, leftLabel: "Subtle", rightLabel: "High") {
                    String(format: "%.0f%%", $0 * 100)
                }
                Text("Motion").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["To the Beat", "Steady"], index: $settings.beatGlowMotion)
                Text("Colors").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["From the Album", "My Own"], index: $settings.beatGlowColorMode)
                if settings.beatGlowColorMode == 1 {
                    HStack(spacing: 10) {
                        ForEach(["#FFFFFF", "#FF6B6B", "#7C5CFF", "#4FD1C5", "#F6C76B"], id: \.self) { hex in
                            Button { settings.beatGlowHex = hex } label: {
                                Circle()
                                    .fill(colorFromHex(hex))
                                    .frame(width: 20, height: 20)
                                    .overlay(Circle().stroke(p.primaryText, lineWidth: settings.beatGlowHex == hex ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        TextField("#FFFFFF", text: $settings.beatGlowHex)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(p.primaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(width: 86)
                            .background(RoundedRectangle(cornerRadius: 6).fill(p.controlFill))
                    }
                }
            }

            Card(title: "Display & Lock Screen") {
                ToggleRow(title: "Show Over All Apps", subtitle: "Glow across Antigravity, Safari, Chrome, and all windows (turn off for desktop only)", value: $settings.beatGlowOverApps)
                ToggleRow(title: "On the Lock Screen", subtitle: "The light reacts to every beat on Lock Screen", value: $settings.beatGlowOnLockScreen)
                DisplayPickerRow(title: "Beat Glow Display", selection: $settings.beatGlowDisplay)
                ToggleRow(title: "Show on All Displays", value: $settings.showOnAllDisplays)
            }

            Card(title: "Live System Audio & BeatDetector") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Screen & System Audio Capture")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text(audioCapture.lastErrorMessage ?? audioCapture.statusMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(p.secondaryText)
                    }
                    Spacer()
                    StatusBadge(
                        text: audioCapture.isCapturing ? "Live Audio" : audioCapture.authorizationStatus.rawValue.capitalized,
                        color: audioCapture.isCapturing ? .green : (audioCapture.authorizationStatus == .denied ? .red : .orange)
                    )
                }

                HStack(spacing: 10) {
                    Button("Request Permission") {
                        audioCapture.requestPermissionAndStart()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Open System Settings") {
                        audioCapture.openSystemAudioSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Divider().opacity(p.dividerOpacity)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("BeatDetector Level Meter")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Spacer()
                        Text(beatDetector.isLiveAudioActive ? "Active DSP" : beatDetector.statusMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(p.mutedText)
                    }

                    HStack(spacing: 3) {
                        ForEach(0..<beatDetector.waveformBars.count, id: \.self) { idx in
                            let h = max(0.08, beatDetector.waveformBars[idx])
                            RoundedRectangle(cornerRadius: 2)
                                .fill(beatDetector.isLiveAudioActive ? model.tint : p.mutedText.opacity(0.45))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36 * h)
                                .frame(height: 36, alignment: .bottom)
                        }
                    }

                    HStack(spacing: 12) {
                        meterPill("RMS", beatDetector.amplitude, palette: p)
                        meterPill("Bass", beatDetector.bass, palette: p)
                        meterPill("Mid", beatDetector.mid, palette: p)
                        meterPill("Treble", beatDetector.treble, palette: p)
                        meterPill("Beat", beatDetector.beatPulse, palette: p)
                    }
                }
            }
        }
        .onAppear {
            AudioCaptureManager.shared.refreshAuthorizationStatus(notifyDetector: true)
        }
    }

    @ViewBuilder
    private func beatGlowPreviewGlyph(style: Int, color: Color, secondary: Color) -> some View {
        switch style {
        case 1: // Edges (Top & Bottom)
            VStack {
                LinearGradient(colors: [color.opacity(0.95), secondary.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 11)
                Spacer()
                LinearGradient(colors: [secondary.opacity(0.95), color.opacity(0.6), .clear], startPoint: .bottom, endPoint: .top)
                    .frame(height: 11)
            }
        case 2: // Corners
            ZStack {
                RadialGradient(colors: [color.opacity(0.9), .clear], center: .topLeading, startRadius: 0, endRadius: 24)
                RadialGradient(colors: [secondary.opacity(0.9), .clear], center: .topTrailing, startRadius: 0, endRadius: 24)
                RadialGradient(colors: [secondary.opacity(0.9), .clear], center: .bottomLeading, startRadius: 0, endRadius: 24)
                RadialGradient(colors: [color.opacity(0.9), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 24)
            }
        case 3: // Sides (Left & Right)
            HStack {
                LinearGradient(colors: [color.opacity(0.95), secondary.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 14)
                Spacer()
                LinearGradient(colors: [secondary.opacity(0.95), color.opacity(0.6), .clear], startPoint: .trailing, endPoint: .leading)
                    .frame(width: 14)
            }
        case 4: // Island Rim
            VStack {
                Capsule()
                    .fill(Color.black)
                    .frame(width: 44, height: 11)
                    .overlay(
                        Capsule()
                            .stroke(LinearGradient(colors: [color, secondary], startPoint: .leading, endPoint: .trailing), lineWidth: 2)
                            .blur(radius: 0.6)
                    )
                    .padding(.top, 3)
                Spacer()
            }
        default: // Screen Rim
            RoundedRectangle(cornerRadius: 5)
                .stroke(LinearGradient(colors: [color, .white, secondary, color], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 3)
                .blur(radius: 1.0)
                .padding(1)
        }
    }

    private func meterPill(_ label: String, _ value: Double, palette p: SettingsPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(label) \(Int((min(max(value, 0), 1) * 100).rounded()))%")
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(p.secondaryText)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.controlFill)
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: geo.size.width * min(max(value, 0), 1))
                }
            }
            .frame(height: 4)
        }
    }
}

// MARK: - 14: Weather

struct WeatherSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var weather = WeatherService.shared
    @State private var cityQuery = ""
    @Environment(\.colorScheme) private var colorScheme

    private var locationModeIndex: Binding<Int> {
        Binding(
            get: {
                switch weather.locationMode {
                case .coreLocation: return 0
                case .automaticIP: return 1
                case .manualCity: return 2
                }
            },
            set: { idx in
                switch idx {
                case 0: weather.useCoreLocation()
                case 1: weather.useAutomaticIPLocation()
                default: weather.locationMode = .manualCity
                }
            }
        )
    }

    private var unitsIndex: Binding<Int> {
        Binding(
            get: { weather.units == .celsius ? 0 : 1 },
            set: { weather.units = ($0 == 0 ? .celsius : .fahrenheit) }
        )
    }

    private var refreshIntervalIndex: Binding<Int> {
        Binding(
            get: {
                if weather.refreshIntervalSeconds <= 1000 { return 0 }
                if weather.refreshIntervalSeconds <= 2000 { return 1 }
                return 2
            },
            set: { idx in
                switch idx {
                case 0: weather.refreshIntervalSeconds = 900
                case 1: weather.refreshIntervalSeconds = 1800
                default: weather.refreshIntervalSeconds = 3600
                }
            }
        )
    }

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Weather", subtitle: "MET Norway primary forecast with Open-Meteo fallback (no API key required).")

            Card(title: "Provider & Forecast") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Active Provider: \(weather.activeProvider.rawValue)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text(statusText)
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.secondaryText)
                    }
                    Spacer()
                    Button("Refresh Now") {
                        weather.fetch(force: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if model.weather.valid {
                    Divider().opacity(p.dividerOpacity)
                    HStack(spacing: 12) {
                        Image(systemName: WeatherIcon.symbol(model.weather.code))
                            .font(.system(size: 26))
                            .foregroundStyle(.yellow)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Int(model.weather.temp.rounded()))\(weather.units.symbol) • \(WeatherIcon.label(model.weather.code))")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(p.primaryText)
                            Text(model.weather.place.isEmpty ? "Current Location" : model.weather.place)
                                .font(.system(size: 11))
                                .foregroundStyle(p.secondaryText)
                        }
                        Spacer()
                    }

                    if !model.weather.hours.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(model.weather.hours.prefix(6)) { hour in
                                VStack(spacing: 4) {
                                    Text(hourLabel(hour.date))
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(p.mutedText)
                                    Image(systemName: WeatherIcon.symbol(hour.code))
                                        .font(.system(size: 14))
                                        .foregroundStyle(p.primaryText)
                                    Text("\(Int(hour.temp.rounded()))\(weather.units.symbol)")
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(p.primaryText)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(p.controlFill))
                            }
                        }
                    }
                }
            }

            Card(title: "Location Mode") {
                SegmentedCards(options: ["My Location", "Automatic IP", "Manual City"], index: locationModeIndex)

                if weather.locationMode == .coreLocation {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(locationPermissionLabel)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(p.primaryText)
                            Text("Requests a single one-shot macOS Location fix for accurate local forecasts.")
                                .font(.system(size: 10))
                                .foregroundStyle(p.mutedText)
                        }
                        Spacer()
                        if weather.locationAuthStatus == .denied || weather.locationAuthStatus == .restricted {
                            Button("Open System Settings") {
                                PermissionsManager.shared.openSystemSettings(for: .location)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Button(weather.locationAuthStatus == .notDetermined ? "Ask My Location" : "Update Location") {
                                weather.requestOneShotLocation()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }

                if weather.locationMode == .manualCity {
                    HStack(spacing: 8) {
                        TextField("Search city (e.g. Tokyo, Oslo, New York)…", text: $cityQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(p.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(p.controlFill))
                            .onSubmit {
                                weather.searchCities(query: cityQuery)
                            }
                        Button("Search") {
                            weather.searchCities(query: cityQuery)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if weather.isSearchingCities {
                        ProgressView().controlSize(.small)
                    }

                    if let selected = weather.selectedCity {
                        Text("Selected City: \(selected.displayName)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.green)
                    }

                    if !weather.searchResults.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(weather.searchResults) { city in
                                Button {
                                    weather.selectCity(city)
                                } label: {
                                    HStack {
                                        Text(city.displayName)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(p.primaryText)
                                        Spacer()
                                        if weather.selectedCity?.id == city.id {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(p.controlFill))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Card(title: "Units & Refresh Interval") {
                Text("Temperature Units").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["Celsius (°C)", "Fahrenheit (°F)"], index: unitsIndex)
                Text("Refresh Interval").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: ["15 min", "30 min", "60 min"], index: refreshIntervalIndex)
            }
        }
    }

    private var locationPermissionLabel: String {
        switch weather.locationAuthStatus {
        case .authorizedAlways, .authorized: return "Location Access Allowed"
        case .denied, .restricted: return "Location Access Denied"
        case .notDetermined: return "Location Not Yet Asked"
        @unknown default: return "Checking Location Status"
        }
    }

    private var statusText: String {
        switch weather.status {
        case .idle: return "Idle"
        case .loading: return "Updating forecast…"
        case .loaded:
            if let date = weather.lastUpdated {
                return "Updated \(RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date()))"
            }
            return "Loaded"
        case .offline: return "Offline — unable to reach forecast server"
        case .error(let msg): return "Error: \(msg)"
        }
    }

    private func hourLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}

// MARK: - 7: Keys & Sound

struct KeysSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject private var michael = Michael.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @State private var sampleText = ""
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Keys & Sound", subtitle: "Mechanical keyboard sounds and Michael typing buddy.")

            Card(title: "Keyboard Sounds") {
                ToggleRow(title: "Keyboard Sounds", subtitle: "A synthesized mechanical click for every key you press", value: $settings.keyboardSoundsEnabled)
                SegmentedCards(options: KeySoundName.all, index: $settings.keySound)
                SliderRow(title: "Key Volume", value: $settings.keyVolume, range: 0...1, leftLabel: "Soft", rightLabel: "Loud") {
                    String(format: "%.0f%%", $0 * 100)
                }
            }

            Card(title: "Michael Typing Buddy") {
                HStack {
                    ToggleRow(title: "Enable Michael", subtitle: "A little companion that bounces along with your typing cadence", value: $settings.michaelEnabled)
                    Spacer()
                    StatusBadge(text: "\(michael.wpm) WPM", color: .accentColor)
                }
                Text("Michael Style").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: MichaelStyleName.all, index: $settings.michaelStyle)
            }

            Card(title: "Permissions & Test Pad") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility & Input Monitoring")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text("Required for global keystrokes outside Needle. Needle never logs or inspects characters.")
                            .font(.system(size: 10))
                            .foregroundStyle(p.secondaryText)
                    }
                    Spacer()
                    let granted = michael.permissionGranted || permissions.accessibility == .granted || permissions.inputMonitoring == .granted
                    StatusBadge(text: granted ? "Allowed" : "Needs Access", color: granted ? .green : .orange)
                }

                HStack(spacing: 10) {
                    Button("Grant Permission") {
                        michael.requestPermission()
                        permissions.refreshAll()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Open Settings") {
                        michael.openPermissionSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                TextField("Type here to test key sounds and live WPM…", text: $sampleText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(p.primaryText)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(p.controlFill))
                    .onChange(of: sampleText) { _, _ in
                        if settings.keyboardSoundsEnabled || settings.michaelEnabled {
                            Michael.shared.registerKeystroke()
                        }
                    }
            }
        }
        .onAppear {
            michael.refreshPermissionStatus()
        }
    }
}

// MARK: - 8: Headphones

struct HeadphonesSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject private var hardware = Hardware.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Headphones", subtitle: "AirPods and Bluetooth audio battery telemetry.")

            Card(title: "When They Connect") {
                ToggleRow(title: "Show in the Island", subtitle: "Display connection moment and battery indicator in the notch island", value: $settings.headphonesShowInIsland)
            }

            Card(title: "In the Player") {
                HStack(spacing: 10) {
                    headphoneStyleCard(index: 0, symbol: "airpodspro", title: "3D", subtitle: "AirPods model turns", palette: p)
                    headphoneStyleCard(index: 1, symbol: "headphones", title: "Simple", subtitle: "A plain symbol", palette: p)
                }
            }

            Card(title: "Connected & Paired Audio Devices") {
                HStack {
                    Text("Live Bluetooth telemetry (values show Unavailable when macOS does not expose them).")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                    Spacer()
                    Button("Scan Now") {
                        hardware.scanDevices(force: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if hardware.headphoneDevices.isEmpty {
                    Text("No Bluetooth headphones detected yet. Connect AirPods or click Scan Now.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.mutedText)
                        .padding(.vertical, 6)
                } else {
                    ForEach(hardware.headphoneDevices) { dev in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: dev.isAirPods ? "airpodspro" : "headphones")
                                    .font(.system(size: 14))
                                    .foregroundStyle(p.primaryText)
                                Text(dev.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(p.primaryText)
                                Spacer()
                                StatusBadge(text: dev.isConnected ? "Connected" : "Paired", color: dev.isConnected ? .green : p.mutedText)
                            }
                            HStack(spacing: 8) {
                                batteryChip("Left", dev.leftBattery, palette: p)
                                batteryChip("Right", dev.rightBattery, palette: p)
                                batteryChip("Case", dev.caseBattery, palette: p)
                                batteryChip("Main", dev.mainBattery, palette: p)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(p.controlFill))
                    }
                }
            }
        }
    }

    private func batteryChip(_ label: String, _ pct: Int?, palette p: SettingsPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(p.mutedText)
            Text(pct.map { "\($0)%" } ?? "Unavailable")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(pct != nil ? p.primaryText : p.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(p.cardBackground))
    }

    private func headphoneStyleCard(index: Int, symbol: String, title: String, subtitle: String, palette p: SettingsPalette) -> some View {
        let selected = settings.headphonesStyle == index
        return Button {
            settings.headphonesStyle = index
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(p.primaryText)
                    .frame(height: 54)
                HStack(spacing: 6) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 11))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 11.5, weight: .semibold))
                        Text(subtitle).font(.system(size: 9.5)).foregroundStyle(p.secondaryText)
                    }
                }
                .foregroundStyle(p.primaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(selected ? p.selectedControlFill : p.controlFill)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? p.selectedControlBorder : p.cardBorder, lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 9: Wallpapers (14 Live Scenes + 96+ Painted Artworks)

struct WallpaperSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @ObservedObject private var store = PaintedWallpaperStore.shared
    @ObservedObject private var liveConfig = LiveWallpaperConfig.shared

    @State private var searchText = ""
    @State private var selectedCategory: PaintedWallpaperCategory? = nil
    @State private var favoritesOnly = false
    @State private var appliedMessage = ""
    @State private var cacheBytes: Int64 = PaintedWallpaper.cacheSizeBytes()
    @Environment(\.colorScheme) private var colorScheme

    private var filteredArtworks: [PaintedWallpaperItem] {
        store.filtered(category: selectedCategory, favoritesOnly: favoritesOnly, search: searchText)
    }

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Wallpapers", subtitle: "14 live animated scenes and \(PaintedWallpaper.count) painted artworks.")

            Card(title: "Wallpaper Controls") {
                ToggleRow(title: "Show Live Wallpaper", value: $settings.liveWallpaperEnabled)
                    .onChange(of: settings.liveWallpaperEnabled) { _, on in
                        if on { settings.paintedWallpaperEnabled = false }
                        DesktopController.shared.refresh()
                    }
                ToggleRow(title: "Show Painted Wallpaper", value: $settings.paintedWallpaperEnabled)
                    .onChange(of: settings.paintedWallpaperEnabled) { _, on in
                        if on { settings.liveWallpaperEnabled = false }
                        DesktopController.shared.refresh()
                    }
                HStack(spacing: 10) {
                    Button("Apply Selected Painted Wallpaper") {
                        applyPainted(settings.paintedWallpaper)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Restore Original Wallpaper") {
                        DesktopController.shared.turnOffWallpapers()
                        appliedMessage = "Restored original macOS wallpaper."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !appliedMessage.isEmpty {
                    Text(appliedMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.green)
                }
            }

            Card(title: "Live Wallpapers (14 Scenes)") {
                SliderRow(
                    title: "Animation Intensity",
                    value: Binding(
                        get: { settings.liveWallpaperIntensity },
                        set: { settings.liveWallpaperIntensity = $0; liveConfig.intensity = $0 }
                    ),
                    range: 0.2...2.0,
                    leftLabel: "Gentle",
                    rightLabel: "Vivid"
                ) {
                    String(format: "%.0f%%", $0 * 100)
                }
                ToggleRow(
                    title: "Music Beat Sync",
                    subtitle: "Pulse live scenes with BeatDetector audio energy",
                    value: Binding(
                        get: { settings.liveWallpaperBeatSync },
                        set: { settings.liveWallpaperBeatSync = $0; liveConfig.beatSync = $0 }
                    )
                )

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 10)], spacing: 10) {
                    ForEach(Array(LiveWallpaperName.all.enumerated()), id: \.offset) { idx, name in
                        let selected = settings.liveWallpaper == idx
                        Button {
                            settings.liveWallpaper = idx
                            settings.liveWallpaperEnabled = true
                            settings.paintedWallpaperEnabled = false
                            settings.desktopStyle = 4
                            DesktopController.shared.refresh()
                        } label: {
                            VStack(spacing: 4) {
                                LiveWallpaperView(
                                    kind: idx,
                                    playing: true,
                                    tint: model.tint,
                                    intensity: settings.liveWallpaperIntensity,
                                    beatSync: settings.liveWallpaperBeatSync
                                )
                                .frame(height: 66)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(selected ? Color.accentColor : p.cardBorder, lineWidth: selected ? 2 : 1)
                                )
                                HStack(spacing: 4) {
                                    Image(systemName: LiveWallpaperName.symbols[idx])
                                        .font(.system(size: 9.5))
                                    Text(name)
                                        .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(selected ? p.primaryText : p.secondaryText)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Card(title: "Painted Wallpapers (\(filteredArtworks.count) of \(PaintedWallpaper.count))") {
                let selectedItem = PaintedWallpaper.item(settings.paintedWallpaper)
                PaintedWallpaperView(index: settings.paintedWallpaper)
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedItem.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("\(selectedItem.category.title) • #\(selectedItem.index + 1)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            Spacer()
                            Button {
                                PaintedWallpaper.toggleFavorite(selectedItem.index)
                            } label: {
                                Image(systemName: store.isFavorite(selectedItem.index) ? "star.fill" : "star")
                                    .font(.system(size: 14))
                                    .foregroundStyle(store.isFavorite(selectedItem.index) ? .yellow : .white)
                                    .padding(6)
                                    .background(Circle().fill(.black.opacity(0.45)))
                            }
                            .buttonStyle(.plain)

                            Button("Apply Wallpaper") {
                                applyPainted(selectedItem.index)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(.white))
                        }
                        .padding(12)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                    }

                HStack(spacing: 8) {
                    TextField("Search painted artworks by title, category, or tag…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(p.controlFill))

                    Toggle("Favorites", isOn: $favoritesOnly)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        categoryChip(title: "All", isSelected: selectedCategory == nil, palette: p) {
                            selectedCategory = nil
                        }
                        ForEach(PaintedWallpaperCategory.allCases) { cat in
                            categoryChip(title: cat.title, isSelected: selectedCategory == cat, palette: p) {
                                selectedCategory = (selectedCategory == cat ? nil : cat)
                            }
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                    ForEach(filteredArtworks) { item in
                        let selected = settings.paintedWallpaper == item.index
                        let isFav = store.isFavorite(id: item.id)
                        Button {
                            settings.paintedWallpaper = item.index
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    PaintedWallpaperView(index: item.index)
                                        .frame(height: 66)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(selected ? Color.accentColor : p.cardBorder, lineWidth: selected ? 2 : 1)
                                        )
                                    Button {
                                        PaintedWallpaper.toggleFavorite(item.index)
                                    } label: {
                                        Image(systemName: isFav ? "star.fill" : "star")
                                            .font(.system(size: 10))
                                            .foregroundStyle(isFav ? .yellow : .white.opacity(0.85))
                                            .padding(4)
                                            .background(Circle().fill(.black.opacity(0.45)))
                                    }
                                    .buttonStyle(.plain)
                                    .padding(4)
                                }
                                Text(item.name)
                                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(p.primaryText)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().opacity(p.dividerOpacity)

                HStack {
                    Text("Retina PNG Cache: \(ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                    Spacer()
                    Button("Clear Cache") {
                        PaintedWallpaper.clearCache()
                        cacheBytes = PaintedWallpaper.cacheSizeBytes()
                        appliedMessage = "Cleared Retina wallpaper cache."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .onAppear {
            cacheBytes = PaintedWallpaper.cacheSizeBytes()
        }
    }

    private func categoryChip(title: String, isSelected: Bool, palette p: SettingsPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isSelected ? p.pillText : p.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(isSelected ? p.pillFill : p.controlFill))
        }
        .buttonStyle(.plain)
    }

    private func applyPainted(_ index: Int) {
        DesktopController.shared.saveOriginalWallpaperIfNeeded()
        settings.paintedWallpaper = index
        settings.liveWallpaperEnabled = false
        settings.paintedWallpaperEnabled = true
        DesktopController.shared.refresh()
        if let url = PaintedWallpaper.saveAsWallpaper(index: index), let screen = NSScreen.main {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
        cacheBytes = PaintedWallpaper.cacheSizeBytes()
        appliedMessage = "Set \(PaintedWallpaper.name(index)) as your desktop wallpaper."
    }
}

// MARK: - 15: Listening Diary

struct DiarySettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject private var diary = Diary.shared
    @State private var query = ""
    @State private var dateFilter: DiaryDateFilter = .all
    @State private var confirmClear = false
    @State private var exportMessage = ""
    @Environment(\.colorScheme) private var colorScheme

    private let retentionOptions: [(String, Int)] = [
        ("Forever", 0),
        ("7 days", 7),
        ("30 days", 30),
        ("90 days", 90)
    ]

    private var retentionIndex: Binding<Int> {
        Binding(
            get: {
                retentionOptions.firstIndex(where: { $0.1 == settings.diaryRetentionDays }) ?? 0
            },
            set: { idx in
                let days = retentionOptions[idx].1
                settings.diaryRetentionDays = days
                if days > 0 {
                    diary.pruneOlderThan(days: days)
                }
            }
        )
    }

    private var filteredEntries: [Diary.Entry] {
        diary.search(query: query, dateFilter: dateFilter)
    }

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        let totalTime = diary.totalListeningSeconds(filter: dateFilter)
        let topArtists = diary.topArtists(limit: 4, filter: dateFilter)
        let topTracks = diary.topTracks(limit: 4, filter: dateFilter)

        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Listening Diary", subtitle: "Your private local listening log. Never leaves this Mac.")

            Card {
                ToggleRow(title: "Enable Listening Diary", subtitle: "Record played tracks and listening duration locally", value: $settings.diaryEnabled)
                Text("Retention Policy").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                SegmentedCards(options: retentionOptions.map(\.0), index: retentionIndex)
            }

            Card(title: "Filter & Export") {
                TextField("Search tracks, artists, albums, or player…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(p.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(p.controlFill))

                SegmentedCards(
                    options: DiaryDateFilter.allCases.map(\.title),
                    index: Binding(
                        get: { DiaryDateFilter.allCases.firstIndex(of: dateFilter) ?? 3 },
                        set: { dateFilter = DiaryDateFilter.allCases[$0] }
                    )
                )

                HStack(spacing: 10) {
                    Button("Export JSON") { exportJSON() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Export CSV") { exportCSV() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                    Button("Clear All History") {
                        confirmClear = true
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .controlSize(.small)
                }

                if !exportMessage.isEmpty {
                    Text(exportMessage)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.green)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Card(title: "Total Tracks") {
                    Text("\(filteredEntries.count)")
                        .font(.system(size: 24, weight: .bold).monospacedDigit())
                        .foregroundStyle(p.primaryText)
                    Text(dateFilter.title)
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                }
                Card(title: "Total Listening Time") {
                    Text(formatDurationLong(totalTime))
                        .font(.system(size: 24, weight: .bold).monospacedDigit())
                        .foregroundStyle(p.primaryText)
                    Text("Active playback logged")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                }
                Card(title: "Top Artists") {
                    if topArtists.isEmpty {
                        Text("No listening stats yet").font(.system(size: 11)).foregroundStyle(p.mutedText)
                    } else {
                        ForEach(Array(topArtists.enumerated()), id: \.offset) { idx, item in
                            HStack {
                                Text("\(idx + 1). \(item.artist)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(p.primaryText)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(item.count)×")
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(p.secondaryText)
                            }
                        }
                    }
                }
                Card(title: "Top Tracks") {
                    if topTracks.isEmpty {
                        Text("No listening stats yet").font(.system(size: 11)).foregroundStyle(p.mutedText)
                    } else {
                        ForEach(Array(topTracks.enumerated()), id: \.offset) { idx, item in
                            HStack {
                                Text("\(idx + 1). \(item.title)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(p.primaryText)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(item.count)×")
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(p.secondaryText)
                            }
                        }
                    }
                }
            }

            Card(title: "History (\(filteredEntries.count))") {
                if filteredEntries.isEmpty {
                    Text("No entries match your filter yet.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.mutedText)
                } else {
                    ForEach(filteredEntries.prefix(120)) { entry in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(p.primaryText)
                                    .lineLimit(1)
                                Text("\(entry.artist)\(entry.album.isEmpty ? "" : " • \(entry.album)")")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(p.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(entryDateLabel(entry.date))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(p.mutedText)
                                Text("\(entry.source.capitalized) • \(Fmt.time(entry.durationListened > 0 ? entry.durationListened : entry.trackDuration))")
                                    .font(.system(size: 9.5).monospacedDigit())
                                    .foregroundStyle(p.secondaryText)
                            }
                            Button {
                                diary.deleteEntry(id: entry.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                            .help("Delete entry")
                        }
                        .padding(.vertical, 4)
                        Divider().opacity(p.dividerOpacity)
                    }
                }
            }
        }
        .alert("Clear Listening Diary?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear All History", role: .destructive) {
                diary.clear()
                exportMessage = "Cleared all diary entries."
            }
        } message: {
            Text("This permanently removes all locally recorded tracks from NotchGroove.")
        }
    }

    private func exportJSON() {
        guard let data = diary.exportJSON() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "needle-listening-diary.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
            exportMessage = "Exported JSON to \(url.lastPathComponent)."
        }
    }

    private func exportCSV() {
        let csv = diary.exportCSV()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "needle-listening-diary.csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? csv.write(to: url, atomically: true, encoding: .utf8)
            exportMessage = "Exported CSV to \(url.lastPathComponent)."
        }
    }

    private func formatDurationLong(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    private func entryDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }
}

// MARK: - 10: Face Unlock

struct FaceUnlockSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject private var face = FaceUnlock.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Face Unlock (Beta)", subtitle: "On-device Vision FeaturePrint matching for Needle's lock overlay.")

            NoticeBanner(symbol: "exclamationmark.shield.fill", text: FaceUnlock.experimentalDisclaimer, tint: .orange)

            Card {
                ToggleRow(title: "Enable Face Unlock", subtitle: "Camera images never leave this Mac and are never saved to disk", value: $settings.faceUnlock)
                ToggleRow(title: "Quiet Mode", subtitle: "Verify silently without showing the floating camera ring", value: $settings.faceQuiet)
            }

            Card(title: "Vision FeaturePrint Enrollment & Verification") {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(face.enrolled ? "Enrolled in Keychain" : "Not Enrolled")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text(face.status)
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.secondaryText)
                    }
                    Spacer()
                    if face.similarityScore > 0 {
                        StatusBadge(
                            text: String(format: "Similarity %.0f%%", face.similarityScore * 100),
                            color: face.isMatched ? .green : .orange
                        )
                    } else {
                        StatusBadge(
                            text: face.enrolled ? "Keychain Stored" : "Empty",
                            color: face.enrolled ? .green : p.mutedText
                        )
                    }
                }

                if let err = face.errorMessage, !err.isEmpty {
                    Text(err)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }

                HStack(spacing: 10) {
                    Button("Enroll Face") {
                        face.enroll()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Verify Face") {
                        settings.faceUnlock = true
                        face.begin()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!face.enrolled)

                    Button("Forget Face") {
                        face.forgetFace()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .controlSize(.small)
                    .disabled(!face.enrolled)
                }
            }
        }
    }
}

// MARK: - 16: Appearance

struct AppearanceSettings: View {
    @ObservedObject var settings: Settings
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        let systemReduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Appearance", subtitle: "Theme mode, island glass translucency, and motion accessibility.")

            Card(title: "Window Appearance") {
                SegmentedCards(options: ["Dark", "Light", "Automatic"], index: $settings.appearanceMode)
            }

            Card(title: "Island Glass & Transparency") {
                SegmentedCards(options: ["Black", "Glass"], index: $settings.islandLook)
                if settings.islandLook == 1 {
                    SliderRow(title: "Glass Transparency", value: $settings.islandGlassTint, range: 0...1, leftLabel: "Clear", rightLabel: "Deep") {
                        String(format: "%.0f%%", $0 * 100)
                    }
                }
                SliderRow(title: "Island Opacity", value: $settings.islandOpacity, range: 0.45...1.0, leftLabel: "Translucent", rightLabel: "Opaque") {
                    String(format: "%.0f%%", $0 * 100)
                }
            }

            Card(title: "Motion & Reduce Motion") {
                SliderRow(title: "Global Animation Intensity", value: $settings.animationIntensity, range: 0.0...1.5, leftLabel: "Minimal", rightLabel: "Lush") {
                    String(format: "%.0f%%", $0 * 100)
                }
                ToggleRow(
                    title: "Reduce Motion Override",
                    subtitle: "Dampens springs, parallax, and live animation frame rates across NotchGroove",
                    value: $settings.reduceMotionOverride
                )
                HStack {
                    Text("macOS System Reduce Motion")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.secondaryText)
                    Spacer()
                    StatusBadge(
                        text: systemReduce ? "Enabled in System Settings" : "Off in System Settings",
                        color: systemReduce ? .orange : .green
                    )
                }
                HStack {
                    Text("Effective NotchGroove Motion Mode")
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.secondaryText)
                    Spacer()
                    StatusBadge(
                        text: settings.effectiveReduceMotion ? "Reduced Motion Active" : "Full Motion",
                        color: settings.effectiveReduceMotion ? .orange : .accentColor
                    )
                }
            }
        }
    }
}

// MARK: - 17: Privacy & Permissions

struct PrivacySettings: View {
    @ObservedObject private var permissions = PermissionsManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SettingsTitle(title: "Privacy", subtitle: "Live macOS permission status and NotchGroove's local-first guarantees.")
                Spacer()
                Button("Refresh Status") {
                    permissions.refreshAll()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Card(title: "macOS Permissions (8 Domains)") {
                ForEach(Array(permissions.items.enumerated()), id: \.element.id) { idx, item in
                    HStack(spacing: 10) {
                        Image(systemName: item.kind.systemImage)
                            .font(.system(size: 13))
                            .foregroundStyle(p.secondaryText)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.kind.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(p.primaryText)
                            Text(item.detail)
                                .font(.system(size: 10))
                                .foregroundStyle(p.mutedText)
                        }
                        Spacer()
                        StatusBadge(text: item.state.label, color: color(for: item.state))

                        if item.state == .notDetermined {
                            Button("Request") {
                                permissions.request(item.kind)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        } else if item.state == .denied || item.state == .restricted {
                            Button("System Settings") {
                                permissions.openSystemSettings(for: item.kind)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        } else {
                            Button("Open Settings") {
                                permissions.openSystemSettings(for: item.kind)
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 10))
                        }
                    }
                    .padding(.vertical, 3)
                    if idx < permissions.items.count - 1 {
                        Divider().opacity(p.dividerOpacity)
                    }
                }
            }

            Card(title: "Local-First Privacy Policy") {
                VStack(alignment: .leading, spacing: 6) {
                    policyLine("Zero accounts, zero analytics, zero third-party tracking SDKs.", palette: p)
                    policyLine("Listening Diary and cached lyrics are stored locally inside your Mac's Application Support folder.", palette: p)
                    policyLine("Beat Glow audio buffers are analyzed in RAM and discarded immediately — never recorded to disk.", palette: p)
                    policyLine("Location requests are one-shot only (never continuous background tracking) for MET Norway & Open-Meteo weather.", palette: p)
                }
            }
        }
        .onAppear {
            permissions.refreshAll()
        }
    }

    private func policyLine(_ text: String, palette p: SettingsPalette) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 11))
                .foregroundStyle(.green)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(p.secondaryText)
        }
    }

    private func color(for state: NeedlePermissionState) -> Color {
        switch state {
        case .granted: return .green
        case .notDetermined: return .orange
        case .denied, .restricted: return .red
        case .unavailable: return .gray
        }
    }
}

// MARK: - 18: Updates

struct UpdatesSettings: View {
    @ObservedObject private var updates = UpdateManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "Updates", subtitle: "Version checks, downloads, and release notes.")

            Card(title: "Software Update") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NotchGroove \(updates.currentVersion) (Build \(updates.currentBuild))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text(updates.statusMessage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.secondaryText)
                        if let checked = updates.lastChecked {
                            Text("Last checked \(RelativeDateTimeFormatter().localizedString(for: checked, relativeTo: Date()))")
                                .font(.system(size: 9.5))
                                .foregroundStyle(p.mutedText)
                        }
                    }
                    Spacer()
                    Button(updates.isChecking ? "Checking…" : "Check for Updates") {
                        updates.checkForUpdates()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(updates.isChecking)
                }

                ToggleRow(title: "Automatic Updates", subtitle: "Check for new releases silently in the background", value: $updates.automaticUpdates)

                if updates.isDownloading {
                    ProgressView(value: updates.downloadProgress) {
                        Text("Downloading update… \(Int((updates.downloadProgress * 100).rounded()))%")
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.secondaryText)
                    }
                }

                HStack(spacing: 10) {
                    if updates.updateAvailable && updates.preparedInstallerURL == nil {
                        Button("Download Update") {
                            updates.downloadAndPrepareUpdate()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(updates.isDownloading)
                    }
                    if updates.preparedInstallerURL != nil {
                        Button("Install & Restart") {
                            updates.relaunchApp()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }

            Card(title: "Release Notes") {
                ForEach(Array(updates.releaseNotes.enumerated()), id: \.element.id) { idx, note in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("v\(note.version) — \(note.title)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(p.primaryText)
                            Spacer()
                            Text(note.date)
                                .font(.system(size: 10))
                                .foregroundStyle(p.mutedText)
                        }
                        ForEach(note.highlights, id: \.self) { bullet in
                            HStack(alignment: .top, spacing: 6) {
                                Text("•").foregroundStyle(p.mutedText)
                                Text(bullet)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(p.secondaryText)
                            }
                        }
                    }
                    if idx < updates.releaseNotes.count - 1 {
                        Divider().opacity(p.dividerOpacity).padding(.vertical, 4)
                    }
                }
            }
        }
    }
}

// MARK: - 11: General

struct GeneralSettings: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model: AppModel
    @State private var showResetConfirm = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let p = SettingsPalette(colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            SettingsTitle(title: "General", subtitle: "Startup behavior, onboarding tour, and reset.")

            Card(title: "Startup") {
                ToggleRow(title: "Launch at Login", subtitle: "So the island is always ready when you sign in", value: $settings.launchAtLogin)
                ToggleRow(title: "Start Minimized", subtitle: "Keep NotchGroove in the menu bar & notch without opening Settings on launch", value: $settings.startMinimized)
                Button("Open Setup Tour…") {
                    SetupWindowController.shared.show()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Card(title: "About & Actions") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NotchGroove for macOS")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(p.primaryText)
                        Text("Version \(UpdateManager.shared.currentVersion) (Build \(UpdateManager.shared.currentBuild))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(p.secondaryText)
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    Button("Reset All Settings") {
                        showResetConfirm = true
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .controlSize(.small)

                    Spacer()

                    Button("Quit NotchGroove") {
                        NSApp.terminate(nil)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .controlSize(.small)
                }
            }
        }
        .alert("Reset All Settings?", isPresented: $showResetConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset to Defaults", role: .destructive) {
                settings.resetToDefaults()
                LyricCustomization.shared.reset()
            }
        } message: {
            Text("This restores all NotchGroove preferences to their factory defaults. Your Listening Diary is preserved.")
        }
    }
}
