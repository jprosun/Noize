// Owner: noize-sound-nature. Thresholds: docs/04a-AM-THIEN-NHIEN.md ("Test chung" and §8 of each engine).
// Debug: tools/swift-test.sh noize-sound-nature --filter NatureEngineTests
// Benchmark: tools/swift-test.sh noize-sound-nature-release -c release --filter NatureEngineTests
// Auditions: NOIZE_AUDITIONS=1 tools/swift-test.sh noize-sound-nature --filter testExportAuditions
import Accelerate
import Foundation
import Testing
@testable import NoizeDSP

// MARK: - Catalog (decoded locally: NoizeDSPTests does not import NoizeCore)

private struct NatureCatalogFile: Decodable {
    struct Param: Decodable {
        let min: Double
        let max: Double
        let `default`: Double
        let label: String?
    }

    struct Engine: Decodable {
        let variants: [String]
        let params: [String: Param]
        let exposedOrder: [String]
    }

    struct Sound: Decodable {
        let id: String
        let engine: String
        let variant: String
        let params: [String: Double]
    }

    let engines: [String: Engine]
    let sounds: [Sound]
}

private enum Nature {
    static let engineNames: Set<String> = ["noise", "rain", "thunder", "water", "waves", "drips", "underwater", "wind", "fire"]
    static let sampleRate = 48_000.0
    static let seed: UInt64 = 42

    static let catalog: NatureCatalogFile = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()      // NoizeDSPTests
            .deletingLastPathComponent()      // Tests
            .deletingLastPathComponent()      // NoizeKit
            .appendingPathComponent("Sources/NoizeCore/Resources/catalog.json")
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(NatureCatalogFile.self, from: data)
        } catch {
            fatalError("catalog.json unreadable at \(url.path): \(error)")
        }
    }()

    static let soundIDs: [String] = catalog.sounds.filter { engineNames.contains($0.engine) }.map(\.id)
    /// Sounds with silences, measured by active RMS (docs/04a "Đo mức").
    static let sparseIDs: Set<String> = ["thunder_distant", "cave_drips", "after_rain"]
    static let continuousIDs: [String] = soundIDs.filter { !sparseIDs.contains($0) }

    static func sound(_ id: String) -> NatureCatalogFile.Sound {
        guard let s = catalog.sounds.first(where: { $0.id == id }) else { fatalError("unknown sound \(id)") }
        return s
    }

    static func engine(of id: String) -> NatureCatalogFile.Engine {
        guard let e = catalog.engines[sound(id).engine] else { fatalError("unknown engine for \(id)") }
        return e
    }

    /// Engine defaults merged with the sound's params, like `Catalog.resolvedParams`.
    static func params(_ id: String, overrides: [String: Float] = [:]) -> [String: Float] {
        let s = sound(id)
        var result: [String: Float] = [:]
        for (key, p) in engine(of: id).params { result[key] = Float(p.default) }
        for (key, v) in s.params { result[key] = Float(v) }
        for (key, v) in overrides { result[key] = v }
        return result
    }

    static func make(_ id: String, seed: UInt64 = Nature.seed, sampleRate: Double = Nature.sampleRate,
                     overrides: [String: Float] = [:]) -> SoundGenerator {
        let s = sound(id)
        guard let kind = EngineKind(rawValue: s.engine) else { fatalError("bad engine \(s.engine)") }
        let config = GeneratorConfig(sampleRate: sampleRate, seed: seed, variant: s.variant,
                                     params: params(id, overrides: overrides))
        return GeneratorFactory.make(kind, config: config)
    }

    static func render(_ g: SoundGenerator, seconds: Double, blockSize: Int = 512,
                       sampleRate: Double = Nature.sampleRate,
                       onBlock: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float]) {
        RenderHarness.render(g, sampleRate: sampleRate, seconds: seconds, blockSize: blockSize, onBlock: onBlock)
    }

    /// Labelled (user-facing) parameters of a sound.
    static func labelledKeys(_ id: String) -> [String] {
        let e = engine(of: id)
        return e.exposedOrder.filter { e.params[$0]?.label != nil }
    }
}

// MARK: - Debug hooks

private func eventCount(_ g: SoundGenerator) -> Int {
    switch g {
    case let e as NoiseEngine: return e.debugEventCount
    case let e as RainEngine: return e.debugEventCount
    case let e as ThunderEngine: return e.debugEventCount
    case let e as WaterEngine: return e.debugEventCount
    case let e as WavesEngine: return e.debugEventCount
    case let e as DripsEngine: return e.debugEventCount
    case let e as UnderwaterEngine: return e.debugEventCount
    case let e as WindEngine: return e.debugEventCount
    case let e as FireEngine: return e.debugEventCount
    default: return -1
    }
}

private func smoothed(_ g: SoundGenerator, _ key: String) -> Float {
    switch g {
    case let e as NoiseEngine: return e.debugSmoothed(key)
    case let e as RainEngine: return e.debugSmoothed(key)
    case let e as ThunderEngine: return e.debugSmoothed(key)
    case let e as WaterEngine: return e.debugSmoothed(key)
    case let e as WavesEngine: return e.debugSmoothed(key)
    case let e as DripsEngine: return e.debugSmoothed(key)
    case let e as UnderwaterEngine: return e.debugSmoothed(key)
    case let e as WindEngine: return e.debugSmoothed(key)
    case let e as FireEngine: return e.debugSmoothed(key)
    default: return .nan
    }
}

// MARK: - Measurements

private enum Measure {
    static func slice(_ x: [Float], from: Double, to: Double, sampleRate: Double = Nature.sampleRate) -> [Float] {
        let a = max(0, min(x.count, Int(from * sampleRate)))
        let b = max(a, min(x.count, Int(to * sampleRate)))
        return Array(x[a..<b])
    }

    /// Mean power of both channels, dBFS.
    static func rmsDb(_ l: [Float], _ r: [Float]) -> Float {
        var sl: Float = 0, sr: Float = 0
        vDSP_svesq(l, 1, &sl, vDSP_Length(l.count))
        vDSP_svesq(r, 1, &sr, vDSP_Length(r.count))
        let p = (Double(sl) + Double(sr)) / Double(max(1, l.count + r.count))
        return Float(10 * log10(max(p, 1e-30)))
    }

