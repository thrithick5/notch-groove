import AppKit
import AVFoundation
import CoreImage
import Security
import SwiftUI
import Vision

/// Face Unlock (Experimental Beta).
///
/// Uses on-device Vision face detection and `VNFeaturePrintObservation` distance
/// matching in RAM only to dismiss Needle's in-app lock overlay. Zero raw camera
/// images are saved to disk or uploaded. This is an experimental convenience
/// feature and does NOT replace macOS Secure Enclave, Touch ID, or `loginwindow`.
final class FaceUnlock: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = FaceUnlock()

    static let enrolledKey = "needle.faceEnrolled"
    static let featurePrintKey = "needle.faceFeaturePrint"
    static let matchDistanceThreshold: Float = 0.72
    static let experimentalDisclaimer = "Experimental: Matches local Vision face features to dismiss Needle's overlay only. Does not replace macOS Secure Enclave or loginwindow. No camera image is saved or uploaded."

    @Published var status = "Look at your Mac"
    @Published var progress: Double = 0
    @Published var running = false
    @Published var similarityScore: Double = 0
    @Published var isMatched = false
    @Published var errorMessage: String?

    private var session: AVCaptureSession?
    private var window: NSPanel?
    private let queue = DispatchQueue(label: "needle.face")
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastAnalysis = Date.distantPast
    private var lookingSince: Date?
    private var sessionStartedAt: Date?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var enrolledFeaturePrint: VNFeaturePrintObservation?
    private var latestEnrollmentPrint: VNFeaturePrintObservation?
    private var isFinishing = false

    enum Mode { case unlock, enroll }
    private var mode: Mode = .unlock

    var enrolled: Bool {
        Keychain.get(Self.enrolledKey) != nil && Keychain.getData(Self.featurePrintKey) != nil
    }

    func begin() {
        guard Settings.shared.faceUnlock else { return }
        if !enrolled {
            enroll()
            return
        }
        show(mode: .unlock)
    }

    func enroll() {
        show(mode: .enroll)
    }

    func forgetFace() {
        Keychain.remove(Self.featurePrintKey)
        Keychain.remove(Self.enrolledKey)
        enrolledFeaturePrint = nil
        latestEnrollmentPrint = nil
        if running {
            cancel()
        }
        DispatchQueue.main.async {
            self.isMatched = false
            self.similarityScore = 0
            self.progress = 0
            self.errorMessage = nil
            self.status = "Face profile removed"
        }
    }

    func cancel() {
        let activeSession = session
        session = nil
        previewLayer = nil
        if let activeSession {
            queue.async {
                if activeSession.isRunning { activeSession.stopRunning() }
            }
        }
        window?.orderOut(nil)
        window = nil
        running = false
        isFinishing = false
        lookingSince = nil
        sessionStartedAt = nil
        latestEnrollmentPrint = nil
        progress = 0
        similarityScore = 0
        isMatched = false
        status = "Look at your Mac"
    }

    private func show(mode: Mode) {
        self.mode = mode
        self.isFinishing = false
        self.lookingSince = nil
        self.sessionStartedAt = Date()
        self.latestEnrollmentPrint = nil
        self.progress = 0
        self.similarityScore = 0
        self.isMatched = false
        self.errorMessage = nil
        self.status = mode == .unlock ? "Look at your Mac" : "Look at your Mac to remember it"

        if mode == .unlock {
            enrolledFeaturePrint = loadEnrolledFeaturePrint()
            guard enrolledFeaturePrint != nil else {
                errorMessage = "Enrolled face data is missing or unreadable. Please enroll again."
                status = "Re-enrollment required"
                buildWindow()
                window?.orderFrontRegardless()
                return
            }
        }

        let quietUnlock = (mode == .unlock && Settings.shared.faceQuiet)

        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    self.errorMessage = "Camera permission denied in System Settings › Privacy & Security."
                    self.status = "Camera access is off in System Settings › Privacy."
                    if quietUnlock {
                        self.buildWindow()
                        self.window?.orderFrontRegardless()
                    }
                    return
                }
                self.startSession()
            }
        }

        if !quietUnlock {
            buildWindow()
            window?.orderFrontRegardless()
        } else {
            window?.orderOut(nil)
            window = nil
        }
    }

    private func buildWindow() {
        if let window {
            window.contentView = NSHostingView(rootView: FaceUnlockView(face: self, mode: mode))
            return
        }
        let w = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 350),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.contentView = NSHostingView(rootView: FaceUnlockView(face: self, mode: mode))
        if let screen = NSScreen.main {
            w.setFrameOrigin(NSPoint(x: screen.frame.midX - 140, y: screen.frame.midY - 175))
        }
        window = w
    }

    private func startSession() {
        guard session == nil else {
            queue.async { [weak self] in self?.session?.startRunning() }
            return
        }
        let newSession = AVCaptureSession()
        newSession.sessionPreset = .medium
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              newSession.canAddInput(input) else {
            errorMessage = "No camera device is available."
            status = "No camera found"
            return
        }
        newSession.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if newSession.canAddOutput(output) { newSession.addOutput(output) }

        let layer = AVCaptureVideoPreviewLayer(session: newSession)
        layer.videoGravity = .resizeAspectFill
        previewLayer = layer
        session = newSession
        running = true
        queue.async { newSession.startRunning() }
    }

    func attach(layer: CALayer?) {
        // The SwiftUI preview view borrows the session's preview layer.
        layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
        if let previewLayer, let layer {
            previewLayer.frame = layer.bounds
            layer.addSublayer(previewLayer)
        }
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastAnalysis) > 0.16 else { return }
        lastAnalysis = now

        if mode == .unlock, Settings.shared.faceQuiet,
           let started = sessionStartedAt, now.timeIntervalSince(started) > 20.0 {
            DispatchQueue.main.async { [weak self] in
                self?.cancel()
            }
            return
        }

        guard let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let analysis = analyzeFrame(pixel: pixel, mode: mode, reference: enrolledFeaturePrint)

        DispatchQueue.main.async { [weak self] in
            guard let self, self.running, !self.isFinishing else { return }

            if let err = analysis.error {
                self.errorMessage = err
            } else {
                self.errorMessage = nil
            }

            switch self.mode {
            case .enroll:
                self.isMatched = false
                self.similarityScore = 0
                if analysis.faceDetected, let fp = analysis.featurePrint {
                    self.latestEnrollmentPrint = fp
                    if self.lookingSince == nil { self.lookingSince = now }
                    let held = now.timeIntervalSince(self.lookingSince ?? now)
                    self.progress = min(1, held / 1.1)
                    self.status = "Hold still… capturing features"
                    if self.progress >= 1 {
                        self.finish(enrolledPrint: fp)
                    }
                } else {
                    self.lookingSince = nil
                    self.progress = max(0, self.progress - 0.12)
                    self.status = analysis.faceDetected
                        ? "Center your face in good light"
                        : "Look at your Mac to remember it"
                }

            case .unlock:
                self.similarityScore = analysis.similarity
                self.isMatched = analysis.matched

                if analysis.faceDetected && analysis.matched {
                    if self.lookingSince == nil { self.lookingSince = now }
                    let held = now.timeIntervalSince(self.lookingSince ?? now)
                    self.progress = min(1, held / 0.55)
                    self.status = "Matched — unlocking…"
                    if self.progress >= 1 {
                        self.finish(enrolledPrint: nil)
                    }
                } else if analysis.faceDetected {
                    self.lookingSince = nil
                    self.progress = max(0, self.progress - 0.18)
                    self.status = analysis.error != nil ? "Verification unavailable" : "Face not recognized"
                } else {
                    self.lookingSince = nil
                    self.progress = max(0, self.progress - 0.12)
                    self.status = "Look at your Mac"
                }
            }
        }
    }

    private struct FrameAnalysis {
        var faceDetected = false
        var featurePrint: VNFeaturePrintObservation?
        var similarity: Double = 0
        var matched = false
        var error: String?
    }

    private func analyzeFrame(pixel: CVPixelBuffer,
                              mode: Mode,
                              reference: VNFeaturePrintObservation?) -> FrameAnalysis {
        let detectRequest = VNDetectFaceRectanglesRequest()
        let detectHandler = VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up, options: [:])
        do {
            try detectHandler.perform([detectRequest])
        } catch {
            return FrameAnalysis(error: "Face detection failed: \(error.localizedDescription)")
        }

        guard let face = detectRequest.results?
            .max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              (face.boundingBox.width * face.boundingBox.height) > 0.015 else {
            return FrameAnalysis()
        }

        guard let featurePrint = extractFeaturePrint(from: pixel, face: face) else {
            return FrameAnalysis(faceDetected: true, error: "Could not extract face features.")
        }

        if mode == .enroll {
            return FrameAnalysis(faceDetected: true, featurePrint: featurePrint)
        }

        guard let reference else {
            return FrameAnalysis(faceDetected: true, error: "No enrolled face profile found.")
        }

        var distance: Float = .greatestFiniteMagnitude
        do {
            try featurePrint.computeDistance(&distance, to: reference)
        } catch {
            return FrameAnalysis(faceDetected: true, error: "Face comparison failed: \(error.localizedDescription)")
        }

        let similarity = max(0.0, min(1.0, 1.0 - (Double(distance) / 1.4142)))
        let matched = distance.isFinite && distance <= Self.matchDistanceThreshold
        return FrameAnalysis(faceDetected: true, featurePrint: featurePrint, similarity: similarity, matched: matched)
    }

    /// Crops the detected face region in memory and computes a `VNFeaturePrintObservation`.
    /// No image bytes are ever persisted to disk or sent off-device.
    private func extractFeaturePrint(from pixel: CVPixelBuffer, face: VNFaceObservation) -> VNFeaturePrintObservation? {
        let width = CVPixelBufferGetWidth(pixel)
        let height = CVPixelBufferGetHeight(pixel)
        guard width > 0, height > 0 else { return nil }

        let rawRect = VNImageRectForNormalizedRect(face.boundingBox, width, height)
        let padX = rawRect.width * 0.10
        let padY = rawRect.height * 0.10
        let fullBounds = CGRect(x: 0, y: 0, width: width, height: height)
        let cropRect = rawRect.insetBy(dx: -padX, dy: -padY).intersection(fullBounds).integral
        guard cropRect.width >= 32, cropRect.height >= 32 else { return nil }

        let ciImage = CIImage(cvPixelBuffer: pixel).cropped(to: cropRect)
        guard let cgFace = ciContext.createCGImage(ciImage, from: ciImage.extent),
              cgFace.width >= 32, cgFace.height >= 32 else { return nil }

        let fpRequest = VNGenerateImageFeaturePrintRequest()
        let fpHandler = VNImageRequestHandler(cgImage: cgFace, orientation: .up, options: [:])
        do {
            try fpHandler.perform([fpRequest])
            return fpRequest.results?.first
        } catch {
            return nil
        }
    }

    private func loadEnrolledFeaturePrint() -> VNFeaturePrintObservation? {
        guard let data = Keychain.getData(Self.featurePrintKey) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
    }

    private func finish(enrolledPrint: VNFeaturePrintObservation?) {
        guard !isFinishing else { return }
        isFinishing = true

        switch mode {
        case .enroll:
            guard let enrolledPrint else {
                isFinishing = false
                errorMessage = "Could not capture face feature print. Please try again."
                status = "Enrollment failed"
                return
            }
            do {
                let archived = try NSKeyedArchiver.archivedData(withRootObject: enrolledPrint, requiringSecureCoding: true)
                Keychain.setData(archived, for: Self.featurePrintKey)
                Keychain.set("1", for: Self.enrolledKey)
                enrolledFeaturePrint = enrolledPrint
                Settings.shared.faceUnlock = true
                errorMessage = nil
                status = "Enrolled. Only Vision features stored in Keychain."
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.cancel() }
            } catch {
                isFinishing = false
                errorMessage = "Failed to archive face profile: \(error.localizedDescription)"
                status = "Enrollment failed"
            }

        case .unlock:
            AppModel.shared.unlocked = true
            LockScreenController.shared.hide()
            if !Settings.shared.faceQuiet {
                IslandController.shared.open()
            }
            cancel()
        }
    }
}

