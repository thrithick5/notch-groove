import CoreLocation
import Foundation

enum WeatherUnits: String, CaseIterable, Codable, Equatable {
    case celsius
    case fahrenheit

    var symbol: String {
        self == .celsius ? "°C" : "°F"
    }

    var shortTitle: String {
        self == .celsius ? "Celsius (°C)" : "Fahrenheit (°F)"
    }

    func convert(fromCelsius celsius: Double) -> Double {
        self == .celsius ? celsius : (celsius * 9.0 / 5.0 + 32.0)
    }
}

enum WeatherLocationMode: String, CaseIterable, Codable, Equatable {
    case automaticIP
    case coreLocation
    case manualCity
}

enum WeatherStatus: Equatable {
    case idle
    case loading
    case loaded
    case offline
    case error(String)
}

enum WeatherProviderKind: String, Codable, Equatable {
    case metNorway = "MET Norway"
    case openMeteo = "Open-Meteo"
}

struct WeatherCityResult: Identifiable, Codable, Equatable {
    let id: Int
    var name: String
    var admin1: String?
    var country: String?
    var latitude: Double
    var longitude: Double

    var displayName: String {
        [name, admin1, country]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

/// Six hours of weather for the island.
/// Primary forecast provider: MET Norway (with proper User-Agent), falling back to Open-Meteo.
/// Supports automatic IP location (no prompt), explicit one-shot CoreLocation, and manual city search.
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    @Published var status: WeatherStatus = .idle
    @Published var units: WeatherUnits {
        didSet {
            defaults.set(units.rawValue, forKey: Keys.units)
            publishConvertedSnapshotIfAvailable()
        }
    }
    @Published var locationMode: WeatherLocationMode {
        didSet {
            defaults.set(locationMode.rawValue, forKey: Keys.locationMode)
        }
    }
    @Published var refreshIntervalSeconds: TimeInterval {
        didSet {
            let clamped = max(120, refreshIntervalSeconds)
            if clamped != refreshIntervalSeconds {
                refreshIntervalSeconds = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.refreshInterval)
            if started {
                rescheduleTimer()
            }
        }
    }
    @Published var activeProvider: WeatherProviderKind = .metNorway
    @Published var lastUpdated: Date?
    @Published var selectedCity: WeatherCityResult? {
        didSet {
            if let selectedCity, let encoded = try? JSONEncoder().encode(selectedCity) {
                defaults.set(encoded, forKey: Keys.selectedCity)
            } else {
                defaults.removeObject(forKey: Keys.selectedCity)
            }
        }
    }
    @Published var searchResults: [WeatherCityResult] = []
    @Published var isSearchingCities: Bool = false
    @Published var locationAuthStatus: CLAuthorizationStatus = .notDetermined

    private enum Keys {
        static let units = "needle.weather.units"
        static let locationMode = "needle.weather.locationMode"
        static let refreshInterval = "needle.weather.refreshInterval"
        static let selectedCity = "needle.weather.selectedCity"
        static let legacyPlace = "needle.place"
        static let hasCoreLocationFix = "needle.weather.hasCoreLocationFix"
    }

    private let defaults: UserDefaults
    private var timer: Timer?
    private var started = false
    private var lastFetch = Date.distantPast
    private var lastCanonicalCelsiusSnapshot: WeatherSnapshot?
    private var locationManager: CLLocationManager?
    private var pendingOneShotLocation = false
    private var searchTask: URLSessionDataTask?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let rawUnits = defaults.string(forKey: Keys.units),
           let parsedUnits = WeatherUnits(rawValue: rawUnits) {
            self.units = parsedUnits
        } else {
            self.units = .celsius
        }

        if let rawMode = defaults.string(forKey: Keys.locationMode),
           let parsedMode = WeatherLocationMode(rawValue: rawMode) {
            self.locationMode = parsedMode
        } else {
            self.locationMode = .coreLocation
        }

        let storedInterval = defaults.double(forKey: Keys.refreshInterval)
        self.refreshIntervalSeconds = storedInterval >= 120 ? storedInterval : 900

        if let cityData = defaults.data(forKey: Keys.selectedCity),
           let decodedCity = try? JSONDecoder().decode(WeatherCityResult.self, from: cityData) {
            self.selectedCity = decodedCity
        } else {
            self.selectedCity = nil
        }

        super.init()
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        if locationMode == .coreLocation {
            let mgr = ensureLocationManager()
            locationAuthStatus = mgr.authorizationStatus
            if mgr.authorizationStatus == .notDetermined || !defaults.bool(forKey: Keys.hasCoreLocationFix) {
                requestOneShotLocation()
            } else {
                fetch(force: true)
            }
        } else {
            fetch(force: true)
        }
        rescheduleTimer()
    }

