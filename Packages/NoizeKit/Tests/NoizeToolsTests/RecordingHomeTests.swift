// Owner: wave 5 HOME. Checks what the HOME sounds promise to the owner (docs/progress/noize-w5-home.md): the clock ticks on the beat,
// the recordings (not the algorithmic fallback) play, levels sit where the report says, and wind_soft is softer than wind_strong.
// Renders 20–30 s per sound through the real recording engine built from the bundled recordings.json: Release only
// (or NOIZE_FULL_TESTS=1), like the other long recording tests.
import Foundation
import Testing
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

private let fs = 48_000.0

private let homeTestsEnabled: Bool = {
    #if DEBUG
    return ProcessInfo.processInfo.environment["NOIZE_FULL_TESTS"] == "1"
    #else
    return true
    #endif
}()

private struct HomeRig {
    let catalog: Catalog
    let library: RecordingLibrary

    init() throws {
        catalog = try CatalogLoader.loadBundled().catalog
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(contentsOf: RecordingPaths.manifestURL))
        library = RecordingLibrary(manifest: manifest, directory: RecordingPaths.directory)
    }

    func generator(_ id: String, overrides: [String: Double] = [:], logStreams: Bool = false) throws -> RecordingGenerator {
        let plan = try #require(library.plan(for: id), "\(id) has no recording plan")
        let sound = try #require(catalog.sound(id))
        let kind = try #require(EngineKind(rawValue: sound.engine))
        return NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant,
                                                      resolved: catalog.resolvedParams(for: sound, overrides: overrides),
                                                      seed: LayerSeed.make(soundID: id, slot: 0), sampleRate: fs, logStreams: logStreams)
    }

    /// Prefill, then a feeder tick every 100 ms of audio, like the engine's feeder thread.
    func render(_ generator: RecordingGenerator, seconds: Double) -> (left: [Float], right: [Float]) {
        generator.prefill()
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

    func rmsDb(_ out: (left: [Float], right: [Float]), skip seconds: Double = 2) -> Double {
        let start = Int(seconds * fs)
        var sum = 0.0
        for v in out.left[start...] { sum += Double(v) * Double(v) }
        for v in out.right[start...] { sum += Double(v) * Double(v) }
        return 10 * log10(max(sum / Double(2 * (out.left.count - start)), 1e-30))
    }
}

@Suite(.serialized) struct RecordingHomeTests {
    @Test(.enabled(if: homeTestsEnabled))
    func testClockTicksOnTheBeatAtEveryBpm() throws {
        let rig = try HomeRig()
        for bpm in [40.0, 60.0, 90.0, 120.0] {
            let generator = try rig.generator("clock", overrides: ["bpm": bpm], logStreams: true)
            _ = rig.render(generator, seconds: 40)
            let stream = try #require(generator.events)
            let log = try #require(stream.eventLog)
            #expect(log.count >= Int(35 * bpm / 60), "bpm \(bpm): only \(log.count) ticks in 40 s")
            let want = 60 / bpm
            let gaps = zip(log.dropFirst(), log).map { Double($0 - $1) / stream.sampleRate }
            let worst = gaps.map { abs($0 - want) }.max() ?? 0
            #expect(worst < 0.002, "bpm \(bpm): ticks are \(want) s apart, worst gap error \(worst) s")
            #expect(!generator.isUsingFallback)
        }
    }

