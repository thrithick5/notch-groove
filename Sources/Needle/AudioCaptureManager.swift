import AppKit
import Combine
import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit

enum AudioCaptureAuthorizationStatus: String, Equatable {
    case notDetermined
    case granted
    case denied
    case unavailable
}

/// Manages permission-gated system audio capture via ScreenCaptureKit.
/// Audio buffers are streamed directly to BeatDetector in memory and discarded
/// immediately after DSP analysis — nothing is ever recorded or written to disk.
final class AudioCaptureManager: NSObject, ObservableObject {
    static let shared = AudioCaptureManager()

    @Published private(set) var authorizationStatus: AudioCaptureAuthorizationStatus = .notDetermined
    @Published private(set) var isCapturing: Bool = false
    @Published private(set) var statusMessage: String = "System audio capture idle"
    @Published private(set) var lastErrorMessage: String?

    /// Optional external hook for tests or auxiliary observers. Buffers are NOT retained.
    var onAudioSampleBuffer: ((CMSampleBuffer) -> Void)?

    private var stream: SCStream?
    private var isStartingStream = false
    private var hasStartedMonitoring = false
    private var activeConsumers = Set<String>()
    private var bag = Set<AnyCancellable>()
    private var appActiveObserver: NSObjectProtocol?

    private let audioSampleQueue = DispatchQueue(label: "com.needle.audiocapture.audio", qos: .userInteractive)
    private let screenSampleQueue = DispatchQueue(label: "com.needle.audiocapture.screen", qos: .utility)

    private let deniedDefaultsKey = "needle.audioCapture.denied"

    private override init() {
        super.init()
        refreshAuthorizationStatus(notifyDetector: false)
    }

    deinit {
        if let appActiveObserver {
            NotificationCenter.default.removeObserver(appActiveObserver)
        }
    }

    /// True whenever at least one active visual feature requires real-time audio reactivity.
    var shouldCaptureAudio: Bool {
        let s = Settings.shared
        let playing = AppModel.shared.track.isPlaying
        let beatGlowNeedsAudio = s.beatGlow && s.beatGlowMotion == 0 && playing
        let waveformLyricsNeedsAudio = s.lyricStyle == 11 && (s.lyricsOnDesktop || s.lyricsOnLock || s.desktopStyle == 3) && playing
        return beatGlowNeedsAudio || waveformLyricsNeedsAudio || !activeConsumers.isEmpty
    }

    /// Starts observing settings, playback state, and app activation state without prompting at launch.
    func startMonitoring() {
        guard !hasStartedMonitoring else { return }
        hasStartedMonitoring = true

        let s = Settings.shared
        let playingPublisher = AppModel.shared.$track
            .map(\.isPlaying)
            .removeDuplicates()

        Publishers.CombineLatest3(
            Publishers.CombineLatest3(s.$beatGlow, s.$beatGlowMotion, s.$lyricStyle),
            Publishers.CombineLatest3(s.$lyricsOnDesktop, s.$lyricsOnLock, s.$desktopStyle),
            playingPublisher
        )
        .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
        .sink { [weak self] _ in
            self?.evaluateCaptureState(promptIfNeeded: false)
        }
        .store(in: &bag)

        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAuthorizationStatus(notifyDetector: true)
            self?.evaluateCaptureState(promptIfNeeded: false)
        }

