import Accelerate
import Foundation

/// Signal measurements shared by every test target and script. Allocates; never call on the render thread.
public enum SignalStats {
    /// RMS level in dBFS (sine of amplitude 1 = −3.01). −∞ for silence or an empty input.
    public static func rmsDb(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return -.infinity }
        return Float(10 * log10(meanSquare(samples[...])))
    }

    /// Largest absolute sample.
    public static func peak(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var result: Float = 0
        samples.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress { vDSP_maxmgv(base, 1, &result, vDSP_Length(buffer.count)) }
        }
        return result
    }

    /// Mean value (signed DC offset).
    public static func dcOffset(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum = 0.0
        for x in samples { sum += Double(x) }
        return Float(sum / Double(samples.count))
    }

    /// Largest |x[n] − x[n−1]|.
    public static func maxSampleJump(_ samples: [Float]) -> Float {
        guard samples.count > 1 else { return 0 }
        var result: Float = 0
        for i in 1..<samples.count {
            result = max(result, abs(samples[i] - samples[i - 1]))
        }
        return result
    }

    /// Gated RMS: 100 ms blocks, power averaged over both channels, blocks at or below −50 dBFS dropped.
    /// −∞ if no block passes. Input shorter than one block is measured as a single block.
    public static func gatedRmsDb(left: [Float], right: [Float], sampleRate: Double) -> Float {
        let count = min(left.count, right.count)
        guard count > 0 else { return -.infinity }
        let block = min(max(1, Int((0.1 * sampleRate).rounded())), count)
        let gate = pow(10, -50.0 / 10)
        var kept = 0.0
        var blocks = 0
        var start = 0
        while start + block <= count {
            let p = 0.5 * (meanSquare(left[start..<(start + block)]) + meanSquare(right[start..<(start + block)]))
            if p > gate {
                kept += p
                blocks += 1
            }
            start += block
        }
        guard blocks > 0 else { return -.infinity }
        return Float(10 * log10(kept / Double(blocks)))
    }

    /// RMS envelope in dB over consecutive windows of `windowMs` (the last partial window is dropped).
    /// Silence is floored at −150 dB so later comparisons stay finite.
    public static func envelopeDb(_ samples: [Float], sampleRate: Double, windowMs: Double) -> [Float] {
        let window = max(1, Int((windowMs * sampleRate / 1000).rounded()))
        guard samples.count >= window else { return [] }
        let count = samples.count / window
        var result = [Float](repeating: -150, count: count)
        for w in 0..<count {
            let p = meanSquare(samples[(w * window)..<((w + 1) * window)])
            result[w] = Float(max(10 * log10(max(p, 1e-30)), -150))
        }
        return result
    }

    /// Onset window indices: the envelope rises more than `riseDb` above the median of the previous 300 ms,
    /// and at least `minGapMs` after the previous onset.
    public static func onsets(envelopeDb: [Float], windowMs: Double, riseDb: Float, minGapMs: Double) -> [Int] {
        guard envelopeDb.count > 1, windowMs > 0 else { return [] }
        let history = max(1, Int((300 / windowMs).rounded()))
        let gap = max(1, Int((minGapMs / windowMs).rounded()))
        var sorted: [Float] = []
        sorted.reserveCapacity(history + 1)
        var result: [Int] = []
        var last = Int.min / 2
        for i in 1..<envelopeDb.count {
            // Window = envelope[i − history ..< i].
            insertSorted(&sorted, envelopeDb[i - 1])
            if i - 1 - history >= 0 { removeSorted(&sorted, envelopeDb[i - 1 - history]) }
            let m = sorted.count
            let median = m % 2 == 1 ? sorted[m / 2] : 0.5 * (sorted[m / 2 - 1] + sorted[m / 2])
            if envelopeDb[i] - median > riseDb && i - last >= gap {
                result.append(i)
                last = i
            }
        }
        return result
    }

    /// Fraction of energy in [lowHz, highHz] relative to 20 Hz … min(20 kHz, Nyquist) (Welch 8192, Hann).
    public static func bandEnergyFraction(_ samples: [Float], sampleRate: Double, lowHz: Float, highHz: Float) -> Float {
        let size = 8192
        let power = SpectrumAnalyzer.welchPower(samples, fftSize: size)
        let binHz = sampleRate / Double(size)
        let top = min(20_000, sampleRate / 2)
        var band = 0.0
        var total = 0.0
        for k in 1..<power.count {
            let f = Double(k) * binHz
            if f >= 20 && f <= top { total += power[k] }
            if f >= Double(lowHz) && f <= Double(highHz) { band += power[k] }
        }
        return total > 0 ? Float(min(band / total, 1)) : 0
    }

    /// Largest |r| of the normalised cross-correlation r(lag) = Σ a[i]·b[i+lag] / √(Σ a[i]² · Σ b[i+lag]²)
    /// over the overlap, for lag in −maxLag … maxLag. Lags whose overlap is shorter than half the shorter input
    /// are ignored. Not mean-removed. 0 if nothing can be measured.
    public static func maxNormalizedCrossCorrelation(_ a: [Float], _ b: [Float], maxLag: Int) -> Float {
        let na = a.count, nb = b.count
        guard na > 0, nb > 0 else { return 0 }
        let minOverlap = max(1, (min(na, nb) + 1) / 2)
        let lagLow = max(-maxLag, -(na - minOverlap))
        let lagHigh = min(maxLag, nb - minOverlap)
        guard lagLow <= lagHigh else { return 0 }
        let pa = prefixSquares(a)
        let pb = prefixSquares(b)
        let lagCount = lagHigh - lagLow + 1
        let direct = Double(lagCount) * Double(min(na, nb)) <= 2e7
        var corr: [Float] = []
        if !direct {
            corr = a.withUnsafeBufferPointer { ab in b.withUnsafeBufferPointer { bb in Correlation.full(ab, bb) } }
        }
        var best: Float = 0
        for lag in lagLow...lagHigh {
            let i0 = max(0, -lag)
            let i1 = min(na, nb - lag)
            guard i1 - i0 >= minOverlap else { continue }
            let ea = pa[i1] - pa[i0]
            let eb = pb[i1 + lag] - pb[i0 + lag]
            guard ea > 1e-20, eb > 1e-20 else { continue }
            let c: Double
            if direct {
                c = a.withUnsafeBufferPointer { ab in
                    b.withUnsafeBufferPointer { bb in
                        guard let pa = ab.baseAddress, let pb = bb.baseAddress else { return 0 }
                        var dot: Float = 0
                        vDSP_dotpr(pa + i0, 1, pb + i0 + lag, 1, &dot, vDSP_Length(i1 - i0))
                        return Double(dot)
                    }
                }
            } else {
                c = Double(corr[lag + na - 1])
            }
            let r = Float(abs(c) / (ea * eb).squareRoot())
            if r > best { best = r }
        }
        return min(best, 1)
    }

    /// Loop detector (docs/04b): 20 probes of 2048 samples spread over seconds 1–10, each searched over
    /// seconds 11–40 (or to the end); returns the largest normalised correlation |r| found. 0 if too short.
    public static func literalRepeatMax(_ samples: [Float], sampleRate: Double) -> Float {
        let probe = 2048
        let probeStart = Int(sampleRate.rounded())
        let probeEnd = Int((10 * sampleRate).rounded())
        let regionStart = Int((11 * sampleRate).rounded())
        let regionEnd = min(samples.count, Int((40 * sampleRate).rounded()))
        guard probeEnd <= samples.count, regionEnd - regionStart >= probe else { return 0 }
        let regionLength = regionEnd - regionStart
        let n = RealFFT.nextPowerOfTwo(regionLength + probe)
        let fft = RealFFT(size: n)
        let half = n / 2
        let work = UnsafeMutablePointer<Float>.allocate(capacity: n)
        let xr = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let xi = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let pr = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let pi = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let br = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let bi = UnsafeMutablePointer<Float>.allocate(capacity: half)
        defer {
            work.deallocate(); xr.deallocate(); xi.deallocate(); pr.deallocate(); pi.deallocate()
            br.deallocate(); bi.deallocate()
        }
        let region = Array(samples[regionStart..<regionEnd])
        let energy = prefixSquares(region)
        work.initialize(repeating: 0, count: n)
        for i in 0..<regionLength { work[i] = region[i] }
        fft.forward(work, real: xr, imag: xi)
        let scale = 1 / Double(4 * n)
        let lastLag = regionLength - probe
        var best: Float = 0
        let spacing = Double(probeEnd - probe - probeStart) / 19
        for j in 0..<20 {
            let start = probeStart + Int((Double(j) * spacing).rounded())
            var probeEnergy = 0.0
            work.update(repeating: 0, count: n)
            for i in 0..<probe {
                let v = samples[start + i]
                work[i] = v
                probeEnergy += Double(v) * Double(v)
            }
            guard probeEnergy > 1e-20 else { continue }
            fft.forward(work, real: pr, imag: pi)
            // Correlation of probe against region: conj(P) · X.
            br.update(from: xr, count: half)
            bi.update(from: xi, count: half)
            Correlation.multiplyConjugate(pr, pi, into: br, bi, half: half)
            fft.inverse(real: br, imag: bi, output: work)
            for lag in 0...lastLag {
                let windowEnergy = energy[lag + probe] - energy[lag]
                guard windowEnergy > 1e-20 else { continue }
                let r = Float(abs(Double(work[lag]) * scale) / (probeEnergy * windowEnergy).squareRoot())
                if r > best { best = r }
            }
        }
        return min(best, 1)
    }

    /// Longest time (seconds) a narrow spectral line stays more than 15 dB above the median of the
    /// third octave around it, within [lowHz, highHz]. STFT 8192, Hann, hop 4096; a line may drift ±2 bins per frame.
    public static func narrowPeakRun(_ samples: [Float], sampleRate: Double, lowHz: Float, highHz: Float) -> Double {
        let size = 8192
        let hop = size / 2
        guard samples.count >= size else { return 0 }
        let analyzer = SpectrumAnalyzer(fftSize: size)
        let half = size / 2
        let binHz = sampleRate / Double(size)
        let k0 = max(2, Int((Double(lowHz) / binHz).rounded(.down)))
        let k1 = min(half - 3, Int((Double(highHz) / binHz).rounded(.up)))
        guard k1 >= k0 else { return 0 }
        let windowLow = UnsafeMutablePointer<Int>.allocate(capacity: half)
        let windowHigh = UnsafeMutablePointer<Int>.allocate(capacity: half)
        let db = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let power = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let scratch = UnsafeMutablePointer<Float>.allocate(capacity: half)
        var run = [Int](repeating: 0, count: half)
        var previous = [Int](repeating: 0, count: half)
        defer {
            windowLow.deallocate(); windowHigh.deallocate(); db.deallocate(); power.deallocate(); scratch.deallocate()
        }
        for k in k0...k1 {
            windowLow[k] = max(1, Int((Double(k) * pow(2, -1.0 / 6)).rounded(.down)))
            windowHigh[k] = min(half - 1, Int((Double(k) * pow(2, 1.0 / 6)).rounded(.up)))
        }
        var longest = 0
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var start = 0
            while start + size <= buffer.count {
                analyzer.computePower(base + start)
                analyzer.copyPower(into: power)
                for k in 1..<half { db[k] = 10 * log10f(max(power[k], 1e-18)) }
                swap(&run, &previous)
                for k in k0...k1 {
                    run[k] = 0
                    let v = db[k]
                    guard v >= db[k - 1], v >= db[k + 1] else { continue }
                    let lo = windowLow[k], hi = windowHigh[k]
                    let m = hi - lo + 1
                    scratch.update(from: db + lo, count: m)
                    let median = quickselect(scratch, m, m / 2)
                    guard v - median > 15 else { continue }
                    var carried = 0
                    for d in -2...2 where k + d >= 0 && k + d < half {
                        carried = max(carried, previous[k + d])
                    }
                    run[k] = carried + 1
                    longest = max(longest, run[k])
                }
                start += hop
            }
        }
        return Double(longest) * Double(hop) / sampleRate
    }

    // MARK: Private

    private static func meanSquare(_ slice: ArraySlice<Float>) -> Double {
        guard !slice.isEmpty else { return 0 }
        var sum = 0.0
        for x in slice { sum += Double(x) * Double(x) }
        return sum / Double(slice.count)
    }

    /// prefix[i] = Σ x[0..<i]², Double.
    private static func prefixSquares(_ x: [Float]) -> [Double] {
        var prefix = [Double](repeating: 0, count: x.count + 1)
        var sum = 0.0
        for i in 0..<x.count {
            sum += Double(x[i]) * Double(x[i])
            prefix[i + 1] = sum
        }
        return prefix
    }

    private static func insertSorted(_ array: inout [Float], _ value: Float) {
        var lo = 0, hi = array.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if array[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        array.insert(value, at: lo)
    }

    private static func removeSorted(_ array: inout [Float], _ value: Float) {
        var lo = 0, hi = array.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if array[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        if lo < array.count && array[lo] == value { array.remove(at: lo) }
    }

    /// k-th smallest of x[0..<n] (reorders x).
    private static func quickselect(_ x: UnsafeMutablePointer<Float>, _ n: Int, _ k: Int) -> Float {
        var lo = 0, hi = n - 1
        while lo < hi {
            let pivot = x[(lo + hi) / 2]
            var i = lo, j = hi
            while i <= j {
                while x[i] < pivot { i += 1 }
                while x[j] > pivot { j -= 1 }
                if i <= j {
                    let t = x[i]; x[i] = x[j]; x[j] = t
                    i += 1; j -= 1
                }
            }
            if k <= j { hi = j } else if k >= i { lo = i } else { return x[k] }
        }
        return x[k]
    }
}
