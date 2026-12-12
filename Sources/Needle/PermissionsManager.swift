import AppKit
import ApplicationServices
import AVFoundation
import Combine
import CoreGraphics
import CoreLocation
import EventKit
import Foundation
import UserNotifications

enum NeedlePermissionKind: String, CaseIterable, Identifiable {
    case camera
    case screenCapture
    case accessibility
    case inputMonitoring
    case automation
    case location
    case calendar
    case notifications

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: return "Camera"
        case .screenCapture: return "Screen & Audio Capture"
        case .accessibility: return "Accessibility"
        case .inputMonitoring: return "Input Monitoring"
        case .automation: return "Automation"
        case .location: return "Location"
        case .calendar: return "Calendar"
        case .notifications: return "Notifications"
        }
    }

    var subtitle: String {
        switch self {
        case .camera: return "Live camera mirror inside the expanded Notch Island"
        case .screenCapture: return "Real-time Beat Glow and Waveform lyrics audio analysis"
        case .accessibility: return "Optional global hotkey accessibility support"
        case .inputMonitoring: return "Optional input event monitoring"
        case .automation: return "Read and control Apple Music or Spotify playback"
        case .location: return "Precise one-shot local weather forecast"
        case .calendar: return "Display today's upcoming events in the Big Island"
        case .notifications: return "Optional update and timer alerts"
        }
    }

    var systemImage: String {
        switch self {
        case .camera: return "camera.fill"
        case .screenCapture: return "waveform.badge.mic"
        case .accessibility: return "figure.stand"
        case .inputMonitoring: return "keyboard"
        case .automation: return "music.note.list"
        case .location: return "location.fill"
        case .calendar: return "calendar"
        case .notifications: return "bell.badge.fill"
        }
    }

    var settingsURL: URL? {
        switch self {
        case .camera:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
        case .screenCapture:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .inputMonitoring:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        case .automation:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        case .location:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
        case .calendar:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        case .notifications:
            return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        }
    }
}

enum NeedlePermissionState: String, Equatable {
    case notDetermined
    case granted
    case denied
    case restricted
    case unavailable

    var label: String {
        switch self {
        case .notDetermined: return "Not Requested"
        case .granted: return "Allowed"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .unavailable: return "Unavailable"
        }
    }

    var isGranted: Bool { self == .granted }
}

struct NeedlePermissionItem: Identifiable, Equatable {
    let kind: NeedlePermissionKind
    var state: NeedlePermissionState
    var detail: String

    var id: String { kind.id }
}

/// Centralized permission inspector and requester across all macOS TCC domains
/// used by Needle. Never prompts automatically at launch; refreshes safely on
/// demand and whenever the app becomes active again after visiting System Settings.
final class PermissionsManager: NSObject, ObservableObject {
    static let shared = PermissionsManager()

    @Published var camera: NeedlePermissionState = .notDetermined
    @Published var screenCapture: NeedlePermissionState = .notDetermined
    @Published var accessibility: NeedlePermissionState = .notDetermined
    @Published var inputMonitoring: NeedlePermissionState = .notDetermined
    @Published var automation: NeedlePermissionState = .notDetermined
    @Published var location: NeedlePermissionState = .notDetermined
    @Published var calendar: NeedlePermissionState = .notDetermined
    @Published var notifications: NeedlePermissionState = .notDetermined
    @Published var items: [NeedlePermissionItem] = []

