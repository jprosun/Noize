// Owner: wave 5 WATER. Measures how much broadband hiss masks the pitched water content (owner feedback #12, docs/11).
// Runs only with NOIZE_WATER_HISS=1 (plain `swift test` skips it). Numbers only, no audio files are written.
//   NOIZE_WATER_ONLY=stream,fountain     only these sound ids (default: the 10 water sounds)
//   NOIZE_WATER_FILES=/abs/a.mp3,/abs/b  also measure raw files (whole file + 5 s windows), e.g. candidate recordings
//   NOIZE_WATER_SECONDS=60               render length per sound
//   NOIZE_WATER_PARAMS=flow=0.2          overrides for every rendered sound (to measure a slider position)
//   NOIZE_WATER_LAYERS=1                 per-layer band levels of the algorithmic engines (debugLayers)
//   NOIZE_WATER_SEEDS=42,43              algorithmic sounds: RMS per seed (spread of the level over seeds)
// Metrics (mono mix, after the first 2 s):
//   hiss  = 10·log10(E(4–16 kHz) / E(200 Hz–4 kHz)) of the long-term spectrum. Lower = less hiss.
//   tonal = mean over frames of −10·log10(spectral flatness) of the 200 Hz–4 kHz spectrum whitened by the long-term
//           spectrum, minus the stationary-noise value (≈ 2.5 dB). 0 = noise only; higher = pitched events (bubbles,
//           plinks) stand out of the noise.
//   spike = p95 − p50 of the 200 Hz–4 kHz band level in 5.3 ms frames (dB): how far events rise over the bed.
//   spikeHi = the same in 2–8 kHz: how clearly single rain drops stand out of the rain bed.
//   var2, var10 = standard deviation (dB) of the RMS level in 2 s and 10 s windows (hop 1 s): low = "even", steady.
//   swing = p95 − p5 of the 2 s window levels (dB): how far the sound surges and eases (rain: keep within ±3 dB).
// Wave 5 rain group: the same tool, NOIZE_WATER_ONLY takes any sound id, NOIZE_WATER_SET=rain picks the rain sounds.
import Foundation
import Testing
import NoizeCore
@testable import NoizeDSP
@testable import NoizeAudio

private let hissFs = 48_000.0

enum WaterHissMetrics {
    struct Result {
        var rms: Double
        var gated: Double
        var peak: Double
        var hiss: Double
        var hiss8k: Double
        var tonal: Double
        var spike: Double
        var centroid: Double
        var spikeHi: Double = 0
        var var2: Double = 0
        var var10: Double = 0
        var swing: Double = 0
    }

    /// RMS level (dB) of stereo windows of `window` seconds, every `hop` seconds.
    static func windowLevels(left: [Float], right: [Float], sampleRate: Double, window: Double, hop: Double) -> [Double] {
        let w = Int(window * sampleRate), h = max(1, Int(hop * sampleRate))
        var out: [Double] = []
        var start = 0
        while start + w <= left.count {
            var e = 0.0
            for i in start..<(start + w) { e += Double(left[i]) * Double(left[i]) + Double(right[i]) * Double(right[i]) }
            out.append(10 * log10(max(e / Double(2 * w), 1e-30)))
            start += h
        }
        return out
    }

