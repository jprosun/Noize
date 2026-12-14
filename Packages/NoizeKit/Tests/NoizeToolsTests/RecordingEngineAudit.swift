// Owner: noize-sound-recorded. Renders every recorded sound through the real recording engine and checks docs/10-BAN-THU.md §6:
// level, peak, ceiling activity, adjustable params, seams, no repeat. Numbers only, no audio files are written.
// Runs only with NOIZE_AUDIT_RECORDINGS=1 (plain `swift test` skips it). Use scripts/audit-recordings.sh.
//   NOIZE_AUDIT_ONLY=rain_light,tanpura   only these sound ids
//   NOIZE_AUDIT_STAGES=level,adjust,seams,repeat   stages to run (default: all)
import Foundation
import Testing
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

private let fs = 48_000.0

/// Offline rendering of recorded sounds, built the way `NoizeAudioEngine` builds them.
private struct AuditRig {
    let catalog: Catalog
    let library: RecordingLibrary
    let quietLibrary: RecordingLibrary   // same manifest, every layer 12 dB lower: no ceiling activity, to measure what the ceiling costs

    init() throws {
        catalog = try CatalogLoader.loadBundled().catalog
        var manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
        // NOIZE_AUDIT_DROP=wet,lowpassHz removes those control kinds from every sound (to see what each contributes).
        if let drop = ProcessInfo.processInfo.environment["NOIZE_AUDIT_DROP"], !drop.isEmpty {
            let kinds = Set(drop.split(separator: ",").compactMap { ControlKind(rawValue: String($0)) })
            for (id, var sound) in manifest.sounds {
                sound.controls.removeAll { kinds.contains($0.control) }
                manifest.sounds[id] = sound
            }
        }
        library = RecordingLibrary(manifest: manifest, directory: RecordingPaths.directory)
        var quiet = manifest
        for (id, var sound) in quiet.sounds {
            sound.controls.append(ControlSpec(control: .gainDb, value: -12, map: nil))
            quiet.sounds[id] = sound
        }
        quietLibrary = RecordingLibrary(manifest: quiet, directory: RecordingPaths.directory)
    }

    var soundIDs: [String] {
        var ids = library.manifest.sounds.keys.sorted()
        if let only = ProcessInfo.processInfo.environment["NOIZE_AUDIT_ONLY"], !only.isEmpty {
            let wanted = Set(only.split(separator: ",").map(String.init))
            ids = ids.filter { wanted.contains($0) }
        }
        return ids
    }

    func generator(_ id: String, overrides: [String: Double] = [:], quiet: Bool = false, logStreams: Bool = false) throws -> RecordingGenerator {
        guard let plan = (quiet ? quietLibrary : library).plan(for: id) else { throw CocoaError(.fileReadCorruptFile) }
        guard let sound = catalog.sound(id), let kind = EngineKind(rawValue: sound.engine) else { throw CocoaError(.featureUnsupported) }
        return NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant,
                                                      resolved: catalog.resolvedParams(for: sound, overrides: overrides),
                                                      seed: LayerSeed.make(soundID: id, slot: 0), sampleRate: fs, logStreams: logStreams)
    }

    /// Prefill, then a feeder tick every 100 ms of audio, like the engine's feeder thread.
    func render(_ generator: RecordingGenerator, seconds: Double, prefill: Bool = true) -> (left: [Float], right: [Float]) {
        if prefill { generator.prefill() }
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
                        generator.feed(boosted: false)
                        since = 0
                    }
                }
            }
        }
        return (left, right)
    }

    /// Mono mix decimated by `factor` (boxcar), for long renders.
    func renderDecimated(_ generator: RecordingGenerator, seconds: Double, factor: Int) -> [Float] {
        generator.prefill()
        let total = Int(seconds * fs) / factor * factor
        let block = factor * max(1, 512 / factor)
        var result: [Float] = []
        result.reserveCapacity(total / factor)
        let left = UnsafeMutablePointer<Float>.allocate(capacity: block)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer {
            left.deallocate()
            right.deallocate()
        }
        var done = 0, since = 0
        while done < total {
            let n = min(block, total - done)
            generator.render(left: left, right: right, frameCount: n)
            var index = 0
            while index + factor <= n {
                var sum: Float = 0
                for k in index..<(index + factor) { sum += left[k] + right[k] }
                result.append(sum / Float(2 * factor))
                index += factor
            }
            done += n
            since += n
            if since >= Int(0.1 * fs) {
                generator.feed(boosted: false)
                since = 0
            }
        }
        return result
    }
}

