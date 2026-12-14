import Foundation

// Owner: noize-dsp. Algorithms: docs/04-DSP-NEN-TANG.md, section "Dao động".

/// Sine oscillator with a Double phase in [0, 1) so long tones never drift.
/// The sine itself is an 11th-order polynomial (error < 2e-7, about 2 ns per sample).
public struct SineOsc {
    private let sampleRate: Double
    private var phase: Double
    private var increment: Double = 0

    /// `phase` is in cycles (0…1).
    public init(sampleRate: Double, phase: Float = 0) {
        self.sampleRate = max(sampleRate, 1)
        let p = Double(phase)
        self.phase = p - p.rounded(.down)
    }

    public mutating func setFrequency(_ hz: Float) {
        increment = Double(hz) / sampleRate
    }

    @inline(__always)
    public mutating func next() -> Float {
        let out = SineOsc.sinCycle(phase)
        var p = phase + increment
        if p >= 1 || p < 0 { p -= p.rounded(.down) }
        phase = p
        return out
    }

    /// sin(2π · p) for p in [0, 1), branch-free.
    @inline(__always)
    static func sinCycle(_ p: Double) -> Float {
        // y in [−0.5, 0.5); fold |y| > 0.25 with sin(2π(±0.5 − y)) = sin(2πy) so the argument is in [−π/2, π/2].
        let y = Float(p > 0.5 ? p - 1 : p)
        let a = abs(y)
        let folded = a > 0.25 ? 0.5 - a : a
        let t = Float(2 * Double.pi) * (y < 0 ? -folded : folded)
        let t2 = t * t
        // Taylor series to t^11; truncation error ≤ (π/2)^13 / 13! ≈ 5.7e-8.
        var s: Float = -2.505_210_8e-8
        s = s * t2 + 2.755_731_9e-6
        s = s * t2 - 1.984_127e-4
        s = s * t2 + 8.333_333_3e-3
        s = s * t2 - 0.166_666_67
        s = s * t2 + 1
        return t * s
    }
}

/// Additive synthesis bank for bells, kalimba, music box. Fixed capacity, real-time safe.
///
/// Each partial: recursive rotor at `frequencyHz`, raised-cosine attack of 2 ms starting at sine phase 0,
/// exponential decay with T60 = `decayS`, constant-power pan. `beatHz > 0` uses two sines at f ± beatHz/2,
/// each at half amplitude. Partials above 0.45 × sampleRate are ignored; partials below −90 dB are freed.
///
/// Speed: each partial runs as four SIMD lanes holding four consecutive samples, stepped by a 4ω rotation,
/// so the rotor recurrence is not latency-bound (about 0.6 ns per partial per sample on Apple Silicon).
/// Output does not depend on block size: samples are computed in groups of 4 by partial age, a block that
/// ends inside a group re-reads the same group next time, and renormalisation / freeing happen every 256 samples of age.
public final class PartialBank {
    private struct Slot {
        var c1 = SIMD4<Float>(repeating: 1), s1 = SIMD4<Float>(repeating: 0)
        var c2 = SIMD4<Float>(repeating: 1), s2 = SIMD4<Float>(repeating: 0)
        var cr1: Float = 1, sr1: Float = 0, cr2: Float = 1, sr2: Float = 0   // 4ω rotations
        var amp = SIMD4<Float>(repeating: 0)        // amplitude of each lane (ages 4m … 4m+3)
        var laneDecay = SIMD4<Float>(repeating: 1)  // 1, d, d², d³
        var decay4: Float = 1                       // d⁴
        var ampAnchor: Double = 0                   // exact amplitude at the start of the 256-sample period
        var decay256: Double = 1
        var panL: Float = 0
        var panR: Float = 0
        var age = 0                                 // age of lane 0 of the current group (multiple of 4)
        var offset = 0                              // samples of the current group already output (0…3)
        var beat = false
        var active = false
    }

    /// Partials below −90 dB are released.
    static let releaseAmplitude: Double = 3.162_277_7e-5

    public let capacity: Int
    private let sampleRate: Double
    private let slots: UnsafeMutablePointer<Slot>
    private let ramp: UnsafeMutablePointer<Float>   // raised cosine, padded with 1 to a multiple of 4
    private let rampLength: Int                     // samples of attack, rounded up to a multiple of 4
    private var active = 0

