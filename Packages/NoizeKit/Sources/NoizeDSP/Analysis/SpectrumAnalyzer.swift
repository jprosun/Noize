import Accelerate
import Foundation

/// FFT spectrum analysis with a Hann window (vDSP). Used by tests, scripts and the spectrum tap; allocates.
///
/// Scale: `A[k] = 2 · √|X[k]|² / n`, so a sine of amplitude 1 centred on a bin reads 0 dB.
/// Index `k` of every per-bin array is bin `k` (frequency `k · sampleRate / fftSize`); bin 0 (DC) is not measured.
/// One instance is not thread-safe: use it from one thread at a time.
public final class SpectrumAnalyzer {
    public let fftSize: Int
    private let fft: RealFFT
    private let window: UnsafeMutablePointer<Float>
    private let windowed: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    private let squared: UnsafeMutablePointer<Float>

    /// dB value used for bins that carry no measurement (bin 0) or silence.
    static let floorDb: Float = -180
    /// Equivalent noise bandwidth of the Hann window, in bins.
    static let hannNoiseBandwidth: Double = 1.5

    /// `fftSize` must be a power of two ≥ 16.
    public init(fftSize: Int) {
        precondition(fftSize >= 16 && fftSize & (fftSize - 1) == 0, "fftSize must be a power of two ≥ 16")
        self.fftSize = fftSize
        fft = RealFFT(size: fftSize)
        let half = fftSize / 2
        window = .allocate(capacity: fftSize)
        windowed = .allocate(capacity: fftSize)
        real = .allocate(capacity: half)
        imag = .allocate(capacity: half)
        squared = .allocate(capacity: half)
        for m in 0..<fftSize {
            window[m] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(m) / Double(fftSize)))
        }
        windowed.initialize(repeating: 0, count: fftSize)
        real.initialize(repeating: 0, count: half)
        imag.initialize(repeating: 0, count: half)
        squared.initialize(repeating: 0, count: half)
    }

    deinit {
        window.deallocate()
        windowed.deallocate()
        real.deallocate()
        imag.deallocate()
        squared.deallocate()
    }

    /// Magnitudes in dB of `fftSize` samples starting at `samples`: `fftSize / 2` values, index = bin.
    /// Bin 0 returns −180 dB (DC and Nyquist share it in vDSP packing, so it is skipped).
    public func magnitudesDb(_ samples: UnsafePointer<Float>) -> [Float] {
        let half = fftSize / 2
        var result = [Float](repeating: SpectrumAnalyzer.floorDb, count: half)
        computePower(samples)
        for k in 1..<half {
            result[k] = 10 * log10f(max(squared[k], 1e-18))
        }
        return result
    }

    /// Averages bin power into `count` log-spaced bands between `minHz` and `maxHz`; dB clamped to −90…0.
    /// A band with no bin takes the bin nearest its geometric centre.
    public func logBands(_ magnitudesDb: [Float], count: Int, minHz: Float, maxHz: Float, sampleRate: Double) -> [Float] {
        guard count > 0, !magnitudesDb.isEmpty else { return [] }
        let n = Double(magnitudesDb.count * 2)
        let lo = Double(max(minHz, 1e-3))
        let hi = Double(max(maxHz, minHz + 1e-3))
        let ratio = hi / lo
        let binHz = sampleRate / n
        var result = [Float](repeating: -90, count: count)
        let lastBin = magnitudesDb.count - 1
        var k = 1
        for band in 0..<count {
            let e0 = lo * pow(ratio, Double(band) / Double(count))
            let e1 = lo * pow(ratio, Double(band + 1) / Double(count))
            while k <= lastBin && Double(k) * binHz < e0 { k += 1 }
            var sum = 0.0
            var used = 0
            var j = k
            while j <= lastBin && Double(j) * binHz < e1 {
                sum += pow(10, Double(magnitudesDb[j]) / 10)
                used += 1
                j += 1
            }
            let power: Double
            if used > 0 {
                power = sum / Double(used)
            } else {
                let centre = (e0 * e1).squareRoot()
                let nearest = min(max(Int((centre / binHz).rounded()), 1), max(lastBin, 1))
                power = pow(10, Double(magnitudesDb[min(nearest, lastBin)]) / 10)
            }
            let db = 10 * log10(max(power, 1e-30))
            result[band] = Float(min(max(db, -90), 0))
        }
        return result
    }

    // MARK: Static measurements

    /// Spectral slope in dB per octave: Welch (8192, Hann, 50 % overlap), third-octave bands centred at
    /// `fromHz · 2^(j/3)` up to `toHz`, least-squares fit of band level against log2(centre). Needs ≥ 30 s.
    public static func slopeDbPerOctave(_ samples: [Float], sampleRate: Double, fromHz: Float, toHz: Float) -> Float {
        let size = 8192
        let power = welchPower(samples, fftSize: size)
        let binHz = sampleRate / Double(size)
        var xs: [Double] = []
        var ys: [Double] = []
        var j = 0
        while true {
            let centre = Double(fromHz) * pow(2, Double(j) / 3)
            if centre > Double(toHz) * 1.000_001 { break }
            j += 1
            let k0 = max(1, Int((centre * pow(2, -1.0 / 6) / binHz).rounded(.up)))
            let k1 = min(power.count - 1, Int((centre * pow(2, 1.0 / 6) / binHz).rounded(.down)))
            guard k1 >= k0 else { continue }
            var sum = 0.0
            for k in k0...k1 { sum += power[k] }
            let mean = sum / Double(k1 - k0 + 1)
            guard mean > 0 else { continue }
            xs.append(log2(centre))
            ys.append(10 * log10(mean))
        }
        guard xs.count >= 2 else { return 0 }
        let mx = xs.reduce(0, +) / Double(xs.count)
        let my = ys.reduce(0, +) / Double(ys.count)
        var num = 0.0
        var den = 0.0
        for i in 0..<xs.count {
            num += (xs[i] - mx) * (ys[i] - my)
            den += (xs[i] - mx) * (xs[i] - mx)
        }
        return den > 0 ? Float(num / den) : 0
    }

    /// Welch average spectrum (Hann, 50 % overlap) in dB: `fftSize / 2` values, index = bin, bin 0 = −180.
    public static func averageMagnitudesDb(_ samples: [Float], sampleRate: Double, fftSize: Int) -> [Float] {
        let power = welchPower(samples, fftSize: fftSize)
        var result = [Float](repeating: floorDb, count: power.count)
        for k in 1..<power.count {
            result[k] = Float(10 * log10(max(power[k], 1e-18)))
        }
        return result
    }

    /// Power-weighted spectral centroid over 50 Hz … min(16 kHz, Nyquist) (Welch 4096). 0 for silence.
    public static func centroidHz(_ samples: [Float], sampleRate: Double) -> Float {
        let size = 4096
        let power = welchPower(samples, fftSize: size)
        let binHz = sampleRate / Double(size)
        let upper = min(16_000, sampleRate / 2)
        var weighted = 0.0
        var total = 0.0
        for k in 1..<power.count {
            let f = Double(k) * binHz
            guard f >= 50, f <= upper else { continue }
            weighted += f * power[k]
            total += power[k]
        }
        return total > 0 ? Float(weighted / total) : 0
    }

    /// Levels in dB of the 10 octave bands centred 31.5 Hz … 16 kHz (edges centre · 2^±½), Welch 8192.
    /// Band energy is the sum of bin power divided by the Hann noise bandwidth, so a sine of amplitude 1 reads 0 dB.
    /// A band with no bin below Nyquist reads −180 dB.
    public static func octaveBandLevelsDb(_ samples: [Float], sampleRate: Double) -> [Float] {
        let size = 8192
        let power = welchPower(samples, fftSize: size)
        let binHz = sampleRate / Double(size)
        let centres: [Double] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16_000]
        return centres.map { centre in
            let k0 = max(1, Int((centre / 2.0.squareRoot() / binHz).rounded(.up)))
            let k1 = min(power.count - 1, Int((centre * 2.0.squareRoot() / binHz).rounded(.down)))
            guard k1 >= k0 else { return floorDb }
            var sum = 0.0
            for k in k0...k1 { sum += power[k] }
            sum /= hannNoiseBandwidth
            return Float(max(10 * log10(max(sum, 1e-30)), Double(floorDb)))
        }
    }

    /// Frequency of the strongest spectral peak within `nearHz ± searchHz`, with parabolic interpolation
    /// on the dB spectrum. Uses up to the first 2^19 samples, Hann window, zero-padded ×2 (sub-0.01 Hz on a 2 s tone).
    public static func peakFrequencyHz(_ samples: [Float], sampleRate: Double, nearHz: Float, searchHz: Float) -> Float {
        guard samples.count >= 16 else { return 0 }
        let length = min(samples.count, 1 << 19)
        let n = max(RealFFT.nextPowerOfTwo(length) * 2, 64)
        let fft = RealFFT(size: n)
        let half = n / 2
        let buffer = UnsafeMutablePointer<Float>.allocate(capacity: n)
        let re = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let im = UnsafeMutablePointer<Float>.allocate(capacity: half)
        defer {
            buffer.deallocate()
            re.deallocate()
            im.deallocate()
        }
        buffer.initialize(repeating: 0, count: n)
        for m in 0..<length {
            let w = 0.5 - 0.5 * cos(2 * Double.pi * Double(m) / Double(length))
            buffer[m] = samples[m] * Float(w)
        }
        fft.forward(buffer, real: re, imag: im)
        let binHz = sampleRate / Double(n)
        let k0 = max(1, Int((Double(nearHz - searchHz) / binHz).rounded(.down)))
        let k1 = min(half - 2, Int((Double(nearHz + searchHz) / binHz).rounded(.up)))
        guard k1 >= k0 else { return 0 }
        func db(_ k: Int) -> Double {
            let m = Double(re[k]) * Double(re[k]) + Double(im[k]) * Double(im[k])
            return 10 * log10(max(m, 1e-30))
        }
        var best = k0
        var bestDb = -Double.infinity
        for k in k0...k1 {
            let v = db(k)
            if v > bestDb {
                bestDb = v
                best = k
            }
        }
        var offset = 0.0
        if best > 1 && best < half - 1 {
            let a = db(best - 1), b = db(best), c = db(best + 1)
            let denom = a - 2 * b + c
            if denom < 0 { offset = 0.5 * (a - c) / denom }
        }
        return Float((Double(best) + offset) * binHz)
    }

    // MARK: Internal helpers

    /// Fills `squared[k] = A[k]²` for k in 1..<n/2 (bin 0 set to 0) from `fftSize` samples.
    func computePower(_ samples: UnsafePointer<Float>) {
        let half = fftSize / 2
        vDSP_vmul(samples, 1, window, 1, windowed, 1, vDSP_Length(fftSize))
        fft.forward(windowed, real: real, imag: imag)
        var split = DSPSplitComplex(realp: real, imagp: imag)
        vDSP_zvmags(&split, 1, squared, 1, vDSP_Length(half))
        // A = 2 √m / n  →  A² = 4 m / n².
        var scale = 4 / (Float(fftSize) * Float(fftSize))
        vDSP_vsmul(squared, 1, &scale, squared, 1, vDSP_Length(half))
        squared[0] = 0
    }

    /// Copies the last computed power spectrum (A², index = bin) into `out`.
    func copyPower(into out: UnsafeMutablePointer<Float>) {
        out.update(from: squared, count: fftSize / 2)
    }

    /// Welch average of A² per bin (Hann, hop fftSize/2), Double precision. Short input is zero-padded.
    static func welchPower(_ samples: [Float], fftSize: Int) -> [Double] {
        let analyzer = SpectrumAnalyzer(fftSize: fftSize)
        let half = fftSize / 2
        var sum = [Double](repeating: 0, count: half)
        let frame = UnsafeMutablePointer<Float>.allocate(capacity: half)
        defer { frame.deallocate() }
        var segments = 0
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            if buffer.count < fftSize {
                let padded = UnsafeMutablePointer<Float>.allocate(capacity: fftSize)
                defer { padded.deallocate() }
                padded.initialize(repeating: 0, count: fftSize)
                padded.update(from: base, count: buffer.count)
                analyzer.computePower(padded)
                analyzer.copyPower(into: frame)
                for k in 0..<half { sum[k] += Double(frame[k]) }
                segments = 1
                return
            }
            var start = 0
            while start + fftSize <= buffer.count {
                analyzer.computePower(base + start)
                analyzer.copyPower(into: frame)
                for k in 0..<half { sum[k] += Double(frame[k]) }
                segments += 1
                start += half
            }
        }
        if segments > 0 {
            let inv = 1 / Double(segments)
            for k in 0..<half { sum[k] *= inv }
        }
        return sum
    }
}
