// Owner: noize-dsp. Spec: docs/04-DSP-NEN-TANG.md section "Analysis", docs/04b "Bộ đo dùng trong test".
import AVFoundation
import Foundation
import Testing
@testable import NoizeDSP

private let fs = 48_000.0

private func sine(_ hz: Double, amplitude: Float, seconds: Double, sampleRate: Double = fs, phase: Double = 0) -> [Float] {
    let n = Int(seconds * sampleRate)
    return (0..<n).map { amplitude * Float(sin(2 * Double.pi * hz * Double($0) / sampleRate + phase)) }
}

private func whiteNoise(seconds: Double, seed: UInt64) -> [Float] {
    var noise = WhiteNoise(seed: seed)
    return (0..<Int(seconds * fs)).map { _ in noise.next() }
}

/// Generator that counts blocks and writes its block index.
private final class BlockCounter: SoundGenerator {
    var blocks = 0
    func setParameter(_ key: String, value: Float) {}
    func reset() {}
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: Float(blocks), count: frameCount)
        right.update(repeating: -Float(blocks), count: frameCount)
        blocks += 1
    }
}

@Suite struct SpectrumAnalyzerTests {
    @Test func testSineAtBinCentreReadsItsAmplitude() {
        let size = 4096
        let analyzer = SpectrumAnalyzer(fftSize: size)
        let x = sine(100 * fs / Double(size), amplitude: 0.5, seconds: 0.2)
        let mags = x.withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
        #expect(mags.count == size / 2)
        #expect(abs(mags[100] + 6.02) <= 0.5, "\(mags[100]) dB")
        #expect(mags[0] == -180)
        #expect(mags[300] < -100)
    }

    @Test func testLogBandsReturn64ValuesInRange() {
        let analyzer = SpectrumAnalyzer(fftSize: 2048)
        let x = whiteNoise(seconds: 0.1, seed: 1)
        let mags = x.withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
        let bands = analyzer.logBands(mags, count: 64, minHz: 20, maxHz: 20_000, sampleRate: fs)
        #expect(bands.count == 64)
        #expect(bands.allSatisfy { $0 >= -90 && $0 <= 0 })
        let silence = [Float](repeating: 0, count: 2048)
        let quiet = silence.withUnsafeBufferPointer { analyzer.magnitudesDb($0.baseAddress!) }
        #expect(analyzer.logBands(quiet, count: 64, minHz: 20, maxHz: 20_000, sampleRate: fs).allSatisfy { $0 == -90 })
    }

    @Test func testAverageMagnitudesOfWhiteNoiseAreFlat() {
        let x = whiteNoise(seconds: 30, seed: 2)
        let avg = SpectrumAnalyzer.averageMagnitudesDb(x, sampleRate: fs, fftSize: 4096)
        #expect(avg.count == 2048)
        let low = avg[20..<200].reduce(0, +) / 180
        let high = avg[1200..<1800].reduce(0, +) / 600
        #expect(abs(low - high) < 0.5)
    }

    @Test func testCentroidOctaveBandsAndPeakFrequency() {
        let tone = sine(1000, amplitude: 1, seconds: 5)
        #expect(abs(SpectrumAnalyzer.centroidHz(tone, sampleRate: fs) - 1000) < 20)
        let bands = SpectrumAnalyzer.octaveBandLevelsDb(tone, sampleRate: fs)
        #expect(bands.count == 10)
        #expect(abs(bands[5]) < 0.5, "1 kHz band \(bands[5])")
        #expect(bands[3] < -40 && bands[8] < -40)
        var pink = PinkNoise(seed: 1)
        let p = (0..<1_440_000).map { _ in pink.next() }
        let pinkBands = SpectrumAnalyzer.octaveBandLevelsDb(p, sampleRate: fs)
        let middle = Array(pinkBands[1...8])
        #expect((middle.max() ?? 0) - (middle.min() ?? 0) < 2, "pink octave bands \(middle)")
        let odd = sine(440.37, amplitude: 0.3, seconds: 2)
        let f = SpectrumAnalyzer.peakFrequencyHz(odd, sampleRate: fs, nearHz: 440, searchHz: 10)
        #expect(abs(f - 440.37) < 0.01, "peak \(f)")
    }
}

