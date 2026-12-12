import AppKit
import SwiftUI

enum PaintedWallpaperCategory: String, CaseIterable, Codable, Identifiable {
    case landscapes = "Landscapes"
    case abstract = "Abstract"
    case nocturne = "Nocturne"
    case coastal = "Coastal"
    case botanical = "Botanical"
    case minimal = "Minimal"

    var id: String { rawValue }
    var title: String { rawValue }

    static func fromFlexible(_ raw: String?) -> PaintedWallpaperCategory {
        guard let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !clean.isEmpty else {
            return .abstract
        }
        return Self.allCases.first { $0.rawValue.lowercased() == clean } ?? .abstract
    }
}

struct PaintedWallpaperItem: Identifiable, Codable, Equatable {
    var id: String
    var index: Int
    var name: String
    var category: PaintedWallpaperCategory
    var tags: [String]
    var paletteHex: [String]
    var seed: UInt64
    var isBuiltIn: Bool

    var colors: [Color] {
        let hexes = paletteHex.isEmpty ? ["#1B2A41", "#3E5C76", "#F0EBD8", "#C9A227"] : paletteHex
        return hexes.map { colorFromHex($0) }
    }
}

private struct ExternalWallpaperPack: Decodable {
    var version: Int?
    var wallpapers: [ExternalWallpaperEntry]
}

private struct ExternalWallpaperEntry: Decodable {
    var id: String?
    var name: String
    var category: String?
    var tags: [String]?
    var palette: [String]?
    var seed: UInt64?
}

/// Manages the built-in 96 paintings, extensible JSON packs from
/// `Application Support/Needle/Wallpapers/catalog.json`, and favorites persistence.
final class PaintedWallpaperStore: ObservableObject {
    static let shared = PaintedWallpaperStore()

    private let favoritesKey = "needle.paintedWallpaperFavorites"
    private let defaults = UserDefaults.standard

    @Published private(set) var items: [PaintedWallpaperItem] = []
    @Published private(set) var favoriteIDs: Set<String> = []

    private init() {
        let saved = defaults.stringArray(forKey: favoritesKey) ?? []
        favoriteIDs = Set(saved)
        reloadCatalog()
    }

    func reloadCatalog() {
        var combined = Self.builtInItems()
        let external = Self.loadExternalPack(startingIndex: combined.count)
        combined.append(contentsOf: external)
        items = combined
    }

    func item(at index: Int) -> PaintedWallpaperItem {
        if items.indices.contains(index) {
            return items[index]
        }
        let safeIndex = ((index % PaintedWallpaper.builtInCount) + PaintedWallpaper.builtInCount) % PaintedWallpaper.builtInCount
        return items.indices.contains(safeIndex) ? items[safeIndex] : Self.builtInItem(at: safeIndex)
    }

    func isFavorite(_ index: Int) -> Bool {
        favoriteIDs.contains(item(at: index).id)
    }

    func isFavorite(id: String) -> Bool {
        favoriteIDs.contains(id)
    }

    func setFavorite(_ index: Int, _ favorite: Bool) {
        let id = item(at: index).id
        if favorite {
            favoriteIDs.insert(id)
        } else {
            favoriteIDs.remove(id)
        }
        defaults.set(Array(favoriteIDs).sorted(), forKey: favoritesKey)
    }

    func toggleFavorite(_ index: Int) {
        setFavorite(index, !isFavorite(index))
    }

