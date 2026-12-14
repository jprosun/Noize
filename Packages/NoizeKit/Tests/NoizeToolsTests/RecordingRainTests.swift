// Owner: wave 6 RAIN. Checks what rain_light, rain_ending and thunder_distant promise the owner (docs/12-GOP-Y-DOT-6.md,
// docs/progress/noize-w6-rain.md): light rain is fine and even (no hail-like hits), the rain that is about to stop is sparse,
// cold and clearly unlike after_rain and rain_light, and distant thunder never comes in a barrage.
// Renders through the real recording engine built from the bundled recordings.json: Release only (or NOIZE_FULL_TESTS=1).
// Report mode (numbers only, no audio files): NOIZE_RAIN_REPORT=1 tools/swift-test.sh <scratch> -c release --filter testRainReport
//   NOIZE_RAIN_ONLY=rain_light,rain_ending   sound ids (default: rain_light, rain_ending, after_rain, thunder_distant)
//   NOIZE_RAIN_PARAMS=intensity=1,distance=0 param overrides for every sound
//   NOIZE_RAIN_SECONDS=120                   render length
//   NOIZE_RAIN_MANIFEST=/abs/recordings.json another manifest (same Recordings folder), to compare designs
import Foundation
import Testing
import NoizeCore
@testable import NoizeDSP
@testable import NoizeAudio

private let rainFs = 48_000.0

private let rainTestsEnabled: Bool = {
    #if DEBUG
    return ProcessInfo.processInfo.environment["NOIZE_FULL_TESTS"] == "1"
    #else
    return true
    #endif
}()

private struct RainRig {
    let catalog: Catalog
    let library: RecordingLibrary

    init(manifestURL: URL = RecordingPaths.manifestURL) throws {
        catalog = try CatalogLoader.loadBundled().catalog
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: manifestURL))
        library = RecordingLibrary(manifest: manifest, directory: RecordingPaths.directory)
    }

    struct Output {
        var left: [Float]
        var right: [Float]
        var recorded: Bool
        var renderSeconds: Double
        var eventLog: [Int]?
        var eventRate: Double
    }

    /// Renders `id` like the engine: recorded sounds through the recording engine (prefill, a feeder tick every 100 ms),
    /// the others through their algorithmic engine.
    func render(_ id: String, seconds: Double, overrides: [String: Double] = [:], slot: Int = 0, logEvents: Bool = false) throws -> Output {
        let sound = try #require(catalog.sound(id), "\(id) is not in the catalog")
        let kind = try #require(EngineKind(rawValue: sound.engine))
        let known = overrides.filter { catalog.engines[sound.engine]?.params[$0.key] != nil }
        let resolved = catalog.resolvedParams(for: sound, overrides: known)
        let total = Int(seconds * rainFs)
        guard let plan = library.plan(for: id) else {
            let config = GeneratorConfig(sampleRate: rainFs, seed: LayerSeed.make(soundID: id, slot: slot), variant: sound.variant,
                                         params: resolved.mapValues { Float($0) })
            let start = ContinuousClock.now
            let out = RenderHarness.render(GeneratorFactory.make(kind, config: config), sampleRate: rainFs, seconds: seconds, blockSize: 512)
            return Output(left: out.left, right: out.right, recorded: false, renderSeconds: (ContinuousClock.now - start).seconds,
                          eventLog: nil, eventRate: rainFs)
        }
        let generator = NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant, resolved: resolved,
                                                               seed: LayerSeed.make(soundID: id, slot: slot), sampleRate: rainFs,
                                                               logStreams: logEvents)
        generator.prefill()
        var left = [Float](repeating: 0, count: total), right = [Float](repeating: 0, count: total)
        var done = 0, since = 0
        var busy = Duration.zero
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                while done < total {
                    let n = min(512, total - done)
                    let start = ContinuousClock.now
                    generator.render(left: lb + done, right: rb + done, frameCount: n)
                    busy += ContinuousClock.now - start
                    done += n
                    since += n
                    if since >= Int(0.1 * rainFs) {
                        generator.feed(boosted: false)
                        since = 0
                    }
                }
            }
        }
        #expect(!generator.isUsingFallback, "\(id) fell back to the algorithmic engine")
        #expect(generator.underrunCount == 0, "\(id): underruns")
        return Output(left: left, right: right, recorded: true, renderSeconds: busy.seconds,
                      eventLog: generator.events?.eventLog, eventRate: generator.events?.sampleRate ?? rainFs)
    }
}

private extension Duration {
    var seconds: Double { Double(components.seconds) + Double(components.attoseconds) * 1e-18 }
}