    public init(capacity: Int, sampleRate: Double) {
        self.capacity = max(capacity, 1)
        self.sampleRate = max(sampleRate, 1)
        slots = UnsafeMutablePointer<Slot>.allocate(capacity: self.capacity)
        slots.initialize(repeating: Slot(), count: self.capacity)
        let attack = max(1, Int((0.002 * self.sampleRate).rounded()))
        rampLength = (attack + 3) / 4 * 4
        ramp = UnsafeMutablePointer<Float>.allocate(capacity: rampLength)
        for i in 0..<rampLength {
            ramp[i] = i < attack ? Float(0.5 - 0.5 * cos(Double.pi * Double(i + 1) / Double(attack))) : 1
        }
    }

    deinit {
        slots.deinitialize(count: capacity)
        slots.deallocate()
        ramp.deallocate()
    }

    /// Real-time safe: writes into a free slot; when full, replaces the weakest partial.
    /// `decayS` is T60; `beatHz > 0` = two sines at f ± beatHz/2, each half amplitude; pan −1…1 constant power.
    public func addPartial(frequencyHz: Float, amplitude: Float, decayS: Float, beatHz: Float, pan: Float) {
        let f = Double(frequencyHz)
        let beat = Double(max(beatHz, 0))
        let limit = 0.45 * sampleRate
        guard f > 0, f + beat / 2 <= limit, amplitude.isFinite, amplitude != 0, decayS.isFinite else { return }
        var index = -1
        var weakest = Float.greatestFiniteMagnitude
        var weakestIndex = 0
        for i in 0..<capacity {
            if !slots[i].active {
                index = i
                break
            }
            let a = abs(slots[i].amp[0])
            if a < weakest {
                weakest = a
                weakestIndex = i
            }
        }
        if index < 0 {
            index = weakestIndex
        } else {
            active += 1
        }
        var slot = Slot()
        if beat > 0 {
            PartialBank.setRotor(frequency: max(f - beat / 2, 0), sampleRate: sampleRate,
                                 c: &slot.c1, s: &slot.s1, cr: &slot.cr1, sr: &slot.sr1)
            PartialBank.setRotor(frequency: f + beat / 2, sampleRate: sampleRate,
                                 c: &slot.c2, s: &slot.s2, cr: &slot.cr2, sr: &slot.sr2)
            slot.beat = true
        } else {
            PartialBank.setRotor(frequency: f, sampleRate: sampleRate,
                                 c: &slot.c1, s: &slot.s1, cr: &slot.cr1, sr: &slot.sr1)
        }
        let t60 = max(Double(decayS), 1e-3)
        let d = pow(10, -3 / (t60 * sampleRate))
        slot.laneDecay = SIMD4<Float>(1, Float(d), Float(d * d), Float(d * d * d))
        slot.decay4 = Float(pow(d, 4))
        slot.decay256 = pow(d, 256)
        slot.ampAnchor = Double(amplitude)
        slot.amp = slot.laneDecay * amplitude
        let gains = Panner.gains(pan: pan)
        slot.panL = gains.left
        slot.panR = gains.right
        slot.active = true
        slots[index] = slot
    }

