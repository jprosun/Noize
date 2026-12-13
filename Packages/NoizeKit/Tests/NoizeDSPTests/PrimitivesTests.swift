// Owner: noize-dsp. Thresholds: docs/04-DSP-NEN-TANG.md, "Bộ test bắt buộc cho primitives".
import Foundation
import Testing
@testable import NoizeDSP

private let fs = 48_000.0
private let sixtySeconds = 2_880_000

// MARK: Helpers

/// Fills `count` samples from a closure.
private func generate(_ count: Int, _ next: () -> Float) -> [Float] {
    var out = [Float](repeating: 0, count: count)
    for i in 0..<count { out[i] = next() }
    return out
}

/// Steady-state gain in dB of `process` for a unit sine at `hz` (1 s, measured on the second half).
private func sineGainDb(_ hz: Double, sampleRate: Double = fs, _ process: (Float) -> Float) -> Float {
    let n = Int(sampleRate)
    var sumIn = 0.0
    var sumOut = 0.0
    for i in 0..<n {
        let x = Float(sin(2 * Double.pi * hz * Double(i) / sampleRate))
        let y = process(x)
        if i >= n / 2 {
            sumIn += Double(x) * Double(x)
            sumOut += Double(y) * Double(y)
        }
    }
    return Float(10 * log10(sumOut / sumIn))
}

/// Slope in dB per second of the RMS envelope (10 ms windows) between `from` and `to` seconds.
private func decaySlopeDbPerSecond(_ x: [Float], sampleRate: Double, from: Double, to: Double) -> Double {
    let env = SignalStats.envelopeDb(x, sampleRate: sampleRate, windowMs: 10)
    let i0 = Int(from * 100), i1 = min(env.count - 1, Int(to * 100))
    var xs: [Double] = [], ys: [Double] = []
    for i in i0...i1 {
        xs.append((Double(i) + 0.5) / 100)
        ys.append(Double(env[i]))
    }
    let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
    var num = 0.0, den = 0.0
    for i in 0..<xs.count {
        num += (xs[i] - mx) * (ys[i] - my)
        den += (xs[i] - mx) * (xs[i] - mx)
    }
    return num / den
}

private func within(_ value: Float, _ target: Float, _ tolerance: Float) -> Bool {
    abs(value - target) <= tolerance
}

// MARK: Random

@Suite struct RandomTests {
    @Test func testRngIsDeterministicPerSeed() {
        var a = Rng(seed: 1), b = Rng(seed: 1), c = Rng(seed: 2)
        var same = true, different = false
        for _ in 0..<1000 {
            let x = a.next(), y = b.next(), z = c.next()
            if x != y { same = false }
            if x != z { different = true }
        }
        #expect(same)
        #expect(different)
    }

    @Test func testRngUniformMeanIsHalfAndRangesHold() {
        var rng = Rng(seed: 1)
        var sum = 0.0
        var inRange = true
        for _ in 0..<1_000_000 {
            let u = rng.uniform()
            if !(u >= 0 && u < 1) { inRange = false }
            sum += Double(u)
        }
        #expect(abs(sum / 1_000_000 - 0.5) <= 0.005)
        #expect(inRange)
        var bipolarOK = true, rangeOK = true
        for _ in 0..<100_000 {
            let b = rng.bipolar()
            if !(b >= -1 && b < 1) { bipolarOK = false }
            let r = rng.range(3, 5)
            if !(r >= 3 && r < 5) { rangeOK = false }
        }
        #expect(bipolarOK)
        #expect(rangeOK)
        var hits = 0
        for _ in 0..<100_000 where rng.chance(0.3) { hits += 1 }
        #expect(abs(Double(hits) / 100_000 - 0.3) < 0.01)
    }

    @Test func testRngGaussianHasZeroMeanAndUnitDeviation() {
        var rng = Rng(seed: 1)
        var sum = 0.0, sumSq = 0.0
        let n = 1_000_000
        for _ in 0..<n {
            let g = Double(rng.gaussian())
            sum += g
            sumSq += g * g
        }
        let mean = sum / Double(n)
        let std = (sumSq / Double(n) - mean * mean).squareRoot()
        #expect(abs(mean) <= 0.01)
        #expect(abs(std - 1) <= 0.01)
    }

    @Test func testRngExponentialMeanWithinTwoPercent() {
        var rng = Rng(seed: 1)
        var sum = 0.0
        for _ in 0..<1_000_000 { sum += Double(rng.exponential(mean: 10)) }
        #expect(abs(sum / 1_000_000 - 10) <= 0.2)
    }