/// Numbers for the rain sounds (mono mix unless noted, after the first `skip` seconds).
enum RainMetrics {
    struct Result {
        var rms = 0.0
        var gated = 0.0
        var peak = 0.0
        /// Share of samples above the 0.7 soft-ceiling knee (%).
        var hot = 0.0
        var centroid = 0.0
        /// p95 − p50 of the 2–8 kHz band level in 5.3 ms frames (dB): how far single drops stand out of the rain.
        /// White noise reads 2; the hail-like wave 5 rain_light read 6.8.
        var dropRise = 0.0
        /// Drops per second that rise 9 dB over the last 300 ms (5 ms envelope, ≥ 60 ms apart).
        var dropsPerSecond = 0.0
        /// Energy below 250 Hz relative to 250 Hz–4 kHz (dB): low = little warmth, colder.
        var warmth = 0.0
        /// Energy 4–16 kHz relative to 200 Hz–4 kHz (dB).
        var hiss = 0.0
        /// p95 − p5 of the 2 s window levels (dB).
        var swing = 0.0
    }

    static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        sorted.isEmpty ? 0 : sorted[Int((Double(sorted.count - 1) * p).rounded())]
    }

    /// Power spectra in Hann frames of `size`, hop `size / 2`.
    static func frames(_ samples: [Float], size: Int) -> [[Float]] {
        let analyzer = SpectrumAnalyzer(fftSize: size)
        var out: [[Float]] = []
        var start = 0
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            while start + size <= samples.count {
                out.append(analyzer.magnitudesDb(base + start).map { powf(10, $0 / 10) })
                start += size / 2
            }
        }
        return out
    }

    static func measure(left: [Float], right: [Float], sampleRate: Double, skip seconds: Double = 2) -> Result {
        let skip = min(left.count, Int(seconds * sampleRate))
        let l = Array(left[skip...]), r = Array(right[skip...])
        let mono = zip(l, r).map { 0.5 * ($0 + $1) }
        var result = Result()
        var sum = 0.0, hot = 0
        for v in l { sum += Double(v) * Double(v); if abs(v) > 0.7 { hot += 1 } }
        for v in r { sum += Double(v) * Double(v); if abs(v) > 0.7 { hot += 1 } }
        let count = max(1, l.count + r.count)
        result.rms = 10 * log10(max(sum / Double(count), 1e-30))
        result.hot = 100 * Double(hot) / Double(count)
        result.gated = Double(SignalStats.gatedRmsDb(left: l, right: r, sampleRate: sampleRate))
        result.peak = 20 * log10(Double(max(SignalStats.peak(l), SignalStats.peak(r), 1e-9)))
        result.centroid = Double(SpectrumAnalyzer.centroidHz(mono, sampleRate: sampleRate))

        let size = 2048, binHz = sampleRate / Double(size)
        var mean = [Double](repeating: 0, count: size / 2)
        let spectra = frames(mono, size: size)
        for frame in spectra { for k in 0..<(size / 2) { mean[k] += Double(frame[k]) } }
        func band(_ lo: Double, _ hi: Double) -> Double {
            var e = 0.0
            for k in 1..<(size / 2) where Double(k) * binHz >= lo && Double(k) * binHz < hi { e += mean[k] }
            return max(e, 1e-30)
        }
        result.warmth = 10 * log10(band(20, 250) / band(250, 4000))
        result.hiss = 10 * log10(band(4000, 16_000) / band(200, 4000))

        let small = frames(mono, size: 256)
        let smallBin = sampleRate / 256
        let lo = Int((2000 / smallBin).rounded(.up)), hi = Int((8000 / smallBin).rounded(.down))
        let levels = small.map { frame -> Double in
            var e = 0.0
            for k in lo...hi { e += Double(frame[k]) }
            return 10 * log10(max(e, 1e-30))
        }.sorted()
        result.dropRise = percentile(levels, 0.95) - percentile(levels, 0.5)

        let envelope = SignalStats.envelopeDb(mono, sampleRate: sampleRate, windowMs: 5)
        let drops = SignalStats.onsets(envelopeDb: envelope, windowMs: 5, riseDb: 9, minGapMs: 60)
        result.dropsPerSecond = Double(drops.count) / max(1, Double(mono.count) / sampleRate)

        let window = Int(2 * sampleRate)
        var windows: [Double] = []
        var start = 0
        while start + window <= l.count {
            var e = 0.0
            for i in start..<(start + window) { e += Double(l[i]) * Double(l[i]) + Double(r[i]) * Double(r[i]) }
            windows.append(10 * log10(max(e / Double(2 * window), 1e-30)))
            start += window / 2
        }
        windows.sort()
        result.swing = percentile(windows, 0.95) - percentile(windows, 0.05)
        return result
    }

    static func f(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }
}