    @Test(.enabled(if: homeTestsEnabled))
    func testHomeSoundsPlayRecordingsAtTheReportedLevels() throws {
        let rig = try HomeRig()
        // id → (target RMS dBFS at default params, tolerance). The clock is judged by gated RMS and is a short click: see the report.
        let expected: [(String, Double, Double)] = [
            ("fan", -20, 1.5), ("washer", -20, 1.5), ("ac", -23, 1.5), ("typing", -25, 2.0), ("wind_soft", -27.5, 1.5),
            ("ceiling_fan", -20.5, 1.5), ("fridge", -23, 1.5), ("vacuum", -20, 1.5), ("hair_dryer", -20, 1.5),
        ]
        for (id, target, tolerance) in expected {
            let generator = try rig.generator(id)
            let out = rig.render(generator, seconds: 30)
            let level = rig.rmsDb(out)
            #expect(abs(level - target) <= tolerance, "\(id): RMS \(level) dBFS, expected \(target) ± \(tolerance)")
            let peak = 20 * log10(Double(max(out.left.map(abs).max() ?? 0, out.right.map(abs).max() ?? 0)))
            #expect(peak <= -1 + 0.05, "\(id): peak \(peak) dBFS")
            #expect(!generator.isUsingFallback, "\(id) fell back to the algorithmic engine")
            #expect(generator.underrunCount == 0, "\(id): underruns")
        }
        let clock = try rig.generator("clock")
        let out = rig.render(clock, seconds: 30)
        let gated = Double(SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs))
        #expect(abs(gated - -27.5) <= 2.0, "clock: gated RMS \(gated) dBFS")
        #expect(!clock.isUsingFallback)
    }

    /// The owner heard wind_soft as loud as wind_strong: at default it must now read clearly softer (K-weighted) and darker.
    @Test(.enabled(if: homeTestsEnabled))
    func testWindSoftIsSofterThanWindStrongAndDarkerThanWindForest() throws {
        let rig = try HomeRig()
        func measure(_ id: String) throws -> (k: Double, centroid: Double) {
            let out = try rig.render(rig.generator(id), seconds: 30)
            let k = Double(Loudness.kWeightedDb(left: out.left, right: out.right, sampleRate: fs))
            let mono = zip(out.left, out.right).map { 0.5 * ($0 + $1) }
            return (k, Double(SpectrumAnalyzer.centroidHz(mono, sampleRate: fs)))
        }
        let soft = try measure("wind_soft"), strong = try measure("wind_strong"), forest = try measure("wind_forest")
        #expect(soft.k <= strong.k - 1.5, "wind_soft K \(soft.k) vs wind_strong \(strong.k)")
        #expect(soft.k <= forest.k - 4, "wind_soft K \(soft.k) vs wind_forest \(forest.k)")
        #expect(soft.centroid < forest.centroid * 0.6, "wind_soft centroid \(soft.centroid) vs wind_forest \(forest.centroid)")
    }

    /// The fan has to read as a motor with a blade tone, not as wind: low hum and steady level (no gusts).
    @Test(.enabled(if: homeTestsEnabled))
    func testFanIsSteadyAndHumsLowWhileWindGusts() throws {
        let rig = try HomeRig()
        func steadiness(_ id: String) throws -> Double {
            let out = try rig.render(rig.generator(id), seconds: 60)
            let window = Int(0.5 * fs)
            let levels = stride(from: Int(2 * fs), to: out.left.count - window + 1, by: window).map { start -> Double in
                var sum = 0.0
                for i in start..<(start + window) { sum += Double(out.left[i]) * Double(out.left[i]) }
                return 10 * log10(max(sum / Double(window), 1e-30))
            }
            let mean = levels.reduce(0, +) / Double(levels.count)
            return (levels.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(levels.count)).squareRoot()
        }
        let fan = try steadiness("fan"), gusty = try steadiness("wind_strong")
        #expect(fan < 1.5, "fan level swings \(fan) dB (std) over 0.5 s windows")
        #expect(fan < gusty, "fan (\(fan)) must be steadier than wind_strong (\(gusty))")
    }

    /// Ceiling fan: slower, deeper and wider than the desk fan.
    @Test(.enabled(if: homeTestsEnabled))
    func testCeilingFanIsDarkerAndWiderThanTheDeskFan() throws {
        let rig = try HomeRig()
        func measure(_ id: String) throws -> (centroid: Double, sideDb: Double) {
            let out = try rig.render(rig.generator(id), seconds: 30)
            let from = Int(2 * fs)
            let mid = zip(out.left[from...], out.right[from...]).map { 0.5 * ($0 + $1) }
            var sideEnergy = 0.0, midEnergy = 0.0
            for (l, r) in zip(out.left[from...], out.right[from...]) {
                let side = Double(l - r) / 2, m = Double(l + r) / 2
                sideEnergy += side * side
                midEnergy += m * m
            }
            return (Double(SpectrumAnalyzer.centroidHz(mid, sampleRate: fs)), 10 * log10(max(sideEnergy / max(midEnergy, 1e-30), 1e-30)))
        }
        let ceiling = try measure("ceiling_fan"), desk = try measure("fan")
        print("ceiling_fan centroid \(ceiling.centroid) side/mid \(ceiling.sideDb) dB; fan centroid \(desk.centroid) side/mid \(desk.sideDb) dB")
        #expect(ceiling.centroid < desk.centroid * 0.85, "ceiling fan \(ceiling.centroid) Hz vs desk fan \(desk.centroid) Hz")
        #expect(ceiling.sideDb > desk.sideDb + 1.5, "ceiling fan side/mid \(ceiling.sideDb) dB vs desk fan \(desk.sideDb) dB")
    }

    /// Vacuum and hair dryer run steadily: no off/on, no surges (owner brief). Level in 0.5 s windows stays within a few dB of its median.
    @Test(.enabled(if: homeTestsEnabled))
    func testVacuumHairDryerAndFridgeNeverSwitchOffOrSurge() throws {
        let rig = try HomeRig()
        for id in ["vacuum", "hair_dryer", "fridge"] {
            let out = try rig.render(rig.generator(id), seconds: 90)
            let window = Int(0.5 * fs)
            var levels: [Double] = []
            var start = Int(2 * fs)
            while start + window <= out.left.count {
                var sum = 0.0
                for i in start..<(start + window) { sum += Double(out.left[i]) * Double(out.left[i]) + Double(out.right[i]) * Double(out.right[i]) }
                levels.append(10 * log10(max(sum / Double(2 * window), 1e-30)))
                start += window
            }
            let sorted = levels.sorted()
            let median = sorted[sorted.count / 2]
            #expect(sorted.first! >= median - 4, "\(id): quietest 0.5 s window is \(median - sorted.first!) dB under the median")
            #expect(sorted.last! <= median + 4, "\(id): loudest 0.5 s window is \(sorted.last! - median) dB over the median")
        }
    }
}