    @Test func testFnv1a64AndLayerSeedMatchReferenceValues() {
        // docs/05-DU-LIEU.md, "Seed của lớp".
        #expect(fnv1a64("brown") == 0xEA78_181E_1CF4_8DCF)
        #expect(fnv1a64("pink") == 0xBF30_EC0D_C533_1C0D)
        #expect(fnv1a64("rain_light") == 0xDE02_31DB_F6DA_95A8)
        #expect(fnv1a64("user:3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90") == 0x9E31_0974_FA82_B400)
        #expect(fnv1a64("rain_light") &+ 1 &* 0x9E37_79B9_7F4A_7C15 == 8_951_374_392_796_189_117)
        #expect(fnv1a64("user:3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90") &+ 2 &* 0x9E37_79B9_7F4A_7C15
                == 15_753_588_094_812_007_466)
        #expect(fnv1a64("") == 0xCBF2_9CE4_8422_2325)
    }

    @Test func testRngDeriveIsSplitMixOfSeedPlusIndexTimesGolden() {
        var x: UInt64 = 42 &+ 3 &* 0x9E37_79B9_7F4A_7C15
        #expect(Rng.derive(42, 3) == splitmix64(&x))
        #expect(Rng.derive(42, 0) != Rng.derive(42, 1))
        #expect(Rng.derive(42, 1) != Rng.derive(43, 1))
    }
}

// MARK: Noise

@Suite struct NoiseTests {
    @Test func testWhiteNoiseIsFlatAtMinus20dBFS() {
        var noise = WhiteNoise(seed: 1)
        let x = generate(sixtySeconds) { noise.next() }
        let slope = SpectrumAnalyzer.slopeDbPerOctave(x, sampleRate: fs, fromHz: 100, toHz: 10_000)
        #expect(within(slope, 0, 0.5), "slope \(slope)")
        let rms = SignalStats.rmsDb(x)
        #expect(within(rms, -20, 0.3), "rms \(rms)")
        #expect(SignalStats.peak(x) <= 0.174)
    }

    @Test func testPinkNoiseSlopeIsMinus3dBPerOctave() {
        var noise = PinkNoise(seed: 1)
        let x = generate(sixtySeconds) { noise.next() }
        let slope = SpectrumAnalyzer.slopeDbPerOctave(x, sampleRate: fs, fromHz: 50, toHz: 5000)
        #expect(within(slope, -3, 0.5), "slope \(slope)")
        let rms = SignalStats.rmsDb(x)
        #expect(within(rms, -20, 0.3), "rms \(rms)")
        #expect(abs(SignalStats.dcOffset(x)) < 0.01)
    }

    @Test func testBrownNoiseSlopeIsMinus6dBPerOctave() {
        var noise = BrownNoise(seed: 1)
        let x = generate(sixtySeconds) { noise.next() }
        let slope = SpectrumAnalyzer.slopeDbPerOctave(x, sampleRate: fs, fromHz: 50, toHz: 5000)
        #expect(within(slope, -6, 0.7), "slope \(slope)")
        let rms = SignalStats.rmsDb(x)
        #expect(within(rms, -20, 0.5), "rms \(rms)")
    }

    @Test func testBrownNoiseAt44100KeepsLevel() {
        var noise = BrownNoise(seed: 1, sampleRate: 44_100)
        let x = generate(2_646_000) { noise.next() }
        #expect(within(SignalStats.rmsDb(x), -20, 0.5))
    }

    @Test func testVelvetNoiseHasOneImpulsePerCellAtMinus20dBFS() {
        var noise = VelvetNoise(seed: 1, density: 2000, sampleRate: fs)
        let x = generate(480_000) { noise.next() }
        let impulses = x.filter { $0 != 0 }.count
        #expect(impulses == 20_000)
        #expect(within(SignalStats.rmsDb(x), -20, 0.3))
        noise.setDensity(500)
        let y = generate(480_000) { noise.next() }
        let fewer = y.filter { $0 != 0 }.count
        #expect(abs(fewer - 5000) <= 1)
        #expect(within(SignalStats.rmsDb(y), -20, 0.3))
    }
}

// MARK: Filters

@Suite struct FilterTests {
    @Test func testBiquadLowpassAndHighpassAreMinus3dBAtCutoff() {
        for f in [100.0, 1000, 10_000] {
            var lp = Biquad()
            lp.setLowpass(Float(f), q: 0.7071, sampleRate: fs)
            let gl = sineGainDb(f) { lp.process($0) }
            #expect(within(gl, -3.01, 0.3), "lowpass \(f) Hz: \(gl)")
            var hp = Biquad()
            hp.setHighpass(Float(f), q: 0.7071, sampleRate: fs)
            let gh = sineGainDb(f) { hp.process($0) }
            #expect(within(gh, -3.01, 0.3), "highpass \(f) Hz: \(gh)")
        }
    }

    @Test func testBiquadPeakIsExactAtCentreAndShelvesAreFlat() {
        var peak = Biquad()
        peak.setPeak(1000, q: 1, gainDb: 6, sampleRate: fs)
        #expect(within(sineGainDb(1000) { peak.process($0) }, 6, 0.3))
        var low = Biquad()
        low.setLowShelf(200, gainDb: 6, sampleRate: fs)
        #expect(within(sineGainDb(20) { low.process($0) }, 6, 0.5))
        low.reset()
        #expect(within(sineGainDb(10_000) { low.process($0) }, 0, 0.5))
        var high = Biquad()
        high.setHighShelf(2000, gainDb: -6, sampleRate: fs)
        #expect(within(sineGainDb(16_000) { high.process($0) }, -6, 0.5))
        high.reset()
        #expect(within(sineGainDb(50) { high.process($0) }, 0, 0.5))
        var band = Biquad()
        band.setBandpass(1000, q: 2, sampleRate: fs)
        #expect(within(sineGainDb(1000) { band.process($0) }, 0, 0.1))
        var notch = Biquad()
        notch.setNotch(1000, q: 2, sampleRate: fs)
        #expect(sineGainDb(1000) { notch.process($0) } < -40)
    }

