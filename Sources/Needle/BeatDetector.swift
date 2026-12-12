import Accelerate
import CoreAudio
import CoreMedia
import Foundation

/// Real-time audio DSP analyzer powered by Accelerate (vDSP).
/// Computes normalized RMS amplitude, Bass (20–180 Hz), Mid, Treble,
/// spectral-flux beat pulses, and 24 logarithmic waveform bars.
final class BeatDetector: ObservableObject {
    static let shared = BeatDetector()

    @Published private(set) var amplitude: Double = 0
    @Published private(set) var bass: Double = 0
    @Published private(set) var mid: Double = 0
    @Published private(set) var treble: Double = 0
    @Published private(set) var beatPulse: Double = 0
    @Published private(set) var waveformBars: [Double] = Array(repeating: 0, count: 24)
    @Published private(set) var isLiveAudioActive: Bool = false
    @Published private(set) var statusMessage: String = "System audio inactive"

    // MARK: - DSP Configuration

    private let fftSize = 2048
    private let hopSize = 512
    private var halfFFT: Int { fftSize / 2 }
    private let log2n: vDSP_Length = 11 // 2^11 = 2048
    private let barCount = 24

    private let dspQueue = DispatchQueue(label: "com.needle.beatdetector.dsp", qos: .userInteractive)
    private var fftSetup: FFTSetup?

    private var ringBuffer: [Float]
    private var ringIndex = 0
    private var samplesSinceLastAnalysis = 0
    private var currentSampleRate: Double = 48000

    // Pre-allocated DSP scratch buffers (accessed strictly on dspQueue)
    private var orderedFrame: [Float]
    private var hannWindow: [Float]
    private var windowedFrame: [Float]
    private var realBuffer: [Float]
    private var imagBuffer: [Float]
    private var magnitudes: [Float]
    private var previousMagnitudes: [Float]
    private var fluxDiff: [Float]
    private var positiveFlux: [Float]
    private var monoScratch: [Float] = []

    // Smoothed state (accessed strictly on dspQueue)
    private var smoothedAmplitude: Double = 0
    private var smoothedBass: Double = 0
    private var smoothedMid: Double = 0
    private var smoothedTreble: Double = 0
    private var currentBeatPulse: Double = 0
    private var smoothedBars: [Double]

    // Spectral flux adaptive thresholding
    private var fluxHistory: [Float] = []
    private let fluxHistoryCapacity = 43
    private var lastBeatTime: CFAbsoluteTime = 0
    private var lastSampleTimestamp: CFAbsoluteTime = 0
    private var lastPublishTimestamp: CFAbsoluteTime = 0

    // Decay timer for when live stream delivers silence / pauses
    private var decayTimer: DispatchSourceTimer?
    private var captureActiveFlag = false

    private init() {
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        self.ringBuffer = [Float](repeating: 0, count: fftSize)
        self.orderedFrame = [Float](repeating: 0, count: fftSize)
        self.hannWindow = [Float](repeating: 0, count: fftSize)
        self.windowedFrame = [Float](repeating: 0, count: fftSize)
        self.realBuffer = [Float](repeating: 0, count: fftSize / 2)
        self.imagBuffer = [Float](repeating: 0, count: fftSize / 2)
        self.magnitudes = [Float](repeating: 0, count: fftSize / 2)
        self.previousMagnitudes = [Float](repeating: 0, count: fftSize / 2)
        self.fluxDiff = [Float](repeating: 0, count: fftSize / 2)
        self.positiveFlux = [Float](repeating: 0, count: fftSize / 2)
        self.smoothedBars = [Double](repeating: 0, count: barCount)

        vDSP_hann_window(&hannWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
    }

    deinit {
        decayTimer?.cancel()
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    // MARK: - Lifecycle State

    func setCaptureActive() {
        dspQueue.async { [weak self] in
            guard let self else { return }
            self.captureActiveFlag = true
            self.lastSampleTimestamp = CFAbsoluteTimeGetCurrent()
            self.startDecayTimerIfNeeded()
        }
        DispatchQueue.main.async {
            self.isLiveAudioActive = true
            self.statusMessage = "Live system audio active"
        }
    }

    func setCaptureInactive(status: String) {
        dspQueue.async { [weak self] in
            guard let self else { return }
            self.captureActiveFlag = false
            self.stopDecayTimer()
            self.resetDSPState()
        }
        DispatchQueue.main.async {
            self.isLiveAudioActive = false
            self.statusMessage = status
            self.amplitude = 0
            self.bass = 0
            self.mid = 0
            self.treble = 0
            self.beatPulse = 0
            self.waveformBars = Array(repeating: 0, count: self.barCount)
        }
    }

    // MARK: - Sample Buffer Ingestion

    /// Extracts mono Float32 PCM synchronously before returning so the caller can discard the CMSampleBuffer immediately.
    func processAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return
        }
        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM else { return }

        let numFrames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numFrames > 0 else { return }

        var bufferListSizeNeeded = 0
        let sizeStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &bufferListSizeNeeded,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard sizeStatus == noErr, bufferListSizeNeeded > 0 else { return }

        let rawBufferList = UnsafeMutableRawPointer.allocate(
            byteCount: bufferListSizeNeeded,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawBufferList.deallocate() }

        let ablPtr = rawBufferList.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: bufferListSizeNeeded,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        defer { blockBuffer = nil }
        guard status == noErr else { return }

        let monoSamples = extractMonoFloatSamples(
            bufferList: UnsafeMutableAudioBufferListPointer(ablPtr),
            asbd: asbd,
            frameCount: numFrames
        )
        guard !monoSamples.isEmpty else { return }

        let sampleRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 48000
        dspQueue.async { [weak self] in
            self?.ingestMonoSamples(monoSamples, sampleRate: sampleRate)
        }
    }

