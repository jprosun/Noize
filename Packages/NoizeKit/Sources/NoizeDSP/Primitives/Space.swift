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

    /// `process(_:_:)` over a block, in place. Same arithmetic in the same order (bit-identical output), with the
    /// line state held in locals for the loop instead of being reloaded through the class every sample.
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        guard frameCount > 0 else { return }
        hasProcessed = true
        let a = dampCoefficient
        let b = 1 - a
        let dry = dryGain, wet = wetGain
        let p0 = storage + offsets[0], p1 = storage + offsets[1], p2 = storage + offsets[2], p3 = storage + offsets[3]
        let p4 = storage + offsets[4], p5 = storage + offsets[5], p6 = storage + offsets[6], p7 = storage + offsets[7]
        let n0 = lengths[0], n1 = lengths[1], n2 = lengths[2], n3 = lengths[3]
        let n4 = lengths[4], n5 = lengths[5], n6 = lengths[6], n7 = lengths[7]
        let f0 = feedback[0], f1 = feedback[1], f2 = feedback[2], f3 = feedback[3]
        let f4 = feedback[4], f5 = feedback[5], f6 = feedback[6], f7 = feedback[7]
        let s0 = signs[0], s1 = signs[1], s2 = signs[2], s3 = signs[3]
        let s4 = signs[4], s5 = signs[5], s6 = signs[6], s7 = signs[7]
        var i0 = indices[0], i1 = indices[1], i2 = indices[2], i3 = indices[3]
        var i4 = indices[4], i5 = indices[5], i6 = indices[6], i7 = indices[7]
        var d0 = damp[0], d1 = damp[1], d2 = damp[2], d3 = damp[3]
        var d4 = damp[4], d5 = damp[5], d6 = damp[6], d7 = damp[7]
        for frame in 0..<frameCount {
            let inLeft = left[frame], inRight = right[frame]
            let input = 0.5 * (inLeft + inRight)
            d0 = b * p0[i0] + a * d0 + 1e-20
            d1 = b * p1[i1] + a * d1 + 1e-20
            d2 = b * p2[i2] + a * d2 + 1e-20
            d3 = b * p3[i3] + a * d3 + 1e-20
            d4 = b * p4[i4] + a * d4 + 1e-20
            d5 = b * p5[i5] + a * d5 + 1e-20
            d6 = b * p6[i6] + a * d6 + 1e-20
            d7 = b * p7[i7] + a * d7 + 1e-20
            var sum: Float = 0
            sum += d0
            sum += d1
            sum += d2
            sum += d3
            sum += d4
            sum += d5
            sum += d6
            sum += d7
            let mean = 0.25 * sum
            p0[i0] = (d0 - mean) * f0 + input * s0
            p1[i1] = (d1 - mean) * f1 + input * s1
            p2[i2] = (d2 - mean) * f2 + input * s2
            p3[i3] = (d3 - mean) * f3 + input * s3
            p4[i4] = (d4 - mean) * f4 + input * s4
            p5[i5] = (d5 - mean) * f5 + input * s5
            p6[i6] = (d6 - mean) * f6 + input * s6
            p7[i7] = (d7 - mean) * f7 + input * s7
            i0 += 1; if i0 >= n0 { i0 = 0 }
            i1 += 1; if i1 >= n1 { i1 = 0 }
            i2 += 1; if i2 >= n2 { i2 = 0 }
            i3 += 1; if i3 >= n3 { i3 = 0 }
            i4 += 1; if i4 >= n4 { i4 = 0 }
            i5 += 1; if i5 >= n5 { i5 = 0 }
            i6 += 1; if i6 >= n6 { i6 = 0 }
            i7 += 1; if i7 >= n7 { i7 = 0 }
            let wetL = 0.5 * (d0 - d2 + d4 - d6)
            let wetR = 0.5 * (d1 - d3 + d5 - d7)
            left[frame] = inLeft * dry + wetL * wet
            right[frame] = inRight * dry + wetR * wet
        }
        indices[0] = i0; indices[1] = i1; indices[2] = i2; indices[3] = i3
        indices[4] = i4; indices[5] = i5; indices[6] = i6; indices[7] = i7
        damp[0] = d0; damp[1] = d1; damp[2] = d2; damp[3] = d3
        damp[4] = d4; damp[5] = d5; damp[6] = d6; damp[7] = d7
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