    func filtered(
        category: PaintedWallpaperCategory? = nil,
        favoritesOnly: Bool = false,
        search: String = ""
    ) -> [PaintedWallpaperItem] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let category, item.category != category { return false }
            if favoritesOnly && !favoriteIDs.contains(item.id) { return false }
            if !q.isEmpty {
                let inName = item.name.lowercased().contains(q)
                let inCat = item.category.rawValue.lowercased().contains(q)
                let inTags = item.tags.contains { $0.lowercased().contains(q) }
                if !inName && !inCat && !inTags { return false }
            }
            return true
        }
    }

    // MARK: - Built-in 96 Catalog

    private static let paletteBank: [[String]] = [
        ["#1B2A41", "#3E5C76", "#F0EBD8", "#C9A227"],
        ["#2E1F27", "#854442", "#E8C07D", "#FFF4E0"],
        ["#0F2027", "#203A43", "#2C5364", "#A8DADC"],
        ["#3A2E39", "#8C6A5D", "#D9BF9C", "#F2E8DC"],
        ["#14281D", "#355834", "#6E8B6E", "#C2B49A"],
        ["#2B2D42", "#8D99AE", "#EDF2F4", "#EF233C"],
        ["#1A1423", "#3D315B", "#7A5C61", "#DAB6A0"],
        ["#0B132B", "#1C2541", "#3A506B", "#C4A69F"],
        ["#1F2421", "#216869", "#49A078", "#DCE1DE"],
        ["#251605", "#7A4419", "#C57B57", "#F1AB86"],
        ["#101935", "#564787", "#9AD4D6", "#F2FDFF"],
        ["#22181C", "#5A0001", "#F13030", "#F6E8EA"],
        ["#1B1F3B", "#454ADE", "#B14AED", "#F4D35E"],
        ["#1E2D24", "#475B5A", "#8D9F87", "#CDC6A5"],
        ["#161A1D", "#660708", "#BA181B", "#D3D3D3"],
        ["#0D1B2A", "#415A77", "#778DA9", "#E0E1DD"]
    ]

    private static let firstTitles = [
        "Morning", "Dusk", "Harbour", "Orchard", "Valley", "Studio", "Shore", "Meadow",
        "Canyon", "Winter", "Market", "Garden", "Fjord", "Terrace", "Lagoon", "Ridge"
    ]

    private static let secondTitles = [
        "in Amber", "in Blue", "at Six", "under Glass", "in Ochre", "after Rain",
        "in Rose", "at Dusk", "in Green", "in Ink"
    ]

    private static func builtInItems() -> [PaintedWallpaperItem] {
        (0..<PaintedWallpaper.builtInCount).map { builtInItem(at: $0) }
    }

    private static func builtInItem(at index: Int) -> PaintedWallpaperItem {
        let categories = PaintedWallpaperCategory.allCases
        let category = categories[index % categories.count]
        let name = "\(firstTitles[index % firstTitles.count]) \(secondTitles[(index / 2) % secondTitles.count])"
        let palette = paletteBank[index % paletteBank.count]
        let baseTags: [String]
        switch category {
        case .landscapes: baseTags = ["horizon", "terrain", "warmth", "oil"]
        case .abstract:   baseTags = ["impasto", "texture", "expressive", "modern"]
        case .nocturne:   baseTags = ["night", "moonlight", "calm", "dark"]
        case .coastal:    baseTags = ["ocean", "tide", "harbour", "mist"]
        case .botanical:  baseTags = ["flora", "garden", "organic", "leaf"]
        case .minimal:    baseTags = ["quiet", "clean", "studio", "balance"]
        }
        return PaintedWallpaperItem(
            id: "builtin-\(index)",
            index: index,
            name: name,
            category: category,
            tags: baseTags + [firstTitles[index % firstTitles.count].lowercased()],
            paletteHex: palette,
            seed: UInt64(index) &* 7919 &+ 13,
            isBuiltIn: true
        )
    }

    // MARK: - Extensible JSON Pack Loader

    private static func loadExternalPack(startingIndex: Int) -> [PaintedWallpaperItem] {
        let url = PaintedWallpaper.catalogURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return []
        }

        let entries: [ExternalWallpaperEntry]
        if let pack = try? JSONDecoder().decode(ExternalWallpaperPack.self, from: data) {
            entries = pack.wallpapers
        } else if let direct = try? JSONDecoder().decode([ExternalWallpaperEntry].self, from: data) {
            entries = direct
        } else {
            return []
        }

        return entries.enumerated().map { offset, entry in
            let idx = startingIndex + offset
            let cleanID = (entry.id?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? "pack-\(offset)"
            let hexes = (entry.palette?.filter { !$0.isEmpty }).flatMap { $0.count >= 2 ? $0 : nil }
                ?? paletteBank[idx % paletteBank.count]
            let seed = entry.seed ?? UInt64(abs(cleanID.hashValue)) &+ UInt64(idx) &* 7919
            return PaintedWallpaperItem(
                id: cleanID,
                index: idx,
                name: entry.name,
                category: PaintedWallpaperCategory.fromFlexible(entry.category),
                tags: entry.tags ?? ["pack", "custom"],
                paletteHex: hexes,
                seed: seed,
                isBuiltIn: false
            )
        }
    }
}

/// Painted wallpapers: 96+ oil-painting style scenes, drawn from a fixed seed so
/// each one is always the same painting, with extensible JSON packs, categories,
/// tags, favorites, and Retina PNG cache management.
enum PaintedWallpaper {
    static let builtInCount = 96

    static var count: Int {
        PaintedWallpaperStore.shared.items.count
    }

    static var allItems: [PaintedWallpaperItem] {
        PaintedWallpaperStore.shared.items
    }