    @Test func testSVFLowpassIsMinus3dBAtCutoff() {
        for f in [100.0, 1000, 10_000] {
            var svf = SVF()
            svf.set(cutoffHz: Float(f), q: 0.7071, sampleRate: fs)
            let g = sineGainDb(f) { svf.process($0).lp }
            #expect(within(g, -3.01, 0.5), "svf \(f) Hz: \(g)")
        }
        var svf = SVF()
        svf.set(cutoffHz: 1000, q: 0.7071, sampleRate: fs)
        #expect(sineGainDb(100) { svf.process($0).hp } < -35)
        svf.reset()
        #expect(within(sineGainDb(1000) { svf.process($0).bp } + 3.01, 0, 0.5))
    }

    @Test func testOnePoleAndDCBlocker() {
        var lp = OnePole()
        lp.setLowpass(cutoffHz: 100, sampleRate: fs)
        #expect(sineGainDb(5000) { lp.process($0) } < -30)
        var hp = OnePole()
        hp.setHighpass(cutoffHz: 100, sampleRate: fs)
        #expect(within(sineGainDb(5000) { hp.process($0) }, 0, 0.2))
        var dc = DCBlocker(sampleRate: fs)
        var out: [Float] = []
        for i in 0..<96_000 {
            let y = dc.process(0.5 + 0.1 * Float(sin(2 * Double.pi * 1000 * Double(i) / fs)))
            if i >= 48_000 { out.append(y) }
        }
        #expect(abs(SignalStats.dcOffset(out)) < 0.001)
        var plain = DCBlocker()
        #expect(plain.process(1) == 1)
    }
}

// MARK: Control

@Suite struct ControlTests {
    @Test func testSmootherReaches63PercentAfterTimeConstant() {
        var s = Smoother(timeMs: 20, sampleRate: fs, initial: 0)
        var y: Float = 0
        for _ in 0..<960 { y = s.next(1) }
        #expect(within(y, 0.632, 0.01))
        for _ in 960..<4416 { y = s.next(1) }
        #expect(y >= 0.99)
        s.snap(0.25)
        #expect(s.current == 0.25)
        #expect(s.next(0.25) == 0.25)
    }

    @Test func testSineOscMatchesSineAndKeepsPhase() {
        var osc = SineOsc(sampleRate: fs)
        osc.setFrequency(1000)
        var maxError: Double = 0
        for n in 0..<48_000 {
            let phase = (Double(n) * 1000 / fs).truncatingRemainder(dividingBy: 1)
            maxError = max(maxError, abs(Double(osc.next()) - sin(2 * Double.pi * phase)))
        }
        #expect(maxError < 1e-6, "max error \(maxError)")
        var quarter = SineOsc(sampleRate: fs, phase: 0.25)
        #expect(within(quarter.next(), 1, 1e-6))
        var lfo = SineLFO(rateHz: 1, sampleRate: fs)
        var peakIndex = 0
        var peakValue: Float = -2
        for n in 0..<48_000 {
            let v = lfo.next()
            if v > peakValue { peakValue = v; peakIndex = n }
        }
        #expect(abs(peakIndex - 12_000) <= 3)
    }

    @Test func testRandomWalkIsSmoothBoundedAndStartsAtHalf() {
        var walk = RandomWalk(seed: 1, sampleRate: fs, minPeriodS: 0.1, maxPeriodS: 1)
        let x = generate(480_000) { walk.next() }
        #expect(x[0] == 0.5)
        #expect(x.allSatisfy { $0 >= 0 && $0 <= 1 })
        #expect(SignalStats.maxSampleJump(x) < 1e-3)
        #expect((x.max() ?? 0) - (x.min() ?? 0) > 0.3)
        var again = RandomWalk(seed: 1, sampleRate: fs, minPeriodS: 0.1, maxPeriodS: 1)
        #expect(generate(480_000) { again.next() } == x)
    }

    @Test func testExpDecayReachesMinus60dBAfterDecayTime() {
        var env = ExpDecay()
        env.trigger(attackMs: 1, decayS: 0.5, peak: 1, sampleRate: fs)
        var values: [Float] = []
        for _ in 0..<96_000 { values.append(env.next()) }
        #expect(within(values[0], 1 / 48, 1e-4))
        #expect(values[47] == 1)
        let atT60 = values[47 + 24_000]
        #expect(atT60 > 0.001 * 0.9 && atT60 < 0.001 * 1.1, "level at T60 \(atT60)")
        #expect(!env.isActive)
        env.trigger(attackMs: 0, decayS: 10, peak: 0.8, sampleRate: fs)
        #expect(env.next() == 0.8)
        env.release(timeMs: 5)
        var last: Float = 1
        for _ in 0..<240 { last = env.next() }
        #expect(last == 0)
        #expect(!env.isActive)
    }

