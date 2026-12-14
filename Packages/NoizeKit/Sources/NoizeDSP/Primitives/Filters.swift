import Foundation

// Owner: noize-dsp. Algorithms: docs/04-DSP-NEN-TANG.md, section "Bộ lọc".
// Coefficients are computed in Double and stored as Float. Feedback state gets +1e-20 against denormals.

/// One-pole lowpass or highpass (6 dB/octave). Default after `init()`: pass-through.
public struct OnePole {
    private var a: Float = 0
    private var y: Float = 0
    private var highpass = false

    public init() {}

    public mutating func setLowpass(cutoffHz: Float, sampleRate: Double) {
        a = OnePole.coefficient(cutoffHz, sampleRate)
        highpass = false
    }

    public mutating func setHighpass(cutoffHz: Float, sampleRate: Double) {
        a = OnePole.coefficient(cutoffHz, sampleRate)
        highpass = true
    }

    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        y = (1 - a) * x + a * y + 1e-20
        return highpass ? x - y : y
    }

    /// Clears the filter state.
    public mutating func reset() {
        y = 0
    }

    @inline(__always)
    private static func coefficient(_ cutoffHz: Float, _ sampleRate: Double) -> Float {
        let fs = max(sampleRate, 1)
        let fc = min(max(Double(cutoffHz), 0), 0.5 * fs)
        return Float(exp(-2 * Double.pi * fc / fs))
    }
}

/// Biquad from the RBJ Audio EQ Cookbook, Direct Form II transposed.
/// `set…` only recomputes coefficients (no smoothing, state kept); `reset()` clears the state.
/// Call `set…` at most every 32 samples while a parameter moves.
public struct Biquad {
    private var b0: Float = 1
    private var b1: Float = 0
    private var b2: Float = 0
    private var a1: Float = 0
    private var a2: Float = 0
    private var z1: Float = 0
    private var z2: Float = 0

    public init() {}

    public mutating func setLowpass(_ hz: Float, q: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, q, 0, sampleRate)
        assign(b0: (1 - p.c) / 2, b1: 1 - p.c, b2: (1 - p.c) / 2,
               a0: 1 + p.alpha, a1: -2 * p.c, a2: 1 - p.alpha)
    }

    public mutating func setHighpass(_ hz: Float, q: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, q, 0, sampleRate)
        assign(b0: (1 + p.c) / 2, b1: -(1 + p.c), b2: (1 + p.c) / 2,
               a0: 1 + p.alpha, a1: -2 * p.c, a2: 1 - p.alpha)
    }

    /// Bandpass with 0 dB peak gain.
    public mutating func setBandpass(_ hz: Float, q: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, q, 0, sampleRate)
        assign(b0: p.alpha, b1: 0, b2: -p.alpha,
               a0: 1 + p.alpha, a1: -2 * p.c, a2: 1 - p.alpha)
    }

    public mutating func setNotch(_ hz: Float, q: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, q, 0, sampleRate)
        assign(b0: 1, b1: -2 * p.c, b2: 1,
               a0: 1 + p.alpha, a1: -2 * p.c, a2: 1 - p.alpha)
    }

    public mutating func setPeak(_ hz: Float, q: Float, gainDb: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, q, gainDb, sampleRate)
        assign(b0: 1 + p.alpha * p.A, b1: -2 * p.c, b2: 1 - p.alpha * p.A,
               a0: 1 + p.alpha / p.A, a1: -2 * p.c, a2: 1 - p.alpha / p.A)
    }

    /// Low shelf with slope S = 1.
    public mutating func setLowShelf(_ hz: Float, gainDb: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, 0.707_106_78, gainDb, sampleRate)
        let A = p.A, c = p.c
        let k = 2 * A.squareRoot() * p.beta
        assign(b0: A * ((A + 1) - (A - 1) * c + k),
               b1: 2 * A * ((A - 1) - (A + 1) * c),
               b2: A * ((A + 1) - (A - 1) * c - k),
               a0: (A + 1) + (A - 1) * c + k,
               a1: -2 * ((A - 1) + (A + 1) * c),
               a2: (A + 1) + (A - 1) * c - k)
    }

    /// High shelf with slope S = 1.
    public mutating func setHighShelf(_ hz: Float, gainDb: Float, sampleRate: Double) {
        let p = Biquad.prepare(hz, 0.707_106_78, gainDb, sampleRate)
        let A = p.A, c = p.c
        let k = 2 * A.squareRoot() * p.beta
        assign(b0: A * ((A + 1) + (A - 1) * c + k),
               b1: -2 * A * ((A - 1) + (A + 1) * c),
               b2: A * ((A + 1) + (A - 1) * c - k),
               a0: (A + 1) - (A - 1) * c + k,
               a1: 2 * ((A - 1) - (A + 1) * c),
               a2: (A + 1) - (A - 1) * c - k)
    }

    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2 + 1e-20
        z2 = b2 * x - a2 * y
        // Runaway guard: DF2T can diverge if coefficients jump every sample (misuse) or the input is NaN.
        // Never triggers in normal use; keeps Inf/NaN out of the graph.
        if !(abs(z1) < 1e6) {
            z1 = 0
            z2 = 0
        }
        return y
    }

    public mutating func reset() {
        z1 = 0
        z2 = 0
    }

    /// Copies coefficients (not state) from another biquad. Used by LayerChain to share one design between channels.
    @inline(__always)
    mutating func copyCoefficients(from other: Biquad) {
        b0 = other.b0
        b1 = other.b1
        b2 = other.b2
        a1 = other.a1
        a2 = other.a2
    }

    // MARK: Design helpers

    private struct Prepared {
        var c: Double
        var alpha: Double
        var beta: Double
        var A: Double
    }

    @inline(__always)
    private static func prepare(_ hz: Float, _ q: Float, _ gainDb: Float, _ sampleRate: Double) -> Prepared {
        let fs = max(sampleRate, 1)
        let f0 = min(max(Double(hz), 10), 0.49 * fs)
        let qd = max(Double(q), 1e-3)
        let w0 = 2 * Double.pi * f0 / fs
        let s = sin(w0)
        return Prepared(c: cos(w0), alpha: s / (2 * qd), beta: s / 2.0.squareRoot(),
                        A: pow(10, Double(gainDb) / 40))
    }

    @inline(__always)
    private mutating func assign(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
        let inv = 1 / a0
        self.b0 = Float(b0 * inv)
        self.b1 = Float(b1 * inv)
        self.b2 = Float(b2 * inv)
        self.a1 = Float(a1 * inv)
        self.a2 = Float(a2 * inv)
    }
}