    static var wallpapersDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Needle/Wallpapers", isDirectory: true)
    }

    static var cacheDirectory: URL {
        wallpapersDirectory.appendingPathComponent("Cache", isDirectory: true)
    }

    static var customCatalogURLOverride: URL?

    static var catalogURL: URL {
        customCatalogURLOverride ?? wallpapersDirectory.appendingPathComponent("catalog.json")
    }

    static func item(_ index: Int) -> PaintedWallpaperItem {
        PaintedWallpaperStore.shared.item(at: index)
    }

    static func name(_ index: Int) -> String {
        item(index).name
    }

    static func category(_ index: Int) -> PaintedWallpaperCategory {
        item(index).category
    }

    static func tags(_ index: Int) -> [String] {
        item(index).tags
    }

    static func palette(_ index: Int) -> [Color] {
        item(index).colors
    }

    static func isFavorite(_ index: Int) -> Bool {
        PaintedWallpaperStore.shared.isFavorite(index)
    }

    static func setFavorite(_ index: Int, _ favorite: Bool) {
        PaintedWallpaperStore.shared.setFavorite(index, favorite)
    }

    static func toggleFavorite(_ index: Int) {
        PaintedWallpaperStore.shared.toggleFavorite(index)
    }

    static func reloadCatalog() {
        PaintedWallpaperStore.shared.reloadCatalog()
    }
}

struct PaintedWallpaperView: View {
    var index: Int

    var body: some View {
        let item = PaintedWallpaper.item(index)
        let colors = item.colors
        let c0 = colors[0]
        let c1 = colors.count > 1 ? colors[1] : c0
        let c2 = colors.count > 2 ? colors[2] : c1
        let c3 = colors.count > 3 ? colors[3] : c2

        Canvas { ctx, size in
            var rng = SeededRandom(seed: item.seed)
            ctx.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [c0, c1]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                )
            )

            // Broad brush fields
            let fieldCount = item.category == .minimal ? 10 : 26
            for _ in 0..<fieldCount {
                let w = size.width * CGFloat(0.14 + rng.next() * 0.42)
                let h = size.height * CGFloat(0.10 + rng.next() * 0.34)
                let x = CGFloat(rng.next()) * size.width - w / 2
                let y = CGFloat(rng.next()) * size.height - h / 2
                let color = colors[Int(rng.next() * Double(colors.count)) % colors.count]
                let rect = CGRect(x: x, y: y, width: w, height: h)
                ctx.fill(
                    Path(ellipseIn: rect),
                    with: .color(color.opacity((item.category == .minimal ? 0.06 : 0.10) + rng.next() * 0.20))
                )
            }

            // Horizon / composition accent
            let horizon = size.height * CGFloat(0.42 + rng.next() * 0.22)
            ctx.fill(
                Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)),
                with: .linearGradient(
                    Gradient(colors: [c2.opacity(0.30), c1.opacity(0.65)]),
                    startPoint: CGPoint(x: 0, y: horizon),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )

            // Category-specific fine-art motifs
            switch item.category {
            case .nocturne:
                for _ in 0..<32 {
                    let sx = CGFloat(rng.next()) * size.width
                    let sy = CGFloat(rng.next()) * horizon * 0.92
                    let sr = CGFloat(0.8 + rng.next() * 1.8)
                    ctx.fill(Path(ellipseIn: CGRect(x: sx, y: sy, width: sr, height: sr)),
                             with: .color(c3.opacity(0.35 + rng.next() * 0.55)))
                }
            case .botanical:
                for _ in 0..<14 {
                    let bx = CGFloat(0.1 + rng.next() * 0.8) * size.width
                    let h = size.height * CGFloat(0.18 + rng.next() * 0.32)
                    let curve = CGFloat(rng.next() * 40 - 20)
                    var stem = Path()
                    stem.move(to: CGPoint(x: bx, y: size.height))
                    stem.addQuadCurve(to: CGPoint(x: bx + curve, y: size.height - h),
                                      control: CGPoint(x: bx + curve * 0.4, y: size.height - h * 0.55))
                    ctx.stroke(stem, with: .color(c2.opacity(0.28)), lineWidth: CGFloat(1.2 + rng.next() * 2))
                }
            case .coastal:
                for row in 0..<8 {
                    let y = horizon + CGFloat(row) * (size.height - horizon) / 8.0
                    var wave = Path()
                    wave.move(to: CGPoint(x: 0, y: y))
                    for x in stride(from: 0.0, through: size.width, by: max(12, size.width / 24)) {
                        let dy = sin(Double(x) * 0.015 + Double(row)) * 4.0
                        wave.addLine(to: CGPoint(x: x, y: y + CGFloat(dy)))
                    }
                    ctx.stroke(wave, with: .color(c3.opacity(0.18)), lineWidth: 1.4)
                }
            case .landscapes, .abstract, .minimal:
                break
            }

            // Light source
            let sunX = CGFloat(0.18 + rng.next() * 0.64) * size.width
            let sunY = horizon * CGFloat(0.35 + rng.next() * 0.4)
            let sunR = min(size.width, size.height) * CGFloat(0.05 + rng.next() * 0.06)
            ctx.fill(
                Path(ellipseIn: CGRect(x: sunX - sunR, y: sunY - sunR, width: sunR * 2, height: sunR * 2)),
                with: .radialGradient(
                    Gradient(colors: [c3.opacity(0.95), c3.opacity(0)]),
                    center: CGPoint(x: sunX, y: sunY),
                    startRadius: 1,
                    endRadius: sunR * 2.4
                )
            )

            // Brush strokes, long and thin, in the painting's own colours
            let strokeCount = item.category == .minimal ? 48 : 140
            for _ in 0..<strokeCount {
                let x = CGFloat(rng.next()) * size.width
                let y = CGFloat(rng.next()) * size.height
                let len = CGFloat(14 + rng.next() * 150)
                let angle = rng.next() * 0.6 - 0.3
                let color = colors[Int(rng.next() * Double(colors.count)) % colors.count]
                var path = Path()
                path.move(to: CGPoint(x: x, y: y))
                path.addQuadCurve(
                    to: CGPoint(x: x + len, y: y + CGFloat(angle) * len),
                    control: CGPoint(x: x + len / 2, y: y - 4)
                )
                ctx.stroke(
                    path,
                    with: .color(color.opacity(0.08 + rng.next() * 0.22)),
                    style: StrokeStyle(lineWidth: CGFloat(0.6 + rng.next() * 5), lineCap: .round)
                )
            }

            // Varnish vignette
            ctx.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(colors: [.clear, .black.opacity(0.38)]),
                    center: CGPoint(x: size.width / 2, y: size.height / 2),
                    startRadius: min(size.width, size.height) * 0.2,
                    endRadius: max(size.width, size.height) * 0.75
                )
            )
        }
        .drawingGroup()
    }
}

