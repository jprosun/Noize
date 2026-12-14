// Tests of the recording engine (docs/10 §3, §6): manifest and controls, segment planning, generator DSP,
// levels, adjustability, no repeats, seams, real-time safety, fallback, and the engine integration.
import AVFoundation
import Foundation
import NoizeCore
import NoizeDSP
import Testing
@testable import NoizeAudio

private let fs = 48_000.0

/// First frame of the harness block that starts at or after `seconds` (the harness calls back once per block).
private func blockStart(_ seconds: Double) -> Int {
    (Int(seconds * fs) + RecordingHarness.blockSize - 1) / RecordingHarness.blockSize * RecordingHarness.blockSize
}

/// A generator straight from a plan, with no overlay; the fallback is silent (tests that never fail).
private func plainGenerator(_ plan: RecordedSoundPlan, params: [String: Double] = [:], seed: UInt64 = 7,
                            logStreams: Bool = false) -> RecordingGenerator {
    RecordingGenerator(plan: plan, sampleRate: fs, seed: seed, params: params, overlay: nil,
                       fallbackFactory: { _ in SilentGenerator() }, logStreams: logStreams)
}

/// A library over one synthetic white-noise file (`noise.wav`), used as a single texture bed.
private func noiseLibrary(sampleRate: Double, rmsDb: Float, segment: [Double], controls: String = "[]") throws
    -> (library: RecordingLibrary, directory: URL) {
    let directory = try RecordingTestFile.temporaryDirectory()
    try RecordingTestFile.writeNoise(to: directory.appendingPathComponent("noise.wav"), seconds: 20,
                                     sampleRate: sampleRate, rmsDb: rmsDb, seed: 11)
    let json = """
    {"schemaVersion": 1,
     "recordings": {"noise": {"file": "noise.wav", "kind": "texture", "gainDb": \(-20 - rmsDb),
                              "segmentSeconds": [\(segment[0]), \(segment[1])], "crossfadeSeconds": 0.2}},
     "sounds": {"test_noise": {"beds": [{"rec": "noise", "at": 0}], "controls": \(controls)}}}
    """
    let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(json.utf8))
    return (RecordingLibrary(manifest: manifest, directory: directory), directory)
}

// MARK: - Manifest, controls, planning (fast; Debug too)

@Suite struct RecordingManifestTests {
    @Test func testControlValuesMapLinearAndLogClampAndCombine() {
        let controls = [
            ControlSpec(control: .gainDb, value: 2, map: nil),
            ControlSpec(control: .gainDb, value: nil, map: ParamMap(param: "a", input: [0, 1], output: [-10, 0], curve: nil)),
            ControlSpec(control: .lowpassHz, value: nil,
                        map: ParamMap(param: "a", input: [0, 1], output: [20_000, 200], curve: "log")),
            ControlSpec(control: .width, value: 0.5, map: nil),
            ControlSpec(control: .width, value: 1.5, map: nil),
            ControlSpec(control: .rate, value: 5, map: nil),
            ControlSpec(control: .eventsPerMinute, value: 3, map: ParamMap(param: "missing", input: [0, 1], output: [9, 9], curve: nil)),
        ]
        let half = RecordingControlValues.evaluate(controls, params: ["a": 0.5], hasOverlay: false)
        #expect(abs(half.gainDb - -3) < 1e-9)
        #expect(abs(half.lowpassHz - 2000) < 1e-6)
        #expect(half.width == 1.5)
        #expect(half.rate == 2)
        #expect(half.eventsPerMinute == 3)
        #expect(half.overlayDb <= RecordingControlValues.overlayOffDb)
        let outside = RecordingControlValues.evaluate(controls, params: ["a": 7], hasOverlay: true)
        #expect(abs(outside.gainDb - 2) < 1e-9)
        #expect(abs(outside.lowpassHz - 200) < 1e-6)
        #expect(outside.overlayDb == 0)
        let defaults = RecordingControlValues.evaluate([], params: [:], hasOverlay: false)
        #expect(defaults == RecordingControlValues())
        #expect(defaults.lowpassHz == 20_000 && defaults.highpassHz == 20 && defaults.width == 1 && defaults.rate == 1)
    }

    /// `recip`: output = k / input with k = output[0]·input[0], so an interval maps to exactly 60/interval events per
    /// minute at both ends and in between (where `log` was only right at the ends of its own output range).
    @Test func testRecipCurveIsTheExactReciprocalAndClamps() {
        let interval = ParamMap(param: "interval", input: [15, 240], output: [4, 0.25], curve: "recip")
        for seconds in [15.0, 20, 30, 60, 90, 120, 240] {
            #expect(abs(RecordingControlValues.mapValue(seconds, map: interval) - 60 / seconds) < 1e-12, "\(seconds) s")
        }
        #expect(abs(RecordingControlValues.mapValue(5, map: interval) - 4) < 1e-12)
        #expect(abs(RecordingControlValues.mapValue(1000, map: interval) - 0.25) < 1e-12)
        let bowl = ParamMap(param: "interval", input: [4, 120], output: [15, 0.5], curve: "recip")
        #expect(abs(RecordingControlValues.mapValue(4, map: bowl) - 15) < 1e-12)
        #expect(abs(RecordingControlValues.mapValue(12, map: bowl) - 5) < 1e-12)
        let controls = [ControlSpec(control: .eventsPerMinute, value: nil, map: interval)]
        #expect(abs(RecordingControlValues.evaluate(controls, params: ["interval": 40], hasOverlay: false).eventsPerMinute - 1.5) < 1e-12)
        // An input range touching 0 has no reciprocal: falls back to the linear map.
        let bad = ParamMap(param: "p", input: [0, 10], output: [4, 2], curve: "recip")
        #expect(RecordingControlValues.mapValue(5, map: bad) == 3)
    }

