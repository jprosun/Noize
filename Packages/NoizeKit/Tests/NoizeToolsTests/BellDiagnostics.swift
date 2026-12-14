// Owner: wave 5 BELLS. Measurements behind the bell fixes (docs/progress/noize-w5-bells.md): what makes the
// singing bowl unpleasant (pitch spread between strikes, roughness, 2–5 kHz) and how wide/long the bells sound.
// Numbers only, no audio files. Runs only with NOIZE_BELL_DIAG=1:
//   NOIZE_BELL_DIAG=1 tools/swift-test.sh <name>-release -c release --filter NoizeToolsTests.BellDiagnostics
//   NOIZE_BELL_DIAG_STAGES=recordings,candidates,bowl,space,ring,density,stereo,repeat,roots,pitch,pitchlevel,bench   stages to run (default: all)
//   NOIZE_BELL_DIAG_DIR=<dir>          mp3 candidates for the `candidates` stage
//   NOIZE_BELL_DIAG_ALGORITHMIC=1      `space` stage: the algorithmic engines even where a recording is planned
import Foundation
import Testing
import NoizeCore
@testable import NoizeDSP
@testable import NoizeAudio

private let fs = 48_000.0
private let diagnosticsEnabled = ProcessInfo.processInfo.environment["NOIZE_BELL_DIAG"] == "1"

private func stageOn(_ name: String) -> Bool {
    guard diagnosticsEnabled else { return false }
    guard let stages = ProcessInfo.processInfo.environment["NOIZE_BELL_DIAG_STAGES"], !stages.isEmpty else { return true }
    return stages.split(separator: ",").contains { $0 == name }
}

/// Measures shared by the stages.
enum BellMeasure {
    struct Peak {
        let hz: Double
        let db: Double
    }

    /// Strongest local maxima of a dB spectrum (bin `k` = `k · binHz`) within [lowHz, highHz], at most `count`,
    /// at least `rangeDb` above the strongest one's level minus `rangeDb`, with parabolic interpolation.
    static func peaks(_ spectrum: [Float], binHz: Double, lowHz: Double, highHz: Double, rangeDb: Double, count: Int,
                      minSeparationBins: Int = 3) -> [Peak] {
        let k0 = max(2, Int(lowHz / binHz)), k1 = min(spectrum.count - 3, Int(highHz / binHz))
        guard k1 > k0 else { return [] }
        var top = -Double.infinity
        for k in k0...k1 { top = max(top, Double(spectrum[k])) }
        var candidates: [(k: Int, db: Double)] = []
        for k in k0...k1 {
            let v = spectrum[k]
            guard v >= spectrum[k - 1], v > spectrum[k + 1], v >= spectrum[k - 2], v > spectrum[k + 2] else { continue }
            if Double(v) >= top - rangeDb { candidates.append((k, Double(v))) }
        }
        candidates.sort { $0.db > $1.db }
        var chosen: [(k: Int, db: Double)] = []
        for candidate in candidates where !chosen.contains(where: { abs($0.k - candidate.k) < minSeparationBins }) {
            chosen.append(candidate)
            if chosen.count == count { break }
        }
        return chosen.map { c in
            let a = Double(spectrum[c.k - 1]), b = Double(spectrum[c.k]), g = Double(spectrum[c.k + 1])
            let denominator = a - 2 * b + g
            let offset = abs(denominator) > 1e-9 ? 0.5 * (a - g) / denominator : 0
            return Peak(hz: (Double(c.k) + offset) * binHz, db: b)
        }.sorted { $0.hz < $1.hz }
    }

    /// Sethares (1993) sensory dissonance of a set of partials, amplitudes normalised to the strongest = 1.
    static func roughness(_ peaks: [Peak]) -> Double {
        guard let strongest = peaks.map(\.db).max() else { return 0 }
        let amplitudes = peaks.map { pow(10, ($0.db - strongest) / 20) }
        var total = 0.0
        for i in 0..<peaks.count {
            for j in (i + 1)..<peaks.count {
                let f1 = min(peaks[i].hz, peaks[j].hz), f2 = max(peaks[i].hz, peaks[j].hz)
                let s = 0.24 / (0.0207 * f1 + 18.96)
                let x = s * (f2 - f1)
                total += min(amplitudes[i], amplitudes[j]) * (exp(-3.5 * x) - exp(-5.75 * x))
            }
        }
        return total
    }

    /// Roughness of 1 s windows (FFT 32768 of the mono mix), windows above −50 dBFS only: (mean, 90th percentile).
    static func roughnessOverTime(left: [Float], right: [Float], sampleRate: Double) -> (mean: Double, p90: Double) {
        let size = 32_768
        let analyzer = SpectrumAnalyzer(fftSize: size)
        let hop = Int(sampleRate)
        var values: [Double] = []
        var mono = [Float](repeating: 0, count: size)
        var start = 0
        while start + size <= left.count {
            var energy: Float = 0
            for i in 0..<size {
                mono[i] = 0.5 * (left[start + i] + right[start + i])
                energy += mono[i] * mono[i]
            }
            if 10 * log10(max(energy / Float(size), 1e-20)) > -50 {
                let spectrum = mono.withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
                let found = peaks(spectrum, binHz: sampleRate / Double(size), lowHz: 60, highHz: 8_000, rangeDb: 40, count: 24)
                values.append(roughness(found))
            }
            start += hop
        }
        guard !values.isEmpty else { return (0, 0) }
        let sorted = values.sorted()
        return (values.reduce(0, +) / Double(values.count), sorted[Int(Double(sorted.count - 1) * 0.9)])
    }

    /// Pearson correlation of left and right (1 = mono, 0 = fully decorrelated).
    static func channelCorrelation(_ left: ArraySlice<Float>, _ right: ArraySlice<Float>) -> Double {
        var lr = 0.0, ll = 0.0, rr = 0.0
        for (l, r) in zip(left, right) {
            lr += Double(l) * Double(r)
            ll += Double(l) * Double(l)
            rr += Double(r) * Double(r)
        }
        return ll > 0 && rr > 0 ? lr / (ll * rr).squareRoot() : 1
    }