extension PaintedWallpaper {
    /// Saves (or returns cached) Retina-resolution painting PNG so macOS can use it
    /// as the desktop wallpaper without re-rendering on repeat switches.
    @MainActor
    static func saveAsWallpaper(index: Int, screen: NSScreen? = nil) -> URL? {
        let targetScreen = screen ?? NSScreen.main
        let logical = targetScreen?.frame.size ?? CGSize(width: 1920, height: 1080)
        let backing = max(targetScreen?.backingScaleFactor ?? 2.0, 2.0)
        let pixelSize = CGSize(width: logical.width * backing, height: logical.height * backing)
        return exportRetinaPNG(index: index, pixelSize: pixelSize)
    }

    /// Renders and caches a Retina PNG at the requested pixel dimensions, or writes
    /// directly to `destination` if provided.
    @MainActor
    static func exportRetinaPNG(index: Int, pixelSize: CGSize? = nil, destination: URL? = nil) -> URL? {
        let item = PaintedWallpaper.item(index)
        let logical = NSScreen.main?.frame.size ?? CGSize(width: 1920, height: 1080)
        let backing = max(NSScreen.main?.backingScaleFactor ?? 2.0, 2.0)
        let size = pixelSize ?? CGSize(width: logical.width * backing, height: logical.height * backing)
        let w = max(Int(size.width.rounded()), 1)
        let h = max(Int(size.height.rounded()), 1)

        let safeID = item.id.replacingOccurrences(of: "/", with: "_")
        let cacheURL = cacheDirectory.appendingPathComponent("painted-\(safeID)-\(w)x\(h).png")
        let targetURL = destination ?? cacheURL

        if destination == nil && FileManager.default.fileExists(atPath: cacheURL.path) {
            return cacheURL
        }

        let view = PaintedWallpaperView(index: index)
            .frame(width: CGFloat(w), height: CGFloat(h))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return nil
        }

        do {
            try FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try png.write(to: targetURL, options: .atomic)
            return targetURL
        } catch {
            return nil
        }
    }

    static func cacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for dir in [cacheDirectory, wallpapersDirectory] {
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for file in files where file.pathExtension.lowercased() == "png" {
                let sz = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                total += Int64(sz)
            }
        }
        return total
    }

    static func clearCache() {
        let fm = FileManager.default
        try? fm.removeItem(at: cacheDirectory)
        if let files = try? fm.contentsOfDirectory(at: wallpapersDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for file in files where file.pathExtension.lowercased() == "png" {
                try? fm.removeItem(at: file)
            }
        }
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 100_000) / 100_000.0
    }
}