private typealias Stereo = (left: [Float], right: [Float])

private enum AuditSignal {
    static func rmsDb(_ left: ArraySlice<Float>, _ right: ArraySlice<Float>) -> Double {
        var sum = 0.0
        for v in left { sum += Double(v) * Double(v) }
        for v in right { sum += Double(v) * Double(v) }
        let count = Double(left.count + right.count)
        return count > 0 ? 10 * log10(max(sum / count, 1e-30)) : -300
    }

    static func rmsDb(_ out: Stereo, skip seconds: Double = 0) -> Double {
        let start = min(out.left.count, Int(seconds * fs))
        return rmsDb(out.left[start...], out.right[start...])
    }

    static func peakDb(_ out: Stereo) -> Double {
        let peak = max(out.left.reduce(0) { max($0, abs($1)) }, out.right.reduce(0) { max($0, abs($1)) })
        return 20 * log10(Double(max(peak, 1e-12)))
    }

    /// Fraction of samples in the soft-clip knee (|x| above 0.7 = −3.1 dBFS).
    static func hotFraction(_ out: Stereo) -> Double {
        var hot = 0
        for v in out.left where abs(v) > 0.7 { hot += 1 }
        for v in out.right where abs(v) > 0.7 { hot += 1 }
        return Double(hot) / Double(max(1, out.left.count + out.right.count))
    }

    static func centroidHz(_ out: Stereo) -> Double {
        Double(SpectrumAnalyzer.centroidHz(zip(out.left, out.right).map { 0.5 * ($0 + $1) }, sampleRate: fs))
    }

    /// Standard deviation of the level in 500 ms windows (dB).
    static func levelSwingDb(_ out: Stereo) -> Double {
        let window = Int(0.5 * fs)
        let levels = stride(from: 0, to: out.left.count - window + 1, by: window).map {
            rmsDb(out.left[$0..<($0 + window)], out.right[$0..<($0 + window)])
        }
        guard levels.count > 1 else { return 0 }
        let mean = levels.reduce(0, +) / Double(levels.count)
        return (levels.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(levels.count - 1)).squareRoot()
    }
}

@Suite(.serialized) struct RecordingEngineAudit {
    private static let enabled = ToolsGate.isOn("NOIZE_AUDIT_RECORDINGS")

    private static func stageOn(_ name: String) -> Bool {
        guard let value = ProcessInfo.processInfo.environment["NOIZE_AUDIT_STAGES"], !value.isEmpty else { return true }
        return value.split(separator: ",").map(String.init).contains(name)
    }

    private func write(_ name: String, _ lines: [String]) throws {
        let out = ToolsPaths.outputDirectory(defaultName: "recording-audit")
        try (lines.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private func f(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }

    /// §4 and §6 "Mức": 60 s at default params. Beds: RMS −20 ± 1.5 over everything after 2 s. Event sounds: active (gated) RMS.
    @Test(.enabled(if: enabled && stageOn("level")))
    func testAuditLevelsAtDefaultParams() throws {
        let rig = try AuditRig()
        var lines = ["| âm | RMS | RMS có cổng | K-weighted | đỉnh | mẫu > 0,7 (%) | mất do trần (dB) | underrun |", "|---|---|---|---|---|---|---|---|"]
        for id in rig.soundIDs {
            let generator = try rig.generator(id)
            let out = rig.render(generator, seconds: 60)
            let quiet = rig.render(try rig.generator(id, quiet: true), seconds: 60)
            let rms = AuditSignal.rmsDb(out, skip: 2)
            let gated = Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs))
            let lufs = Double(Loudness.kWeightedDb(left: out.left, right: out.right, sampleRate: fs))
            let loss = AuditSignal.rmsDb(quiet, skip: 2) + 12 - rms   // positive = the ceiling removed that much level
            lines.append("| \(id) | \(f(rms)) | \(f(gated)) | \(f(lufs)) | \(f(AuditSignal.peakDb(out))) | \(f(AuditSignal.hotFraction(out) * 100, 2)) | \(f(loss)) | \(generator.underrunCount) |")
            print("audit level \(id): RMS \(f(rms)) gated \(f(gated)) K \(f(lufs)) peak \(f(AuditSignal.peakDb(out))) hot \(f(AuditSignal.hotFraction(out) * 100, 2)) % ceilingLoss \(f(loss)) dB")
        }
        try write("level.md", lines)
    }