    @Test func testPoissonClockAverageRate() {
        var clock = PoissonClock(seed: 1, sampleRate: fs)
        clock.setRate(10)
        var events = 0
        for _ in 0..<sixtySeconds where clock.tick() { events += 1 }
        #expect(abs(events - 600) <= 75, "events \(events)")
        clock.setRate(0)
        var none = 0
        for _ in 0..<48_000 where clock.tick() { none += 1 }
        #expect(none == 0)
        #expect(clock.nextIntervalSamples() == Int.max)
        var intervals = PoissonClock(seed: 2, sampleRate: fs)
        intervals.setRate(20)
        var total = 0
        for _ in 0..<10_000 { total += intervals.nextIntervalSamples() }
        let mean = Double(total) / 10_000
        #expect(abs(mean - 2400) / 2400 < 0.03, "mean interval \(mean)")
    }
}

// MARK: Oscillators

@Suite struct OscillatorTests {
    @Test func testPartialBankDecaysSixtyDecibelsAtDecayTime() {
        let bank = PartialBank(capacity: 4, sampleRate: fs)
        bank.addPartial(frequencyHz: 440, amplitude: 0.5, decayS: 1, beatHz: 0, pan: 0)
        var l = [Float](repeating: 0, count: 96_000), r = l
        l.withUnsafeMutableBufferPointer { lb in
            r.withUnsafeMutableBufferPointer { rb in
                bank.render(addingTo: lb.baseAddress!, right: rb.baseAddress!, frameCount: 96_000)
            }
        }
        let slope = decaySlopeDbPerSecond(l, sampleRate: fs, from: 0.05, to: 0.9)
        let t60 = -60 / slope
        #expect(abs(t60 - 1) <= 0.05, "T60 \(t60)")
        // Frees itself below −90 dB (amplitude 0.5 → 1.5 s), well before 2 s.
        #expect(bank.activeCount == 0)
    }

    @Test func testPartialBankStartsWithoutClick() {
        let bank = PartialBank(capacity: 4, sampleRate: fs)
        bank.addPartial(frequencyHz: 440, amplitude: 0.5, decayS: 3, beatHz: 0, pan: 0)
        var l = [Float](repeating: 0, count: 4800), r = l
        l.withUnsafeMutableBufferPointer { lb in
            r.withUnsafeMutableBufferPointer { rb in
                bank.render(addingTo: lb.baseAddress!, right: rb.baseAddress!, frameCount: 4800)
            }
        }
        #expect(abs(l[0]) < 1e-3)
        #expect(SignalStats.maxSampleJump([0] + l) <= 0.05)
        #expect(within(SignalStats.peak(l), 0.5 * 0.7071, 0.02))
    }

    @Test func testPartialBankRespectsCapacityAndReplacesWeakest() {
        let bank = PartialBank(capacity: 8, sampleRate: fs)
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 64)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: 64)
        defer { l.deallocate(); r.deallocate() }
        var maxActive = 0
        for k in 0..<200 {
            bank.addPartial(frequencyHz: Float(200 + k), amplitude: 0.1, decayS: 5, beatHz: Float(k % 3), pan: 0)
            l.update(repeating: 0, count: 64)
            r.update(repeating: 0, count: 64)
            bank.render(addingTo: l, right: r, frameCount: 64)
            maxActive = max(maxActive, bank.activeCount)
        }
        #expect(maxActive == 8)
        bank.addPartial(frequencyHz: 30_000, amplitude: 1, decayS: 1, beatHz: 0, pan: 0)   // above 0.45 Fs: ignored
        #expect(bank.activeCount == 8)
        bank.reset()
        #expect(bank.activeCount == 0)
    }

    @Test func testPartialBankBeatAndPan() {
        let bank = PartialBank(capacity: 4, sampleRate: fs)
        bank.addPartial(frequencyHz: 300, amplitude: 0.5, decayS: 60, beatHz: 2, pan: -1)
        let n = 96_000
        var l = [Float](repeating: 0, count: n), r = l
        l.withUnsafeMutableBufferPointer { lb in
            r.withUnsafeMutableBufferPointer { rb in
                bank.render(addingTo: lb.baseAddress!, right: rb.baseAddress!, frameCount: n)
            }
        }
        #expect(SignalStats.peak(r) < 1e-6)
        // Beating at 2 Hz: envelope minima every 0.5 s.
        let env = SignalStats.envelopeDb(l, sampleRate: fs, windowMs: 10)
        let minima = (1..<(env.count - 1)).filter { env[$0] < env[$0 - 1] && env[$0] <= env[$0 + 1] && env[$0] < -30 }
        #expect(minima.count == 4, "minima \(minima)")
    }

    @Test func testKarplusStrongPitchWithinTwoCents() {
        let ks = KarplusStrong(maxDelaySamples: 2000, sampleRate: fs)
        var rng = Rng(seed: 1)
        ks.pluck(frequencyHz: 220, brightness: 0.5, decayS: 4, amplitude: 0.8, rng: &rng)
        let x = generate(96_000) { ks.next() }
        let f = SpectrumAnalyzer.peakFrequencyHz(x, sampleRate: fs, nearHz: 220, searchHz: 20)
        let cents = 1200 * log2(Double(f) / 220)
        #expect(abs(cents) < 2, "pitch \(f) Hz, \(cents) cents")
        #expect(SignalStats.peak(x) <= 0.8 + 1e-4)
    }

    @Test func testKarplusStrongDecaysAtDecayTime() {
        let ks = KarplusStrong(maxDelaySamples: 2000, sampleRate: fs)
        var rng = Rng(seed: 3)
        ks.pluck(frequencyHz: 220, brightness: 0.3, decayS: 1.5, amplitude: 0.8, rng: &rng)
        let x = generate(144_000) { ks.next() }
        let slope = decaySlopeDbPerSecond(x, sampleRate: fs, from: 0.3, to: 1.5)
        let t60 = -60 / slope
        #expect(abs(t60 - 1.5) / 1.5 <= 0.15, "T60 \(t60)")
    }
}

