// Owner: wave 5 BELLS. HallReverb: level, decay, width, pre-delay, block independence, real-time safety.
import Foundation
import Testing
@testable import NoizeDSP

private let fs = 48_000.0

private func noise(_ count: Int, seed: UInt64) -> [Float] {
    var white = WhiteNoise(seed: seed)
    return (0..<count).map { _ in white.next() }
}

/// Runs `hall` over copies of the inputs in blocks of `block` frames.
private func run(_ hall: HallReverb, _ left: [Float], _ right: [Float], block: Int = 512) -> (left: [Float], right: [Float]) {
    var l = left, r = right
    l.withUnsafeMutableBufferPointer { lb in
        r.withUnsafeMutableBufferPointer { rb in
            var offset = 0
            while offset < lb.count {
                let n = min(block, lb.count - offset)
                hall.process(left: lb.baseAddress! + offset, right: rb.baseAddress! + offset, frameCount: n)
                offset += n
            }
        }
    }
    return (l, r)
}

private func rmsDb(_ x: ArraySlice<Float>) -> Double {
    let sum = x.reduce(0.0) { $0 + Double($1) * Double($1) }
    return 10 * log10(max(sum / Double(max(x.count, 1)), 1e-30))
}

private func correlation(_ a: ArraySlice<Float>, _ b: ArraySlice<Float>) -> Double {
    var ab = 0.0, aa = 0.0, bb = 0.0
    for (x, y) in zip(a, b) {
        ab += Double(x) * Double(y)
        aa += Double(x) * Double(x)
        bb += Double(y) * Double(y)
    }
    return aa > 0 && bb > 0 ? ab / (aa * bb).squareRoot() : 0
}

@Suite struct HallReverbTests {
    /// Broadband noise loses some treble to the damping: the wet is a little under the input, never over it.
    @Test func testWhiteNoiseWetLevelStaysNearTheInputAtAnyDecay() {
        let count = Int(24 * fs)
        let left = noise(count, seed: 1), right = noise(count, seed: 2)
        let input = 0.5 * (rmsDb(left[...]) + rmsDb(right[...]))
        for (decay, damping) in [(Float(1.5), Float(6_000)), (4.5, 4_000), (4.5, 8_000), (8, 3_000)] {
            let hall = HallReverb(sampleRate: fs, seed: 7)
            hall.set(decayS: decay, dampingHz: damping, preDelayMs: 24, mix: 1)
            let out = run(hall, left, right)
            let settle = Int(Double(decay) * 1.5 * fs)
            let wet = 0.5 * (rmsDb(out.left[settle...]) + rmsDb(out.right[settle...]))
            print(String(format: "HALL decay %.1f s damping %.0f Hz: wet %.2f dB re input", decay, damping, wet - input))
            #expect(wet - input <= 1 && wet - input >= -6, "decay \(decay) damping \(damping): wet \(wet - input) dB re input")
        }
    }

