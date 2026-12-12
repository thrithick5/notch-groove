import CryptoKit
import Foundation

/// Detailed parse output distinguishing genuine `<mm:ss.xx>` word-level timing
/// from line-level `[mm:ss.xx]` LRC timing.
struct LRCParseResult {
    var lines: [LyricLine]
    var hasWordLevelTiming: Bool
}

/// On-disk cache entry stored under `Application Support/Needle/LyricsCache/<hash>.json`.
struct CachedLyricsEntry: Codable {
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var syncedLyrics: String?
    var plainLyrics: String?
    var instrumental: Bool
    var hasWordLevelTiming: Bool
    var source: String
    var cachedAt: Date
    var notFound: Bool
}

private struct LRCLIBRecord: Decodable {
    var id: Int?
    var trackName: String?
    var artistName: String?
    var albumName: String?
    var duration: Double?
    var instrumental: Bool?
    var plainLyrics: String?
    var syncedLyrics: String?
}

/// Fetches time-synced lyrics from LRCLIB (`/api/get` with `/api/search` fallback),
/// caches responses on disk, and distinguishes genuine word-level timing from
/// line-level timing and plain lyrics.
final class LyricsService: ObservableObject {
    static let shared = LyricsService()

    @Published private(set) var lyricsAreWordSynced: Bool = false
    @Published private(set) var lyricsError: String? = nil
    @Published private(set) var plainLyrics: String = ""
    @Published private(set) var hasSyncedLyrics: Bool = false
    @Published private(set) var isOffline: Bool = false
    @Published private(set) var lastSource: String = ""

    private var task: URLSessionDataTask?
    private var currentKey = ""
    private var lastTrack: Track?
    private var activeToken = UUID()

    private let cacheDirectory: URL