// MARK: Space

@Suite struct SpaceTests {
    @Test func testDelayLineInterpolatesLinearly() {
        let line = DelayLine(maxSamples: 100)
        for i in 0..<10 { line.write(Float(i)) }
        #expect(line.read(delaySamples: 0) == 9)
        #expect(line.read(delaySamples: 2.5) == 6.5)
        #expect(line.read(delaySamples: -3) == 9)
    }

    private func impulseResponse(_ reverb: FDNReverb, seconds: Double) -> (left: [Float], right: [Float]) {
        let n = Int(seconds * fs)
        var l = [Float](repeating: 0, count: n), r = l
        for i in 0..<n {
            let x: Float = i == 0 ? 1 : 0
            (l[i], r[i]) = reverb.process(x, x)
        }
        return (l, r)
    }

    @Test func testFDNReverbDecayTimeMatches() {
        for decay: Float in [0.8, 2] {
            let reverb = FDNReverb(sampleRate: fs, seed: 1)
            reverb.set(size: 0.5, decayS: decay, damping: 0, mix: 1)
            let ir = impulseResponse(reverb, seconds: Double(decay) * 2)
            // Schroeder backward integration, fit −5 … −35 dB.
            let energy = zip(ir.left, ir.right).map { Double($0) * Double($0) + Double($1) * Double($1) }
            var edc = [Double](repeating: 0, count: energy.count)
            var acc = 0.0
            for i in stride(from: energy.count - 1, through: 0, by: -1) {
                acc += energy[i]
                edc[i] = acc
            }
            let total = edc[0]
            let db = edc.map { 10 * log10($0 / total) }
            let t5 = db.firstIndex { $0 <= -5 } ?? 0
            let t35 = db.firstIndex { $0 <= -35 } ?? 0
            let t60 = Double(t35 - t5) / fs * 2
            #expect(abs(t60 - Double(decay)) / Double(decay) <= 0.15, "decay \(decay): T60 \(t60)")
        }
    }

    @Test func testFDNReverbWetIsDecorrelatedAndLevelMatchesDry() {
        let reverb = FDNReverb(sampleRate: fs, seed: 1)
        reverb.set(size: 0.5, decayS: 2, damping: 0.5, mix: 1)
        var a = WhiteNoise(seed: 1), b = WhiteNoise(seed: 2)
        let n = 480_000
        var dry: [Float] = [], wetL: [Float] = [], wetR: [Float] = []
        for i in 0..<n {
            let l = a.next(), r = b.next()
            let (wl, wr) = reverb.process(l, r)
            if i >= 96_000 {
                dry.append(l)
                wetL.append(wl)
                wetR.append(wr)
            }
        }
        let corr = SignalStats.maxNormalizedCrossCorrelation(wetL, wetR, maxLag: 0)
        #expect(corr < 0.5, "L/R correlation \(corr)")
        let difference = SignalStats.rmsDb(wetL) - SignalStats.rmsDb(dry)
        #expect(abs(difference) <= 3, "wet − dry \(difference) dB")
        // Mix 0 is fully dry.
        let dryOnly = FDNReverb(sampleRate: fs, seed: 1)
        dryOnly.set(size: 0.5, decayS: 2, damping: 0.5, mix: 0)
        #expect(dryOnly.process(0.3, -0.2) == (0.3, -0.2))
    }

    @Test func testFDNReverbSizeOnlyChangesBeforePlaying() {
        let reverb = FDNReverb(sampleRate: fs, seed: 1)
        reverb.set(size: 0, decayS: 1, damping: 0.5, mix: 0.5)
        let small = reverb.lineLengths
        reverb.set(size: 1, decayS: 1, damping: 0.5, mix: 0.5)
        let large = reverb.lineLengths
        #expect(large[0] > small[0] * 2)
        _ = reverb.process(1, 1)
        reverb.set(size: 0, decayS: 1, damping: 0.5, mix: 0.5)
        #expect(reverb.lineLengths == large)
        reverb.reset()
        reverb.set(size: 0, decayS: 1, damping: 0.5, mix: 0.5)
        #expect(reverb.lineLengths == small)
    }