@Suite(.serialized) struct RecordingRainTests {
    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// Numbers for the progress report. Off unless NOIZE_RAIN_REPORT=1.
    @Test(.enabled(if: ToolsGate.isOn("NOIZE_RAIN_REPORT")))
    func testRainReport() throws {
        let manifestURL = Self.env["NOIZE_RAIN_MANIFEST"].map { URL(fileURLWithPath: $0) } ?? RecordingPaths.manifestURL
        let rig = try RainRig(manifestURL: manifestURL)
        let seconds = Double(Self.env["NOIZE_RAIN_SECONDS"] ?? "") ?? 120
        var overrides: [String: Double] = [:]
        for pair in (Self.env["NOIZE_RAIN_PARAMS"] ?? "").split(separator: ",") {
            let kv = pair.split(separator: "=")
            if kv.count == 2, let value = Double(kv[1]) { overrides[String(kv[0])] = value }
        }
        var ids = ["rain_light", "rain_ending", "after_rain", "thunder_distant"]
        if let only = Self.env["NOIZE_RAIN_ONLY"], !only.isEmpty { ids = only.split(separator: ",").map(String.init) }
        func f(_ value: Double, _ digits: Int = 1) -> String { RainMetrics.f(value, digits) }
        print("rain report | âm | RMS | có cổng | đỉnh | >0,7 % | trọng tâm | nổi hạt | hạt/s | ấm <250 | xì >4k | dồn/thưa | render s/60 s |")
        for id in ids {
            let out = try rig.render(id, seconds: seconds, overrides: overrides, logEvents: true)
            let m = RainMetrics.measure(left: out.left, right: out.right, sampleRate: rainFs)
            print("rain report | \(id) | \(f(m.rms)) | \(f(m.gated)) | \(f(m.peak)) | \(f(m.hot, 3)) | \(f(m.centroid, 0)) | \(f(m.dropRise)) | "
                + "\(f(m.dropsPerSecond, 2)) | \(f(m.warmth)) | \(f(m.hiss)) | \(f(m.swing)) | \(f(out.renderSeconds * 60 / seconds, 3)) |")
            if let log = out.eventLog, log.count > 1 {
                let gaps = zip(log.dropFirst(), log).map { Double($0 - $1) / out.eventRate }.sorted()
                print("rain events | \(id) | \(log.count) events, \(f(Double(log.count) * 60 / seconds, 1))/min | gap min \(f(gaps.first ?? 0)) "
                    + "p10 \(f(RainMetrics.percentile(gaps, 0.1))) p50 \(f(RainMetrics.percentile(gaps, 0.5))) s |")
            }
        }
    }

    /// Owner wave 6 #1: rain_light sounded like hail (hard, close, sparse hits). At its default it must be a fine, even rain:
    /// drops stand out little over the rain, at the reference level, and both sliders still change the sound.
    @Test(.enabled(if: rainTestsEnabled))
    func testRainLightIsFineAndEvenNotHail() throws {
        let rig = try RainRig()
        let base = try rig.render("rain_light", seconds: 40)
        let m = RainMetrics.measure(left: base.left, right: base.right, sampleRate: rainFs)
        #expect(abs(m.rms - -20) <= 1.5, "rain_light RMS \(m.rms)")
        #expect(m.peak <= -0.95, "rain_light peak \(m.peak)")
        #expect(m.dropRise <= 4.5, "rain_light drops rise \(m.dropRise) dB over the rain (wave 5: 6.8)")
        #expect(m.swing <= 6, "rain_light surges \(m.swing) dB")
        let drizzle = try rig.render("rain_light", seconds: 30, overrides: ["intensity": 0])
        let moderate = try rig.render("rain_light", seconds: 30, overrides: ["intensity": 1])
        let low = RainMetrics.measure(left: drizzle.left, right: drizzle.right, sampleRate: rainFs)
        let high = RainMetrics.measure(left: moderate.left, right: moderate.right, sampleRate: rainFs)
        #expect(high.rms - low.rms >= 3, "intensity 0 → 1 changes RMS by \(high.rms - low.rms) dB")
        #expect(high.dropRise <= 4.5, "rain_light at intensity 1: drops rise \(high.dropRise) dB")
        let near = try rig.render("rain_light", seconds: 30, overrides: ["distance": 0])
        let far = try rig.render("rain_light", seconds: 30, overrides: ["distance": 1])
        let n = RainMetrics.measure(left: near.left, right: near.right, sampleRate: rainFs)
        let d = RainMetrics.measure(left: far.left, right: far.right, sampleRate: rainFs)
        #expect(d.centroid < n.centroid * 0.85, "distance 0 → 1 moves the centroid \(n.centroid) → \(d.centroid) Hz")
    }