    static func stdDev(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count - 1)).squareRoot()
    }

    static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        sorted.isEmpty ? 0 : sorted[Int((Double(sorted.count - 1) * p).rounded())]
    }

    /// Power spectra of `samples` in frames of `size` (Hann), hop `size / 2`. Index [frame][bin].
    static func frames(_ samples: [Float], size: Int) -> [[Float]] {
        let analyzer = SpectrumAnalyzer(fftSize: size)
        var out: [[Float]] = []
        var start = 0
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            while start + size <= samples.count {
                let db = analyzer.magnitudesDb(base + start)
                out.append(db.map { powf(10, $0 / 10) })
                start += size / 2
            }
        }
        return out
    }

    static func measure(left: [Float], right: [Float], sampleRate: Double, skipSeconds: Double = 2) -> Result {
        let skip = min(left.count, Int(skipSeconds * sampleRate))
        let l = Array(left[skip...]), r = Array(right[skip...])
        let mono = zip(l, r).map { 0.5 * ($0 + $1) }
        var sum = 0.0
        for v in l { sum += Double(v) * Double(v) }
        for v in r { sum += Double(v) * Double(v) }
        let rms = 10 * log10(max(sum / Double(max(1, l.count + r.count)), 1e-30))
        let gated = Double(SignalStats.gatedRmsDb(left: l, right: r, sampleRate: sampleRate))
        let peak = 20 * log10(Double(max(SignalStats.peak(l), SignalStats.peak(r), 1e-9)))
        let centroid = Double(SpectrumAnalyzer.centroidHz(mono, sampleRate: sampleRate))

        // Long-term spectrum and whitened flatness, 2048-point frames.
        let size = 2048
        let spectra = frames(mono, size: size)
        let binHz = sampleRate / Double(size)
        let half = size / 2
        var mean = [Double](repeating: 0, count: half)
        for frame in spectra { for k in 0..<half { mean[k] += Double(frame[k]) } }
        let n = Double(max(1, spectra.count))
        for k in 0..<half { mean[k] /= n }
        func band(_ lo: Double, _ hi: Double) -> Double {
            var e = 0.0
            for k in 1..<half where Double(k) * binHz >= lo && Double(k) * binHz < hi { e += mean[k] }
            return e
        }
        let mid = band(200, 4000)
        let hiss = 10 * log10(max(band(4000, 16_000), 1e-30) / max(mid, 1e-30))
        let hiss8k = 10 * log10(max(band(8000, 16_000), 1e-30) / max(mid, 1e-30))
        let lo = Int((200 / binHz).rounded(.up)), hi = Int((4000 / binHz).rounded(.down))
        var bandLevels: [Double] = []
        for frame in spectra {
            var e = 0.0
            for k in lo...hi { e += Double(frame[k]) }
            bandLevels.append(10 * log10(max(e, 1e-30)))
        }
        let sortedLevels = bandLevels.sorted()
        let floor = sortedLevels.isEmpty ? -300 : sortedLevels[sortedLevels.count / 2] - 15
        var tonalSum = 0.0, tonalCount = 0.0
        for (index, frame) in spectra.enumerated() where bandLevels[index] > floor {
            var logSum = 0.0, linSum = 0.0
            for k in lo...hi {
                let w = max(Double(frame[k]) / max(mean[k], 1e-30), 1e-12)
                logSum += log(w)
                linSum += w
            }
            let count = Double(hi - lo + 1)
            let flatness = exp(logSum / count) / max(linSum / count, 1e-30)
            tonalSum += -10 * log10(max(flatness, 1e-12))
            tonalCount += 1
        }
        let tonal = (tonalCount > 0 ? tonalSum / tonalCount : 0) - stationaryTonal

        // Event rise: 256-sample frames (5.3 ms at 48 kHz), 200 Hz–4 kHz band level.
        let small = frames(mono, size: 256)
        let smallBin = sampleRate / 256
        let slo = Int((200 / smallBin).rounded(.up)), shi = Int((4000 / smallBin).rounded(.down))
        let fine = small.map { frame -> Double in
            var e = 0.0
            for k in slo...shi { e += Double(frame[k]) }
            return 10 * log10(max(e, 1e-30))
        }.sorted()
        let spike = fine.isEmpty ? 0 : fine[Int(Double(fine.count - 1) * 0.95)] - fine[fine.count / 2]
        let hlo = Int((2000 / smallBin).rounded(.up)), hhi = Int((8000 / smallBin).rounded(.down))
        let fineHi = small.map { frame -> Double in
            var e = 0.0
            for k in hlo...hhi { e += Double(frame[k]) }
            return 10 * log10(max(e, 1e-30))
        }.sorted()
        let spikeHi = fineHi.isEmpty ? 0 : percentile(fineHi, 0.95) - percentile(fineHi, 0.5)
        let w2 = windowLevels(left: l, right: r, sampleRate: sampleRate, window: 2, hop: 1)
        let w10 = windowLevels(left: l, right: r, sampleRate: sampleRate, window: 10, hop: 1)
        let sorted2 = w2.sorted()
        var result = Result(rms: rms, gated: gated, peak: peak, hiss: hiss, hiss8k: hiss8k, tonal: tonal, spike: spike, centroid: centroid)
        result.spikeHi = spikeHi
        result.var2 = stdDev(w2)
        result.var10 = stdDev(w10)
        result.swing = percentile(sorted2, 0.95) - percentile(sorted2, 0.05)
        return result
    }

    /// Mean whitened flatness of stationary Gaussian noise in this measurement (subtracted so noise reads 0).
    static let stationaryTonal: Double = 2.507

    static func f(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }
}