private extension Keychain {
    private static let faceService = "com.needleapp.needle"

    static func setData(_ data: Data, for key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: faceService,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    static func getData(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: faceService,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return data
    }
}

struct FaceUnlockView: View {
    @ObservedObject var face: FaceUnlock
    var mode: FaceUnlock.Mode

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                CameraPreview(face: face)
                    .frame(width: 132, height: 132)
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .trim(from: 0, to: face.progress)
                            .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(-6)
                    }
                    .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 1))
                if face.progress > 0 {
                    Circle()
                        .fill(ringColor.opacity(0.12))
                        .frame(width: 132, height: 132)
                }
            }
            .padding(.top, 10)

            Text(face.status)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)

            if mode == .unlock && face.similarityScore > 0 {
                HStack(spacing: 6) {
                    Circle()
                        .fill(face.isMatched ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text("Match \(Int((face.similarityScore * 100).rounded()))%")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }

            if let err = face.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.red.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            Text(FaceUnlock.experimentalDisclaimer)
                .font(.system(size: 8.5))
                .foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button("Cancel") { FaceUnlock.shared.cancel() }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.65))
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 16)
        .frame(width: 280, height: 350)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
        )
    }

    private var ringColor: Color {
        if face.modeColorIsMatched { return .green }
        return .white
    }
}

private extension FaceUnlock {
    var modeColorIsMatched: Bool { isMatched }
}

struct CameraPreview: NSViewRepresentable {
    var face: FaceUnlock

    func makeNSView(context: Context) -> NSView {
        let view = LayerView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        face.attach(layer: nsView.layer)
    }

    final class LayerView: NSView {
        override func layout() {
            super.layout()
            FaceUnlock.shared.attach(layer: layer)
        }
    }
}
