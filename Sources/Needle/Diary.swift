import Combine
import Foundation

enum DiaryDateFilter: String, CaseIterable, Identifiable {
    case today
    case week
    case month
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .week: return "This Week"
        case .month: return "This Month"
        case .all: return "All Time"
        }
    }
}

/// A local record of what you played. Never leaves the Mac.
final class Diary: ObservableObject {
    static let shared = Diary()

    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        var title: String
        var artist: String
        var album: String
        var source: String
        var date: Date
        var seconds: Double
        var artworkRef: String?
        var durationListened: Double
        var trackDuration: Double

        enum CodingKeys: String, CodingKey {
            case id, title, artist, album, source, date, seconds
            case artworkRef, durationListened, trackDuration
        }

        init(id: UUID = UUID(),
             title: String,
             artist: String,
             album: String,
             source: String,
             date: Date,
             seconds: Double,
             artworkRef: String? = nil,
             durationListened: Double = 0,
             trackDuration: Double? = nil) {
            self.id = id
            self.title = title
            self.artist = artist
            self.album = album
            self.source = source
            self.date = date
            self.seconds = seconds
            self.artworkRef = artworkRef
            self.durationListened = max(0, durationListened)
            self.trackDuration = trackDuration ?? seconds
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
            artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
            album = try c.decodeIfPresent(String.self, forKey: .album) ?? ""
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? "none"
            date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
            seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
            artworkRef = try c.decodeIfPresent(String.self, forKey: .artworkRef)
            trackDuration = try c.decodeIfPresent(Double.self, forKey: .trackDuration) ?? seconds
            durationListened = max(0, try c.decodeIfPresent(Double.self, forKey: .durationListened) ?? 0)
        }
    }

    @Published private(set) var entries: [Entry] = []

    private var lastKey = ""
    private let fileURL: URL
    private var progressTimer: Timer?

    init(fileURL: URL? = nil) {
        let isSharedStore = (fileURL == nil)
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("Needle", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("diary.json")
        }
        load()
        if isSharedStore {
            let timer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
                guard let self else { return }
                let track = AppModel.shared.track
                if track.isPlaying && !track.isEmpty {
                    self.recordProgress(for: track, elapsed: 10.0)
                }
            }
            timer.tolerance = 1.0
            RunLoop.main.add(timer, forMode: .common)
            self.progressTimer = timer
        }
    }

    deinit {
        progressTimer?.invalidate()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Entry].self, from: data) else { return }
        entries = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func record(_ t: Track) {
        guard AppModel.shared.settings.diaryEnabled, !t.title.isEmpty else { return }
        let key = "\(t.title)|\(t.artist)"
        let now = Date()
        if key == lastKey, let last = entries.last, now.timeIntervalSince(last.date) < 120 { return }
        lastKey = key
        let art = !t.artURL.isEmpty ? t.artURL : (!t.artKey.isEmpty ? t.artKey : nil)
        entries.append(Entry(title: t.title,
                             artist: t.artist,
                             album: t.album,
                             source: t.source.rawValue,
                             date: now,
                             seconds: t.duration,
                             artworkRef: art,
                             durationListened: 0,
                             trackDuration: t.duration))
        if entries.count > 600 { entries.removeFirst(entries.count - 600) }
        save()
        NotificationCenter.default.post(name: .needleDiaryChanged, object: nil)
    }

    /// Accumulates active listening seconds on the current matching entry.
    func recordProgress(for track: Track, elapsed: Double) {
        guard AppModel.shared.settings.diaryEnabled,
              !track.title.isEmpty,
              elapsed.isFinite, elapsed > 0 else { return }

        let now = Date()
        var index = entries.lastIndex(where: {
            $0.title == track.title && $0.artist == track.artist && now.timeIntervalSince($0.date) < 14400
        })

        if index == nil {
            record(track)
            index = entries.lastIndex(where: { $0.title == track.title && $0.artist == track.artist })
        }

        guard let idx = index else { return }
        var updated = entries[idx]
        if updated.trackDuration <= 0 && track.duration > 0 {
            updated.trackDuration = track.duration
            updated.seconds = track.duration
        }
        if updated.artworkRef == nil {
            let art = !track.artURL.isEmpty ? track.artURL : (!track.artKey.isEmpty ? track.artKey : nil)
            updated.artworkRef = art
        }
        let nextListened = updated.durationListened + elapsed
        if updated.trackDuration > 0 {
            updated.durationListened = min(nextListened, updated.trackDuration)
        } else {
            updated.durationListened = nextListened
        }
        entries[idx] = updated
        save()
        NotificationCenter.default.post(name: .needleDiaryChanged, object: nil)
    }

    var all: [Entry] { entries.reversed() }

    func grouped() -> [(String, [Entry])] {
        let f = DateFormatter()
        f.dateFormat = "EEEE, d MMMM"
        var order: [String] = []
        var map: [String: [Entry]] = [:]
        for e in all {
            let k = f.string(from: e.date)
            if map[k] == nil { order.append(k) }
            map[k, default: []].append(e)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    func totalSongs() -> Int { entries.count }

    func search(query: String = "", dateFilter: DiaryDateFilter = .all) -> [Entry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return filteredEntries(dateFilter).filter { entry in
            guard !trimmed.isEmpty else { return true }
            return entry.title.localizedCaseInsensitiveContains(trimmed)
                || entry.artist.localizedCaseInsensitiveContains(trimmed)
                || entry.album.localizedCaseInsensitiveContains(trimmed)
                || entry.source.localizedCaseInsensitiveContains(trimmed)
        }
    }

    func totalListeningSeconds(filter: DiaryDateFilter = .all) -> Double {
        filteredEntries(filter).reduce(0) { $0 + max(0, $1.durationListened) }
    }

    func topArtists(limit: Int = 5, filter: DiaryDateFilter = .all) -> [(artist: String, count: Int, seconds: Double)] {
        guard limit > 0 else { return [] }
        var buckets: [String: (count: Int, seconds: Double)] = [:]
        for entry in filteredEntries(filter) {
            let name = entry.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            var current = buckets[name] ?? (0, 0)
            current.count += 1
            current.seconds += max(0, entry.durationListened)
            buckets[name] = current
        }
        return buckets
            .map { (artist: $0.key, count: $0.value.count, seconds: $0.value.seconds) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                if lhs.seconds != rhs.seconds { return lhs.seconds > rhs.seconds }
                return lhs.artist < rhs.artist
            }
            .prefix(limit)
            .map { $0 }
    }

    func topTracks(limit: Int = 5, filter: DiaryDateFilter = .all) -> [(title: String, artist: String, count: Int, seconds: Double)] {
        guard limit > 0 else { return [] }
        var buckets: [String: (title: String, artist: String, count: Int, seconds: Double)] = [:]
        for entry in filteredEntries(filter) {
            guard !entry.title.isEmpty else { continue }
            let key = "\(entry.title)|\(entry.artist)"
            var current = buckets[key] ?? (entry.title, entry.artist, 0, 0)
            current.count += 1
            current.seconds += max(0, entry.durationListened)
            buckets[key] = current
        }
        return buckets.values
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                if lhs.seconds != rhs.seconds { return lhs.seconds > rhs.seconds }
                return lhs.title < rhs.title
            }
            .prefix(limit)
            .map { (title: $0.title, artist: $0.artist, count: $0.count, seconds: $0.seconds) }
    }

    func deleteEntry(id: UUID) {
        let before = entries.count
        entries.removeAll { $0.id == id }
        guard entries.count != before else { return }
        save()
        NotificationCenter.default.post(name: .needleDiaryChanged, object: nil)
    }

    func pruneOlderThan(days: Int) {
        let clampedDays = max(0, days)
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -clampedDays, to: Date()) else { return }
        let before = entries.count
        entries.removeAll { $0.date < cutoff }
        guard entries.count != before else { return }
        save()
        NotificationCenter.default.post(name: .needleDiaryChanged, object: nil)
    }

    func clear() {
        entries = []
        lastKey = ""
        save()
        NotificationCenter.default.post(name: .needleDiaryChanged, object: nil)
    }

    func exportJSON() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(all)
    }

    func exportCSV() -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["Date,Title,Artist,Album,Source,DurationListenedSeconds,TrackDurationSeconds"]
        for entry in all {
            let row = [
                csvEscape(iso.string(from: entry.date)),
                csvEscape(entry.title),
                csvEscape(entry.artist),
                csvEscape(entry.album),
                csvEscape(entry.source),
                String(format: "%.1f", max(0, entry.durationListened)),
                String(format: "%.1f", max(0, entry.trackDuration))
            ].joined(separator: ",")
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }

    private func filteredEntries(_ filter: DiaryDateFilter) -> [Entry] {
        let cal = Calendar.current
        let now = Date()
        return all.filter { entry in
            switch filter {
            case .today:
                return cal.isDateInToday(entry.date)
            case .week:
                guard let cutoff = cal.date(byAdding: .day, value: -7, to: now) else { return true }
                return entry.date >= cutoff
            case .month:
                guard let cutoff = cal.date(byAdding: .day, value: -30, to: now) else { return true }
                return entry.date >= cutoff
            case .all:
                return true
            }
        }
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}

extension Notification.Name {
    static let needleDiaryChanged = Notification.Name("needle.diaryChanged")
}
