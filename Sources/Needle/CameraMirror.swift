import AppKit
import AVFoundation
import CoreImage
import SwiftUI

enum CameraAuthState: String, Equatable {
    case notDetermined, authorized, denied
}

/// Live AVCaptureSession controller for the Big Island Camera Mirror.
/// Streams mirrored preview frames via AVCaptureVideoDataOutput so multiple
/// displays and repeated open/close cycles never stall or turn blank.
final class CameraMirrorController: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = CameraMirrorController()

    @Published var authState: CameraAuthState = .notDetermined
    @Published var isRunning: Bool = false
    @Published var hasCamera: Bool = false
    @Published var isManuallyPaused: Bool = false
    @Published var previewFrame: CGImage? = nil

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.notchgroove.camera.mirror")
    private let frameQueue = DispatchQueue(label: "com.notchgroove.camera.frames", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var configured = false
    private var shouldBeRunning = false
    private var lastFrameTime: CFAbsoluteTime = 0

    init(autoProbe: Bool = true) {
        super.init()
        if autoProbe {
            refreshStatus()
        }
    }

    func refreshStatus() {
        hasCamera = AVCaptureDevice.default(for: .video) != nil
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: authState = .authorized
        case .denied, .restricted: authState = .denied
        case .notDetermined: authState = .notDetermined
        @unknown default: authState = .notDetermined
        }
    }

    func requestAccess(completion: ((Bool) -> Void)? = nil) {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                self.authState = granted ? .authorized : .denied
                self.hasCamera = AVCaptureDevice.default(for: .video) != nil
                if granted {
                    self.isManuallyPaused = false
                    self.startSession()
                }
                completion?(granted)
            }
        }
    }

    func toggleManualPause() {
        refreshStatus()
        guard authState == .authorized, hasCamera else {
            if authState == .notDetermined {
                requestAccess()
            } else if authState == .denied {
                PermissionsManager.shared.openSystemSettings(for: .camera)
            }
            return
        }
        isManuallyPaused.toggle()
        if isManuallyPaused {
            stopSession()
        } else {
            startSession()
        }
    }

    func startSession() {
        refreshStatus()
        guard !isManuallyPaused, authState == .authorized, hasCamera else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.shouldBeRunning = true
            if !self.configured {
                self.configureSession()
            }
            guard self.configured, self.shouldBeRunning else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            let runningNow = self.session.isRunning
            DispatchQueue.main.async {
                if self.shouldBeRunning {
                    self.isRunning = runningNow
                }
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.shouldBeRunning = false
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = false
                self.previewFrame = nil
            }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .vga640x480
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: frameQueue)
        if session.canAddOutput(output) {
            session.addOutput(output)
        }
        configured = true
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastFrameTime >= 1.0 / 24.0 else { return }
        lastFrameTime = now
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let ci = CIImage(cvPixelBuffer: pb)
        guard let cg = ciContext.createCGImage(ci, from: ci.extent) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning, !self.isManuallyPaused else { return }
            self.previewFrame = cg
        }
    }
}

/// Live mirrored SwiftUI view backed by `CameraMirrorController.previewFrame`
/// so multiple displays stay in sync and reopening never goes blank.
struct CameraMirrorPreviewView: View {
    @ObservedObject var camera: CameraMirrorController

    init(camera: CameraMirrorController = .shared) {
        self.camera = camera
    }

    init(session: AVCaptureSession) {
        self.camera = .shared
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            if let frame = camera.previewFrame {
                Image(decorative: frame, scale: 1.0, orientation: .upMirrored)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                VStack(spacing: 3) {
                    ProgressView()
                        .controlSize(.small)
                        .colorScheme(.dark)
                    Text("Starting…")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }
}
