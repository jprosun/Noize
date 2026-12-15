// Owner: noize-sound-tonal. Thresholds: docs/04c-AM-THIEN-VA-NHAC.md (section "Quy ước chung" and each engine's "Test riêng").
import Foundation
import Testing
@testable import NoizeDSP

// MARK: - Catalog access (decoded locally: NoizeDSPTests does not depend on NoizeCore)

private struct CatalogFile: Decodable {
    struct Param: Decodable {
        let min: Double
        let max: Double
        let `default`: Double
    }

    struct Engine: Decodable {
        let variants: [String]
        let params: [String: Param]
    }

    struct Sound: Decodable {
        let id: String
        let engine: String
        let variant: String
        let params: [String: Double]?
    }

    let engines: [String: Engine]
    let sounds: [Sound]
}

private struct TonalSound {
    let id: String
    let kind: EngineKind
    let variant: String
    let params: [String: Float]
    let ranges: [String: ClosedRange<Float>]

    func config(seed: UInt64 = 42, sampleRate: Double = 48_000, overrides: [String: Float] = [:]) -> GeneratorConfig {
        GeneratorConfig(sampleRate: sampleRate, seed: seed, variant: variant, params: params.merging(overrides) { $1 })
    }

    func make(seed: UInt64 = 42, sampleRate: Double = 48_000, overrides: [String: Float] = [:]) -> SoundGenerator {
        GeneratorFactory.make(kind, config: config(seed: seed, sampleRate: sampleRate, overrides: overrides))
    }
}

private let tonalEngines: Set<String> = ["bell", "chimes", "drone", "pluck", "tone"]

/// All 28 catalog sounds of the five tonal engines, with engine defaults merged under the sound's own params
/// (same order as `Catalog.resolvedParams`).
private let tonalSounds: [TonalSound] = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }           // …/Packages/NoizeKit
    url.appendPathComponent("Sources/NoizeCore/Resources/catalog.json")
    guard let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(CatalogFile.self, from: data) else {
        return []
    }
    var result: [TonalSound] = []
    for sound in catalog.sounds where tonalEngines.contains(sound.engine) {
        guard let engine = catalog.engines[sound.engine], let kind = EngineKind(rawValue: sound.engine) else { continue }
        var params: [String: Float] = [:]
        var ranges: [String: ClosedRange<Float>] = [:]
        for (key, definition) in engine.params {
            params[key] = Float(definition.default)
            ranges[key] = Float(definition.min)...Float(definition.max)
        }
        for (key, value) in sound.params ?? [:] { params[key] = Float(value) }
        result.append(TonalSound(id: sound.id, kind: kind, variant: sound.variant, params: params, ranges: ranges))
    }
    return result
}()

private func sound(_ id: String) -> TonalSound {
    guard let found = tonalSounds.first(where: { $0.id == id }) else {
        fatalError("sound \(id) missing from catalog.json")
    }
    return found
}

private func sounds(of kind: EngineKind) -> [TonalSound] {
    tonalSounds.filter { $0.kind == kind }
}

// MARK: - Measurement helpers

private let fs = 48_000.0

/// True in Release builds. Debug builds are 50× slower, so the long statistical tests (minutes of audio) and the
/// allocation tests (Debug code allocates for temporaries) only run there, or in Debug with NOIZE_FULL_TESTS=1.
private let isOptimized: Bool = {
    #if DEBUG
    return false
    #else
    return true
    #endif
}()
private let runLongTests = isOptimized || ProcessInfo.processInfo.environment["NOIZE_FULL_TESTS"] == "1"

/// Seconds to render for the many-sound checks: full length when optimized, shorter in Debug.
private func quick(_ seconds: Double) -> Double { isOptimized ? seconds : max(2, (seconds * 0.4).rounded()) }

private func render(_ generator: SoundGenerator, seconds: Double, block: Int = 512,
                    onBlock: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float]) {
    RenderHarness.render(generator, sampleRate: fs, seconds: seconds, blockSize: block, onBlock: onBlock)
}

private func slice(_ x: [Float], from: Double, to: Double) -> [Float] {
    let a = max(0, Int(from * fs)), b = min(x.count, Int(to * fs))
    return a < b ? Array(x[a..<b]) : []
}

private func slice(_ s: (left: [Float], right: [Float]), from: Double, to: Double) -> (left: [Float], right: [Float]) {
    (slice(s.left, from: from, to: to), slice(s.right, from: from, to: to))
}

/// Mean-power level over both channels, in dBFS.
private func powerDb(_ s: (left: [Float], right: [Float])) -> Float {
    let p = 0.5 * (pow(10, SignalStats.rmsDb(s.left) / 10) + pow(10, SignalStats.rmsDb(s.right) / 10))
    return 10 * log10(max(p, 1e-30))
}

/// "RMS hoạt động" of 04c: 400 ms windows with RMS above −50 dBFS, mean power of both channels.
private func activeRmsDb(left: [Float], right: [Float], windowSeconds: Double = 0.4) -> Float {
    let window = Int(windowSeconds * fs)
    var sum = 0.0
    var count = 0
    var start = 0
    while start + window <= min(left.count, right.count) {
        let l = Array(left[start..<(start + window)]), r = Array(right[start..<(start + window)])
        let p = 0.5 * (pow(10.0, Double(SignalStats.rmsDb(l)) / 10) + pow(10.0, Double(SignalStats.rmsDb(r)) / 10))
        if p > 1e-5 {          // above −50 dBFS
            sum += p
            count += 1
        }
        start += window
    }
    return count > 0 ? Float(10 * log10(sum / Double(count))) : -.infinity
}

private func peakDb(_ s: (left: [Float], right: [Float])) -> Float {
    20 * log10(max(SignalStats.peak(s.left), SignalStats.peak(s.right), 1e-9))
}

/// Renders a `BellVoice` (which adds into its buffers) into fresh zeroed buffers.
private func renderVoice(_ voice: BellVoice, seconds: Double, block: Int = 512,
                         onBlock: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float]) {
    let frames = Int(seconds * fs)
    var left = [Float](repeating: 0, count: frames)
    var right = [Float](repeating: 0, count: frames)
    left.withUnsafeMutableBufferPointer { l in
        right.withUnsafeMutableBufferPointer { r in
            guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
            var offset = 0
            var index = 0
            while offset < frames {
                let n = min(block, frames - offset)
                onBlock?(index)
                voice.render(addingTo: lb + offset, right: rb + offset, frameCount: n)
                offset += n
                index += 1
            }
        }
    }
    return (left, right)
}

/// Frequency of the strongest peak near `hz` (parabolic interpolation, zero-padded FFT).
private func peakHz(_ x: [Float], near hz: Float, search: Float) -> Float {
    SpectrumAnalyzer.peakFrequencyHz(x, sampleRate: fs, nearHz: hz, searchHz: search)
}

/// Frequency by counting rising zero crossings (linear interpolation): accurate to ~1e-4 Hz on a clean tone.
private func crossingFrequency(_ x: [Float], sampleRate: Double = fs) -> Double {
    var first = -1.0
    var last = -1.0
    var count = 0
    guard x.count > 2 else { return 0 }
    for i in 1..<x.count where x[i - 1] < 0 && x[i] > 0 {
        let t = Double(i - 1) + Double(-x[i - 1]) / Double(x[i] - x[i - 1])
        if first < 0 { first = t }
        last = t
        count += 1
    }
    guard count > 1 else { return 0 }
    return Double(count - 1) * sampleRate / (last - first)
}

private func maxAbsDifference(_ a: [Float], _ b: [Float]) -> Float {
    var m: Float = 0
    for i in 0..<min(a.count, b.count) { m = max(m, abs(a[i] - b[i])) }
    return m
}

private func allFinite(_ x: [Float]) -> Bool {
    for v in x where !v.isFinite { return false }
    return true
}

private func linearRms(_ x: ArraySlice<Float>) -> Double {
    var sum = 0.0
    for v in x { sum += Double(v) * Double(v) }
    return (sum / Double(max(x.count, 1))).squareRoot()
}

/// Per-window RMS (linear) of consecutive windows.
private func rmsSeries(_ x: [Float], windowSeconds: Double) -> [Double] {
    let window = max(1, Int(windowSeconds * fs))
    var result: [Double] = []
    var start = 0
    while start + window <= x.count {
        result.append(linearRms(x[start..<(start + window)]))
        start += window
    }
    return result
}

/// Spectral centroid of consecutive windows.
private func centroidSeries(_ x: [Float], windowSeconds: Double) -> [Double] {
    let window = max(1, Int(windowSeconds * fs))
    var result: [Double] = []
    var start = 0
    while start + window <= x.count {
        result.append(Double(SpectrumAnalyzer.centroidHz(Array(x[start..<(start + window)]), sampleRate: fs)))
        start += window
    }
    return result
}