    @Test func testFixtureManifestPlansEverySound() throws {
        let library = try RecordingFixture.library()
        for soundID in RecordingFixture.sounds {
            let plan = try #require(library.plan(for: soundID), "\(soundID)")
            #expect(plan.beds.map(\.at) == plan.beds.map(\.at).sorted())
            #expect(!plan.beds.isEmpty || !plan.events.isEmpty)
        }
        #expect(library.plan(for: "stream")?.beds.count == 3)
        #expect(library.plan(for: "thunder_distant")?.events.count == 6)
        #expect(library.plan(for: "brown_noise") == nil)
        // Every control kind is exercised by the fixture.
        let used = Set(try RecordingFixture.manifest().sounds.values.flatMap { $0.controls.map(\.control) })
        #expect(used == Set(ControlKind.allCases))
    }

    /// The bundled manifest (filled by noize-sound-recorded) must decode, list only files that decode, and every
    /// sound it maps must plan; otherwise those sounds silently stay algorithmic.
    @Test func testBundledManifestDecodesAndAllItsSoundsPlan() throws {
        let bundled = try #require(RecordingLibrary.bundled)
        #expect(bundled.manifest.schemaVersion == 1)
        #expect(!bundled.manifest.recordings.isEmpty)
        for (recID, spec) in bundled.manifest.recordings {
            #expect(recID + ".mp3" == spec.file || spec.file.hasPrefix(recID), "\(recID)")
            #expect(RecordingLibrary.inspect(bundled.directory.appendingPathComponent(spec.file)) != nil, "\(spec.file)")
        }
        for soundID in bundled.manifest.sounds.keys {
            #expect(bundled.plan(for: soundID) != nil, "\(soundID) does not plan")
        }
    }