    /// Active RMS: 400 ms windows of both channels, keep those above −50 dBFS, average their power.
    static func activeRmsDb(_ l: [Float], _ r: [Float], sampleRate: Double = Nature.sampleRate) -> Float {
        let w = Int(0.4 * sampleRate)
        var kept = 0.0
        var count = 0
        var start = 0
        while start + w <= l.count {
            var sl: Float = 0, sr: Float = 0
            l.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + start, 1, &sl, vDSP_Length(w)) }
            r.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + start, 1, &sr, vDSP_Length(w)) }
            let p = (Double(sl) + Double(sr)) / Double(2 * w)
            if p > 1e-5 {
                kept += p
                count += 1
            }
            start += w
        }
        return count > 0 ? Float(10 * log10(kept / Double(count))) : -.infinity
    }

    /// Envelope in dB of both channels' mean power over consecutive windows.
    static func envelopeDb(_ l: [Float], _ r: [Float], windowMs: Double, sampleRate: Double = Nature.sampleRate) -> [Float] {
        let w = max(1, Int(windowMs * sampleRate / 1000))
        var out: [Float] = []
        out.reserveCapacity(l.count / w)
        var start = 0
        while start + w <= l.count {
            var sl: Float = 0, sr: Float = 0
            l.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + start, 1, &sl, vDSP_Length(w)) }
            r.withUnsafeBufferPointer { vDSP_svesq($0.baseAddress! + start, 1, &sr, vDSP_Length(w)) }
            let p = (Double(sl) + Double(sr)) / Double(2 * w)
            out.append(Float(10 * log10(max(p, 1e-15))))
            start += w
        }
        return out
    }

    static func mean(_ x: [Float]) -> Float {
        x.isEmpty ? 0 : x.reduce(0, +) / Float(x.count)
    }

    static func std(_ x: [Float]) -> Float {
        let m = mean(x)
        var s: Float = 0
        for v in x { s += (v - m) * (v - m) }
        return (s / Float(max(1, x.count))).squareRoot()
    }

    static func allFinite(_ x: [Float]) -> Bool {
        x.allSatisfy { $0.isFinite }
    }

    /// Pearson correlation at lag 0.
    static func correlation(_ a: [Float], _ b: [Float]) -> Float {
        let n = min(a.count, b.count)
        guard n > 1 else { return 0 }
        let ma = mean(Array(a[0..<n])), mb = mean(Array(b[0..<n]))
        var sab = 0.0, saa = 0.0, sbb = 0.0
        for i in 0..<n {
            let x = Double(a[i] - ma), y = Double(b[i] - mb)
            sab += x * y
            saa += x * x
            sbb += y * y
        }
        guard saa > 0, sbb > 0 else { return 0 }
        return Float(sab / (saa * sbb).squareRoot())
    }

    static func coefficientOfVariation(_ x: [Double]) -> Double {
        guard x.count > 1 else { return 0 }
        let m = x.reduce(0, +) / Double(x.count)
        let v = x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count)
        return v.squareRoot() / m
    }

    /// Largest normalised cross-correlation |r| between the probe x[probeStart ..< probeStart + probeLength]
    /// and every other window of x, skipping lags within `exclude` samples of the probe itself. With `other`, the
    /// probe is searched in `other` instead (no lags skipped): the chance level for a signal that never repeats.
    /// Overlap-save FFT correlation (docs/04a "Test chung" 5).
    static func maxRepeatCorrelation(_ x: [Float], probeStart: Int, probeLength: Int, exclude: Int,
                                     searchIn other: [Float]? = nil) -> Float {
        let y = other ?? x
        let skip = other == nil
        let n = y.count
        let p = probeLength
        guard probeStart + p <= n, n > p else { return 0 }
        let m = 1 << 18
        let log2m = vDSP_Length(18)
        guard let setup = vDSP_create_fftsetup(log2m, FFTRadix(kFFTRadix2)) else { return 1 }
        defer { vDSP_destroy_fftsetup(setup) }
        let half = m / 2
        var probe = [Float](repeating: 0, count: m)
        var probeEnergy = 0.0
        for i in 0..<p {
            probe[i] = x[probeStart + i]
            probeEnergy += Double(x[probeStart + i]) * Double(x[probeStart + i])
        }
        guard probeEnergy > 0 else { return 0 }
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + Double(y[i]) * Double(y[i]) }

        var pr = [Float](repeating: 0, count: half), pi = [Float](repeating: 0, count: half)
        var xr = [Float](repeating: 0, count: half), xi = [Float](repeating: 0, count: half)
        var block = [Float](repeating: 0, count: m)
        func forward(_ input: [Float], _ re: inout [Float], _ im: inout [Float]) {
            re.withUnsafeMutableBufferPointer { rb in
                im.withUnsafeMutableBufferPointer { ib in
                    var split = DSPSplitComplex(realp: rb.baseAddress!, imagp: ib.baseAddress!)
                    input.withUnsafeBufferPointer { ip in
                        ip.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2m, FFTDirection(FFT_FORWARD))
                }
            }
        }
        forward(probe, &pr, &pi)
        let step = m - p
        let lastLag = n - p
        let scale = 1 / Double(4 * m)
        var best: Float = 0
        var start = 0
        while start <= lastLag {
            let count = min(m, n - start)
            for i in 0..<m { block[i] = i < count ? y[start + i] : 0 }
            forward(block, &xr, &xi)
            // X · conj(P); element 0 packs DC (real) and Nyquist (imag).
            xr[0] *= pr[0]
            xi[0] *= pi[0]
            for k in 1..<half {
                let a = xr[k], b = xi[k], c = pr[k], d = pi[k]
                xr[k] = a * c + b * d
                xi[k] = b * c - a * d
            }
            xr.withUnsafeMutableBufferPointer { rb in
                xi.withUnsafeMutableBufferPointer { ib in
                    var split = DSPSplitComplex(realp: rb.baseAddress!, imagp: ib.baseAddress!)
                    vDSP_fft_zrip(setup, &split, 1, log2m, FFTDirection(FFT_INVERSE))
                    block.withUnsafeMutableBufferPointer { ob in
                        ob.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                            vDSP_ztoc(&split, 1, $0, 2, vDSP_Length(half))
                        }
                    }
                }
            }
            for j in 0..<step {
                let lag = start + j
                if lag > lastLag { break }
                if skip && abs(lag - probeStart) <= exclude { continue }
                let e = prefix[lag + p] - prefix[lag]
                guard e > 1e-12 else { continue }
                let r = Float(abs(Double(block[j]) * scale) / (probeEnergy * e).squareRoot())
                if r > best { best = r }
            }
            start += step
        }
        return best
    }

    /// Welch spectrum (power per bin, linear) of one channel.
    static func powerSpectrum(_ x: [Float], fftSize: Int = 8192) -> [Double] {
        let db = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: Nature.sampleRate, fftSize: fftSize)
        return db.map { pow(10, Double($0) / 10) }
    }

    /// Energy (sum of bin power) between two frequencies, dB.
    static func bandEnergyDb(_ power: [Double], fftSize: Int, lowHz: Double, highHz: Double) -> Double {
        let binHz = Nature.sampleRate / Double(fftSize)
        var sum = 0.0
        for k in 1..<power.count {
            let f = Double(k) * binHz
            if f >= lowHz && f <= highHz { sum += power[k] }
        }
        return 10 * log10(max(sum, 1e-30))
    }
}

/// Spec loudness window: 60 s after a 2 s lead-in (waves: 120 s; thunder: 300 s).
private func measuredLevel(_ id: String) -> (rms: Float, peak: Float, left: [Float], right: [Float]) {
    let g = Nature.make(id)
    switch id {
    case "thunder_distant":
        let out = Nature.render(g, seconds: 300)
        return (Measure.activeRmsDb(out.left, out.right), max(SignalStats.peak(out.left), SignalStats.peak(out.right)),
                out.left, out.right)
    case "cave_drips", "after_rain":
        let out = Nature.render(g, seconds: 62)
        let l = Measure.slice(out.left, from: 2, to: 62), r = Measure.slice(out.right, from: 2, to: 62)
        return (Measure.activeRmsDb(l, r), max(SignalStats.peak(out.left), SignalStats.peak(out.right)), l, r)
    default:
        let seconds: Double = Nature.sound(id).engine == "waves" ? 122 : 62
        let out = Nature.render(g, seconds: seconds)
        let l = Measure.slice(out.left, from: 2, to: seconds), r = Measure.slice(out.right, from: 2, to: seconds)
        return (Measure.rmsDb(l, r), max(SignalStats.peak(out.left), SignalStats.peak(out.right)), l, r)
    }
}

// MARK: - Common tests (every sound of the nine engines)

@Suite struct NatureEngineTests {
    /// −20 ± 1.5 dBFS (sparse sounds: active RMS −20 ± 2), peak ≤ −1 dBFS, finite, DC < 0.005.
    @Test(arguments: Nature.soundIDs)
    func testLevelPeakFiniteAndDC(_ id: String) {
        let m = measuredLevel(id)
        let tolerance: Float = Nature.sparseIDs.contains(id) ? 2 : 1.5
        #expect(abs(m.rms + 20) <= tolerance, "\(id): RMS \(m.rms) dBFS")
        #expect(m.peak <= 0.8913, "\(id): peak \(m.peak)")
        #expect(Measure.allFinite(m.left) && Measure.allFinite(m.right), "\(id): NaN/Inf")
        let dc = max(abs(SignalStats.dcOffset(m.left)), abs(SignalStats.dcOffset(m.right)))
        #expect(dc < 0.005, "\(id): DC \(dc)")
    }