@Suite struct LoudnessTests {
    @Test func testFullScaleSineReadsZeroOnBothChannelsAndMinus3OnOne() {
        let x = sine(1000, amplitude: 1, seconds: 5)
        let both = Loudness.kWeightedDb(left: x, right: x, sampleRate: fs)
        #expect(abs(both) <= 0.1, "both \(both)")
        let one = Loudness.kWeightedDb(left: x, right: [Float](repeating: 0, count: x.count), sampleRate: fs)
        #expect(abs(one + 3.01) <= 0.1, "one \(one)")
        let x44 = sine(1000, amplitude: 1, seconds: 5, sampleRate: 44_100)
        #expect(abs(Loudness.kWeightedDb(left: x44, right: x44, sampleRate: 44_100)) <= 0.1)
        let silence = [Float](repeating: 0, count: 48_000)
        #expect(Loudness.kWeightedDb(left: silence, right: silence, sampleRate: fs) == -.infinity)
    }

    @Test func testGatingIgnoresSilentStretches() {
        let tone = sine(1000, amplitude: 0.1, seconds: 3)
        let gapped = tone + [Float](repeating: 0, count: 480_000)
        let a = Loudness.kWeightedDb(left: tone, right: tone, sampleRate: fs)
        let b = Loudness.kWeightedDb(left: gapped, right: gapped, sampleRate: fs)
        // Only the three 400 ms blocks straddling the end of the tone pass the gates (about −0.2 dB);
        // without gating 10 s of silence would pull the level down by about 6.4 dB.
        #expect(abs(a - b) < 0.5, "\(a) vs \(b)")
    }
}

@Suite struct SignalStatsTests {
    @Test func testBasicStatistics() {
        let x = sine(1000, amplitude: 1, seconds: 1)
        #expect(abs(SignalStats.rmsDb(x) + 3.0103) < 0.01)
        #expect(abs(SignalStats.peak(x) - 1) < 1e-3)
        #expect(abs(SignalStats.dcOffset(x)) < 1e-4)
        #expect(abs(SignalStats.dcOffset(x.map { $0 + 0.25 }) - 0.25) < 1e-4)
        #expect(abs(SignalStats.maxSampleJump(x) - Float(2 * Double.pi * 1000 / fs)) < 1e-3)
        #expect(SignalStats.rmsDb([]) == -.infinity)
    }

    @Test func testGatedRmsIgnoresSilence() {
        let noise = whiteNoise(seconds: 1, seed: 3)
        let padded = noise + [Float](repeating: 0, count: 192_000)
        let gated = SignalStats.gatedRmsDb(left: padded, right: padded, sampleRate: fs)
        #expect(abs(gated + 20) < 0.3, "gated \(gated)")
        #expect(SignalStats.rmsDb(padded) < -26)
    }

    @Test func testEnvelopeAndOnsetsFindBursts() {
        var x = whiteNoise(seconds: 5, seed: 4).map { $0 * 0.01 }    // −60 dBFS floor
        var expected: [Int] = []
        for k in 0..<9 {
            let start = 24_000 + k * 24_000 + k * 37   // every 0.5 s, slightly irregular
            expected.append(start)
            for i in 0..<480 { x[start + i] += 0.5 * Float(sin(Double(i) * 0.3)) }
        }
        let env = SignalStats.envelopeDb(x, sampleRate: fs, windowMs: 5)
        #expect(env.count == 1000)
        let found = SignalStats.onsets(envelopeDb: env, windowMs: 5, riseDb: 20, minGapMs: 100)
        #expect(found.count == expected.count, "onsets \(found)")
        for (f, e) in zip(found, expected) {
            #expect(abs(f * 240 - e) <= 240)
        }
        let merged = SignalStats.onsets(envelopeDb: env, windowMs: 5, riseDb: 20, minGapMs: 600)
        #expect(merged.count < found.count)
    }

    @Test func testBandEnergyFraction() {
        let tone = sine(1000, amplitude: 0.5, seconds: 2)
        #expect(SignalStats.bandEnergyFraction(tone, sampleRate: fs, lowHz: 900, highHz: 1100) > 0.99)
        let noise = whiteNoise(seconds: 10, seed: 5)
        let half = SignalStats.bandEnergyFraction(noise, sampleRate: fs, lowHz: 20, highHz: 10_000)
        #expect(abs(half - 0.5) < 0.02, "fraction \(half)")
    }

    @Test func testCrossCorrelationFftMatchesDirectSums() {
        var rng = Rng(seed: 8)
        let a = (0..<300).map { _ in rng.bipolar() }
        let b = (0..<700).map { _ in rng.bipolar() }
        let full = a.withUnsafeBufferPointer { ab in b.withUnsafeBufferPointer { bb in Correlation.full(ab, bb) } }
        #expect(full.count == 999)
        var worst: Float = 0
        for lag in -(a.count - 1)...(b.count - 1) {
            var direct: Float = 0
            for i in 0..<a.count where i + lag >= 0 && i + lag < b.count { direct += a[i] * b[i + lag] }
            worst = max(worst, abs(direct - full[lag + a.count - 1]))
        }
        #expect(worst < 1e-3, "worst \(worst)")
    }