    @Test func testMissingUnknownOrWrongKindRecordingsFallBack() throws {
        func library(_ beds: String, recordings: String) throws -> RecordingLibrary {
            let json = """
            {"schemaVersion": 1, "recordings": {\(recordings)}, "sounds": {"rain_light": {"beds": \(beds), "controls": []}}}
            """
            let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(json.utf8))
            return RecordingLibrary(manifest: manifest, directory: try RecordingFixture.directory())
        }
        let missing = try library(#"[{"rec": "ghost", "at": 0}]"#,
                                  recordings: #""ghost": {"file": "ghost.mp3", "kind": "texture", "gainDb": 0}"#)
        #expect(missing.plan(for: "rain_light") == nil)
        let unknown = try library(#"[{"rec": "nothing", "at": 0}]"#,
                                  recordings: #""ghost": {"file": "ghost.mp3", "kind": "texture", "gainDb": 0}"#)
        #expect(unknown.plan(for: "rain_light") == nil)
        let wrongKind = try library(#"[{"rec": "thunder-1", "at": 0}]"#,
                                    recordings: #""thunder-1": {"file": "thunder-1.mp3", "kind": "oneshot", "gainDb": 0}"#)
        #expect(wrongKind.plan(for: "rain_light") == nil)
        let fine = try library(#"[{"rec": "rain-forest", "at": 0}]"#,
                               recordings: #""rain-forest": {"file": "rain-forest.mp3", "kind": "texture", "gainDb": 0}"#)
        #expect(fine.plan(for: "rain_light") != nil)
    }

    @Test func testTextureSegmentsAvoidExcludedSpansAndTheLastThirtySeconds() throws {
        let plan = try RecordingFixture.requirePlan("rain_light", library: try RecordingFixture.library())
        let source = plan.beds[0].source   // rain-forest, exclude [40, 44]
        var planner = RecordingSegmentPlanner(spec: source.spec, file: source.file, seed: 3)
        let rate = source.file.sampleRate
        let crossfade = planner.crossfadeFrames
        let excluded = (Int(40 * rate), Int(44 * rate))
        var stream = 0
        var history: [(segment: RecordingSegmentPlanner.Segment, end: Int)] = []
        var overlaps = 0
        for _ in 0..<300 {
            let segment = planner.next(streamFrame: stream, preferredCycleSeconds: 0)
            #expect(segment.end <= excluded.0 || segment.start >= excluded.1)
            #expect(segment.length >= Int(3 * rate) && segment.length <= Int(8 * rate) + crossfade + 1)
            for item in history where item.end >= stream - Int(30 * rate) {
                if min(item.segment.end, segment.end) > max(item.segment.start, segment.start) { overlaps += 1 }
            }
            stream += segment.length - crossfade
            history.append((segment, stream + crossfade))
        }
        print("Recording planner: \(overlaps) of 300 texture segments overlap audio from the last 30 s")
        #expect(overlaps <= 3, "\(overlaps) of 300 segments reused audio from the last 30 s")
    }

    /// Salient passages (a call, a splash) come back only after most of the file: the recency window is 60 % of the
    /// usable length, shrinking toward 30 s only when no gap fits.
    @Test func testTextureSegmentsWaitMostOfTheFileBeforeReusingAudio() throws {
        let plan = try RecordingFixture.requirePlan("rain_light", library: try RecordingFixture.library())
        let source = plan.beds[0].source   // rain-forest: 82 s, exclude [40, 44] → window ≈ 46 s
        var planner = RecordingSegmentPlanner(spec: source.spec, file: source.file, seed: 5)
        let rate = source.file.sampleRate
        let crossfade = planner.crossfadeFrames
        let usable = Double(source.file.frames) / rate - 4
        let window = Int(RecordingSegmentPlanner.recencyFraction * usable * rate)
        var stream = 0
        var history: [(segment: RecordingSegmentPlanner.Segment, end: Int)] = []
        var overlaps = 0
        for _ in 0..<300 {
            let segment = planner.next(streamFrame: stream, preferredCycleSeconds: 0)
            if history.contains(where: { item in
                item.end >= stream - window && min(item.segment.end, segment.end) > max(item.segment.start, segment.start)
            }) { overlaps += 1 }
            stream += segment.length - crossfade
            history.append((segment, stream + crossfade))
        }
        print("Recording planner: \(overlaps) of 300 texture segments reuse audio from the last \(window / Int(rate)) s")
        #expect(window > Int(40 * rate))
        // A fixed 30 s window reused audio from the last 46 s in 227 of 300 segments; the scaled window ~57.
        #expect(overlaps <= 75, "\(overlaps) of 300 segments reused audio within the recency window")
    }

    @Test func testCyclesFollowCutsWithoutRecentRepeatsAndPreferCloserLengths() throws {
        let plan = try RecordingFixture.requirePlan("ocean_waves", library: try RecordingFixture.library())
        let source = plan.beds[1].source   // ocean-waves, 19 cuts → 18 cycles
        let cuts = Set((source.spec.cuts ?? []).map { Int(($0 * source.file.sampleRate).rounded()) })
        var planner = RecordingSegmentPlanner(spec: source.spec, file: source.file, seed: 5)
        #expect(planner.isCycles)
        #expect(planner.cycleSeconds.count == 18)
        let half = planner.crossfadeFrames / 2
        var picks: [Int] = []
        for _ in 0..<150 {
            let segment = planner.next(streamFrame: 0, preferredCycleSeconds: 0)
            #expect(cuts.contains(segment.start + half), "segment does not start half a crossfade before a cut")
            picks.append(segment.cycle)
        }
        for index in 1..<picks.count {
            let recent = picks[max(0, index - 2)..<index]
            #expect(!recent.contains(picks[index]), "cycle repeated within 2 picks")
        }
        let transitions = (1..<picks.count).map { picks[$0 - 1] * 100 + picks[$0] }
        for index in 0..<transitions.count {
            let window = transitions[max(0, index - 90)..<index]
            #expect(!window.contains(transitions[index]), "transition repeated within 90 cycles")
        }
        func meanLength(preferring seconds: Double) -> Double {
            var biased = RecordingSegmentPlanner(spec: source.spec, file: source.file, seed: 9)
            let lengths = biased.cycleSeconds
            let chosen = (0..<300).map { _ in lengths[biased.next(streamFrame: 0, preferredCycleSeconds: seconds).cycle] }
            return chosen.reduce(0, +) / Double(chosen.count)
        }
        let short = meanLength(preferring: 6), long = meanLength(preferring: 10.5)
        print("Recording planner: mean cycle \(short) s preferring 6 s, \(long) s preferring 10.5 s")
        #expect(long - short > 0.6, "short \(short) long \(long)")
    }
}

// MARK: - Generator DSP

@Suite struct RecordingGeneratorTests {
    @Test func testNoiseBedAtSourceRateHitsReferenceLevelWithSmoothSeams() throws {
        let (library, directory) = try noiseLibrary(sampleRate: fs, rmsDb: -26, segment: [1, 2])
        defer { try? FileManager.default.removeItem(at: directory) }
        let plan = try RecordingFixture.requirePlan("test_noise", library: library)
        let generator = plainGenerator(plan, logStreams: true)
        let seconds = recordingLongTests ? 30.0 : 8
        let out = RecordingHarness.render(generator, seconds: seconds)
        let start = Int(fs)
        let level = RecordingSignal.rmsDb(out.left[start...], out.right[start...])
        #expect(abs(level - -20) < 0.3, "level \(level)")
        #expect(generator.underrunCount == 0)
        let globalJump = max(RecordingSignal.maxJump(out.left[...]), 1e-6)
        let seams = try #require(generator.beds[0].seamLog).filter { $0 > Int(fs) && $0 < out.left.count - Int(fs) }
        #expect(seams.count > Int(seconds / 2.5))
        var worst: Float = 0
        for seam in seams {
            let local = RecordingSignal.rmsDb(out.left[(seam - 1200)..<(seam + 1200)], out.right[(seam - 1200)..<(seam + 1200)])
            let around = RecordingSignal.rmsDb(out.left[(seam - 48_000)..<(seam + 48_000)], out.right[(seam - 48_000)..<(seam + 48_000)])
            worst = max(worst, around - local)
            #expect(RecordingSignal.maxJump(out.left[(seam - 1200)..<(seam + 1200)]) <= 1.5 * globalJump)
        }
        #expect(worst < 1, "deepest seam dip \(worst) dB")
    }

    @Test func testNoiseBedResampledFrom44kHzKeepsItsLevel() throws {
        let (library, directory) = try noiseLibrary(sampleRate: 44_100, rmsDb: -26, segment: [2, 4])
        defer { try? FileManager.default.removeItem(at: directory) }
        let generator = plainGenerator(try RecordingFixture.requirePlan("test_noise", library: library))
        let out = RecordingHarness.render(generator, seconds: recordingLongTests ? 20 : 6)
        let level = RecordingSignal.rmsDb(out.left[Int(fs)...], out.right[Int(fs)...])
        // White noise up to 22 kHz loses a little in the Catmull-Rom interpolation; real recordings far less.
        #expect(level < -19.5 && level > -21.5, "level \(level)")
        #expect(generator.underrunCount == 0)
    }

    @Test func testWidthZeroIsMonoAndControlsRampOverAtLeast50ms() throws {
        let controls = """
        [{"control": "width", "value": 0},
         {"control": "gainDb", "map": {"param": "g", "input": [0, 1], "output": [0, -20]}}]
        """
        let (library, directory) = try noiseLibrary(sampleRate: fs, rmsDb: -26, segment: [2, 4], controls: controls)
        defer { try? FileManager.default.removeItem(at: directory) }
        let generator = plainGenerator(try RecordingFixture.requirePlan("test_noise", library: library), params: ["g": 0])
        let change = blockStart(1.5)
        let out = RecordingHarness.render(generator, seconds: 2) { frame in
            if frame == change { generator.setParameter("g", value: 1) }
        }
        #expect(out.left == out.right)
        let before = RecordingSignal.rmsDb(out.left[(change - 4800)..<change], out.right[(change - 4800)..<change])
        let first10ms = RecordingSignal.rmsDb(out.left[change..<(change + 480)], out.right[change..<(change + 480)])
        let settled = RecordingSignal.rmsDb(out.left[(change + 3000)..<(change + 9600)], out.right[(change + 3000)..<(change + 9600)])
        #expect(before - first10ms < 4, "dropped \(before - first10ms) dB in the first 10 ms")
        #expect(abs((before - settled) - 20) < 0.5, "before \(before) settled \(settled)")
    }

    @Test func testBedPositionMovesOver300ms() throws {
        let library = try RecordingFixture.library()
        let generator = try RecordingFixture.generator("rain_light", library: library, catalog: try RecordingFixture.catalog())
        #expect(abs(generator.currentBedPosition - 0.3) < 1e-6)
        let start = blockStart(0.5)
        var at100: Float = 0, at290: Float = 0
        _ = RecordingHarness.render(generator, seconds: 1) { frame in
            if frame == start { generator.setParameter("intensity", value: 1) }
            if frame == start + 9 * 512 { at100 = generator.currentBedPosition }   // 96 ms
            if frame == start + 27 * 512 { at290 = generator.currentBedPosition }   // 288 ms
        }
        #expect(at100 > 0.4 && at100 < 0.65, "after 96 ms \(at100)")
        #expect(at290 > 0.9 && at290 < 1, "after 288 ms \(at290)")
        #expect(generator.currentBedPosition == 1)
    }

    @Test(.enabled(if: recordingLongTests)) func testParameterJumpsDoNotClick() throws {
        let generator = try RecordingFixture.generator("rain_light", library: try RecordingFixture.library(),
                                                       catalog: try RecordingFixture.catalog())
        let change = blockStart(3)
        let out = RecordingHarness.render(generator, seconds: 4.5) { frame in
            if frame == change {
                generator.setParameter("distance", value: 1)
                generator.setParameter("intensity", value: 1)
            }
        }
        let reference = RecordingSignal.maxJump(out.left[Int(0.5 * fs)..<(change - 4800)])
        let around = RecordingSignal.maxJump(out.left[(change - 480)..<(change + Int(0.4 * fs))])
        #expect(around <= 1.5 * reference, "jump \(around) vs \(reference)")
        #expect(!out.left.contains { !$0.isFinite })
    }

    /// The render path keeps in-module copies of `SoftClip.ceiling` and `Biquad` so they inline; they must match.
    @Test func testInModuleCeilingAndFiltersMatchNoizeDSP() {
        for step in -4000...4000 {
            let x = Float(step) / 1000
            #expect(RecordingGenerator.ceiling(x) == SoftClip.ceiling(x), "ceiling(\(x))")
        }
        let designs: [(String, (inout Biquad) -> Void, (inout RecordingStereoFilter) -> Void)] = [
            ("lowpass", { $0.setLowpass(2500, q: 0.707, sampleRate: fs) }, { $0.setLowpass(2500, q: 0.707, sampleRate: fs) }),
            ("highpass", { $0.setHighpass(300, q: 0.707, sampleRate: fs) }, { $0.setHighpass(300, q: 0.707, sampleRate: fs) }),
            ("low shelf", { $0.setLowShelf(250, gainDb: -4, sampleRate: fs) }, { $0.setLowShelf(250, gainDb: -4, sampleRate: fs) }),
            ("high shelf", { $0.setHighShelf(2500, gainDb: 5, sampleRate: fs) },
             { $0.setHighShelf(2500, gainDb: 5, sampleRate: fs) })
        ]
        for (name, designReference, designOwn) in designs {
            var referenceLeft = Biquad(), referenceRight = Biquad(), own = RecordingStereoFilter()
            designReference(&referenceLeft)
            designReference(&referenceRight)
            designOwn(&own)
            var rng = Rng(seed: 11)
            var left = (0..<4096).map { _ in rng.uniform() - 0.5 }, right = (0..<4096).map { _ in rng.uniform() - 0.5 }
            let expectedLeft = left.map { referenceLeft.process($0) }, expectedRight = right.map { referenceRight.process($0) }
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    for offset in stride(from: 0, to: 4096, by: 512) { own.process(l.baseAddress! + offset, r.baseAddress! + offset, 512) }
                }
            }
            let worst = zip(left + right, expectedLeft + expectedRight).map { abs($0 - $1) }.max() ?? 0
            #expect(worst < 1e-5, "\(name) differs from Biquad by \(worst)")
        }
    }

    /// The `wet` mix is dry·cos + wet·sin, so it keeps the level only if the room returns about the input RMS; the two
    /// sides must keep the input's polarity and not cancel in mono.
    @Test func testRoomReturnsNearTheInputLevelWithUncorrelatedSides() {
        for sampleRate in [44_100.0, 48_000.0] {
            for mono in [false, true] {
                let room = RecordingRoom(sampleRate: sampleRate)
                var rng = Rng(seed: 7)
                var input = 0.0, output = 0.0, cross = 0.0, leftPower = 0.0, rightPower = 0.0
                var left = [Float](repeating: 0, count: 512), right = [Float](repeating: 0, count: 512)
                for block in 0..<Int(12 * sampleRate) / 512 {
                    var blockInput = 0.0
                    for frame in 0..<512 {
                        left[frame] = (rng.uniform() * 2 - 1) * 0.17
                        right[frame] = mono ? left[frame] : (rng.uniform() * 2 - 1) * 0.17
                        blockInput += Double(left[frame] * left[frame] + right[frame] * right[frame])
                    }
                    left.withUnsafeMutableBufferPointer { l in
                        right.withUnsafeMutableBufferPointer { r in
                            room.mix(l.baseAddress!, r.baseAddress!, count: 512, dry: 0, dryStep: 0, wet: 1, wetStep: 0)
                        }
                    }
                    guard block * 512 >= Int(2 * sampleRate) else { continue }
                    input += blockInput
                    for frame in 0..<512 {
                        output += Double(left[frame] * left[frame] + right[frame] * right[frame])
                        cross += Double(left[frame] * right[frame])
                        leftPower += Double(left[frame] * left[frame])
                        rightPower += Double(right[frame] * right[frame])
                    }
                }
                let levelDb = 10 * log10(output / input)
                let correlation = cross / (leftPower * rightPower).squareRoot()
                #expect(abs(levelDb) <= 2, "room at \(sampleRate) Hz, mono \(mono): wet \(levelDb) dB from the input")
                #expect(abs(correlation) < 0.3, "room sides correlate \(correlation)")
            }
        }
    }

    /// `space` (wave 5): off it changes nothing (same samples as a sound without it); on it widens a mono bed and
    /// keeps the level near the input; switching it on does not click.
    @Test func testSpaceHallIsBitExactWhenOffWidensWhenOnAndKeepsTheLevel() throws {
        let spaceControls = """
        [{"control": "width", "value": 0},
         {"control": "space", "map": {"param": "s", "input": [0, 1], "output": [0, 1]}}]
        """
        let (library, directory) = try noiseLibrary(sampleRate: fs, rmsDb: -26, segment: [2, 4], controls: spaceControls)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (plainLibrary, plainDirectory) = try noiseLibrary(sampleRate: fs, rmsDb: -26, segment: [2, 4],
                                                               controls: #"[{"control": "width", "value": 0}]"#)
        defer { try? FileManager.default.removeItem(at: plainDirectory) }
        let seconds = recordingLongTests ? 12.0 : 6
        let off = RecordingHarness.render(plainGenerator(try RecordingFixture.requirePlan("test_noise", library: library),
                                                         params: ["s": 0]), seconds: seconds)
        let plain = RecordingHarness.render(plainGenerator(try RecordingFixture.requirePlan("test_noise", library: plainLibrary)),
                                            seconds: seconds)
        #expect(off.left == plain.left && off.right == plain.right, "space 0 must leave the sound untouched")

        let generator = plainGenerator(try RecordingFixture.requirePlan("test_noise", library: library), params: ["s": 0])
        let change = blockStart(1)
        let on = RecordingHarness.render(generator, seconds: seconds) { frame in
            if frame == change { generator.setParameter("s", value: 0.6) }
        }
        let settled = Int(5 * fs)
        let level = RecordingSignal.rmsDb(on.left[settled...], on.right[settled...])
        let offLevel = RecordingSignal.rmsDb(off.left[settled...], off.right[settled...])   // width 0: mid of the noise
        var cross = 0.0, leftPower = 0.0, rightPower = 0.0
        for frame in settled..<on.left.count {
            cross += Double(on.left[frame] * on.right[frame])
            leftPower += Double(on.left[frame] * on.left[frame])
            rightPower += Double(on.right[frame] * on.right[frame])
        }
        let correlation = cross / (leftPower * rightPower).squareRoot()
        print("Recording space: level \(level) dBFS (off \(offLevel)), L/R correlation \(correlation)")
        // White noise loses a little in the hall's send high-pass and damping; tonal bells keep their level (HallReverbTests).
        #expect(abs(level - offLevel) <= 2.5, "space 0.6: level \(level) dBFS against \(offLevel) off")
        #expect(correlation < 0.8, "space 0.6 on a mono bed: L/R correlation \(correlation)")
        let globalJump = RecordingSignal.maxJump(on.left[...])
        #expect(RecordingSignal.maxJump(on.left[(change - 480)..<(change + 4_800)]) <= 1.5 * globalJump, "switching space on clicks")
    }

    /// Oneshot speed spread (wave 5): a recording's `speedSpread` bounds every event's speed; without it ±3 %.
    @Test func testEventSpeedsStayWithinTheirRecordingSpread() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        for (soundID, spread, interval) in [("singing_bowl", 0.0015, 4.0), ("thunder_distant", 0.03, 15.0)] {
            let generator = try RecordingFixture.generator(soundID, overrides: ["interval": interval], library: library,
                                                           catalog: catalog, logStreams: true)
            _ = RecordingHarness.render(generator, seconds: recordingLongTests ? 90 : 40)
            let speeds = try #require(generator.events?.eventDetails).map(\.speed)
            #expect(speeds.count >= 3, "\(soundID): \(speeds.count) events")
            let deviation = speeds.map { abs($0 - 1) }.max() ?? 0
            print("Recording speed: \(soundID) \(speeds.count) events, largest deviation \(deviation)")
            #expect(deviation <= spread + 1e-9, "\(soundID): speed off by \(deviation)")
            if spread > 0.01 { #expect(deviation > spread / 4, "\(soundID): speeds barely vary (\(deviation))") }
        }
    }

    @Test func testSameSeedGivesTheSameSamplesAndSlotsDiffer() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        let seconds = recordingLongTests ? 12.0 : 4
        let a = RecordingHarness.render(try RecordingFixture.generator("ocean_waves", library: library, catalog: catalog), seconds: seconds)
        let b = RecordingHarness.render(try RecordingFixture.generator("ocean_waves", library: library, catalog: catalog), seconds: seconds)
        let c = RecordingHarness.render(try RecordingFixture.generator("ocean_waves", library: library, catalog: catalog, slot: 3),
                                        seconds: seconds)
        #expect(a.left == b.left && a.right == b.right)
        #expect(a.left != c.left)
    }

    @Test func testUnderrunFadesToSilenceIsCountedAndRecovers() throws {
        // Prefill (1 s of source audio), then render 2.5 s without feeding.
        let block = 512
        var left = [Float](repeating: 0, count: Int(2.5 * fs)), right = left
        var done = 0
        let fresh = try RecordingFixture.generator("wind_soft", library: try RecordingFixture.library(),
                                                   catalog: try RecordingFixture.catalog())
        fresh.prefill()
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                while done < l.count {
                    let n = min(block, l.count - done)
                    fresh.render(left: l.baseAddress! + done, right: r.baseAddress! + done, frameCount: n)
                    done += n
                }
            }
        }
        #expect(fresh.underrunCount > 0)
        #expect(RecordingSignal.rmsDb(left[Int(1.5 * fs)...], right[Int(1.5 * fs)...]) < -100)
        #expect(RecordingSignal.maxJump(left[...]) < 0.5)
        #expect(!left.contains { !$0.isFinite })
        let recovered = RecordingHarness.render(fresh, seconds: 2, prefill: false)
        #expect(RecordingSignal.rmsDb(recovered.left[Int(fs)...], recovered.right[Int(fs)...]) > -30)
    }

    @Test func testFileMissingAfterPlanningSwitchesToTheAlgorithmicEngine() throws {
        let directory = try RecordingTestFile.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundled = try RecordingFixture.directory()
        for name in ["rain-forest.mp3", "rain-heavy.mp3"] {
            try FileManager.default.copyItem(at: bundled.appendingPathComponent(name), to: directory.appendingPathComponent(name))
        }
        let library = RecordingLibrary(manifest: try RecordingFixture.manifest(), directory: directory)
        let generator = try RecordingFixture.generator("rain_light", library: library, catalog: try RecordingFixture.catalog())
        try FileManager.default.removeItem(at: directory.appendingPathComponent("rain-heavy.mp3"))
        let out = RecordingHarness.render(generator, seconds: 3)
        #expect(generator.isUsingFallback)
        #expect(RecordingSignal.rmsDb(out.left[Int(fs)...], out.right[Int(fs)...]) > -35)
        #expect(!out.left.contains { !$0.isFinite })
    }

    @Test(.enabled(if: recordingTestsOptimized)) func testRenderDoesNotAllocate() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        let block = 512
        let left = UnsafeMutablePointer<Float>.allocate(capacity: block)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer {
            left.deallocate()
            right.deallocate()
        }
        let changes: [String: (String, Float)] = ["rain_light": ("distance", 0.9), "thunder_distant": ("intensity", 1),
                                                  "wind_soft": ("strength", 0.9), "campfire": ("crackle", 0.2),
                                                  "birds_morning": ("density", 0.1), "singing_bowl": ("rootHz", 300),
                                                  "ocean_waves": ("size", 0.2), "stream": ("flow", 0.9)]
        for soundID in RecordingFixture.sounds {
            let generator = try RecordingFixture.generator(soundID, library: library, catalog: catalog)
            generator.prefill()
            var total = 0
            for index in 0..<(8 * 94) {
                if index % 9 == 0 { generator.feed(boosted: false) }
                if index == 300, let change = changes[soundID] { generator.setParameter(change.0, value: change.1) }
                if index < 94 {
                    generator.render(left: left, right: right, frameCount: block)   // warm-up, not counted
                    continue
                }
                guard let count = countRecordingAllocations({
                    generator.render(left: left, right: right, frameCount: block)
                }) else {
                    Issue.record("malloc_logger unavailable")
                    return
                }
                total += count
            }
            #expect(total == 0, "\(soundID): \(total) allocations on the render path")
        }
    }
}

