import Foundation
import Testing
@testable import NoizeDSP

/// Primitive của đợt nâng độ thật (noize-sound-algo): bọt van den Doel, va chạm, thân tám mode, trôi 1/f, phản xạ sớm.
@Suite struct AlgoPrimitiveTests {
    static let fs = 48_000.0

    static func renderBubble(radius: Float, rise: Float, seconds: Double = 0.1) -> [Float] {
        let bank = BubbleBank(capacity: 4, sampleRate: fs)
        bank.trigger(radiusMM: radius, amplitude: 0.5, pan: 0, rise: rise, attackMs: 0.3)
        let n = Int(seconds * fs)
        var l = [Float](repeating: 0, count: n), r = [Float](repeating: 0, count: n)
        l.withUnsafeMutableBufferPointer { lp in
            r.withUnsafeMutableBufferPointer { rp in
                bank.render(addingTo: lp.baseAddress!, right: rp.baseAddress!, frameCount: n)
            }
        }
        return l
    }

    /// Tần số từ số lần cắt không đi lên trong [from, to) giây.
    static func zeroCrossingHz(_ x: [Float], from: Double, to: Double) -> Float {
        let a = Int(from * fs), b = Int(to * fs)
        var first = -1, last = -1, count = 0
        for i in (a + 1)..<b where x[i - 1] <= 0 && x[i] > 0 {
            if first < 0 { first = i } else { count += 1 }
            last = i
        }
        guard count > 0 else { return 0 }
        return Float(Double(count) * fs / Double(last - first))
    }

    static func rms(_ x: [Float], from: Double, to: Double) -> Float {
        let s = x[Int(from * fs)..<Int(to * fs)]
        return sqrtf(s.reduce(0) { $0 + $1 * $1 } / Float(s.count))
    }

    @Test func testMinnaertFrequencyFollowsRadius() {
        #expect(abs(BubbleBank.minnaertHz(radiusMM: 1) - 3287) < 0.5)
        #expect(abs(BubbleBank.minnaertHz(radiusMM: 3) - 1095.67) < 0.5)
        let d = BubbleBank.dampingPerSecond(frequencyHz: 1000)
        #expect(abs(d - (43 + 0.0014 * powf(1000, 1.5))) < 0.01, "van den Doel damping at 1 kHz: \(d)")
    }

    @Test func testBubbleRingsAtMinnaertPitchAndDecaysAtModelRate() {
        let x = Self.renderBubble(radius: 2, rise: 0)
        let hz = Self.zeroCrossingHz(x, from: 0.002, to: 0.03)
        let f0 = BubbleBank.minnaertHz(radiusMM: 2)
        #expect(abs(hz - f0) <= 0.02 * f0, "bubble 2 mm rings at \(hz) Hz, Minnaert \(f0)")
        let d = BubbleBank.dampingPerSecond(frequencyHz: f0)
        let measured = 20 * log10(Self.rms(x, from: 0.025, to: 0.03) / Self.rms(x, from: 0.005, to: 0.01))
        let expected = 20 * log10(expf(-d * 0.02))
        #expect(abs(measured - expected) < 2, "decay over 20 ms \(measured) dB, model \(expected) dB")
    }

    @Test func testBubblePitchGlidesUpward() {
        let x = Self.renderBubble(radius: 3, rise: 0.5, seconds: 0.08)
        let early = Self.zeroCrossingHz(x, from: 0.002, to: 0.012)
        let late = Self.zeroCrossingHz(x, from: 0.03, to: 0.045)
        #expect(late > early * 1.05, "pitch \(early) Hz → \(late) Hz should rise")
        let flat = Self.renderBubble(radius: 3, rise: 0, seconds: 0.08)
        let lateFlat = Self.zeroCrossingHz(flat, from: 0.03, to: 0.045)
        #expect(abs(lateFlat - Self.zeroCrossingHz(flat, from: 0.002, to: 0.012)) < 0.02 * lateFlat)
    }

    @Test func testPowerLawRadiiStayInRangeAndFavourSmallBubbles() {
        var rng = Rng(seed: 7)
        var small = 0, large = 0
        for _ in 0..<20_000 {
            let r = BubbleBank.powerLawRadius(minMM: 0.5, maxMM: 4, exponent: 2.5, u: rng.uniform())
            #expect(r >= 0.5 && r <= 4.0001)
            if r < 1 { small += 1 } else if r >= 2 { large += 1 }
        }
        #expect(small > 4 * large, "r < 1 mm: \(small), r ≥ 2 mm: \(large)")
    }

    @Test func testImpactRingsAtItsFrequency() {
        let bank = ImpactBank(capacity: 4, sampleRate: Self.fs, seed: 3)
        bank.trigger(frequencyHz: 2000, q: 25, amplitude: 0.5, attackMs: 0.2, decayMs: 3, click: 0.5, pan: 0)
        let n = 8192
        var l = [Float](repeating: 0, count: n), r = [Float](repeating: 0, count: n)
        l.withUnsafeMutableBufferPointer { lp in
            r.withUnsafeMutableBufferPointer { rp in bank.render(addingTo: lp.baseAddress!, right: rp.baseAddress!, frameCount: n) }
        }
        let db = SpectrumAnalyzer.averageMagnitudesDb(l, sampleRate: Self.fs, fftSize: n)
        let binHz = Self.fs / Double(n)
        var best = Int(300 / binHz)
        for k in best..<Int(10_000 / binHz) where db[k] > db[best] { best = k }
        let peak = Float(Double(best) * binHz)
        #expect(abs(peak - 2000) <= 0.03 * 2000, "impact peak at \(peak) Hz")
        #expect(l.allSatisfy { $0.isFinite } && (l.max() ?? 0) > 0.01)
    }