    /// Same seed → identical; block 512 vs 333 identical; seed 43 decorrelated (|r| < 0.2).
    @Test(arguments: Nature.soundIDs)
    func testDeterministicAndBlockSizeIndependent(_ id: String) {
        let overrides: [String: Float] = id == "thunder_distant" ? ["interval": 15] : [:]
        let seconds: Double = id == "thunder_distant" ? 15 : 6
        let a = Nature.render(Nature.make(id, overrides: overrides), seconds: seconds)
        let b = Nature.render(Nature.make(id, overrides: overrides), seconds: seconds)
        let c = Nature.render(Nature.make(id, overrides: overrides), seconds: seconds, blockSize: 333)
        let d = Nature.render(Nature.make(id, seed: 43, overrides: overrides), seconds: seconds)
        #expect(a.left == b.left && a.right == b.right, "\(id): same seed differs")
        var maxDiff: Float = 0
        for i in 0..<a.left.count {
            maxDiff = max(maxDiff, abs(a.left[i] - c.left[i]), abs(a.right[i] - c.right[i]))
        }
        #expect(maxDiff < 1e-6, "\(id): block size changes output by \(maxDiff)")
        #expect(SignalStats.rmsDb(a.left) > -60, "\(id): silent")
        let r = Measure.correlation(a.left, d.left)
        #expect(abs(r) < 0.2, "\(id): seed 43 correlates \(r)")
    }

    /// At 44.1 kHz every sound stays finite, under the peak limit and within 1.5 dB of its 48 kHz level
    /// (same seed, same measurement window).
    @Test(arguments: Nature.soundIDs)
    func testLevelHoldsAt44100Hz(_ id: String) {
        let overrides: [String: Float] = id == "thunder_distant" ? ["interval": 15] : [:]
        // Wind gusts wander over tens of seconds and follow a different path at each rate: measure them longer.
        let engine = Nature.sound(id).engine
        let seconds: Double = engine == "wind" ? 242 : (engine == "thunder" || engine == "waves" ? 62 : 32)
        func level(_ fs: Double) -> (db: Float, peak: Float, finite: Bool) {
            let out = Nature.render(Nature.make(id, sampleRate: fs, overrides: overrides), seconds: seconds, sampleRate: fs)
            let start = Int(2 * fs)
            let l = Array(out.left[start...]), r = Array(out.right[start...])
            let db = Nature.sparseIDs.contains(id) ? Measure.activeRmsDb(l, r, sampleRate: fs) : Measure.rmsDb(l, r)
            return (db, max(SignalStats.peak(out.left), SignalStats.peak(out.right)),
                    Measure.allFinite(out.left) && Measure.allFinite(out.right))
        }
        let a = level(48_000), b = level(44_100)
        #expect(b.finite, "\(id) at 44.1 kHz: NaN/Inf")
        #expect(b.peak <= 0.8913, "\(id) at 44.1 kHz: peak \(b.peak)")
        #expect(abs(b.db - a.db) <= 1.5, "\(id): 44.1 kHz level \(b.db) dBFS vs 48 kHz \(a.db) dBFS")
    }

    /// render 3 s, reset(), render 3 s: identical.
    @Test(arguments: Nature.soundIDs)
    func testResetRestoresInitialState(_ id: String) {
        let overrides: [String: Float] = id == "thunder_distant" ? ["interval": 15] : [:]
        let seconds: Double = id == "thunder_distant" ? 9 : 3
        let g = Nature.make(id, overrides: overrides)
        let first = Nature.render(g, seconds: seconds)
        g.reset()
        let second = Nature.render(g, seconds: seconds)
        #expect(first.left == second.left && first.right == second.right, "\(id): reset differs")
    }

    /// A 2 s probe from second 1 never matches anywhere else in 120 s, checked on both channels. docs/04a asks
    /// |r| < 0.2; for narrow-band sounds (brown, deep, underwater, lake, distant surf) the same probe searched in
    /// an independent render (seed 43) already reaches 0.2 by chance, so the limit is max(0.2, chance + 0.05).
    /// A loop still reads near 1.
    @Test(arguments: Nature.continuousIDs)
    func testNoRepetitionOver120Seconds(_ id: String) {
        let out = Nature.render(Nature.make(id), seconds: 120)
        let independent = Nature.render(Nature.make(id, seed: 43), seconds: 120)
        let fs = Int(Nature.sampleRate)
        for (name, x, y) in [("L", out.left, independent.left), ("R", out.right, independent.right)] {
            let r = Measure.maxRepeatCorrelation(x, probeStart: fs, probeLength: 2 * fs, exclude: fs / 10)
            let chance = Measure.maxRepeatCorrelation(x, probeStart: fs, probeLength: 2 * fs, exclude: 0, searchIn: y)
            let threshold = max(0.2, chance + 0.05)
            #expect(r < threshold, "\(id) \(name): max correlation \(r) (chance level \(chance))")
        }
    }

    /// Parameter jumps min → max: no peak burst, no sample-step click, smoothing not instantaneous.
    @Test(arguments: ParamCase.all)
    func testParameterJumpDoesNotClick(_ c: ParamCase) {
        let fs = Nature.sampleRate
        let g = Nature.make(c.id, overrides: c.preRollOverrides)
        let before = Nature.render(g, seconds: c.preRollSeconds)
        g.setParameter(c.key, value: c.to)
        let tenMs = Nature.render(g, seconds: 0.01)
        let moved = smoothed(g, c.key)
        let after = Nature.render(g, seconds: 0.99)
        let afterL = tenMs.left + after.left, afterR = tenMs.right + after.right
        let preRollSamples = before.left.count
        // (a) peak in the 50 ms after the change ≤ peak of the pre-roll + 3 dB.
        let peakBefore = max(SignalStats.peak(before.left), SignalStats.peak(before.right))
        let n50 = Int(0.05 * fs)
        let peakAfter = max(SignalStats.peak(Array(afterL[0..<n50])), SignalStats.peak(Array(afterR[0..<n50])))
        #expect(peakAfter <= peakBefore * 1.4125 + 1e-4, "\(c): peak \(peakBefore) → \(peakAfter)")
        // (b) largest sample step in the 100 ms after ≤ that of the last second before + 0.05.
        let n100 = Int(0.1 * fs)
        let lastSecondL = Array(before.left[(preRollSamples - Int(fs))...])
        let lastSecondR = Array(before.right[(preRollSamples - Int(fs))...])
        let jumpBefore = max(SignalStats.maxSampleJump(lastSecondL), SignalStats.maxSampleJump(lastSecondR))
        let jumpAfter = max(SignalStats.maxSampleJump([before.left.last!] + Array(afterL[0..<n100])),
                            SignalStats.maxSampleJump([before.right.last!] + Array(afterR[0..<n100])))
        #expect(jumpAfter <= jumpBefore + 0.05, "\(c): step \(jumpBefore) → \(jumpAfter)")
        // (c) after 10 ms the smoothed value has covered less than 25 % of the way.
        if !c.appliesAtNextEvent {
            let fraction = abs(moved - c.from) / max(abs(c.to - c.from), 1e-6)
            #expect(fraction < 0.25, "\(c): moved \(fraction) of the way in 10 ms")
        }
        #expect(Measure.allFinite(afterL) && Measure.allFinite(afterR))
    }
}

/// Literal-repeat threshold: 0.2 (docs/04a); narrow low-frequency sounds use their measured random-correlation
/// ceiling (see docs/progress/noize-sound-nature.md, "Không lặp").
/// One labelled parameter of one sound, for the click test.
struct ParamCase: CustomStringConvertible, Sendable {
    let id: String
    let key: String
    let from: Float
    let to: Float
    let preRollSeconds: Double
    let preRollOverrides: [String: Float]
    let appliesAtNextEvent: Bool

    var description: String { "\(id).\(key) \(from)→\(to)" }

