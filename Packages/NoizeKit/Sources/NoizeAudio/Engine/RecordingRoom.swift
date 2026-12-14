import Foundation

/// Small room for the recording engine's `wet` control: two input allpass diffusers into a 4-line feedback delay
/// network (Hadamard matrix, one-pole damping, T60 about 1.6 s). Returns only the wet signal, near the input RMS.
/// NoizeDSP's `FDNReverb` (8 lines, about 27 ns per frame) is too heavy for eight recorded layers at once; this one
/// costs a few ns per frame. Render thread only after init; allocation-free.
final class RecordingRoom {
    private static let baseLengths: [Double] = [1693, 2111, 2557, 3109]   // at 48 kHz: 35–65 ms
    private static let diffuserLengths: [Double] = [142, 379]
    static let decaySeconds = 1.6
    static let dampingHz = 5000.0
    static let diffusion: Float = 0.6
    /// Wet output scale: white noise in, wet RMS about 1.5 dB under the input for uncorrelated stereo and 1.5 dB over
    /// it for mono (L = R), so real stereo recordings land near the input level.
    static let outputScale: Float = 1.04

    private let storage: UnsafeMutablePointer<Float>
    private let total: Int
    private let o0: Int, o1: Int, o2: Int, o3: Int
    private let n0: Int, n1: Int, n2: Int, n3: Int
    private var i0 = 0, i1 = 0, i2 = 0, i3 = 0
    private let g0: Float, g1: Float, g2: Float, g3: Float
    private var d0: Float = 0, d1: Float = 0, d2: Float = 0, d3: Float = 0
    private let damping: Float
    private let a0: Int, a1: Int
    private let m0: Int, m1: Int
    private var j0 = 0, j1 = 0

    init(sampleRate: Double) {
        let fs = max(sampleRate, 8000)
        let scale = fs / 48_000
        func odd(_ value: Double) -> Int { max(3, Int((value * scale).rounded()) | 1) }
        let lengths = Self.baseLengths.map(odd)
        let diffusers = Self.diffuserLengths.map(odd)
        n0 = lengths[0]; n1 = lengths[1]; n2 = lengths[2]; n3 = lengths[3]
        m0 = diffusers[0]; m1 = diffusers[1]
        o0 = 0; o1 = n0; o2 = n0 + n1; o3 = n0 + n1 + n2
        a0 = o3 + n3; a1 = a0 + m0
        total = a1 + m1
        storage = .allocate(capacity: total)
        storage.initialize(repeating: 0, count: total)
        func feedback(_ n: Int) -> Float { Float(pow(10, -3 * Double(n) / (Self.decaySeconds * fs))) }
        g0 = feedback(n0); g1 = feedback(n1); g2 = feedback(n2); g3 = feedback(n3)
        damping = Float(exp(-2 * Double.pi * min(Self.dampingHz, 0.45 * fs) / fs))
    }

    deinit {
        storage.deallocate()
    }

    /// Mixes the room into a block in place: `out = in·dry + wet·room(in)`, with `dry` and `wet` stepped per frame.
    /// All state lives in locals for the loop, so it stays in registers.
    func mix(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, count: Int,
             dry dryStart: Float, dryStep: Float, wet wetStart: Float, wetStep: Float) {
        let s = storage
        let k = Self.diffusion, scale = Self.outputScale
        let damping = self.damping, b = 1 - damping
        let g0 = self.g0, g1 = self.g1, g2 = self.g2, g3 = self.g3
        let p0 = s + o0, p1 = s + o1, p2 = s + o2, p3 = s + o3, q0 = s + a0, q1 = s + a1
        let n0 = self.n0, n1 = self.n1, n2 = self.n2, n3 = self.n3, m0 = self.m0, m1 = self.m1
        var i0 = self.i0, i1 = self.i1, i2 = self.i2, i3 = self.i3, j0 = self.j0, j1 = self.j1
        var d0 = self.d0, d1 = self.d1, d2 = self.d2, d3 = self.d3
        var dry = dryStart, wet = wetStart
        for frame in 0..<count {
            let inLeft = left[frame], inRight = right[frame]
            // Diffusers (Schroeder allpass) on the mono input.
            var x = 0.5 * (inLeft + inRight)
            let y0 = q0[j0] - k * x
            q0[j0] = x + k * y0
            j0 += 1
            if j0 == m0 { j0 = 0 }
            let y1 = q1[j1] - k * y0
            q1[j1] = y0 + k * y1
            j1 += 1
            if j1 == m1 { j1 = 0 }
            x = y1
            // Line outputs through the damping one-poles.
            d0 = b * p0[i0] + damping * d0 + 1e-20
            d1 = b * p1[i1] + damping * d1 + 1e-20
            d2 = b * p2[i2] + damping * d2 + 1e-20
            d3 = b * p3[i3] + damping * d3 + 1e-20
            // Orthonormal Hadamard mix; lines 1 and 3 take the input inverted.
            p0[i0] = x + g0 * 0.5 * (d0 + d1 + d2 + d3)
            p1[i1] = -x + g1 * 0.5 * (d0 - d1 + d2 - d3)
            p2[i2] = x + g2 * 0.5 * (d0 + d1 - d2 - d3)
            p3[i3] = -x + g3 * 0.5 * (d0 - d1 - d2 + d3)
            i0 += 1; if i0 == n0 { i0 = 0 }
            i1 += 1; if i1 == n1 { i1 = 0 }
            i2 += 1; if i2 == n2 { i2 = 0 }
            i3 += 1; if i3 == n3 { i3 = 0 }
            // Each side takes one line of each sign from disjoint pairs: both keep the input's polarity and stay
            // nearly uncorrelated with each other.
            left[frame] = inLeft * dry + (d0 - d1) * scale * wet
            right[frame] = inRight * dry + (d2 - d3) * scale * wet
            dry += dryStep
            wet += wetStep
        }
        self.i0 = i0; self.i1 = i1; self.i2 = i2; self.i3 = i3; self.j0 = j0; self.j1 = j1
        self.d0 = d0; self.d1 = d1; self.d2 = d2; self.d3 = d3
    }

    /// Clears the tail.
    func reset() {
        storage.update(repeating: 0, count: total)
        d0 = 0; d1 = 0; d2 = 0; d3 = 0
        i0 = 0; i1 = 0; i2 = 0; i3 = 0
        j0 = 0; j1 = 0
    }
}