    /// §6 "Chỉnh được": 20 s at min and max of each labelled param; events counted over 100 s; cycles by their seams over 120 s.
    @Test(.enabled(if: enabled && stageOn("adjust")))
    func testAuditEveryLabelledParamChangesTheSound() throws {
        let rig = try AuditRig()
        var lines = ["| âm | tham số | ΔRMS (dB) | Δ trọng tâm (%) | Δ sự kiện (%) | Δ chu kỳ (%) | Δ dao động mức (dB) | đạt |", "|---|---|---|---|---|---|---|---|"]
        for id in rig.soundIDs {
            guard let sound = rig.catalog.sound(id) else { continue }
            for (key, spec) in rig.catalog.exposedParams(for: sound) {
                let low = try rig.generator(id, overrides: [key: spec.min], logStreams: true)
                let high = try rig.generator(id, overrides: [key: spec.max], logStreams: true)
                let a = rig.render(low, seconds: 20), b = rig.render(high, seconds: 20)
                let rms = abs(AuditSignal.rmsDb(a, skip: 1) - AuditSignal.rmsDb(b, skip: 1))
                let ca = AuditSignal.centroidHz(a), cb = AuditSignal.centroidHz(b)
                let centroid = abs(ca - cb) / max(min(ca, cb), 1)
                let swing = abs(AuditSignal.levelSwingDb(a) - AuditSignal.levelSwingDb(b))
                var events = 0.0, cycles = 0.0
                if !low.plan.events.isEmpty {
                    _ = rig.render(low, seconds: 160, prefill: false)
                    _ = rig.render(high, seconds: 160, prefill: false)
                    let ea = Double(low.startedEvents), eb = Double(high.startedEvents)
                    events = abs(ea - eb) / max(ea, eb, 1)
                }
                if low.beds.contains(where: { $0.isCycles }) {
                    let lowLong = try rig.generator(id, overrides: [key: spec.min], logStreams: true)
                    let highLong = try rig.generator(id, overrides: [key: spec.max], logStreams: true)
                    _ = rig.render(lowLong, seconds: 120)
                    _ = rig.render(highLong, seconds: 120)
                    let ca = Double(lowLong.beds.map { $0.seamLog?.count ?? 0 }.max() ?? 0)
                    let cb = Double(highLong.beds.map { $0.seamLog?.count ?? 0 }.max() ?? 0)
                    cycles = abs(ca - cb) / max(ca, cb, 1)
                }
                let ok = rms >= 1.5 || centroid >= 0.15 || events >= 0.3 || cycles >= 0.3 || swing >= 1.5
                lines.append("| \(id) | \(key) (\(spec.min)→\(spec.max)) | \(f(rms)) | \(f(centroid * 100, 0)) | \(f(events * 100, 0)) | \(f(cycles * 100, 0)) | \(f(swing)) | \(ok ? "có" : "KHÔNG") |")
                print("audit adjust \(id).\(key): ΔRMS \(f(rms)) Δcentroid \(f(centroid * 100, 0)) % Δevents \(f(events * 100, 0)) % Δcycles \(f(cycles * 100, 0)) % Δswing \(f(swing)) \(ok ? "ok" : "FAIL")")
            }
        }
        try write("adjust.md", lines)
    }