    private var bag = Set<AnyCancellable>()
    private var appActiveObserver: NSObjectProtocol?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        observeDependencies()
        refreshAll()
    }

    deinit {
        if let appActiveObserver {
            NotificationCenter.default.removeObserver(appActiveObserver)
        }
    }

    private func observeDependencies() {
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAll()
        }

        MusicAccessModel.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAutomationOnly()
            }
            .store(in: &bag)

        CalendarService.shared.$authState
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAll()
            }
            .store(in: &bag)

        CameraMirrorController.shared.$authState
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAll()
            }
            .store(in: &bag)

        WeatherService.shared.$locationAuthStatus
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshAll()
            }
            .store(in: &bag)
    }

    func state(for kind: NeedlePermissionKind) -> NeedlePermissionState {
        switch kind {
        case .camera: return camera
        case .screenCapture: return screenCapture
        case .accessibility: return accessibility
        case .inputMonitoring: return inputMonitoring
        case .automation: return automation
        case .location: return location
        case .calendar: return calendar
        case .notifications: return notifications
        }
    }

    func refreshAll() {
        let camState = inspectCamera()
        let screenState = inspectScreenCapture()
        let axState = inspectAccessibility()
        let inputState = inspectInputMonitoring()
        let autoState = inspectAutomation()
        let locState = inspectLocation()
        let calState = inspectCalendar()

        let applySync = {
            self.camera = camState
            self.screenCapture = screenState
            self.accessibility = axState
            self.inputMonitoring = inputState
            self.automation = autoState
            self.location = locState
            self.calendar = calState
            self.rebuildItems()
        }
        if Thread.isMainThread {
            applySync()
        } else {
            DispatchQueue.main.async(execute: applySync)
        }

        inspectNotifications { [weak self] notifState in
            DispatchQueue.main.async {
                guard let self else { return }
                self.notifications = notifState
                self.rebuildItems()
            }
        }
    }

    private func refreshAutomationOnly() {
        automation = inspectAutomation()
        rebuildItems()
    }

    // MARK: Inspection (No Prompts)

    private func inspectCamera() -> NeedlePermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined:
            return AVCaptureDevice.default(for: .video) == nil ? .unavailable : .notDetermined
        @unknown default: return .notDetermined
        }
    }

    private func inspectScreenCapture() -> NeedlePermissionState {
        if CGPreflightScreenCaptureAccess() {
            return .granted
        }
        if AudioCaptureManager.shared.authorizationStatus == .denied {
            return .denied
        }
        if wasPreviouslyRequested(.screenCapture) {
            return .denied
        }
        return .notDetermined
    }

    private func inspectAccessibility() -> NeedlePermissionState {
        if AXIsProcessTrusted() {
            return .granted
        }
        return wasPreviouslyRequested(.accessibility) ? .denied : .notDetermined
    }

    private func inspectInputMonitoring() -> NeedlePermissionState {
        if CGPreflightListenEventAccess() {
            return .granted
        }
        return wasPreviouslyRequested(.inputMonitoring) ? .denied : .notDetermined
    }

    private func inspectAutomation() -> NeedlePermissionState {
        let access = MusicAccessModel.shared
        if access.spotify == .granted || access.music == .granted {
            return .granted
        }
        if access.spotify == .denied || access.music == .denied {
            return .denied
        }
        return .notDetermined
    }

    private func inspectLocation() -> NeedlePermissionState {
        let mgr = CLLocationManager()
        switch mgr.authorizationStatus {
        case .authorizedAlways, .authorized:
            return .granted
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }

    private func inspectCalendar() -> NeedlePermissionState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized:
            return .granted
        case .denied, .writeOnly:
            return .denied
        case .restricted:
            return .restricted
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }

    private func inspectNotifications(completion: @escaping (NeedlePermissionState) -> Void) {
        guard Self.canUseUserNotifications else {
            completion(.unavailable)
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let mapped: NeedlePermissionState
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                mapped = .granted
            case .denied:
                mapped = .denied
            case .notDetermined:
                mapped = .notDetermined
            @unknown default:
                mapped = .notDetermined
            }
            completion(mapped)
        }
    }

    // MARK: Request / Open System Settings

    func request(_ kind: NeedlePermissionKind) {
        markRequested(kind)

        switch kind {
        case .camera:
            if camera == .denied {
                openSystemSettings(for: .camera)
            } else {
                CameraMirrorController.shared.requestAccess { [weak self] _ in
                    self?.refreshAll()
                }
            }

        case .screenCapture:
            if !CGPreflightScreenCaptureAccess() {
                let granted = CGRequestScreenCaptureAccess()
                if !granted {
                    openSystemSettings(for: .screenCapture)
                }
            }
            AudioCaptureManager.shared.refreshAuthorizationStatus(notifyDetector: true)
            refreshAll()

        case .accessibility:
            if !AXIsProcessTrusted() {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                let opts = [key: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
                openSystemSettings(for: .accessibility)
            }
            refreshAll()

        case .inputMonitoring:
            if !CGPreflightListenEventAccess() {
                let granted = CGRequestListenEventAccess()
                if !granted {
                    openSystemSettings(for: .inputMonitoring)
                }
            }
            refreshAll()

        case .automation:
            if automation == .denied {
                openSystemSettings(for: .automation)
            } else {
                MusicMonitor.shared.authorize(.music)
                MusicMonitor.shared.authorize(.spotify)
            }

        case .location:
            if location == .denied || location == .restricted {
                openSystemSettings(for: .location)
            } else {
                WeatherService.shared.useCoreLocation()
            }

        case .calendar:
            if calendar == .denied || calendar == .restricted {
                openSystemSettings(for: .calendar)
            } else {
                CalendarService.shared.requestAccess()
            }

        case .notifications:
            guard Self.canUseUserNotifications else {
                refreshAll()
                return
            }
            if notifications == .denied {
                openSystemSettings(for: .notifications)
            } else {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] _, _ in
                    self?.refreshAll()
                }
            }
        }
    }

    func openSystemSettings(for kind: NeedlePermissionKind) {
        if let url = kind.settingsURL, NSWorkspace.shared.open(url) {
            return
        }
        if kind == .notifications,
           let fallback = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(fallback)
        }
    }

    // MARK: Helpers

    private static var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private func promptedKey(_ kind: NeedlePermissionKind) -> String {
        "needle.permission.prompted.\(kind.rawValue)"
    }

    private func wasPreviouslyRequested(_ kind: NeedlePermissionKind) -> Bool {
        defaults.bool(forKey: promptedKey(kind))
    }

    private func markRequested(_ kind: NeedlePermissionKind) {
        defaults.set(true, forKey: promptedKey(kind))
    }

    private func rebuildItems() {
        items = NeedlePermissionKind.allCases.map { kind in
            NeedlePermissionItem(kind: kind, state: state(for: kind), detail: kind.subtitle)
        }
    }
}