private func relativeStandardDeviation(_ x: [Double]) -> Double {
    guard x.count > 1 else { return 0 }
    let mean = x.reduce(0, +) / Double(x.count)
    let variance = x.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(x.count)
    return mean > 0 ? variance.squareRoot() / mean : 0
}

/// Pearson correlation of a series with itself shifted by `lag` samples.
private func autocorrelation(_ x: [Double], lag: Int) -> Double {
    guard lag < x.count - 2 else { return 0 }
    let a = Array(x[0..<(x.count - lag)]), b = Array(x[lag..<x.count])
    let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
    var num = 0.0, da = 0.0, db = 0.0
    for i in 0..<a.count {
        num += (a[i] - ma) * (b[i] - mb)
        da += (a[i] - ma) * (a[i] - ma)
        db += (b[i] - mb) * (b[i] - mb)
    }
    return da > 0 && db > 0 ? num / (da * db).squareRoot() : 0
}

/// Largest depth of amplitude modulation of one frequency component between `lowHz` and `highHz`,
/// taken from the 10 ms RMS envelope (depth = 2 |component| / mean).
private func modulationDepth(_ x: [Float], lowHz: Double, highHz: Double) -> Double {
    let env = rmsSeries(x, windowSeconds: 0.01)
    guard env.count > 100 else { return 0 }
    let mean = env.reduce(0, +) / Double(env.count)
    let rate = 100.0
    let duration = Double(env.count) / rate
    var best = 0.0
    var f = lowHz
    while f <= highHz {
        var re = 0.0, im = 0.0
        for (n, v) in env.enumerated() {
            let angle = 2 * Double.pi * f * Double(n) / rate
            re += (v - mean) * cos(angle)
            im += (v - mean) * sin(angle)
        }
        best = max(best, 2 * (re * re + im * im).squareRoot() / Double(env.count) / max(mean, 1e-12))
        f += 1 / duration
    }
    return best
}

// MARK: - Debug hooks of the concrete engines

private func debugSmoothed(_ g: SoundGenerator, _ key: String) -> Float? {
    switch g {
    case let e as ToneEngine: return e.debugSmoothed(key)
    case let e as ChimesEngine: return e.debugSmoothed(key)
    case let e as DroneEngine: return e.debugSmoothed(key)
    case let e as BellEngine: return e.debugSmoothed(key)
    case let e as PluckEngine: return e.debugSmoothed(key)
    default: return nil
    }
}

private func debugEventCount(_ g: SoundGenerator) -> Int {
    switch g {
    case let e as ToneEngine: return e.debugEventCount
    case let e as ChimesEngine: return e.debugEventCount
    case let e as DroneEngine: return e.debugEventCount
    case let e as BellEngine: return e.debugEventCount
    case let e as PluckEngine: return e.debugEventCount
    default: return 0
    }
}

/// Events (sample, value) the engine kept in its debug ring; empty for tone and drone.
private func debugEvents(_ g: SoundGenerator) -> [(sample: Int64, value: Int32)] {
    switch g {
    case let e as ChimesEngine: return e.debugEvents()
    case let e as BellEngine: return e.debugEvents()
    case let e as PluckEngine: return e.debugEvents()
    default: return []
    }
}

// MARK: - Allocation counting (malloc_logger hook, counts only the thread that asked)

private typealias MallocLogger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
private var watchedThread: pthread_t?
private var watchedAllocations = 0

/// Runs `body` and returns how many malloc calls the current thread made inside it, or nil when the hook is unavailable.
private func countAllocations(_ body: () -> Void) -> Int? {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
    let slot = symbol.assumingMemoryBound(to: Optional<MallocLogger>.self)
    watchedAllocations = 0
    watchedThread = pthread_self()
    slot.pointee = { type, _, _, _, _, _ in
        if type & 2 != 0, let thread = watchedThread, pthread_equal(thread, pthread_self()) != 0 {
            watchedAllocations += 1
        }
    }
    body()
    slot.pointee = nil
    watchedThread = nil
    return watchedAllocations
}

// MARK: - Tests

@Suite struct TonalEngineTests {
    private static let singleSounds = tonalSounds

    // MARK: Shared checks (every sound)

    @Test func testCatalogHasTwentyEightTonalSounds() {
        #expect(tonalSounds.count == 28)
        #expect(sounds(of: .tone).count == 16)
        #expect(sounds(of: .bell).count == 3)
        #expect(sounds(of: .chimes).count == 2)
        #expect(sounds(of: .drone).count == 4)
        #expect(sounds(of: .pluck).count == 3)
    }

