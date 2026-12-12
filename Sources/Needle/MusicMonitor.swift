import AppKit
import ApplicationServices
import Combine
import QuartzCore

/// Whether Needle is allowed to talk to a player, as far as we can tell.
enum PlayerAccess: String {
    case unknown, granted, denied, missing
}

/// Shared, observable access state so setup and the main window can show it.
final class MusicAccessModel: ObservableObject {
    static let shared = MusicAccessModel()
    @Published var music: PlayerAccess = .unknown
    @Published var spotify: PlayerAccess = .unknown

    func value(for source: MusicSource) -> PlayerAccess {
        source == .spotify ? spotify : music
    }
}

/// Monotonic playback clock that keeps UI progress, spinning vinyl, and synced
/// lyrics locked to the actual music player without timer drift.
struct PlaybackClock: Equatable {
    var anchorPosition: Double = 0
    var anchorTimestamp: CFTimeInterval = 0
    var duration: Double = 0
    var isPlaying: Bool = false

    func position(at now: CFTimeInterval) -> Double {
        let raw = isPlaying ? (anchorPosition + max(0, now - anchorTimestamp)) : anchorPosition
        guard duration > 0 else { return max(0, raw) }
        return min(max(raw, 0), duration)
    }

    mutating func sync(polledPosition: Double, duration: Double, isPlaying: Bool, now: CFTimeInterval, trackChanged: Bool) {
        self.duration = max(0, duration)
        let current = position(at: now)
        let drift = abs(polledPosition - current)

        if trackChanged || self.isPlaying != isPlaying || !isPlaying || drift > 0.35 {
            self.anchorPosition = max(0, polledPosition)
            self.anchorTimestamp = now
            self.isPlaying = isPlaying
        } else {
            // Smoothly absorb micro-drift without causing visible jumps
            self.anchorPosition = current + (polledPosition - current) * 0.25
            self.anchorTimestamp = now
            self.isPlaying = isPlaying
        }
    }

    mutating func seek(to position: Double, now: CFTimeInterval) {
        self.anchorPosition = duration > 0 ? min(max(position, 0), duration) : max(0, position)
        self.anchorTimestamp = now
    }
}

/// Reads active playback from `MusicManager` providers (Spotify, Apple Music, Browser media)
/// on a serial background queue, listens to DistributedNotificationCenter for instant state
/// changes, and drives smooth monotonic playback timing plus `MusicPlayerExtraState`.
final class MusicMonitor: ObservableObject {
    static let shared = MusicMonitor()

    @Published var extraState: MusicPlayerExtraState = .empty
    @Published var currentSnapshot: MusicProviderSnapshot? = nil

    let manager = MusicManager.shared

    private let model = AppModel.shared
    private let settings = Settings.shared
    private let access = MusicAccessModel.shared
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var clock = PlaybackClock()
    private var artTask: URLSessionDataTask?
    private var cachedArt: [String: NSImage] = [:]
    private var installChecks: [String: Bool] = [:]
    private var authorizing = false
    private var polling = false
    private var diaryBag = Set<AnyCancellable>()
    private var notificationSnapshots: [MusicProviderKind: MusicProviderSnapshot] = [:]
    private var notificationTimestamps: [MusicProviderKind: CFTimeInterval] = [:]
    private var lockActivity: NSObjectProtocol?
    private var lastPlayPauseCommandAt: CFTimeInterval = 0
    private let scriptQueue = DispatchQueue(label: "com.needleapp.applescript", qos: .userInitiated)

    private let spotifyBundle = "com.spotify.client"
    private let musicBundle = "com.apple.Music"

    var chosenPlayerName: String {
        switch settings.musicApp {
        case 1: return "Apple Music"
        case 2: return "Spotify"
        default: return "Spotify or Apple Music"
        }
    }

    func start() {
        observeDistributedNotifications()
        if settings.diaryRetentionDays > 0 {
            Diary.shared.pruneOlderThan(days: settings.diaryRetentionDays)
        } else {
            _ = Diary.shared
        }
        settings.$diaryRetentionDays
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { days in
                if days > 0 { Diary.shared.pruneOlderThan(days: days) }
            }
            .store(in: &diaryBag)

        probeAutomationConnections()
        refresh()

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        pollTimer?.tolerance = 0.15

        // 8 fps monotonic interpolation into lightweight PlaybackClockModel (never invalidating whole app views)
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 8.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        tickTimer?.tolerance = 0.03

        if let pollTimer { RunLoop.main.add(pollTimer, forMode: .common) }
        if let tickTimer { RunLoop.main.add(tickTimer, forMode: .common) }
    }