        refreshAuthorizationStatus(notifyDetector: true)
        evaluateCaptureState(promptIfNeeded: false)
    }

    /// Registers or unregisters an explicit consumer (e.g. Waveform preview) needing audio reactivity.
    func setConsumerActive(_ id: String, active: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if active {
                self.activeConsumers.insert(id)
            } else {
                self.activeConsumers.remove(id)
            }
            self.evaluateCaptureState(promptIfNeeded: false)
        }
    }

    /// Checks Screen & System Audio Recording status silently via CGPreflightScreenCaptureAccess
    /// so Needle never prompts unnecessarily on launch.
    func refreshAuthorizationStatus(notifyDetector: Bool = true) {
        let preflightGranted = CGPreflightScreenCaptureAccess()
        let nextStatus: AudioCaptureAuthorizationStatus
        let nextMessage: String

        if preflightGranted {
            UserDefaults.standard.set(false, forKey: deniedDefaultsKey)
            nextStatus = .granted
            nextMessage = isCapturing ? "Live system audio active" : "System audio permission granted"
        } else if UserDefaults.standard.bool(forKey: deniedDefaultsKey) {
            nextStatus = .denied
            nextMessage = "System audio permission denied — enable Screen & System Audio Recording in System Settings"
        } else {
            nextStatus = .notDetermined
            nextMessage = "System audio permission not granted — enable Screen & System Audio Recording for live beat detection"
        }

        let applyUpdate = {
            if self.authorizationStatus != .unavailable || preflightGranted {
                self.authorizationStatus = nextStatus
            }
            if !self.isCapturing {
                self.statusMessage = nextMessage
            }
            if notifyDetector && !self.isCapturing {
                BeatDetector.shared.setCaptureInactive(status: self.statusMessage)
            }
        }

        if Thread.isMainThread {
            applyUpdate()
        } else {
            DispatchQueue.main.async(execute: applyUpdate)
        }
    }

    /// Explicit user-triggered permission request and capture start (safe to bind to a Settings button).
    func requestPermissionAndStart() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(false, forKey: self.deniedDefaultsKey)
            if !CGPreflightScreenCaptureAccess() {
                _ = CGRequestScreenCaptureAccess()
            }
            self.evaluateCaptureState(promptIfNeeded: true)
        }
    }

    /// Opens macOS Privacy & Security -> Screen & System Audio Recording settings.
    func openSystemAudioSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Starts or stops SCStream based on current feature enablement and permission state.
    func evaluateCaptureState(promptIfNeeded: Bool = false) {
        let run = {
            self.refreshAuthorizationStatus(notifyDetector: false)

            guard self.shouldCaptureAudio else {
                self.stopCapture(reason: "Audio capture paused (Beat Glow and Waveform lyrics are off)")
                return
            }

            if self.isCapturing || self.isStartingStream {
                return
            }

            if CGPreflightScreenCaptureAccess() {
                self.startScreenCaptureStream()
            } else if promptIfNeeded {
                self.startScreenCaptureStream()
            } else {
                let message = self.authorizationStatus == .denied
                    ? "System audio permission denied — enable Screen & System Audio Recording in System Settings"
                    : "System audio permission required — click Enable Live Audio for real-time beat detection"
                self.statusMessage = message
                BeatDetector.shared.setCaptureInactive(status: message)
            }
        }

        if Thread.isMainThread {
            run()
        } else {
            DispatchQueue.main.async(execute: run)
        }
    }

    /// Completely stops and releases the active SCStream.
    func stopCapture(reason: String = "System audio capture stopped") {
        let run = {
            self.isStartingStream = false
            let activeStream = self.stream
            self.stream = nil
            self.isCapturing = false
            self.statusMessage = reason
            BeatDetector.shared.setCaptureInactive(status: reason)

            guard let activeStream else { return }
            activeStream.stopCapture { _ in }
        }

        if Thread.isMainThread {
            run()
        } else {
            DispatchQueue.main.async(execute: run)
        }
    }

    // MARK: - ScreenCaptureKit Stream

    private func startScreenCaptureStream() {
        guard !isStartingStream, stream == nil else { return }
        isStartingStream = true
        lastErrorMessage = nil
        statusMessage = "Starting system audio capture…"

        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self else { return }

                if let error {
                    self.handleCaptureError(error)
                    return
                }

                guard self.shouldCaptureAudio else {
                    self.isStartingStream = false
                    self.stopCapture(reason: "Audio capture cancelled (features disabled)")
                    return
                }

                guard let display = content?.displays.first else {
                    self.isStartingStream = false
                    self.isCapturing = false
                    self.authorizationStatus = .unavailable
                    self.statusMessage = "No active display available for ScreenCaptureKit audio capture"
                    self.lastErrorMessage = self.statusMessage
                    BeatDetector.shared.setCaptureInactive(status: self.statusMessage)
                    return
                }

                let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
                let config = SCStreamConfiguration()
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
                config.sampleRate = 48000
                config.channelCount = 2
                // Minimal 2x2 video configuration at 1 fps so macOS delivers audio reliably with near-zero video overhead.
                config.width = 2
                config.height = 2
                config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                config.queueDepth = 3
                config.showsCursor = false

                let newStream = SCStream(filter: filter, configuration: config, delegate: self)
                do {
                    try newStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.audioSampleQueue)
                    try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.screenSampleQueue)
                } catch {
                    self.handleCaptureError(error)
                    return
                }

                newStream.startCapture { [weak self] startError in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.isStartingStream = false

                        if let startError {
                            self.handleCaptureError(startError)
                            return
                        }

                        guard self.shouldCaptureAudio else {
                            newStream.stopCapture { _ in }
                            self.stopCapture(reason: "Audio capture stopped (features disabled)")
                            return
                        }

                        UserDefaults.standard.set(false, forKey: self.deniedDefaultsKey)
                        self.stream = newStream
                        self.authorizationStatus = .granted
                        self.isCapturing = true
                        self.lastErrorMessage = nil
                        self.statusMessage = "Live system audio active"
                        BeatDetector.shared.setCaptureActive()
                    }
                }
            }
        }
    }

    private func handleCaptureError(_ error: Error) {
        isStartingStream = false
        isCapturing = false
        stream = nil

        let nsError = error as NSError
        let isDeniedError = (nsError.domain == SCStreamErrorDomain && nsError.code == SCStreamError.userDeclined.rawValue)
            || !CGPreflightScreenCaptureAccess()

        if isDeniedError {
            UserDefaults.standard.set(true, forKey: deniedDefaultsKey)
            authorizationStatus = .denied
            statusMessage = "System audio permission denied — enable Screen & System Audio Recording in System Settings"
        } else {
            authorizationStatus = .unavailable
            statusMessage = "System audio capture unavailable: \(error.localizedDescription)"
        }

        lastErrorMessage = error.localizedDescription
        BeatDetector.shared.setCaptureInactive(status: statusMessage)
    }
}

// MARK: - SCStreamOutput & SCStreamDelegate

extension AudioCaptureManager: SCStreamOutput, SCStreamDelegate {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // Immediately discard video frames; only analyze valid audio buffers in memory.
        guard type == .audio else { return }
        guard CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer) else { return }

        BeatDetector.shared.processAudioSampleBuffer(sampleBuffer)
        onAudioSampleBuffer?(sampleBuffer)
        // Sample buffer is discarded immediately upon return; zero disk recording or retention.
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stream = nil
            self.handleCaptureError(error)
        }
    }
}
