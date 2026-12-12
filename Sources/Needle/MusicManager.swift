import AppKit
import Combine
import Foundation

// MARK: - Provider Types & Extra State

/// Identifies the active media provider backend.
enum MusicProviderKind: String, Codable, Equatable {
    case spotify
    case appleMusic
    case browser
    case none

    var musicSource: MusicSource {
        switch self {
        case .spotify: return .spotify
        case .appleMusic: return .music
        case .browser: return .browser
        case .none: return .none
        }
    }
}

/// Transport commands supported across providers.
enum MusicCommand: Equatable {
    case playPause
    case next
    case previous
    case play
    case pause
}

/// Errors surfaced by media providers without crashing or blocking the UI.
enum MusicProviderError: Error, LocalizedError, Equatable {
    case permissionDenied(provider: String)
    case notRunning(provider: String)
    case notInstalled(provider: String)
    case unsupported(String)
    case scriptFailed(provider: String, message: String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied(let provider):
            return "\(provider) automation permission denied. Allow NotchGroove in System Settings → Privacy & Security → Automation."
        case .notRunning(let provider):
            return "\(provider) is not running."
        case .notInstalled(let provider):
            return "\(provider) is not installed."
        case .unsupported(let reason):
            return reason
        case .scriptFailed(let provider, let message):
            return message.isEmpty ? "\(provider) could not respond." : "\(provider): \(message)"
        }
    }
}

/// Normalized snapshot returned by any `MusicProvider`.
struct MusicProviderSnapshot: Equatable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var duration: Double = 0
    var position: Double = 0
    var hasPosition: Bool = true
    var isPlaying: Bool = false
    var provider: MusicProviderKind = .none
    var sourceName: String = ""
    var artKey: String = ""
    var artURL: String = ""
    var artwork: NSImage?
    var isExplicit: Bool? = nil
    var isLiked: Bool? = nil
    var playerVolume: Double? = nil
    var canLike: Bool = false
    var canSeek: Bool = true
    var canControlVolume: Bool = false

    var isEmpty: Bool { title.isEmpty || provider == .none }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    /// Converts to the `Track` model for `AppModel.shared.track`.
    func toTrack() -> Track {
        Track(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            position: position,
            isPlaying: isPlaying,
            source: provider.musicSource,
            artwork: artwork,
            artKey: artKey,
            artURL: artURL,
            isExplicit: isExplicit ?? false,
            sourceName: sourceName
        )
    }

    static func == (a: MusicProviderSnapshot, b: MusicProviderSnapshot) -> Bool {
        a.title == b.title
            && a.artist == b.artist
            && a.album == b.album
            && a.duration == b.duration
            && a.position == b.position
            && a.isPlaying == b.isPlaying
            && a.provider == b.provider
            && a.sourceName == b.sourceName
            && a.artKey == b.artKey
            && a.artURL == b.artURL
            && a.isExplicit == b.isExplicit
            && a.isLiked == b.isLiked
            && a.playerVolume == b.playerVolume
            && a.canLike == b.canLike
            && a.canSeek == b.canSeek
            && a.canControlVolume == b.canControlVolume
    }
}

/// Observable extra player metadata & capabilities that extend `Track` without breaking `Model.swift`.
struct MusicPlayerExtraState: Equatable {
    var isExplicit: Bool = false
    var playerVolume: Double? = nil
    var canLike: Bool = false
    var canSeek: Bool = true
    var canControlVolume: Bool = false
    var providerError: String? = nil
    var activeSourceName: String = ""

    static let empty = MusicPlayerExtraState()
}

// MARK: - MusicProvider Protocol

/// Abstraction for an independent playback source (Spotify, Apple Music, Browser media, etc.).
protocol MusicProvider: AnyObject {
    var kind: MusicProviderKind { get }
    var displayName: String { get }
    var bundleIdentifiers: [String] { get }
    var isEnabledInSettings: Bool { get }

    func isRunning() -> Bool
    func isInstalled() -> Bool
    func fetchCurrentState() -> Result<MusicProviderSnapshot?, MusicProviderError>
    func send(_ command: MusicCommand) -> Result<Void, MusicProviderError>
    func seek(to positionSeconds: Double) -> Result<Void, MusicProviderError>
    func setVolume(_ normalizedVolume: Double) -> Result<Void, MusicProviderError>
    func toggleLike(currentValue: Bool) -> Result<Bool, MusicProviderError>
    func fetchNativeArtworkData() -> Data?
}

extension MusicProvider {
    func isRunning() -> Bool {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return bundleIdentifiers.contains { running.contains($0) }
    }

    func isInstalled() -> Bool {
        bundleIdentifiers.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }

    func seek(to positionSeconds: Double) -> Result<Void, MusicProviderError> {
        .failure(.unsupported("\(displayName) does not support seeking."))
    }

    func setVolume(_ normalizedVolume: Double) -> Result<Void, MusicProviderError> {
        .failure(.unsupported("\(displayName) does not support player volume control."))
    }

    func toggleLike(currentValue: Bool) -> Result<Bool, MusicProviderError> {
        .failure(.unsupported("\(displayName) does not support liking tracks."))
    }

    func fetchNativeArtworkData() -> Data? { nil }
}