    static let all: [ParamCase] = Nature.soundIDs.flatMap { id -> [ParamCase] in
        let engine = Nature.engine(of: id)
        return Nature.labelledKeys(id).compactMap { key -> ParamCase? in
            guard let p = engine.params[key] else { return nil }
            var from = Float(p.min)
            var overrides: [String: Float] = [:]
            var preRoll = 2.0
            let engineName = Nature.sound(id).engine
            if engineName == "thunder" {
                // Change in the middle of a rumble: interval 15 puts the first strike before 7.5 s.
                overrides["interval"] = 15
                preRoll = 10
            }
            if engineName == "drips" {
                // Sparse drops: start from the catalog value with a longer pre-roll so the "before" window has drops.
                from = Nature.params(id)[key] ?? from
                preRoll = 6
            }
            overrides[key] = from
            if engineName == "thunder" && key == "interval" { overrides[key] = 15 }
            let nextEvent = (engineName == "thunder" && key == "interval") || (engineName == "waves" && key == "period")
            return ParamCase(id: id, key: key, from: engineName == "thunder" && key == "interval" ? 15 : from,
                             to: Float(p.max), preRollSeconds: preRoll, preRollOverrides: overrides,
                             appliesAtNextEvent: nextEvent)
        }
    }
}

// MARK: - Engine-specific tests (docs/04a §8 of each engine)

private enum Probe {
    static let fs = Nature.sampleRate

    static func render(_ id: String, seconds: Double, overrides: [String: Float] = [:],
                       seed: UInt64 = Nature.seed) -> (left: [Float], right: [Float]) {
        Nature.render(Nature.make(id, seed: seed, overrides: overrides), seconds: seconds)
    }

    /// Both channels from `from` seconds on.
    static func tail(_ out: (left: [Float], right: [Float]), from: Double) -> (left: [Float], right: [Float]) {
        let end = Double(out.left.count) / fs
        return (Measure.slice(out.left, from: from, to: end), Measure.slice(out.right, from: from, to: end))
    }

    /// Times (s) at which `debugEventCount` grew, at 64-sample resolution.
    static func eventTimes(_ g: SoundGenerator, seconds: Double) -> [Double] {
        var times: [Double] = []
        var last = eventCount(g)
        let block = 64
        _ = RenderHarness.render(g, sampleRate: fs, seconds: seconds, blockSize: block) { i in
            let c = eventCount(g)
            if c > last {
                for _ in 0..<(c - last) { times.append(Double(i * block) / fs) }
                last = c
            }
        }
        let c = eventCount(g)
        if c > last { for _ in 0..<(c - last) { times.append(seconds) } }
        return times
    }

    static func intervals(_ t: [Double]) -> [Double] {
        t.count < 2 ? [] : (1..<t.count).map { t[$0] - t[$0 - 1] }
    }

    /// Sum of Welch bin power between two frequencies, dB.
    static func bandDb(_ x: [Float], _ low: Double, _ high: Double, fftSize: Int = 8192) -> Double {
        Measure.bandEnergyDb(Measure.powerSpectrum(x, fftSize: fftSize), fftSize: fftSize, lowHz: low, highHz: high)
    }

    /// Mean-removed normalised autocorrelation of `x` at `lag`.
    static func autocorrelation(_ x: [Float], lag: Int) -> Float {
        guard lag < x.count - 1 else { return 0 }
        return Measure.correlation(Array(x[0..<(x.count - lag)]), Array(x[lag...]))
    }

    /// RMS in dB of consecutive windows of both channels.
    static func windowRmsDb(_ l: [Float], _ r: [Float], seconds: Double) -> [Float] {
        Measure.envelopeDb(l, r, windowMs: seconds * 1000)
    }

    /// Level used by the spec for a sound: active RMS for sparse sounds, plain RMS otherwise.
    static func levelDb(_ id: String, _ l: [Float], _ r: [Float]) -> Float {
        Nature.sparseIDs.contains(id) ? Measure.activeRmsDb(l, r) : Measure.rmsDb(l, r)
    }

    /// Envelope (dB, 200 ms) of `x` after a band filter chain.
    static func filteredEnvelope(_ x: [Float], highpassHz: Float?, lowpassHz: Float?) -> [Float] {
        var hp = Biquad(), lp = Biquad()
        if let h = highpassHz { hp.setHighpass(h, q: 0.707, sampleRate: fs) }
        if let l = lowpassHz { lp.setLowpass(l, q: 0.707, sampleRate: fs) }
        var y = x
        for i in 0..<y.count {
            var v = y[i]
            if highpassHz != nil { v = hp.process(v) }
            if lowpassHz != nil { v = lp.process(v) }
            y[i] = v
        }
        return Measure.envelopeDb(y, y, windowMs: 200)
    }
}

/// A sound with an expected range of some measure.
struct RangeCase: CustomStringConvertible, Sendable {
    let id: String
    let low: Float
    let high: Float
    var description: String { "\(id) \(low)…\(high)" }
}

/// Noise colour slope case (docs/04a §1.8).
struct SlopeCase: CustomStringConvertible, Sendable {
    let id: String
    let slope: Float
    let tolerance: Float
    let fromHz: Float
    var description: String { "\(id) \(slope)±\(tolerance) dB/oct" }
}

extension NatureEngineTests {
    @Suite struct Noise {
        @Test(arguments: [SlopeCase(id: "white", slope: 0, tolerance: 0.5, fromHz: 100),
                          SlopeCase(id: "pink", slope: -3, tolerance: 0.5, fromHz: 100),
                          SlopeCase(id: "brown", slope: -6, tolerance: 0.7, fromHz: 100),
                          SlopeCase(id: "blue", slope: 3, tolerance: 0.7, fromHz: 200),
                          SlopeCase(id: "violet", slope: 6, tolerance: 0.8, fromHz: 200)])
        func testColouredNoiseSpectralSlope(_ c: SlopeCase) {
            let l = Probe.tail(Probe.render(c.id, seconds: 42), from: 2).left
            let slope = SpectrumAnalyzer.slopeDbPerOctave(l, sampleRate: Probe.fs, fromHz: c.fromHz, toHz: 8000)
            #expect(abs(slope - c.slope) <= c.tolerance, "\(c.id): slope \(slope) dB/oct")
        }

        @Test func testGreyFollowsCappedInverseAWeighting() {
            let grey = SpectrumAnalyzer.octaveBandLevelsDb(Probe.tail(Probe.render("grey", seconds: 42), from: 2).left,
                                                           sampleRate: Probe.fs)
            let pink = SpectrumAnalyzer.octaveBandLevelsDb(Probe.tail(Probe.render("pink", seconds: 42), from: 2).left,
                                                           sampleRate: Probe.fs)
            let reference = grey[5] - pink[5]
            // Bands 63 Hz … 16 kHz (index 1 … 9): expected difference and tolerance; 1 kHz is the reference.
            let expected: [(Int, Float, Float)] = [(1, 11.5, 2.5), (2, 11, 2.5), (3, 6, 2), (4, 2, 1.5), (6, -1.2, 1),
                                                   (7, -1, 1), (8, 1.5, 1.5), (9, 4, 2)]
            for (band, value, tolerance) in expected {
                let d = grey[band] - pink[band] - reference
                #expect(abs(d - value) <= tolerance, "grey band \(band): \(d) dB, expected \(value) ± \(tolerance)")
            }
        }

        @Test func testGreenIsAMidBand() {
            let l = Probe.tail(Probe.render("green", seconds: 42), from: 2).left
            let centroid = SpectrumAnalyzer.centroidHz(l, sampleRate: Probe.fs)
            let bands = SpectrumAnalyzer.octaveBandLevelsDb(l, sampleRate: Probe.fs)
            #expect(centroid >= 450 && centroid <= 900, "green centroid \(centroid)")
            #expect(bands[2] <= bands[4] - 8, "green 125 Hz \(bands[2]) vs 500 Hz \(bands[4])")
            #expect(bands[7] <= bands[4] - 12, "green 4 kHz \(bands[7]) vs 500 Hz \(bands[4])")
        }

        @Test func testDeepHasNothingAbove400Hz() {
            let l = Probe.tail(Probe.render("deep", seconds: 32), from: 2).left
            let high = Probe.bandDb(l, 400, 20_000), low = Probe.bandDb(l, 40, 180)
            #expect(high <= low - 25, "deep: >400 Hz \(high) dB vs 40–180 Hz \(low) dB")
        }