/// State-variable filter (Andrew Simper / Cytomic, trapezoidal). Safe to modulate every sample.
public struct SVF {
    private var k: Float = 1.414_213_6
    private var a1: Float = 0
    private var a2: Float = 0
    private var a3: Float = 0
    private var ic1: Float = 0
    private var ic2: Float = 0

    public init() {}

    /// Cutoff is clamped to [10 Hz, 0.49 · sampleRate]; Q to at least 0.01.
    public mutating func set(cutoffHz: Float, q: Float, sampleRate: Double) {
        let fs = max(sampleRate, 1)
        let fc = min(max(Double(cutoffHz), 10), 0.49 * fs)
        let g = tan(Double.pi * fc / fs)
        let kd = 1 / max(Double(q), 0.01)
        let d1 = 1 / (1 + g * (g + kd))
        let d2 = g * d1
        k = Float(kd)
        a1 = Float(d1)
        a2 = Float(d2)
        a3 = Float(g * d2)
    }

    @inline(__always)
    public mutating func process(_ x: Float) -> (lp: Float, bp: Float, hp: Float) {
        let v3 = x - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1 + 1e-20
        ic2 = 2 * v2 - ic2 + 1e-20
        return (v2, v1, x - k * v1 - v2)
    }

    /// Clears the filter state.
    public mutating func reset() {
        ic1 = 0
        ic2 = 0
    }
}

/// DC blocker, corner 10 Hz: `y = x − x1 + R · y1`. `init()` assumes 48 kHz.
public struct DCBlocker {
    private let r: Float
    private var x1: Float = 0
    private var y1: Float = 0

    public init() {
        self.init(sampleRate: 48_000)
    }

    /// DC blocker with the 10 Hz corner computed for `sampleRate`.
    public init(sampleRate: Double) {
        r = Float(exp(-2 * Double.pi * 10 / max(sampleRate, 1)))
    }

    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        let y = x - x1 + r * y1 + 1e-20
        x1 = x
        y1 = y
        return y
    }

    /// Clears the filter state.
    public mutating func reset() {
        x1 = 0
        y1 = 0
    }
}
