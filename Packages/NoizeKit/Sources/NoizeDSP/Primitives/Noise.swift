import Foundation

// Owner: noize-dsp. Algorithms: docs/04-DSP-NEN-TANG.md, section "Tiếng ồn".
// Every noise outputs about −20 dBFS RMS (0.1). Normalisation constants are checked by PrimitivesTests (60 s, ±0.3 dB).

/// White noise, uniform distribution, RMS ≈ 0.1 (−20 dBFS), peak 0.173.
public struct WhiteNoise {
    /// 0.1 × √3: a uniform variable on [−1, 1) has RMS 1/√3.
    static let gain: Float = 0.173_205_08

    private var rng: Rng

    public init(seed: UInt64) {
        rng = Rng(seed: seed)
    }

    @inline(__always)
    public mutating func next() -> Float {
        rng.bipolar() * WhiteNoise.gain
    }
}

/// Pink noise (−3 dB/octave), Paul Kellet's refined filter, RMS ≈ 0.1 (−20 dBFS), typical peak 0.47.
public struct PinkNoise {
    /// Measured by 60 s simulation at 48 kHz (docs/04-DSP); PrimitivesTests re-checks RMS −20 ± 0.3 dBFS.
    static let gain: Float = 0.056_96

    private var rng: Rng
    private var b0: Float = 0
    private var b1: Float = 0
    private var b2: Float = 0
    private var b3: Float = 0
    private var b4: Float = 0
    private var b5: Float = 0
    private var b6: Float = 0

    public init(seed: UInt64) {
        rng = Rng(seed: seed)
    }

    @inline(__always)
    public mutating func next() -> Float {
        let w = rng.bipolar()
        b0 = 0.998_86 * b0 + w * 0.055_517_9 + 1e-20
        b1 = 0.993_32 * b1 + w * 0.075_075_9
        b2 = 0.969_00 * b2 + w * 0.153_852_0
        b3 = 0.866_50 * b3 + w * 0.310_485_6
        b4 = 0.550_00 * b4 + w * 0.532_952_2
        b5 = -0.761_6 * b5 - w * 0.016_898_0
        let pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.536_2
        b6 = w * 0.115_926
        return pink * PinkNoise.gain
    }
}

/// Brown noise (−6 dB/octave above 20 Hz), leaky integrator of white noise, RMS ≈ 0.1 (−20 dBFS), typical peak 0.42.
public struct BrownNoise {
    private var rng: Rng
    private let a: Float
    private let inputGain: Float   // (1 − a) · G
    private var y: Float = 0

    /// Leak corner frequency in Hz.
    static let cornerHz = 20.0

    public init(seed: UInt64) {
        self.init(seed: seed, sampleRate: 48_000)
    }

    /// Same as `init(seed:)` with the leak corner computed for `sampleRate` (the plain init assumes 48 kHz).
    public init(seed: UInt64, sampleRate: Double) {
        rng = Rng(seed: seed)
        let ad = exp(-2 * Double.pi * BrownNoise.cornerHz / max(sampleRate, 1))
        // G = 0.1 / ((1/√3) · √((1 − a)/(1 + a))) makes the stationary RMS exactly 0.1.
        let g = 0.1 / ((1 / 3.0.squareRoot()) * ((1 - ad) / (1 + ad)).squareRoot())
        a = Float(ad)
        inputGain = Float((1 - ad) * g)
    }

    @inline(__always)
    public mutating func next() -> Float {
        let w = rng.bipolar()
        y = a * y + inputGain * w + 1e-20
        return y
    }
}

/// Velvet noise: one ±1 impulse per cell of `sampleRate / density` samples, at a random position with a random sign.
/// Impulse amplitude `0.1 · √(sampleRate / density)` keeps RMS ≈ 0.1. Draws exactly one random number per sample.
public struct VelvetNoise {
    private var rng: Rng
    private let sampleRate: Double
    private var cellLength: Double        // samples per cell for the next cell
    private var amplitude: Float          // amplitude for the next cell
    private var fraction: Double = 0      // fractional carry of cell boundaries
    private var remaining = 0             // samples left in the current cell
    private var impulseAt = -1            // countdown index of the impulse inside the current cell
    private var impulseValue: Float = 0

    public init(seed: UInt64, density: Float, sampleRate: Double) {
        rng = Rng(seed: seed)
        self.sampleRate = max(sampleRate, 1)
        cellLength = 1
        amplitude = 0
        setDensity(density)
    }

    /// Impulses per second; takes effect from the next cell. Clamped to [0.1, sampleRate].
    public mutating func setDensity(_ density: Float) {
        let d = min(max(Double(density), 0.1), sampleRate)
        cellLength = sampleRate / d
        amplitude = Float(0.1 * cellLength.squareRoot())
    }

    @inline(__always)
    public mutating func next() -> Float {
        let r = rng.next()
        if remaining == 0 {
            fraction += cellLength
            var length = Int(fraction)
            if length < 1 { length = 1 }
            fraction -= Double(length)
            remaining = length
            impulseAt = Int(Rng.unitHigh(r) * Float(length))
            if impulseAt >= length { impulseAt = length - 1 }
            impulseValue = (r & 1) == 0 ? amplitude : -amplitude
        }
        let out: Float = impulseAt == 0 ? impulseValue : 0
        impulseAt -= 1
        remaining -= 1
        return out
    }
}
