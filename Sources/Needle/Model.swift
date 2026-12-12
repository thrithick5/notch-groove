import AppKit
import Combine
import SwiftUI

// MARK: - Now playing

enum MusicSource: String, Codable {
    case spotify, music, browser, none

    var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .music: return "Apple Music"
        case .browser: return "Browser"
        case .none: return "None"
        }
    }
}

struct Track: Equatable {
    var title = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    var position: Double = 0
    var isPlaying = false
    var source: MusicSource = .none
    var artwork: NSImage?
    var artKey = ""
    var artURL = ""
    var isExplicit = false
    var sourceName = ""

    var isEmpty: Bool { title.isEmpty || source == .none }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    static let none = Track()

    static func == (a: Track, b: Track) -> Bool {
        a.title == b.title && a.artist == b.artist && a.album == b.album
            && a.duration == b.duration && a.position == b.position
            && a.isPlaying == b.isPlaying && a.source == b.source && a.artKey == b.artKey
            && a.artURL == b.artURL && a.isExplicit == b.isExplicit && a.sourceName == b.sourceName
    }
}

// MARK: - Lyrics

struct LyricWord: Identifiable, Equatable {
    let id = UUID()
    var time: Double
    var text: String
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    var time: Double
    var end: Double
    var text: String
    var words: [LyricWord]
}

// MARK: - Weather

struct WeatherHour: Identifiable {
    let id = UUID()
    var date: Date
    var temp: Double
    var code: Int
}

struct WeatherSnapshot {
    var temp: Double = 0
    var code: Int = 0
    var place: String = ""
    var hours: [WeatherHour] = []
    var valid = false

    static let empty = WeatherSnapshot()
}

// MARK: - AirPods / Output Devices

struct AudioDeviceBattery: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var percent: Int
}

// MARK: - Island Tasks & Calendar

struct IslandTask: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var completed: Bool = false
    var createdAt: Date = Date()
}

struct CalendarDayEvent: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var timeLabel: String
    var colorHex: String = "#5E9EFF"
}

// MARK: - Settings

final class Settings: ObservableObject {
    static let shared = Settings()
    private let d: UserDefaults

    // Island core
    @Published var islandEnabled: Bool { didSet { d.set(islandEnabled, forKey: "islandEnabled") } }
    @Published var islandDisplay: Int { didSet { d.set(islandDisplay, forKey: "islandDisplay") } }
    @Published var hoverPeek: Bool { didSet { d.set(hoverPeek, forKey: "hoverPeek") } }
    @Published var islandSizeMode: Int { didSet { d.set(islandSizeMode, forKey: "islandSizeMode") } } // 0: Compact, 1: Big
    @Published var islandScale: Double { didSet { d.set(islandScale, forKey: "islandScale") } }
    @Published var islandLook: Int { didSet { d.set(islandLook, forKey: "islandLook") } } // 0: Black, 1: Glass
    @Published var islandGlassTint: Double { didSet { d.set(islandGlassTint, forKey: "islandGlassTint") } } // 0: Clear .. 1: Dark
    @Published var islandByNotch: Int { didSet { d.set(islandByNotch, forKey: "islandByNotch") } } // 0: Vinyl, 1: Cover
    @Published var islandCoverStyle: Int { didSet { d.set(islandCoverStyle, forKey: "islandCoverStyle") } } // 0: Big Cover, 1: Small Vinyl
    @Published var islandLeftButton: Int { didSet { d.set(islandLeftButton, forKey: "islandLeftButton") } } // 0: Heart, 1: Output
    @Published var islandShape: Int { didSet { d.set(islandShape, forKey: "islandShape") } } // 0: Classic, 1: Floating
    @Published var islandOnTop: Int { didSet { d.set(islandOnTop, forKey: "islandOnTop") } } // 0: Island, 1: Apps
    @Published var islandWidthScale: Double { didSet { d.set(islandWidthScale, forKey: "islandWidthScale") } }
    @Published var islandHeightScale: Double { didSet { d.set(islandHeightScale, forKey: "islandHeightScale") } }
    @Published var islandPositionOffset: Double { didSet { d.set(islandPositionOffset, forKey: "islandPositionOffset") } }
    @Published var islandOpacity: Double { didSet { d.set(islandOpacity, forKey: "islandOpacity") } }
    @Published var islandCornerRadius: Double { didSet { d.set(islandCornerRadius, forKey: "islandCornerRadius") } }
    @Published var islandAnimationIntensity: Double { didSet { d.set(islandAnimationIntensity, forKey: "islandAnimationIntensity") } }