    init(cacheDirectory: URL? = nil) {
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.cacheDirectory = base.appendingPathComponent("Needle/LyricsCache", isDirectory: true)
        }
    }

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    func load(for track: Track, forceRefresh: Bool = false) {
        guard !track.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let key = trackKey(for: track)
        if !forceRefresh && key == currentKey { return }
        currentKey = key
        lastTrack = track

        let token = UUID()
        activeToken = token
        task?.cancel()

        DispatchQueue.main.async {
            AppModel.shared.lyricsLoading = true
            AppModel.shared.lyricsMissing = false
            AppModel.shared.lyricLines = []
            self.lyricsAreWordSynced = false
            self.lyricsError = nil
            self.plainLyrics = ""
            self.hasSyncedLyrics = false
            self.isOffline = false
            self.lastSource = ""
        }

        if !forceRefresh, let cached = readCache(for: track) {
            let expiredNotFound = cached.notFound && Date().timeIntervalSince(cached.cachedAt) > 24 * 3600
            if !expiredNotFound {
                applyResolvedRecord(
                    syncedLyrics: cached.syncedLyrics,
                    plainLyrics: cached.plainLyrics,
                    instrumental: cached.instrumental,
                    source: "cache (\(cached.source))",
                    token: token,
                    shouldCache: false,
                    track: track
                )
                return
            }
        }

        fetchFromGetEndpoint(track: track, token: token)
    }

    func retry() {
        guard let track = lastTrack else { return }
        load(for: track, forceRefresh: true)
    }

    func clear() {
        currentKey = ""
        lastTrack = nil
        activeToken = UUID()
        task?.cancel()
        DispatchQueue.main.async {
            AppModel.shared.lyricLines = []
            AppModel.shared.lyricsLoading = false
            AppModel.shared.lyricsMissing = false
            self.lyricsAreWordSynced = false
            self.lyricsError = nil
            self.plainLyrics = ""
            self.hasSyncedLyrics = false
            self.isOffline = false
            self.lastSource = ""
        }
    }

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    func cacheSizeBytes() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        return files.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    // MARK: - Networking

    private func fetchFromGetEndpoint(track: Track, token: UUID) {
        guard var comps = URLComponents(string: "https://lrclib.net/api/get") else {
            applyFailure(message: "Invalid lyrics URL.", offline: false, token: token)
            return
        }
        var items = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist)
        ]
        if !track.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: track.album))
        }
        if track.duration > 1 {
            items.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        comps.queryItems = items

        guard let url = comps.url else {
            applyFailure(message: "Failed to build lyrics query.", offline: false, token: token)
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Needle for Mac (https://needlemac.com)", forHTTPHeaderField: "User-Agent")

        task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                if (error as NSError).code == NSURLErrorCancelled { return }
                self.handleNetworkError(error, token: token)
                return
            }

            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 {
                self.fetchFromSearchEndpoint(track: track, token: token)
                return
            }

            guard (200...299).contains(status), let data else {
                if status >= 500 {
                    self.applyFailure(message: "Lyrics service unavailable (HTTP \(status)).", offline: false, token: token)
                } else {
                    self.fetchFromSearchEndpoint(track: track, token: token)
                }
                return
            }

            if let record = try? JSONDecoder().decode(LRCLIBRecord.self, from: data) {
                let hasSynced = !(record.syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                let hasPlain = !(record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                if !hasSynced && !hasPlain && record.instrumental != true {
                    self.fetchFromSearchEndpoint(track: track, token: token)
                    return
                }
                self.applyResolvedRecord(
                    syncedLyrics: record.syncedLyrics,
                    plainLyrics: record.plainLyrics,
                    instrumental: record.instrumental ?? false,
                    source: "lrclib-get",
                    token: token,
                    shouldCache: true,
                    track: track
                )
            } else {
                self.fetchFromSearchEndpoint(track: track, token: token)
            }
        }
        task?.resume()
    }

    private func fetchFromSearchEndpoint(track: Track, token: UUID) {
        guard var comps = URLComponents(string: "https://lrclib.net/api/search") else {
            applyFailure(message: "Invalid search URL.", offline: false, token: token)
            return
        }
        var items = [URLQueryItem(name: "track_name", value: track.title)]
        if !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: track.artist))
        }
        comps.queryItems = items

        guard let url = comps.url else {
            applyFailure(message: "Failed to build search query.", offline: false, token: token)
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Needle for Mac (https://needlemac.com)", forHTTPHeaderField: "User-Agent")

        task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                if (error as NSError).code == NSURLErrorCancelled { return }
                self.handleNetworkError(error, token: token)
                return
            }

            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status), let data else {
                self.applyFailure(message: "Lyrics search failed (HTTP \(status)).", offline: false, token: token)
                return
            }

            guard let candidates = try? JSONDecoder().decode([LRCLIBRecord].self, from: data),
                  let best = self.pickBestCandidate(candidates, for: track) else {
                self.applyResolvedRecord(
                    syncedLyrics: nil,
                    plainLyrics: nil,
                    instrumental: false,
                    source: "lrclib-not-found",
                    token: token,
                    shouldCache: true,
                    track: track
                )
                return
            }

            self.applyResolvedRecord(
                syncedLyrics: best.syncedLyrics,
                plainLyrics: best.plainLyrics,
                instrumental: best.instrumental ?? false,
                source: "lrclib-search",
                token: token,
                shouldCache: true,
                track: track
            )
        }
        task?.resume()
    }

    private func pickBestCandidate(_ candidates: [LRCLIBRecord], for track: Track) -> LRCLIBRecord? {
        guard !candidates.isEmpty else { return nil }
        let targetDuration = track.duration

        func score(_ item: LRCLIBRecord) -> Double {
            var s = 0.0
            let synced = !(item.syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            let plain = !(item.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            if synced { s += 100 }
            else if plain { s += 40 }
            if item.instrumental == true { s += 10 }

            if targetDuration > 1, let d = item.duration, d > 1 {
                let diff = abs(d - targetDuration)
                if diff <= 3 { s += 30 }
                else if diff <= 10 { s += 15 }
                else if diff <= 25 { s += 2 }
                else { s -= min(diff, 60) }
            }

            if let a = item.artistName?.lowercased(), !track.artist.isEmpty,
               a.contains(track.artist.lowercased()) || track.artist.lowercased().contains(a) {
                s += 20
            }
            if let t = item.trackName?.lowercased(), !track.title.isEmpty,
               t == track.title.lowercased() {
                s += 15
            }
            return s
        }

        return candidates.max(by: { score($0) < score($1) })
    }

    private func handleNetworkError(_ error: Error, token: UUID) {
        let nsError = error as NSError
        let offlineCodes: Set<Int> = [
            NSURLErrorNotConnectedToInternet,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorDataNotAllowed,
            NSURLErrorCannotFindHost,
            NSURLErrorDNSLookupFailed
        ]
        let offline = nsError.domain == NSURLErrorDomain && offlineCodes.contains(nsError.code)
        let msg = offline
            ? "You appear to be offline. Connect to the internet to fetch lyrics."
            : error.localizedDescription
        applyFailure(message: msg, offline: offline, token: token)
    }

    private func applyResolvedRecord(
        syncedLyrics: String?,
        plainLyrics: String?,
        instrumental: Bool,
        source: String,
        token: UUID,
        shouldCache: Bool,
        track: Track
    ) {
        let cleanSynced = syncedLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanPlain = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parsed = cleanSynced.isEmpty
            ? LRCParseResult(lines: [], hasWordLevelTiming: false)
            : LRC.parseDetailed(cleanSynced)

        if shouldCache {
            let entry = CachedLyricsEntry(
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration,
                syncedLyrics: cleanSynced.isEmpty ? nil : cleanSynced,
                plainLyrics: cleanPlain.isEmpty ? nil : cleanPlain,
                instrumental: instrumental,
                hasWordLevelTiming: parsed.hasWordLevelTiming,
                source: source,
                cachedAt: Date(),
                notFound: parsed.lines.isEmpty && cleanPlain.isEmpty && !instrumental
            )
            writeCache(entry, for: track)
        }

        DispatchQueue.main.async {
            guard self.activeToken == token else { return }
            AppModel.shared.lyricsLoading = false
            AppModel.shared.lyricLines = parsed.lines
            AppModel.shared.lyricsMissing = parsed.lines.isEmpty
            self.lyricsAreWordSynced = parsed.hasWordLevelTiming
            self.hasSyncedLyrics = !parsed.lines.isEmpty
            self.plainLyrics = cleanPlain
            self.isOffline = false
            self.lastSource = source
            self.lyricsError = (parsed.lines.isEmpty && cleanPlain.isEmpty && !instrumental)
                ? "No lyrics found for this track."
                : nil
        }
    }

    private func applyFailure(message: String, offline: Bool, token: UUID) {
        DispatchQueue.main.async {
            guard self.activeToken == token else { return }
            AppModel.shared.lyricsLoading = false
            AppModel.shared.lyricLines = []
            AppModel.shared.lyricsMissing = true
            self.lyricsAreWordSynced = false
            self.hasSyncedLyrics = false
            self.plainLyrics = ""
            self.isOffline = offline
            self.lyricsError = message
        }
    }

    // MARK: - Disk Cache

    private func trackKey(for track: Track) -> String {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let dur = Int(track.duration.rounded())
        return "\(title)|\(artist)|\(album)|\(dur)"
    }

    private func cacheURL(for track: Track) -> URL {
        let digest = SHA256.hash(data: Data(trackKey(for: track).utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(hex).json")
    }

    private func readCache(for track: Track) -> CachedLyricsEntry? {
        let url = cacheURL(for: track)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedLyricsEntry.self, from: data)
    }

    private func writeCache(_ entry: CachedLyricsEntry, for track: Track) {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let url = cacheURL(for: track)
        if let data = try? JSONEncoder().encode(entry) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - LRC

enum LRC {
    private static let timeTag = try! NSRegularExpression(
        pattern: "\\[(\\d{1,2}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"
    )
    private static let wordTag = try! NSRegularExpression(
        pattern: "<(\\d{1,2}):(\\d{1,2})(?:[.:](\\d{1,3}))?>"
    )

    static func parse(_ text: String) -> [LyricLine] {
        parseDetailed(text).lines
    }

    static func parseDetailed(_ text: String) -> LRCParseResult {
        var lines: [LyricLine] = []
        var sawGenuineWordTags = false

        for raw in text.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Every line may carry several timestamps (repeats / translations).
            let ns = trimmed as NSString
            let matches = timeTag.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }

            var contentStart = 0
            var times: [Double] = []
            for m in matches {
                times.append(seconds(ns.substring(with: m.range(at: 1)),
                                     ns.substring(with: m.range(at: 2)),
                                     m.range(at: 3).location == NSNotFound ? "" : ns.substring(with: m.range(at: 3))))
                contentStart = max(contentStart, m.range.location + m.range.length)
            }

            let rawBody = ns.substring(from: min(contentStart, ns.length)).trimmingCharacters(in: .whitespaces)
            if rawBody.isEmpty { continue }

            let words = parseWords(rawBody, lineStart: times[0])
            let cleanBody: String
            if !words.isEmpty {
                sawGenuineWordTags = true
                cleanBody = words.map(\.text).joined(separator: " ")
            } else {
                cleanBody = rawBody
            }

            for t in times {
                var line = LyricLine(time: t, end: t + 3.0, text: cleanBody, words: [])
                if !words.isEmpty {
                    let offset = t - times[0]
                    line.words = words.map { LyricWord(time: $0.time + offset, text: $0.text) }
                    line.end = (line.words.last?.time ?? t) + 0.6
                }
                lines.append(line)
            }
        }

        lines.sort { $0.time < $1.time }
        // Give each line a duration that runs into the next one.
        for i in lines.indices {
            if i + 1 < lines.count {
                let next = lines[i + 1].time
                if lines[i].end > next || lines[i].words.isEmpty {
                    lines[i].end = max(lines[i].time + 0.4, next)
                }
            } else {
                lines[i].end = max(lines[i].end, lines[i].time + 2.4)
            }
            if lines[i].words.isEmpty {
                lines[i].words = splitWords(lines[i].text, start: lines[i].time, end: lines[i].end)
            }
        }
        return LRCParseResult(lines: lines, hasWordLevelTiming: sawGenuineWordTags)
    }

    private static func parseWords(_ body: String, lineStart: Double) -> [LyricWord] {
        let ns = body as NSString
        let matches = wordTag.matches(in: body, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [] }

        var words: [LyricWord] = []
        for (i, m) in matches.enumerated() {
            let start = m.range.location + m.range.length
            let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            guard end > start else { continue }
            let text = ns.substring(with: NSRange(location: start, length: end - start))
                .replacingOccurrences(of: "<", with: "")
                .trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            let t = seconds(ns.substring(with: m.range(at: 1)),
                            ns.substring(with: m.range(at: 2)),
                            m.range(at: 3).location == NSNotFound ? "" : ns.substring(with: m.range(at: 3)))
            words.append(LyricWord(time: max(lineStart, t), text: text))
        }
        return words
    }

    /// Splits a plain line into words, weighting each by its length so long
    /// words stay on screen longer — this is what makes plain LRC feel word by
    /// word.
    static func splitWords(_ text: String, start: Double, end: Double) -> [LyricWord] {
        let parts = text.components(separatedBy: " ").filter { !$0.isEmpty }
        guard !parts.isEmpty else { return [] }
        let total = parts.reduce(0) { $0 + max($1.count, 1) }
        let span = max(end - start, 0.4)
        var out: [LyricWord] = []
        var cursor = start
        for p in parts {
            out.append(LyricWord(time: cursor, text: p))
            cursor += span * Double(max(p.count, 1)) / Double(total)
        }
        return out
    }

    private static func seconds(_ mm: String, _ ss: String, _ frac: String) -> Double {
        let m = Double(mm) ?? 0
        let s = Double(ss) ?? 0
        var f = 0.0
        if !frac.isEmpty {
            f = (Double(frac) ?? 0) / pow(10, Double(frac.count))
        }
        return m * 60 + s + f
    }
}