// MARK: - AppleScript Execution Helpers

enum AppleScriptRunner {
    struct ScriptResult {
        let descriptor: NSAppleEventDescriptor?
        let stringValue: String?
        let errorCode: Int?
        let errorMessage: String?

        var isPermissionError: Bool {
            errorCode == -1743 || errorCode == -10004
        }

        var isMissingAppError: Bool {
            errorCode == -10814 || errorCode == -600
        }
    }

    static func execute(_ source: String) -> ScriptResult {
        guard let script = NSAppleScript(source: source) else {
            return ScriptResult(descriptor: nil, stringValue: nil, errorCode: -1, errorMessage: "Invalid AppleScript")
        }
        var err: NSDictionary?
        let desc = script.executeAndReturnError(&err)
        if let err {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? -1
            let msg = (err[NSAppleScript.errorMessage] as? String) ?? ""
            return ScriptResult(descriptor: nil, stringValue: nil, errorCode: code, errorMessage: msg)
        }
        return ScriptResult(descriptor: desc, stringValue: desc.stringValue, errorCode: nil, errorMessage: nil)
    }

    static func posixNumber(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(0, value))
    }

    static func escapeForAppleScriptString(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}

// MARK: - SpotifyProvider

final class SpotifyProvider: MusicProvider {
    let kind: MusicProviderKind = .spotify
    let displayName = "Spotify"
    let bundleIdentifiers = ["com.spotify.client"]

    private let settings: Settings
    private var deniedUntil: Date?
    private let cooldownSeconds: TimeInterval = 90

    init(settings: Settings = .shared) {
        self.settings = settings
    }

    var isEnabledInSettings: Bool {
        settings.musicApp != 1
    }

    func clearCooldown() {
        deniedUntil = nil
    }

    func fetchCurrentState() -> Result<MusicProviderSnapshot?, MusicProviderError> {
        guard isEnabledInSettings, isRunning() else { return .success(nil) }
        if let deniedUntil, deniedUntil > Date() {
            return .failure(.permissionDenied(provider: displayName))
        }

        let sep = "||NEEDLE_SEP||"
        let script = """
        tell application "Spotify"
            try
                set st to player state as text
                if st is "stopped" then return ""
                set t to ""
                try
                    set t to name of current track as text
                end try
                if t is "" then return ""
                set ar to ""
                try
                    set ar to artist of current track as text
                end try
                set al to ""
                try
                    set al to album of current track as text
                end try
                set du to 0
                try
                    set du to (duration of current track) / 1000
                end try
                set pos to -1
                try
                    set pos to player position
                    if pos is missing value then set pos to -1
                end try
                set art to ""
                try
                    set art to artwork url of current track as text
                end try
                set vol to -1
                try
                    set vol to sound volume
                end try
                set starStr to "unknown"
                try
                    set starStr to (starred of current track) as text
                end try
                return t & "\(sep)" & ar & "\(sep)" & al & "\(sep)" & du & "\(sep)" & pos & "\(sep)" & st & "\(sep)" & art & "\(sep)" & vol & "\(sep)" & starStr
            on error errMsg number errNum
                return "ERR\(sep)" & errNum & "\(sep)" & errMsg
            end try
        end tell
        """

        let res = AppleScriptRunner.execute(script)
        if res.isPermissionError {
            deniedUntil = Date().addingTimeInterval(cooldownSeconds)
            return .failure(.permissionDenied(provider: displayName))
        }
        if res.isMissingAppError {
            return .failure(.notRunning(provider: displayName))
        }
        if let code = res.errorCode {
            return .failure(.scriptFailed(provider: displayName, message: res.errorMessage ?? "Error \(code)"))
        }

        deniedUntil = nil
        guard let out = res.stringValue, !out.isEmpty else {
            return .success(nil)
        }

        let f = out.components(separatedBy: sep)
        if f.first == "ERR" {
            let errNum = Int(f.dropFirst().first ?? "") ?? -1
            if errNum == -1743 || errNum == -10004 {
                deniedUntil = Date().addingTimeInterval(cooldownSeconds)
                return .failure(.permissionDenied(provider: displayName))
            }
            return .success(nil)
        }

        guard f.count >= 7 else { return .success(nil) }
        let title = f[0]
        guard !title.isEmpty else { return .success(nil) }

        let artist = f[1]
        let album = f[2]
        let duration = Double(f[3].replacingOccurrences(of: ",", with: ".")) ?? 0
        let rawPosition = Double(f[4].replacingOccurrences(of: ",", with: "."))
        let hasPosition = (rawPosition ?? -1) >= 0
        let position = hasPosition ? (rawPosition ?? 0) : 0
        let isPlaying = f[5].lowercased().contains("playing")
        let artURL = f[6]
        let rawVol = f.count > 7 ? Double(f[7].replacingOccurrences(of: ",", with: ".")) : nil
        let normalizedVol = rawVol.flatMap { $0 >= 0 ? min(max($0 / 100.0, 0), 1) : nil }

        let starRaw = f.count > 8 ? f[8].lowercased() : "unknown"
        let isLiked: Bool? = starRaw == "true" ? true : (starRaw == "false" ? false : nil)

        let snap = MusicProviderSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: max(0, duration),
            position: max(0, position),
            hasPosition: hasPosition,
            isPlaying: isPlaying,
            provider: .spotify,
            sourceName: displayName,
            artKey: "spotify|\(artURL)|\(title)|\(artist)",
            artURL: artURL,
            artwork: nil,
            isExplicit: nil,
            isLiked: isLiked,
            playerVolume: normalizedVol,
            canLike: false,
            canSeek: true,
            canControlVolume: true
        )
        return .success(snap)
    }

    func send(_ command: MusicCommand) -> Result<Void, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let verb: String
        switch command {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        case .play: verb = "play"
        case .pause: verb = "pause"
        }
        return runControl("tell application \"Spotify\" to \(verb)")
    }

    func seek(to positionSeconds: Double) -> Result<Void, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let pos = AppleScriptRunner.posixNumber(positionSeconds)
        return runControl("tell application \"Spotify\" to set player position to \(pos)")
    }

    func setVolume(_ normalizedVolume: Double) -> Result<Void, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let clamped = min(max(normalizedVolume, 0), 1)
        let intVol = Int((clamped * 100.0).rounded())
        return runControl("tell application \"Spotify\" to set sound volume to \(intVol)")
    }

    private func runControl(_ script: String) -> Result<Void, MusicProviderError> {
        let res = AppleScriptRunner.execute(script)
        if res.isPermissionError {
            deniedUntil = Date().addingTimeInterval(cooldownSeconds)
            return .failure(.permissionDenied(provider: displayName))
        }
        if res.isMissingAppError {
            return .failure(.notRunning(provider: displayName))
        }
        if let msg = res.errorMessage, res.errorCode != nil {
            return .failure(.scriptFailed(provider: displayName, message: msg))
        }
        return .success(())
    }
}