    // Island pages & moments
    @Published var islandShowsWeather: Bool { didSet { d.set(islandShowsWeather, forKey: "islandShowsWeather") } }
    @Published var islandWeatherWhenNothingPlays: Bool { didSet { d.set(islandWeatherWhenNothingPlays, forKey: "islandWeatherWhenNothingPlays") } }
    @Published var islandShowsTimer: Bool { didSet { d.set(islandShowsTimer, forKey: "islandShowsTimer") } }
    @Published var islandShowsNotes: Bool { didSet { d.set(islandShowsNotes, forKey: "islandShowsNotes") } }
    @Published var islandShowsTasks: Bool { didSet { d.set(islandShowsTasks, forKey: "islandShowsTasks") } }
    @Published var islandShowsCalendar: Bool { didSet { d.set(islandShowsCalendar, forKey: "islandShowsCalendar") } }
    @Published var islandShowsDevices: Bool { didSet { d.set(islandShowsDevices, forKey: "islandShowsDevices") } }
    @Published var islandShowsSliders: Bool { didSet { d.set(islandShowsSliders, forKey: "islandShowsSliders") } }
    @Published var islandVideosInBrowser: Bool { didSet { d.set(islandVideosInBrowser, forKey: "islandVideosInBrowser") } }
    @Published var islandMomentVolumeBrightness: Bool { didSet { d.set(islandMomentVolumeBrightness, forKey: "islandMomentVolumeBrightness") } }
    @Published var edgeVolumeBrightnessHUD: Bool { didSet { d.set(edgeVolumeBrightnessHUD, forKey: "edgeVolumeBrightnessHUD") } }
    @Published var islandMomentFocus: Bool { didSet { d.set(islandMomentFocus, forKey: "islandMomentFocus") } }
    @Published var islandMomentCharging: Bool { didSet { d.set(islandMomentCharging, forKey: "islandMomentCharging") } }

    // Lock screen
    @Published var lockOverlayEnabled: Bool { didSet { d.set(lockOverlayEnabled, forKey: "lockOverlayEnabled") } }
    @Published var lockRecordEnabled: Bool { didSet { d.set(lockRecordEnabled, forKey: "lockRecordEnabled") } }
    @Published var lockGlassStyle: Int { didSet { d.set(lockGlassStyle, forKey: "lockGlassStyle") } } // 0: Liquid, 1: Frosted, 2: Dark
    @Published var lockLeftButton: Int { didSet { d.set(lockLeftButton, forKey: "lockLeftButton") } } // 0: Heart, 1: Output
    @Published var lockLayoutStyle: Int { didSet { d.set(lockLayoutStyle, forKey: "lockLayoutStyle") } } // 0: Mural, 1: Cover
    @Published var clockStyle: Int { didSet { d.set(clockStyle, forKey: "clockStyle") } }
    @Published var clockGlass: Bool { didSet { d.set(clockGlass, forKey: "clockGlass") } }
    @Published var bigCover: Bool { didSet { d.set(bigCover, forKey: "bigCover") } }

    // Desktop (0: Turntable, 1: Sleeve, 2: Aura, 3: Lyrics, 4: Live)
    @Published var desktopEnabled: Bool { didSet { d.set(desktopEnabled, forKey: "desktopEnabled") } }
    @Published var desktopStyle: Int { didSet { d.set(desktopStyle, forKey: "desktopStyle") } }
    @Published var desktopDisplay: Int { didSet { d.set(desktopDisplay, forKey: "desktopDisplay") } }
    @Published var desktopSize: Double { didSet { d.set(desktopSize, forKey: "desktopSize") } }
    @Published var desktopPositionX: Double { didSet { d.set(desktopPositionX, forKey: "desktopPositionX") } }
    @Published var desktopPositionY: Double { didSet { d.set(desktopPositionY, forKey: "desktopPositionY") } }

    // Beat Glow (0: Rim, 1: Edges, 2: Corners, 3: Sides, 4: Island Rim)
    @Published var beatGlow: Bool { didSet { d.set(beatGlow, forKey: "beatGlow") } }
    @Published var beatGlowStyle: Int { didSet { d.set(beatGlowStyle, forKey: "beatGlowStyle") } }
    @Published var beatGlowThickness: Double { didSet { d.set(beatGlowThickness, forKey: "beatGlowThickness") } }
    @Published var beatGlowBrightness: Double { didSet { d.set(beatGlowBrightness, forKey: "beatGlowBrightness") } }
    @Published var beatGlowMotion: Int { didSet { d.set(beatGlowMotion, forKey: "beatGlowMotion") } } // 0: To the Beat, 1: Steady
    @Published var beatGlowColorMode: Int { didSet { d.set(beatGlowColorMode, forKey: "beatGlowColorMode") } } // 0: From the Album, 1: My Own
    @Published var beatGlowHex: String { didSet { d.set(beatGlowHex, forKey: "beatGlowHex") } }
    @Published var beatGlowOnLockScreen: Bool { didSet { d.set(beatGlowOnLockScreen, forKey: "beatGlowOnLockScreen") } }
    @Published var beatGlowSpeed: Double { didSet { d.set(beatGlowSpeed, forKey: "beatGlowSpeed") } }
    @Published var beatGlowSensitivity: Double { didSet { d.set(beatGlowSensitivity, forKey: "beatGlowSensitivity") } }
    @Published var beatGlowDisplay: Int { didSet { d.set(beatGlowDisplay, forKey: "beatGlowDisplay") } }
    @Published var beatGlowOverApps: Bool { didSet { d.set(beatGlowOverApps, forKey: "beatGlowOverApps") } }