    @Test func testBanksAreBlockSizeIndependent() {
        func run(_ block: Int) -> [Float] {
            let bubbles = BubbleBank(capacity: 8, sampleRate: Self.fs)
            let impacts = ImpactBank(capacity: 8, sampleRate: Self.fs, seed: 11)
            let n = 48_000
            var out = [Float](repeating: 0, count: n), right = [Float](repeating: 0, count: n)
            var pos = 0, next = 0
            out.withUnsafeMutableBufferPointer { lp in
                right.withUnsafeMutableBufferPointer { rp in
                    while pos < n {
                        // Sự kiện ở mốc 64 mẫu tuyệt đối, như engine đặt ở tick điều khiển.
                        let m = min(block, n - pos, next - pos > 0 ? next - pos : block)
                        if pos == next {
                            bubbles.trigger(radiusMM: 1 + Float(next % 7) * 0.4, amplitude: 0.2, pan: 0.3)
                            impacts.trigger(frequencyHz: 900 + Float(next % 5) * 300, q: 3, amplitude: 0.2, attackMs: 0.5,
                                            decayMs: 4, click: 0.2, pan: -0.3)
                            next += 64 * 37
                            continue
                        }
                        bubbles.render(addingTo: lp.baseAddress! + pos, right: rp.baseAddress! + pos, frameCount: m)
                        impacts.render(addingTo: lp.baseAddress! + pos, right: rp.baseAddress! + pos, frameCount: m)
                        pos += m
                    }
                }
            }
            return out
        }
        let a = run(512), b = run(333)
        var diff: Float = 0
        for i in 0..<a.count { diff = max(diff, abs(a[i] - b[i])) }
        #expect(diff < 1e-6, "block size changes bank output by \(diff)")
    }

    @Test func testModalBodyRingsAtItsModesAndFallsSilent() {
        var body = ModalBody()
        body.tune(frequencies: SIMD8(500, 0, 0, 0, 0, 0, 0, 0), q: SIMD8(repeating: 40), gains: SIMD8(1, 0, 0, 0, 0, 0, 0, 0),
                  sampleRate: Self.fs)
        body.strike(amplitude: 1, weights: SIMD8(1, 0, 0, 0, 0, 0, 0, 0))
        var x = [Float](repeating: 0, count: 4800)
        for i in 0..<x.count { x[i] = body.process(0) }
        #expect(abs(Self.zeroCrossingHz(x, from: 0, to: 0.05) - 500) < 10)
        #expect(Self.rms(x, from: 0.08, to: 0.1) < Self.rms(x, from: 0, to: 0.02))
        body.silence()
        #expect(abs(body.process(0)) < 1e-12)
    }

    @Test func testFlickerDriftIsCentredSlowAndSeeded() {
        var a = FlickerDrift(seed: 5, tickRate: 1500, shortestPeriodS: 2, octaves: 4)
        var b = FlickerDrift(seed: 5, tickRate: 1500, shortestPeriodS: 2, octaves: 4)
        var c = FlickerDrift(seed: 6, tickRate: 1500, shortestPeriodS: 2, octaves: 4)
        var sum = 0.0, sq = 0.0, maxStep: Float = 0, same = true, differs = false
        var last = a.next()
        _ = b.next()
        _ = c.next()
        let n = 1500 * 600
        for _ in 0..<n {
            let v = a.next()
            if b.next() != v { same = false }
            if c.next() != v { differs = true }
            sum += Double(v)
            sq += Double(v * v)
            maxStep = max(maxStep, abs(v - last))
            last = v
        }
        let mean = sum / Double(n), std = (sq / Double(n) - mean * mean).squareRoot()
        #expect(same && differs)
        #expect(abs(mean) < 0.15, "mean \(mean)")
        #expect(std > 0.25 && std < 0.75, "std \(std)")
        #expect(maxStep < 0.01, "drift jumps \(maxStep) per tick")
    }

    @Test func testEarlyReflectionsAddDelayedTapsOnly() {
        let er = EarlyReflections(sampleRate: Self.fs, seed: 2, sizeMs: 20, dampingHz: 6000, mix: 0.4)
        let n = 4800
        var l = [Float](repeating: 0, count: n), r = [Float](repeating: 0, count: n)
        l[0] = 1
        r[0] = 1
        l.withUnsafeMutableBufferPointer { lp in
            r.withUnsafeMutableBufferPointer { rp in er.process(left: lp.baseAddress!, right: rp.baseAddress!, frameCount: n) }
        }
        let late = Int(0.03 * Self.fs)
        #expect(l[late...].allSatisfy { abs($0) < 1e-6 }, "taps end within size + jitter")
        let tapsL = l[1..<late].reduce(0) { $0 + abs($1) }, tapsR = r[1..<late].reduce(0) { $0 + abs($1) }
        #expect(tapsL > 0.05 && tapsR > 0.05, "both sides get reflections (\(tapsL), \(tapsR))")
        #expect(l[1..<late] != r[1..<late], "left and right taps differ")
    }
}