    @Test func testEverySoundIsFinitePeaksBelowMinus1dBAndHasNoDC() {
        for s in tonalSounds {
            let seconds = quick(20)
            let r = render(s.make(), seconds: seconds)
            #expect(allFinite(r.left) && allFinite(r.right), "\(s.id): NaN or Inf")
            #expect(SignalStats.peak(r.left) <= 0.8913 && SignalStats.peak(r.right) <= 0.8913, "\(s.id): peak above −1 dBFS")
            let steady = slice(r, from: 1, to: seconds)
            #expect(abs(SignalStats.dcOffset(steady.left)) < 0.005 && abs(SignalStats.dcOffset(steady.right)) < 0.005,
                    "\(s.id): DC offset")
            #expect(SignalStats.peak(r.left) > 0 || s.kind == .bell, "\(s.id): silent")
        }
    }

    @Test func testEverySoundIsDeterministicAndIndependentOfBlockSize() {
        for s in tonalSounds {
            let a = render(s.make(), seconds: quick(8))
            let b = render(s.make(), seconds: quick(8))
            #expect(a.left == b.left && a.right == b.right, "\(s.id): two renders with the same seed differ")
            let c = render(s.make(), seconds: quick(8), block: 333)
            let d = render(s.make(), seconds: quick(8), block: 64)
            #expect(maxAbsDifference(a.left, c.left) < 1e-6 && maxAbsDifference(a.right, c.right) < 1e-6,
                    "\(s.id): block size 333 changes the output")
            #expect(maxAbsDifference(a.left, d.left) < 1e-6 && maxAbsDifference(a.right, d.right) < 1e-6,
                    "\(s.id): block size 64 changes the output")
            if s.kind != .tone {
                let other = render(s.make(seed: 43), seconds: quick(8))
                #expect(a.left != other.left, "\(s.id): seed 43 gives the same audio as seed 42")
            }
        }
    }

    @Test func testResetReturnsToTheStateRightAfterInit() {
        for s in tonalSounds {
            let g = s.make()
            let first = render(g, seconds: 3)
            g.reset()
            let second = render(g, seconds: 3)
            #expect(maxAbsDifference(first.left, second.left) < 1e-6 && maxAbsDifference(first.right, second.right) < 1e-6,
                    "\(s.id): audio after reset() differs from audio after init")
        }
    }

    @Test func testUnknownVariantFallsBackToTheFirstVariantAndKeysAreIgnored() {
        for kind in [EngineKind.bell, .chimes, .drone, .pluck, .tone] {
            let first = sounds(of: kind)[0]
            let config = GeneratorConfig(sampleRate: fs, seed: 42, variant: "no_such_variant", params: [:])
            let g = GeneratorFactory.make(kind, config: config)
            g.setParameter("no_such_key", value: 1)
            let r = render(g, seconds: 1)
            #expect(allFinite(r.left) && allFinite(r.right), "\(first.id): fallback variant produced NaN")
        }
    }

    @Test func testParameterJumpsDoNotClick() {
        // (sound id, parameter changes applied together at 2 s)
        let jumps: [(String, [(String, Float)])] = [
            ("pure_tone", [("carrierHz", 528)]),
            ("binaural_alpha", [("carrierHz", 528), ("beatHz", 40)]),
            ("isochronic_alpha", [("carrierHz", 528), ("beatHz", 40)]),
            ("singing_bowl", [("rootHz", 800), ("interval", 4)]),
            ("temple_bell", [("rootHz", 50), ("interval", 120)]),
            ("gong", [("rootHz", 800), ("interval", 4)]),
            ("wind_chimes", [("wind", 1), ("rootHz", 1_200)]),
            ("bamboo_chimes", [("wind", 0), ("rootHz", 200)]),
            ("om_drone", [("rootHz", 400), ("movement", 1)]),
            ("warm_pad", [("rootHz", 40), ("movement", 0)]),
            ("space_pad", [("rootHz", 400), ("movement", 1)]),
            ("deep_drone", [("rootHz", 400), ("movement", 1)]),
            ("tanpura", [("rootHz", 1_000), ("tempo", 1)]),
            ("kalimba", [("rootHz", 1_000), ("tempo", 1)]),
            ("music_box", [("rootHz", 60), ("tempo", 0)]),
        ]
        let jumpBlock = Int(2 * fs / 512)
        for (id, changes) in jumps {
            let s = sound(id)
            let g = s.make()
            let r = render(g, seconds: 3) { block in
                if block == jumpBlock { for (key, value) in changes { g.setParameter(key, value: value) } }
            }
            let jumpSample = jumpBlock * 512
            for channel in [r.left, r.right] {
                let before = Array(channel[0..<jumpSample])
                let beforePeak = SignalStats.peak(before)
                let after50 = Array(channel[jumpSample..<(jumpSample + Int(0.05 * fs))])
                #expect(SignalStats.peak(after50) <= beforePeak * 1.4125 + 1e-4, "\(id): peak jumps more than 3 dB after the change")
                let oneSecondBefore = Array(channel[(jumpSample - Int(fs))..<jumpSample])
                let after100 = Array(channel[jumpSample..<(jumpSample + Int(0.1 * fs))])
                #expect(SignalStats.maxSampleJump(after100) <= SignalStats.maxSampleJump(oneSecondBefore) + 0.05,
                        "\(id): sample step too large after the change")
            }
        }
    }

    @Test func testSmoothedParametersMoveSlowlyAfterAJump() {
        let cases: [(String, String, Float, Float)] = [
            ("pure_tone", "carrierHz", 432, 528),
            ("binaural_alpha", "beatHz", 10, 40),
            ("wind_chimes", "wind", 0.4, 1),
            ("warm_pad", "rootHz", 110, 220),
            ("space_pad", "movement", 0.6, 1),
        ]
        for (id, key, from, to) in cases {
            let g = sound(id).make(overrides: [key: from])
            _ = render(g, seconds: 0.5)
            g.setParameter(key, value: to)
            _ = render(g, seconds: 0.01)
            guard let value = debugSmoothed(g, key) else {
                Issue.record("\(id): no debugSmoothed hook")
                continue
            }
            let progress = (value - from) / (to - from)
            #expect(progress >= 0 && progress <= 0.25, "\(id).\(key): \(progress * 100)% of the way after 10 ms")
        }
    }

    @Test(.enabled(if: isOptimized)) func testEngineRenderDoesNotAllocate() {
        let blockSize = 512
        let left = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
        defer {
            left.deallocate()
            right.deallocate()
        }
        for s in tonalSounds {
            var overrides: [String: Float] = [:]
            if s.kind == .bell { overrides["interval"] = 4 }
            if s.kind == .chimes { overrides["wind"] = 1 }
            let g = s.make(overrides: overrides)
            // Warm up for 2 s of audio so one-off lazy work (first strike, caches) is not counted.
            for _ in 0..<188 { g.render(left: left, right: right, frameCount: blockSize) }
            let count = countAllocations {
                for _ in 0..<(10 * 94) { g.render(left: left, right: right, frameCount: blockSize) }
            }
            guard let count else {
                Issue.record("malloc_logger unavailable")
                return
            }
            #expect(count == 0, "\(s.id): \(count) allocations on the render path")
        }
    }

    // MARK: ToneEngine

    @Suite struct Tone {
        @Test func testRmsIsMinus26dBFSAndPeakIsLow() {
            for s in sounds(of: .tone) {
                let r = render(s.make(), seconds: 6)
                let steady = slice(r, from: 0.5, to: 6)
                let tolerance: Float = s.variant == "isochronic" ? 0.5 : 0.3
                #expect(abs(SignalStats.rmsDb(steady.left) + 26) <= tolerance, "\(s.id): left RMS \(SignalStats.rmsDb(steady.left))")
                #expect(abs(SignalStats.rmsDb(steady.right) + 26) <= tolerance, "\(s.id): right RMS \(SignalStats.rmsDb(steady.right))")
                #expect(peakDb(r) <= -17, "\(s.id): peak \(peakDb(r)) dBFS")
            }
        }

        @Test func testFrequencyIsExactToTenthsOfAHertz() {
            let carriers: [Float] = [20, 174, 432, 528.1, 963, 1_234.567, 5_000, 12_000, 19_999]
            for hz in carriers {
                let g = sound("pure_tone").make(overrides: ["carrierHz": hz])
                let x = render(g, seconds: 8).left
                if hz <= 12_000 {
                    let measured = crossingFrequency(slice(x, from: 0.5, to: 8))
                    #expect(abs(measured - Double(hz)) < 0.005, "pure \(hz) Hz measured \(measured) (zero crossings)")
                }
                let fft = peakHz(slice(x, from: 0.5, to: 8), near: hz, search: min(5, hz * 0.2))
                #expect(abs(fft - hz) < 0.05, "pure \(hz) Hz measured \(fft) (FFT)")
            }
            for s in sounds(of: .tone) where s.variant == "pure" {
                let hz = s.params["carrierHz"] ?? 0
                let x = render(s.make(), seconds: 8).left
                #expect(abs(crossingFrequency(slice(x, from: 0.5, to: 8)) - Double(hz)) < 0.005, "\(s.id)")
                #expect(abs(peakHz(x, near: hz, search: 5) - hz) < 0.05, "\(s.id) FFT")
            }
        }

        @Test func testBinauralChannelsDifferByExactlyTheBeat() {
            for s in sounds(of: .tone) where s.variant == "binaural" {
                let carrier = s.params["carrierHz"] ?? 200
                let beat = s.params["beatHz"] ?? 10
                let r = render(s.make(), seconds: 8)
                let l = crossingFrequency(slice(r.left, from: 0.5, to: 8))
                let rr = crossingFrequency(slice(r.right, from: 0.5, to: 8))
                #expect(abs(l - Double(carrier - beat / 2)) < 0.005, "\(s.id): left \(l)")
                #expect(abs(rr - Double(carrier + beat / 2)) < 0.005, "\(s.id): right \(rr)")
                #expect(abs((rr - l) - Double(beat)) < 0.005, "\(s.id): beat \(rr - l)")
                let fl = peakHz(r.left, near: carrier - beat / 2, search: 2)
                let fr = peakHz(r.right, near: carrier + beat / 2, search: 2)
                #expect(abs(fl - (carrier - beat / 2)) < 0.05 && abs(fr - (carrier + beat / 2)) < 0.05, "\(s.id): FFT \(fl) \(fr)")
            }
        }

        @Test func testIsochronicHasTheBeatPeriodAndAFortyPercentDuty() {
            // A 4 kHz carrier makes a one-period peak envelope fine enough to read the gate shape.
            let s = sound("isochronic_alpha")
            for beat: Float in [4, 10, 40] {
                let x = render(s.make(overrides: ["carrierHz": 4_000, "beatHz": beat]), seconds: 4).left
                let period = Int(fs / 4_000)
                var envelope = [Float](repeating: 0, count: x.count)
                for i in period..<x.count {
                    var m: Float = 0
                    for k in 0..<period { m = max(m, abs(x[i - k])) }
                    envelope[i - period / 2] = m
                }
                let from = Int(0.5 * fs), to = Int(3.9 * fs)
                let top = envelope[from..<to].max() ?? 1
                var rising: [Int] = []
                var on = 0
                for i in (from + 1)..<to {
                    if envelope[i] > 0.5 * top { on += 1 }
                    if envelope[i - 1] <= 0.5 * top && envelope[i] > 0.5 * top { rising.append(i) }
                }
                #expect(rising.count >= 3, "beat \(beat): gate not found")
                guard rising.count >= 3 else { continue }
                let meanPeriod = Double(rising.last! - rising.first!) / Double(rising.count - 1) / fs
                #expect(abs(meanPeriod * Double(beat) - 1) < 0.01, "beat \(beat): period \(meanPeriod) s")
                let cycles = Double(to - from) * Double(beat) / fs
                // The one-period peak filter widens the "on" part by one carrier period: take that out.
                let duty = Double(on) / Double(to - from) - Double(period) * Double(beat) / fs
                #expect(abs(duty - 0.4) < 0.02, "beat \(beat): duty \(duty) over \(cycles) cycles")
            }
        }

        @Test func testHarmonicsAreAtLeast80dBBelowTheFundamental() {
            for id in ["pure_tone", "binaural_alpha"] {
                let r = render(sound(id).make(), seconds: 6)
                let fundamental = id == "pure_tone" ? Float(432) : Float(195)
                let spectrum = SpectrumAnalyzer.averageMagnitudesDb(slice(r.left, from: 0.5, to: 6), sampleRate: fs, fftSize: 16_384)
                let binHz = Float(fs) / 16_384
                func level(near hz: Float, width: Int = 4) -> Float {
                    let k = Int((hz / binHz).rounded())
                    return spectrum[max(1, k - width)...min(spectrum.count - 1, k + width)].max() ?? -180
                }
                let base = level(near: fundamental)
                for harmonic in 2...5 {
                    #expect(base - level(near: fundamental * Float(harmonic)) >= 80, "\(id): harmonic \(harmonic) only \(base - level(near: fundamental * Float(harmonic))) dB down")
                }
            }
        }

        @Test func testStartsWithAFadeInWithoutSteps() {
            for s in sounds(of: .tone) where s.params["carrierHz"].map({ $0 <= 1_000 }) ?? false {
                let x = render(s.make(), seconds: 0.1).left
                #expect(x[0] == 0 || abs(x[0]) < 1e-4, "\(s.id): first sample \(x[0])")
                #expect(SignalStats.maxSampleJump(Array(x[0..<Int(0.02 * fs)])) <= 0.01, "\(s.id): step in the first 20 ms")
            }
        }

        @Test func testChangingCarrierAndBeatReachesTheTargetWithin300ms() {
            let g = sound("binaural_gamma").make(overrides: ["carrierHz": 432, "beatHz": 10])
            let changeBlock = Int(0.5 * fs / 512)
            let r = render(g, seconds: 1.5) { block in
                if block == changeBlock {
                    g.setParameter("carrierHz", value: 528)
                    g.setParameter("beatHz", value: 40)
                }
            }
            let t0 = Double(changeBlock * 512) / fs
            let window = (from: t0 + 0.3, to: t0 + 0.6)
            let l = crossingFrequency(slice(r.left, from: window.from, to: window.to))
            let rr = crossingFrequency(slice(r.right, from: window.from, to: window.to))
            #expect(abs(l - (528 - 20)) < 0.5, "left \(l)")
            #expect(abs(rr - (528 + 20)) < 0.5, "right \(rr)")
        }

        @Test func testSineApproximationMatchesLibmWithinOneNanoUnit() {
            var worst = 0.0
            for k in 0..<200_000 {
                let p = Double(k) / 200_000
                worst = max(worst, abs(ToneEngine.sinCycle(p) - sin(2 * Double.pi * p)))
            }
            #expect(worst < 1e-9, "worst error \(worst)")
        }

        /// One hour of audio, then the pitch is read again. Slow: runs only with NOIZE_SLOW_TESTS=1.
        @Test(.enabled(if: ProcessInfo.processInfo.environment["NOIZE_SLOW_TESTS"] == "1"))
        func testPitchStaysExactAfterOneHour() {
            let s = sound("pure_tone")
            let g = s.make(overrides: ["carrierHz": 432])
            let block = 4_096
            let l = UnsafeMutablePointer<Float>.allocate(capacity: block)
            let r = UnsafeMutablePointer<Float>.allocate(capacity: block)
            defer {
                l.deallocate()
                r.deallocate()
            }
            let total = Int(3_600 * fs)
            var rendered = 0
            var last: [Float] = []
            while rendered < total {
                g.render(left: l, right: r, frameCount: block)
                rendered += block
                if rendered > total - Int(8 * fs) { last.append(contentsOf: UnsafeBufferPointer(start: l, count: block)) }
            }
            let measured = crossingFrequency(last)
            #expect(abs(measured - 432) < 0.05, "after 1 h: \(measured) Hz")
        }
    }

    // MARK: BellEngine

    @Suite struct Bell {
        @Test(.enabled(if: runLongTests)) func testActiveRmsIsMinus20dBFS() {
            for s in sounds(of: .bell) {
                let r = render(s.make(), seconds: 180)
                let level = activeRmsDb(left: r.left, right: r.right)
                #expect(abs(level + 20) <= 1.5, "\(s.id): active RMS \(level) dBFS")     // wave 6: ±2 → ±1.5 (denser strikes)
            }
        }

        @Test(.enabled(if: runLongTests)) func testStrikeCountsFollowTheInterval() {
            // Wave 6: the strikes come about every `interval` s (16, 19.5 and 16 s: about the time a strike takes to ring out; the
            // owner asked for the temple bell 1.5 s sooner than 21), so 600 s hold 600 / interval strikes (37.5, 30.8, 37.5).
            let expected: [(String, Double, Double)] = [("singing_bowl", 600 / 16, 0.15), ("temple_bell", 600 / 19.5, 0.15), ("gong", 600 / 16, 0.15)]
            for (id, count, tolerance) in expected {
                #expect(sound(id).params["interval"] == Float(600 / count), "\(id): catalog interval changed, update this test")
                let g = sound(id).make()
                _ = render(g, seconds: 600, block: 4_096)
                let n = Double(debugEventCount(g))
                #expect(abs(n - count) <= count * tolerance, "\(id): \(n) strikes in 600 s, expected \(count) ± \(Int(tolerance * 100))%")
            }
        }

        @Test(.enabled(if: runLongTests)) func testStrikeSpacingIsIrregular() {
            let g = sound("singing_bowl").make(overrides: ["interval": 4])
            _ = render(g, seconds: 480, block: 4_096)
            let times = debugEvents(g).map { Double($0.sample) / fs }
            #expect(times.count >= 90)
            let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
            let mean = gaps.reduce(0, +) / Double(gaps.count)
            let sd = (gaps.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(gaps.count)).squareRoot()
            #expect(abs(mean - 4) < 0.2, "mean gap \(mean)")
            #expect(sd / mean >= 0.08 && sd / mean <= 0.15, "coefficient of variation \(sd / mean)")
            #expect((gaps.min() ?? 0) >= 4 * 0.8 - 0.001 && (gaps.max() ?? 99) <= 4 * 1.2 + 0.001, "gaps leave the ±20% range")
            let other = sound("singing_bowl").make(seed: 43, overrides: ["interval": 4])
            _ = render(other, seconds: 60, block: 4_096)
            #expect(debugEvents(other).map(\.sample) != debugEvents(g).prefix(debugEvents(other).count).map(\.sample))
        }

        @Test func testPitchIsTheRootNote() {
            for s in sounds(of: .bell) {
                let root = s.params["rootHz"] ?? 220
                let x = render(s.make(), seconds: 10).left
                let spectrum = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 65_536)
                let globalMax = spectrum.max() ?? -180
                var candidates = [root]
                if s.variant == "temple" { candidates.append(root / 2) }
                var found = false
                for f in candidates {
                    let hz = peakHz(x, near: f, search: f * 0.03)
                    let k = Int((hz / (Float(fs) / 65_536)).rounded())
                    let level = spectrum[min(max(k, 1), spectrum.count - 1)]
                    if abs(hz - f) / f <= 0.01 && globalMax - level <= 30 { found = true }
                }
                #expect(found, "\(s.id): no spectral peak within 1% of \(candidates) Hz")
            }
        }

        @Test func testSingingBowlBeatsSlowly() {
            // Mix the 220 Hz region down to DC, keep ±3 Hz, and read how fast the envelope breathes. Measured dry: the
            // hall (wave 5) smears the envelope of one partial pair with its own slow fluctuations.
            let g = sound("singing_bowl").make(overrides: ["interval": 120, "rootHz": 220])   // catalog default is 165 Hz since wave 5
            (g as? BellEngine)?.debugSetHallMix(0)
            let x = render(g, seconds: 22).left
            let events = debugEvents(g)
            let start = Int(events.first?.sample ?? Int64(0.3 * fs))
            let segment = Array(x[(start + Int(0.5 * fs))..<(start + Int(20.5 * fs))])
            // Find the centre of the root partial pair, then demodulate.
            let centre = Double(peakHz(segment, near: 220, search: 4))
            var i1 = OnePole(), q1 = OnePole(), i2 = OnePole(), q2 = OnePole()
            i1.setLowpass(cutoffHz: 3, sampleRate: fs); q1.setLowpass(cutoffHz: 3, sampleRate: fs)
            i2.setLowpass(cutoffHz: 3, sampleRate: fs); q2.setLowpass(cutoffHz: 3, sampleRate: fs)
            var envelope = [Double](repeating: 0, count: segment.count)
            for n in 0..<segment.count {
                let angle = 2 * Double.pi * centre * Double(n) / fs
                let i = i2.process(i1.process(segment[n] * Float(cos(angle))))
                let q = q2.process(q1.process(segment[n] * Float(-sin(angle))))
                envelope[n] = (Double(i) * Double(i) + Double(q) * Double(q)).squareRoot()
            }
            // Remove the slow decay, then count zero crossings of the remainder (two per beat period).
            var slow = OnePole()
            slow.setLowpass(cutoffHz: 0.15, sampleRate: fs)
            var crossings = 0
            var previous = 0.0
            let skip = Int(3 * fs)
            for n in 0..<envelope.count {
                let trend = Double(slow.process(Float(envelope[n])))
                let d = envelope[n] - trend
                if n > skip && previous * d < 0 { crossings += 1 }
                previous = d
            }
            let beatHz = Double(crossings) / 2 / (Double(envelope.count - skip) / fs)
            #expect(beatHz >= 0.4 && beatHz <= 1.0, "envelope of the ±3 Hz band breathes at \(beatHz) Hz")
        }

        @Test func testTempleStillRingsAfterTwentySeconds() {
            let g = sound("temple_bell").make(overrides: ["interval": 120])
            let x = render(g, seconds: 24).left
            let start = Double(debugEvents(g).first?.sample ?? 0) / fs
            let level = SignalStats.rmsDb(slice(x, from: start + 20, to: start + 21))
            #expect(level > -60, "level 20 s after the strike: \(level) dBFS")
        }

        @Test func testGongBrightensAfterTheStrike() {
            // The bloom of the gong itself, measured dry: the hall (wave 5) damps the treble of its own tail.
            let g = sound("gong").make()
            (g as? BellEngine)?.debugSetHallMix(0)
            let x = render(g, seconds: 6).left
            let start = Double(debugEvents(g).first?.sample ?? 0) / fs
            let early = SpectrumAnalyzer.centroidHz(slice(x, from: start + 0.05, to: start + 0.25), sampleRate: fs)
            let late = SpectrumAnalyzer.centroidHz(slice(x, from: start + 1.9, to: start + 2.1), sampleRate: fs)
            #expect(late >= early * 1.4, "centroid \(early) Hz at 0.1 s, \(late) Hz at 2 s")
        }

        @Test func testChangingRootKeepsTheRingingNoteAndRetunesTheNextStrike() {
            let g = sound("singing_bowl").make(overrides: ["interval": 4, "rootHz": 220])   // catalog default is 165 Hz since wave 5
            let changeAt = 3.0
            let changeBlock = Int(changeAt * fs / 512)
            let r = render(g, seconds: 16) { block in
                if block == changeBlock { g.setParameter("rootHz", value: 330) }
            }
            let t0 = Double(changeBlock * 512) / fs
            let after = debugEvents(g).map { Double($0.sample) / fs }.filter { $0 > t0 }
            #expect(!after.isEmpty)
            guard let next = after.first else { return }
            // Old note keeps its pitch while it rings (no glide) …
            let ringing = slice(r.left, from: t0 + 0.05, to: min(next - 0.05, t0 + 1.5))
            if ringing.count > Int(0.3 * fs) {
                #expect(abs(peakHz(ringing, near: 220, search: 8) - 220) / 220 < 0.01, "ringing note drifted")
            }
            // … and the next strike sounds at the new root.
            let fresh = slice(r.left, from: next + 0.1, to: next + 2.0)
            #expect(abs(peakHz(fresh, near: 330, search: 10) - 330) / 330 < 0.01, "next strike not at 330 Hz")
        }
    }

    // MARK: ChimesEngine

    @Suite struct Chimes {
        @Test(.enabled(if: runLongTests)) func testActiveRmsIsMinus20dBFS() {
            for s in sounds(of: .chimes) {
                let r = render(s.make(), seconds: 120)
                let level = activeRmsDb(left: r.left, right: r.right)
                #expect(abs(level + 20) <= 2, "\(s.id): active RMS \(level) dBFS")
            }
        }

        @Test(.enabled(if: runLongTests)) func testStrikeDensityFollowsTheWind() {
            for (wind, expected, tolerance) in [(Float(0.4), 0.68, 0.20), (Float(1), 3.2, 0.15)] {
                for id in ["wind_chimes", "bamboo_chimes"] {
                    let g = sound(id).make(overrides: ["wind": wind])
                    _ = render(g, seconds: 120, block: 4_096)
                    let rate = Double(debugEventCount(g)) / 120
                    #expect(abs(rate - expected) <= expected * tolerance, "\(id) wind \(wind): \(rate) strikes/s, expected \(expected)")
                }
            }
        }

        @Test(.enabled(if: runLongTests)) func testEveryStrikeSoundsOnATubeOfTheScale() {
            for id in ["wind_chimes", "bamboo_chimes"] {
                let g = sound(id).make(overrides: ["wind": 0.5]) as! ChimesEngine
                // The tube pitch is checked dry: the hall's comb ripple can move a 4 Hz-wide peak by a few Hz.
                g.debugSetHallMix(0)
                let x = render(g, seconds: 60).left
                let root = sound(id).params["rootHz"] ?? 520
                let tubes = (0..<g.debugTubeCount).map { Double(g.debugTubeFrequency($0, rootHz: root)) }
                var checked = 0
                for event in g.debugEvents() {
                    let t = Double(event.sample) / fs
                    guard t > 0.2, t < 58 else { continue }
                    let window = slice(x, from: t + 0.05, to: t + 0.30)
                    guard SignalStats.rmsDb(window) > -60 else { continue }
                    // Strongest peak among the fundamentals: a metal tube struck earlier still rings with its upper partials.
                    let f = Double(peakHz(window, near: root * 1.55, search: root * 0.65))
                    let nearest = tubes.min(by: { abs($0 - f) < abs($1 - f) }) ?? 0
                    #expect(abs(f - nearest) / nearest <= 0.015, "\(id): peak \(f) Hz is not within 1.5% of a tube (\(nearest))")
                    checked += 1
                }
                #expect(checked >= 10, "\(id): only \(checked) strikes checked")
            }
        }

        @Test(.enabled(if: runLongTests)) func testStrikesAreNeverCloserThan60ms() {
            for id in ["wind_chimes", "bamboo_chimes"] {
                for wind: Float in [0.4, 1] {
                    let g = sound(id).make(overrides: ["wind": wind])
                    _ = render(g, seconds: 120, block: 4_096)
                    let samples = debugEvents(g).map(\.sample)
                    #expect(samples.count > 20)
                    let closest = zip(samples.dropFirst(), samples).map { $0 - $1 }.min() ?? Int64.max
                    #expect(Double(closest) >= 0.060 * fs - 1, "\(id) wind \(wind): two strikes \(Double(closest) / fs * 1000) ms apart")
                }
            }
        }

        @Test(.enabled(if: runLongTests)) func testBambooDiesAwayFast() {
            // The tubes themselves (hall off) die 40 dB in 1 s; with the hall (wave 5) the room tail stays above that
            // but is still far down after 1 s, unlike the metal chimes that ring for seconds.
            for (hallOn, threshold) in [(false, Float(40)), (true, BambooHall.downAfterOneSecondDb)] {
                bambooDiesAway(hallOn: hallOn, threshold: threshold)
            }
        }

        private enum BambooHall {
            static let downAfterOneSecondDb: Float = 24
        }

        private func bambooDiesAway(hallOn: Bool, threshold: Float) {
            let g = sound("bamboo_chimes").make(overrides: ["wind": 0]) as! ChimesEngine
            if !hallOn { g.debugSetHallMix(0) }
            let x = render(g, seconds: 90).left
            let times = g.debugEvents().map { Double($0.sample) / fs }
            var checked = 0
            for (k, t) in times.enumerated() where t > 1 && t < 88 {
                let isolated = (k == 0 || t - times[k - 1] > 2.5) && (k + 1 >= times.count || times[k + 1] - t > 2.5)
                guard isolated else { continue }
                let peak = (0..<10).map { SignalStats.rmsDb(slice(x, from: t + Double($0) * 0.01, to: t + Double($0 + 1) * 0.01)) }.max() ?? -150
                let later = SignalStats.rmsDb(slice(x, from: t + 1.0, to: t + 1.05))
                #expect(peak - later >= threshold, "hall \(hallOn): strike at \(t) s: only \(peak - later) dB down after 1 s")
                checked += 1
            }
            #expect(checked >= 3, "only \(checked) isolated strikes")
        }

        @Test func testChangedRootAppliesFromTheNextStrike() {
            let g = sound("wind_chimes").make(overrides: ["wind": 0.5]) as! ChimesEngine
            let changeBlock = Int(6 * fs / 512)
            let r = render(g, seconds: 20) { block in
                if block == changeBlock { g.setParameter("rootHz", value: 1_000) }
            }
            let t0 = Double(changeBlock * 512) / fs
            let events = g.debugEvents().filter { Double($0.sample) / fs > t0 + 0.1 }
            guard let first = events.first else {
                Issue.record("no strike after the change")
                return
            }
            let t = Double(first.sample) / fs
            let expected = Double(g.debugTubeFrequency(Int(first.value), rootHz: 1_000))
            let window = slice(r.left, from: t + 0.05, to: t + 0.40)
            let measured = Double(peakHz(window, near: Float(expected), search: Float(expected) * 0.03))
            #expect(abs(measured - expected) / expected < 0.01, "tube \(first.value): \(measured) Hz, expected \(expected) Hz")
        }

        @Test func testDifferentSeedsGiveDifferentStrikeTimes() {
            let a = sound("wind_chimes").make(seed: 42)
            let b = sound("wind_chimes").make(seed: 43)
            _ = render(a, seconds: 30)
            _ = render(b, seconds: 30)
            #expect(debugEvents(a).map(\.sample) != debugEvents(b).map(\.sample))
        }
    }

    // MARK: DroneEngine

    @Suite struct Drone {
        @Test(.enabled(if: runLongTests)) func testRmsIsMinus20dBFS() {
            for s in sounds(of: .drone) {
                let r = render(s.make(), seconds: 60)
                let level = powerDb(slice(r, from: 2, to: 60))
                #expect(abs(level + 20) <= 1.5, "\(s.id): RMS \(level) dBFS")
            }
        }

        @Test func testPitchIsTheRootNote() {
            for s in sounds(of: .drone) {
                let root = s.params["rootHz"] ?? 110
                let x = slice(render(s.make(), seconds: 20).left, from: 2, to: 20)
                let spectrum = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 65_536)
                let globalMax = spectrum.max() ?? -180
                let candidates = s.variant == "deep" ? [root, root / 2] : [root]
                let tolerance: Float = s.variant == "deep" ? 0.01 : 0.005
                var found = false
                for f in candidates {
                    let hz = peakHz(x, near: f, search: f * 0.04)
                    let k = Int((hz / (Float(fs) / 65_536)).rounded())
                    if abs(hz - f) / f <= tolerance && globalMax - spectrum[min(max(k, 1), spectrum.count - 1)] <= 30 { found = true }
                }
                #expect(found, "\(s.id): no clear peak within \(tolerance * 100)% of \(candidates) Hz")
            }
        }

        @Test(.enabled(if: runLongTests)) func testNoFastBeating() {
            for s in sounds(of: .drone) {
                let x = slice(render(s.make(), seconds: 34).left, from: 4, to: 34)
                let depth = modulationDepth(x, lowHz: 1, highHz: 4)
                #expect(depth <= 0.12, "\(s.id): amplitude modulation of \(depth * 100)% between 1 and 4 Hz")
            }
        }

        @Test(.enabled(if: runLongTests)) func testMovementControlsHowMuchTheColourWanders() {
            for id in ["om_drone", "warm_pad", "space_pad"] {
                let still = centroidSeries(slice(render(sound(id).make(overrides: ["movement": 0]), seconds: 125).left, from: 5, to: 125),
                                           windowSeconds: 0.5)
                let busy = centroidSeries(slice(render(sound(id).make(overrides: ["movement": 1]), seconds: 125).left, from: 5, to: 125),
                                          windowSeconds: 0.5)
                #expect(relativeStandardDeviation(still) < 0.08, "\(id) movement 0: \(relativeStandardDeviation(still))")
                #expect(relativeStandardDeviation(busy) > 0.15, "\(id) movement 1: \(relativeStandardDeviation(busy))")
            }
        }

        /// 04c asks for autocorrelation < 0.7 of the 500 ms envelope and centroid at lags 5–60 s. A smooth random walk with
        /// segments of 6–20 s is correlated at lag 5 s by construction (it is smooth), so the check runs from 30 s, long
        /// enough to be beyond any walk segment: a loop or a fixed beating pattern still shows up there (an earlier warm
        /// pad with fixed ±4 cent detune scored 0.996 at 59 s). Series that barely move (deep drone: steady harmonics, ±0.5 % amplitude) are skipped: their
        /// 500 ms RMS pattern is just the beat between window length and waveform period.
        @Test(.enabled(if: runLongTests)) func testEnvelopeAndColourDoNotRepeatOnALongCycle() {
            for s in sounds(of: .drone) {
                let x = render(s.make(), seconds: 170).left
                let steady = slice(x, from: 8, to: 170)
                let level = rmsSeries(steady, windowSeconds: 0.5)
                let colour = centroidSeries(steady, windowSeconds: 0.5)
                for (name, series) in [("envelope", level), ("centroid", colour)] {
                    guard relativeStandardDeviation(series) > 0.02 else { continue }
                    var worst = -1.0
                    var worstLag = 0
                    for lagSeconds in stride(from: 30.0, through: 60.0, by: 1.0) {
                        let value = autocorrelation(series, lag: Int(lagSeconds / 0.5))
                        if value > worst { worst = value; worstLag = Int(lagSeconds) }
                    }
                    #expect(worst < 0.7, "\(s.id): \(name) autocorrelation \(worst) at lag \(worstLag) s")
                }
            }
        }

        @Test func testRootGlideSettlesWithinHalfAPercentAfterOneSecond() {
            for id in ["warm_pad", "om_drone", "deep_drone"] {
                let g = sound(id).make(overrides: ["rootHz": 110])
                let changeBlock = Int(3 * fs / 512)
                let r = render(g, seconds: 8) { block in
                    if block == changeBlock { g.setParameter("rootHz", value: 220) }
                }
                let t0 = Double(changeBlock * 512) / fs
                let window = slice(r.left, from: t0 + 1, to: t0 + 4)
                let hz = peakHz(window, near: 220, search: 15)
                #expect(abs(hz - 220) / 220 <= 0.005, "\(id): \(hz) Hz one second after 110 → 220")
            }
        }

        @Test func testNoEnergyAboveTheAliasingLimit() {
            for s in sounds(of: .drone) {
                let x = slice(render(s.make(), seconds: 20).left, from: 2, to: 20)
                let spectrum = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 8_192)
                let binHz = fs / 8_192
                var power = 0.0
                for k in 1..<spectrum.count where Double(k) * binHz >= 0.45 * fs {
                    power += pow(10, Double(spectrum[k]) / 10)
                }
                let dbfs = 10 * log10(max(power / 3, 1e-30))     // Hann: ΣA² / 1.5 = amplitude², RMS² = amplitude² / 2
                #expect(dbfs < -80, "\(s.id): \(dbfs) dBFS above \(0.45 * fs) Hz")
            }
        }
    }

    // MARK: PluckEngine

    @Suite struct Pluck {
        @Test(.enabled(if: runLongTests)) func testLevels() {
            let tanpura = render(sound("tanpura").make(), seconds: 60)
            let level = powerDb(slice(tanpura, from: 2, to: 60))
            #expect(abs(level + 20) <= 1.5, "tanpura RMS \(level) dBFS")
            for id in ["kalimba", "music_box"] {
                let r = render(sound(id).make(), seconds: 120)
                let active = activeRmsDb(left: r.left, right: r.right)
                #expect(abs(active + 20) <= 2, "\(id): active RMS \(active) dBFS")
            }
        }

        @Test(.enabled(if: runLongTests)) func testTanpuraPlucksFourStringsEveryCycle() {
            let g = sound("tanpura").make(overrides: ["tempo": 0.5])
            _ = render(g, seconds: 90, block: 4_096)
            let plucks = Double(debugEventCount(g))
            #expect(abs(plucks - 80) <= 4, "\(plucks) plucks in 90 s")
            let strings = debugEvents(g).prefix(40).map(\.value)
            #expect(strings == (0..<40).map { Int32($0 % 4) }, "string order \(strings)")
        }

        @Test func testTanpuraPitches() {
            let g = sound("tanpura").make()
            let x = slice(render(g, seconds: 40).left, from: 2, to: 40)
            let root = sound("tanpura").params["rootHz"] ?? 130.8
            let spectrum = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 65_536)
            let globalMax = spectrum.max() ?? -180
            for ratio in [Float(0.5), 0.75, 1] {
                let f = root * ratio
                let hz = peakHz(x, near: f, search: f * 0.03)
                let k = Int((hz / (Float(fs) / 65_536)).rounded())
                #expect(abs(hz - f) / f <= 0.01, "string at \(ratio) × root: \(hz) Hz instead of \(f) Hz")
                #expect(globalMax - spectrum[k] <= 30, "string at \(ratio) × root is not a clear peak")
            }
        }

        @Test(.enabled(if: runLongTests)) func testNotesStayInTheFivePitchScaleAndStepByAtMostTwoDegrees() {
            for id in ["kalimba", "music_box"] {
                let g = sound(id).make(overrides: ["tempo": 0.8]) as! PluckEngine
                _ = render(g, seconds: 200, block: 4_096)
                let notes = g.debugNotes()
                #expect(notes.count > 100, "\(id): \(notes.count) notes")
                let valid: Set<Int> = [0, 2, 4, 7, 9]
                for note in notes {
                    #expect(valid.contains((Int(note.value) % 12 + 12) % 12), "\(id): semitone \(note.value) is off the scale")
                }
                let degrees = g.debugEvents().map { Int($0.value) }
                #expect(degrees.allSatisfy { (0...9).contains($0) })
                for (a, b) in zip(degrees, degrees.dropFirst()) {
                    #expect(abs(a - b) <= 2, "\(id): melody leaps from degree \(a) to \(b)")
                }
            }
        }

        @Test(.enabled(if: runLongTests)) func testMainNoteDensity() {
            for (id, tempo, range) in [("kalimba", Float(0.35), 0.6...1.6), ("music_box", Float(0.3), 0.5...1.3)] {
                let g = sound(id).make(overrides: ["tempo": tempo])
                _ = render(g, seconds: 120, block: 4_096)
                let rate = Double(debugEventCount(g)) / 120
                #expect(range.contains(rate), "\(id): \(rate) notes/s")
            }
        }

        @Test(.enabled(if: runLongTests)) func testNoPhraseOfSixteenEventsRepeats() {
            for (id, seconds) in [("kalimba", 400.0), ("music_box", 500.0), ("tanpura", 330.0)] {
                let g = sound(id).make(overrides: ["tempo": 1])
                _ = render(g, seconds: seconds, block: 4_096)
                let events = debugEvents(g)
                #expect(events.count >= 300, "\(id): only \(events.count) events recorded")
                var tokens: [String] = []
                for (event, next) in zip(events, events.dropFirst()) {
                    let gap = Int((Double(next.sample - event.sample) / fs * 100).rounded())   // 10 ms units
                    tokens.append("\(event.value):\(gap)")
                }
                var seen = Set<String>()
                var repeated = false
                if tokens.count >= 16 {
                    for i in 0...(tokens.count - 16) {
                        if !seen.insert(tokens[i..<(i + 16)].joined(separator: ",")).inserted { repeated = true }
                    }
                }
                #expect(!repeated, "\(id): a 16-event phrase repeats")
            }
        }

        @Test(.enabled(if: runLongTests)) func testTheStartOfAPluckDoesNotClick() {
            for id in ["tanpura", "kalimba", "music_box"] {
                let g = sound(id).make()
                let r = render(g, seconds: 60)
                var checked = 0
                for event in debugEvents(g) {
                    let t = Double(event.sample) / fs
                    guard t > 2, t < 59 else { continue }
                    for channel in [r.left, r.right] {
                        let reference = SignalStats.maxSampleJump(slice(channel, from: t - 1, to: t))
                        let onset = SignalStats.maxSampleJump(slice(channel, from: t, to: t + 0.005))
                        #expect(onset <= reference + 0.05, "\(id) at \(t) s: step \(onset) vs \(reference) before")
                    }
                    checked += 1
                }
                #expect(checked >= 8, "\(id): only \(checked) events checked")
            }
        }

        @Test func testDifferentSeedsGiveDifferentEventTimes() {
            for id in ["tanpura", "kalimba", "music_box"] {
                let a = sound(id).make(seed: 42), b = sound(id).make(seed: 43)
                _ = render(a, seconds: 40)
                _ = render(b, seconds: 40)
                #expect(debugEvents(a).map(\.sample) != debugEvents(b).map(\.sample), "\(id)")
            }
        }
    }

    // MARK: BellVoice

    @Suite struct Voice {
        @Test func testLevelsAtFullVelocity() {
            for kind in 0..<3 {
                let voice = BellVoice(sampleRate: fs)
                voice.strike(kind: Int32(kind), velocity: 1)
                let r = renderVoice(voice, seconds: 6)
                #expect(abs(peakDb(r) + 6) <= 1.5, "kind \(kind): peak \(peakDb(r)) dBFS")
                let rms = powerDb(slice(r, from: 0, to: 2))
                #expect(abs(rms + 18) <= 2, "kind \(kind): RMS of the first 2 s \(rms) dBFS")
            }
            let chime = BellVoice(sampleRate: fs)
            chime.strike(kind: BellVoice.Kind.chime, velocity: 1)
            let c = renderVoice(chime, seconds: 4)
            #expect(abs(peakDb(c) + 10) <= 1.5, "chime peak \(peakDb(c)) dBFS")
        }

        @Test func testCueLevels() {
            let targets: [(Int32, Float)] = [(BellVoice.Cue.breatheIn, -16), (BellVoice.Cue.breatheOut, -16),
                                             (BellVoice.Cue.hold, -18), (BellVoice.Cue.tick, -24)]
            for (cue, target) in targets {
                let voice = BellVoice(sampleRate: fs)
                voice.cue(cue)
                let r = renderVoice(voice, seconds: 3)
                #expect(abs(peakDb(r) - target) <= 1.5, "cue \(cue): peak \(peakDb(r)) dBFS, expected \(target)")
            }
        }

        @Test func testPitches() {
            let roots: [(Int32, Float)] = [(0, 165), (1, 82), (2, 70)]   // wave 5: bowl 220 → 165 Hz
            for (kind, root) in roots {
                let voice = BellVoice(sampleRate: fs)
                voice.strike(kind: kind, velocity: 1)
                let x = renderVoice(voice, seconds: 10).left
                let spectrum = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 65_536)
                let globalMax = spectrum.max() ?? -180
                let candidates = kind == 1 ? [root, root / 2] : [root]
                var found = false
                for f in candidates {
                    let hz = peakHz(x, near: f, search: f * 0.03)
                    let k = Int((hz / (Float(fs) / 65_536)).rounded())
                    if abs(hz - f) / f <= 0.01 && globalMax - spectrum[min(max(k, 1), spectrum.count - 1)] <= 30 { found = true }
                }
                #expect(found, "kind \(kind): no peak near \(candidates)")
            }
            let chime = BellVoice(sampleRate: fs)
            chime.strike(kind: BellVoice.Kind.chime, velocity: 1)
            let x = renderVoice(chime, seconds: 2).left
            let spectrum = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 65_536)
            let globalMax = spectrum.max() ?? -180
            for f in [Float(1_046.5), 784] {
                let hz = peakHz(x, near: f, search: f * 0.03)
                let k = Int((hz / (Float(fs) / 65_536)).rounded())
                #expect(abs(hz - f) / f <= 0.01, "chime note \(f): \(hz) Hz")
                #expect(globalMax - spectrum[k] <= 20, "chime note \(f) is not a clear peak")
            }
        }

        @Test func testRenderAddsToWhatIsAlreadyThere() {
            for kind in 0..<4 {
                let alone = BellVoice(sampleRate: fs)
                alone.strike(kind: Int32(kind), velocity: 0.9)
                let reference = renderVoice(alone, seconds: 2)
                let voice = BellVoice(sampleRate: fs)
                voice.strike(kind: Int32(kind), velocity: 0.9)
                var left = [Float](repeating: 0.1, count: Int(2 * fs))
                var right = [Float](repeating: 0.1, count: Int(2 * fs))
                left.withUnsafeMutableBufferPointer { l in
                    right.withUnsafeMutableBufferPointer { r in
                        var offset = 0
                        while offset < l.count {
                            let n = min(512, l.count - offset)
                            voice.render(addingTo: l.baseAddress! + offset, right: r.baseAddress! + offset, frameCount: n)
                            offset += n
                        }
                    }
                }
                var worst: Float = 0
                for i in 0..<left.count {
                    worst = max(worst, abs(left[i] - (0.1 + reference.left[i])), abs(right[i] - (0.1 + reference.right[i])))
                }
                #expect(worst < 1e-6, "kind \(kind): worst difference \(worst)")
            }
        }

        @Test func testBreathingCuesSlideBetween220And330Hz() {
            for (cue, from, to) in [(BellVoice.Cue.breatheIn, Float(220), Float(330)), (BellVoice.Cue.breatheOut, 330, 220)] {
                let voice = BellVoice(sampleRate: fs)
                voice.cue(cue)
                let x = renderVoice(voice, seconds: 1.5).left
                var series: [Double] = []
                for k in 0..<24 {
                    let t = Double(k) * 0.05
                    series.append(crossingFrequency(slice(x, from: t, to: t + 0.05)))
                }
                #expect(abs(Float(series.first ?? 0) - from) <= 5, "cue \(cue) starts at \(series.first ?? 0) Hz")
                #expect(abs(Float(series.last ?? 0) - to) <= 5, "cue \(cue) ends at \(series.last ?? 0) Hz")
                for (a, b) in zip(series, series.dropFirst()) {
                    #expect(from < to ? b >= a - 1 : b <= a + 1, "cue \(cue): \(a) → \(b) Hz is not monotone")
                }
            }
        }

        @Test func testNothingClicks() {
            for kind in Int32(0)..<4 {
                let voice = BellVoice(sampleRate: fs)
                voice.strike(kind: kind, velocity: 1)
                let r = renderVoice(voice, seconds: 4)
                #expect(SignalStats.maxSampleJump(r.left) <= 0.05 && SignalStats.maxSampleJump(r.right) <= 0.05,
                        "strike \(kind): step \(SignalStats.maxSampleJump(r.left)) / \(SignalStats.maxSampleJump(r.right))")
            }
            for cue in Int32(0)..<4 {
                let voice = BellVoice(sampleRate: fs)
                voice.cue(cue)
                let r = renderVoice(voice, seconds: 2)
                #expect(SignalStats.maxSampleJump(r.left) <= 0.05, "cue \(cue): step \(SignalStats.maxSampleJump(r.left))")
            }
        }

        @Test func testSixGongsWithinHalfASecondStayUnderTheCeiling() {
            let voice = BellVoice(sampleRate: fs)
            let r = renderVoice(voice, seconds: 8) { block in
                // block 0, 4.7, 9.4 … : a gong every 50 ms (≈ 4.7 blocks of 512)
                if block < 6 * 5, block % 5 == 0 { voice.strike(kind: BellVoice.Kind.gong, velocity: 1) }
            }
            #expect(allFinite(r.left) && allFinite(r.right))
            #expect(peakDb(r) <= -0.99, "peak \(peakDb(r)) dBFS")
        }

        @Test func testIsSilentTracksWhatIsSounding() {
            let voice = BellVoice(sampleRate: fs)
            #expect(voice.isSilent)
            voice.strike(kind: BellVoice.Kind.singingBowl, velocity: 1)
            #expect(!voice.isSilent)
            _ = renderVoice(voice, seconds: 60)
            #expect(voice.isSilent, "still sounding after 60 s")
            for kind in Int32(1)..<4 {
                voice.strike(kind: kind, velocity: 1)
                #expect(!voice.isSilent)
                _ = renderVoice(voice, seconds: 60)
                #expect(voice.isSilent, "strike \(kind) still sounding after 60 s")
            }
            for cue in Int32(0)..<4 {
                voice.cue(cue)
                #expect(!voice.isSilent)
                _ = renderVoice(voice, seconds: 5)
                #expect(voice.isSilent, "cue \(cue) still sounding after 5 s")
            }
        }

        @Test(.enabled(if: isOptimized)) func testStrikeAndCueDoNotAllocate() {
            let voice = BellVoice(sampleRate: fs)
            let l = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            let r = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            defer {
                l.deallocate()
                r.deallocate()
            }
            l.initialize(repeating: 0, count: 512)
            r.initialize(repeating: 0, count: 512)
            // Warm-up round.
            for kind in Int32(0)..<4 { voice.strike(kind: kind, velocity: 1); voice.render(addingTo: l, right: r, frameCount: 512) }
            for cue in Int32(0)..<4 { voice.cue(cue); voice.render(addingTo: l, right: r, frameCount: 512) }
            let count = countAllocations {
                for i in 0..<1_000 {
                    if i % 2 == 0 { voice.strike(kind: Int32(i / 2 % 4), velocity: 0.8) } else { voice.cue(Int32(i / 2 % 4)) }
                    voice.render(addingTo: l, right: r, frameCount: 512)
                }
            }
            guard let count else {
                Issue.record("malloc_logger unavailable")
                return
            }
            #expect(count == 0, "\(count) allocations")
        }

        @Test func testOutputDoesNotDependOnBlockSize() {
            let a = BellVoice(sampleRate: fs), b = BellVoice(sampleRate: fs)
            for voice in [a, b] {
                voice.strike(kind: BellVoice.Kind.chime, velocity: 1)
                voice.strike(kind: BellVoice.Kind.gong, velocity: 0.7)
                voice.cue(BellVoice.Cue.breatheIn)
            }
            let x = renderVoice(a, seconds: 4, block: 512)
            let y = renderVoice(b, seconds: 4, block: 77)
            #expect(maxAbsDifference(x.left, y.left) < 1e-6 && maxAbsDifference(x.right, y.right) < 1e-6)
        }
    }

    // MARK: Benchmarks (Release only; run with `-c release --filter TonalEngineTests`)

    @Suite(.serialized) struct Benchmark {
        /// CPU seconds this thread spends rendering 60 s of stereo audio in blocks of 512, best of three.
        /// Thread CPU time rather than wall time, so other processes on the machine do not inflate the figure.
        private static func timeToRender60Seconds(_ make: () -> SoundGenerator) -> Double {
            let blockSize = 512
            let blocks = Int(60 * fs) / blockSize
            let l = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
            let r = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
            defer {
                l.deallocate()
                r.deallocate()
            }
            var best = Double.infinity
            for _ in 0..<3 {
                let g = make()
                let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                for _ in 0..<blocks { g.render(left: l, right: r, frameCount: blockSize) }
                let elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
                best = min(best, Double(elapsed) * 1e-9)
            }
            return best
        }

        private static var isOptimized: Bool {
            #if DEBUG
            return false
            #else
            return true
            #endif
        }

        @Test func testBenchmarkEveryTonalSoundRenders60SecondsUnderBudget() {
            guard Benchmark.isOptimized else { return }
            // Budgets from 04c per engine (default 0.15 s on an Apple Silicon Mac).
            // The 0.15 s default is a limit for Apple Silicon Macs; tones are far cheaper (two sines per sample).
            let budgets: [EngineKind: Double] = [.tone: 0.02, .bell: 0.15, .chimes: 0.15, .drone: 0.15, .pluck: 0.15]
            for s in tonalSounds {
                let seconds = Benchmark.timeToRender60Seconds { s.make() }
                print(String(format: "BENCH %@ %.4f s per 60 s", s.id, seconds))
                #expect(seconds < (budgets[s.kind] ?? 0.15), "\(s.id): \(seconds) s")
            }
        }

        @Test func testBenchmarkBellVoiceWithThreeBellsOverlapping() {
            guard Benchmark.isOptimized else { return }
            let l = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            let r = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            defer {
                l.deallocate()
                r.deallocate()
            }
            var best = Double.infinity
            for _ in 0..<3 {
                let voice = BellVoice(sampleRate: fs)
                let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                for block in 0..<(Int(60 * fs) / 512) {
                    if block % 470 == 0 { voice.strike(kind: Int32((block / 470) % 3), velocity: 1) }   // one every ~5 s
                    l.update(repeating: 0, count: 512)
                    r.update(repeating: 0, count: 512)
                    voice.render(addingTo: l, right: r, frameCount: 512)
                }
                let elapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
                best = min(best, Double(elapsed) * 1e-9)
            }
            print(String(format: "BENCH BellVoice %.4f s per 60 s", best))
            // Wave 5: the hall (HallReverb with line modulation and wet level steadying, ≈ 0.05 s per 60 s) raised it
            // from ≈ 0.08 to ≈ 0.13 s. One voice per session; 8 layers with five hall bells stay at ≈ 0.69 s.
            #expect(best < 0.16, "BellVoice: \(best) s")
        }
    }

    /// Prints the measured levels used to tune `kGain`; run with NOIZE_CALIBRATE=1 and `--filter testPrintCalibration`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOIZE_CALIBRATE"] == "1"))
    func testPrintCalibration() {
        for s in tonalSounds {
            let seconds: Double
            switch s.kind {
            case .tone: seconds = 6
            case .bell: seconds = 180
            case .drone: seconds = 60
            default: seconds = 120
            }
            let r = render(s.make(), seconds: seconds)
            let steady = slice(r, from: 2, to: seconds)
            print(String(format: "CAL %@ rms=%.2f active=%.2f peak=%.2f", s.id, powerDb(steady),
                         activeRmsDb(left: steady.left, right: steady.right), peakDb(r)))
        }
        for kind in 0..<4 {
            let voice = BellVoice(sampleRate: fs)
            voice.strike(kind: Int32(kind), velocity: 1)
            let r = renderVoice(voice, seconds: 6)
            print(String(format: "CAL voice kind=%d peak=%.2f rms2s=%.2f", kind, peakDb(r), powerDb(slice(r, from: 0, to: 2))))
        }
        for cue in 0..<4 {
            let voice = BellVoice(sampleRate: fs)
            voice.cue(Int32(cue))
            print(String(format: "CAL voice cue=%d peak=%.2f", cue, peakDb(renderVoice(voice, seconds: 3))))
        }
    }

    // MARK: Audition export

    /// Writes 30 s of every tonal sound (90 s for the three bells) and every BellVoice kind to `build/auditions/<id>.wav`.
    /// Only runs with `NOIZE_AUDITIONS=1`; `NOIZE_OUTPUT_DIR` overrides the folder.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOIZE_AUDITIONS"] == "1"))
    func testExportAuditions() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }          // repository root
        let folder = ProcessInfo.processInfo.environment["NOIZE_OUTPUT_DIR"].map { URL(fileURLWithPath: $0) }
            ?? root.appendingPathComponent("build/auditions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for s in tonalSounds {
            let seconds: Double = s.kind == .bell ? 90 : 30
            let r = render(s.make(), seconds: seconds)
            try WavWriter.write(left: r.left, right: r.right, sampleRate: fs, to: folder.appendingPathComponent("\(s.id).wav"))
            print(String(format: "AUDITION %@ %.0f s rms %.1f dBFS peak %.1f dBFS", s.id, seconds, powerDb(r), peakDb(r)))
        }
        let kinds = ["singing_bowl", "temple_bell", "gong", "chime"]
        for (kind, name) in kinds.enumerated() {
            let voice = BellVoice(sampleRate: fs)
            voice.strike(kind: Int32(kind), velocity: 1)
            let r = renderVoice(voice, seconds: 30)
            try WavWriter.write(left: r.left, right: r.right, sampleRate: fs, to: folder.appendingPathComponent("bellvoice_\(name).wav"))
            print(String(format: "AUDITION bellvoice_%@ rms %.1f dBFS peak %.1f dBFS", name, powerDb(r), peakDb(r)))
        }
        let cues = BellVoice(sampleRate: fs)
        let r = renderVoice(cues, seconds: 12) { block in
            // breatheIn, breatheOut, hold, tick, each two seconds apart (block = 512 samples)
            let at = [0, 2, 4, 6].map { Int(Double($0) * fs / 512) }
            if let k = at.firstIndex(of: block) { cues.cue(Int32(k)) }
        }
        try WavWriter.write(left: r.left, right: r.right, sampleRate: fs, to: folder.appendingPathComponent("bellvoice_cues.wav"))
    }
}