    // Lyrics (0..13: Lines..Wave)
    @Published var lyricStyle: Int { didSet { d.set(lyricStyle, forKey: "lyricStyle") } }
    @Published var lyricBackground: Int { didSet { d.set(lyricBackground, forKey: "lyricBackground") } } // 0: Black, 1: White, 2: Cover, 3: Aura, 4: Live
    @Published var lyricsOnDesktop: Bool { didSet { d.set(lyricsOnDesktop, forKey: "lyricsOnDesktop") } }
    @Published var lyricsOnLock: Bool { didSet { d.set(lyricsOnLock, forKey: "lyricsOnLock") } }
    @Published var lyricKeepScreenOn: Bool { didSet { d.set(lyricKeepScreenOn, forKey: "lyricKeepScreenOn") } }
    @Published var lyricColorMode: Int { didSet { d.set(lyricColorMode, forKey: "lyricColorMode") } }
    @Published var lyricHex: String { didSet { d.set(lyricHex, forKey: "lyricHex") } }
    @Published var lyricScatter: Double { didSet { d.set(lyricScatter, forKey: "lyricScatter") } }
    @Published var lyricCoverInsideWords: Bool { didSet { d.set(lyricCoverInsideWords, forKey: "lyricCoverInsideWords") } }
    @Published var lyricFontFamily: Int { didSet { d.set(lyricFontFamily, forKey: "lyricFontFamily") } }
    @Published var lyricFontSize: Double { didSet { d.set(lyricFontSize, forKey: "lyricFontSize") } }
    @Published var lyricFontWeight: Int { didSet { d.set(lyricFontWeight, forKey: "lyricFontWeight") } }
    @Published var lyricAlignment: Int { didSet { d.set(lyricAlignment, forKey: "lyricAlignment") } }
    @Published var lyricLineSpacing: Double { didSet { d.set(lyricLineSpacing, forKey: "lyricLineSpacing") } }
    @Published var lyricWordSpacing: Double { didSet { d.set(lyricWordSpacing, forKey: "lyricWordSpacing") } }
    @Published var lyricLetterSpacing: Double { didSet { d.set(lyricLetterSpacing, forKey: "lyricLetterSpacing") } }
    @Published var lyricAnimationSpeed: Double { didSet { d.set(lyricAnimationSpeed, forKey: "lyricAnimationSpeed") } }
    @Published var lyricRotation: Double { didSet { d.set(lyricRotation, forKey: "lyricRotation") } }
    @Published var lyricBackgroundOpacity: Double { didSet { d.set(lyricBackgroundOpacity, forKey: "lyricBackgroundOpacity") } }
    @Published var lyricDisplay: Int { didSet { d.set(lyricDisplay, forKey: "lyricDisplay") } }

    // Sound Equalizer (Sub, Low, Mid, Presence, Air in dB: -12...12)
    @Published var eqEnabled: Bool { didSet { d.set(eqEnabled, forKey: "eqEnabled") } }
    @Published var eqBands: [Double] { didSet { d.set(eqBands, forKey: "eqBands") } }

    // Desktop art
    @Published var liveWallpaper: Int { didSet { d.set(liveWallpaper, forKey: "liveWallpaper") } }
    @Published var liveWallpaperEnabled: Bool { didSet { d.set(liveWallpaperEnabled, forKey: "liveWallpaperEnabled") } }
    @Published var liveWallpaperIntensity: Double { didSet { d.set(liveWallpaperIntensity, forKey: "liveWallpaperIntensity") } }
    @Published var liveWallpaperBeatSync: Bool { didSet { d.set(liveWallpaperBeatSync, forKey: "liveWallpaperBeatSync") } }
    @Published var paintedWallpaper: Int { didSet { d.set(paintedWallpaper, forKey: "paintedWallpaper") } }
    @Published var paintedWallpaperEnabled: Bool { didSet { d.set(paintedWallpaperEnabled, forKey: "paintedWallpaperEnabled") } }

    // Keys / Michael
    @Published var keyboardSoundsEnabled: Bool { didSet { d.set(keyboardSoundsEnabled, forKey: "keyboardSoundsEnabled") } }
    @Published var michaelEnabled: Bool { didSet { d.set(michaelEnabled, forKey: "michaelEnabled") } }
    @Published var michaelStyle: Int { didSet { d.set(michaelStyle, forKey: "michaelStyle") } }
    @Published var keySound: Int { didSet { d.set(keySound, forKey: "keySound") } }
    @Published var keyVolume: Double { didSet { d.set(keyVolume, forKey: "keyVolume") } }

    // Headphones
    @Published var headphonesShowInIsland: Bool { didSet { d.set(headphonesShowInIsland, forKey: "headphonesShowInIsland") } }
    @Published var headphonesStyle: Int { didSet { d.set(headphonesStyle, forKey: "headphonesStyle") } } // 0: 3D, 1: Simple

    // Face unlock
    @Published var faceUnlock: Bool { didSet { d.set(faceUnlock, forKey: "faceUnlock") } }
    @Published var faceQuiet: Bool { didSet { d.set(faceQuiet, forKey: "faceQuiet") } }

    // Music
    @Published var musicApp: Int { didSet { d.set(musicApp, forKey: "musicApp") } }

    // General & Appearance
    @Published var showOnAllDisplays: Bool { didSet { d.set(showOnAllDisplays, forKey: "showOnAllDisplays") } }
    @Published var diaryEnabled: Bool { didSet { d.set(diaryEnabled, forKey: "diaryEnabled") } }
    @Published var diaryRetentionDays: Int { didSet { d.set(diaryRetentionDays, forKey: "diaryRetentionDays") } }
    @Published var launchAtLogin: Bool { didSet { d.set(launchAtLogin, forKey: "launchAtLogin") } }
    @Published var startMinimized: Bool { didSet { d.set(startMinimized, forKey: "startMinimized") } }
    @Published var appearanceMode: Int { didSet { d.set(appearanceMode, forKey: "appearanceMode") } } // 0: Dark, 1: Light, 2: Automatic
    @Published var reduceMotionOverride: Bool { didSet { d.set(reduceMotionOverride, forKey: "reduceMotionOverride") } }
    @Published var animationIntensity: Double { didSet { d.set(animationIntensity, forKey: "animationIntensity") } }