private struct WaterRig {
    let catalog: Catalog
    let library: RecordingLibrary

    init() throws {
        catalog = try CatalogLoader.loadBundled().catalog
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
        library = RecordingLibrary(manifest: manifest, directory: RecordingPaths.directory)
    }

    /// Seconds spent inside `render` calls (the audio thread's share; decoding runs in `feed`, on the feeder thread in the app).
    final class Timer { var renderSeconds = 0.0 }

    func render(_ id: String, seconds: Double, overrides: [String: Double], timer: Timer = Timer(), seed: UInt64? = nil) throws -> (left: [Float], right: [Float], recorded: Bool) {
        guard let sound = catalog.sound(id), let kind = EngineKind(rawValue: sound.engine) else { throw CocoaError(.featureUnsupported) }
        let resolved = catalog.resolvedParams(for: sound, overrides: overrides.filter { catalog.engines[sound.engine]?.params[$0.key] != nil })
        if let plan = library.plan(for: id) {
            let generator = NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant, resolved: resolved,
                                                                   seed: LayerSeed.make(soundID: id, slot: 0), sampleRate: hissFs, logStreams: false)
            generator.prefill()
            let total = Int(seconds * hissFs)
            var left = [Float](repeating: 0, count: total), right = [Float](repeating: 0, count: total)
            var done = 0, since = 0
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                    while done < total {
                        let n = min(512, total - done)
                        let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                        generator.render(left: lb + done, right: rb + done, frameCount: n)
                        timer.renderSeconds += Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) * 1e-9
                        done += n
                        since += n
                        if since >= Int(0.1 * hissFs) {
                            generator.feed(boosted: false)
                            since = 0
                        }
                    }
                }
            }
            return (left, right, true)
        }
        let params = resolved.mapValues { Float($0) }
        let config = GeneratorConfig(sampleRate: hissFs, seed: seed ?? fnv1a64(id), variant: sound.variant, params: params)
        let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let out = RenderHarness.render(GeneratorFactory.make(kind, config: config), sampleRate: hissFs, seconds: seconds, blockSize: 512)
        timer.renderSeconds += Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) * 1e-9
        return (out.left, out.right, false)
    }
}

