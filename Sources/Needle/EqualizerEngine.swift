import Combine
import Foundation

struct EQBandSpec: Equatable {
    let index: Int
    let name: String
    let frequency: Float
}

/// Visual/profile 5-band Equalizer state matching Needle 2's Sound tab:
/// Sub (60 Hz), Low (230 Hz), Mid (910 Hz), Presence (3.6 kHz), Air (12 kHz).
/// Intentionally non-destructive: does not alter macOS system audio routing or hardware settings.
final class EqualizerEngine {
    static let shared = EqualizerEngine()

    static let bandSpecs: [EQBandSpec] = [
        EQBandSpec(index: 0, name: "Sub",      frequency: 60),
        EQBandSpec(index: 1, name: "Low",      frequency: 230),
        EQBandSpec(index: 2, name: "Mid",      frequency: 910),
        EQBandSpec(index: 3, name: "Presence", frequency: 3600),
        EQBandSpec(index: 4, name: "Air",      frequency: 12000)
    ]

    private var bag = Set<AnyCancellable>()
    private(set) var appliedGains: [Float] = [0, 0, 0, 0, 0]
    private(set) var isBypassed: Bool = true
    let modifiesSystemAudio: Bool = false

    func start() {
        let s = Settings.shared
        apply(enabled: s.eqEnabled, bands: s.eqBands)

        s.$eqEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                self?.apply(enabled: enabled, bands: Settings.shared.eqBands)
            }
            .store(in: &bag)

        s.$eqBands
            .receive(on: RunLoop.main)
            .sink { [weak self] bands in
                self?.apply(enabled: Settings.shared.eqEnabled, bands: bands)
            }
            .store(in: &bag)
    }

    func apply(enabled: Bool, bands: [Double]) {
        isBypassed = !enabled
        appliedGains = (0..<Self.bandSpecs.count).map { i -> Float in
            let v = bands.indices.contains(i) ? bands[i] : 0
            return Float(min(max(v, -12.0), 12.0))
        }
    }
}