// MARK: - Acceptance (docs/10 §6), long renders: Release or NOIZE_FULL_TESTS=1

@Suite struct RecordingAcceptanceTests {
    @Test(.enabled(if: recordingLongTests)) func testDefaultLevelsMatchTheAlgorithmicReference() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        for soundID in RecordingFixture.bedSounds {
            let out = RecordingHarness.render(try RecordingFixture.generator(soundID, library: library, catalog: catalog), seconds: 60)
            let level = RecordingSignal.rmsDb(out.left[Int(2 * fs)...], out.right[Int(2 * fs)...])
            let peak = RecordingSignal.peakDb(out)
            print("Recording level: \(soundID) RMS \(String(format: "%.2f", level)) dBFS, peak \(String(format: "%.2f", peak)) dBFS")
            #expect(abs(level - -20) <= 1.5, "\(soundID) RMS \(level)")
            #expect(peak <= -1, "\(soundID) peak \(peak)")
        }
        for soundID in RecordingFixture.eventSounds {
            let out = RecordingHarness.render(try RecordingFixture.generator(soundID, library: library, catalog: catalog), seconds: 60)
            let peak = RecordingSignal.peakDb(out)
            let active = SignalStats.gatedRmsDb(left: out.left, right: out.right, sampleRate: fs)
            print("Recording level: \(soundID) active RMS \(String(format: "%.2f", active)) dBFS, peak \(String(format: "%.2f", peak)) dBFS")
            #expect(peak <= -1 && peak > -15, "\(soundID) peak \(peak)")
        }
    }

    /// §6 "Chỉnh được": every labelled param, min against max, changes RMS ≥ 1.5 dB, or the spectral centroid
    /// ≥ 15 %, or the event rate ≥ 30 %.
    @Test(.enabled(if: recordingLongTests)) func testEveryLabelledParamChangesTheSound() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        for soundID in RecordingFixture.sounds {
            let sound = try #require(catalog.sound(soundID))
            for (key, spec) in catalog.exposedParams(for: sound) {
                let low = try RecordingFixture.generator(soundID, overrides: [key: spec.min], library: library, catalog: catalog)
                let high = try RecordingFixture.generator(soundID, overrides: [key: spec.max], library: library, catalog: catalog)
                let a = RecordingHarness.render(low, seconds: 20)
                let b = RecordingHarness.render(high, seconds: 20)
                let rms = abs(RecordingSignal.rmsDb(a) - RecordingSignal.rmsDb(b))
                let ca = RecordingSignal.centroidHz(a), cb = RecordingSignal.centroidHz(b)
                let centroid = abs(ca - cb) / max(min(ca, cb), 1)
                var events: Double = 0
                if !low.plan.events.isEmpty {
                    _ = RecordingHarness.render(low, seconds: 100, prefill: false)
                    _ = RecordingHarness.render(high, seconds: 100, prefill: false)
                    let ea = Double(low.startedEvents), eb = Double(high.startedEvents)
                    events = abs(ea - eb) / max(ea, eb, 1)
                }
                // motionDb moves the level up and down around the set level, so it shows as swing, not as mean level.
                let swing = abs(RecordingSignal.levelSwingDb(a) - RecordingSignal.levelSwingDb(b))
                print("Recording adjust: \(soundID).\(key) ΔRMS \(String(format: "%.2f", rms)) dB, Δcentroid "
                      + "\(String(format: "%.0f", centroid * 100)) %, Δevents \(String(format: "%.0f", events * 100)) %, "
                      + "Δswing \(String(format: "%.2f", swing)) dB")
                #expect(rms >= 1.5 || centroid >= 0.15 || events >= 0.3 || swing >= 1.5,
                        "\(soundID).\(key) does not change the sound")
            }
        }
    }

    /// §6 "Không lặp": 10 minutes, no 20 s window correlates ≥ 0.9 with another (any lag, at 4 kHz).
    @Test(.enabled(if: recordingLongTests)) func testTenMinutesHaveNoRepeatedTwentySecondWindows() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        let factor = 12
        let windowFrames = Int(20 * fs) / factor
        for soundID in ["rain_light", "ocean_waves"] {
            let generator = try RecordingFixture.generator(soundID, library: library, catalog: catalog)
            let mono = RecordingHarness.renderDecimated(generator, seconds: 600, factor: factor)
            let windows = stride(from: 0, to: mono.count - windowFrames + 1, by: windowFrames).map {
                Array(mono[$0..<($0 + windowFrames)])
            }
            #expect(windows.count == 30)
            var worst: Float = 0
            for i in 0..<windows.count {
                for j in (i + 1)..<windows.count {
                    worst = max(worst, SignalStats.maxNormalizedCrossCorrelation(windows[i], windows[j], maxLag: windowFrames))
                }
            }
            print("Recording repeat: \(soundID) worst 20 s window correlation over 10 min \(String(format: "%.3f", worst))")
            #expect(worst < 0.9, "\(soundID) repeats: r = \(worst)")
            #expect(generator.underrunCount == 0)
        }
    }

    /// §6 "Chỗ nối mượt" on real beds: one bed audible, every seam of 60 s checked.
    /// Real beds have their own level dips (a quiet gap in the rain, a lull in the wind), so a texture seam is judged
    /// against the same render away from seams: its dips must look like the content's, not deeper. Equal-power seams on
    /// steady noise are checked exactly in `testNoiseBedAtSourceRateHitsReferenceLevelWithSmoothSeams`.
    @Test(.enabled(if: recordingLongTests)) func testSeamsOfRealBedsAreSmooth() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        let cases: [(String, [String: Double], Int)] = [("rain_light", ["intensity": 0, "distance": 0], 0),
                                                        ("wind_soft", ["strength": 1, "gustiness": 0], 1),
                                                        ("ocean_waves", ["size": 1], 1)]
        for (soundID, overrides, bed) in cases {
            let generator = try RecordingFixture.generator(soundID, overrides: overrides, library: library, catalog: catalog,
                                                           logStreams: true)
            let out = RecordingHarness.render(generator, seconds: 120)
            let ratio = fs / generator.beds[bed].sampleRate
            let seams = (generator.beds[bed].seamLog ?? []).map { Int((Double($0) * ratio).rounded()) }
                .filter { $0 > Int(1.5 * fs) && $0 < out.left.count - Int(1.5 * fs) }
            #expect(seams.count >= 6)
            let globalJump = RecordingSignal.maxJump(out.left[...])
            func rms(_ center: Int, _ half: Int) -> Float {
                RecordingSignal.rmsDb(out.left[(center - half)..<(center + half)], out.right[(center - half)..<(center + half)])
            }
            // Dip of the 50 ms around a point below its 2 s neighbourhood (positive = quieter).
            func dip(_ center: Int) -> Float { rms(center, 48_000) - rms(center, 1200) }
            var worstLocal: Float = -100
            for seam in seams {
                worstLocal = max(worstLocal, min(rms(seam - 7200, 1200), rms(seam + 7200, 1200)) - rms(seam, 1200))
                #expect(RecordingSignal.maxJump(out.left[(seam - 2400)..<(seam + 2400)]) <= globalJump)
            }
            let seamDips = seams.map(dip).sorted()
            let natural = stride(from: Int(1.5 * fs), to: out.left.count - Int(1.5 * fs), by: 4800)
                .filter { point in !seams.contains { abs($0 - point) < Int(0.5 * fs) } }
                .map(dip).sorted()
            func quantile(_ values: [Float], _ q: Double) -> Float { values[Int(Double(values.count - 1) * q)] }
            let seamMedian = quantile(seamDips, 0.5), naturalMedian = quantile(natural, 0.5)
            let naturalP95 = quantile(natural, 0.95)
            let deepSeams = seamDips.filter { $0 > naturalP95 + 1 }.count
            print("Recording seams: \(soundID) \(seams.count) seams, dip median \(String(format: "%.2f", seamMedian)) dB "
                  + "(content \(String(format: "%.2f", naturalMedian))), deepest \(String(format: "%.2f", seamDips.last ?? 0)) dB "
                  + "(content p95 \(String(format: "%.2f", naturalP95))), vs ±150 ms \(String(format: "%.2f", worstLocal)) dB")
            if generator.beds[bed].isCycles {
                // Cycles are cut at wave troughs, which are quiet by nature: the crossfade must not dig below both sides.
                #expect(worstLocal <= 3, "\(soundID) seam dip \(worstLocal) dB below both neighbours")
            } else {
                #expect(seamMedian <= naturalMedian + 1, "\(soundID) seams dip \(seamMedian) dB, content \(naturalMedian) dB")
                // At most twice the 5 % the content itself would give (at least one seam).
                #expect(deepSeams <= max(1, seams.count / 10), "\(soundID) \(deepSeams) seams dip beyond the content's p95")
            }
        }
    }

    @Test(.enabled(if: recordingLongTests)) func testEventRateAndPitchFollowTheirParams() throws {
        let library = try RecordingFixture.library()
        let catalog = try RecordingFixture.catalog()
        let often = try RecordingFixture.generator("thunder_distant", overrides: ["interval": 15], library: library, catalog: catalog)
        let rarely = try RecordingFixture.generator("thunder_distant", overrides: ["interval": 240], library: library, catalog: catalog)
        _ = RecordingHarness.render(often, seconds: 120)
        _ = RecordingHarness.render(rarely, seconds: 120)
        #expect(often.startedEvents >= 4 && often.startedEvents <= 16, "\(often.startedEvents) events at 4/min")
        #expect(rarely.startedEvents <= 3, "\(rarely.startedEvents) events at 0.25/min")
        let lowBowl = try RecordingFixture.generator("singing_bowl", overrides: ["rootHz": 110, "interval": 6], library: library,
                                                     catalog: catalog)
        let highBowl = try RecordingFixture.generator("singing_bowl", overrides: ["rootHz": 330, "interval": 6], library: library,
                                                      catalog: catalog)
        let low = RecordingHarness.render(lowBowl, seconds: 20), high = RecordingHarness.render(highBowl, seconds: 20)
        let ratio = RecordingSignal.centroidHz(high) / max(RecordingSignal.centroidHz(low), 1)
        #expect(ratio > 2 && ratio < 4, "rate 1.5 against 0.5 moved the centroid ×\(ratio)")
    }
}

