import AppKit
import Combine
import Foundation

/// Manages Needle version checks, structured release notes, update downloads,
/// and graceful offline/network error handling.
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    struct ReleaseNote: Identifiable, Codable, Equatable {
        let id: String
        let version: String
        let date: String
        let title: String
        let highlights: [String]
    }

    private struct RemoteManifest: Decodable {
        let version: String
        let build: String?
        let downloadURL: String?
        let notes: [ReleaseNote]?
    }

    static let defaultFeedURL = URL(string: "https://needlemac.com/version.json")!

    let currentVersion: String
    let currentBuild: String

    @Published var latestVersion: String?
    @Published var updateAvailable: Bool = false
    @Published var isChecking: Bool = false
    @Published var isDownloading: Bool = false
    @Published var downloadProgress: Double = 0
    @Published var statusMessage: String
    @Published var lastChecked: Date?
    @Published var preparedInstallerURL: URL?
    @Published var releaseNotes: [ReleaseNote]
    @Published var automaticUpdates: Bool {
        didSet { defaults.set(automaticUpdates, forKey: Self.autoUpdatesKey) }
    }

    private static let autoUpdatesKey = "needle.automaticUpdates"
    private let defaults: UserDefaults
    private let feedURL: URL
    private var pendingDownloadURL: URL?
    private var progressObservation: NSKeyValueObservation?
    private var activeDownloadTask: URLSessionDownloadTask?

    init(defaults: UserDefaults = .standard, feedURL: URL = UpdateManager.defaultFeedURL) {
        self.defaults = defaults
        self.feedURL = feedURL

        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "1.4.0"
        let build = (info?["CFBundleVersion"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "140"
        self.currentVersion = version
        self.currentBuild = build
        self.statusMessage = "NotchGroove \(version) (build \(build))"
        self.automaticUpdates = defaults.object(forKey: Self.autoUpdatesKey) as? Bool ?? true
        self.releaseNotes = Self.builtInReleaseNotes
    }

    deinit {
        progressObservation?.invalidate()
        activeDownloadTask?.cancel()
    }

    func checkForUpdates() {
        guard !isChecking else { return }
        isChecking = true
        statusMessage = "Checking for updates…"

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)

        var request = URLRequest(url: feedURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("NotchGroove/\(currentVersion) (macOS)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false
                self.lastChecked = Date()

                if let error {
                    self.updateAvailable = false
                    self.statusMessage = self.friendlyNetworkMessage(for: error)
                    return
                }

                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    self.updateAvailable = false
                    if http.statusCode == 404 {
                        self.latestVersion = self.currentVersion
                        self.statusMessage = "NotchGroove \(self.currentVersion) is up to date."
                    } else {
                        self.statusMessage = "Update server returned HTTP \(http.statusCode). Running v\(self.currentVersion)."
                    }
                    return
                }

                guard let data,
                      let manifest = try? JSONDecoder().decode(RemoteManifest.self, from: data),
                      !manifest.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.updateAvailable = false
                    self.statusMessage = "Could not read update feed. Running v\(self.currentVersion)."
                    return
                }

                self.latestVersion = manifest.version
                if let remoteNotes = manifest.notes, !remoteNotes.isEmpty {
                    self.releaseNotes = remoteNotes
                }
                if let rawURL = manifest.downloadURL, let url = URL(string: rawURL) {
                    self.pendingDownloadURL = url
                }

                if Self.isVersion(manifest.version, newerThan: self.currentVersion) {
                    self.updateAvailable = true
                    self.statusMessage = "NotchGroove \(manifest.version) is available."
                } else {
                    self.updateAvailable = false
                    self.statusMessage = "NotchGroove \(self.currentVersion) is up to date."
                }
            }
        }.resume()
    }

    func downloadAndPrepareUpdate() {
        guard !isDownloading else { return }
        guard updateAvailable, let url = pendingDownloadURL else {
            statusMessage = "No downloadable update package is currently available."
            return
        }

        isDownloading = true
        downloadProgress = 0
        statusMessage = "Downloading NotchGroove \(latestVersion ?? "")…"

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 120
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)

        let task = session.downloadTask(with: url) { [weak self] tempURL, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.progressObservation?.invalidate()
                self.progressObservation = nil
                self.activeDownloadTask = nil
                self.isDownloading = false

                if let error {
                    self.downloadProgress = 0
                    self.statusMessage = "Download failed: \(self.friendlyNetworkMessage(for: error))"
                    return
                }

                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    self.downloadProgress = 0
                    self.statusMessage = "Download failed (HTTP \(http.statusCode))."
                    return
                }

                guard let tempURL else {
                    self.downloadProgress = 0
                    self.statusMessage = "Downloaded package was missing."
                    return
                }

                do {
                    let updatesDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("NeedleUpdates", isDirectory: true)
                    try FileManager.default.createDirectory(at: updatesDir, withIntermediateDirectories: true)
                    let fileName = url.lastPathComponent.isEmpty ? "NotchGroove-Update.dmg" : url.lastPathComponent
                    let destURL = updatesDir.appendingPathComponent(fileName)
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: destURL)
                    self.preparedInstallerURL = destURL
                    self.downloadProgress = 1.0
                    self.statusMessage = "Update ready: \(fileName)"
                } catch {
                    self.downloadProgress = 0
                    self.statusMessage = "Could not prepare update: \(error.localizedDescription)"
                }
            }
        }

        progressObservation = task.progress.observe(\.fractionCompleted, options: [.new]) { [weak self] prog, _ in
            DispatchQueue.main.async {
                self?.downloadProgress = min(max(prog.fractionCompleted, 0), 1)
            }
        }
        activeDownloadTask = task
        task.resume()
    }

    func relaunchApp() {
        if let installerURL = preparedInstallerURL,
           FileManager.default.fileExists(atPath: installerURL.path) {
            NSWorkspace.shared.open(installerURL)
        }

        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            statusMessage = "Relaunch applies when running inside NotchGroove.app."
            return
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        let escapedPath = bundleURL.path.replacingOccurrences(of: "'", with: "'\\''")
        process.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.1; done; open -n '\(escapedPath)'"]
        try? process.run()

        DispatchQueue.main.async {
            NSApp.terminate(nil)
        }
    }

    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let a = parseVersionComponents(candidate)
        let b = parseVersionComponents(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let lhs = i < a.count ? a[i] : 0
            let rhs = i < b.count ? b[i] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    private static func parseVersionComponents(_ raw: String) -> [Int] {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
            .split(separator: "-", maxSplits: 1)
            .first
            .map(String.init) ?? ""
        return cleaned.split(separator: ".").map { Int($0) ?? 0 }
    }

    private func friendlyNetworkMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                return "Offline — connect to the internet to check for updates. Running v\(currentVersion)."
            case NSURLErrorTimedOut:
                return "Update check timed out. Running v\(currentVersion)."
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed:
                return "Update server unreachable. Running v\(currentVersion)."
            default:
                break
            }
        }
        return "Could not check for updates (\(error.localizedDescription))."
    }

    private static let builtInReleaseNotes: [ReleaseNote] = [
        ReleaseNote(
            id: "1.4.0",
            version: "1.4.0",
            date: "2026",
            title: "NotchGroove (v1.4.0)",
            highlights: [
                "Focused MusicManager supporting Spotify and Apple Music with persistent connection state, explicit badge & like sync",
                "Real-time ScreenCaptureKit + Accelerate/vDSP BeatDetector driving 5 Beat Glow styles (including Island Rim & Over All Apps) and Waveform lyrics",
                "Searchable 15-section Settings with Light/Dark/System appearance, Privacy permissions dashboard, Live Lock Screen preview, and built-in Update Manager",
                "MET Norway + Open-Meteo weather with city search & CoreLocation, local Listening Diary analytics/export, and 90+ categorized Painted Wallpapers"
            ]
        ),
        ReleaseNote(
            id: "1.3.2",
            version: "1.3.2",
            date: "2026",
            title: "NotchGroove — Polish & Live Audio",
            highlights: [
                "Notch Island Liquid Glass mode, cover flip animation, click-anywhere open & 1s pointer auto-close",
                "Listening Diary search, date filters, listening duration tracking, top stats, and JSON/CSV export",
                "14 Kinetic Lyric styles (Stars constellation, Lens, Big Words, Terminal), 14 Live Wallpapers, and ScreenCaptureKit vDSP Beat Glow"
            ]
        ),
        ReleaseNote(
            id: "1.3.1",
            version: "1.3.1",
            date: "2026",
            title: "Monotonic Playback & Notch Refinements",
            highlights: [
                "Smooth 12 fps PlaybackClock interpolation with external seek snap",
                "Improved Apple Music & Spotify artwork extraction and iTunes fallback",
                "Top-bezel IslandPanel geometry and vibrant album accent palette"
            ]
        ),
        ReleaseNote(
            id: "1.3.0",
            version: "1.3.0",
            date: "2026",
            title: "Big Island, Desktop Modes & Lock Stage",
            highlights: [
                "Compact & Big Notch Island with Calendar, Weather, Notes, Timer, and Tasks",
                "Desktop Turntable, Sleeve, Aura, Lyrics, and Live Wallpaper modes",
                "5-Band Equalizer profile and 96+ procedural Painted Wallpapers"
            ]
        )
    ]
}