    /// §6 "Chỗ nối mượt": every seam of every bed over 120 s. A seam dip is judged against the same render away from seams.
    @Test(.enabled(if: enabled && stageOn("seams")))
    func testAuditSeamsAreSmooth() throws {
        let rig = try AuditRig()
        var lines = ["| âm | bed | số chỗ nối | dip chỗ nối (trung vị, dB) | dip nội dung (trung vị) | sâu nhất | p95 nội dung | so với ±150 ms | bước nhảy lớn nhất ở nối / toàn bộ | đạt |", "|---|---|---|---|---|---|---|---|---|---|"]
        for id in rig.soundIDs {
            let generator = try rig.generator(id, logStreams: true)
            guard !generator.beds.isEmpty else { continue }
            let out = rig.render(generator, seconds: 120)
            let globalJump = Self.maxJump(out.left[...])
            for (index, bed) in generator.beds.enumerated() {
                let ratio = fs / bed.sampleRate
                let seams = (bed.seamLog ?? []).map { Int((Double($0) * ratio).rounded()) }
                    .filter { $0 > Int(1.5 * fs) && $0 < out.left.count - Int(1.5 * fs) }
                guard seams.count >= 3 else { continue }
                func rms(_ center: Int, _ half: Int) -> Double {
                    AuditSignal.rmsDb(out.left[(center - half)..<(center + half)], out.right[(center - half)..<(center + half)])
                }
                func dip(_ center: Int) -> Double { rms(center, 48_000) - rms(center, 1200) }
                var worstLocal = -100.0
                var worstJump: Float = 0
                for seam in seams {
                    worstLocal = max(worstLocal, min(rms(seam - 7200, 1200), rms(seam + 7200, 1200)) - rms(seam, 1200))
                    worstJump = max(worstJump, Self.maxJump(out.left[(seam - 2400)..<(seam + 2400)]))
                }
                let seamDips = seams.map(dip).sorted()
                let natural = stride(from: Int(1.5 * fs), to: out.left.count - Int(1.5 * fs), by: 4800)
                    .filter { point in !seams.contains { abs($0 - point) < Int(0.5 * fs) } }
                    .map(dip).sorted()
                func quantile(_ values: [Double], _ q: Double) -> Double { values.isEmpty ? 0 : values[Int(Double(values.count - 1) * q)] }
                let seamMedian = quantile(seamDips, 0.5), naturalMedian = quantile(natural, 0.5), naturalP95 = quantile(natural, 0.95)
                let deep = seamDips.filter { $0 > naturalP95 + 1 }.count
                let ok: Bool
                if bed.isCycles {
                    ok = worstLocal <= 3 && worstJump <= globalJump
                } else {
                    ok = seamMedian <= naturalMedian + 1 && deep <= max(1, seams.count / 10) && worstJump <= globalJump
                }
                lines.append("| \(id) | \(index) | \(seams.count) | \(f(seamMedian, 2)) | \(f(naturalMedian, 2)) | \(f(seamDips.last ?? 0, 2)) | \(f(naturalP95, 2)) | \(f(worstLocal, 2)) | \(f(Double(worstJump), 3)) / \(f(Double(globalJump), 3)) | \(ok ? "có" : "KHÔNG") |")
                print("audit seams \(id)#\(index): \(seams.count) seams, dip median \(f(seamMedian, 2)) (content \(f(naturalMedian, 2))), deepest \(f(seamDips.last ?? 0, 2)), deep \(deep), local \(f(worstLocal, 2)) \(ok ? "ok" : "FAIL")")
            }
        }
        try write("seams.md", lines)
    }

    private static func maxJump(_ samples: ArraySlice<Float>) -> Float {
        var result: Float = 0
        var previous: Float?
        for value in samples {
            if let previous { result = max(result, abs(value - previous)) }
            previous = value
        }
        return result
    }

    /// §6 "Không lặp": 10 minutes, 30 windows of 20 s, worst pairwise normalised correlation at any lag (4 kHz).
    @Test(.enabled(if: enabled && stageOn("repeat")))
    func testAuditTenMinutesHaveNoRepeatedWindows() throws {
        let rig = try AuditRig()
        let factor = 12
        let windowFrames = Int(20 * fs) / factor
        var lines = ["| âm | tương quan lớn nhất giữa hai cửa sổ 20 s | underrun | đạt (< 0,9) |", "|---|---|---|---|"]
        for id in rig.soundIDs {
            let generator = try rig.generator(id)
            let mono = rig.renderDecimated(generator, seconds: 600, factor: factor)
            let windows = stride(from: 0, to: mono.count - windowFrames + 1, by: windowFrames).map { Array(mono[$0..<($0 + windowFrames)]) }
            var worst: Float = 0
            for i in 0..<windows.count {
                for j in (i + 1)..<windows.count {
                    worst = max(worst, SignalStats.maxNormalizedCrossCorrelation(windows[i], windows[j], maxLag: windowFrames))
                }
            }
            lines.append("| \(id) | \(String(format: "%.3f", worst)) | \(generator.underrunCount) | \(worst < 0.9 ? "có" : "KHÔNG") |")
            print("audit repeat \(id): worst r \(String(format: "%.3f", worst)) underruns \(generator.underrunCount)")
        }
        try write("repeat.md", lines)
    }
}