    @Test func testMaxNormalizedCrossCorrelation() {
        let x = whiteNoise(seconds: 1, seed: 6)
        #expect(abs(SignalStats.maxNormalizedCrossCorrelation(x, x, maxLag: 0) - 1) < 1e-5)
        let delayed = [Float](repeating: 0, count: 100) + Array(x[0..<(x.count - 100)])
        #expect(SignalStats.maxNormalizedCrossCorrelation(x, delayed, maxLag: 200) > 0.999)
        #expect(SignalStats.maxNormalizedCrossCorrelation(x, delayed, maxLag: 50) < 0.05)
        #expect(SignalStats.maxNormalizedCrossCorrelation(x, x.map { -$0 }, maxLag: 0) > 0.999)
        let y = whiteNoise(seconds: 1, seed: 7)
        #expect(SignalStats.maxNormalizedCrossCorrelation(x, y, maxLag: 10) < 0.05)
        // Long template search goes through the FFT path.
        let long = whiteNoise(seconds: 20, seed: 9)
        let template = Array(long[300_000..<396_000])
        let found = SignalStats.maxNormalizedCrossCorrelation(template, long, maxLag: long.count)
        #expect(found > 0.999)
        let unrelated = SignalStats.maxNormalizedCrossCorrelation(Array(y[0..<48_000]), long, maxLag: long.count)
        #expect(unrelated < 0.05, "unrelated \(unrelated)")
    }

    @Test func testLiteralRepeatMaxDetectsLoops() {
        let loop = whiteNoise(seconds: 5, seed: 10)
        var looped: [Float] = []
        while looped.count < 1_920_000 { looped += loop }
        #expect(SignalStats.literalRepeatMax(looped, sampleRate: fs) > 0.98)
        let fresh = whiteNoise(seconds: 40, seed: 11)
        #expect(SignalStats.literalRepeatMax(fresh, sampleRate: fs) < 0.15)
        #expect(SignalStats.literalRepeatMax(Array(fresh[0..<48_000]), sampleRate: fs) == 0)
    }

    @Test func testNarrowPeakRunMeasuresSteadyTone() {
        var x = whiteNoise(seconds: 10, seed: 12)
        let tone = sine(1000, amplitude: 0.05, seconds: 3)
        for i in 0..<tone.count { x[144_000 + i] += tone[i] }
        let run = SignalStats.narrowPeakRun(x, sampleRate: fs, lowHz: 300, highHz: 3000)
        #expect(abs(run - 3) < 0.35, "run \(run)")
        let none = SignalStats.narrowPeakRun(whiteNoise(seconds: 10, seed: 13), sampleRate: fs, lowHz: 300, highHz: 3000)
        #expect(none < 0.5, "noise run \(none)")
        #expect(SignalStats.narrowPeakRun(x, sampleRate: fs, lowHz: 3000, highHz: 6000) < 0.5)
    }
}

@Suite struct HarnessAndFileTests {
    @Test func testRenderHarnessRendersExactLengthAndCallsOnBlock() {
        let generator = BlockCounter()
        var seen: [Int] = []
        let out = RenderHarness.render(generator, sampleRate: fs, seconds: 1, blockSize: 512) { seen.append($0) }
        #expect(out.left.count == 48_000 && out.right.count == 48_000)
        #expect(seen == Array(0..<94))
        #expect(out.left[47_999] == 93 && out.right[0] == 0 && out.right[512] == -1)
        let other = RenderHarness.render(BlockCounter(), seconds: 0.5)
        #expect(other.left.count == 24_000)
    }

    @Test func testWavWriterRoundTripsThroughAVAudioFile() throws {
        let rate = 44_100.0
        var a = WhiteNoise(seed: 1), b = PinkNoise(seed: 2)
        var left = (0..<22_050).map { _ in a.next() * 5 }
        let right = (0..<22_050).map { _ in b.next() }
        left[0] = 1.5   // clamps to 1
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("noize-dsp-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try WavWriter.write(left: left, right: right, sampleRate: rate, to: url)
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
        #expect(file.fileFormat.sampleRate == rate)
        #expect(file.fileFormat.channelCount == 2)
        #expect(file.length == 22_050)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 22_050))
        try file.read(into: buffer)
        let channels = try #require(buffer.int16ChannelData)
        var worst: Float = 0
        for i in 0..<22_050 {
            let l = Float(channels[0][i]) / 32_767, r = Float(channels[1][i]) / 32_767
            worst = max(worst, abs(l - min(max(left[i], -1), 1)), abs(r - right[i]))
        }
        #expect(worst <= 1 / 32_767, "worst \(worst)")
    }
}
