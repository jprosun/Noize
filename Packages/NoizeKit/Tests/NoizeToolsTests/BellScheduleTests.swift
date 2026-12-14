// Owner: wave 6 BELLS. The owner asked for bells that repeat more often and strike again once the ring has died away
// (docs/12-GOP-Y-DOT-6.md, docs/progress/noize-w6-bells.md). These tests pin what that means at the catalog defaults, through the
// engines the app really builds: the recorded singing bowl (RecordingGenerator from the bundled recordings.json) and the algorithmic
// BellEngine (temple_bell, gong, and the bowl's fallback). Each one renders 5–10 minutes: Release only (or NOIZE_FULL_TESTS=1).
//   * the default interval is about the time one strike takes to ring out (−40 dB for the algorithmic bells; −20 dB for the recorded
//     bowl, whose files carry a faint 30–50 s skirt);
//   * a new strike never lands on a loud tail, and there is no long dead air between strikes;
//   * the "Khoảng gõ" slider still sets the strike rate.
import Foundation
import Testing
import NoizeCore
@testable import NoizeDSP
@testable import NoizeAudio

private let fs = 48_000.0

private let scheduleTestsEnabled: Bool = {
    #if DEBUG
    return ProcessInfo.processInfo.environment["NOIZE_FULL_TESTS"] == "1"
    #else
    return true
    #endif
}()

/// Envelope measures of a bell render (both channels, power average).
private struct BellEnvelope {
    /// Power of every 100 ms block, in dB.
    let blocks: [Double]
    /// 1 s sliding mean of those powers (the bowl's partials beat by several dB), in dB; index = block.
    let smooth: [Double]
    /// Best 0.5 s level and its block.
    let top: Double
    let topIndex: Int

    init(left: [Float], right: [Float]) {
        let window = Int(0.1 * fs)
        let count = min(left.count, right.count) / window
        var power = [Double](repeating: 0, count: count)
        for w in 0..<count {
            let l = left[(w * window)..<((w + 1) * window)], r = right[(w * window)..<((w + 1) * window)]
            power[w] = pow(10, BellMeasure.rmsDb(l, r) / 10)
        }
        func mean(_ from: Int, _ length: Int) -> Double {
            let end = min(count, from + length)
            guard end > from else { return 0 }
            return power[from..<end].reduce(0, +) / Double(end - from)
        }
        blocks = power.map { 10 * log10(max($0, 1e-30)) }
        smooth = (0..<count).map { 10 * log10(max(mean(max(0, $0 - 5), 10), 1e-30)) }
        var best = -Double.infinity, bestIndex = 0
        for w in 0..<count {
            let v = 10 * log10(max(mean(w, 5), 1e-30))
            if v > best { best = v; bestIndex = w }
        }
        top = best
        topIndex = bestIndex
    }

    /// Seconds from the loudest moment until the smoothed level first drops `down` dB below it.
    func secondsToFall(_ down: Double) -> Double {
        for w in topIndex..<smooth.count where smooth[w] < top - down { return Double(w - topIndex) * 0.1 }
        return Double(smooth.count - topIndex) * 0.1
    }

    /// Level of the second before each strike, in dB relative to the typical strike (the median of the loudest 0.5 s within
    /// 1 s after each strike; the strikes themselves differ by ±3 dB).
    func tailsBelowTypicalStrike(_ strikes: [Double], left: [Float], right: [Float], seconds: Double) -> (tails: [Double], typical: Double) {
        var before: [Double] = [], peaks: [Double] = []
        for t in strikes where t > 3 && t < seconds - 3 {
            let a = Int((t - 1.2) * fs), b = Int((t - 0.2) * fs)
            before.append(BellMeasure.rmsDb(left[a..<b], right[a..<b]))
            var best = -150.0
            var start = t
            while start < t + 1 {
                let c = Int(start * fs), d = min(c + Int(0.5 * fs), left.count)
                if d > c { best = max(best, BellMeasure.rmsDb(left[c..<d], right[c..<d])) }
                start += 0.25
            }
            peaks.append(best)
        }
        guard !peaks.isEmpty else { return ([], -150) }
        let typical = peaks.sorted()[peaks.count / 2]
        return (before.map { $0 - typical }, typical)
    }