    /// Side over mid energy in dB (−∞ = mono; 0 = as much side as mid).
    static func sideOverMidDb(_ left: ArraySlice<Float>, _ right: ArraySlice<Float>) -> Double {
        var mid = 0.0, side = 0.0
        for (l, r) in zip(left, right) {
            let m = 0.5 * (Double(l) + Double(r)), s = 0.5 * (Double(l) - Double(r))
            mid += m * m
            side += s * s
        }
        return 10 * log10(max(side, 1e-30) / max(mid, 1e-30))
    }

    static func rmsDb(_ left: ArraySlice<Float>, _ right: ArraySlice<Float>) -> Double {
        var sum = 0.0
        for (l, r) in zip(left, right) { sum += 0.5 * (Double(l) * Double(l) + Double(r) * Double(r)) }
        return 10 * log10(max(sum / Double(max(left.count, 1)), 1e-30))
    }

    static func peakDb(_ left: [Float], _ right: [Float]) -> Double {
        20 * log10(Double(max(SignalStats.peak(left), SignalStats.peak(right), 1e-12)))
    }

    static func mono(_ left: [Float], _ right: [Float]) -> [Float] {
        zip(left, right).map { 0.5 * ($0 + $1) }
    }

    static func f(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }
}

/// Builds recorded and algorithmic sounds the way `NoizeAudioEngine` does, from a (possibly edited) manifest.
struct BellRig {
    let catalog: Catalog
    let manifest: RecordingManifest

    init() throws {
        catalog = try CatalogLoader.loadBundled().catalog
        manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
    }

    func recorded(_ id: String, manifest edited: RecordingManifest? = nil, overrides: [String: Double] = [:],
                  slot: Int = 0) throws -> RecordingGenerator {
        let library = RecordingLibrary(manifest: edited ?? manifest, directory: RecordingPaths.directory)
        guard let plan = library.plan(for: id) else { throw CocoaError(.fileReadCorruptFile) }
        guard let sound = catalog.sound(id), let kind = EngineKind(rawValue: sound.engine) else { throw CocoaError(.featureUnsupported) }
        return NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant,
                                                      resolved: catalog.resolvedParams(for: sound, overrides: overrides),
                                                      seed: LayerSeed.make(soundID: id, slot: slot), sampleRate: fs, logStreams: true)
    }

    func algorithmic(_ id: String, overrides: [String: Double] = [:], slot: Int = 0) throws -> SoundGenerator {
        guard let sound = catalog.sound(id), let kind = EngineKind(rawValue: sound.engine) else { throw CocoaError(.featureUnsupported) }
        let params = catalog.resolvedParams(for: sound, overrides: overrides).mapValues { Float($0) }
        return GeneratorFactory.make(kind, config: GeneratorConfig(sampleRate: fs, seed: LayerSeed.make(soundID: id, slot: slot),
                                                                    variant: sound.variant, params: params))
    }

    /// Renders any generator in 512-frame blocks; a recorded one is prefilled and fed every 100 ms like the engine.
    func render(_ generator: SoundGenerator, seconds: Double) -> (left: [Float], right: [Float]) {
        let recorded = generator as? RecordingGenerator
        recorded?.prefill()
        let total = Int(seconds * fs)
        var left = [Float](repeating: 0, count: total)
        var right = [Float](repeating: 0, count: total)
        var done = 0, since = 0
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                while done < total {
                    let n = min(512, total - done)
                    generator.render(left: lb + done, right: rb + done, frameCount: n)
                    done += n
                    since += n
                    if since >= Int(0.1 * fs) {
                        recorded?.feed(boosted: false)
                        since = 0
                    }
                }
            }
        }
        return (left, right)
    }
}

extension BellRig {
    /// Mono mix decimated by `factor` (boxcar) for long renders; a recorded generator is prefilled and fed every 100 ms.
    func renderDecimatedMono(_ generator: SoundGenerator, seconds: Double, factor: Int) -> [Float] {
        let recorded = generator as? RecordingGenerator
        recorded?.prefill()
        let block = factor * max(1, 512 / factor)
        let total = Int(seconds * fs) / block * block
        var result: [Float] = []
        result.reserveCapacity(total / factor)
        var left = [Float](repeating: 0, count: block), right = [Float](repeating: 0, count: block)
        var done = 0, since = 0
        while done < total {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    generator.render(left: l.baseAddress!, right: r.baseAddress!, frameCount: block)
                }
            }
            var index = 0
            while index < block {
                var sum: Float = 0
                for k in index..<(index + factor) { sum += left[k] + right[k] }
                result.append(sum / Float(2 * factor))
                index += factor
            }
            done += block
            since += block
            if since >= Int(0.1 * fs) {
                recorded?.feed(boosted: false)
                since = 0
            }
        }
        return result
    }
}

@Suite(.serialized) struct BellDiagnostics {
    /// The bell recordings on their own: decay, partials, band balance, noise (rubbing/scraping) and stereo.
    @Test(.enabled(if: stageOn("recordings")))
    func testDiagnoseBellRecordings() throws {
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
        let ids = manifest.recordings.keys.filter { $0.hasPrefix("bowl") || $0.hasPrefix("bell") || $0 == "chimes" }.sorted()
        for id in ids {
            guard let spec = manifest.recordings[id] else { continue }
            let audio = try RecordingAudio.load(RecordingPaths.directory.appendingPathComponent(spec.file))
            print("diag rec \(id): rootHz \(spec.rootHz ?? 0), gainDb \(spec.gainDb)")
            Self.analyze(id, audio, start: spec.trim?.first ?? 0, end: spec.trim?.last ?? audio.duration)
        }
    }