    /// Public entry point for feeding raw mono Float32 samples (useful for testing or offline verification).
    func processPCMFrames(_ samples: [Float], sampleRate: Double = 48000) {
        guard !samples.isEmpty else { return }
        dspQueue.async { [weak self] in
            guard let self else { return }
            self.captureActiveFlag = true
            self.ingestMonoSamples(samples, sampleRate: sampleRate)
        }
    }

    private func extractMonoFloatSamples(
        bufferList: UnsafeMutableAudioBufferListPointer,
        asbd: AudioStreamBasicDescription,
        frameCount: Int
    ) -> [Float] {
        guard !bufferList.isEmpty, frameCount > 0 else { return [] }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let bits = asbd.mBitsPerChannel
        let channels = max(Int(asbd.mChannelsPerFrame), 1)
        var mono = [Float](repeating: 0, count: frameCount)

        if isFloat && bits == 32 {
            if bufferList.count > 1 {
                // Non-interleaved float buffers: average across channels
                let invChannels = 1.0 / Float(bufferList.count)
                for buf in bufferList {
                    guard let data = buf.mData else { continue }
                    let count = min(frameCount, Int(buf.mDataByteSize) / MemoryLayout<Float>.size)
                    let ptr = data.assumingMemoryBound(to: Float.self)
                    vDSP_vadd(mono, 1, ptr, 1, &mono, 1, vDSP_Length(count))
                }
                var scale = invChannels
                vDSP_vsmul(mono, 1, &scale, &mono, 1, vDSP_Length(frameCount))
                return mono
            } else if let data = bufferList[0].mData {
                let totalFloats = Int(bufferList[0].mDataByteSize) / MemoryLayout<Float>.size
                let ptr = data.assumingMemoryBound(to: Float.self)
                let framesAvailable = min(frameCount, totalFloats / channels)
                if channels == 1 {
                    mono.withUnsafeMutableBufferPointer { dst in
                        dst.baseAddress?.update(from: ptr, count: framesAvailable)
                    }
                    return mono
                } else {
                    let invChannels = 1.0 / Float(channels)
                    for i in 0..<framesAvailable {
                        var sum: Float = 0
                        let base = i * channels
                        for ch in 0..<channels {
                            sum += ptr[base + ch]
                        }
                        mono[i] = sum * invChannels
                    }
                    return mono
                }
            }
        } else if !isFloat && bits == 16 {
            if let data = bufferList[0].mData {
                let ptr = data.assumingMemoryBound(to: Int16.self)
                let totalInts = Int(bufferList[0].mDataByteSize) / MemoryLayout<Int16>.size
                let framesAvailable = min(frameCount, totalInts / channels)
                let scale: Float = 1.0 / 32768.0
                if channels == 1 {
                    vDSP_vflt16(ptr, 1, &mono, 1, vDSP_Length(framesAvailable))
                    var s = scale
                    vDSP_vsmul(mono, 1, &s, &mono, 1, vDSP_Length(framesAvailable))
                } else {
                    let inv = scale / Float(channels)
                    for i in 0..<framesAvailable {
                        var sum: Float = 0
                        let base = i * channels
                        for ch in 0..<channels {
                            sum += Float(ptr[base + ch])
                        }
                        mono[i] = sum * inv
                    }
                }
                return mono
            }
        } else if !isFloat && bits == 32 {
            if let data = bufferList[0].mData {
                let ptr = data.assumingMemoryBound(to: Int32.self)
                let totalInts = Int(bufferList[0].mDataByteSize) / MemoryLayout<Int32>.size
                let framesAvailable = min(frameCount, totalInts / channels)
                let scale: Float = 1.0 / 2147483648.0
                if channels == 1 {
                    vDSP_vflt32(ptr, 1, &mono, 1, vDSP_Length(framesAvailable))
                    var s = scale
                    vDSP_vsmul(mono, 1, &s, &mono, 1, vDSP_Length(framesAvailable))
                } else {
                    let inv = scale / Float(channels)
                    for i in 0..<framesAvailable {
                        var sum: Float = 0
                        let base = i * channels
                        for ch in 0..<channels {
                            sum += Float(ptr[base + ch])
                        }
                        mono[i] = sum * inv
                    }
                }
                return mono
            }
        }

        return []
    }