    @Test func testPannerIsConstantPower() {
        let centre = Panner.gains(pan: 0)
        #expect(within(centre.left, 0.70711, 1e-4) && within(centre.right, 0.70711, 1e-4))
        let hardLeft = Panner.gains(pan: -1)
        #expect(within(hardLeft.left, 1, 1e-6) && abs(hardLeft.right) < 1e-6)
        for p in stride(from: Float(-1), through: 1, by: 0.1) {
            let g = Panner.gains(pan: p)
            #expect(within(g.left * g.left + g.right * g.right, 1, 1e-5))
        }
    }

    @Test func testSoftClipIsBoundedAndCeilingStaysBelowMinus1dB() {
        var previous: Float = -2
        var previousCeiling: Float = -2
        for i in -20_000...20_000 {
            let x = Float(i) / 100
            let y = SoftClip.process(x)
            #expect(abs(y) <= 1)
            #expect(y >= previous)
            previous = y
            let c = SoftClip.ceiling(x)
            #expect(abs(c) <= 0.891)
            #expect(c >= previousCeiling)
            previousCeiling = c
        }
        #expect(SoftClip.ceiling(0.5) == 0.5)
        #expect(SoftClip.ceiling(-0.69) == -0.69)
        #expect(within(SoftClip.ceiling(0.7001), 0.7001, 1e-5))
        #expect(within(SoftClip.process(0.01), 0.01, 1e-5))
    }
}

// MARK: Robustness and determinism

/// Uses every primitive with control updates every 32 absolute samples; events split the PartialBank render.
private final class CompositeGenerator: SoundGenerator {
    private var white: WhiteNoise, pink: PinkNoise, brown: BrownNoise, velvet: VelvetNoise
    private var lowpass = Biquad(), svf = SVF(), onePole = OnePole(), dc = DCBlocker()
    private var smoother: Smoother, lfo: SineLFO, walk: RandomWalk, envelope = ExpDecay(), clock: PoissonClock
    private var osc: SineOsc
    private var rng: Rng
    private let bank: PartialBank, string: KarplusStrong, delay: DelayLine, reverb: FDNReverb
    private var sampleIndex = 0
    private let seed: UInt64

    init(seed: UInt64) {
        self.seed = seed
        white = WhiteNoise(seed: Rng.derive(seed, 0))
        pink = PinkNoise(seed: Rng.derive(seed, 1))
        brown = BrownNoise(seed: Rng.derive(seed, 2))
        velvet = VelvetNoise(seed: Rng.derive(seed, 3), density: 900, sampleRate: fs)
        smoother = Smoother(timeMs: 20, sampleRate: fs, initial: 0)
        lfo = SineLFO(rateHz: 0.3, sampleRate: fs)
        walk = RandomWalk(seed: Rng.derive(seed, 4), sampleRate: fs / 32, minPeriodS: 0.5, maxPeriodS: 2)
        clock = PoissonClock(seed: Rng.derive(seed, 5), sampleRate: fs)
        clock.setRate(6)
        osc = SineOsc(sampleRate: fs)
        osc.setFrequency(330)
        rng = Rng(seed: Rng.derive(seed, 6))
        bank = PartialBank(capacity: 16, sampleRate: fs)
        string = KarplusStrong(maxDelaySamples: 2000, sampleRate: fs)
        delay = DelayLine(maxSamples: 4800)
        reverb = FDNReverb(sampleRate: fs, seed: seed)
        reverb.set(size: 0.4, decayS: 1.2, damping: 0.4, mix: 0.3)
    }

    func setParameter(_ key: String, value: Float) {}

    func reset() {}

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var segmentStart = 0
        for i in 0..<frameCount {
            if sampleIndex % 32 == 0 {
                let w = walk.next()
                let m = lfo.next()
                lowpass.setLowpass(400 + 3000 * w, q: 0.7 + 0.3 * m, sampleRate: fs)
                svf.set(cutoffHz: 800 + 600 * m, q: 2, sampleRate: fs)
                onePole.setLowpass(cutoffHz: 2000 + 1000 * w, sampleRate: fs)
            }
            if clock.tick() {
                bank.render(addingTo: left + segmentStart, right: right + segmentStart, frameCount: i - segmentStart)
                // Clear nothing: bank adds into samples already written below.
                segmentStart = i
                bank.addPartial(frequencyHz: rng.range(200, 2000), amplitude: 0.1, decayS: rng.range(0.2, 2),
                                beatHz: rng.chance(0.5) ? 1.5 : 0, pan: rng.bipolar())
                envelope.trigger(attackMs: 2, decayS: 0.3, peak: 0.2, sampleRate: fs)
                if rng.chance(0.3) {
                    string.pluck(frequencyHz: rng.range(110, 330), brightness: 0.5, decayS: 1, amplitude: 0.2, rng: &rng)
                }
            }
            let noise = lowpass.process(white.next()) + svf.process(pink.next()).bp + onePole.process(brown.next())
            let level = smoother.next(0.8)
            let tone = osc.next() * envelope.next()
            let x = dc.process(noise * level + tone + 0.3 * velvet.next() + string.next())
            delay.write(x)
            let echo = delay.read(delaySamples: 1000 + 500 * walk.next())
            let (l, r) = reverb.process(x + 0.3 * echo, x)
            left[i] = l
            right[i] = r
            sampleIndex += 1
        }
        bank.render(addingTo: left + segmentStart, right: right + segmentStart, frameCount: frameCount - segmentStart)
        for i in 0..<frameCount {
            left[i] = SoftClip.ceiling(left[i])
            right[i] = SoftClip.ceiling(right[i])
        }
    }
}