    init(defaults: UserDefaults = .standard) {
        self.d = defaults

        islandEnabled = d.object(forKey: "islandEnabled") as? Bool ?? true
        islandDisplay = d.object(forKey: "islandDisplay") as? Int ?? 0
        hoverPeek = d.object(forKey: "hoverPeek") as? Bool ?? true
        islandSizeMode = d.object(forKey: "islandSizeMode") as? Int ?? 0
        islandScale = d.object(forKey: "islandScale") as? Double ?? 1.0
        islandLook = d.object(forKey: "islandLook") as? Int ?? 0
        islandGlassTint = d.object(forKey: "islandGlassTint") as? Double ?? 0.35
        islandByNotch = d.object(forKey: "islandByNotch") as? Int ?? 0
        islandCoverStyle = d.object(forKey: "islandCoverStyle") as? Int ?? 0
        islandLeftButton = d.object(forKey: "islandLeftButton") as? Int ?? 0
        islandShape = d.object(forKey: "islandShape") as? Int ?? 0
        islandOnTop = d.object(forKey: "islandOnTop") as? Int ?? 0
        islandWidthScale = d.object(forKey: "islandWidthScale") as? Double ?? 1.0
        islandHeightScale = d.object(forKey: "islandHeightScale") as? Double ?? 1.0
        islandPositionOffset = d.object(forKey: "islandPositionOffset") as? Double ?? 0.0
        islandOpacity = d.object(forKey: "islandOpacity") as? Double ?? 0.96
        islandCornerRadius = d.object(forKey: "islandCornerRadius") as? Double ?? 22.0
        islandAnimationIntensity = d.object(forKey: "islandAnimationIntensity") as? Double ?? 1.0

        islandShowsWeather = d.object(forKey: "islandShowsWeather") as? Bool ?? true
        islandWeatherWhenNothingPlays = d.object(forKey: "islandWeatherWhenNothingPlays") as? Bool ?? false
        islandShowsTimer = d.object(forKey: "islandShowsTimer") as? Bool ?? true
        islandShowsNotes = d.object(forKey: "islandShowsNotes") as? Bool ?? true
        islandShowsTasks = d.object(forKey: "islandShowsTasks") as? Bool ?? true
        islandShowsCalendar = d.object(forKey: "islandShowsCalendar") as? Bool ?? true
        islandShowsDevices = d.object(forKey: "islandShowsDevices") as? Bool ?? true
        islandShowsSliders = d.object(forKey: "islandShowsSliders") as? Bool ?? false
        islandVideosInBrowser = d.object(forKey: "islandVideosInBrowser") as? Bool ?? false
        islandMomentVolumeBrightness = d.object(forKey: "islandMomentVolumeBrightness") as? Bool ?? false
        edgeVolumeBrightnessHUD = d.object(forKey: "edgeVolumeBrightnessHUD") as? Bool ?? false
        islandMomentFocus = d.object(forKey: "islandMomentFocus") as? Bool ?? true
        islandMomentCharging = d.object(forKey: "islandMomentCharging") as? Bool ?? true

        lockOverlayEnabled = d.object(forKey: "lockOverlayEnabled") as? Bool ?? true
        lockRecordEnabled = d.object(forKey: "lockRecordEnabled") as? Bool ?? true
        lockGlassStyle = d.object(forKey: "lockGlassStyle") as? Int ?? 0
        lockLeftButton = d.object(forKey: "lockLeftButton") as? Int ?? 0
        lockLayoutStyle = d.object(forKey: "lockLayoutStyle") as? Int ?? 0
        clockStyle = d.object(forKey: "clockStyle") as? Int ?? 0
        clockGlass = d.object(forKey: "clockGlass") as? Bool ?? false
        bigCover = d.object(forKey: "bigCover") as? Bool ?? true

        desktopEnabled = d.object(forKey: "desktopEnabled") as? Bool ?? true
        desktopStyle = d.object(forKey: "desktopStyle") as? Int ?? 0
        desktopDisplay = d.object(forKey: "desktopDisplay") as? Int ?? 0
        desktopSize = d.object(forKey: "desktopSize") as? Double ?? 1.0
        desktopPositionX = d.object(forKey: "desktopPositionX") as? Double ?? 0.0
        desktopPositionY = d.object(forKey: "desktopPositionY") as? Double ?? 0.0

        beatGlow = d.object(forKey: "beatGlow") as? Bool ?? true
        beatGlowStyle = d.object(forKey: "beatGlowStyle") as? Int ?? 0
        beatGlowThickness = d.object(forKey: "beatGlowThickness") as? Double ?? 0.45
        beatGlowBrightness = d.object(forKey: "beatGlowBrightness") as? Double ?? 0.75
        beatGlowMotion = d.object(forKey: "beatGlowMotion") as? Int ?? 0
        beatGlowColorMode = d.object(forKey: "beatGlowColorMode") as? Int ?? 0
        beatGlowHex = d.object(forKey: "beatGlowHex") as? String ?? "#FFFFFF"
        beatGlowOnLockScreen = d.object(forKey: "beatGlowOnLockScreen") as? Bool ?? true
        beatGlowSpeed = d.object(forKey: "beatGlowSpeed") as? Double ?? 1.0
        beatGlowSensitivity = d.object(forKey: "beatGlowSensitivity") as? Double ?? 1.0
        beatGlowDisplay = d.object(forKey: "beatGlowDisplay") as? Int ?? 0
        beatGlowOverApps = d.object(forKey: "beatGlowOverApps") as? Bool ?? true

        lyricStyle = d.object(forKey: "lyricStyle") as? Int ?? 0
        lyricBackground = d.object(forKey: "lyricBackground") as? Int ?? 0
        lyricsOnDesktop = d.object(forKey: "lyricsOnDesktop") as? Bool ?? false
        lyricsOnLock = d.object(forKey: "lyricsOnLock") as? Bool ?? false
        lyricKeepScreenOn = d.object(forKey: "lyricKeepScreenOn") as? Bool ?? true
        lyricColorMode = d.object(forKey: "lyricColorMode") as? Int ?? 0
        lyricHex = d.object(forKey: "lyricHex") as? String ?? "#FFFFFF"
        lyricScatter = d.object(forKey: "lyricScatter") as? Double ?? 0.25
        lyricCoverInsideWords = d.object(forKey: "lyricCoverInsideWords") as? Bool ?? false
        lyricFontFamily = d.object(forKey: "lyricFontFamily") as? Int ?? 0
        lyricFontSize = d.object(forKey: "lyricFontSize") as? Double ?? 1.0
        lyricFontWeight = d.object(forKey: "lyricFontWeight") as? Int ?? 2
        lyricAlignment = d.object(forKey: "lyricAlignment") as? Int ?? 1
        lyricLineSpacing = d.object(forKey: "lyricLineSpacing") as? Double ?? 8.0
        lyricWordSpacing = d.object(forKey: "lyricWordSpacing") as? Double ?? 4.0
        lyricLetterSpacing = d.object(forKey: "lyricLetterSpacing") as? Double ?? 0.0
        lyricAnimationSpeed = d.object(forKey: "lyricAnimationSpeed") as? Double ?? 1.0
        lyricRotation = d.object(forKey: "lyricRotation") as? Double ?? 0.0
        lyricBackgroundOpacity = d.object(forKey: "lyricBackgroundOpacity") as? Double ?? 0.92
        lyricDisplay = d.object(forKey: "lyricDisplay") as? Int ?? 0

        eqEnabled = d.object(forKey: "eqEnabled") as? Bool ?? false
        let savedEQ = d.array(forKey: "eqBands") as? [Double]
        eqBands = (savedEQ?.count == 5 ? savedEQ : nil) ?? [0, 0, 0, 0, 0]

        liveWallpaper = d.object(forKey: "liveWallpaper") as? Int ?? 0
        liveWallpaperEnabled = d.object(forKey: "liveWallpaperEnabled") as? Bool ?? false
        liveWallpaperIntensity = d.object(forKey: "liveWallpaperIntensity") as? Double ?? 1.0
        liveWallpaperBeatSync = d.object(forKey: "liveWallpaperBeatSync") as? Bool ?? true
        paintedWallpaper = d.object(forKey: "paintedWallpaper") as? Int ?? 0
        paintedWallpaperEnabled = d.object(forKey: "paintedWallpaperEnabled") as? Bool ?? false

        keyboardSoundsEnabled = d.object(forKey: "keyboardSoundsEnabled") as? Bool ?? false
        michaelEnabled = d.object(forKey: "michaelEnabled") as? Bool ?? false
        michaelStyle = d.object(forKey: "michaelStyle") as? Int ?? 0
        keySound = d.object(forKey: "keySound") as? Int ?? 0
        keyVolume = d.object(forKey: "keyVolume") as? Double ?? 0.7

        headphonesShowInIsland = d.object(forKey: "headphonesShowInIsland") as? Bool ?? true
        headphonesStyle = d.object(forKey: "headphonesStyle") as? Int ?? 0

        faceUnlock = d.object(forKey: "faceUnlock") as? Bool ?? false
        faceQuiet = d.object(forKey: "faceQuiet") as? Bool ?? false

        musicApp = d.object(forKey: "musicApp") as? Int ?? 0

        showOnAllDisplays = d.object(forKey: "showOnAllDisplays") as? Bool ?? false
        diaryEnabled = d.object(forKey: "diaryEnabled") as? Bool ?? true
        diaryRetentionDays = d.object(forKey: "diaryRetentionDays") as? Int ?? 0
        launchAtLogin = d.object(forKey: "launchAtLogin") as? Bool ?? false
        startMinimized = d.object(forKey: "startMinimized") as? Bool ?? false
        appearanceMode = d.object(forKey: "appearanceMode") as? Int ?? 0
        reduceMotionOverride = d.object(forKey: "reduceMotionOverride") as? Bool ?? false
        animationIntensity = d.object(forKey: "animationIntensity") as? Double ?? 1.0
    }