    // MARK: - Accelerate vDSP Analysis

    private func ingestMonoSamples(_ samples: [Float], sampleRate: Double) {
        currentSampleRate = sampleRate
        lastSampleTimestamp = CFAbsoluteTimeGetCurrent()

        for sample in samples {
            ringBuffer[ringIndex] = sample
            ringIndex = (ringIndex + 1) % fftSize
            samplesSinceLastAnalysis += 1

            if samplesSinceLastAnalysis >= hopSize {
                samplesSinceLastAnalysis = 0
                analyzeCurrentWindow()
            }
        }
    }

    private func analyzeCurrentWindow() {
        guard let fftSetup else { return }

        // Copy ringBuffer into contiguous orderedFrame [oldest ... newest]
        let tailCount = fftSize - ringIndex
        ringBuffer.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            orderedFrame.withUnsafeMutableBufferPointer { dst in
                guard let dstBase = dst.baseAddress else { return }
                dstBase.update(from: base.advanced(by: ringIndex), count: tailCount)
                if ringIndex > 0 {
                    dstBase.advanced(by: tailCount).update(from: base, count: ringIndex)
                }
            }
        }

        // 1. RMS Amplitude via vDSP
        var rms: Float = 0
        vDSP_rmsqv(orderedFrame, 1, &rms, vDSP_Length(fftSize))
        let rawAmplitude = normalizeDB(rms, floorDB: -58.0, ceilingDB: -6.0)

        // 2. Apply Hann window
        vDSP_vmul(orderedFrame, 1, hannWindow, 1, &windowedFrame, 1, vDSP_Length(fftSize))

