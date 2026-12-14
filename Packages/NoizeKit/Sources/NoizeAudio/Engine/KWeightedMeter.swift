import Foundation

/// Streaming K-weighted loudness of a stereo signal, ITU-R BS.1770-4 with absolute and relative gates
/// (algorithm of docs/04 "Loudness"). Used by the feeder for imported sounds; streaming so a 60 s excerpt
/// never has to sit in memory.
// NoizeDSP.Loudness computes the same value from whole arrays; tests check the two agree.
struct KWeightedMeter {
    private struct Biquad {
        let b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
        var z1: Double = 0
        var z2: Double = 0

        init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
            self.b0 = b0
            self.b1 = b1
            self.b2 = b2
            self.a1 = a1
            self.a2 = a2
        }

        @inline(__always)
        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private var shelfLeft: Biquad
    private var shelfRight: Biquad
    private var highPassLeft: Biquad
    private var highPassRight: Biquad
    private let hopFrames: Int
    private var hopSum: Double = 0
    private var hopCount = 0
    /// Sum of yL² + yR² over each 100 ms hop.
    private var hops: [Double] = []

    init(sampleRate: Double) {
        let shelf = Self.shelf(sampleRate: sampleRate)
        let highPass = Self.highPass(sampleRate: sampleRate)
        shelfLeft = shelf
        shelfRight = shelf
        highPassLeft = highPass
        highPassRight = highPass
        hopFrames = max(1, Int((0.1 * sampleRate).rounded()))
    }

    mutating func process(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int) {
        for index in 0..<count {
            let l = highPassLeft.process(shelfLeft.process(Double(left[index])))
            let r = highPassRight.process(shelfRight.process(Double(right[index])))
            hopSum += l * l + r * r
            hopCount += 1
            if hopCount == hopFrames {
                hops.append(hopSum)
                hopSum = 0
                hopCount = 0
            }
        }
    }

    /// Gated loudness in LUFS-like dB; `-infinity` when nothing passes the gates.
    func loudness() -> Float {
        guard hops.count >= 4 else { return -.infinity }
        let blockFrames = Double(hopFrames * 4)
        var powers: [Double] = []
        powers.reserveCapacity(hops.count - 3)
        for start in 0...(hops.count - 4) {
            let sum = hops[start] + hops[start + 1] + hops[start + 2] + hops[start + 3]
            powers.append(sum / blockFrames)
        }
        func level(_ power: Double) -> Double { -0.691 + 10 * log10(max(power, 1e-30)) }
        let absolute = powers.filter { level($0) > -70 }
        guard !absolute.isEmpty else { return -.infinity }
        let gate = level(absolute.reduce(0, +) / Double(absolute.count)) - 10
        let relative = absolute.filter { level($0) > gate }
        guard !relative.isEmpty else { return -.infinity }
        return Float(level(relative.reduce(0, +) / Double(relative.count)))
    }

    private static func shelf(sampleRate: Double) -> Biquad {
        let f0 = 1681.974450955533
        let gainDb = 3.999843853973347
        let q = 0.7071752369554196
        let k = tan(Double.pi * f0 / sampleRate)
        let vh = pow(10, gainDb / 20)
        let vb = pow(vh, 0.4996667741545416)
        let a0 = 1 + k / q + k * k
        return Biquad(b0: (vh + vb * k / q + k * k) / a0,
                      b1: 2 * (k * k - vh) / a0,
                      b2: (vh - vb * k / q + k * k) / a0,
                      a1: 2 * (k * k - 1) / a0,
                      a2: (1 - k / q + k * k) / a0)
    }

    private static func highPass(sampleRate: Double) -> Biquad {
        let f0 = 38.13547087602444
        let q = 0.5003270373238773
        let k = tan(Double.pi * f0 / sampleRate)
        let a0 = 1 + k / q + k * k
        return Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
    }
}