// MARK: - AppleMusicProvider

final class AppleMusicProvider: MusicProvider {
    let kind: MusicProviderKind = .appleMusic
    let displayName = "Apple Music"
    let bundleIdentifiers = ["com.apple.Music"]

    private let settings: Settings
    private var deniedUntil: Date?
    private let cooldownSeconds: TimeInterval = 90
    /// Caches whether `Music.sdef` accepts `favorited` (macOS 14+) vs legacy `loved`.
    private var prefersFavoritedKeyword: Bool?

    init(settings: Settings = .shared) {
        self.settings = settings
    }

    var isEnabledInSettings: Bool {
        settings.musicApp != 2
    }

    func clearCooldown() {
        deniedUntil = nil
    }

    func fetchCurrentState() -> Result<MusicProviderSnapshot?, MusicProviderError> {
        guard isEnabledInSettings, isRunning() else { return .success(nil) }
        if let deniedUntil, deniedUntil > Date() {
            return .failure(.permissionDenied(provider: displayName))
        }

        let sep = "||NEEDLE_SEP||"
        let script = """
        tell application "Music"
            try
                set st to player state as text
                if st is "stopped" then return ""
                set t to ""
                try
                    set t to name of current track as text
                end try
                if t is "" then return ""
                set ar to ""
                try
                    set ar to artist of current track as text
                end try
                set al to ""
                try
                    set al to album of current track as text
                end try
                set du to 0
                try
                    set du to duration of current track
                end try
                set pos to -1
                try
                    set pos to player position
                    if pos is missing value then set pos to -1
                end try
                set vol to -1
                try
                    set vol to sound volume
                end try
                return t & "\(sep)" & ar & "\(sep)" & al & "\(sep)" & du & "\(sep)" & pos & "\(sep)" & st & "\(sep)" & vol
            on error errMsg number errNum
                return "ERR\(sep)" & errNum & "\(sep)" & errMsg
            end try
        end tell
        """

        let res = AppleScriptRunner.execute(script)
        if res.isPermissionError {
            deniedUntil = Date().addingTimeInterval(cooldownSeconds)
            return .failure(.permissionDenied(provider: displayName))
        }
        if res.isMissingAppError {
            return .failure(.notRunning(provider: displayName))
        }
        if let code = res.errorCode {
            return .failure(.scriptFailed(provider: displayName, message: res.errorMessage ?? "Error \(code)"))
        }

        deniedUntil = nil
        guard let out = res.stringValue, !out.isEmpty else {
            return .success(nil)
        }

        let f = out.components(separatedBy: sep)
        if f.first == "ERR" {
            let errNum = Int(f.dropFirst().first ?? "") ?? -1
            if errNum == -1743 || errNum == -10004 {
                deniedUntil = Date().addingTimeInterval(cooldownSeconds)
                return .failure(.permissionDenied(provider: displayName))
            }
            return .success(nil)
        }

        guard f.count >= 6 else { return .success(nil) }
        let title = f[0]
        guard !title.isEmpty else { return .success(nil) }

        let artist = f[1]
        let album = f[2]
        let duration = Double(f[3].replacingOccurrences(of: ",", with: ".")) ?? 0
        let rawPosition = Double(f[4].replacingOccurrences(of: ",", with: "."))
        let hasPosition = (rawPosition ?? -1) >= 0
        let position = hasPosition ? (rawPosition ?? 0) : 0
        let isPlaying = f[5].lowercased().contains("playing")
        let rawVol = f.count > 6 ? Double(f[6].replacingOccurrences(of: ",", with: ".")) : nil
        let normalizedVol = rawVol.flatMap { $0 >= 0 ? min(max($0 / 100.0, 0), 1) : nil }

        let snap = MusicProviderSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: max(0, duration),
            position: max(0, position),
            hasPosition: hasPosition,
            isPlaying: isPlaying,
            provider: .appleMusic,
            sourceName: displayName,
            artKey: "music|\(title)|\(artist)|\(album)",
            artURL: "",
            artwork: nil,
            isExplicit: nil,
            isLiked: nil,
            playerVolume: normalizedVol,
            canLike: true,
            canSeek: true,
            canControlVolume: normalizedVol != nil
        )
        return .success(snap)
    }

    func readFavoriteState() -> (value: Bool?, supported: Bool) {
        let keywords: [String]
        if let prefersFavoritedKeyword {
            keywords = prefersFavoritedKeyword ? ["favorited"] : ["loved"]
        } else {
            keywords = ["favorited", "loved"]
        }

        for kw in keywords {
            let script = """
            tell application "Music"
                try
                    return (\(kw) of current track) as text
                on error
                    return "UNSUPPORTED"
                end try
            end tell
            """
            let res = AppleScriptRunner.execute(script)
            if res.errorCode == -2741 {
                // Compile error: keyword not in this macOS Music.sdef; try alternate keyword.
                continue
            }
            if res.errorCode == nil {
                prefersFavoritedKeyword = (kw == "favorited")
                let text = res.stringValue?.lowercased() ?? ""
                if text == "true" { return (true, true) }
                if text == "false" { return (false, true) }
                return (nil, false)
            }
        }
        return (nil, false)
    }

    func toggleLike(currentValue: Bool) -> Result<Bool, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let nextValue = !currentValue
        let targetText = nextValue ? "true" : "false"
        let keywords: [String]
        if let prefersFavoritedKeyword {
            keywords = prefersFavoritedKeyword ? ["favorited"] : ["loved"]
        } else {
            keywords = ["favorited", "loved"]
        }

        for kw in keywords {
            let script = """
            tell application "Music"
                try
                    set \(kw) of current track to \(targetText)
                    return (\(kw) of current track) as text
                on error errMsg number errNum
                    return "ERR:" & errNum & ":" & errMsg
                end try
            end tell
            """
            let res = AppleScriptRunner.execute(script)
            if res.errorCode == -2741 { continue }
            if res.isPermissionError {
                deniedUntil = Date().addingTimeInterval(cooldownSeconds)
                return .failure(.permissionDenied(provider: displayName))
            }
            if let str = res.stringValue {
                if str.hasPrefix("ERR:") {
                    return .failure(.unsupported("\(displayName) track cannot be favorited."))
                }
                prefersFavoritedKeyword = (kw == "favorited")
                return .success(str.lowercased() == "true")
            }
        }
        return .failure(.unsupported("\(displayName) does not support favoriting this track."))
    }

    func fetchNativeArtworkData() -> Data? {
        guard isRunning() else { return nil }
        let res = AppleScriptRunner.execute("tell application \"Music\" to get raw data of artwork 1 of current track")
        guard res.errorCode == nil else { return nil }
        return res.descriptor?.data
    }

    func send(_ command: MusicCommand) -> Result<Void, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let verb: String
        switch command {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        case .play: verb = "play"
        case .pause: verb = "pause"
        }
        return runControl("tell application \"Music\" to \(verb)")
    }

    func seek(to positionSeconds: Double) -> Result<Void, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let pos = AppleScriptRunner.posixNumber(positionSeconds)
        return runControl("tell application \"Music\" to set player position to \(pos)")
    }

    func setVolume(_ normalizedVolume: Double) -> Result<Void, MusicProviderError> {
        guard isRunning() else { return .failure(.notRunning(provider: displayName)) }
        let clamped = min(max(normalizedVolume, 0), 1)
        let intVol = Int((clamped * 100.0).rounded())
        return runControl("tell application \"Music\" to set sound volume to \(intVol)")
    }

    private func runControl(_ script: String) -> Result<Void, MusicProviderError> {
        let res = AppleScriptRunner.execute(script)
        if res.isPermissionError {
            deniedUntil = Date().addingTimeInterval(cooldownSeconds)
            return .failure(.permissionDenied(provider: displayName))
        }
        if res.isMissingAppError {
            return .failure(.notRunning(provider: displayName))
        }
        if let msg = res.errorMessage, res.errorCode != nil {
            return .failure(.scriptFailed(provider: displayName, message: msg))
        }
        return .success(())
    }
}