@Suite(.serialized) struct WaterHissReport {
    static let waterIDs = ["stream", "waterfall", "fountain", "ocean_waves", "lake_lapping", "distant_surf", "cave_drips",
                           "after_rain", "underwater", "aquarium"]
    static let rainIDs = ["rain_light", "rain_heavy", "rain_leaves", "rain_tent", "thunder_distant", "rain_tin_roof", "rain_window"]

    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    @Test(.enabled(if: ToolsGate.isOn("NOIZE_WATER_HISS")))
    func testWaterHissAtDefaults() throws {
        let rig = try WaterRig()
        let seconds = Double(Self.env["NOIZE_WATER_SECONDS"] ?? "") ?? 60
        var overrides: [String: Double] = [:]
        for pair in (Self.env["NOIZE_WATER_PARAMS"] ?? "").split(separator: ",") {
            let kv = pair.split(separator: "=")
            if kv.count == 2, let v = Double(kv[1]) { overrides[String(kv[0])] = v }
        }
        var ids = Self.env["NOIZE_WATER_SET"] == "rain" ? Self.rainIDs : Self.waterIDs
        if let only = Self.env["NOIZE_WATER_ONLY"], !only.isEmpty {
            ids = only.split(separator: ",").map(String.init).filter { rig.catalog.sound($0) != nil }   // "-": files only
        }
        func f(_ v: Double, _ d: Int = 1) -> String { WaterHissMetrics.f(v, d) }
        // Reference: white and pink noise through the same metric.
        var white = Rng(seed: 7)
        let noise = (0..<Int(20 * hissFs)).map { _ in 0.1 * white.range(-1, 1) }
        let w = WaterHissMetrics.measure(left: noise, right: noise, sampleRate: hissFs, skipSeconds: 0)
        print("water hiss REF white: hiss \(f(w.hiss)) tonal \(f(w.tonal, 2)) spike \(f(w.spike))")
        if !ids.isEmpty {
            print("water hiss | âm | nguồn | RMS | có cổng | đỉnh | hiss>4k | hiss>8k | tonal | spike | centroid | render | spikeHi | var2 | var10 | swing |")
        }
        for id in ids {
            let timer = WaterRig.Timer()
            let out = try rig.render(id, seconds: seconds, overrides: overrides, timer: timer)
            let m = WaterHissMetrics.measure(left: out.left, right: out.right, sampleRate: hissFs)
            let cpu = timer.renderSeconds * 60 / seconds
            print("water hiss | \(id) | \(out.recorded ? "bản thu" : "thuật toán") | \(f(m.rms)) | \(f(m.gated)) | \(f(m.peak)) | \(f(m.hiss)) | \(f(m.hiss8k)) | \(f(m.tonal, 2)) | \(f(m.spike)) | \(f(m.centroid, 0)) | render \(f(cpu, 3)) s/60 s | \(f(m.spikeHi)) | \(f(m.var2, 2)) | \(f(m.var10, 2)) | \(f(m.swing)) |")
        }
        for seedText in (Self.env["NOIZE_WATER_SEEDS"] ?? "").split(separator: ",") {
            guard let seed = UInt64(seedText) else { continue }
            for id in ids {
                let out = try rig.render(id, seconds: seconds, overrides: overrides, seed: seed)
                guard !out.recorded else { continue }
                let m = WaterHissMetrics.measure(left: out.left, right: out.right, sampleRate: hissFs)
                print("water seed | \(id) | seed \(seed) | RMS \(f(m.rms)) | peak \(f(m.peak)) | var10 \(f(m.var10, 2)) | swing \(f(m.swing)) |")
            }
        }
        for path in (Self.env["NOIZE_WATER_FILES"] ?? "").split(separator: ",").map(String.init) where !path.isEmpty {
            let audio = try RecordingAudio.load(URL(fileURLWithPath: path))
            let left = audio.channels[0], right = audio.channels.count > 1 ? audio.channels[1] : audio.channels[0]
            let m = WaterHissMetrics.measure(left: left, right: right, sampleRate: audio.sampleRate, skipSeconds: 0.5)
            let name = URL(fileURLWithPath: path).lastPathComponent
            // Crest: at RMS −20 dBFS, which share of samples passes the 0.7 soft-clip knee, and the 99.9th percentile.
            let scale = Float(pow(10, (-20 - m.rms) / 20))
            var mags = (left + right).map { abs($0) * scale }
            let hot = Double(mags.filter { $0 > 0.7 }.count) / Double(max(1, mags.count))
            mags.sort()
            let p999 = 20 * log10(Double(max(mags[Int(Double(mags.count - 1) * 0.999)], 1e-9)))
            print("water file crest | \(name) | at −20 RMS: peak \(f(m.peak - m.rms - 20)) dBFS, p99.9 \(f(p999)) dBFS, samples > 0.7: \(f(hot * 100, 3)) %")
            print("water file | \(name) | \(f(audio.duration)) s \(audio.channels.count) ch \(Int(audio.sampleRate)) Hz | RMS \(f(m.rms)) peak \(f(m.peak)) | hiss \(f(m.hiss)) hiss8k \(f(m.hiss8k)) tonal \(f(m.tonal, 2)) spike \(f(m.spike)) centroid \(f(m.centroid, 0)) | spikeHi \(f(m.spikeHi)) var2 \(f(m.var2, 2)) var10 \(f(m.var10, 2)) swing \(f(m.swing))")
            let env = WaterHissMetrics.windowLevels(left: left, right: right, sampleRate: audio.sampleRate, window: 2, hop: 2)
            print("water file env2 \(name) (2 s levels from 0 s): " + env.map { f($0, 0) }.joined(separator: " "))
            // 5 s windows: where the hiss is worst (for `exclude`).
            let window = Int(5 * audio.sampleRate)
            var rows: [String] = []
            var start = 0
            while start + window <= left.count {
                let wm = WaterHissMetrics.measure(left: Array(left[start..<(start + window)]), right: Array(right[start..<(start + window)]),
                                                  sampleRate: audio.sampleRate, skipSeconds: 0)
                rows.append("\(Int(Double(start) / audio.sampleRate))s:\(f(wm.rms))/\(f(wm.hiss))/\(f(wm.tonal, 1))")
                start += window
            }
            print("water file windows \(name) (t:RMS/hiss/tonal): \(rows.joined(separator: " "))")
        }
    }