    /// Owner wave 6 #6: the rain that is about to stop. Sparse drops over a thin rain, cold (little low warmth), at the
    /// reference level, and clearly unlike after_rain (algorithmic drips over near silence) and rain_light (even rain).
    @Test(.enabled(if: rainTestsEnabled))
    func testRainEndingIsSparseColdAndUnlikeAfterRainAndRainLight() throws {
        let rig = try RainRig()
        let ending = try rig.render("rain_ending", seconds: 60, logEvents: true)
        let e = RainMetrics.measure(left: ending.left, right: ending.right, sampleRate: rainFs)
        let lightOut = try rig.render("rain_light", seconds: 40)
        let light = RainMetrics.measure(left: lightOut.left, right: lightOut.right, sampleRate: rainFs)
        let afterOut = try rig.render("after_rain", seconds: 40)
        let after = RainMetrics.measure(left: afterOut.left, right: afterOut.right, sampleRate: rainFs)
        #expect(abs(e.rms - -20) <= 1.5, "rain_ending RMS \(e.rms)")
        #expect(e.peak <= -0.95, "rain_ending peak \(e.peak)")
        #expect(e.dropRise >= light.dropRise + 2.5, "rain_ending drops rise \(e.dropRise) dB, rain_light \(light.dropRise)")
        #expect(e.dropRise <= after.dropRise - 8, "rain_ending drops rise \(e.dropRise) dB, after_rain \(after.dropRise)")
        #expect(e.warmth <= light.warmth - 3, "rain_ending warmth \(e.warmth) dB, rain_light \(light.warmth)")
        let log = try #require(ending.eventLog)
        let perMinute = Double(log.count) * 60 / 60
        #expect((8...30).contains(perMinute), "rain_ending gutter drips per minute: \(perMinute)")
        // intensity = how much rain is left; distance moves the sound away.
        let stopping = try rig.render("rain_ending", seconds: 30, overrides: ["intensity": 0])
        let raining = try rig.render("rain_ending", seconds: 30, overrides: ["intensity": 1])
        let s = RainMetrics.measure(left: stopping.left, right: stopping.right, sampleRate: rainFs)
        let r = RainMetrics.measure(left: raining.left, right: raining.right, sampleRate: rainFs)
        #expect(r.rms - s.rms >= 2, "intensity 0 → 1 changes RMS by \(r.rms - s.rms) dB")
        #expect(r.dropRise <= s.dropRise - 1.5, "intensity 1 fills the gaps: drops rise \(s.dropRise) → \(r.dropRise) dB")
        let near = try rig.render("rain_ending", seconds: 30, overrides: ["distance": 0])
        let far = try rig.render("rain_ending", seconds: 30, overrides: ["distance": 1])
        let n = RainMetrics.measure(left: near.left, right: near.right, sampleRate: rainFs)
        let d = RainMetrics.measure(left: far.left, right: far.right, sampleRate: rainFs)
        #expect(d.centroid < n.centroid * 0.85, "distance 0 → 1 moves the centroid \(n.centroid) → \(d.centroid) Hz")
    }

    /// Owner wave 6 #2: a little more thunder (interval 45 s) but never a barrage: thunders keep a minimum spacing
    /// (events.regularity: the shortest wait is regularity × interval), average the catalog interval, and the gated level
    /// stays at the reference. The level is judged like scripts/audit-recordings.sh (first 60 s at defaults): the quiet
    /// storm-thunder bed keeps every block above the −50 dBFS gate, so over 15 minutes the gated RMS equals the plain RMS
    /// and reads about 3.5 dB lower (docs/progress/noize-w6-rain.md).
    @Test(.enabled(if: rainTestsEnabled))
    func testDistantThunderKeepsItsSpacingAndLevel() throws {
        let rig = try RainRig()
        let seconds = 900.0
        let out = try rig.render("thunder_distant", seconds: seconds, logEvents: true)
        let minute = Int(60 * rainFs)
        let gated = Double(SignalStats.gatedRmsDb(left: Array(out.left[..<minute]), right: Array(out.right[..<minute]), sampleRate: rainFs))
        #expect(abs(gated - -20) <= 1.5, "thunder_distant gated RMS over the first 60 s: \(gated)")
        #expect(20 * log10(Double(max(SignalStats.peak(out.left), SignalStats.peak(out.right)))) <= -0.95)
        let log = try #require(out.eventLog)
        let gaps = zip(log.dropFirst(), log).map { Double($0 - $1) / out.eventRate }
        let interval = try #require(rig.catalog.sound("thunder_distant")?.params["interval"])
        let mean = seconds / Double(max(1, log.count))
        #expect(abs(mean - interval) <= interval * 0.3, "mean spacing \(mean) s for interval \(interval) s")
        #expect((gaps.min() ?? 0) >= 0.3 * interval, "closest thunders \(gaps.min() ?? 0) s apart")
        let starts = log.map { Double($0) / out.eventRate }
        let crowded = starts.indices.map { i in starts[i...].prefix { $0 < starts[i] + 60 }.count }.max() ?? 0
        #expect(crowded <= 3, "\(crowded) thunders within one minute")
    }
}