// MARK: - Engine integration (offline AVAudioEngine, real catalog)

@Suite struct RecordingEngineIntegrationTests {
    @MainActor
    private func engine(_ library: RecordingLibrary) throws -> NoizeAudioEngine {
        let engine = NoizeAudioEngine(testMode: .offline(sampleRate: fs, blockSize: 512), clock: TestClock(), recordings: library)
        try engine.prepare(catalog: try RecordingFixture.catalog())
        engine.setMaxVolume(1)
        return engine
    }

    @MainActor
    @Test func testLayersAndPreviewPlayFromRecordings() throws {
        let engine = try engine(try RecordingFixture.library())
        let layer = LayerState(id: UUID(), soundID: "rain_light", volume: 1)
        engine.apply(EngineFixture.mix([layer], master: 1))
        try engine.play(fadeInSeconds: 0.05)
        let out = engine.renderOffline(seconds: 3)
        let generator = try #require(engine.layerRuntime(for: layer.id)?.generator as? RecordingGenerator)
        #expect(generator.underrunCount == 0)
        let level = Signal.rmsDb(out.left[Int(fs)...])
        #expect(level > -40 && level < -5, "mix level \(level)")
        engine.preview(soundID: "ocean_waves", seconds: 3)
        _ = engine.renderOffline(seconds: 1)
        let preview = try #require(engine.previewGenerator as? RecordingGenerator)
        #expect(preview.soundID == "ocean_waves")
        _ = engine.renderOffline(seconds: 1)
        #expect(preview.underrunCount == 0)
    }