// MARK: - BrowserMediaProvider

final class BrowserMediaProvider: MusicProvider {
    private struct BrowserApp {
        let name: String
        let appleScriptName: String
        let bundleId: String
        let isSafariStyle: Bool
    }

    private static let supportedBrowsers: [BrowserApp] = [
        BrowserApp(name: "Safari", appleScriptName: "Safari", bundleId: "com.apple.Safari", isSafariStyle: true),
        BrowserApp(name: "Google Chrome", appleScriptName: "Google Chrome", bundleId: "com.google.Chrome", isSafariStyle: false),
        BrowserApp(name: "Arc", appleScriptName: "Arc", bundleId: "company.thebrowser.Browser", isSafariStyle: false)
    ]

    let kind: MusicProviderKind = .browser
    let displayName = "Browser"
    let bundleIdentifiers = supportedBrowsers.map(\.bundleId)

    private let settings: Settings
    private var deniedUntilByBundle: [String: Date] = [:]
    private let cooldownSeconds: TimeInterval = 90
    private var activeBrowserBundleId: String?
    private var activeBrowserUsesJS: Bool = false

    init(settings: Settings = .shared) {
        self.settings = settings
    }

    func clearCooldown() {
        deniedUntilByBundle.removeAll()
    }

    var isEnabledInSettings: Bool {
        false
    }