    var effectiveReduceMotion: Bool {
        reduceMotionOverride || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func resetToDefaults() {
        islandEnabled = true
        islandDisplay = 0
        hoverPeek = true
        islandSizeMode = 0
        islandScale = 1.0
        islandLook = 0
        islandGlassTint = 0.35
        islandByNotch = 0
        islandCoverStyle = 0
        islandLeftButton = 0
        islandShape = 0
        islandOnTop = 0
        islandWidthScale = 1.0
        islandHeightScale = 1.0
        islandPositionOffset = 0.0
        islandOpacity = 0.96
        islandCornerRadius = 22.0
        islandAnimationIntensity = 1.0
        islandShowsWeather = true
        islandWeatherWhenNothingPlays = false
        islandShowsTimer = true
        islandShowsNotes = true
        islandShowsTasks = true
        islandShowsCalendar = true
        islandShowsDevices = true
        islandShowsSliders = false
        islandVideosInBrowser = false
        islandMomentVolumeBrightness = false
        edgeVolumeBrightnessHUD = false
        islandMomentFocus = true
        islandMomentCharging = true
        lockOverlayEnabled = true
        lockRecordEnabled = true
        lockGlassStyle = 0
        lockLeftButton = 0
        lockLayoutStyle = 0
        clockStyle = 0
        clockGlass = false
        bigCover = true
        desktopEnabled = true
        desktopStyle = 0
        desktopDisplay = 0
        desktopSize = 1.0
        desktopPositionX = 0.0
        desktopPositionY = 0.0
        beatGlow = true
        beatGlowStyle = 0
        beatGlowThickness = 0.45
        beatGlowBrightness = 0.75
        beatGlowMotion = 0
        beatGlowColorMode = 0
        beatGlowHex = "#FFFFFF"
        beatGlowOnLockScreen = true
        beatGlowSpeed = 1.0
        beatGlowSensitivity = 1.0
        beatGlowDisplay = 0
        beatGlowOverApps = true
        lyricStyle = 0
        lyricBackground = 0
        lyricsOnDesktop = false
        lyricsOnLock = false
        lyricKeepScreenOn = true
        lyricColorMode = 0
        lyricHex = "#FFFFFF"
        lyricScatter = 0.25
        lyricCoverInsideWords = false
        lyricFontFamily = 0
        lyricFontSize = 1.0
        lyricFontWeight = 2
        lyricAlignment = 1
        lyricLineSpacing = 8.0
        lyricWordSpacing = 4.0
        lyricLetterSpacing = 0.0
        lyricAnimationSpeed = 1.0
        lyricRotation = 0.0
        lyricBackgroundOpacity = 0.92
        lyricDisplay = 0
        eqEnabled = false
        eqBands = [0, 0, 0, 0, 0]
        liveWallpaper = 0
        liveWallpaperEnabled = false
        liveWallpaperIntensity = 1.0
        liveWallpaperBeatSync = true
        paintedWallpaper = 0
        paintedWallpaperEnabled = false
        keyboardSoundsEnabled = false
        michaelEnabled = false
        michaelStyle = 0
        keySound = 0
        keyVolume = 0.7
        headphonesShowInIsland = true
        headphonesStyle = 0
        faceUnlock = false
        faceQuiet = false
        musicApp = 0
        showOnAllDisplays = false
        diaryEnabled = true
        diaryRetentionDays = 0
        launchAtLogin = false
        startMinimized = false
        appearanceMode = 0
        reduceMotionOverride = false
        animationIntensity = 1.0
    }

    func resetEQBand(_ index: Int) {
        guard eqBands.indices.contains(index) else { return }
        eqBands[index] = 0
    }

    func setEQBand(_ index: Int, value: Double) {
        guard eqBands.indices.contains(index) else { return }
        eqBands[index] = min(max(value, -12), 12)
    }
}

// MARK: - Palette helpers

extension NSColor {
    var rgbComponents: (r: Double, g: Double, b: Double) {
        let c = usingColorSpace(.sRGB) ?? .black
        return (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
    }
}

func colorFromHex(_ hex: String) -> Color {
    var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return .white }
    return Color(
        red: Double((v >> 16) & 0xFF) / 255,
        green: Double((v >> 8) & 0xFF) / 255,
        blue: Double(v & 0xFF) / 255
    )
}

// MARK: - App model

/// High-frequency playback position/progress separated from `AppModel.shared.track`
/// so progress bars and lyrics advance smoothly without re-rendering every window.
final class PlaybackClockModel: ObservableObject {
    static let shared = PlaybackClockModel()
    @Published var position: Double = 0
    @Published var duration: Double = 0

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    func update(position: Double, duration: Double) {
        if abs(self.position - position) >= 0.08 || (position == 0 && self.position != 0) {
            self.position = position
        }
        if abs(self.duration - duration) >= 0.1 || (duration == 0 && self.duration != 0) {
            self.duration = duration
        }
    }
}

final class AppModel: ObservableObject {
    static let shared = AppModel()

