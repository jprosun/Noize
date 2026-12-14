import Foundation

/// One RBJ-cookbook biquad (Direct Form II transposed) applied to both channels of a block, for the recording
/// engine's high/low pass and tilt shelves. Same designs as NoizeDSP's `Biquad`, but the loop lives in this module so
/// it inlines and keeps its state in registers: the per-sample cross-module call cost about 6 ns per channel.
/// `set…` recomputes coefficients only (state kept): call it at most every 32 frames while a value moves.
struct RecordingStereoFilter {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var l1: Float = 0, l2: Float = 0, r1: Float = 0, r2: Float = 0

    mutating func setLowpass(_ hz: Float, q: Float, sampleRate: Double) {
        let (c, alpha, _, _) = Self.prepare(hz, q, 0, sampleRate)
        assign(b0: (1 - c) / 2, b1: 1 - c, b2: (1 - c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
    }

    mutating func setHighpass(_ hz: Float, q: Float, sampleRate: Double) {
        let (c, alpha, _, _) = Self.prepare(hz, q, 0, sampleRate)
        assign(b0: (1 + c) / 2, b1: -(1 + c), b2: (1 + c) / 2, a0: 1 + alpha, a1: -2 * c, a2: 1 - alpha)
    }

    /// Low shelf, slope S = 1.
    mutating func setLowShelf(_ hz: Float, gainDb: Float, sampleRate: Double) {
        let (c, _, beta, a) = Self.prepare(hz, 0.707_106_78, gainDb, sampleRate)
        let k = 2 * a.squareRoot() * beta
        assign(b0: a * ((a + 1) - (a - 1) * c + k), b1: 2 * a * ((a - 1) - (a + 1) * c),
               b2: a * ((a + 1) - (a - 1) * c - k), a0: (a + 1) + (a - 1) * c + k,
               a1: -2 * ((a - 1) + (a + 1) * c), a2: (a + 1) + (a - 1) * c - k)
    }

    /// High shelf, slope S = 1.
    mutating func setHighShelf(_ hz: Float, gainDb: Float, sampleRate: Double) {
        let (c, _, beta, a) = Self.prepare(hz, 0.707_106_78, gainDb, sampleRate)
        let k = 2 * a.squareRoot() * beta
        assign(b0: a * ((a + 1) + (a - 1) * c + k), b1: -2 * a * ((a - 1) + (a + 1) * c),
               b2: a * ((a + 1) + (a - 1) * c - k), a0: (a + 1) - (a - 1) * c + k,
               a1: 2 * ((a - 1) - (a + 1) * c), a2: (a + 1) - (a - 1) * c - k)
    }

    mutating func reset() {
        l1 = 0; l2 = 0; r1 = 0; r2 = 0
    }

    /// Filters `count` frames of both channels in place.
    @inline(__always)
    mutating func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        let b0 = self.b0, b1 = self.b1, b2 = self.b2, a1 = self.a1, a2 = self.a2
        var l1 = self.l1, l2 = self.l2, r1 = self.r1, r2 = self.r2
        for frame in 0..<count {
            let x = left[frame], z = right[frame]
            let y = b0 * x + l1
            l1 = b1 * x - a1 * y + l2 + 1e-20
            l2 = b2 * x - a2 * y
            let w = b0 * z + r1
            r1 = b1 * z - a1 * w + r2 + 1e-20
            r2 = b2 * z - a2 * w
            left[frame] = y
            right[frame] = w
        }
        // Runaway guard (NaN input or misuse), once per block: keeps Inf/NaN out of the graph.
        if !(abs(l1) < 1e6) || !(abs(r1) < 1e6) {
            l1 = 0; l2 = 0; r1 = 0; r2 = 0
        }
        self.l1 = l1; self.l2 = l2; self.r1 = r1; self.r2 = r2
    }

    private static func prepare(_ hz: Float, _ q: Float, _ gainDb: Float, _ sampleRate: Double)
        -> (c: Double, alpha: Double, beta: Double, a: Double) {
        let fs = max(sampleRate, 1)
        let f0 = min(max(Double(hz), 10), 0.49 * fs)
        let w0 = 2 * Double.pi * f0 / fs
        let s = sin(w0)
        return (cos(w0), s / (2 * max(Double(q), 1e-3)), s / 2.0.squareRoot(), pow(10, Double(gainDb) / 40))
    }

    private mutating func assign(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
        let inverse = 1 / a0
        self.b0 = Float(b0 * inverse)
        self.b1 = Float(b1 * inverse)
        self.b2 = Float(b2 * inverse)
        self.a1 = Float(a1 * inverse)
        self.a2 = Float(a2 * inverse)
    }
}