    func fetchCurrentState() -> Result<MusicProviderSnapshot?, MusicProviderError> {
        guard isEnabledInSettings else { return .success(nil) }

        let runningBundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let runningBrowsers = Self.supportedBrowsers.filter { runningBundles.contains($0.bundleId) }
        guard !runningBrowsers.isEmpty else {
            activeBrowserBundleId = nil
            return .success(nil)
        }

        var pausedCandidate: MusicProviderSnapshot?
        var pausedBrowserId: String?
        var pausedUsesJS = false
        var lastPermissionError: MusicProviderError?

        for browser in runningBrowsers {
            if let until = deniedUntilByBundle[browser.bundleId], until > Date() {
                lastPermissionError = .permissionDenied(provider: browser.name)
                continue
            }

            switch pollBrowser(browser) {
            case .success(let result):
                guard let (snap, usedJS) = result else { continue }
                if snap.isPlaying {
                    activeBrowserBundleId = browser.bundleId
                    activeBrowserUsesJS = usedJS
                    return .success(snap)
                } else if pausedCandidate == nil {
                    pausedCandidate = snap
                    pausedBrowserId = browser.bundleId
                    pausedUsesJS = usedJS
                }
            case .failure(let err):
                if case .permissionDenied = err {
                    lastPermissionError = err
                }
            }
        }

        if let pausedCandidate {
            activeBrowserBundleId = pausedBrowserId
            activeBrowserUsesJS = pausedUsesJS
            return .success(pausedCandidate)
        }

        activeBrowserBundleId = nil
        if let lastPermissionError {
            return .failure(lastPermissionError)
        }
        return .success(nil)
    }

    private func pollBrowser(_ browser: BrowserApp) -> Result<(MusicProviderSnapshot, Bool)?, MusicProviderError> {
        let sep = "||NEEDLE_SEP||"
        let js = """
        (() => { const els = Array.from(document.querySelectorAll('video, audio')); const m = els.find(e => !e.paused && !e.ended && e.readyState > 0) || els.find(e => e.duration > 0 && e.currentTime > 0); if (!m) return 'NO_MEDIA'; const ms = navigator.mediaSession && navigator.mediaSession.metadata; const t = (ms && ms.title) || document.title || ''; const a = (ms && ms.artist) || location.hostname.replace(/^www\\./, ''); const al = (ms && ms.album) || ''; const d = isFinite(m.duration) ? m.duration : 0; const p = isFinite(m.currentTime) ? m.currentTime : 0; const st = m.paused ? 'paused' : 'playing'; const v = isFinite(m.volume) ? m.volume : 1; const art = (ms && ms.artwork && ms.artwork.length) ? (ms.artwork[ms.artwork.length - 1].src || '') : ''; return ['JS', t, a, al, d.toFixed(2), p.toFixed(2), st, v.toFixed(2), art].join('\(sep)'); })()
        """
        let escapedJS = AppleScriptRunner.escapeForAppleScriptString(js)

        let script: String
        if browser.isSafariStyle {
            script = """
            tell application "Safari"
                try
                    if (count of windows) = 0 then return ""
                    set t to current tab of front window
                    set u to URL of t
                    set n to name of t
                    try
                        set jsOut to do JavaScript "\(escapedJS)" in t
                        if jsOut is not missing value and jsOut is not "" then return jsOut
                    end try
                    return "META\(sep)" & n & "\(sep)" & u
                on error errMsg number errNum
                    return "ERR\(sep)" & errNum & "\(sep)" & errMsg
                end try
            end tell
            """
        } else {
            script = """
            tell application "\(browser.appleScriptName)"
                try
                    if (count of windows) = 0 then return ""
                    set t to active tab of front window
                    set u to URL of t
                    set n to title of t
                    try
                        set jsOut to execute t javascript "\(escapedJS)"
                        if jsOut is not missing value and jsOut is not "" then return jsOut
                    end try
                    return "META\(sep)" & n & "\(sep)" & u
                on error errMsg number errNum
                    return "ERR\(sep)" & errNum & "\(sep)" & errMsg
                end try
            end tell
            """
        }

        let res = AppleScriptRunner.execute(script)
        if res.isPermissionError {
            deniedUntilByBundle[browser.bundleId] = Date().addingTimeInterval(cooldownSeconds)
            return .failure(.permissionDenied(provider: browser.name))
        }
        if res.isMissingAppError || res.errorCode != nil {
            return .success(nil)
        }

        deniedUntilByBundle[browser.bundleId] = nil
        guard let out = res.stringValue, !out.isEmpty else { return .success(nil) }
        if out == "NO_MEDIA" { return .success(nil) }

        let f = out.components(separatedBy: sep)
        if f.first == "ERR" {
            let errNum = Int(f.dropFirst().first ?? "") ?? -1
            if errNum == -1743 || errNum == -10004 {
                deniedUntilByBundle[browser.bundleId] = Date().addingTimeInterval(cooldownSeconds)
                return .failure(.permissionDenied(provider: browser.name))
            }
            return .success(nil)
        }

        if f.first == "JS", f.count >= 9 {
            let title = cleanTabTitle(f[1], browserName: browser.name)
            guard !title.isEmpty else { return .success(nil) }
            let artist = f[2].isEmpty ? browser.name : f[2]
            let album = f[3]
            let duration = Double(f[4].replacingOccurrences(of: ",", with: ".")) ?? 0
            let position = Double(f[5].replacingOccurrences(of: ",", with: ".")) ?? 0
            let isPlaying = f[6] == "playing"
            let volume = Double(f[7].replacingOccurrences(of: ",", with: "."))
            let artURL = f[8]

            let snap = MusicProviderSnapshot(
                title: title,
                artist: artist,
                album: album,
                duration: max(0, duration),
                position: max(0, position),
                isPlaying: isPlaying,
                provider: .browser,
                sourceName: browser.name,
                artKey: "browser|\(browser.bundleId)|\(title)|\(artist)",
                artURL: artURL,
                artwork: nil,
                isExplicit: nil,
                isLiked: nil,
                playerVolume: volume.map { min(max($0, 0), 1) },
                canLike: false,
                canSeek: duration > 0,
                canControlVolume: true
            )
            return .success((snap, true))
        }

        if f.first == "META", f.count >= 3 {
            let rawTitle = f[1]
            let urlString = f[2]
            guard let host = mediaHostIfRecognized(urlString: urlString) else {
                return .success(nil)
            }
            let title = cleanTabTitle(rawTitle, browserName: browser.name)
            guard !title.isEmpty else { return .success(nil) }

            let snap = MusicProviderSnapshot(
                title: title,
                artist: host,
                album: browser.name,
                duration: 0,
                position: 0,
                isPlaying: true,
                provider: .browser,
                sourceName: browser.name,
                artKey: "browser|\(browser.bundleId)|\(urlString)",
                artURL: "",
                artwork: nil,
                isExplicit: nil,
                isLiked: nil,
                playerVolume: nil,
                canLike: false,
                canSeek: false,
                canControlVolume: false
            )
            return .success((snap, false))
        }

        return .success(nil)
    }

