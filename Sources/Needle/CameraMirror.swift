import AppKit
import AVFoundation
import SwiftUI

enum CameraAuthState: String, Equatable {
    case notDetermined, authorized, denied
}

/// Live AVCaptureSession controller for the Big Island Camera Mirror.
/// Runs only while Big Island is visible so the camera LED turns off when closed.
final class CameraMirrorController: ObservableObject {
    static let shared = CameraMirrorController()

    @Published var authState: CameraAuthState = .notDetermined
    @Published var isRunning: Bool = false
    @Published var hasCamera: Bool = false

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.needleapp.camera.mirror")
    private var configured = false

    init(autoProbe: Bool = true) {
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
                self?.authState = granted ? .authorized : .denied
                self?.hasCamera = AVCaptureDevice.default(for: .video) != nil
                if granted { self?.startSession() }
                completion?(granted)
            }
        }
    }

    func startSession() {
        refreshStatus()
        guard authState == .authorized, hasCamera else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                self.configureSession()
            }
            guard self.configured, !self.session.isRunning else { return }
            self.session.startRunning()
            DispatchQueue.main.async { self.isRunning = true }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .medium
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)
        configured = true
    }
}

/// Mirrored NSViewRepresentable preview layer for SwiftUI.
struct CameraMirrorPreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> CameraMirrorHostView {
        let v = CameraMirrorHostView()
        v.attach(session: session)
        return v
    }

    func updateNSView(_ nsView: CameraMirrorHostView, context: Context) {
        nsView.updateMirroring()
    }
}

final class CameraMirrorHostView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    func attach(session: AVCaptureSession) {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        self.layer?.addSublayer(layer)
        self.previewLayer = layer
        updateMirroring()
    }

    func updateMirroring() {
        if let conn = previewLayer?.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }
}