    /// Share of 1 s windows more than 40 dB under the typical strike level, and the longest run of them in seconds.
    func deadAir(typicalStrike: Double) -> (share: Double, longestRun: Double) {
        var dead = 0, run = 0, longest = 0
        var w = 5
        while w < smooth.count {
            if smooth[w] < typicalStrike - 40 {
                dead += 1
                run += 1
                longest = max(longest, run)
            } else {
                run = 0
            }
            w += 10
        }
        let windows = max(1, (smooth.count - 5) / 10)
        return (Double(dead) / Double(windows), Double(longest))
    }
}

private struct ScheduleRig {
    let rig: BellRig

    init() throws { rig = try BellRig() }

    var catalog: Catalog { rig.catalog }

    func interval(_ id: String) throws -> Double {
        let sound = try #require(catalog.sound(id))
        return try #require(catalog.resolvedParams(for: sound)["interval"])
    }

    /// One strike on its own: the catalog defaults, but `interval` at its maximum, so no second strike falls in 90 s.
    func single(_ id: String, recorded: Bool, recs: [String]? = nil) throws -> BellEnvelope {
        var manifest = rig.manifest
        if let recs { manifest.sounds[id]?.events?.recs = recs }
        manifest.sounds[id]?.events?.regularity = 1
        let generator: SoundGenerator = recorded ? try rig.recorded(id, manifest: manifest, overrides: ["interval": 120])
                                                 : try rig.algorithmic(id, overrides: ["interval": 120])
        let out = rig.render(generator, seconds: 90)
        return BellEnvelope(left: out.left, right: out.right)
    }

    struct Run {
        let left: [Float]
        let right: [Float]
        let strikes: [Double]
        let envelope: BellEnvelope
    }

    /// `seconds` of the sound at its defaults (or with `overrides`), with the strike times in seconds.
    func run(_ id: String, recorded: Bool, seconds: Double, overrides: [String: Double] = [:], slot: Int = 0) throws -> Run {
        let generator: SoundGenerator = recorded ? try rig.recorded(id, overrides: overrides, slot: slot)
                                                 : try rig.algorithmic(id, overrides: overrides, slot: slot)
        let out = rig.render(generator, seconds: seconds)
        var strikes: [Double] = []
        if let g = generator as? RecordingGenerator {
            strikes = (g.events?.eventLog ?? []).map { Double($0) / (g.events?.sampleRate ?? fs) / g.controls.rate }
        } else if let g = generator as? BellEngine {
            strikes = g.debugEvents().map { Double($0.sample) / fs }
        }
        return Run(left: out.left, right: out.right, strikes: strikes, envelope: BellEnvelope(left: out.left, right: out.right))
    }
}

@Suite(.serialized) struct BellScheduleTests {
    /// Algorithmic bells: the default interval is about the time one strike takes to fall 40 dB (ring and hall included).
    @Test(.enabled(if: scheduleTestsEnabled)) func testAlgorithmicBellsStrikeAgainWhenTheRingHasDied() throws {
        let rig = try ScheduleRig()
        for id in ["singing_bowl", "temple_bell", "gong"] {
            let interval = try rig.interval(id)
            let ring = try rig.single(id, recorded: false).secondsToFall(40)
            print("bell schedule \(id) algorithmic: interval \(interval) s, ring (−40 dB) \(String(format: "%.1f", ring)) s, ratio \(String(format: "%.2f", interval / ring))")
            #expect(interval >= 0.8 * ring && interval <= 1.3 * ring, "\(id): interval \(interval) s against a ring of \(ring) s")
        }
    }