    private func mediaHostIfRecognized(urlString: String) -> String? {
        guard let url = URL(string: urlString), let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        let query = url.query?.lowercased() ?? ""

        if host.contains("youtube.com") {
            guard path.contains("/watch") || path.contains("/shorts") || query.contains("v=") else { return nil }
            return host.contains("music.youtube.com") ? "YouTube Music" : "YouTube"
        }
        if host == "youtu.be", path.count > 1 { return "YouTube" }
        if host.contains("twitch.tv"), path.count > 1 { return "Twitch" }
        if host.contains("vimeo.com"), path.count > 1 { return "Vimeo" }
        if host.contains("netflix.com"), path.contains("/watch") { return "Netflix" }
        if host.contains("soundcloud.com"), path.count > 1 { return "SoundCloud" }
        if host.contains("open.spotify.com"), path.count > 1 { return "Spotify Web" }
        if host.contains("music.apple.com"), path.count > 1 { return "Apple Music Web" }
        return nil
    }

    private func cleanTabTitle(_ raw: String, browserName: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - YouTube", " — YouTube", " - YouTube Music", " | Twitch", " - \(browserName)"] {
            if title.hasSuffix(suffix) {
                title = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return title
    }

    func send(_ command: MusicCommand) -> Result<Void, MusicProviderError> {
        guard isEnabledInSettings, let browser = activeBrowser() else {
            return .failure(.notRunning(provider: displayName))
        }
        guard activeBrowserUsesJS else {
            return .failure(.unsupported("Enable 'Allow JavaScript from Apple Events' in \(browser.name) to control browser media."))
        }

        let js: String
        switch command {
        case .playPause:
            js = "(() => { const els = Array.from(document.querySelectorAll('video, audio')); const m = els.find(e => !e.paused && !e.ended && e.readyState > 0) || els.find(e => e.duration > 0); if (!m) return 'NO'; m.paused ? m.play() : m.pause(); return 'OK'; })()"
        case .play:
            js = "(() => { const els = Array.from(document.querySelectorAll('video, audio')); const m = els.find(e => e.duration > 0 || e.readyState > 0); if (!m) return 'NO'; m.play(); return 'OK'; })()"
        case .pause:
            js = "(() => { const els = Array.from(document.querySelectorAll('video, audio')); const m = els.find(e => !e.paused); if (!m) return 'NO'; m.pause(); return 'OK'; })()"
        case .next:
            js = "(() => { const btn = document.querySelector('.ytp-next-button, [aria-label*=\"Next\"]'); if (btn) { btn.click(); return 'OK'; } return 'UNSUPPORTED'; })()"
        case .previous:
            js = "(() => { const btn = document.querySelector('.ytp-prev-button, [aria-label*=\"Previous\"]'); if (btn) { btn.click(); return 'OK'; } const m = document.querySelector('video, audio'); if (m && m.currentTime > 3) { m.currentTime = 0; return 'OK'; } return 'UNSUPPORTED'; })()"
        }

        return runJS(js, in: browser)
    }

    func seek(to positionSeconds: Double) -> Result<Void, MusicProviderError> {
        guard isEnabledInSettings, let browser = activeBrowser() else {
            return .failure(.notRunning(provider: displayName))
        }
        guard activeBrowserUsesJS else {
            return .failure(.unsupported("Enable 'Allow JavaScript from Apple Events' in \(browser.name) to seek."))
        }
        let pos = AppleScriptRunner.posixNumber(positionSeconds)
        let js = "(() => { const els = Array.from(document.querySelectorAll('video, audio')); const m = els.find(e => !e.paused && e.duration > 0) || els.find(e => e.duration > 0); if (!m) return 'NO'; m.currentTime = Math.min(m.duration || \(pos), \(pos)); return 'OK'; })()"
        return runJS(js, in: browser)
    }

    func setVolume(_ normalizedVolume: Double) -> Result<Void, MusicProviderError> {
        guard isEnabledInSettings, let browser = activeBrowser() else {
            return .failure(.notRunning(provider: displayName))
        }
        guard activeBrowserUsesJS else {
            return .failure(.unsupported("Enable 'Allow JavaScript from Apple Events' in \(browser.name) to change volume."))
        }
        let clamped = AppleScriptRunner.posixNumber(min(max(normalizedVolume, 0), 1))
        let js = "(() => { const els = Array.from(document.querySelectorAll('video, audio')); const m = els.find(e => !e.paused) || els[0]; if (!m) return 'NO'; m.volume = \(clamped); return 'OK'; })()"
        return runJS(js, in: browser)
    }

    private func activeBrowser() -> BrowserApp? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if let activeBrowserBundleId, running.contains(activeBrowserBundleId) {
            return Self.supportedBrowsers.first { $0.bundleId == activeBrowserBundleId }
        }
        return Self.supportedBrowsers.first { running.contains($0.bundleId) }
    }

