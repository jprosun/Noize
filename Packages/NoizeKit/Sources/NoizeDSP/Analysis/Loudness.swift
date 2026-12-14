import Foundation

/// Loudness in LUFS-like dB, K-weighted and gated per ITU-R BS.1770-4. Allocates; never on the render thread.
public enum Loudness {
    /// Integrated K-weighted loudness of a stereo signal: 400 ms blocks every 100 ms, absolute gate −70,
    /// relative gate −10. Sine 1 kHz of amplitude 1 on both channels reads 0.0; on one channel −3.01.
    /// −∞ when no block survives the gates (or the input is shorter than one block).
    public static func kWeightedDb(left: [Float], right: [Float], sampleRate: Double) -> Float {
        let count = min(left.count, right.count)
        let blockLength = Int((0.4 * sampleRate).rounded())
        let step = Int((0.1 * sampleRate).rounded())
        guard blockLength > 0, step > 0, count >= blockLength else { return -.infinity }
        let filter = KFilter(sampleRate: sampleRate)
        let squaredLeft = filter.squaredOutput(left, count: count)
        let squaredRight = filter.squaredOutput(right, count: count)
        let prefixLeft = prefix(squaredLeft)
        let prefixRight = prefix(squaredRight)

        var blocks: [Double] = []   // zL + zR per block
        var start = 0
        while start + blockLength <= count {
            let zl = (prefixLeft[start + blockLength] - prefixLeft[start]) / Double(blockLength)
            let zr = (prefixRight[start + blockLength] - prefixRight[start]) / Double(blockLength)
            blocks.append(zl + zr)
            start += step
        }
        func level(_ z: Double) -> Double { -0.691 + 10 * log10(max(z, 1e-30)) }
        let absolute = blocks.filter { level($0) > -70 }
        guard !absolute.isEmpty else { return -.infinity }
        let relativeGate = level(absolute.reduce(0, +) / Double(absolute.count)) - 10
        let kept = absolute.filter { level($0) > relativeGate }
        guard !kept.isEmpty else { return -.infinity }
        return Float(level(kept.reduce(0, +) / Double(kept.count)))
    }

    private static func prefix(_ x: [Double]) -> [Double] {
        var result = [Double](repeating: 0, count: x.count + 1)
        var sum = 0.0
        for i in 0..<x.count {
            sum += x[i]
            result[i + 1] = sum
        }
        return result
    }

    /// Two-stage K-weighting filter (high shelf + high pass), coefficients from the analogue prototypes for any rate.
    private struct KFilter {
        let shelfB: (Double, Double, Double)
        let shelfA: (Double, Double)
        let passB: (Double, Double, Double)
        let passA: (Double, Double)

        init(sampleRate: Double) {
            var f0 = 1681.974450955533
            let g = 3.999843853973347
            var q = 0.7071752369554196
            var k = tan(Double.pi * f0 / sampleRate)
            let vh = pow(10, g / 20)
            let vb = pow(vh, 0.4996667741545416)
            var a0 = 1 + k / q + k * k
            shelfB = ((vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0)
            shelfA = (2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
            f0 = 38.13547087602444
            q = 0.5003270373238773
            k = tan(Double.pi * f0 / sampleRate)
            a0 = 1 + k / q + k * k
            passB = (1, -2, 1)
            passA = (2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
        }

        /// Filters `x` through both stages (Direct Form I, Double) and returns y².
        func squaredOutput(_ x: [Float], count: Int) -> [Double] {
            var out = [Double](repeating: 0, count: count)
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0     // stage 1
            var u1 = 0.0, u2 = 0.0, v1 = 0.0, v2 = 0.0     // stage 2
            for i in 0..<count {
                let input = Double(x[i])
                let y = shelfB.0 * input + shelfB.1 * x1 + shelfB.2 * x2 - shelfA.0 * y1 - shelfA.1 * y2
                x2 = x1; x1 = input; y2 = y1; y1 = y
                let v = passB.0 * y + passB.1 * u1 + passB.2 * u2 - passA.0 * v1 - passA.1 * v2
                u2 = u1; u1 = y; v2 = v1; v1 = v
                out[i] = v * v
            }
            return out
        }
    }
}