@Suite struct DeterminismTests {
    /// Renders with a fixed or random block size sequence.
    private func render(seconds: Double, blocks: (inout Rng) -> Int) -> (left: [Float], right: [Float]) {
        let generator = CompositeGenerator(seed: 1)
        let frames = Int(seconds * fs)
        var l = [Float](repeating: 0, count: frames), r = l
        var sizes = Rng(seed: 99)
        l.withUnsafeMutableBufferPointer { lb in
            r.withUnsafeMutableBufferPointer { rb in
                var offset = 0
                while offset < frames {
                    let n = min(frames - offset, blocks(&sizes))
                    generator.render(left: lb.baseAddress! + offset, right: rb.baseAddress! + offset, frameCount: n)
                    offset += n
                }
            }
        }
        return (l, r)
    }

    @Test func testOutputDoesNotDependOnBlockSize() {
        let reference = render(seconds: 20) { _ in 512 }
        #expect(reference.left.allSatisfy { $0.isFinite })
        #expect(SignalStats.rmsDb(reference.left) > -40)
        for size in [64, 4096] {
            let other = render(seconds: 20) { _ in size }
            #expect(other.left == reference.left && other.right == reference.right, "block \(size)")
        }
        let random = render(seconds: 20) { rng in 1 + Int(rng.uniform() * 4096) }
        #expect(random.left == reference.left && random.right == reference.right, "random blocks")
        let single = render(seconds: 5) { _ in 1 }
        #expect(single.left == Array(reference.left[0..<240_000]), "block 1")
        #expect(single.right == Array(reference.right[0..<240_000]), "block 1")
    }

    @Test func testPrimitivesStayFiniteAtExtremeParameters() {
        var rng = Rng(seed: 7)
        var noise = WhiteNoise(seed: 1)
        var biquads = [Biquad](repeating: Biquad(), count: 7)
        var svf = SVF()
        var allFinite = true
        var maxAbs: Float = 0
        for i in 0..<96_000 {
            let x = noise.next() * 5
            let f = i % 2 == 0 ? Float(0.49 * fs - 1) : rng.range(1, Float(0.5 * fs))
            let q: Float = i % 3 == 0 ? 20 : rng.range(0.05, 20)
            let g = rng.range(-24, 24)
            biquads[0].setLowpass(f, q: q, sampleRate: fs)
            biquads[1].setHighpass(f, q: q, sampleRate: fs)
            biquads[2].setBandpass(f, q: q, sampleRate: fs)
            biquads[3].setNotch(f, q: q, sampleRate: fs)
            biquads[4].setPeak(f, q: q, gainDb: g, sampleRate: fs)
            biquads[5].setLowShelf(f, gainDb: g, sampleRate: fs)
            biquads[6].setHighShelf(f, gainDb: g, sampleRate: fs)
            svf.set(cutoffHz: f, q: q, sampleRate: fs)
            for k in 0..<7 {
                let y = biquads[k].process(x)
                if !y.isFinite { allFinite = false }
            }
            let s = svf.process(x)
            if !(s.lp.isFinite && s.bp.isFinite && s.hp.isFinite) { allFinite = false }
            maxAbs = max(maxAbs, abs(s.lp))
        }
        #expect(allFinite)
        #expect(maxAbs < 1e6)

        for decay: Float in [0.01, 60] {
            var env = ExpDecay()
            let bank = PartialBank(capacity: 8, sampleRate: fs)
            let ks = KarplusStrong(maxDelaySamples: 2400, sampleRate: fs)
            let reverb = FDNReverb(sampleRate: fs, seed: 1)
            var l = [Float](repeating: 0, count: 64), r = l
            var finite = true
            for block in 0..<200 {
                env.trigger(attackMs: 0.01, decayS: decay, peak: 1, sampleRate: fs)
                bank.addPartial(frequencyHz: Float(0.449 * fs), amplitude: 1, decayS: decay, beatHz: 5, pan: 1)
                bank.addPartial(frequencyHz: 20, amplitude: 1, decayS: decay, beatHz: 0, pan: -1)
                ks.pluck(frequencyHz: block % 2 == 0 ? 20 : Float(0.49 * fs), brightness: 1, decayS: decay,
                         amplitude: 1, rng: &rng)
                reverb.set(size: rng.uniform(), decayS: decay, damping: rng.uniform(), mix: rng.uniform())
                for i in 0..<64 { l[i] = 0; r[i] = 0 }
                l.withUnsafeMutableBufferPointer { lb in
                    r.withUnsafeMutableBufferPointer { rb in
                        bank.render(addingTo: lb.baseAddress!, right: rb.baseAddress!, frameCount: 64)
                    }
                }
                for i in 0..<64 {
                    let e = env.next()
                    let k = ks.next()
                    let (a, b) = reverb.process(l[i] + k, r[i] + e)
                    if !(e.isFinite && k.isFinite && a.isFinite && b.isFinite && l[i].isFinite) { finite = false }
                }
            }
            #expect(finite, "decayS \(decay)")
        }
    }
}

