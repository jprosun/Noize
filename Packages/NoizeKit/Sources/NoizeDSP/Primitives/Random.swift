import Foundation

// Owner: noize-dsp. Algorithm: docs/04-DSP-NEN-TANG.md, section "Rng".

@inline(__always)
private func rotl(_ x: UInt64, _ k: UInt64) -> UInt64 {
    (x << k) | (x >> (64 &- k))
}

/// SplitMix64 step: advances `x` and returns the next mixed value. Used to seed xoshiro and derive child seeds.
@inline(__always)
func splitmix64(_ x: inout UInt64) -> UInt64 {
    x &+= 0x9E37_79B9_7F4A_7C15
    var z = x
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
}

/// Deterministic random generator (xoshiro256**, seeded with SplitMix64). Real-time safe: no allocation.
/// Same seed gives the same sequence on every platform.
public struct Rng {
    private var s0: UInt64
    private var s1: UInt64
    private var s2: UInt64
    private var s3: UInt64
    private var spare: Float = 0
    private var hasSpare = false

    public init(seed: UInt64) {
        var x = seed
        s0 = splitmix64(&x)
        s1 = splitmix64(&x)
        s2 = splitmix64(&x)
        s3 = splitmix64(&x)
        if s0 | s1 | s2 | s3 == 0 { s0 = 1 }   // never all zero (SplitMix64 practically never does this)
    }

    /// Next raw 64-bit value.
    @inline(__always)
    public mutating func next() -> UInt64 {
        let result = rotl(s1 &* 5, 7) &* 9
        let t = s1 << 17
        s2 ^= s0
        s3 ^= s1
        s1 ^= s2
        s0 ^= s3
        s2 ^= t
        s3 = rotl(s3, 45)
        return result
    }

    /// Uniform in [0, 1) with 24-bit resolution.
    @inline(__always)
    public mutating func uniform() -> Float {
        Float(next() >> 40) * (1.0 / 16_777_216)
    }

    /// Uniform in [−1, 1).
    @inline(__always)
    public mutating func bipolar() -> Float {
        uniform() * 2 - 1
    }

    /// Standard normal (mean 0, standard deviation 1), Box–Muller with the second value cached.
    public mutating func gaussian() -> Float {
        if hasSpare {
            hasSpare = false
            return spare
        }
        let u1 = max(uniform(), 1e-7)
        let u2 = uniform()
        let r = sqrtf(-2 * logf(u1))
        let theta = 2 * Float.pi * u2
        spare = r * sinf(theta)
        hasSpare = true
        return r * cosf(theta)
    }

    /// Exponential distribution with the given mean.
    @inline(__always)
    public mutating func exponential(mean: Float) -> Float {
        -mean * logf(1 - uniform())
    }

    /// Uniform in [lo, hi).
    @inline(__always)
    public mutating func range(_ lo: Float, _ hi: Float) -> Float {
        lo + (hi - lo) * uniform()
    }

    /// True with the given probability.
    @inline(__always)
    public mutating func chance(_ probability: Float) -> Bool {
        uniform() < probability
    }

    /// Child seed number `index` for each random source or voice: splitmix64(seed &+ index &* 0x9E3779B97F4A7C15).
    public static func derive(_ seed: UInt64, _ index: UInt64) -> UInt64 {
        var x = seed &+ index &* 0x9E37_79B9_7F4A_7C15
        return splitmix64(&x)
    }

    // MARK: Internal helpers for primitives that must consume exactly one draw per sample.

    /// Upper 24 bits of a raw draw as a uniform in [0, 1).
    @inline(__always)
    static func unitHigh(_ r: UInt64) -> Float {
        Float(r >> 40) * (1.0 / 16_777_216)
    }

    /// Bits 16…39 of a raw draw as a second, independent uniform in [0, 1).
    @inline(__always)
    static func unitLow(_ r: UInt64) -> Float {
        Float((r >> 16) & 0xFF_FFFF) * (1.0 / 16_777_216)
    }
}

/// FNV-1a 64-bit hash over the UTF-8 bytes of `text`. Used to build layer seeds; call outside the render thread.
public func fnv1a64(_ text: String) -> UInt64 {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x0000_0100_0000_01B3
    }
    return hash
}