        @Test func testSoftIsDarkerPink() {
            let soft = Probe.tail(Probe.render("soft", seconds: 42), from: 2).left
            let pink = Probe.tail(Probe.render("pink", seconds: 42), from: 2).left
            let s8 = SpectrumAnalyzer.octaveBandLevelsDb(soft, sampleRate: Probe.fs)[8]
            let p8 = SpectrumAnalyzer.octaveBandLevelsDb(pink, sampleRate: Probe.fs)[8]
            #expect(s8 <= p8 - 12, "soft 8 kHz \(s8) vs pink \(p8)")
            let slope = SpectrumAnalyzer.slopeDbPerOctave(soft, sampleRate: Probe.fs, fromHz: 100, toHz: 2000)
            #expect(abs(slope + 3) <= 0.7, "soft slope \(slope)")
        }

        @Test(arguments: ["white", "pink", "brown", "grey", "blue", "violet", "green", "deep", "soft"])
        func testStereoWidthSetsLeftRightCorrelation(_ id: String) {
            func r(_ w: Float) -> Float {
                let out = Probe.tail(Probe.render(id, seconds: 12, overrides: ["stereoWidth": w]), from: 2)
                return Measure.correlation(out.left, out.right)
            }
            let r08 = r(0.8), r0 = r(0), r1 = r(1)
            #expect(abs(r08 - 0.22) <= 0.05, "\(id) w 0.8: \(r08)")
            #expect(r0 >= 0.99, "\(id) w 0: \(r0)")
            #expect(abs(r1) < 0.03, "\(id) w 1: \(r1)")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Rain {
        static let variants = ["rain_light", "rain_heavy", "rain_tin_roof", "rain_window", "rain_leaves", "rain_tent"]

        @Test(arguments: [(Float(0.3), Float(344)), (0.5, 597), (0.85, 1571)].map { RangeCase(id: "\($0.0)", low: $0.1, high: $0.1) })
        func testDropDensityFollowsIntensity(_ c: RangeCase) {
            let intensity = Float(c.id) ?? 0
            let g = Nature.make("rain_heavy", overrides: ["intensity": intensity, "distance": 0])
            _ = Nature.render(g, seconds: 60)
            let perSecond = Float(eventCount(g)) / 60
            #expect(abs(perSecond - c.low) <= 0.15 * c.low, "intensity \(intensity): \(perSecond) drops/s")
        }

        @Test(arguments: [RangeCase(id: "rain_light", low: 2500, high: 6500), RangeCase(id: "rain_heavy", low: 1500, high: 4500),
                          RangeCase(id: "rain_tin_roof", low: 1800, high: 3800), RangeCase(id: "rain_window", low: 900, high: 2500),
                          RangeCase(id: "rain_leaves", low: 3000, high: 7000), RangeCase(id: "rain_tent", low: 500, high: 1800)])
        func testRainSpectralCentroid(_ c: RangeCase) {
            let l = Probe.tail(Probe.render(c.id, seconds: 32), from: 2).left
            let centroid = SpectrumAnalyzer.centroidHz(l, sampleRate: Probe.fs)
            #expect(centroid >= c.low && centroid <= c.high, "\(c.id): centroid \(centroid)")
        }

        @Test func testTinRoofRingsAtResonance() {
            let l = Probe.tail(Probe.render("rain_tin_roof", seconds: 32), from: 2).left
            let size = 8192
            let db = SpectrumAnalyzer.averageMagnitudesDb(l, sampleRate: Probe.fs, fftSize: size)
            let binHz = Probe.fs / Double(size)
            let k0 = Int(2000 / binHz), k1 = Int(4000 / binHz)
            var best = k0
            var power = 0.0
            for k in k0...k1 {
                if db[k] > db[best] { best = k }
                power += pow(10, Double(db[k]) / 10)
            }
            let meanDb = Float(10 * log10(power / Double(k1 - k0 + 1)))
            let peakHz = Float(Double(best) * binHz)
            #expect(abs(peakHz - 2800) <= 0.03 * 2800, "tin peak at \(peakHz) Hz")
            #expect(db[best] - meanDb >= 6, "tin peak \(db[best] - meanDb) dB above the 2–4 kHz mean")
        }

        @Test(arguments: variants)
        func testRainEnvelopeMovesButNeverDrops(_ id: String) {
            let out = Probe.tail(Probe.render(id, seconds: 62), from: 2)
            let envelope = Measure.envelopeDb(out.left, out.right, windowMs: 200)
            let std = Measure.std(envelope)
            #expect(std >= 0.5 && std <= 4, "\(id): 200 ms envelope std \(std) dB")
            #expect((envelope.min() ?? -200) > -45, "\(id): quietest window \(envelope.min() ?? -200) dBFS")
        }

        @Test(arguments: variants)
        func testRainBreathes(_ id: String) {
            let out = Probe.render(id, seconds: 120)
            let windows = Probe.windowRmsDb(out.left, out.right, seconds: 5)
            let range = (windows.max() ?? 0) - (windows.min() ?? 0)
            #expect(range >= 1 && range <= 6, "\(id): 5 s RMS range \(range) dB")
        }

        @Test(arguments: variants)
        func testIntensityRaisesRainLevel(_ id: String) {
            func level(_ i: Float) -> Float {
                let out = Probe.tail(Probe.render(id, seconds: 32, overrides: ["intensity": i]), from: 2)
                return Measure.rmsDb(out.left, out.right)
            }
            let rise = level(1) - level(0)
            #expect(rise >= 5 && rise <= 12, "\(id): intensity 0 → 1 raises RMS by \(rise) dB")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Thunder {
        @Test func testThunderLongTermLevel() {
            let out = Probe.render("thunder_distant", seconds: 300)
            let rms = Measure.rmsDb(out.left, out.right)
            #expect(rms >= -32 && rms <= -24, "thunder 300 s RMS \(rms) dBFS")
        }

        @Test(arguments: [RangeCase(id: "60", low: 3, high: 8), RangeCase(id: "15", low: 14, high: 30)])
        func testThunderStrikeCount(_ c: RangeCase) {
            let interval = Float(c.id) ?? 60
            let g = Nature.make("thunder_distant", overrides: ["interval": interval])
            let times = Probe.eventTimes(g, seconds: 300)
            #expect(Float(times.count) >= c.low && Float(times.count) <= c.high, "interval \(interval): \(times.count) strikes")
            #expect((times.first ?? 1e9) < Double(max(4, 0.5 * interval)), "interval \(interval): first strike at \(times.first ?? -1) s")
        }

        @Test func testThunderIntervalsAreIrregular() {
            let times = Probe.eventTimes(Nature.make("thunder_distant", overrides: ["interval": 15]), seconds: 300)
            let cv = Measure.coefficientOfVariation(Probe.intervals(times))
            #expect(cv >= 0.15, "thunder interval CV \(cv)")
        }

        @Test func testThunderIsLowFrequency() {
            let out = Probe.render("thunder_distant", seconds: 120, overrides: ["interval": 15])
            let high = Probe.bandDb(out.left, 1000, 20_000), low = Probe.bandDb(out.left, 40, 400)
            #expect(high <= low - 20, "thunder: >1 kHz \(high) dB vs 40–400 Hz \(low) dB")
        }

        @Test func testConsecutiveStrikesDiffer() {
            let g = Nature.make("thunder_distant", overrides: ["interval": 15])
            var times: [Double] = []
            var last = 0
            let out = RenderHarness.render(g, sampleRate: Probe.fs, seconds: 200, blockSize: 64) { i in
                let c = eventCount(g)
                if c > last { times.append(Double(i * 64) / Probe.fs); last = c }
            }
            #expect(times.count >= 3, "thunder: only \(times.count) strikes")
            let n = Int(2 * Probe.fs)
            for k in 0..<max(0, times.count - 1) {
                let a0 = Int(times[k] * Probe.fs), b0 = Int(times[k + 1] * Probe.fs)
                guard b0 + n <= out.left.count else { break }
                let r = SignalStats.maxNormalizedCrossCorrelation(Array(out.left[a0..<(a0 + n)]), Array(out.left[b0..<(b0 + n)]),
                                                                  maxLag: 4800)
                #expect(r < 0.3, "strikes \(k) and \(k + 1): correlation \(r)")
            }
            // The literal-repeat probe from the first strike (the first second may be silent).
            if let first = times.first {
                let start = Int(first * Probe.fs)
                let r = Measure.maxRepeatCorrelation(out.left, probeStart: start, probeLength: n, exclude: Int(Probe.fs) / 10)
                #expect(r < 0.3, "thunder: probe from the first strike repeats with r \(r)")
            }
        }
    }
}

extension NatureEngineTests {
    @Suite struct Water {
        @Test func testStreamBubbleDensity() {
            let g = Nature.make("stream", overrides: ["flow": 0.5])
            _ = Nature.render(g, seconds: 60)
            let perSecond = Float(eventCount(g)) / 60
            #expect(abs(perSecond - 140) <= 0.12 * 140, "stream: \(perSecond) bubbles/s")
        }