    private func observeDistributedNotifications() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] note in
            self?.ingestNotification(note, provider: .appleMusic)
            self?.refresh()
        }
        dnc.addObserver(forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] note in
            self?.ingestNotification(note, provider: .spotify)
            self?.refresh()
        }
    }

    private func ingestNotification(_ note: Notification, provider: MusicProviderKind) {
        guard let info = note.userInfo else { return }
        let stateStr = (info["Player State"] as? String)?.lowercased() ?? ""
        if stateStr == "stopped" {
            notificationSnapshots.removeValue(forKey: provider)
            notificationTimestamps.removeValue(forKey: provider)
            return
        }
        let title = (info["Name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let artist = (info["Artist"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let album = (info["Album"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTotal = (info["Total Time"] as? NSNumber)?.doubleValue
            ?? (info["Duration"] as? NSNumber)?.doubleValue
            ?? 0
        let duration = rawTotal > 1000 ? rawTotal / 1000.0 : rawTotal
        let rawPos = (info["Playback Position"] as? NSNumber)?.doubleValue
            ?? (info["Elapsed Time"] as? NSNumber)?.doubleValue
        let sameTrack = currentSnapshot?.provider == provider
            && currentSnapshot?.title == title
            && currentSnapshot?.artist == artist
        let position = rawPos ?? (sameTrack ? clock.position(at: CACurrentMediaTime()) : 0)
        let hasPosition = rawPos != nil
        let isPlaying = stateStr.contains("playing")
        let sourceName = provider == .spotify ? "Spotify" : "Apple Music"
        let artKey = provider == .spotify
            ? "spotify||\(title)|\(artist)"
            : "music|\(title)|\(artist)|\(album)"

        let snap = MusicProviderSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: max(0, duration),
            position: max(0, position),
            hasPosition: hasPosition,
            isPlaying: isPlaying,
            provider: provider,
            sourceName: sourceName,
            artKey: artKey,
            artURL: "",
            artwork: nil,
            isExplicit: nil,
            isLiked: nil,
            playerVolume: nil,
            canLike: provider == .appleMusic,
            canSeek: true,
            canControlVolume: true
        )
        notificationSnapshots[provider] = snap
        notificationTimestamps[provider] = CACurrentMediaTime()
        if currentSnapshot == nil || currentSnapshot?.provider == provider {
            applyPolledSnapshot(snap, error: nil, at: CACurrentMediaTime())
        }
    }

    private func fallbackNotificationSnapshot() -> MusicProviderSnapshot? {
        let now = CACurrentMediaTime()
        let order: [MusicProviderKind]
        switch settings.musicApp {
        case 1: order = [.appleMusic]
        case 2: order = [.spotify]
        default: order = [.spotify, .appleMusic]
        }
        for kind in order {
            guard let provider = manager.provider(for: kind),
                  provider.isEnabledInSettings,
                  provider.isRunning(),
                  var snap = notificationSnapshots[kind] else { continue }
            if snap.isPlaying, let ts = notificationTimestamps[kind] {
                let elapsed = max(0, now - ts)
                if snap.duration > 0 {
                    snap.position = min(snap.duration, snap.position + elapsed)
                } else {
                    snap.position += elapsed
                }
            }
            return snap
        }
        return nil
    }

    private func tick() {
        guard clock.isPlaying, clock.duration > 0 else { return }
        let pos = clock.position(at: CACurrentMediaTime())
        PlaybackClockModel.shared.update(position: pos, duration: clock.duration)
    }

    func setLockScreenActivity(_ active: Bool) {
        if active {
            if lockActivity == nil {
                lockActivity = ProcessInfo.processInfo.beginActivity(
                    options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                    reason: "Needle lock screen playback clock and live lyrics sync"
                )
            }
            refresh()
        } else if let token = lockActivity {
            ProcessInfo.processInfo.endActivity(token)
            lockActivity = nil
        }
    }

    private func isRunning(_ bundle: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundle }
    }

    private func isInstalled(_ bundle: String) -> Bool {
        if let cached = installChecks[bundle] { return cached }
        let ok = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil
        installChecks[bundle] = ok
        return ok
    }

    // MARK: Background Polling

    func refresh() {
        guard !authorizing, !polling else { return }

        let anyRunning = manager.providers.contains { $0.isEnabledInSettings && $0.isRunning() }
        guard anyRunning else {
            DispatchQueue.main.async {
                self.clearPlaybackState(error: nil)
            }
            return
        }

        polling = true
        scriptQueue.async { [weak self] in
            guard let self else { return }
            defer { self.polling = false }

            let result = self.manager.pollAll()
            let pollTime = CACurrentMediaTime()
            DispatchQueue.main.async {
                if let snap = result.snapshot {
                    if snap.provider == .appleMusic || snap.provider == .spotify {
                        self.notificationSnapshots[snap.provider] = snap
                        self.notificationTimestamps[snap.provider] = pollTime
                    }
                    self.applyPolledSnapshot(snap, error: result.error, at: pollTime)
                } else if let fallback = self.fallbackNotificationSnapshot() {
                    self.applyPolledSnapshot(fallback, error: result.error, at: pollTime)
                } else {
                    self.applyPolledSnapshot(nil, error: result.error, at: pollTime)
                }
            }
        }
    }

    private func clearPlaybackState(error: String?) {
        if !model.track.isEmpty {
            model.track = .none
            model.lyricLines = []
        }
        clock = PlaybackClock()
        PlaybackClockModel.shared.update(position: 0, duration: 0)
        if currentSnapshot != nil {
            currentSnapshot = nil
            manager.currentSnapshot = nil
        }
        let nextExtra = MusicPlayerExtraState(providerError: error)
        if extraState != nextExtra {
            extraState = nextExtra
            manager.extraState = nextExtra
        }
    }

    private func applyPolledSnapshot(_ found: MusicProviderSnapshot?, error: String?, at now: CFTimeInterval) {
        guard let snap = found, !snap.isEmpty else {
            clearPlaybackState(error: error)
            return
        }

        let prev = currentSnapshot
        var incoming = snap
        if let art = cachedArt[incoming.artKey] {
            incoming.artwork = art
        }

        let metaKey = ITunesMetadataCache.cacheKey(title: incoming.title, artist: incoming.artist, album: incoming.album)
        if incoming.isExplicit == nil, let cachedMeta = ITunesMetadataCache.shared.cachedEntry(forKey: metaKey) {
            incoming.isExplicit = cachedMeta.isExplicit
        }

        let changed = incoming.title != prev?.title
            || incoming.artist != prev?.artist
            || incoming.artKey != prev?.artKey
            || incoming.provider != prev?.provider
            || incoming.sourceName != prev?.sourceName
        let wasPlaying = prev?.isPlaying ?? model.track.isPlaying

        if !changed {
            let preserved = clock.position(at: now)
            let justToggledPause = (now - lastPlayPauseCommandAt) < 1.5
            let bogusZeroDuringToggle = (justToggledPause || !incoming.isPlaying) && incoming.position <= 0.05 && preserved > 2.0
            if !incoming.hasPosition || bogusZeroDuringToggle {
                incoming.position = preserved
            }
        }

        clock.sync(
            polledPosition: incoming.position,
            duration: incoming.duration,
            isPlaying: incoming.isPlaying,
            now: now,
            trackChanged: changed
        )
        incoming.position = clock.position(at: now)
        PlaybackClockModel.shared.update(position: incoming.position, duration: incoming.duration)

        currentSnapshot = incoming
        manager.currentSnapshot = incoming

        let nextExtra = MusicPlayerExtraState(
            isExplicit: incoming.isExplicit ?? false,
            playerVolume: incoming.playerVolume,
            canLike: incoming.canLike,
            canSeek: incoming.canSeek,
            canControlVolume: incoming.canControlVolume,
            providerError: error,
            activeSourceName: incoming.sourceName
        )
        if extraState != nextExtra {
            extraState = nextExtra
            manager.extraState = nextExtra
        }

        if let liked = incoming.isLiked {
            if model.isLiked != liked {
                model.isLiked = liked
            }
        } else if changed, model.isLiked {
            model.isLiked = false
        }

        if incoming.provider == .spotify || incoming.provider == .appleMusic {
            let legacyTrack = incoming.toTrack()
            // Avoid triggering AppModel.track objectWillChange on every 1s poll when only position ticked.
            let metadataChanged = changed
                || model.track.isPlaying != legacyTrack.isPlaying
                || model.track.duration != legacyTrack.duration
                || model.track.isExplicit != legacyTrack.isExplicit
                || (model.track.artwork !== legacyTrack.artwork)
                || abs(model.track.position - legacyTrack.position) > 1.5
            if metadataChanged {
                model.track = legacyTrack
            }

            if changed {
                loadArtwork(for: incoming)
                lookupExplicitIfNeeded(for: incoming)
                if incoming.provider == .appleMusic {
                    refreshAppleMusicFavorite(title: incoming.title, artist: incoming.artist)
                }
                if incoming.provider != .browser || !legacyTrack.artist.isEmpty {
                    LyricsService.shared.load(for: legacyTrack)
                } else {
                    LyricsService.shared.clear()
                }
                Diary.shared.record(legacyTrack)
                NotificationCenter.default.post(name: .needleTrackChanged, object: nil)
            }

            if wasPlaying != incoming.isPlaying {
                if incoming.isPlaying { Diary.shared.record(legacyTrack) }
                NotificationCenter.default.post(name: .needlePlaybackChanged, object: nil)
            }
        } else {
            if !model.track.isEmpty {
                model.track = .none
                model.lyricLines = []
            }
            if changed {
                loadArtwork(for: incoming)
                NotificationCenter.default.post(name: .needleTrackChanged, object: nil)
            }
            if wasPlaying != incoming.isPlaying {
                NotificationCenter.default.post(name: .needlePlaybackChanged, object: nil)
            }
        }
    }

    // MARK: Permission

    private func setAccess(_ value: PlayerAccess, for source: MusicSource) {
        if source == .spotify {
            if access.spotify != value { access.spotify = value }
        } else {
            if access.music != value { access.music = value }
        }
    }

    func probeAutomationConnections() {
        scriptQueue.async { [weak self] in
            guard let self else { return }
            let musicState = self.silentAutomationStatus(forBundle: self.musicBundle)
            let spotifyState = self.silentAutomationStatus(forBundle: self.spotifyBundle)
            DispatchQueue.main.async {
                self.setAccess(musicState, for: .music)
                self.setAccess(spotifyState, for: .spotify)
            }
        }
    }

    private func silentAutomationStatus(forBundle bundle: String) -> PlayerAccess {
        guard isInstalled(bundle) else { return .missing }
        guard let aeDesc = NSAppleEventDescriptor(bundleIdentifier: bundle).aeDesc else { return .unknown }
        let tcc = AEDeterminePermissionToAutomateTarget(aeDesc, typeWildCard, typeWildCard, false)
        switch tcc {
        case noErr:
            return .granted
        case OSStatus(errAEEventNotPermitted), OSStatus(-1743):
            return .denied
        default:
            return .unknown
        }
    }

    func authorize(_ source: MusicSource) {
        let bundle = source == .spotify ? spotifyBundle : musicBundle
        let name = source == .spotify ? "Spotify" : "Music"
        guard isInstalled(bundle) else {
            setAccess(.missing, for: source)
            return
        }
        manager.clearCooldown(for: source)
        setAccess(.unknown, for: source)
        authorizing = true
        scriptQueue.async {
            if !self.isRunning(bundle),
               let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                Thread.sleep(forTimeInterval: 0.4)
            }
            var tccStatus: OSStatus = noErr
            if let aeDesc = NSAppleEventDescriptor(bundleIdentifier: bundle).aeDesc {
                tccStatus = AEDeterminePermissionToAutomateTarget(aeDesc, typeWildCard, typeWildCard, true)
            }
            let res = AppleScriptRunner.execute("tell application \"\(name)\" to get player state as text")
            let state: PlayerAccess
            if res.errorCode == nil, res.stringValue != nil {
                state = .granted
            } else if res.isPermissionError || tccStatus == OSStatus(errAEEventNotPermitted) {
                state = .denied
            } else if res.isMissingAppError {
                state = .missing
            } else if tccStatus == noErr {
                state = .granted
            } else {
                state = .unknown
            }
            DispatchQueue.main.async {
                self.authorizing = false
                self.setAccess(state, for: source)
                self.refresh()
            }
        }
    }

    func openAutomationSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        NSWorkspace.shared.open(url)
    }

    // MARK: Artwork & Explicit Metadata

    private func loadArtwork(for snap: MusicProviderSnapshot) {
        if let art = cachedArt[snap.artKey] {
            applyArtwork(art, forKey: snap.artKey)
            return
        }

        if snap.provider == .appleMusic {
            let key = snap.artKey
            scriptQueue.async { [weak self] in
                guard let self else { return }
                if let data = self.manager.appleMusicProvider.fetchNativeArtworkData(),
                   let img = NSImage(data: data) {
                    DispatchQueue.main.async {
                        self.storeArt(img, forKey: key)
                    }
                    return
                }
                ITunesMetadataCache.shared.lookup(title: snap.title, artist: snap.artist, album: snap.album) { [weak self] _, entry in
                    guard let self, let entry else { return }
                    DispatchQueue.main.async {
                        self.applyExplicitFlag(entry.isExplicit, forTitle: snap.title, artist: snap.artist, album: snap.album)
                    }
                    if let artURL = entry.artworkURL {
                        self.downloadArt(from: artURL, key: key)
                    }
                }
            }
            return
        }

        guard let url = URL(string: snap.artURL), !snap.artURL.isEmpty else {
            ITunesMetadataCache.shared.lookup(title: snap.title, artist: snap.artist, album: snap.album) { [weak self] _, entry in
                guard let self, let entry else { return }
                DispatchQueue.main.async {
                    self.applyExplicitFlag(entry.isExplicit, forTitle: snap.title, artist: snap.artist, album: snap.album)
                }
                if let artURL = entry.artworkURL {
                    self.downloadArt(from: artURL, key: snap.artKey)
                }
            }
            return
        }
        downloadArt(from: url, key: snap.artKey)
    }

    private func refreshAppleMusicFavorite(title: String, artist: String) {
        scriptQueue.async { [weak self] in
            guard let self else { return }
            let fav = self.manager.appleMusicProvider.readFavoriteState()
            DispatchQueue.main.async {
                guard var current = self.currentSnapshot,
                      current.provider == .appleMusic,
                      current.title == title,
                      current.artist == artist else { return }
                if let val = fav.value {
                    current.isLiked = val
                    self.model.isLiked = val
                }
                current.canLike = fav.supported
                self.currentSnapshot = current
                self.manager.currentSnapshot = current
                if self.extraState.canLike != fav.supported {
                    self.extraState.canLike = fav.supported
                    self.manager.extraState = self.extraState
                }
            }
        }
    }

    private func lookupExplicitIfNeeded(for snap: MusicProviderSnapshot) {
        guard snap.provider == .spotify || snap.provider == .appleMusic else { return }
        let metaKey = ITunesMetadataCache.cacheKey(title: snap.title, artist: snap.artist, album: snap.album)
        if let cached = ITunesMetadataCache.shared.cachedEntry(forKey: metaKey) {
            applyExplicitFlag(cached.isExplicit, forTitle: snap.title, artist: snap.artist, album: snap.album)
            return
        }
        ITunesMetadataCache.shared.lookup(title: snap.title, artist: snap.artist, album: snap.album) { [weak self] _, entry in
            guard let self, let entry else { return }
            DispatchQueue.main.async {
                self.applyExplicitFlag(entry.isExplicit, forTitle: snap.title, artist: snap.artist, album: snap.album)
            }
        }
    }

    private func applyExplicitFlag(_ isExplicit: Bool, forTitle title: String, artist: String, album: String) {
        guard var current = currentSnapshot,
              current.title == title,
              current.artist == artist,
              current.album == album else { return }
        current.isExplicit = isExplicit
        currentSnapshot = current
        manager.currentSnapshot = current
        if extraState.isExplicit != isExplicit {
            extraState.isExplicit = isExplicit
            manager.extraState = extraState
        }
        if model.track.title == title && model.track.artist == artist && model.track.isExplicit != isExplicit {
            var updatedTrack = model.track
            updatedTrack.isExplicit = isExplicit
            model.track = updatedTrack
        }
    }

    private func downloadArt(from url: URL, key: String) {
        artTask?.cancel()
        artTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data, let image = NSImage(data: data) else { return }
            DispatchQueue.main.async {
                self.storeArt(image, forKey: key)
            }
        }
        artTask?.resume()
    }

    private func storeArt(_ image: NSImage, forKey key: String) {
        if cachedArt.count > 60 { cachedArt.removeAll() }
        cachedArt[key] = image
        applyArtwork(image, forKey: key)
    }

    private func applyArtwork(_ image: NSImage, forKey key: String) {
        if model.track.artKey == key {
            var updated = model.track
            updated.artwork = image
            model.track = updated
        }
        if var snap = currentSnapshot, snap.artKey == key {
            snap.artwork = image
            currentSnapshot = snap
            manager.currentSnapshot = snap
        }
    }

    // MARK: Transport & Controls

    enum Command {
        case playPause, next, previous, play, pause

        var providerCommand: MusicCommand {
            switch self {
            case .playPause: return .playPause
            case .next: return .next
            case .previous: return .previous
            case .play: return .play
            case .pause: return .pause
            }
        }
    }

    func send(_ command: Command) {
        guard let provider = manager.activeTargetProvider(preferredSource: model.track.source, settings: settings) else {
            return
        }
        if command == .playPause || command == .pause || command == .play {
            let now = CACurrentMediaTime()
            lastPlayPauseCommandAt = now
            let frozen = clock.position(at: now)
            let targetPlaying: Bool = {
                switch command {
                case .playPause: return !clock.isPlaying
                case .play: return true
                case .pause: return false
                default: return clock.isPlaying
                }
            }()
            clock.sync(polledPosition: frozen, duration: clock.duration, isPlaying: targetPlaying, now: now, trackChanged: false)
            PlaybackClockModel.shared.update(position: frozen, duration: clock.duration)
            if !model.track.isEmpty {
                var t = model.track
                t.position = frozen
                t.isPlaying = targetPlaying
                model.track = t
            }
        }
        let cmd = command.providerCommand
        scriptQueue.async { [weak self] in
            let res = provider.send(cmd)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if case .failure(let err) = res {
                    self?.publishError(err.errorDescription)
                }
                self?.refresh()
            }
        }
    }

    func seek(to fraction: Double) {
        guard let provider = manager.activeTargetProvider(preferredSource: model.track.source, settings: settings) else {
            return
        }
        let totalDuration = currentSnapshot?.duration ?? model.track.duration
        let targetPos = max(0, min(totalDuration, totalDuration * fraction))
        clock.seek(to: targetPos, now: CACurrentMediaTime())
        PlaybackClockModel.shared.update(position: targetPos, duration: totalDuration)

        if !model.track.isEmpty {
            var t = model.track
            t.position = targetPos
            model.track = t
        }
        if var snap = currentSnapshot {
            snap.position = targetPos
            currentSnapshot = snap
            manager.currentSnapshot = snap
        }

        scriptQueue.async { [weak self] in
            let res = provider.seek(to: targetPos)
            if case .failure(let err) = res {
                DispatchQueue.main.async {
                    self?.publishError(err.errorDescription)
                }
            }
        }
    }

    func setPlayerVolume(_ normalizedVolume: Double) {
        guard let provider = manager.activeTargetProvider(preferredSource: model.track.source, settings: settings) else {
            return
        }
        let clamped = min(max(normalizedVolume, 0), 1)
        if var snap = currentSnapshot {
            snap.playerVolume = clamped
            currentSnapshot = snap
            manager.currentSnapshot = snap
        }
        extraState.playerVolume = clamped
        manager.extraState = extraState

        scriptQueue.async { [weak self] in
            let res = provider.setVolume(clamped)
            if case .failure(let err) = res {
                DispatchQueue.main.async {
                    self?.publishError(err.errorDescription)
                }
            }
        }
    }

    func toggleLike() {
        let current = currentSnapshot?.isLiked ?? model.isLiked
        guard let provider = manager.activeTargetProvider(preferredSource: model.track.source, settings: settings),
              extraState.canLike else {
            model.isLiked.toggle()
            return
        }

        let optimistic = !current
        model.isLiked = optimistic
        if var snap = currentSnapshot {
            snap.isLiked = optimistic
            currentSnapshot = snap
            manager.currentSnapshot = snap
        }

        scriptQueue.async { [weak self] in
            let res = provider.toggleLike(currentValue: current)
            DispatchQueue.main.async {
                guard let self else { return }
                switch res {
                case .success(let updated):
                    self.model.isLiked = updated
                    if var snap = self.currentSnapshot {
                        snap.isLiked = updated
                        self.currentSnapshot = snap
                        self.manager.currentSnapshot = snap
                    }
                case .failure(let err):
                    self.model.isLiked = current
                    if var snap = self.currentSnapshot {
                        snap.isLiked = current
                        self.currentSnapshot = snap
                        self.manager.currentSnapshot = snap
                    }
                    self.publishError(err.errorDescription)
                }
            }
        }
    }

    private func publishError(_ message: String?) {
        extraState.providerError = message
        manager.extraState = extraState
    }
}

extension Notification.Name {
    static let needleTrackChanged = Notification.Name("needle.trackChanged")
    static let needlePlaybackChanged = Notification.Name("needle.playbackChanged")
}