    @MainActor
    @Test func testLayerWithAMissingRecordingUsesItsAlgorithmicEngine() throws {
        let json = RecordingFixture.manifestJSON.replacingOccurrences(of: "\"file\": \"rain-heavy.mp3\"",
                                                                      with: "\"file\": \"rain-heavy-deleted.mp3\"")
        let manifest = try JSONDecoder().decode(RecordingManifest.self, from: Data(json.utf8))
        let engine = try engine(RecordingLibrary(manifest: manifest, directory: try RecordingFixture.directory()))
        let layer = LayerState(id: UUID(), soundID: "rain_light", volume: 1)
        engine.apply(EngineFixture.mix([layer], master: 1))
        try engine.play(fadeInSeconds: 0.05)
        let out = engine.renderOffline(seconds: 2)
        let generator = try #require(engine.layerRuntime(for: layer.id)?.generator)
        #expect(!(generator is RecordingGenerator))
        #expect(generator is RainEngine)
        #expect(Signal.rmsDb(out.left[Int(fs)...]) > -40)
    }

    /// BellNode with NoizeDSP's real `BellVoice` (the app's voice): the strike lands on time in an offline render.
    @MainActor
    @Test func testRealBellVoiceStrikesOnTime() throws {
        let engine = NoizeAudioEngine(testMode: .offline(sampleRate: fs, blockSize: 512), clock: TestClock())
        try engine.prepare(catalog: TestSound.catalog())
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.scheduleBell(.singingBowl, strikes: 1, afterSeconds: 0.5)
        let out = engine.renderOffline(seconds: 2)
        let onset = try #require(Signal.firstIndex(above: 0.003, in: out.left))
        #expect(onset >= Int(0.5 * fs) - 512 && onset <= Int(0.5 * fs) + 512 + Int(0.01 * fs), "onset at \(onset)")
        #expect(Signal.peak(out.left) > 0.05)
        #expect(Signal.rmsDb(out.left, from: 0, count: Int(0.49 * fs)) < -100)
    }
}
