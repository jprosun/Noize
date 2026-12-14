import Foundation

/// Benchmark kernels for PrimitivesTests (docs/04-DSP: each primitive load renders 60 s of stereo).
/// They live inside NoizeDSP so the measurement matches the engines, which are in the same module and get
/// the primitives inlined; called from the test target the same loops would pay a function call per sample.
/// Internal, test-only. Each returns the elapsed time of the measured loop.
enum PrimitiveBenchmarks {
    static let blockSize = 512

    private static func blocks(_ sampleRate: Double, _ seconds: Double) -> Int {
        Int(sampleRate * seconds) / blockSize
    }

    /// Runs `body` with two zeroed 512-frame buffers and returns its duration.
    private static func measure(_ body: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>) -> Void) -> Duration {
        let l = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: blockSize)
        l.initialize(repeating: 0, count: blockSize)
        r.initialize(repeating: 0, count: blockSize)
        defer { l.deallocate(); r.deallocate() }
        return ContinuousClock().measure { body(l, r) }
    }

    /// White + pink + brown on each channel (6 generators).
    static func noiseSet(sampleRate: Double, seconds: Double) -> Duration {
        var w1 = WhiteNoise(seed: 1), p1 = PinkNoise(seed: 2), b1 = BrownNoise(seed: 3, sampleRate: sampleRate)
        var w2 = WhiteNoise(seed: 4), p2 = PinkNoise(seed: 5), b2 = BrownNoise(seed: 6, sampleRate: sampleRate)
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                for i in 0..<blockSize {
                    l[i] = w1.next() + p1.next() + b1.next()
                    r[i] = w2.next() + p2.next() + b2.next()
                }
            }
        }
    }

    /// One Biquad per channel over white noise.
    static func biquad(sampleRate: Double, seconds: Double) -> Duration {
        var noise = WhiteNoise(seed: 1)
        var bl = Biquad(), br = Biquad()
        bl.setLowpass(1000, q: 0.7, sampleRate: sampleRate)
        br.setLowpass(1000, q: 0.7, sampleRate: sampleRate)
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                for i in 0..<blockSize {
                    let x = noise.next()
                    l[i] = bl.process(x)
                    r[i] = br.process(x)
                }
            }
        }
    }

    /// One SVF per channel over white noise.
    static func svf(sampleRate: Double, seconds: Double) -> Duration {
        var noise = WhiteNoise(seed: 1)
        var sl = SVF(), sr = SVF()
        sl.set(cutoffHz: 1000, q: 2, sampleRate: sampleRate)
        sr.set(cutoffHz: 1000, q: 2, sampleRate: sampleRate)
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                for i in 0..<blockSize {
                    let x = noise.next()
                    l[i] = sl.process(x).lp
                    r[i] = sr.process(x).bp
                }
            }
        }
    }

    /// PartialBank with `partials` long partials (every other one beating).
    static func partialBank(sampleRate: Double, seconds: Double, partials: Int) -> Duration {
        let bank = PartialBank(capacity: partials, sampleRate: sampleRate)
        for k in 0..<partials {
            bank.addPartial(frequencyHz: 110 * Float(k + 1), amplitude: 0.05, decayS: 600,
                            beatHz: k % 2 == 0 ? 0 : 0.7, pan: Float(k % 3) - 1)
        }
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                bank.render(addingTo: l, right: r, frameCount: blockSize)
            }
        }
    }

    /// One plucked string, copied to both channels.
    static func karplusStrong(sampleRate: Double, seconds: Double) -> Duration {
        let ks = KarplusStrong(maxDelaySamples: Int(sampleRate / 50) + 4, sampleRate: sampleRate)
        var rng = Rng(seed: 1)
        ks.pluck(frequencyHz: 110, brightness: 0.5, decayS: 600, amplitude: 0.5, rng: &rng)
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                for i in 0..<blockSize {
                    let v = ks.next()
                    l[i] = v
                    r[i] = v
                }
            }
        }
    }

    /// FDNReverb with all 8 lines, stereo white noise in.
    static func fdnReverb(sampleRate: Double, seconds: Double) -> Duration {
        var a = WhiteNoise(seed: 1), b = WhiteNoise(seed: 2)
        let reverb = FDNReverb(sampleRate: sampleRate, seed: 1)
        reverb.set(size: 1, decayS: 3, damping: 0.5, mix: 0.4)
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                for i in 0..<blockSize {
                    (l[i], r[i]) = reverb.process(a.next(), b.next())
                }
            }
        }
    }

    /// `count` SineOsc summed into each channel.
    static func sineOsc(sampleRate: Double, seconds: Double, count: Int) -> Duration {
        let oscillators = UnsafeMutablePointer<SineOsc>.allocate(capacity: count)
        defer { oscillators.deinitialize(count: count); oscillators.deallocate() }
        for k in 0..<count {
            var osc = SineOsc(sampleRate: sampleRate, phase: Float(k) / Float(count))
            osc.setFrequency(110 * Float(k + 1))
            (oscillators + k).initialize(to: osc)
        }
        return measure { l, r in
            for _ in 0..<blocks(sampleRate, seconds) {
                for i in 0..<blockSize {
                    var sum: Float = 0
                    for k in 0..<count { sum += oscillators[k].next() }
                    l[i] = sum
                    r[i] = sum
                }
            }
        }
    }
}
