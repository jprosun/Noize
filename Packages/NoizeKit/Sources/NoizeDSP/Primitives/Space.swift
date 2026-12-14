import Foundation

// Owner: noize-dsp. Algorithms: docs/04-DSP-NEN-TANG.md, section "Không gian".

/// Delay line with linear interpolation. Capacity is rounded up to a power of two.
public final class DelayLine {
    private let buffer: UnsafeMutablePointer<Float>
    private let size: Int
    private let mask: Int
    private var writeIndex = 0

    public init(maxSamples: Int) {
        var n = 4
        while n < maxSamples + 2 { n <<= 1 }
        size = n
        mask = n - 1
        buffer = UnsafeMutablePointer<Float>.allocate(capacity: n)
        buffer.initialize(repeating: 0, count: n)
    }

    deinit {
        buffer.deallocate()
    }

    @inline(__always)
    public func write(_ x: Float) {
        buffer[writeIndex & mask] = x
        writeIndex += 1
    }

    /// Reads `delaySamples` behind the most recent write (0 = last written sample), linear interpolation.
    /// The delay is clamped to [0, capacity − 2].
    @inline(__always)
    public func read(delaySamples: Float) -> Float {
        let d = min(max(delaySamples, 0), Float(size - 2))
        let whole = Int(d)
        let fraction = d - Float(whole)
        let newer = buffer[(writeIndex - 1 - whole) & mask]
        let older = buffer[(writeIndex - 2 - whole) & mask]
        return newer + (older - newer) * fraction
    }

    /// Clears the line (for `SoundGenerator.reset()`).
    public func reset() {
        buffer.update(repeating: 0, count: size)
        writeIndex = 0
    }
}

/// Feedback delay network reverb: 8 delay lines, Householder matrix, one-pole damping in the loop.
/// `size` only applies before the first `process` (or after `reset()`); while running only decay,
/// damping and mix change, because changing lengths would bend the pitch.
public final class FDNReverb {
    /// Base lengths at 48 kHz (31–74 ms). Copied into `base` in init: never read static arrays on the render thread.
    private static let baseLengths: [Double] = [1499, 1801, 2111, 2393, 2689, 2953, 3251, 3559]
    /// Wet normalisation: with white noise and decayS = 2, wet RMS is within ±3 dB of dry RMS (PrimitivesTests).
    /// The damping loss is compensated (see `set`), so damping changes colour, not level.
    static let wetNormalization: Double = 1.0

    private let sampleRate: Double
    private let storage: UnsafeMutablePointer<Float>
    private let offsets: UnsafeMutablePointer<Int>
    private let capacities: UnsafeMutablePointer<Int>
    private let lengths: UnsafeMutablePointer<Int>
    private let indices: UnsafeMutablePointer<Int>
    private let feedback: UnsafeMutablePointer<Float>
    private let damp: UnsafeMutablePointer<Float>
    private let base: UnsafeMutablePointer<Double>
    private let signs: UnsafeMutablePointer<Float>
    private let totalCapacity: Int
    private var dampCoefficient: Float = 0
    private var dryGain: Float = 1
    private var wetGain: Float = 0
    private var size: Float = -1
    private var decayS: Float = 1.5
    private var hasProcessed = false

    /// `seed` jitters each line length by up to ±1 % so two reverbs with different seeds do not ring alike.
    public init(sampleRate: Double, seed: UInt64) {
        self.sampleRate = max(sampleRate, 1)
        offsets = .allocate(capacity: 8)
        capacities = .allocate(capacity: 8)
        lengths = .allocate(capacity: 8)
        indices = .allocate(capacity: 8)
        feedback = .allocate(capacity: 8)
        damp = .allocate(capacity: 8)
        base = .allocate(capacity: 8)
        signs = .allocate(capacity: 8)
        var rng = Rng(seed: seed)
        var total = 0
        for i in 0..<8 {
            base[i] = FDNReverb.baseLengths[i] * (1 + 0.01 * Double(rng.bipolar()))
            let maxLength = Int((base[i] * self.sampleRate / 48_000).rounded(.up)) + 64
            offsets[i] = total
            capacities[i] = maxLength
            total += maxLength
            lengths[i] = 1
            indices[i] = 0
            feedback[i] = 0
            damp[i] = 0
            signs[i] = i % 2 == 0 ? 1 : -1
        }
        totalCapacity = total
        storage = .allocate(capacity: total)
        storage.initialize(repeating: 0, count: total)
        set(size: 0.5, decayS: 1.5, damping: 0.5, mix: 0.25)
    }

    deinit {
        storage.deallocate()
        offsets.deallocate()
        capacities.deallocate()
        lengths.deallocate()
        indices.deallocate()
        feedback.deallocate()
        damp.deallocate()
        base.deallocate()
        signs.deallocate()
    }