        /// Wave 5 (owner feedback #12, docs/11): the fountain's hiss above 4 kHz was cut and its bubbles made larger, so its
        /// centroid moved from ≈ 2.7 kHz down to ≈ 1.6 kHz; the range follows.
        @Test(arguments: [RangeCase(id: "stream", low: 900, high: 2800), RangeCase(id: "waterfall", low: 700, high: 2200),
                          RangeCase(id: "fountain", low: 1200, high: 3000)])
        func testWaterSpectralCentroid(_ c: RangeCase) {
            let l = Probe.tail(Probe.render(c.id, seconds: 32), from: 2).left
            let centroid = SpectrumAnalyzer.centroidHz(l, sampleRate: Probe.fs)
            #expect(centroid >= c.low && centroid <= c.high, "\(c.id): centroid \(centroid)")
        }

        @Test(arguments: [RangeCase(id: "stream", low: 1.5, high: 100), RangeCase(id: "waterfall", low: 0.5, high: 2)])
        func testWaterTexture(_ c: RangeCase) {
            let out = Probe.tail(Probe.render(c.id, seconds: 32), from: 2)
            let std = Measure.std(Measure.envelopeDb(out.left, out.right, windowMs: 20))
            #expect(std >= c.low && std <= c.high, "\(c.id): 20 ms envelope std \(std) dB")
        }