    private func runJS(_ js: String, in browser: BrowserApp) -> Result<Void, MusicProviderError> {
        let escaped = AppleScriptRunner.escapeForAppleScriptString(js)
        let script: String
        if browser.isSafariStyle {
            script = """
            tell application "Safari"
                if (count of windows) = 0 then return "NO"
                return do JavaScript "\(escaped)" in current tab of front window
            end tell
            """
        } else {
            script = """
            tell application "\(browser.appleScriptName)"
                if (count of windows) = 0 then return "NO"
                return execute active tab of front window javascript "\(escaped)"
            end tell
            """
        }
        let res = AppleScriptRunner.execute(script)
        if res.isPermissionError {
            deniedUntilByBundle[browser.bundleId] = Date().addingTimeInterval(cooldownSeconds)
            return .failure(.permissionDenied(provider: browser.name))
        }
        if res.errorCode != nil {
            return .failure(.unsupported("\(browser.name) JavaScript Apple Events disabled or unavailable."))
        }
        if res.stringValue == "UNSUPPORTED" {
            return .failure(.unsupported("Action not available on this web player."))
        }
        return .success(())
    }
}

// MARK: - iTunes Metadata & Explicit Content Cache

final class ITunesMetadataCache {
    struct Entry {
        let isExplicit: Bool
        let artworkURL: URL?
    }

    static let shared = ITunesMetadataCache()

    private let lock = NSLock()
    private var cache: [String: Entry] = [:]
    private var inFlight: [String: [(String, Entry?) -> Void]] = [:]

    static func cacheKey(title: String, artist: String, album: String) -> String {
        "\(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))|\(artist.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))|\(album.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    func cachedEntry(forKey key: String) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func lookup(title: String, artist: String, album: String, completion: @escaping (String, Entry?) -> Void) {
        let key = Self.cacheKey(title: title, artist: artist, album: album)
        guard !title.isEmpty else {
            completion(key, nil)
            return
        }

        if let existing = cachedEntry(forKey: key) {
            completion(key, existing)
            return
        }

        lock.lock()
        if var callbacks = inFlight[key] {
            callbacks.append(completion)
            inFlight[key] = callbacks
            lock.unlock()
            return
        }
        inFlight[key] = [completion]
        lock.unlock()

        let rawTerm = [title, artist].filter { !$0.isEmpty }.joined(separator: " ")
        guard let encoded = rawTerm.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=song&limit=5") else {
            finishInFlight(key, entry: nil)
            return
        }

        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self else { return }

            guard let data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = obj["results"] as? [[String: Any]],
                  !results.isEmpty else {
                self.finishInFlight(key, entry: nil)
                return
            }