    /// size, damping, mix: 0…1; decayS: T60 in seconds. Real-time safe (no allocation).
    public func set(size: Float, decayS: Float, damping: Float, mix: Float) {
        let newSize = min(max(size, 0), 1)
        if !hasProcessed && newSize != self.size {
            self.size = newSize
            let scale = (0.35 + 0.65 * Double(newSize)) * sampleRate / 48_000
            for i in 0..<8 {
                let target = Int((base[i] * scale).rounded())
                lengths[i] = min(max(FDNReverb.nearestPrime(target), 2), capacities[i])
                indices[i] = 0
            }
            storage.update(repeating: 0, count: totalCapacity)
            for i in 0..<8 { damp[i] = 0 }
        }
        self.decayS = max(decayS, 0.01)
        let t60 = Double(self.decayS)
        for i in 0..<8 {
            feedback[i] = Float(pow(10, -3 * Double(lengths[i]) / (t60 * sampleRate)))
        }
        let d = Double(min(max(damping, 0), 1))
        let cutoff = min(1500 * pow(12, 1 - d), 0.49 * sampleRate)
        let a = exp(-2 * Double.pi * cutoff / sampleRate)
        dampCoefficient = Float(a)
        // White-noise power gain of the damping one-pole is (1 − a)/(1 + a); compensate relative to damping 0.
        let a0 = exp(-2 * Double.pi * min(18_000, 0.49 * sampleRate) / sampleRate)
        let compensation = (((1 - a0) / (1 + a0)) / ((1 - a) / (1 + a))).squareRoot()
        let m = Double(min(max(mix, 0), 1))
        dryGain = Float(cos(m * Double.pi / 2))
        wetGain = Float(sin(m * Double.pi / 2) * FDNReverb.wetNormalization * compensation)
    }

    @inline(__always)
    public func process(_ left: Float, _ right: Float) -> (Float, Float) {
        hasProcessed = true
        let input = 0.5 * (left + right)
        let a = dampCoefficient
        let b = 1 - a
        var sum: Float = 0
        // Read and damp the 8 line outputs (kept in `damp`, which is the one-pole state = damped output).
        for i in 0..<8 {
            let raw = storage[offsets[i] + indices[i]]
            let y = b * raw + a * damp[i] + 1e-20
            damp[i] = y
            sum += y
        }
        let s = 0.25 * sum
        for i in 0..<8 {
            let y = damp[i]
            storage[offsets[i] + indices[i]] = (y - s) * feedback[i] + input * signs[i]
            var next = indices[i] + 1
            if next >= lengths[i] { next = 0 }
            indices[i] = next
        }
        let wetL = 0.5 * (damp[0] - damp[2] + damp[4] - damp[6])
        let wetR = 0.5 * (damp[1] - damp[3] + damp[5] - damp[7])
        return (left * dryGain + wetL * wetGain, right * dryGain + wetR * wetGain)
    }

    /// Clears every line; the next `set` may change `size` again.
    public func reset() {
        storage.update(repeating: 0, count: totalCapacity)
        for i in 0..<8 {
            indices[i] = 0
            damp[i] = 0
        }
        hasProcessed = false
    }

    /// Actual line lengths in samples (tests).
    var lineLengths: [Int] { (0..<8).map { lengths[$0] } }

    private static func nearestPrime(_ n: Int) -> Int {
        if n <= 2 { return 2 }
        var offset = 0
        while true {
            if isPrime(n - offset) { return n - offset }
            if isPrime(n + offset) { return n + offset }
            offset += 1
        }
    }

    private static func isPrime(_ n: Int) -> Bool {
        if n < 2 { return false }
        if n % 2 == 0 { return n == 2 }
        var d = 3
        while d * d <= n {
            if n % d == 0 { return false }
            d += 2
        }
        return true
    }
}

/// Constant-power pan law: θ = (pan + 1) · π/4, gains (cos θ, sin θ); −3 dB each side at centre.
/// LayerChain turns this into a balance law (×√2, capped at 1) and never mixes left into right.
public enum Panner {
    @inline(__always)
    public static func gains(pan: Float) -> (left: Float, right: Float) {
        let p = min(max(pan, -1), 1)
        let theta = (p + 1) * Float.pi / 4
        return (cosf(theta), sinf(theta))
    }
}

/// Soft clipping.
public enum SoftClip {
    /// tanh-like rational curve: `x(27 + x²)/(27 + 9x²)`, ±1 for |x| ≥ 3. |output| ≤ 1 for every input.
    @inline(__always)
    public static func process(_ x: Float) -> Float {
        if x >= 3 { return 1 }
        if x <= -3 { return -1 }
        let x2 = x * x
        let y = x * (27 + x2) / (27 + 9 * x2)
        return min(max(y, -1), 1)   // rounding near |x| = 3 can exceed 1 by an ulp
    }

    /// Soft ceiling at −1 dBFS shared by every engine: linear below 0.7, smooth knee above, never beyond 0.89.
    @inline(__always)
    public static func ceiling(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.7 { return x }
        let y = 0.7 + 0.19 * process((a - 0.7) / 0.19)
        return x < 0 ? -y : y
    }
}