    @Test func testMonoAndTonalInputsLandNearTheInputLevel() {
        let count = Int(16 * fs)
        let mono = noise(count, seed: 41)
        let hall = HallReverb(sampleRate: fs, seed: 7)
        hall.set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 1)
        let out = run(hall, mono, mono)
        let settle = Int(6 * fs)
        let monoWet = 0.5 * (rmsDb(out.left[settle...]) + rmsDb(out.right[settle...])) - rmsDb(mono[...])
        print(String(format: "HALL mono noise: wet %.2f dB re input", monoWet))
        #expect(monoWet <= 1 && monoWet >= -6, "mono noise: wet \(monoWet) dB re input")
        for (decay, damping) in [(Float(4.5), Float(4_000)), (2.8, 3_500), (5.5, 3_500)] {
            var levels: [Double] = []
            for hz in stride(from: 200.0, through: 3_000, by: 37) {
                let sine = (0..<count).map { Float(0.3 * sin(2 * Double.pi * hz * Double($0) / fs)) }
                let h = HallReverb(sampleRate: fs, seed: 7)
                h.set(decayS: decay, dampingHz: damping, preDelayMs: 24, mix: 1)
                let o = run(h, sine, sine)
                levels.append(0.5 * (rmsDb(o.left[settle...]) + rmsDb(o.right[settle...])) - rmsDb(sine[...]))
            }
            let mean = 10 * log10(levels.map { pow(10, $0 / 10) }.reduce(0, +) / Double(levels.count))
            print(String(format: "HALL sines 200–3000 Hz, decay %.1f s damping %.0f Hz: power mean %.2f dB, min %.1f, max %.1f",
                         decay, damping, mean, levels.min() ?? 0, levels.max() ?? 0))
            #expect(abs(mean) <= 1.5, "sines, decay \(decay): mean wet \(mean) dB re input")
        }
    }

    @Test func testDecayFollowsT60() {
        for decay in [Float(2.5), 4.5, 6] {
            let hall = HallReverb(sampleRate: fs, seed: 3)
            hall.set(decayS: decay, dampingHz: 12_000, preDelayMs: 20, mix: 1, sendHighpassHz: 20)
            var left = [Float](repeating: 0, count: Int(Double(decay) * 1.5 * fs))
            left[0] = 1
            let out = run(hall, left, left)
            // Level of 100 ms windows between 0.3 s and 0.3 s + T60/2, least-squares slope in dB per second.
            var xs: [Double] = [], ys: [Double] = []
            var t = 0.3
            while t + 0.1 <= 0.3 + Double(decay) / 2 {
                let a = Int(t * fs), b = Int((t + 0.1) * fs)
                xs.append(t + 0.05)
                ys.append(0.5 * (rmsDb(out.left[a..<b]) + rmsDb(out.right[a..<b])))
                t += 0.1
            }
            let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
            var num = 0.0, den = 0.0
            for i in 0..<xs.count {
                num += (xs[i] - mx) * (ys[i] - my)
                den += (xs[i] - mx) * (xs[i] - mx)
            }
            let measured = -60 / (num / den)
            #expect(abs(measured - Double(decay)) <= 0.2 * Double(decay), "T60 \(decay) s measured \(measured) s")
        }
    }

    @Test func testTailIsWideForAMonoInput() {
        let count = Int(12 * fs)
        let mono = noise(count, seed: 9)
        let hall = HallReverb(sampleRate: fs, seed: 5)
        hall.set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 1)
        let out = run(hall, mono, mono)
        let r = correlation(out.left[Int(4 * fs)...], out.right[Int(4 * fs)...])
        #expect(abs(r) < 0.3, "left/right correlation of the wet tail: \(r)")
    }

    /// A low note reaches both sides without anti-phase below the bass crossover; high notes stay spread.
    @Test func testLowNotesStayInPhaseAndHighNotesSpread() {
        let count = Int(3 * fs)
        func wetCorrelation(_ hz: Double, crossover: Float) -> Double {
            let hall = HallReverb(sampleRate: fs, seed: 5)
            hall.set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 1, bassCrossoverHz: crossover)
            let x = (0..<count).map { Float(0.2 * sin(2 * Double.pi * hz * Double($0) / fs)) }
            let out = run(hall, x, x)
            return correlation(out.left[Int(2 * fs)...], out.right[Int(2 * fs)...])
        }
        let crossover = HallReverb.defaultBassCrossoverHz
        for c: Float in [0, 120, crossover, 350] {
            let bands = [(50.0, 100.0), (100, 150), (150, 200), (200, 300), (300, 500)].map { band -> String in
                let rs = stride(from: band.0, to: band.1, by: 5).map { wetCorrelation($0, crossover: c) }
                return "\(Int(band.0))–\(Int(band.1)) Hz min \(String(format: "%.2f", rs.min() ?? 0)) mean \(String(format: "%.2f", rs.reduce(0, +) / Double(rs.count)))"
            }
            print("HALL crossover \(c) Hz, wet L/R correlation of tones: " + bands.joined(separator: "; "))
        }
        // A pure tone's correlation is cos(phase difference): one tone can still land in a deep mode on one side, so
        // the check is on the average per band (bells have many partials). Without the crossover 50–100 Hz averages
        // about −0.3 (anti-phase); with it every band up to 500 Hz averages in phase, the lowest ones clearly.
        func mean(_ from: Double, _ to: Double) -> Double {
            let rs = stride(from: from, to: to, by: 5).map { wetCorrelation($0, crossover: crossover) }
            return rs.reduce(0, +) / Double(rs.count)
        }
        #expect(mean(50, 150) > 0.5, "tones 50–150 Hz: mean correlation \(mean(50, 150))")
        #expect(mean(150, 500) > 0.1, "tones 150–500 Hz: mean correlation \(mean(150, 500))")
        // Spread out: phases all over the circle (mean r near 0, mean |r| near 2/π).
        let high = stride(from: 2_000.0, through: 3_000, by: 50).map { wetCorrelation($0, crossover: crossover) }
        let highMean = high.reduce(0, +) / Double(high.count)
        #expect(abs(highMean) < 0.3, "high tones are not spread: mean r \(highMean)")
    }

    /// Steady tones 60–400 Hz: how much the wet level swings with pitch, per configuration (NOIZE_HALL_SWEEP=1).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOIZE_HALL_SWEEP"] == "1"))
    func testSweepWetLevelAgainstPitch() {
        let configs: [(String, Float, Float, Double)] = [("ER .30 diff .15 mod 0.4", 0.30, 0.15, 0.4), ("ER .30 diff .15 mod 0", 0.30, 0.15, 0),
                                                         ("ER .10 diff .15 mod 0.4", 0.10, 0.15, 0.4), ("ER .10 diff .15 mod 1.0", 0.10, 0.15, 1.0),
                                                         ("ER .10 diff .30 mod 1.0", 0.10, 0.30, 1.0), ("ER 0 diff .15 mod 1.0", 0, 0.15, 1.0),
                                                         ("ER 0 diff 0 mod 1.0", 0, 0, 1.0), ("ER .10 diff .15 mod 2.0", 0.10, 0.15, 2.0)]
        let count = Int(10 * fs)
        for (name, er, diffuse, depth) in configs {
            var levels: [Double] = []
            for hz in stride(from: 60.0, through: 400, by: 7) {
                let hall = HallReverb(sampleRate: fs, seed: 5)
                hall.debugConfigure(reflectionsShare: er, diffuseShare: diffuse, modulationDepthMs: depth)
                hall.set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 1, sendHighpassHz: 20)
                let x = (0..<count).map { Float(0.2 * sin(2 * Double.pi * hz * Double($0) / fs)) }
                let out = run(hall, x, x)
                let wet = 10 * log10(0.5 * (pow(10, rmsDb(out.left[Int(3 * fs)...]) / 10) + pow(10, rmsDb(out.right[Int(3 * fs)...]) / 10)))
                levels.append(wet - rmsDb(x[Int(3 * fs)...]))
            }
            let mean = levels.reduce(0, +) / Double(levels.count)
            let sd = (levels.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(levels.count)).squareRoot()
            print("HALL sweep \(name): mean \(String(format: "%.1f", mean)) dB, sd \(String(format: "%.1f", sd)), min \(String(format: "%.1f", levels.min() ?? 0)), max \(String(format: "%.1f", levels.max() ?? 0))")
        }
    }

    @Test func testNothingArrivesBeforeTheFirstReflectionAndTheSpaceHasNoHole() {
        let hall = HallReverb(sampleRate: fs, seed: 5)
        hall.set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 1, sendHighpassHz: 20)
        var left = [Float](repeating: 0, count: Int(0.3 * fs))
        left[0] = 1
        let out = run(hall, left, left)
        let first = Int(0.007 * fs)
        #expect(out.left[0..<first].allSatisfy { abs($0) < 1e-6 } && out.right[0..<first].allSatisfy { abs($0) < 1e-6 })
        // 10 ms windows from 10 to 200 ms: the level never drops more than 18 dB under the loudest window (no gap
        // between the reflections, the diffused send and the first round of the lines).
        let windows = stride(from: 0.01, to: 0.2, by: 0.01).map { t -> Double in
            let a = Int(t * fs), b = Int((t + 0.01) * fs)
            return 10 * log10(max(0.5 * (pow(10, rmsDb(out.left[a..<b]) / 10) + pow(10, rmsDb(out.right[a..<b]) / 10)), 1e-30))
        }
        let loudest = windows.max() ?? 0
        print("HALL impulse 10 ms windows (dB re loudest): " + windows.map { String(format: "%.0f", $0 - loudest) }.joined(separator: " "))
        #expect(windows.allSatisfy { $0 >= loudest - 18 }, "a 10 ms window is more than 18 dB under the loudest")
    }

    @Test func testMixZeroLeavesTheInputUntouched() {
        let left = noise(Int(fs), seed: 11), right = noise(Int(fs), seed: 12)
        let hall = HallReverb(sampleRate: fs, seed: 1)
        hall.set(decayS: 4.5, dampingHz: 4_000, preDelayMs: 24, mix: 0)
        let out = run(hall, left, right)
        #expect(out.left == left && out.right == right)
    }

    @Test func testBlockSizeDoesNotChangeTheOutputAndResetRestarts() {
        let left = noise(Int(3 * fs), seed: 21), right = noise(Int(3 * fs), seed: 22)
        let a = HallReverb(sampleRate: fs, seed: 4), b = HallReverb(sampleRate: fs, seed: 4)
        for hall in [a, b] { hall.set(decayS: 4, dampingHz: 5_000, preDelayMs: 20, mix: 0.4) }
        let x = run(a, left, right, block: 512)
        let y = run(b, left, right, block: 77)
        #expect(x.left == y.left && x.right == y.right)
        a.reset()
        let z = run(a, left, right, block: 1_024)
        #expect(z.left == x.left && z.right == x.right)
    }

    @Test func testDifferentSeedsGiveDifferentLines() {
        #expect(HallReverb(sampleRate: fs, seed: 1).lineLengths != HallReverb(sampleRate: fs, seed: 2).lineLengths)
    }

    @Test func testSilenceInGivesSilenceOutAfterTheTail() {
        let hall = HallReverb(sampleRate: fs, seed: 6)
        hall.set(decayS: 3, dampingHz: 4_000, preDelayMs: 24, mix: 0.5)
        var left = [Float](repeating: 0, count: Int(0.5 * fs) + hall.tailFrames)
        left[0] = 1
        let out = run(hall, left, left)
        let lastSecond = out.left[(out.left.count - Int(0.5 * fs))...]
        #expect(lastSecond.allSatisfy { $0.isFinite } && rmsDb(lastSecond) < -100, "tail after tailFrames: \(rmsDb(lastSecond)) dB")
    }

    @Test func testBenchmarkHallProcesses60SecondsQuickly() {
        #if DEBUG
        return
        #else
        let count = Int(60 * fs)
        let left = noise(count, seed: 31), right = noise(count, seed: 32)
        var best = Double.infinity
        for _ in 0..<3 {
            let hall = HallReverb(sampleRate: fs, seed: 1)
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            _ = run(hall, left, right)
            best = min(best, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) * 1e-9)
        }
        print(String(format: "BENCH HallReverb %.4f s per 60 s", best))
        #expect(best < 0.08, "HallReverb: \(best) s per 60 s")
        #endif
    }
}