    let settings = Settings.shared

    @Published var track: Track = .none {
        didSet {
            let artChanged = oldValue.artKey != track.artKey || (oldValue.artwork !== track.artwork)
            if artChanged {
                recomputeCachedTints()
            }
        }
    }
    @Published var isLiked: Bool = false
    @Published var lyricLines: [LyricLine] = []
    @Published var lyricsLoading = false
    @Published var lyricsMissing = false
    @Published var weather: WeatherSnapshot = .empty
    @Published var devices: [AudioDeviceBattery] = []
    @Published var selectedOutputName: String = "MacBook Pro Speakers"
    @Published var availableOutputs: [String] = ["MacBook Pro Speakers"]
    @Published var volume: Double = 0.5
    @Published var brightness: Double = 0.6
    @Published var unlocked = false
    @Published var trialDaysLeft: Int = 2
    @Published var licensed = false
    @Published var wantsOpenIsland = false

    // Island Notes, Tasks, Timer
    @Published var islandNote: String {
        didSet { UserDefaults.standard.set(islandNote, forKey: "needle.islandNote") }
    }
    @Published var islandTasks: [IslandTask] = [] {
        didSet { persistTasks() }
    }
    @Published var timerHours: Int = 0
    @Published var timerMinutes: Int = 5
    @Published var timerSeconds: Int = 0
    @Published var timerRemaining: Int = 0
    @Published var timerRunning: Bool = false
    private var timerTicker: Timer?