    /// Band levels (dBFS) of each debug layer alone: where the hiss of an algorithmic engine comes from.
    @Test(.enabled(if: ToolsGate.isOn("NOIZE_WATER_HISS") && ToolsGate.isOn("NOIZE_WATER_LAYERS")))
    func testWaterHissPerLayer() throws {
        let catalog = try CatalogLoader.loadBundled().catalog
        func f(_ v: Double, _ d: Int = 1) -> String { WaterHissMetrics.f(v, d) }
        let cases: [(String, [(String, Int)])] = [
            ("fountain", [("all", 31), ("bed", 1), ("splash", 2), ("bubbles", 4), ("jet", 8), ("plop", 16)]),
            ("lake_lapping", [("all", 0xFF), ("swash", 1), ("wash", 2), ("bed", 4), ("slap", 8), ("gurgle", 16), ("ripple", 32)]),
            ("after_rain", [("all", 31), ("drizzle", 1), ("sources", 2), ("stray", 4), ("far", 8), ("gutter", 16)]),
            ("aquarium", [("all", 31), ("hum", 1), ("fizz", 2), ("filter", 4), ("pops", 8), ("big", 16)]),
            ("underwater", [("all", 31), ("bed", 1), ("chains", 2)]),
        ]
        for (id, layers) in cases {
            guard let sound = catalog.sound(id) else { continue }
            let params = catalog.resolvedParams(for: sound).mapValues { Float($0) }
            for (name, mask) in layers {
                let config = GeneratorConfig(sampleRate: hissFs, seed: fnv1a64(id), variant: sound.variant, params: params)
                let generator: SoundGenerator
                switch id {
                case "fountain": let g = FountainEngine(config: config); g.debugLayers = mask; generator = g
                case "lake_lapping": let g = LakeEngine(config: config); g.debugLayers = mask; generator = g
                case "after_rain": let g = AfterRainEngine(config: config); g.debugLayers = mask; generator = g
                default: let g = UnderwaterEngine(config: config); g.debugLayers = mask; generator = g
                }
                let out = RenderHarness.render(generator, sampleRate: hissFs, seconds: 30, blockSize: 512)
                let mono = Array(zip(out.left, out.right).map { 0.5 * ($0 + $1) }.dropFirst(Int(2 * hissFs)))
                let mid = Double(SignalStats.bandEnergyFraction(mono, sampleRate: hissFs, lowHz: 200, highHz: 4000))
                let high = Double(SignalStats.bandEnergyFraction(mono, sampleRate: hissFs, lowHz: 4000, highHz: 16_000))
                let m = WaterHissMetrics.measure(left: out.left, right: out.right, sampleRate: hissFs)
                let total = m.rms
                print("water layer | \(id) | \(name) | RMS \(f(total)) | 0.2–4k \(f(total + 10 * log10(max(mid, 1e-12)))) | 4–16k \(f(total + 10 * log10(max(high, 1e-12)))) | tonal \(f(m.tonal, 2)) | spike \(f(m.spike)) |")
            }
        }
    }
}