    /// Candidate recordings (downloaded, outside the repo): every .mp3 in NOIZE_BELL_DIAG_DIR, whole file.
    @Test(.enabled(if: stageOn("candidates")))
    func testDiagnoseCandidateRecordings() throws {
        guard let path = ProcessInfo.processInfo.environment["NOIZE_BELL_DIAG_DIR"] else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "mp3" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            let audio = try RecordingAudio.load(file)
            Self.analyze(file.deletingPathExtension().lastPathComponent, audio, start: 0, end: audio.duration)
        }
    }

    private static func analyze(_ id: String, _ audio: RecordingAudio, start: Double, end: Double) {
            let rate = audio.sampleRate
            let peakDb = 20 * log10(Double(max(audio.peak(from: start, to: end), 1e-9)))
            print("diag rec \(id): \(BellMeasure.f(audio.duration)) s, \(audio.channels.count) ch, \(Int(rate)) Hz, trim \(BellMeasure.f(start, 2))–\(BellMeasure.f(end, 2)), peak \(BellMeasure.f(peakDb)) dBFS")
            let mono = audio.mono(from: start, to: end)
            // Level envelope: 0.5 s windows every 2 s, and the attack in 5 ms windows.
            var envelope: [String] = []
            var t = 0.0
            while t + 0.5 <= end - start {
                let a = Int(t * rate), b = Int((t + 0.5) * rate)
                envelope.append(BellMeasure.f(Double(SignalStats.rmsDb(Array(mono[a..<b]))), 0))
                t += 2
            }
            print("diag rec \(id) envelope (dB every 2 s): \(envelope.joined(separator: " "))")
            let attack = SignalStats.envelopeDb(Array(mono.prefix(Int(rate))), sampleRate: rate, windowMs: 5)
            let peakIndex = attack.indices.max(by: { attack[$0] < attack[$1] }) ?? 0
            print("diag rec \(id) attack: peak window at \(peakIndex * 5) ms, first 50 ms \(attack.prefix(10).map { BellMeasure.f(Double($0), 0) }.joined(separator: " ")) dB")
            // Partials over 0.3–8 s.
            let body = Array(mono[min(Int(0.3 * rate), mono.count)..<min(Int(8 * rate), mono.count)])
            let size = 32_768
            let spectrum = SpectrumAnalyzer.averageMagnitudesDb(body, sampleRate: rate, fftSize: size)
            let found = BellMeasure.peaks(spectrum, binHz: rate / Double(size), lowHz: 60, highHz: 12_000, rangeDb: 45, count: 14)
            let strongest = found.map(\.db).max() ?? 0
            let first = found.first?.hz ?? 1
            print("diag rec \(id) partials (Hz, dB re strongest, ratio to lowest): " + found.map {
                "\(BellMeasure.f($0.hz, 1)) \(BellMeasure.f($0.db - strongest, 0)) ×\(BellMeasure.f($0.hz / first, 3))"
            }.joined(separator: " | "))
            // What is left in the last 8 s (bowl partials or room noise).
            if end - start > 20 {
                let tail = Array(mono[Int((end - start - 9) * rate)..<Int((end - start - 1) * rate)])
                let tailSpectrum = SpectrumAnalyzer.averageMagnitudesDb(tail, sampleRate: rate, fftSize: size)
                let tailPeaks = BellMeasure.peaks(tailSpectrum, binHz: rate / Double(size), lowHz: 20, highHz: 12_000, rangeDb: 30, count: 8)
                let octaves = SpectrumAnalyzer.octaveBandLevelsDb(tail, sampleRate: rate).map { BellMeasure.f(Double($0), 0) }
                print("diag rec \(id) last 8 s: RMS \(BellMeasure.f(Double(SignalStats.rmsDb(tail)))) dB, peaks " + tailPeaks.map { "\(BellMeasure.f($0.hz, 1)) \(BellMeasure.f($0.db, 0))" }.joined(separator: " | ") + ", octave bands 31.5 Hz…16 kHz: \(octaves.joined(separator: " "))")
            }
            // Band balance: strike (0–2 s) and ring (2–15 s).
            for (label, a, b) in [("0–2 s", 0.0, 2.0), ("2–15 s", 2.0, 15.0)] {
                let part = Array(mono[min(Int(a * rate), mono.count)..<min(Int(b * rate), mono.count)])
                guard part.count > 8192 else { continue }
                let bands = [(20.0, 500.0), (500, 2_000), (2_000, 5_000), (5_000, 20_000)].map {
                    BellMeasure.f(Double(SignalStats.bandEnergyFraction(part, sampleRate: rate, lowHz: Float($0.0), highHz: Float($0.1))) * 100, 1)
                }
                print("diag rec \(id) bands \(label) (% <500 | 0.5–2k | 2–5k | >5k): \(bands.joined(separator: " | ")) centroid \(BellMeasure.f(Double(SpectrumAnalyzer.centroidHz(part, sampleRate: rate)), 0)) Hz")
            }
            // Noise between partials in 2–8 kHz: median bin level against the band's strongest peak, per 2 s.
            var noise: [String] = []
            let analyzer = SpectrumAnalyzer(fftSize: 8192)
            var u = 0.0
            while u + 0.2 <= min(end - start, 20) {
                let a = Int(u * rate)
                guard a + 8192 <= mono.count else { break }
                let s = Array(mono[a..<(a + 8192)]).withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
                let lo = Int(2_000 / (rate / 8192)), hi = Int(8_000 / (rate / 8192))
                let band = Array(s[lo...hi]).sorted()
                let median = Double(band[band.count / 2]), top = Double(band.last ?? 0)
                noise.append("\(BellMeasure.f(median, 0))/\(BellMeasure.f(top - median, 0))")
                u += 2
            }
            print("diag rec \(id) 2–8 kHz median dB / peak-over-median every 2 s: \(noise.joined(separator: " "))")
            if audio.channels.count > 1 {
                let a = audio.frame(start), b = audio.frame(min(end, start + 10))
                print("diag rec \(id) L/R correlation first 10 s: \(BellMeasure.f(BellMeasure.channelCorrelation(audio.channels[0][a..<b], audio.channels[1][a..<b]), 3))")
            }
    }

    /// singing_bowl through the real recording engine: pitch of every strike, roughness, band balance, level.
    @Test(.enabled(if: stageOn("bowl")))
    func testDiagnoseSingingBowl() throws {
        let rig = try BellRig()
        guard let bowl = rig.manifest.sounds["singing_bowl"], let events = bowl.events else { return }
        func edited(spread: Double?, recs: [String]? = nil) -> RecordingManifest {
            var m = rig.manifest
            for rec in events.recs { m.recordings[rec]?.speedSpread = spread }
            if let recs { m.sounds["singing_bowl"]?.events?.recs = recs }
            return m
        }
        var variants: [(String, RecordingManifest)] = [("as shipped", rig.manifest), ("spread 3 %", edited(spread: 0.03)),
                                                       ("spread 0.2 %", edited(spread: 0.002)), ("spread 0", edited(spread: 0))]
        for rec in events.recs { variants.append(("only \(rec), 0.2 %", edited(spread: 0.002, recs: [rec]))) }
        let seconds = 180.0
        for (label, manifest) in variants {
            let generator = try rig.recorded("singing_bowl", manifest: manifest)
            let out = rig.render(generator, seconds: seconds)
            let details = generator.events?.eventDetails ?? []
            let cents = details.map { 1200 * log2($0.speed) }
            let spreadCents = (cents.max() ?? 0) - (cents.min() ?? 0)
            let rough = BellMeasure.roughnessOverTime(left: out.left, right: out.right, sampleRate: fs)
            let mono = BellMeasure.mono(out.left, out.right)
            let band = Double(SignalStats.bandEnergyFraction(mono, sampleRate: fs, lowHz: 2_000, highHz: 5_000)) * 100
            let gated = Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs))
            let hot = Double(zip(out.left, out.right).filter { abs($0) > 0.7 || abs($1) > 0.7 }.count) / Double(out.left.count) * 100
            print("diag bowl [\(label)]: hot (> 0.7) \(BellMeasure.f(hot, 3)) %, \(details.count) strikes, speed spread \(BellMeasure.f(spreadCents, 0)) cents (max |dev| \(BellMeasure.f(cents.map(abs).max() ?? 0, 0))), roughness mean \(BellMeasure.f(rough.mean, 3)) p90 \(BellMeasure.f(rough.p90, 3)), 2–5 kHz \(BellMeasure.f(band, 1)) %, centroid \(BellMeasure.f(Double(SpectrumAnalyzer.centroidHz(mono, sampleRate: fs)), 0)) Hz, gated RMS \(BellMeasure.f(gated)) dBFS, peak \(BellMeasure.f(BellMeasure.peakDb(out.left, out.right))) dBFS, L/R corr \(BellMeasure.f(BellMeasure.channelCorrelation(out.left[...], out.right[...]), 2))")
        }
        // The two recordings at the shipped rate: where their partials land against each other.
        let generator = try rig.recorded("singing_bowl")
        print("diag bowl rate at default rootHz: \(BellMeasure.f(generator.controls.rate, 3)), events/min \(BellMeasure.f(generator.controls.eventsPerMinute, 2))")
    }

    /// Width and tail of every bell: recorded or algorithmic as shipped, and BellVoice.
    @Test(.enabled(if: stageOn("space")))
    func testDiagnoseBellSpace() throws {
        let rig = try BellRig()
        let ids = ["singing_bowl", "temple_bell", "gong", "wind_chimes", "bamboo_chimes"]
        let algorithmicOnly = ProcessInfo.processInfo.environment["NOIZE_BELL_DIAG_ALGORITHMIC"] == "1"
        for id in ids {
            let generator: SoundGenerator = rig.manifest.sounds[id] != nil && !algorithmicOnly ? try rig.recorded(id) : try rig.algorithmic(id)
            let seconds = 120.0
            let out = rig.render(generator, seconds: seconds)
            let gated = Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs))
            let mono = BellMeasure.mono(out.left, out.right)
            let band = Double(SignalStats.bandEnergyFraction(mono, sampleRate: fs, lowHz: 2_000, highHz: 5_000)) * 100
            print("diag space \(id) (\(generator is RecordingGenerator ? "recorded" : "algorithmic")): gated RMS \(BellMeasure.f(gated)) dBFS, RMS \(BellMeasure.f(BellMeasure.rmsDb(out.left[Int(2 * fs)...], out.right[Int(2 * fs)...]))) dBFS, peak \(BellMeasure.f(BellMeasure.peakDb(out.left, out.right))) dBFS, L/R corr \(BellMeasure.f(BellMeasure.channelCorrelation(out.left[...], out.right[...]), 2)), side/mid \(BellMeasure.f(BellMeasure.sideOverMidDb(out.left[...], out.right[...]))) dB, 2–5 kHz \(BellMeasure.f(band, 1)) %")
        }
        for (kind, name) in ["singing_bowl", "temple_bell", "gong", "chime"].enumerated() {
            let voice = BellVoice(sampleRate: fs)
            voice.strike(kind: Int32(kind), velocity: 1)
            let total = Int(12 * fs)
            var left = [Float](repeating: 0, count: total), right = [Float](repeating: 0, count: total)
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    var offset = 0
                    while offset < total {
                        let n = min(512, total - offset)
                        voice.render(addingTo: l.baseAddress! + offset, right: r.baseAddress! + offset, frameCount: n)
                        offset += n
                    }
                }
            }
            let early = BellMeasure.rmsDb(left[0..<Int(2 * fs)], right[0..<Int(2 * fs)])
            let late = BellMeasure.rmsDb(left[Int(8 * fs)..<Int(10 * fs)], right[Int(8 * fs)..<Int(10 * fs)])
            print("diag voice \(name): peak \(BellMeasure.f(BellMeasure.peakDb(left, right))) dBFS, RMS 0–2 s \(BellMeasure.f(early)) dBFS, 8–10 s \(BellMeasure.f(late)), L/R corr \(BellMeasure.f(BellMeasure.channelCorrelation(left[...], right[...]), 2)), side/mid \(BellMeasure.f(BellMeasure.sideOverMidDb(left[...], right[...]))) dB")
        }
    }

    /// The §6 repeat metric (10 min, 20 s windows, any lag, 4 kHz) on bells: recorded vs algorithmic (which never
    /// repeats a sample), the old ±3 % speed spread, and which window pairs score high (adjacent or not).
    @Test(.enabled(if: stageOn("repeat")))
    func testDiagnoseBellRepeatMetric() throws {
        let rig = try BellRig()
        var w4 = rig.manifest
        for (id, var spec) in w4.recordings where id.hasPrefix("bell-bowl") {
            spec.speedSpread = 0.03
            w4.recordings[id] = spec
        }
        let variants: [(String, () throws -> SoundGenerator)] = [
            ("singing_bowl recorded (shipped)", { try rig.recorded("singing_bowl") }),
            ("singing_bowl recorded, speed ±3 %", { try rig.recorded("singing_bowl", manifest: w4) }),
            ("singing_bowl algorithmic", { try rig.algorithmic("singing_bowl") }),
            ("temple_bell algorithmic", { try rig.algorithmic("temple_bell") }),
            ("gong algorithmic", { try rig.algorithmic("gong") }),
            ("wind_chimes recorded", { try rig.recorded("wind_chimes") }),
        ]
        let factor = 12
        let windowFrames = Int(20 * fs) / factor
        for (name, make) in variants {
            let mono = rig.renderDecimatedMono(try make(), seconds: 600, factor: factor)
            let windows = stride(from: 0, to: mono.count - windowFrames + 1, by: windowFrames).map { Array(mono[$0..<($0 + windowFrames)]) }
            var worst: Float = 0, worstAdjacent: Float = 0, worstApart: Float = 0
            var apartOver = 0, apartPairs = 0
            for i in 0..<windows.count {
                for j in (i + 1)..<windows.count {
                    let r = SignalStats.maxNormalizedCrossCorrelation(windows[i], windows[j], maxLag: windowFrames)
                    worst = max(worst, r)
                    if j == i + 1 {
                        worstAdjacent = max(worstAdjacent, r)
                    } else {
                        worstApart = max(worstApart, r)
                        apartPairs += 1
                        if r >= 0.9 { apartOver += 1 }
                    }
                }
            }
            print("diag repeat \(name): worst \(BellMeasure.f(Double(worst), 3)), adjacent \(BellMeasure.f(Double(worstAdjacent), 3)), "
                  + "apart \(BellMeasure.f(Double(worstApart), 3)) (\(apartOver)/\(apartPairs) apart pairs ≥ 0.9)")
        }
    }

    /// Wave 6: how long one strike really rings at the catalog defaults (hall included): time from the strike until the
    /// 100 ms RMS envelope last stays above peak − 20/30/40/50 dB, and the envelope every 5 s (NOIZE_BELL_DIAG_STAGES=ring).
    /// NOIZE_BELL_RING_ROOTS=110,165,220 overrides `rootHz` of the bowl (recorded) and of every bell (algorithmic).
    @Test(.enabled(if: stageOn("ring")))
    func testDiagnoseRingTimes() throws {
        let rig = try BellRig()
        let seconds = 90.0                  // shorter than 0.8 × the longest interval used below (120 s), so no second strike
        let window = Int(0.1 * fs)
        func profile(_ label: String, _ out: (left: [Float], right: [Float]), strikeAt: Double?) {
            let count = min(out.left.count, out.right.count) / window
            var power = [Double](repeating: 0, count: count)
            for w in 0..<count {
                let l = out.left[(w * window)..<((w + 1) * window)], r = out.right[(w * window)..<((w + 1) * window)]
                power[w] = pow(10, BellMeasure.rmsDb(l, r) / 10)
            }
            // 1 s sliding mean of the 100 ms powers (the bowl's partials beat by several dB, which makes a 100 ms envelope jump);
            // the reference "peak" is the best 0.5 s.
            func mean(_ from: Int, _ length: Int) -> Double {
                let end = min(count, from + length)
                guard end > from else { return 0 }
                return power[from..<end].reduce(0, +) / Double(end - from)
            }
            var smooth = [Double](repeating: -150, count: count)
            for w in 0..<count { smooth[w] = 10 * log10(max(mean(max(0, w - 5), 10), 1e-30)) }
            var top = -Double.infinity, peakIndex = 0
            for w in 0..<count { let v = 10 * log10(max(mean(w, 5), 1e-30)); if v > top { top = v; peakIndex = w } }
            func ring(_ down: Double) -> Double {
                var last = peakIndex
                for w in peakIndex..<count where smooth[w] >= top - down { last = w }
                return Double(last - peakIndex) * 0.1
            }
            func first(_ down: Double) -> Double {
                for w in peakIndex..<count where smooth[w] < top - down { return Double(w - peakIndex) * 0.1 }
                return Double(count - peakIndex) * 0.1
            }
            let floorDb = BellMeasure.rmsDb(out.left[Int((seconds - 10) * fs)...], out.right[Int((seconds - 10) * fs)...])
            var curve = ""
            for t in stride(from: 0, through: 60, by: 5) where peakIndex + t * 10 < count { curve += " \(Int(smooth[peakIndex + t * 10] - top))" }
            print("diag ring \(label): strike \(strikeAt.map { BellMeasure.f($0) } ?? "?") s, best 0.5 s at \(BellMeasure.f(Double(peakIndex) * 0.1)) s (\(BellMeasure.f(top)) dB), time to −20/−30/−40/−50 dB: first \(BellMeasure.f(first(20)))/\(BellMeasure.f(first(30)))/\(BellMeasure.f(first(40)))/\(BellMeasure.f(first(50))) s, last \(BellMeasure.f(ring(20)))/\(BellMeasure.f(ring(30)))/\(BellMeasure.f(ring(40)))/\(BellMeasure.f(ring(50))) s, last 10 s \(BellMeasure.f(floorDb - top)) dB; curve every 5 s:\(curve)")
        }
        let roots = (ProcessInfo.processInfo.environment["NOIZE_BELL_RING_ROOTS"] ?? "").split(separator: ",").compactMap { Double($0) }
        // Recorded bowl, one recording at a time (even spacing and the slowest rate so no second strike lands in the window).
        guard let bowl = rig.manifest.sounds["singing_bowl"], let events = bowl.events else { return }
        for root in roots.isEmpty ? [nil] : roots.map({ Optional($0) }) {
            for rec in events.recs {
                var manifest = rig.manifest
                manifest.sounds["singing_bowl"]?.events?.recs = [rec]
                manifest.sounds["singing_bowl"]?.events?.regularity = 1
                var overrides: [String: Double] = ["interval": 120]
                if let root { overrides["rootHz"] = root }
                let generator = try rig.recorded("singing_bowl", manifest: manifest, overrides: overrides)
                let out = rig.render(generator, seconds: seconds)
                let first = generator.events?.eventLog?.first.map { Double($0) / (generator.events?.sampleRate ?? fs) / generator.controls.rate }
                profile("singing_bowl recorded \(rec) rootHz \(root.map { BellMeasure.f($0, 0) } ?? "default")", out, strikeAt: first)
            }
        }
        for id in ["singing_bowl", "temple_bell", "gong"] {
            for root in roots.isEmpty ? [nil] : roots.map({ Optional($0) }) {
                var overrides: [String: Double] = ["interval": 120]
                if let root { overrides["rootHz"] = root }
                let generator = try rig.algorithmic(id, overrides: overrides)
                let out = rig.render(generator, seconds: seconds)
                let first = (generator as? BellEngine)?.debugEvents().first.map { Double($0.sample) / fs }
                profile("\(id) algorithmic rootHz \(root.map { BellMeasure.f($0, 0) } ?? "default")", out, strikeAt: first)
            }
        }
    }

    /// Wave 6: what a listener gets from a bell left running (NOIZE_BELL_DIAG_STAGES=density). Per case: strikes per minute,
    /// how far below the new strike the previous tail still is when each strike lands (mean, loudest 10 %), the share of
    /// 1 s windows that are "dead air" (more than 40 dB under the typical strike) and the levels (gated RMS, active RMS,
    /// whole-run RMS, peak). Cases: NOIZE_BELL_CASES="singing_bowl:22:0.7,temple_bell:21,gong:16"
    /// (id:interval[:regularity of the recorded bowl][:rootHz][:eventGainDb of the recorded bowl]; an empty field keeps the shipped value, e.g. \"singing_bowl:16:0.85::4.2\"), `a` before the id = the algorithmic engine, e.g. "a:singing_bowl:22".
    /// NOIZE_BELL_SECONDS (default 600) and NOIZE_BELL_SEEDS (default 3) set the render length and the number of slots.
    @Test(.enabled(if: stageOn("density")))
    func testDiagnoseBellDensity() throws {
        let rig = try BellRig()
        let environment = ProcessInfo.processInfo.environment
        let seconds = Double(environment["NOIZE_BELL_SECONDS"] ?? "") ?? 600
        let seeds = Int(environment["NOIZE_BELL_SEEDS"] ?? "") ?? 3
        let spec = environment["NOIZE_BELL_CASES"] ?? "singing_bowl,temple_bell,gong"
        for item in spec.split(separator: ",") {
            var parts = item.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            let algorithmicOnly = parts.first == "a"
            if algorithmicOnly { parts.removeFirst() }
            guard let id = parts.first else { continue }
            let interval = parts.count > 1 ? Double(parts[1]) : nil
            let regularity = parts.count > 2 ? Double(parts[2]) : nil
            let root = parts.count > 3 ? Double(parts[3]) : nil
            let eventGainDb = parts.count > 4 ? Double(parts[4]) : nil
            var manifest = rig.manifest
            if let regularity { manifest.sounds[id]?.events?.regularity = regularity }
            if let eventGainDb, let index = manifest.sounds[id]?.controls.firstIndex(where: { $0.control == .eventGainDb }) {
                manifest.sounds[id]?.controls[index].value = eventGainDb
            }
            var overrides: [String: Double] = [:]
            if let interval { overrides["interval"] = interval }
            if let root { overrides["rootHz"] = root }
            let recorded = rig.manifest.sounds[id] != nil && !algorithmicOnly
            var rows: [String] = []
            var meanTail: [Double] = [], loudTail: [Double] = [], dead: [Double] = [], gated: [Double] = [], active: [Double] = []
            var full: [Double] = [], peaks: [Double] = [], rates: [Double] = [], gaps: [Double] = []
            var worst: [(tail: Double, time: Double, gap: Double, peak: Double)] = []
            for slot in 0..<seeds {
                let generator: SoundGenerator = recorded ? try rig.recorded(id, manifest: manifest, overrides: overrides, slot: slot)
                                                         : try rig.algorithmic(id, overrides: overrides, slot: slot)
                let out = rig.render(generator, seconds: seconds)
                var strikes: [Double] = []
                if let g = generator as? RecordingGenerator {
                    let rate = g.controls.rate
                    strikes = (g.events?.eventLog ?? []).map { Double($0) / (g.events?.sampleRate ?? fs) / rate }
                } else if let g = generator as? BellEngine {
                    strikes = g.debugEvents().map { Double($0.sample) / fs }
                }
                let window = Int(fs)
                let count = min(out.left.count, out.right.count) / window
                var level = [Double](repeating: 0, count: count)
                for w in 0..<count {
                    level[w] = BellMeasure.rmsDb(out.left[(w * window)..<((w + 1) * window)], out.right[(w * window)..<((w + 1) * window)])
                }
                func best(_ t: Double, _ length: Double) -> Double {   // loudest 0.5 s window starting within `length` after t
                    var top = -150.0
                    var start = t
                    while start < t + length {
                        let a = Int(start * fs), b = min(a + Int(0.5 * fs), out.left.count)
                        if b > a { top = max(top, BellMeasure.rmsDb(out.left[a..<b], out.right[a..<b])) }
                        start += 0.25
                    }
                    return top
                }
                let usable = strikes.filter { $0 > 5 && $0 < seconds - 12 }
                var tails: [Double] = [], strikePeaks: [Double] = []
                for t in usable {
                    let a = Int((t - 1.2) * fs), b = Int((t - 0.2) * fs)
                    guard a >= 0 else { continue }
                    let before = BellMeasure.rmsDb(out.left[a..<b], out.right[a..<b])
                    let peak = best(t, 1)
                    strikePeaks.append(peak)
                    tails.append(before - peak)
                    worst.append((tail: before - peak, time: t, gap: t - (strikes.last { $0 < t - 0.01 } ?? 0), peak: peak))
                }
                let typical = strikePeaks.sorted()[strikePeaks.count / 2]
                dead.append(Double(level.filter { $0 < typical - 40 }.count) / Double(count) * 100)
                meanTail.append(tails.reduce(0, +) / Double(max(tails.count, 1)))
                loudTail.append(tails.sorted().last.map { _ in tails.sorted()[min(tails.count - 1, Int(Double(tails.count) * 0.9))] } ?? 0)
                gated.append(Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs)))
                var sum = 0.0, n = 0
                let win = Int(0.4 * fs)
                var start = 0
                while start + win <= out.left.count {
                    let p = pow(10, BellMeasure.rmsDb(out.left[start..<(start + win)], out.right[start..<(start + win)]) / 10)
                    if p > 1e-5 { sum += p; n += 1 }
                    start += win
                }
                active.append(n > 0 ? 10 * log10(sum / Double(n)) : -150)
                full.append(BellMeasure.rmsDb(out.left[Int(2 * fs)...], out.right[Int(2 * fs)...]))
                peaks.append(BellMeasure.peakDb(out.left, out.right))
                rates.append(Double(strikes.count) / seconds * 60)
                gaps.append(contentsOf: zip(strikes.dropFirst(), strikes).map { $0 - $1 })
                rows.append("")
            }
            let loudest = worst.sorted { $0.tail > $1.tail }.prefix(3).map { "t \(BellMeasure.f($0.time)) s gap \(BellMeasure.f($0.gap)) s tail \(BellMeasure.f($0.tail)) dB strike \(BellMeasure.f($0.peak)) dB" }
            print("diag density worst tails \(item): \(loudest.joined(separator: "; "))")
            func avg(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(v.count, 1)) }
            let sortedGaps = gaps.sorted()
            func pct(_ p: Double) -> Double { sortedGaps.isEmpty ? 0 : sortedGaps[min(sortedGaps.count - 1, Int(Double(sortedGaps.count) * p))] }
            print("diag density \(recorded ? "recorded" : "algorithmic") \(item): \(BellMeasure.f(avg(rates), 2)) strikes/min, gaps min \(BellMeasure.f(sortedGaps.first ?? 0)) p10 \(BellMeasure.f(pct(0.1))) median \(BellMeasure.f(pct(0.5))) p90 \(BellMeasure.f(pct(0.9))) max \(BellMeasure.f(sortedGaps.last ?? 0)) s, previous tail at a strike: mean \(BellMeasure.f(avg(meanTail))) dB, loudest 10 % \(BellMeasure.f(avg(loudTail))) dB below the new strike, dead air \(BellMeasure.f(avg(dead))) %, gated RMS \(BellMeasure.f(avg(gated))) (\(gated.map { BellMeasure.f($0) }.joined(separator: " "))) active RMS \(BellMeasure.f(avg(active))) whole RMS \(BellMeasure.f(avg(full))) peak max \(BellMeasure.f(peaks.max() ?? 0)) dBFS")
        }
    }

    /// Stereo of the recorded bowl through each stage: width and the `space` hall (NOIZE_BELL_DIAG_STAGES=stereo).
    @Test(.enabled(if: stageOn("stereo")))
    func testDiagnoseBowlStereoStages() throws {
        let rig = try BellRig()
        for (width, space) in [(1.0, 0.0), (0.6, 0.0), (0.3, 0.0), (0.0, 0.0), (1.0, 1.0), (0.6, 0.45), (0.4, 0.45), (0.0, 1.0)] {
            var m = rig.manifest
            var controls = (m.sounds["singing_bowl"]?.controls ?? []).filter { $0.control != .width && $0.control != .space }
            controls.append(ControlSpec(control: .width, value: width, map: nil))
            controls.append(ControlSpec(control: .space, value: space, map: nil))
            m.sounds["singing_bowl"]?.controls = controls
            let out = rig.render(try rig.recorded("singing_bowl", manifest: m), seconds: 120)
            print("diag stereo width \(width) space \(space): L/R corr \(BellMeasure.f(BellMeasure.channelCorrelation(out.left[...], out.right[...]), 2)), side/mid \(BellMeasure.f(BellMeasure.sideOverMidDb(out.left[...], out.right[...]))) dB, gated RMS \(BellMeasure.f(Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs)))) dBFS")
        }
    }

    /// Level against pitch: with a static hall a bowl's main partial can sit on a mode peak or notch (NOIZE_BELL_DIAG_STAGES=roots).
    @Test(.enabled(if: stageOn("roots")))
    func testDiagnoseLevelAcrossRootHz() throws {
        let rig = try BellRig()
        for (id, recorded, dry) in [("singing_bowl", false, true), ("singing_bowl", false, false), ("singing_bowl", true, false),
                                    ("temple_bell", false, true), ("temple_bell", false, false), ("gong", false, true), ("gong", false, false)] {
            var levels: [Double] = []
            for root in [60.0, 82, 110, 150, 180, 200, 220, 240, 260, 300, 350, 400] {
                let generator = recorded ? try rig.recorded(id, overrides: ["rootHz": root, "interval": 12])
                                         : try rig.algorithmic(id, overrides: ["rootHz": root, "interval": 12])
                if dry { (generator as? BellEngine)?.debugSetHallMix(0) }
                let out = rig.render(generator, seconds: 90)
                levels.append(Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs)))
            }
            print("diag roots \(id) \(recorded ? "recorded" : "algorithmic")\(dry ? " dry" : "") gated RMS (60…400 Hz): "
                  + levels.map { BellMeasure.f($0) }.joined(separator: " ") + " | range \(BellMeasure.f((levels.max() ?? 0) - (levels.min() ?? 0)))")
        }
    }

    /// Pitch and brightness of singing_bowl across rootHz (NOIZE_BELL_DIAG_STAGES=pitch): the lowest strong partial
    /// (fundamental), the strongest partial, energy in 2–5 kHz and above 1 kHz, centroid, level. Averaged power
    /// spectrum (FFT 32768, 1 s hop, windows above −50 dBFS) of 3 minutes at the default interval.
    @Test(.enabled(if: stageOn("pitch")))
    func testDiagnoseBowlPitchAcrossRootHz() throws {
        let rig = try BellRig()
        let size = 32_768
        let analyzer = SpectrumAnalyzer(fftSize: size)
        let binHz = fs / Double(size)
        for recorded in [true, false] {
            for root in [130.0, 150, 165, 182, 200, 220] {
                let generator: SoundGenerator = recorded ? try rig.recorded("singing_bowl", overrides: ["rootHz": root])
                                                         : try rig.algorithmic("singing_bowl", overrides: ["rootHz": root])
                let out = rig.render(generator, seconds: 180)
                let mono = BellMeasure.mono(out.left, out.right)
                var power = [Double](repeating: 0, count: size / 2), windows = 0
                var start = 0
                while start + size <= mono.count {
                    let slice = Array(mono[start..<(start + size)])
                    let energy = slice.reduce(Float(0)) { $0 + $1 * $1 } / Float(size)
                    if 10 * log10(max(energy, 1e-20)) > -50 {
                        let db = slice.withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
                        for k in 0..<min(db.count, power.count) { power[k] += pow(10, Double(db[k]) / 10) }
                        windows += 1
                    }
                    start += Int(fs)
                }
                let spectrum = power.map { Float(10 * log10(max($0 / Double(max(windows, 1)), 1e-30))) }
                let found = BellMeasure.peaks(spectrum, binHz: binHz, lowHz: 60, highHz: 8_000, rangeDb: 30, count: 12)
                let strongest = found.max { $0.db < $1.db }
                let fundamental = found.first
                let band = Double(SignalStats.bandEnergyFraction(mono, sampleRate: fs, lowHz: 2_000, highHz: 5_000)) * 100
                let above1k = Double(SignalStats.bandEnergyFraction(mono, sampleRate: fs, lowHz: 1_000, highHz: 20_000)) * 100
                let gated = Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs))
                let partials = found.prefix(6).map { "\(BellMeasure.f($0.hz, 0))(\(BellMeasure.f($0.db - (strongest?.db ?? 0), 0)))" }
                print("diag pitch singing_bowl \(recorded ? "recorded" : "algorithmic") rootHz \(BellMeasure.f(root, 0)): fundamental "
                      + "\(BellMeasure.f(fundamental?.hz ?? 0, 0)) Hz (\(BellMeasure.f((fundamental?.db ?? 0) - (strongest?.db ?? 0), 0)) dB re strongest), "
                      + "strongest \(BellMeasure.f(strongest?.hz ?? 0, 0)) Hz, 2–5 kHz \(BellMeasure.f(band, 1)) %, > 1 kHz \(BellMeasure.f(above1k, 1)) %, "
                      + "centroid \(BellMeasure.f(Double(SpectrumAnalyzer.centroidHz(mono, sampleRate: fs)), 0)) Hz, gated RMS \(BellMeasure.f(gated)) dBFS, "
                      + "peak \(BellMeasure.f(BellMeasure.peakDb(out.left, out.right))) dBFS | partials Hz(dB) \(partials.joined(separator: " "))")
            }
        }
    }

    /// Level of singing_bowl at candidate default rootHz values (NOIZE_BELL_DIAG_STAGES=pitchlevel): 10 minutes,
    /// recorded and algorithmic, gated RMS and peak; compare with the calibrated 220 Hz.
    @Test(.enabled(if: stageOn("pitchlevel")))
    func testDiagnoseBowlLevelAtCandidateDefaults() throws {
        let rig = try BellRig()
        for recorded in [true, false] {
            var parts: [String] = []
            for root in [136.1, 165, 181.5, 220] {
                let generator: SoundGenerator = recorded ? try rig.recorded("singing_bowl", overrides: ["rootHz": root])
                                                         : try rig.algorithmic("singing_bowl", overrides: ["rootHz": root])
                let out = rig.render(generator, seconds: 600)
                let gated = Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs))
                parts.append("\(BellMeasure.f(root, 1)) Hz \(BellMeasure.f(gated)) / \(BellMeasure.f(BellMeasure.peakDb(out.left, out.right)))")
            }
            print("diag pitchlevel singing_bowl \(recorded ? "recorded" : "algorithmic") gated RMS / peak: " + parts.joined(separator: ", "))
        }
    }

    /// CPU of 8 layers with every bell that has a hall (NOIZE_BELL_DIAG_STAGES=bench): generators only, no AVAudioEngine.
    @Test(.enabled(if: stageOn("bench")))
    func testDiagnoseEightLayersWithBells() throws {
        let rig = try BellRig()
        let layers: [(String, Bool)] = [("singing_bowl", true), ("wind_chimes", true), ("temple_bell", false), ("gong", false),
                                        ("bamboo_chimes", false), ("cafe", false), ("train", false), ("space_pad", false)]
        var best = Double.infinity
        for _ in 0..<3 {
            let generators: [SoundGenerator] = try layers.map { $0.1 ? try rig.recorded($0.0) : try rig.algorithmic($0.0) }
            let recorded = generators.compactMap { $0 as? RecordingGenerator }
            recorded.forEach { $0.prefill() }
            var left = [Float](repeating: 0, count: 512), right = [Float](repeating: 0, count: 512)
            var feederTime: UInt64 = 0
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for block in 0..<(Int(60 * fs) / 512) {
                for g in generators {
                    left.withUnsafeMutableBufferPointer { l in
                        right.withUnsafeMutableBufferPointer { r in g.render(left: l.baseAddress!, right: r.baseAddress!, frameCount: 512) }
                    }
                }
                if block % 9 == 0 {
                    let f0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    recorded.forEach { $0.feed(boosted: false) }
                    feederTime += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - f0
                }
            }
            let render = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start - feederTime) * 1e-9
            best = min(best, render)
        }
        print("diag bench 8 layers (bowl + chimes recorded with space, temple, gong, bamboo, cafe, train, space_pad): render \(BellMeasure.f(best, 3)) s CPU per 60 s")
    }
}