    // Tour events
    @Published var tourHoveredNotch = false
    @Published var tourClickedIsland = false
    @Published var tourDraggedCover = false

    init() {
        islandNote = UserDefaults.standard.string(forKey: "needle.islandNote") ?? ""
        if let data = UserDefaults.standard.data(forKey: "needle.islandTasks"),
           let decoded = try? JSONDecoder().decode([IslandTask].self, from: data) {
            islandTasks = decoded
        }
    }

    private func persistTasks() {
        if let data = try? JSONEncoder().encode(islandTasks) {
            UserDefaults.standard.set(data, forKey: "needle.islandTasks")
        }
    }

    func addTask(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        islandTasks.insert(IslandTask(title: trimmed), at: 0)
    }

    func toggleTask(_ id: UUID) {
        guard let idx = islandTasks.firstIndex(where: { $0.id == id }) else { return }
        islandTasks[idx].completed.toggle()
    }

    func removeTask(_ id: UUID) {
        islandTasks.removeAll { $0.id == id }
    }

    var totalConfiguredTimerSeconds: Int {
        max(0, timerHours * 3600 + timerMinutes * 60 + timerSeconds)
    }

    func startTimer() {
        if timerRemaining <= 0 {
            timerRemaining = max(totalConfiguredTimerSeconds, 60)
        }
        timerRunning = true
        timerTicker?.invalidate()
        timerTicker = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, self.timerRunning else { return }
            if self.timerRemaining > 0 {
                self.timerRemaining -= 1
            } else {
                self.timerRunning = false
                self.timerTicker?.invalidate()
                NSSound.beep()
            }
        }
        if let timerTicker { RunLoop.main.add(timerTicker, forMode: .common) }
    }

    func pauseTimer() {
        timerRunning = false
        timerTicker?.invalidate()
    }

    func resetTimer() {
        timerRunning = false
        timerTicker?.invalidate()
        timerRemaining = 0
    }

    private var cachedTintValue: Color = Color(red: 0.42, green: 0.72, blue: 0.98)
    private var cachedSecondaryTintValue: Color = Color(red: 0.52, green: 0.44, blue: 0.96)
    private var cachedAlbumNSColorValue: NSColor = NSColor(calibratedRed: 0.42, green: 0.72, blue: 0.98, alpha: 1)

    private func recomputeCachedTints() {
        if let palette = track.artwork?.sampledAccentPalette() {
            cachedAlbumNSColorValue = palette.primary
            cachedTintValue = Color(nsColor: palette.primary)
            cachedSecondaryTintValue = Color(nsColor: palette.secondary)
        } else {
            cachedAlbumNSColorValue = NSColor(calibratedRed: 0.42, green: 0.72, blue: 0.98, alpha: 1)
            cachedTintValue = Color(red: 0.42, green: 0.72, blue: 0.98)
            cachedSecondaryTintValue = Color(red: 0.52, green: 0.44, blue: 0.96)
        }
    }

    // Derived: cached dominant album tint used across every surface (O(1) read).
    var tint: Color { cachedTintValue }

    var secondaryTint: Color { cachedSecondaryTintValue }

    var albumNSColor: NSColor { cachedAlbumNSColorValue }

    func lineIndex(at position: Double) -> Int {
        guard !lyricLines.isEmpty else { return -1 }
        var idx = -1
        for (i, l) in lyricLines.enumerated() where l.time <= position + 0.05 { idx = i }
        return idx
    }

    var currentLine: Int {
        lineIndex(at: track.position)
    }

    var currentWordProgress: Double {
        let idx = currentLine
        guard idx >= 0, idx < lyricLines.count else { return 0 }
        let line = lyricLines[idx]
        let span = max(line.end - line.time, 0.2)
        return min(max((track.position - line.time) / span, 0), 1)
    }

    func refreshTrialState() {
        licensed = License.shared.isLicensed
        trialDaysLeft = License.shared.daysLeft
    }
}

// MARK: - Artwork colour (vibrant dominant extraction)