        // 3. Real-to-complex forward FFT
        realBuffer.withUnsafeMutableBufferPointer { realPtr in
            imagBuffer.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                windowedFrame.withUnsafeBufferPointer { winPtr in
                    winPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfFFT) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfFFT))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(halfFFT))
            }
        }

        // Scale FFT magnitudes by 1 / N
        var scale = 1.0 / Float(fftSize)
        vDSP_vsmul(magnitudes, 1, &scale, &magnitudes, 1, vDSP_Length(halfFFT))
        magnitudes[0] = 0 // Discard DC offset

        // 4. Band Energies (Bass 20–180 Hz, Mid 180–2000 Hz, Treble 2000–16000 Hz)
        let hzPerBin = Float(currentSampleRate) / Float(fftSize)
        let rawBass = bandEnergy(lowHz: 20, highHz: 180, hzPerBin: hzPerBin, floorDB: -54, ceilingDB: -10)
        let rawMid = bandEnergy(lowHz: 180, highHz: 2000, hzPerBin: hzPerBin, floorDB: -56, ceilingDB: -12)
        let rawTreble = bandEnergy(lowHz: 2000, highHz: 16000, hzPerBin: hzPerBin, floorDB: -60, ceilingDB: -16)

        // 5. Spectral-Flux Beat Detection (weighted in 20–500 Hz)
        let beatLowBin = max(1, Int(floor(20.0 / hzPerBin)))
        let beatHighBin = min(halfFFT - 1, Int(ceil(500.0 / hzPerBin)))
        let beatBinCount = max(1, beatHighBin - beatLowBin + 1)

        var fluxSum: Float = 0
        magnitudes.withUnsafeBufferPointer { magPtr in
            previousMagnitudes.withUnsafeBufferPointer { prevPtr in
                fluxDiff.withUnsafeMutableBufferPointer { diffPtr in
                    positiveFlux.withUnsafeMutableBufferPointer { posPtr in
                        let len = vDSP_Length(beatBinCount)
                        // diff = current - previous (vDSP_vsub computes B - A)
                        vDSP_vsub(
                            prevPtr.baseAddress!.advanced(by: beatLowBin), 1,
                            magPtr.baseAddress!.advanced(by: beatLowBin), 1,
                            diffPtr.baseAddress!, 1,
                            len
                        )
                        var zero: Float = 0
                        vDSP_vthres(diffPtr.baseAddress!, 1, &zero, posPtr.baseAddress!, 1, len)
                        vDSP_sve(posPtr.baseAddress!, 1, &fluxSum, len)
                    }
                }
            }
        }

        previousMagnitudes = magnitudes

        fluxHistory.append(fluxSum)
        if fluxHistory.count > fluxHistoryCapacity {
            fluxHistory.removeFirst()
        }

        var meanFlux: Float = 0
        var stdFlux: Float = 0
        if !fluxHistory.isEmpty {
            vDSP_meanv(fluxHistory, 1, &meanFlux, vDSP_Length(fluxHistory.count))
            var centered = [Float](repeating: 0, count: fluxHistory.count)
            var negMean = -meanFlux
            vDSP_vsadd(fluxHistory, 1, &negMean, &centered, 1, vDSP_Length(fluxHistory.count))
            var sumSq: Float = 0
            vDSP_svesq(centered, 1, &sumSq, vDSP_Length(fluxHistory.count))
            stdFlux = sqrt(sumSq / Float(fluxHistory.count))
        }

        let adaptiveThreshold = meanFlux + 1.55 * stdFlux + 0.015
        let now = CFAbsoluteTimeGetCurrent()
        let speedMultiplier = BeatGlowConfig.speed
        let minCooldown = 0.13 / max(speedMultiplier, 0.5)

        if fluxSum > adaptiveThreshold && rawBass > 0.08 && (now - lastBeatTime) >= minCooldown {
            let excess = min(Double((fluxSum - adaptiveThreshold) / max(adaptiveThreshold, 0.02)), 1.0)
            currentBeatPulse = max(currentBeatPulse, 0.72 + 0.28 * excess)
            lastBeatTime = now
        } else {
            let decay = pow(0.86, speedMultiplier)
            currentBeatPulse = max(0, currentBeatPulse * decay)
        }

        // Smooth amplitude & frequency bands (fast attack, smooth release)
        smoothedAmplitude = smooth(current: smoothedAmplitude, target: rawAmplitude, attack: 0.55, release: 0.22)
        smoothedBass = smooth(current: smoothedBass, target: rawBass, attack: 0.62, release: 0.24)
        smoothedMid = smooth(current: smoothedMid, target: rawMid, attack: 0.52, release: 0.22)
        smoothedTreble = smooth(current: smoothedTreble, target: rawTreble, attack: 0.50, release: 0.20)

        // 6. 24 Logarithmically-Spaced Waveform Bars (30 Hz – 14,000 Hz)
        let minLogFreq: Float = log10(30.0)
        let maxLogFreq: Float = log10(14000.0)
        for i in 0..<barCount {
            let f0 = pow(10, minLogFreq + (maxLogFreq - minLogFreq) * Float(i) / Float(barCount))
            let f1 = pow(10, minLogFreq + (maxLogFreq - minLogFreq) * Float(i + 1) / Float(barCount))
            let target = bandEnergy(lowHz: f0, highHz: f1, hzPerBin: hzPerBin, floorDB: -58, ceilingDB: -10)
            smoothedBars[i] = smooth(current: smoothedBars[i], target: target, attack: 0.64, release: 0.28)
        }

        publishSnapshotIfNeeded(now: now)
    }

    private func bandEnergy(lowHz: Float, highHz: Float, hzPerBin: Float, floorDB: Float, ceilingDB: Float) -> Double {
        let lowBin = max(1, Int(floor(lowHz / hzPerBin)))
        let highBin = min(halfFFT - 1, max(lowBin, Int(ceil(highHz / hzPerBin))))
        let count = highBin - lowBin + 1
        guard count > 0 else { return 0 }

        var rmsMag: Float = 0
        magnitudes.withUnsafeBufferPointer { ptr in
            let slicePtr = ptr.baseAddress!.advanced(by: lowBin)
            vDSP_rmsqv(slicePtr, 1, &rmsMag, vDSP_Length(count))
        }
        return normalizeDB(rmsMag, floorDB: floorDB, ceilingDB: ceilingDB)
    }

    private func normalizeDB(_ linear: Float, floorDB: Float, ceilingDB: Float) -> Double {
        guard linear > 1e-7 else { return 0 }
        let db = 20.0 * log10(linear)
        let norm = (db - floorDB) / max(ceilingDB - floorDB, 1.0)
        return min(max(Double(norm), 0), 1)
    }

    private func smooth(current: Double, target: Double, attack: Double, release: Double) -> Double {
        let coeff = target >= current ? attack : release
        let next = current + (target - current) * coeff
        return next < 0.002 ? 0 : min(next, 1)
    }

    private func publishSnapshotIfNeeded(now: CFAbsoluteTime) {
        // Cap UI updates around ~40 Hz (25 ms) to stay smooth and energy-efficient on Apple Silicon.
        guard (now - lastPublishTimestamp) >= (1.0 / 40.0) else { return }
        lastPublishTimestamp = now

        let amp = smoothedAmplitude
        let b = smoothedBass
        let m = smoothedMid
        let t = smoothedTreble
        let pulse = currentBeatPulse
        let bars = smoothedBars
        let active = captureActiveFlag

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let changed = abs(self.amplitude - amp) > 0.004
                || abs(self.bass - b) > 0.004
                || abs(self.beatPulse - pulse) > 0.004
                || (active && !self.isLiveAudioActive)
            guard changed else { return }

            self.amplitude = amp
            self.bass = b
            self.mid = m
            self.treble = t
            self.beatPulse = pulse
            self.waveformBars = bars
            if active && !self.isLiveAudioActive {
                self.isLiveAudioActive = true
                self.statusMessage = "Live system audio active"
            }
            let s = Settings.shared
            if s.lyricStyle == 11 || (s.liveWallpaperEnabled && s.liveWallpaperBeatSync) {
                NotificationCenter.default.post(
                    name: Notification.Name("needleAudioSpectrumUpdate"),
                    object: nil,
                    userInfo: [
                        "amplitude": amp,
                        "bass": b,
                        "mid": m,
                        "treble": t,
                        "beatPulse": pulse,
                        "waveformBars": bars,
                        "bars": bars,
                        "isLiveAudioActive": self.isLiveAudioActive
                    ]
                )
            }
        }
    }

    // MARK: - Idle Decay & Reset

    private func startDecayTimerIfNeeded() {
        guard decayTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: dspQueue)
        timer.schedule(deadline: .now() + 0.05, repeating: 1.0 / 30.0)
        timer.setEventHandler { [weak self] in
            guard let self, self.captureActiveFlag else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard (now - self.lastSampleTimestamp) > 0.14 else { return }

            self.smoothedAmplitude *= 0.80
            self.smoothedBass *= 0.80
            self.smoothedMid *= 0.80
            self.smoothedTreble *= 0.80
            self.currentBeatPulse *= 0.78
            for i in 0..<self.barCount {
                self.smoothedBars[i] *= 0.80
            }
            if self.smoothedAmplitude < 0.003 { self.smoothedAmplitude = 0 }
            if self.smoothedBass < 0.003 { self.smoothedBass = 0 }
            if self.smoothedMid < 0.003 { self.smoothedMid = 0 }
            if self.smoothedTreble < 0.003 { self.smoothedTreble = 0 }
            if self.currentBeatPulse < 0.003 { self.currentBeatPulse = 0 }
            for i in 0..<self.barCount where self.smoothedBars[i] < 0.003 {
                self.smoothedBars[i] = 0
            }
            self.publishSnapshotIfNeeded(now: now)
        }
        timer.resume()
        decayTimer = timer
    }

    private func stopDecayTimer() {
        decayTimer?.cancel()
        decayTimer = nil
    }

    private func resetDSPState() {
        ringBuffer = [Float](repeating: 0, count: fftSize)
        ringIndex = 0
        samplesSinceLastAnalysis = 0
        previousMagnitudes = [Float](repeating: 0, count: halfFFT)
        fluxHistory.removeAll(keepingCapacity: true)
        smoothedAmplitude = 0
        smoothedBass = 0
        smoothedMid = 0
        smoothedTreble = 0
        currentBeatPulse = 0
        smoothedBars = [Double](repeating: 0, count: barCount)
    }
}