            let loweredTitle = title.lowercased()
            let loweredArtist = artist.lowercased()
            let best = results.first { item in
                let t = (item["trackName"] as? String ?? "").lowercased()
                let a = (item["artistName"] as? String ?? "").lowercased()
                let titleMatch = t == loweredTitle || t.contains(loweredTitle) || loweredTitle.contains(t)
                let artistMatch = loweredArtist.isEmpty || a == loweredArtist || a.contains(loweredArtist) || loweredArtist.contains(a)
                return titleMatch && artistMatch
            } ?? results.first

            let explicitness = (best?["trackExplicitness"] as? String)?.lowercased() ?? ""
            let isExplicit = explicitness == "explicit"
            let art100 = best?["artworkUrl100"] as? String
            let artURL = art100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb")) }

            let entry = Entry(isExplicit: isExplicit, artworkURL: artURL)
            self.store(entry, forKey: key)
            self.finishInFlight(key, entry: entry)
        }.resume()
    }

    private func finishInFlight(_ key: String, entry: Entry?) {
        lock.lock()
        let callbacks = inFlight.removeValue(forKey: key) ?? []
        lock.unlock()
        for cb in callbacks {
            cb(key, entry)
        }
    }

    private func store(_ entry: Entry, forKey key: String) {
        lock.lock()
        if cache.count >= 250 { cache.removeAll() }
        cache[key] = entry
        lock.unlock()
    }
}

// MARK: - MusicManager

/// Coordinates independent `MusicProvider` backends and publishes normalized playback
/// snapshots and `MusicPlayerExtraState` for `MusicMonitor` and Wave 2 UI consumers.
final class MusicManager: ObservableObject {
    static let shared = MusicManager()

    @Published var currentSnapshot: MusicProviderSnapshot? = nil
    @Published var extraState: MusicPlayerExtraState = .empty

    let spotifyProvider: SpotifyProvider
    let appleMusicProvider: AppleMusicProvider
    let browserProvider: BrowserMediaProvider

    var providers: [MusicProvider] {
        [spotifyProvider, appleMusicProvider, browserProvider]
    }

    private init(settings: Settings = .shared) {
        self.spotifyProvider = SpotifyProvider(settings: settings)
        self.appleMusicProvider = AppleMusicProvider(settings: settings)
        self.browserProvider = BrowserMediaProvider(settings: settings)
    }

    func provider(for kind: MusicProviderKind) -> MusicProvider? {
        switch kind {
        case .spotify: return spotifyProvider
        case .appleMusic: return appleMusicProvider
        case .browser: return browserProvider
        case .none: return nil
        }
    }

    func clearCooldown(for source: MusicSource) {
        switch source {
        case .spotify: spotifyProvider.clearCooldown()
        case .music: appleMusicProvider.clearCooldown()
        case .browser: browserProvider.clearCooldown()
        case .none: break
        }
    }

    /// Polls enabled & running providers on the caller's background script queue.
    func pollAll() -> (snapshot: MusicProviderSnapshot?, error: String?) {
        var spotifySnap: MusicProviderSnapshot?
        var musicSnap: MusicProviderSnapshot?
        var errors: [String] = []

        if spotifyProvider.isEnabledInSettings && spotifyProvider.isRunning() {
            switch spotifyProvider.fetchCurrentState() {
            case .success(let snap):
                spotifySnap = snap
                DispatchQueue.main.async {
                    if MusicAccessModel.shared.spotify != .granted {
                        MusicAccessModel.shared.spotify = .granted
                    }
                }
            case .failure(let err):
                if case .permissionDenied = err {
                    DispatchQueue.main.async { MusicAccessModel.shared.spotify = .denied }
                }
                if let msg = err.errorDescription { errors.append(msg) }
            }
        }

        if appleMusicProvider.isEnabledInSettings && appleMusicProvider.isRunning() {
            switch appleMusicProvider.fetchCurrentState() {
            case .success(let snap):
                musicSnap = snap
                DispatchQueue.main.async {
                    if MusicAccessModel.shared.music != .granted {
                        MusicAccessModel.shared.music = .granted
                    }
                }
            case .failure(let err):
                if case .permissionDenied = err {
                    DispatchQueue.main.async { MusicAccessModel.shared.music = .denied }
                }
                if let msg = err.errorDescription { errors.append(msg) }
            }
        }

        if let s = spotifySnap, s.isPlaying {
            return (s, nil)
        }
        if let m = musicSnap, m.isPlaying {
            return (m, nil)
        }

        if let chosen = spotifySnap ?? musicSnap {
            return (chosen, nil)
        }

        return (nil, errors.first)
    }

    func activeTargetProvider(preferredSource: MusicSource, settings: Settings = .shared) -> MusicProvider? {
        if let current = currentSnapshot, !current.isEmpty, current.provider != .browser, let active = provider(for: current.provider) {
            return active
        }
        switch preferredSource {
        case .spotify: return spotifyProvider
        case .music: return appleMusicProvider
        case .browser: return nil
        case .none:
            if settings.musicApp == 2 { return spotifyProvider.isRunning() ? spotifyProvider : nil }
            if settings.musicApp == 1 { return appleMusicProvider.isRunning() ? appleMusicProvider : nil }
            if spotifyProvider.isRunning() { return spotifyProvider }
            if appleMusicProvider.isRunning() { return appleMusicProvider }
            return nil
        }
    }
}