    private func rescheduleTimer() {
        timer?.invalidate()
        let interval = max(120, refreshIntervalSeconds)
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.fetch(force: false)
        }
        t.tolerance = min(120, interval * 0.15)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func fetch() {
        fetch(force: false)
    }

    func fetch(force: Bool) {
        if !force, Date().timeIntervalSince(lastFetch) <= 60 { return }
        lastFetch = Date()
        setStatus(.loading)

        resolveCoordinates { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let loc):
                self.fetchForecast(lat: loc.lat, lon: loc.lon, place: loc.place)
            case .failure(let err):
                self.handleFailure(err)
            }
        }
    }

    // MARK: Location Modes

    /// Explicitly switches to CoreLocation mode and performs a single one-shot
    /// location request (never continuous polling).
    func useCoreLocation() {
        locationMode = .coreLocation
        requestOneShotLocation()
    }

    /// Triggers a single one-shot CoreLocation fix when user explicitly asks for it.
    func requestOneShotLocation() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let mgr = self.ensureLocationManager()
            self.locationAuthStatus = mgr.authorizationStatus
            self.pendingOneShotLocation = true
            self.setStatus(.loading)

            switch mgr.authorizationStatus {
            case .notDetermined:
                mgr.requestWhenInUseAuthorization()
            case .authorizedAlways, .authorized:
                mgr.requestLocation()
            case .denied, .restricted:
                self.pendingOneShotLocation = false
                self.setStatus(.error("Location access denied"))
            @unknown default:
                mgr.requestLocation()
            }
        }
    }

    func useAutomaticIPLocation() {
        locationMode = .automaticIP
        defaults.removeObject(forKey: Keys.legacyPlace)
        fetch(force: true)
    }

    func selectCity(_ city: WeatherCityResult) {
        selectedCity = city
        locationMode = .manualCity
        defaults.set(["lat": city.latitude, "lon": city.longitude, "city": city.name], forKey: Keys.legacyPlace)
        fetch(force: true)
    }

    func searchCities(query: String, completion: (([WeatherCityResult]) -> Void)? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            DispatchQueue.main.async {
                self.searchResults = []
                self.isSearchingCities = false
                completion?([])
            }
            return
        }

        searchTask?.cancel()
        DispatchQueue.main.async { self.isSearchingCities = true }

        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "8"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps.url else {
            DispatchQueue.main.async {
                self.isSearchingCities = false
                completion?([])
            }
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("NotchGroove/1.4 (macOS)", forHTTPHeaderField: "User-Agent")

        let task = URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            let results = data.map(Self.parseCitySearchJSON) ?? []
            DispatchQueue.main.async {
                self?.isSearchingCities = false
                self?.searchResults = results
                completion?(results)
            }
        }
        searchTask = task
        task.resume()
    }

    static func parseCitySearchJSON(_ data: Data) -> [WeatherCityResult] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["results"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap { item in
            guard let id = item["id"] as? Int,
                  let name = item["name"] as? String,
                  let lat = item["latitude"] as? Double,
                  let lon = item["longitude"] as? Double else {
                return nil
            }
            return WeatherCityResult(
                id: id,
                name: name,
                admin1: item["admin1"] as? String,
                country: item["country"] as? String,
                latitude: lat,
                longitude: lon
            )
        }
    }

    private func ensureLocationManager() -> CLLocationManager {
        if let locationManager { return locationManager }
        let mgr = CLLocationManager()
        mgr.desiredAccuracy = kCLLocationAccuracyKilometer
        mgr.delegate = self
        locationManager = mgr
        locationAuthStatus = mgr.authorizationStatus
        return mgr
    }

    // MARK: CLLocationManagerDelegate (One-shot only)

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.locationAuthStatus = manager.authorizationStatus
            guard self.pendingOneShotLocation else { return }
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorized:
                manager.requestLocation()
            case .denied, .restricted:
                self.pendingOneShotLocation = false
                self.setStatus(.error("Location access denied"))
            case .notDetermined:
                break
            @unknown default:
                break
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        pendingOneShotLocation = false
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude

        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
            guard let self else { return }
            let city = placemarks?.first?.locality
                ?? placemarks?.first?.administrativeArea
                ?? String(format: "%.2f, %.2f", lat, lon)
            self.defaults.set(["lat": lat, "lon": lon, "city": city], forKey: Keys.legacyPlace)
            self.defaults.set(true, forKey: Keys.hasCoreLocationFix)
            self.fetchForecast(lat: lat, lon: lon, place: city)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        pendingOneShotLocation = false
        handleFailure(error)
    }

    // MARK: Coordinate Resolution

    private struct Coord { var lat: Double; var lon: Double; var place: String }

    private enum WeatherFetchError: Error {
        case offline
        case message(String)
    }

    private func resolveCoordinates(completion: @escaping (Result<Coord, Error>) -> Void) {
        if locationMode == .manualCity, let city = selectedCity {
            completion(.success(Coord(lat: city.latitude, lon: city.longitude, place: city.name)))
            return
        }

        if locationMode == .coreLocation {
            let mgr = ensureLocationManager()
            locationAuthStatus = mgr.authorizationStatus
            if defaults.bool(forKey: Keys.hasCoreLocationFix),
               let saved = defaults.dictionary(forKey: Keys.legacyPlace),
               let lat = saved["lat"] as? Double,
               let lon = saved["lon"] as? Double,
               !pendingOneShotLocation {
                completion(.success(Coord(lat: lat, lon: lon, place: saved["city"] as? String ?? "")))
                return
            }
            if mgr.authorizationStatus == .authorizedAlways || mgr.authorizationStatus == .authorized {
                pendingOneShotLocation = true
                mgr.requestLocation()
                return
            } else if mgr.authorizationStatus == .denied || mgr.authorizationStatus == .restricted {
                completion(.failure(WeatherFetchError.message("Location permission denied — enable in Settings")))
                return
            } else {
                pendingOneShotLocation = true
                mgr.requestWhenInUseAuthorization()
                return
            }
        }

        if let saved = defaults.dictionary(forKey: Keys.legacyPlace),
           let lat = saved["lat"] as? Double,
           let lon = saved["lon"] as? Double {
            completion(.success(Coord(lat: lat, lon: lon, place: saved["city"] as? String ?? "")))
            return
        }

        lookupIP("https://ipapi.co/json/", parse: { obj in
            guard let lat = obj["latitude"] as? Double, let lon = obj["longitude"] as? Double else { return nil }
            return Coord(lat: lat, lon: lon, place: obj["city"] as? String ?? "")
        }) { [weak self] first in
            switch first {
            case .success(let coord):
                completion(.success(coord))
            case .failure(let firstErr):
                self?.lookupIP("https://ipwho.is/", parse: { obj in
                    guard let lat = obj["latitude"] as? Double, let lon = obj["longitude"] as? Double else { return nil }
                    return Coord(lat: lat, lon: lon, place: obj["city"] as? String ?? "")
                }) { second in
                    switch second {
                    case .success(let coord):
                        completion(.success(coord))
                    case .failure(let secondErr):
                        completion(.failure(Self.isOfflineError(secondErr) || Self.isOfflineError(firstErr) ? WeatherFetchError.offline : secondErr))
                    }
                }
            }
        }
    }

    private func lookupIP(
        _ urlString: String,
        parse: @escaping ([String: Any]) -> Coord?,
        completion: @escaping (Result<Coord, Error>) -> Void
    ) {
        guard let url = URL(string: urlString) else {
            completion(.failure(WeatherFetchError.message("Invalid location URL")))
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6
        req.setValue("NotchGroove/1.4 (macOS)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, err in
            if let err {
                DispatchQueue.main.async { completion(.failure(err)) }
                return
            }
            guard let data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let result = parse(obj) else {
                DispatchQueue.main.async { completion(.failure(WeatherFetchError.message("Location lookup failed"))) }
                return
            }
            self?.defaults.set(["lat": result.lat, "lon": result.lon, "city": result.place], forKey: Keys.legacyPlace)
            DispatchQueue.main.async { completion(.success(result)) }
        }.resume()
    }

    // MARK: Forecast Providers (MET Norway Primary -> Open-Meteo Fallback)

    private func fetchForecast(lat: Double, lon: Double, place: String) {
        fetchMetNorway(lat: lat, lon: lon, place: place) { [weak self] metResult in
            guard let self else { return }
            switch metResult {
            case .success(let snapshot):
                self.applyCanonicalCelsiusSnapshot(snapshot, provider: .metNorway)
            case .failure(let metError):
                self.fetchOpenMeteo(lat: lat, lon: lon, place: place) { [weak self] omResult in
                    guard let self else { return }
                    switch omResult {
                    case .success(let snapshot):
                        self.applyCanonicalCelsiusSnapshot(snapshot, provider: .openMeteo)
                    case .failure(let omError):
                        if Self.isOfflineError(metError) || Self.isOfflineError(omError) {
                            self.setStatus(.offline)
                        } else {
                            self.handleFailure(omError)
                        }
                    }
                }
            }
        }
    }

    private func fetchMetNorway(
        lat: Double,
        lon: Double,
        place: String,
        completion: @escaping (Result<WeatherSnapshot, Error>) -> Void
    ) {
        var comps = URLComponents(string: "https://api.met.no/weatherapi/locationforecast/2.0/compact")!
        comps.queryItems = [
            URLQueryItem(name: "lat", value: String(format: "%.4f", lat)),
            URLQueryItem(name: "lon", value: String(format: "%.4f", lon))
        ]
        guard let url = comps.url else {
            completion(.failure(WeatherFetchError.message("Invalid MET Norway URL")))
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("NotchGroove/1.4 (macOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: req) { data, response, err in
            if let err {
                completion(.failure(err))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(WeatherFetchError.message("MET Norway HTTP \(http.statusCode)")))
                return
            }
            guard let data, let snap = Self.parseMetNorwayJSON(data, place: place) else {
                completion(.failure(WeatherFetchError.message("Invalid MET Norway response")))
                return
            }
            completion(.success(snap))
        }.resume()
    }

    private func fetchOpenMeteo(
        lat: Double,
        lon: Double,
        place: String,
        completion: @escaping (Result<WeatherSnapshot, Error>) -> Void
    ) {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.3f", lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.3f", lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        guard let url = comps.url else {
            completion(.failure(WeatherFetchError.message("Invalid Open-Meteo URL")))
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("NotchGroove/1.4 (macOS)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, err in
            if let err {
                completion(.failure(err))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(WeatherFetchError.message("Open-Meteo HTTP \(http.statusCode)")))
                return
            }
            guard let data, let snap = Self.parseOpenMeteoJSON(data, place: place) else {
                completion(.failure(WeatherFetchError.message("Invalid Open-Meteo response")))
                return
            }
            completion(.success(snap))
        }.resume()
    }

    // MARK: Parsers (Canonical Celsius)

    static func parseMetNorwayJSON(_ data: Data, place: String, now: Date = Date()) -> WeatherSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let props = obj["properties"] as? [String: Any],
              let series = props["timeseries"] as? [[String: Any]],
              !series.isEmpty else {
            return nil
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()
        isoNoFrac.formatOptions = [.withInternetDateTime]

        func parseISO(_ s: String) -> Date? {
            iso.date(from: s) ?? isoNoFrac.date(from: s)
        }

        struct Entry {
            let date: Date
            let temp: Double
            let code: Int
        }

        var entries: [Entry] = []
        for item in series {
            guard let timeStr = item["time"] as? String,
                  let date = parseISO(timeStr),
                  let dataDict = item["data"] as? [String: Any],
                  let instant = dataDict["instant"] as? [String: Any],
                  let details = instant["details"] as? [String: Any],
                  let temp = details["air_temperature"] as? Double else {
                continue
            }
            let next1 = (dataDict["next_1_hours"] as? [String: Any])?["summary"] as? [String: Any]
            let next6 = (dataDict["next_6_hours"] as? [String: Any])?["summary"] as? [String: Any]
            let sym = (next1?["symbol_code"] as? String) ?? (next6?["symbol_code"] as? String) ?? "cloudy"
            entries.append(Entry(date: date, temp: temp, code: wmoCode(fromMetSymbol: sym)))
        }

        guard let current = entries.first(where: { $0.date.timeIntervalSince(now) >= -1800 }) ?? entries.first else {
            return nil
        }

        var snapshot = WeatherSnapshot()
        snapshot.place = place
        snapshot.temp = current.temp
        snapshot.code = current.code
        snapshot.valid = true

        for entry in entries where entry.date.timeIntervalSince(now) >= -600 {
            if snapshot.hours.count >= 6 { break }
            snapshot.hours.append(WeatherHour(date: entry.date, temp: entry.temp, code: entry.code))
        }
        return snapshot
    }

    static func parseOpenMeteoJSON(_ data: Data, place: String, now: Date = Date()) -> WeatherSnapshot? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = obj["current"] as? [String: Any],
              let hourly = obj["hourly"] as? [String: Any],
              let times = hourly["time"] as? [String],
              let temps = hourly["temperature_2m"] as? [Double],
              let codes = hourly["weather_code"] as? [Int] else {
            return nil
        }

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"

        var snapshot = WeatherSnapshot()
        snapshot.place = place
        snapshot.temp = current["temperature_2m"] as? Double ?? 0
        snapshot.code = current["weather_code"] as? Int ?? 0
        snapshot.valid = true

        var taken = 0
        for (i, t) in times.enumerated() where i < temps.count {
            guard let d = f.date(from: t), d.timeIntervalSince(now) >= -600 else { continue }
            if taken >= 6 { break }
            snapshot.hours.append(WeatherHour(date: d, temp: temps[i], code: i < codes.count ? codes[i] : 0))
            taken += 1
        }
        return snapshot
    }

    static func wmoCode(fromMetSymbol raw: String) -> Int {
        var s = raw.lowercased()
        for suffix in ["_day", "_night", "_polartwilight"] {
            if s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count))
                break
            }
        }
        if s.contains("thunder") { return 95 }
        if s.contains("fog") { return 45 }
        if s.contains("snow") { return 71 }
        if s.contains("heavyrain") { return 81 }
        if s.contains("rainshowers") { return 80 }
        if s.contains("lightrain") { return 51 }
        if s.contains("rain") || s.contains("sleet") { return 61 }
        switch s {
        case "clearsky": return 0
        case "fair": return 1
        case "partlycloudy": return 2
        case "cloudy": return 3
        default: return 3
        }
    }

    // MARK: State Publishing & Helpers

    private func applyCanonicalCelsiusSnapshot(_ celsiusSnapshot: WeatherSnapshot, provider: WeatherProviderKind) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lastCanonicalCelsiusSnapshot = celsiusSnapshot
            self.activeProvider = provider
            self.lastUpdated = Date()
            self.status = .loaded
            self.publishConvertedSnapshotIfAvailable()
        }
    }

    private func publishConvertedSnapshotIfAvailable() {
        guard let base = lastCanonicalCelsiusSnapshot else { return }
        var converted = base
        converted.temp = units.convert(fromCelsius: base.temp)
        converted.hours = base.hours.map { h in
            WeatherHour(date: h.date, temp: units.convert(fromCelsius: h.temp), code: h.code)
        }
        if Thread.isMainThread {
            AppModel.shared.weather = converted
        } else {
            DispatchQueue.main.async { AppModel.shared.weather = converted }
        }
    }

    private func setStatus(_ newStatus: WeatherStatus) {
        if Thread.isMainThread {
            status = newStatus
        } else {
            DispatchQueue.main.async { self.status = newStatus }
        }
    }

    private func handleFailure(_ error: Error) {
        if let fetchErr = error as? WeatherFetchError {
            switch fetchErr {
            case .offline: setStatus(.offline)
            case .message(let msg): setStatus(.error(msg))
            }
            return
        }
        if Self.isOfflineError(error) {
            setStatus(.offline)
        } else {
            setStatus(.error(error.localizedDescription))
        }
    }

    private static func isOfflineError(_ error: Error) -> Bool {
        if let fetchErr = error as? WeatherFetchError, case .offline = fetchErr {
            return true
        }
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        let offlineCodes: Set<Int> = [
            NSURLErrorNotConnectedToInternet,
            NSURLErrorNetworkConnectionLost,
            NSURLErrorDataNotAllowed,
            NSURLErrorCannotFindHost,
            NSURLErrorCannotConnectToHost
        ]
        return offlineCodes.contains(ns.code)
    }
}

enum WeatherIcon {
    static func symbol(_ code: Int) -> String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67: return "cloud.rain.fill"
        case 71...77: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func label(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...67: return "Rain"
        case 71...77: return "Snow"
        case 80...82: return "Showers"
        case 95...99: return "Storms"
        default: return "Cloudy"
        }
    }
}