// MARK: Benchmarks (Release: tools/swift-test.sh noize-dsp-release -c release --filter Benchmark)

@Suite(.serialized) struct PrimitivesBenchmarkTests {
    /// Release threshold from docs/04-DSP: 60 s of stereo under 0.1 s on Apple Silicon. Debug only reports.
    private func check(_ name: String, _ duration: Duration) {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
        print("[Benchmark] \(name): \(String(format: "%.4f", seconds)) s for 60 s stereo")
        #if !DEBUG
        #expect(seconds < 0.1, "\(name) took \(seconds) s")
        #endif
    }

    private func buffers() -> (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>) {
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 512)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: 512)
        l.initialize(repeating: 0, count: 512)
        r.initialize(repeating: 0, count: 512)
        return (l, r)
    }

    @Test func testNoiseSetBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        var w1 = WhiteNoise(seed: 1), p1 = PinkNoise(seed: 2), b1 = BrownNoise(seed: 3)
        var w2 = WhiteNoise(seed: 4), p2 = PinkNoise(seed: 5), b2 = BrownNoise(seed: 6)
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                for i in 0..<512 {
                    l[i] = w1.next() + p1.next() + b1.next()
                    r[i] = w2.next() + p2.next() + b2.next()
                }
            }
        }
        check("noise set (white + pink + brown per channel)", time)
        #expect(l[0].isFinite)
    }

    @Test func testBiquadBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        var noise = WhiteNoise(seed: 1)
        for i in 0..<512 { l[i] = noise.next(); r[i] = noise.next() }
        var bl = Biquad(), br = Biquad()
        bl.setLowpass(1000, q: 0.7, sampleRate: fs)
        br.setLowpass(1000, q: 0.7, sampleRate: fs)
        var sink: Float = 0
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                for i in 0..<512 {
                    sink += bl.process(l[i]) + br.process(r[i])
                }
            }
        }
        check("Biquad", time)
        #expect(sink.isFinite)
    }

    @Test func testSVFBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        var noise = WhiteNoise(seed: 1)
        for i in 0..<512 { l[i] = noise.next(); r[i] = noise.next() }
        var sl = SVF(), sr = SVF()
        sl.set(cutoffHz: 1000, q: 2, sampleRate: fs)
        sr.set(cutoffHz: 1000, q: 2, sampleRate: fs)
        var sink: Float = 0
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                for i in 0..<512 {
                    sink += sl.process(l[i]).lp + sr.process(r[i]).lp
                }
            }
        }
        check("SVF", time)
        #expect(sink.isFinite)
    }

    @Test func testPartialBankBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        let bank = PartialBank(capacity: 8, sampleRate: fs)
        for k in 0..<8 {
            bank.addPartial(frequencyHz: 220 * Float(k + 1), amplitude: 0.05, decayS: 600, beatHz: 0, pan: 0)
        }
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                bank.render(addingTo: l, right: r, frameCount: 512)
            }
        }
        check("PartialBank 8 partials", time)
        #expect(bank.activeCount == 8)
    }

    @Test func testKarplusStrongBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        let ks = KarplusStrong(maxDelaySamples: 2000, sampleRate: fs)
        var rng = Rng(seed: 1)
        ks.pluck(frequencyHz: 110, brightness: 0.5, decayS: 600, amplitude: 0.5, rng: &rng)
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                for i in 0..<512 {
                    let v = ks.next()
                    l[i] = v
                    r[i] = v
                }
            }
        }
        check("KarplusStrong 1 string", time)
        #expect(l[0].isFinite)
    }

    @Test func testFDNReverbBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        var noise = WhiteNoise(seed: 1)
        for i in 0..<512 { l[i] = noise.next(); r[i] = noise.next() }
        let reverb = FDNReverb(sampleRate: fs, seed: 1)
        reverb.set(size: 1, decayS: 3, damping: 0.5, mix: 0.4)
        var sink: Float = 0
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                for i in 0..<512 {
                    let (a, b) = reverb.process(l[i], r[i])
                    sink += a + b
                }
            }
        }
        check("FDNReverb 8 lines", time)
        #expect(sink.isFinite)
    }

    @Test func testSineOscBenchmark() {
        let (l, r) = buffers()
        defer { l.deallocate(); r.deallocate() }
        var a = SineOsc(sampleRate: fs), b = SineOsc(sampleRate: fs)
        a.setFrequency(220)
        b.setFrequency(330)
        let time = ContinuousClock().measure {
            for _ in 0..<(sixtySeconds / 512) {
                for i in 0..<512 {
                    l[i] = a.next()
                    r[i] = b.next()
                }
            }
        }
        check("SineOsc ×2", time)
        #expect(l[0].isFinite)
    }
}