extension NSImage {
    /// Extracts an accurate (primary, secondary) accent pair in sRGB space.
    /// White, silver, grey, and black-and-white covers stay cleanly neutral silver/white
    /// instead of amplifying trace compression tints into yellow/green.
    func sampledAccentPalette() -> (primary: NSColor, secondary: NSColor)? {
        guard size.width > 0, size.height > 0 else { return nil }
        let dim = 28
        var pixels = [UInt8](repeating: 0, count: dim * dim * 4)
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: dim,
                  height: dim,
                  bitsPerComponent: 8,
                  bytesPerRow: dim * 4,
                  space: srgb,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.interpolationQuality = .medium
        if let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: dim, height: dim))
        } else if let tiff = tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let cg = rep.cgImage {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: dim, height: dim))
        } else {
            return nil
        }

        struct HueBucket {
            var weight: Double = 0
            var r: Double = 0
            var g: Double = 0
            var b: Double = 0
        }

        let bucketCount = 24
        var buckets = Array(repeating: HueBucket(), count: bucketCount)
        var visiblePixels = 0
        var chromaticPixels = 0
        var moderateChromaPixels = 0
        var briSum: Double = 0

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[idx + 3]) / 255.0
            guard a > 0.25 else { continue }
            visiblePixels += 1
            let r = min(Double(pixels[idx]) / 255.0 / a, 1.0)
            let g = min(Double(pixels[idx + 1]) / 255.0 / a, 1.0)
            let b = min(Double(pixels[idx + 2]) / 255.0 / a, 1.0)

            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let delta = maxC - minC
            let bri = maxC
            let sat = maxC > 0.0001 ? (delta / maxC) : 0.0
            briSum += bri

            if sat >= 0.22 && bri >= 0.14 { chromaticPixels += 1 }
            if sat >= 0.14 && bri >= 0.12 { moderateChromaPixels += 1 }

            guard sat >= 0.14 && bri >= 0.10 else { continue }
            var hue: Double = 0
            if delta > 0.0001 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                } else if maxC == g {
                    hue = ((b - r) / delta) + 2.0
                } else {
                    hue = ((r - g) / delta) + 4.0
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
            }
            let bin = min(max(Int(hue * Double(bucketCount)) % bucketCount, 0), bucketCount - 1)
            let w = pow(sat, 1.45) * (0.35 + 0.65 * bri)
            buckets[bin].weight += w
            buckets[bin].r += r * w
            buckets[bin].g += g * w
            buckets[bin].b += b * w
        }

        guard visiblePixels > 0 else { return nil }
        let chromaticFraction = Double(chromaticPixels) / Double(visiblePixels)
        let moderateFraction = Double(moderateChromaPixels) / Double(visiblePixels)
        let meanBri = briSum / Double(visiblePixels)

        // Neutral white, silver, grey, or black-and-white artwork stays crisp silver/white.
        if chromaticFraction < 0.09 && moderateFraction < 0.14 {
            if meanBri >= 0.45 {
                let primary = NSColor(hue: 0.60, saturation: 0.02, brightness: 0.94, alpha: 1)
                let secondary = NSColor(hue: 0.60, saturation: 0.04, brightness: 0.74, alpha: 1)
                return (primary, secondary)
            } else {
                let primary = NSColor(hue: 0.60, saturation: 0.03, brightness: 0.84, alpha: 1)
                let secondary = NSColor(hue: 0.60, saturation: 0.05, brightness: 0.60, alpha: 1)
                return (primary, secondary)
            }
        }

        func clusterColor(centeredAt center: Int) -> (weight: Double, color: NSColor)? {
            var totalW: Double = 0
            var sumR: Double = 0, sumG: Double = 0, sumB: Double = 0
            for offset in -1...1 {
                let i = (center + offset + bucketCount) % bucketCount
                totalW += buckets[i].weight
                sumR += buckets[i].r
                sumG += buckets[i].g
                sumB += buckets[i].b
            }
            guard totalW > 0 else { return nil }
            let raw = NSColor(
                calibratedRed: CGFloat(sumR / totalW),
                green: CGFloat(sumG / totalW),
                blue: CGFloat(sumB / totalW),
                alpha: 1
            )
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            raw.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            let finalSat = s >= 0.48 ? min(s * 1.12, 0.94) : min(max(s * 1.32, 0.40), 0.82)
            let finalBri = min(max(b * 1.15, 0.72), 0.96)
            return (totalW, NSColor(calibratedHue: h, saturation: finalSat, brightness: finalBri, alpha: 1))
        }

        func circularDist(_ a: Int, _ b: Int) -> Int {
            let d = abs(a - b)
            return min(d, bucketCount - d)
        }

        let rankedCenters = (0..<bucketCount)
            .compactMap { i -> (index: Int, weight: Double)? in
                let neighborhood = buckets[(i - 1 + bucketCount) % bucketCount].weight
                    + buckets[i].weight
                    + buckets[(i + 1) % bucketCount].weight
                return neighborhood > 0 ? (i, neighborhood) : nil
            }
            .sorted { $0.weight > $1.weight }

        guard let top = rankedCenters.first,
              let primaryCluster = clusterColor(centeredAt: top.index) else {
            let fallback = NSColor(hue: 0.60, saturation: 0.02, brightness: 0.92, alpha: 1)
            return (fallback, NSColor(hue: 0.60, saturation: 0.04, brightness: 0.74, alpha: 1))
        }

        let primary = primaryCluster.color
        if let secondCandidate = rankedCenters.first(where: {
            circularDist($0.index, top.index) >= 3 && $0.weight >= top.weight * 0.25
        }), let secondCluster = clusterColor(centeredAt: secondCandidate.index) {
            return (primary, secondCluster.color)
        }

        // Single-color artwork: keep the true album hue rather than shifting into green.
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        primary.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let secondary = NSColor(
            calibratedHue: h,
            saturation: min(max(s * 0.85, 0.25), 0.88),
            brightness: max(b * 0.76, 0.56),
            alpha: 1
        )
        return (primary, secondary)
    }

    var vibrantAccentColor: NSColor? { sampledAccentPalette()?.primary }

    var secondaryAccentColor: NSColor? { sampledAccentPalette()?.secondary }

    var averageColor: NSColor? { vibrantAccentColor }
}

// MARK: - Shared formatting

enum Fmt {
    static func time(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let total = Int(s.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func countdown(_ totalSeconds: Int) -> String {
        let s = max(0, totalSeconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, sec)
        }
        return String(format: "%02d:%02d", m, sec)
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f.string(from: d)
    }
}