    /// Adds the bank's output into `left` and `right`.
    public func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        guard frameCount > 0, active > 0 else { return }
        for index in 0..<capacity where slots[index].active {
            var p = slots[index]
            var i = 0
            // Finish a group that the previous block left half-written.
            if p.offset > 0 {
                let v = groupValues(p)
                let take = min(4 - p.offset, frameCount)
                for k in 0..<take {
                    left[k] += v[p.offset + k] * p.panL
                    right[k] += v[p.offset + k] * p.panR
                }
                i = take
                p.offset += take
                if p.offset == 4 {
                    p.offset = 0
                    if !advance(&p) {
                        slots[index] = p
                        continue
                    }
                }
            }
            var alive = true
            while alive && frameCount - i >= 4 {
                if p.age < rampLength {
                    let v = groupValues(p)
                    PartialBank.add(v, p.panL, p.panR, left + i, right + i)
                    i += 4
                    alive = advance(&p)
                    continue
                }
                // Fast path: whole groups up to the next 256-sample boundary.
                let groups = min((256 - (p.age & 255)) / 4, (frameCount - i) / 4)
                let pl = p.panL, pr = p.panR, d4 = p.decay4
                var amp = p.amp
                if p.beat {
                    var c1 = p.c1, s1 = p.s1, c2 = p.c2, s2 = p.s2
                    let cr1 = p.cr1, sr1 = p.sr1, cr2 = p.cr2, sr2 = p.sr2
                    for _ in 0..<groups {
                        let v = (s1 + s2) * amp * 0.5
                        PartialBank.add(v, pl, pr, left + i, right + i)
                        let n1 = c1 * cr1 - s1 * sr1
                        s1 = c1 * sr1 + s1 * cr1
                        c1 = n1
                        let n2 = c2 * cr2 - s2 * sr2
                        s2 = c2 * sr2 + s2 * cr2
                        c2 = n2
                        amp *= d4
                        i += 4
                    }
                    p.c1 = c1; p.s1 = s1; p.c2 = c2; p.s2 = s2
                } else {
                    var c = p.c1, s = p.s1
                    let cr = p.cr1, sr = p.sr1
                    for _ in 0..<groups {
                        let v = s * amp
                        PartialBank.add(v, pl, pr, left + i, right + i)
                        let n = c * cr - s * sr
                        s = c * sr + s * cr
                        c = n
                        amp *= d4
                        i += 4
                    }
                    p.c1 = c; p.s1 = s
                }
                p.amp = amp
                p.age += 4 * groups
                if p.age & 255 == 0 { alive = boundary(&p) }
            }
            // Block ends inside a group: write its first samples, keep the group for next time.
            if alive && i < frameCount {
                let v = groupValues(p)
                let take = frameCount - i
                for k in 0..<take {
                    left[i + k] += v[k] * p.panL
                    right[i + k] += v[k] * p.panR
                }
                p.offset = take
            }
            slots[index] = p
        }
    }

    /// Number of partials currently sounding.
    public var activeCount: Int { active }

    /// Silences and frees every partial (for `SoundGenerator.reset()`).
    public func reset() {
        for i in 0..<capacity { slots[i].active = false }
        active = 0
    }

    // MARK: Private

    /// Lane k starts at angle (k + 1)·ω so the first output sample is sin(ω) (sine phase 0, no click).
    private static func setRotor(frequency: Double, sampleRate: Double, c: inout SIMD4<Float>, s: inout SIMD4<Float>,
                                 cr: inout Float, sr: inout Float) {
        let w = 2 * Double.pi * frequency / sampleRate
        for k in 0..<4 {
            c[k] = Float(cos(Double(k + 1) * w))
            s[k] = Float(sin(Double(k + 1) * w))
        }
        cr = Float(cos(4 * w))
        sr = Float(sin(4 * w))
    }

    /// Output of the current group (4 consecutive samples), attack ramp included.
    @inline(__always)
    private func groupValues(_ p: Slot) -> SIMD4<Float> {
        var v = p.beat ? (p.s1 + p.s2) * p.amp * 0.5 : p.s1 * p.amp
        if p.age < rampLength {
            v *= SIMD4<Float>(ramp[p.age], ramp[p.age + 1], ramp[p.age + 2], ramp[p.age + 3])
        }
        return v
    }

    @inline(__always)
    private static func add(_ v: SIMD4<Float>, _ pl: Float, _ pr: Float,
                            _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        let l = v * pl, r = v * pr
        left[0] += l[0]; left[1] += l[1]; left[2] += l[2]; left[3] += l[3]
        right[0] += r[0]; right[1] += r[1]; right[2] += r[2]; right[3] += r[3]
    }

    /// Steps one group (4 samples). Returns false if the partial was freed.
    @inline(__always)
    private func advance(_ p: inout Slot) -> Bool {
        let n1 = p.c1 * p.cr1 - p.s1 * p.sr1
        p.s1 = p.c1 * p.sr1 + p.s1 * p.cr1
        p.c1 = n1
        if p.beat {
            let n2 = p.c2 * p.cr2 - p.s2 * p.sr2
            p.s2 = p.c2 * p.sr2 + p.s2 * p.cr2
            p.c2 = n2
        }
        p.amp *= p.decay4
        p.age += 4
        return p.age & 255 == 0 ? boundary(&p) : true
    }

    /// Every 256 samples of age: renormalise the rotors, resync the amplitude from the exact Double envelope,
    /// free the partial below −90 dB.
    private func boundary(_ p: inout Slot) -> Bool {
        let k1 = 1.5 - 0.5 * (p.c1 * p.c1 + p.s1 * p.s1)
        p.c1 *= k1
        p.s1 *= k1
        if p.beat {
            let k2 = 1.5 - 0.5 * (p.c2 * p.c2 + p.s2 * p.s2)
            p.c2 *= k2
            p.s2 *= k2
        }
        p.ampAnchor *= p.decay256
        p.amp = p.laneDecay * Float(p.ampAnchor)
        if abs(p.ampAnchor) < PartialBank.releaseAmplitude {
            p.active = false
            active -= 1
            return false
        }
        return true
    }
}

