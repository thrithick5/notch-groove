import AppKit
import EventKit
import Foundation

enum CalendarAuthState: String, Equatable {
    case notDetermined, authorized, denied
}

/// Real EventKit calendar integration for the Big Island Calendar page.
final class CalendarService: ObservableObject {
    static let shared = CalendarService()

    private let store = EKEventStore()
    @Published var authState: CalendarAuthState = .notDetermined
    @Published var eventsByDayOffset: [Int: [CalendarDayEvent]] = [:]

    private var refreshTimer: Timer?

    func start() {
        updateAuthState()
        if authState == .authorized {
            refreshWeek()
        }
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            self?.refreshWeek()
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.refreshWeek()
        }
        if let refreshTimer { RunLoop.main.add(refreshTimer, forMode: .common) }
    }

    func updateAuthState() {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess, .authorized:
            authState = .authorized
        case .denied, .restricted, .writeOnly:
            authState = .denied
        case .notDetermined:
            authState = .notDetermined
        @unknown default:
            authState = .notDetermined
        }
    }

    func requestAccess() {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.authState = granted ? .authorized : .denied
                    if granted { self?.refreshWeek() }
                }
            }
        } else {
            store.requestAccess(to: .event) { [weak self] granted, _ in
                DispatchQueue.main.async {
                    self?.authState = granted ? .authorized : .denied
                    if granted { self?.refreshWeek() }
                }
            }
        }
    }

    func events(forDayOffset offset: Int) -> [CalendarDayEvent] {
        eventsByDayOffset[offset] ?? []
    }

    func refreshWeek(referenceDate: Date = Date()) {
        guard authState == .authorized else { return }
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: referenceDate)
        var result: [Int: [CalendarDayEvent]] = [:]

        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "h:mm a"

        for offset in -2...2 {
            guard let dayStart = cal.date(byAdding: .day, value: offset, to: startOfToday),
                  let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let predicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
            let fetched = store.events(matching: predicate).sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return a.startDate < b.startDate
            }
            result[offset] = fetched.map { ev in
                let label = ev.isAllDay ? "All Day" : timeFmt.string(from: ev.startDate)
                let hex = Self.hexFromCGColor(ev.calendar?.cgColor) ?? "#5E9EFF"
                return CalendarDayEvent(title: ev.title ?? "Untitled", timeLabel: label, colorHex: hex)
            }
        }

        DispatchQueue.main.async {
            self.eventsByDayOffset = result
        }
    }

    static func hexFromCGColor(_ cgColor: CGColor?) -> String? {
        guard let cgColor, let ns = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