    /// The recorded bowl: its files ring for 30–50 s but fall 20 dB in 13–17 s. The shortest gap (regularity × mean gap) must not be
    /// shorter than that, and the mean gap stays under the −30 dB point so strikes keep coming.
    @Test(.enabled(if: scheduleTestsEnabled)) func testRecordedBowlKeepsItsStrikesApartAndComesBack() throws {
        let rig = try ScheduleRig()
        let sound = try #require(rig.rig.manifest.sounds["singing_bowl"])
        let events = try #require(sound.events)
        let interval = try rig.interval("singing_bowl")
        var shortestTwenty = Double.infinity, shortestThirty = Double.infinity
        for rec in events.recs {
            let envelope = try rig.single("singing_bowl", recorded: true, recs: [rec])
            shortestTwenty = min(shortestTwenty, envelope.secondsToFall(20))
            shortestThirty = min(shortestThirty, envelope.secondsToFall(30))
            print("bell schedule singing_bowl recorded \(rec): −20 dB after \(String(format: "%.1f", envelope.secondsToFall(20))) s, −30 dB after \(String(format: "%.1f", envelope.secondsToFall(30))) s")
        }
        let regularity = events.regularity ?? 0
        let shortestGap = regularity * interval
        print("bell schedule singing_bowl recorded: interval \(interval) s, regularity \(regularity), shortest gap \(String(format: "%.1f", shortestGap)) s, shortest −20 dB \(String(format: "%.1f", shortestTwenty)) s, shortest −30 dB \(String(format: "%.1f", shortestThirty)) s")
        #expect(shortestGap >= shortestTwenty - 1, "shortest gap \(shortestGap) s against the −20 dB time \(shortestTwenty) s")
        #expect(interval <= shortestThirty, "interval \(interval) s against the −30 dB time \(shortestThirty) s")
        #expect(regularity >= 0.8, "regularity \(regularity): Poisson-like gaps stack strikes and leave long silences")
    }

    /// Ten minutes at the defaults: no strike lands on a loud tail, and the dead air between strikes stays short.
    @Test(.enabled(if: scheduleTestsEnabled)) func testNoStrikeLandsOnALoudTailAndThereIsNoLongDeadAir() throws {
        let rig = try ScheduleRig()
        // (id, recorded, loudest tail allowed under the typical strike, dead-air share allowed, longest dead run allowed in s)
        let cases: [(String, Bool, Double, Double, Double)] = [
            ("singing_bowl", true, -10, 0.02, 3),
            ("singing_bowl", false, -20, 0.10, 8),
            ("temple_bell", false, -25, 0.12, 8),
            ("gong", false, -25, 0.12, 8),
        ]
        for (id, recorded, loudestTail, deadShare, deadRun) in cases {
            let seconds = 600.0
            var worstTail = -Double.infinity, worstShare = 0.0, worstRun = 0.0
            for slot in 0..<2 {
                let run = try rig.run(id, recorded: recorded, seconds: seconds, slot: slot)
                let measured = run.envelope.tailsBelowTypicalStrike(run.strikes, left: run.left, right: run.right, seconds: seconds)
                worstTail = max(worstTail, measured.tails.max() ?? -150)
                let dead = run.envelope.deadAir(typicalStrike: measured.typical)
                worstShare = max(worstShare, dead.share)
                worstRun = max(worstRun, dead.longestRun)
                #expect(run.strikes.count >= 5, "\(id): only \(run.strikes.count) strikes in \(seconds) s")
            }
            print("bell schedule \(id) \(recorded ? "recorded" : "algorithmic"): loudest tail under the typical strike \(String(format: "%.1f", worstTail)) dB, dead air \(String(format: "%.1f", worstShare * 100)) %, longest \(Int(worstRun)) s")
            #expect(worstTail <= loudestTail, "\(id): a strike landed on a tail only \(worstTail) dB under the typical strike")
            #expect(worstShare <= deadShare, "\(id): dead air \(worstShare * 100) %")
            #expect(worstRun <= deadRun, "\(id): \(worstRun) s of dead air in a row")
        }
    }

    /// The "Khoảng gõ" slider keeps setting the strike rate: four times the interval, a quarter of the strikes.
    @Test(.enabled(if: scheduleTestsEnabled)) func testTheIntervalSliderStillSetsTheStrikeRate() throws {
        let rig = try ScheduleRig()
        for (id, recorded) in [("singing_bowl", true), ("singing_bowl", false), ("temple_bell", false), ("gong", false)] {
            let seconds = 600.0
            let short = try rig.run(id, recorded: recorded, seconds: seconds, overrides: ["interval": 10]).strikes.count
            let long = try rig.run(id, recorded: recorded, seconds: seconds, overrides: ["interval": 40]).strikes.count
            let ratio = Double(short) / Double(max(long, 1))
            print("bell schedule \(id) \(recorded ? "recorded" : "algorithmic"): interval 10 s → \(short) strikes, 40 s → \(long) strikes in \(Int(seconds)) s")
            #expect(ratio >= 3 && ratio <= 5.5, "\(id): \(short) strikes at 10 s against \(long) at 40 s")
        }
    }
}