        /// No narrow line 15 dB over its third octave for two consecutive 85 ms hops (`narrowPeakRun` resolution;
        /// docs/04a asks for nothing longer than 80 ms).
        @Test(arguments: ["stream", "waterfall", "fountain"])
        func testWaterDoesNotWhistle(_ id: String) {
            let out = Probe.tail(Probe.render(id, seconds: 32), from: 2)
            let run = SignalStats.narrowPeakRun(out.left, sampleRate: Probe.fs, lowHz: 200, highHz: 8000)
            #expect(run < 0.1, "\(id): narrow line lasts \(run) s")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Waves {
        @Test(arguments: [RangeCase(id: "ocean_waves", low: 9, high: 15), RangeCase(id: "lake_lapping", low: 24, high: 40)])
        func testWaveCount(_ c: RangeCase) {
            let period: Float = c.id == "lake_lapping" ? 4 : 10
            let times = Probe.eventTimes(Nature.make(c.id, overrides: ["period": period]), seconds: 120)
            #expect(Float(times.count) >= c.low && Float(times.count) <= c.high, "\(c.id) period \(period): \(times.count) waves")
            let cv = Measure.coefficientOfVariation(Probe.intervals(times))
            #expect(cv >= 0.15, "\(c.id): interval CV \(cv)")
        }

        @Test(arguments: ["ocean_waves", "lake_lapping", "distant_surf"])
        func testShoreNeverFallsSilent(_ id: String) {
            let out = Probe.tail(Probe.render(id, seconds: 122), from: 2)
            let envelope = Measure.envelopeDb(out.left, out.right, windowMs: 200)
            #expect((envelope.min() ?? -200) > -42, "\(id): quietest 200 ms window \(envelope.min() ?? -200) dBFS")
        }

        /// The 200 ms envelope's autocorrelation has a broad peak within period ± 30 %, below 0.8.
        @Test(arguments: ["ocean_waves", "lake_lapping", "distant_surf"])
        func testWavesHaveARhythmThatIsNotMechanical(_ id: String) {
            let period = Double(Nature.params(id)["period"] ?? 10)
            let out = Probe.tail(Probe.render(id, seconds: 122), from: 2)
            let envelope = Measure.envelopeDb(out.left, out.right, windowMs: 200)
            let step = 0.2
            let lags = Int(0.7 * period / step)...Int(1.3 * period / step)
            let peak = lags.map { Probe.autocorrelation(envelope, lag: $0) }.max() ?? 0
            let trough = (Int(0.3 * period / step)...Int(0.6 * period / step)).map { Probe.autocorrelation(envelope, lag: $0) }.min() ?? 0
            #expect(peak > trough + 0.05, "\(id): no autocorrelation peak near the period (\(peak) vs \(trough))")
            #expect(peak < 0.8, "\(id): autocorrelation peak \(peak)")
        }

        @Test func testDistantSurfIsDarkerThanOcean() {
            let ocean = Probe.tail(Probe.render("ocean_waves", seconds: 62), from: 2).left
            let distant = Probe.tail(Probe.render("distant_surf", seconds: 62), from: 2).left
            let o = Probe.bandDb(ocean, 4000, 20_000), d = Probe.bandDb(distant, 4000, 20_000)
            #expect(d <= o - 10, "distant_surf >4 kHz \(d) dB vs ocean \(o) dB")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Drips {
        @Test(arguments: [RangeCase(id: "cave_drips", low: 72, high: 72), RangeCase(id: "after_rain", low: 180, high: 180)])
        func testDropCount(_ c: RangeCase) {
            let g = Nature.make(c.id)
            _ = Nature.render(g, seconds: 60)
            let count = Float(eventCount(g))
            #expect(abs(count - c.low) <= 0.15 * c.low, "\(c.id): \(count) drops in 60 s")
        }

        @Test(arguments: ["cave_drips", "after_rain"])
        func testDryDropPitch(_ id: String) {
            let l = Probe.tail(Probe.render(id, seconds: 62, overrides: ["space": 0]), from: 2).left
            let centroid = SpectrumAnalyzer.centroidHz(l, sampleRate: Probe.fs)
            #expect(centroid >= 700 && centroid <= 2600, "\(id) space 0: centroid \(centroid)")
        }

        /// Energy 300–600 ms after isolated drops: space 0.85 at least 10 dB above space 0 (same seed, same drops).
        @Test func testCaveReverbTail() {
            let dryEngine = Nature.make("cave_drips", overrides: ["space": 0])
            let times = Probe.eventTimes(dryEngine, seconds: 62)
            let dry = Probe.render("cave_drips", seconds: 62, overrides: ["space": 0])
            let wet = Probe.render("cave_drips", seconds: 62, overrides: ["space": 0.85])
            var eDry = 0.0, eWet = 0.0, used = 0
            for t in times where t > 2 && t < 61 {
                guard times.allSatisfy({ $0 <= t || $0 > t + 0.65 }) else { continue }
                let a = Int((t + 0.3) * Probe.fs), b = Int((t + 0.6) * Probe.fs)
                for k in a..<min(b, dry.left.count) {
                    eDry += Double(dry.left[k] * dry.left[k] + dry.right[k] * dry.right[k])
                    eWet += Double(wet.left[k] * wet.left[k] + wet.right[k] * wet.right[k])
                }
                used += 1
            }
            #expect(used >= 5, "only \(used) isolated drops")
            let gain = 10 * log10(max(eWet, 1e-30) / max(eDry, 1e-30))
            #expect(gain >= 10, "space 0.85 tail is \(gain) dB above space 0")
        }

        @Test func testDripSourceIsNearlyRegular() {
            guard let g = Nature.make("cave_drips") as? DripsEngine else {
                Issue.record("cave_drips is not a DripsEngine")
                return
            }
            g.debugRecordSource0 = true
            _ = Nature.render(g, seconds: 120)
            let t = g.debugSource0Times.map { Double($0) / Probe.fs }
            let cv = Measure.coefficientOfVariation(Probe.intervals(t))
            #expect(t.count >= 10, "source 0 dripped \(t.count) times")
            #expect(cv >= 0.08 && cv <= 0.25, "source 0 interval CV \(cv)")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Underwater {
        @Test(arguments: [RangeCase(id: "underwater", low: 0, high: 450), RangeCase(id: "aquarium", low: 600, high: 2500)])
        func testUnderwaterSpectralCentroid(_ c: RangeCase) {
            let l = Probe.tail(Probe.render(c.id, seconds: 32), from: 2).left
            let centroid = SpectrumAnalyzer.centroidHz(l, sampleRate: Probe.fs)
            #expect(centroid >= c.low && centroid <= c.high, "\(c.id): centroid \(centroid)")
        }

        @Test func testAquariumHumStandsOutGently() {
            let l = Probe.tail(Probe.render("aquarium", seconds: 32), from: 2).left
            let size = 1 << 15
            let db = SpectrumAnalyzer.averageMagnitudesDb(l, sampleRate: Probe.fs, fftSize: size)
            let binHz = Probe.fs / Double(size)
            let peakBin = Int((50 / binHz).rounded())
            let peak = (peakBin - 2...peakBin + 2).map { db[$0] }.max() ?? -180
            var neighbours: [Float] = []
            for k in Int(40 / binHz)...Int(60 / binHz) where abs(k - peakBin) > 3 { neighbours.append(db[k]) }
            let floor = 10 * log10(neighbours.map { pow(10, $0 / 10) }.reduce(0, +) / Float(neighbours.count))
            #expect(peak - floor >= 6 && peak - floor <= 20, "aquarium 50 Hz hum \(peak - floor) dB above 40–60 Hz")
        }

        /// 61 chains per 60 s ± 20 %, counted over 180 s: in 60 s the Poisson spread alone (σ ≈ 13 %) often reaches 20 %.
        @Test func testDeepBubbleChainDensity() {
            let g = Nature.make("underwater", overrides: ["bubbles": 0.3])
            _ = Nature.render(g, seconds: 180)
            let perMinute = Float(eventCount(g)) / 3
            #expect(abs(perMinute - 61) <= 0.2 * 61, "deep: \(perMinute) chains per 60 s")
        }

        @Test func testAquariumFizzDensity() {
            let g = Nature.make("aquarium", overrides: ["bubbles": 0.75])
            _ = Nature.render(g, seconds: 60)
            let perSecond = Float(eventCount(g)) / 60
            #expect(abs(perSecond - 500) <= 0.12 * 500, "aquarium: \(perSecond) fizz/s")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Wind {
        @Test(arguments: [RangeCase(id: "wind_soft", low: 1, high: 3), RangeCase(id: "wind_strong", low: 3, high: 9),
                          RangeCase(id: "wind_forest", low: 2, high: 6), RangeCase(id: "wind_mountain", low: 2, high: 7)])
        func testWindDynamics(_ c: RangeCase) {
            let out = Probe.tail(Probe.render(c.id, seconds: 122), from: 2)
            let std = Measure.std(Measure.envelopeDb(out.left, out.right, windowMs: 200))
            #expect(std >= c.low && std <= c.high, "\(c.id): 200 ms envelope std \(std) dB")
        }

        @Test(arguments: ["wind_soft", "wind_strong", "wind_forest", "wind_mountain"])
        func testWindIsNotPeriodic(_ id: String) {
            let out = Probe.tail(Probe.render(id, seconds: 182), from: 2)
            let envelope = Measure.envelopeDb(out.left, out.right, windowMs: 200)
            let worst = (25...300).map { Probe.autocorrelation(envelope, lag: $0) }.max() ?? 1
            #expect(worst < 0.5, "\(id): envelope autocorrelation \(worst) at 5–60 s")
        }

        @Test(arguments: [RangeCase(id: "wind_soft", low: 300, high: 1200), RangeCase(id: "wind_strong", low: 500, high: 2200),
                          RangeCase(id: "wind_forest", low: 1500, high: 5000), RangeCase(id: "wind_mountain", low: 250, high: 1000)])
        func testWindSpectralCentroid(_ c: RangeCase) {
            let l = Probe.tail(Probe.render(c.id, seconds: 62), from: 2).left
            let centroid = SpectrumAnalyzer.centroidHz(l, sampleRate: Probe.fs)
            #expect(centroid >= c.low && centroid <= c.high, "\(c.id): centroid \(centroid)")
        }

        /// Core envelope (below 2 kHz) against the 3–9 kHz rustle envelope 0.3 s later: r ≥ 0.5.
        @Test func testForestRustleFollowsGusts() {
            let l = Probe.tail(Probe.render("wind_forest", seconds: 122), from: 2).left
            let core = Probe.filteredEnvelope(l, highpassHz: nil, lowpassHz: 2000)
            let rustle = Probe.filteredEnvelope(l, highpassHz: 3000, lowpassHz: 9000)
            let lag = 2   // 0.4 s at 200 ms windows, nearest to 0.3 s that keeps the delay
            let r = Measure.correlation(Array(core[0..<(core.count - lag)]), Array(rustle[lag...]))
            let r0 = Measure.correlation(Array(core[0..<(core.count - 1)]), Array(rustle[1...]))
            #expect(max(r, r0) >= 0.5, "forest: core/rustle correlation \(r0) (0.2 s), \(r) (0.4 s)")
        }

        @Test(arguments: ["wind_soft", "wind_strong", "wind_forest", "wind_mountain"])
        func testZeroStrengthStillBlows(_ id: String) {
            let out = Probe.tail(Probe.render(id, seconds: 22, overrides: ["strength": 0]), from: 2)
            let rms = Measure.rmsDb(out.left, out.right)
            #expect(rms > -34, "\(id) strength 0: RMS \(rms) dBFS")
        }
    }
}

extension NatureEngineTests {
    @Suite struct Fire {
        @Test(arguments: [RangeCase(id: "campfire", low: 7.4, high: 7.4), RangeCase(id: "fireplace", low: 2.0, high: 2.0)])
        func testCrackleClusterRate(_ c: RangeCase) {
            let times = Probe.eventTimes(Nature.make(c.id), seconds: 60)
            let perSecond = Float(times.count) / 60
            #expect(abs(perSecond - c.low) <= 0.15 * c.low, "\(c.id): \(perSecond) clusters/s")
            let cv = Measure.coefficientOfVariation(Probe.intervals(times))
            #expect(cv >= 0.7, "\(c.id): cluster interval CV \(cv)")
        }

        @Test(arguments: ["campfire", "fireplace"])
        func testCracklesAreNotPainful(_ id: String) {
            let m = measuredLevel(id)
            let crest = 20 * log10(m.peak) - m.rms
            #expect(crest <= 18, "\(id): peak − RMS \(crest) dB")
        }

        @Test func testFireSpectralCentroids() {
            let campfire = SpectrumAnalyzer.centroidHz(Probe.tail(Probe.render("campfire", seconds: 32), from: 2).left,
                                                       sampleRate: Probe.fs)
            let fireplace = SpectrumAnalyzer.centroidHz(Probe.tail(Probe.render("fireplace", seconds: 32), from: 2).left,
                                                        sampleRate: Probe.fs)
            #expect(campfire >= 300 && campfire <= 1500, "campfire centroid \(campfire)")
            #expect(fireplace >= 200 && fireplace <= 1000, "fireplace centroid \(fireplace)")
            #expect(fireplace <= 0.85 * campfire, "fireplace \(fireplace) not 15 % under campfire \(campfire)")
        }
    }
}

/// docs/04a "Đo mức": moving a labelled parameter keeps the level within −28 … −14 dBFS (wind strength 0: above −34,
/// docs/04a §8.8).
struct ExtremeCase: CustomStringConvertible, Sendable {
    let id: String
    let key: String
    let value: Float
    var description: String { "\(id).\(key)=\(value)" }

    static let all: [ExtremeCase] = Nature.soundIDs.flatMap { id -> [ExtremeCase] in
        let engine = Nature.engine(of: id)
        return Nature.labelledKeys(id).flatMap { key -> [ExtremeCase] in
            guard let p = engine.params[key] else { return [] }
            return [ExtremeCase(id: id, key: key, value: Float(p.min)), ExtremeCase(id: id, key: key, value: Float(p.max))]
        }
    }
}

extension NatureEngineTests {
    @Suite struct LevelRange {
        @Test(arguments: ExtremeCase.all)
        func testParameterExtremesStayInLevelRange(_ c: ExtremeCase) {
            let engine = Nature.sound(c.id).engine
            var overrides = [c.key: c.value]
            var seconds = 22.0
            if engine == "thunder" {
                if c.key != "interval" { overrides["interval"] = 15 }
                seconds = c.key == "interval" && c.value > 100 ? 300 : 62
            }
            if engine == "drips" { seconds = 62 }
            let out = Probe.tail(Probe.render(c.id, seconds: seconds, overrides: overrides), from: 2)
            let level = Probe.levelDb(c.id, out.left, out.right)
            let floor: Float = engine == "wind" && c.key == "strength" && c.value == 0 ? -34 : -28
            #expect(level >= floor && level <= -14, "\(c): level \(level) dBFS")
        }
    }
}

// MARK: - Calibration and auditions

extension NatureEngineTests {
    @Suite(.serialized) struct Calibration {
        /// Prints the measured level of every sound (docs/04a "Test chung" 10). Runs with NOIZE_PRINT_CALIBRATION=1.
        /// Optional NOIZE_IDS=a,b,c limits the list; rain sounds also print the RMS of each layer.
        @Test func testPrintCalibration() {
            let env = ProcessInfo.processInfo.environment
            guard env["NOIZE_PRINT_CALIBRATION"] == "1" else { return }
            let only = Set((env["NOIZE_IDS"] ?? "").split(separator: ",").map(String.init))
            for id in Nature.soundIDs where only.isEmpty || only.contains(id) {
                let m = measuredLevel(id)
                let centroid = SpectrumAnalyzer.centroidHz(m.left, sampleRate: Nature.sampleRate)
                let envelope = Measure.envelopeDb(m.left, m.right, windowMs: 200)
                let hot = m.left.reduce(0) { $0 + (abs($1) > 0.7 ? 1 : 0) }
                let dc = max(abs(SignalStats.dcOffset(m.left)), abs(SignalStats.dcOffset(m.right)))
                print(String(format: "[Calibration] %-16@ RMS %6.2f dBFS  peak %.3f  centroid %6.0f Hz  env200 std %.2f min %.1f  >0.7: %d  DC %.4f",
                             id as NSString, m.rms, m.peak, centroid, Measure.std(envelope), envelope.min() ?? 0, hot, dc))
                let layers: [(String, Int)]
                switch Nature.sound(id).engine {
                case "rain":
                    layers = [("wash", 1), ("drops", 2), ("rivulets", 4), ("bubbles", 8), ("modes", 16), ("taps", 32),
                              ("accents", 64)]
                case "fire":
                    layers = [("roar", 1), ("hiss", 2), ("clicks", 4), ("pops", 8), ("sizzle", 16)]
                case "water":
                    layers = [("bed", 1), ("bubbles", 2), ("splash", 4), ("roar", 8), ("jet", 16), ("droplets", 32)]
                case "underwater":
                    layers = Nature.sound(id).variant == "deep" ? [("bed", 1), ("chains", 2)]
                        : [("hum", 1), ("fizz", 2), ("filter", 4), ("bubbles", 8), ("big", 16)]
                case "drips":
                    layers = [("bed", 1), ("plop", 2), ("tick", 4), ("ping", 8)]
                case "thunder":
                    layers = [("rumble", 1), ("booms", 2)]
                case "waves":
                    layers = [("bed", 1), ("rise", 2), ("break", 4), ("wash", 8), ("gravel", 16), ("slap", 32),
                              ("bubbles", 64)]
                default:
                    layers = []
                }
                guard !layers.isEmpty else { continue }
                var parts: [String] = []
                for (name, mask) in layers {
                    let g = Nature.make(id)
                    (g as? RainEngine)?.debugLayers = mask
                    (g as? FireEngine)?.debugLayers = mask
                    (g as? WaterEngine)?.debugLayers = mask
                    (g as? UnderwaterEngine)?.debugLayers = mask
                    (g as? DripsEngine)?.debugLayers = mask
                    (g as? ThunderEngine)?.debugLayers = mask
                    (g as? WavesEngine)?.debugLayers = mask
                    let sparse = Nature.sparseIDs.contains(id)
                    let seconds: Double = id == "thunder_distant" ? 300 : (Nature.sound(id).engine == "waves" ? 62 : 22)
                    let out = Nature.render(g, seconds: seconds)
                    let l = Measure.slice(out.left, from: 2, to: seconds), r = Measure.slice(out.right, from: 2, to: seconds)
                    let level = sparse ? Measure.activeRmsDb(l, r) : Measure.rmsDb(l, r)
                    parts.append(String(format: "%@ %.2f (peak %.3f, c %.0f, DC %.4f)", name, level,
                                        max(SignalStats.peak(l), SignalStats.peak(r)),
                                        SpectrumAnalyzer.centroidHz(l, sampleRate: Nature.sampleRate),
                                        max(abs(SignalStats.dcOffset(l)), abs(SignalStats.dcOffset(r)))))
                }
                print("[Calibration]   layers: " + parts.joined(separator: ", "))
            }
        }

        /// Writes 30 s of every nature sound to build/auditions/<id>.wav. Runs with NOIZE_AUDITIONS=1 (or NOIZE_AUDITION=1).
        @Test func testExportAuditions() throws {
            let env = ProcessInfo.processInfo.environment
            guard env["NOIZE_AUDITIONS"] == "1" || env["NOIZE_AUDITION"] == "1" else { return }
            let root = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            let folder = root.appendingPathComponent("build/auditions")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for id in Nature.soundIDs {
                let overrides: [String: Float] = id == "thunder_distant" ? ["interval": 15] : [:]
                let out = Nature.render(Nature.make(id, overrides: overrides), seconds: 30)
                try WavWriter.write(left: out.left, right: out.right, sampleRate: Nature.sampleRate,
                                    to: folder.appendingPathComponent("\(id).wav"))
                print("[Audition] \(folder.appendingPathComponent("\(id).wav").path)")
            }
        }
    }
}

// MARK: - Benchmarks (Release: tools/swift-test.sh noize-sound-nature-release -c release --filter NatureEngineTests)

extension NatureEngineTests {
    @Suite(.serialized) struct Benchmark {
        /// docs/04a §8: noise < 0.05 s, every other engine < 0.15 s for 60 s of stereo at 48 kHz.
        @Test(arguments: Nature.soundIDs)
        /// Best of five 60 s renders (ContinuousClock), so a busy machine does not decide the result; the thread's
        /// CPU time of the best run is printed alongside.
        func testRenderSixtySecondsBenchmark(_ id: String) {
            let frames = 512
            let l = UnsafeMutablePointer<Float>.allocate(capacity: frames)
            let r = UnsafeMutablePointer<Float>.allocate(capacity: frames)
            defer { l.deallocate(); r.deallocate() }
            let blocks = Int(60 * Nature.sampleRate) / frames
            var best = Double.greatestFiniteMagnitude
            var bestCPU = 0.0
            for _ in 0..<5 {
                let g = Nature.make(id)
                let cpu0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                let duration = ContinuousClock().measure {
                    for _ in 0..<blocks { g.render(left: l, right: r, frameCount: frames) }
                }
                let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu0) * 1e-9
                let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
                if seconds < best {
                    best = seconds
                    bestCPU = cpu
                }
            }
            let limit = Nature.sound(id).engine == "noise" ? 0.05 : 0.15
            print("[Benchmark] \(id): \(String(format: "%.4f", best)) s for 60 s stereo (CPU \(String(format: "%.4f", bestCPU)) s, limit \(limit))")
            #expect(l[0].isFinite && r[0].isFinite)
            #if !DEBUG
            #expect(best < limit, "\(id) took \(best) s")
            #endif
        }
    }
}