/// Plucked string (Karplus–Strong) with a first-order allpass for the fractional delay, for the tanpura.
/// Plucking while the string still rings re-initialises the delay line and cuts the tail;
/// for overlapping notes use two instances per string.
public final class KarplusStrong {
    private let sampleRate: Double
    private let buffer: UnsafeMutablePointer<Float>
    private let size: Int
    private let mask: Int
    private let maxDelay: Int
    private var writeIndex = 0
    private var delay = 1
    private var eta: Float = 0
    private var gain: Float = 0
    private var previousInput: Float = 0
    private var previousAllpass: Float = 0

    /// `maxDelaySamples ≥ sampleRate / lowestFrequency + 4`.
    public init(maxDelaySamples: Int, sampleRate: Double) {
        self.sampleRate = max(sampleRate, 1)
        var n = 8
        while n < maxDelaySamples + 4 { n <<= 1 }
        size = n
        mask = n - 1
        maxDelay = max(maxDelaySamples, 2)
        buffer = UnsafeMutablePointer<Float>.allocate(capacity: n)
        buffer.initialize(repeating: 0, count: n)
    }

    deinit {
        buffer.deallocate()
    }

    /// Re-initialises the delay line with a filtered noise burst (peak = `amplitude`) and tunes the loop.
    /// `brightness` 0…1 sets the burst lowpass from 500 Hz to 0.45 × sampleRate; `decayS` is the T60 of the fundamental.
    public func pluck(frequencyHz: Float, brightness: Float, decayS: Float, amplitude: Float, rng: inout Rng) {
        let fs = sampleRate
        let minF = fs / Double(min(maxDelay, size - 4) - 1)
        let f = min(max(Double(frequencyHz), minF), 0.45 * fs)
        let d = fs / f - 0.5
        var m = Int((d - 0.1).rounded(.down))
        if m < 1 { m = 1 }
        let fractional = d - Double(m)
        delay = m
        eta = Float((1 - fractional) / (1 + fractional))
        let t60 = max(Double(decayS), 1e-3)
        gain = Float(min(0.999_95, pow(10, -3 / (t60 * f)) / cos(Double.pi * f / fs)))
        previousInput = 0
        previousAllpass = 0
        buffer.update(repeating: 0, count: size)

        // Noise burst of m + 2 samples, lowpassed, mean removed, normalised to `amplitude` peak.
        var lowpass = OnePole()
        let b = Double(min(max(brightness, 0), 1))
        lowpass.setLowpass(cutoffHz: Float(500 + b * (0.45 * fs - 500)), sampleRate: fs)
        let count = m + 2
        let start = writeIndex
        var sum: Float = 0
        for k in 0..<count {
            let v = lowpass.process(rng.bipolar())
            buffer[(start + k) & mask] = v
            sum += v
        }
        let mean = sum / Float(count)
        var peak: Float = 0
        for k in 0..<count {
            let v = buffer[(start + k) & mask] - mean
            buffer[(start + k) & mask] = v
            peak = max(peak, abs(v))
        }
        let scale = peak > 0 ? amplitude / peak : 0
        for k in 0..<count {
            buffer[(start + k) & mask] *= scale
        }
        writeIndex = start + count
    }

    @inline(__always)
    public func next() -> Float {
        let x = buffer[(writeIndex - delay) & mask]
        let ap = eta * x + previousInput - eta * previousAllpass + 1e-20
        let y = gain * 0.5 * (ap + previousAllpass)
        previousInput = x
        previousAllpass = ap
        buffer[writeIndex & mask] = y
        writeIndex += 1
        return y
    }

    /// Silences the string (for `SoundGenerator.reset()`).
    public func reset() {
        buffer.update(repeating: 0, count: size)
        previousInput = 0
        previousAllpass = 0
        gain = 0
        writeIndex = 0
    }
}
