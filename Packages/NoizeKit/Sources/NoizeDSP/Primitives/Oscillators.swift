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
        phase += increment
        if phase >= 1 || phase < 0 { phase -= phase.rounded(.down) }
        return out
    }

    /// sin(2π · p) for p in [0, 1).
    @inline(__always)
    static func sinCycle(_ p: Double) -> Float {
        // Fold to y in [−0.25, 0.25] using sin(2π(0.5 − p)) = sin(2πp) and periodicity.
        let y: Double
        if p < 0.25 {
            y = p
        } else if p < 0.75 {
            y = 0.5 - p
        } else {
            y = p - 1
        }
        let t = Float(y * 2 * Double.pi)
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
/// Output does not depend on block size (renormalisation and freeing happen every 256 samples of each partial's age).
public final class PartialBank {
    private struct Slot {
        var c1: Float = 1, s1: Float = 0, cr1: Float = 1, sr1: Float = 0
        var c2: Float = 1, s2: Float = 0, cr2: Float = 1, sr2: Float = 0
        var amp: Float = 0
        var decay: Float = 1
        var ampAnchor: Double = 0
        var decay256: Double = 1
        var panL: Float = 0
        var panR: Float = 0
        var age = 0
        var beat = false
        var active = false
    }

    /// Partials below −90 dB are released.
    static let releaseAmplitude: Double = 3.162_277_7e-5

    public let capacity: Int
    private let sampleRate: Double
    private let slots: UnsafeMutablePointer<Slot>
    private let ramp: UnsafeMutablePointer<Float>
    private let rampLength: Int
    private var active = 0

    public init(capacity: Int, sampleRate: Double) {
        self.capacity = max(capacity, 1)
        self.sampleRate = max(sampleRate, 1)
        slots = UnsafeMutablePointer<Slot>.allocate(capacity: self.capacity)
        slots.initialize(repeating: Slot(), count: self.capacity)
        rampLength = max(1, Int((0.002 * self.sampleRate).rounded()))
        ramp = UnsafeMutablePointer<Float>.allocate(capacity: rampLength)
        for i in 0..<rampLength {
            ramp[i] = Float(0.5 - 0.5 * cos(Double.pi * Double(i + 1) / Double(rampLength)))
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
            let a = abs(slots[i].amp)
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
            let w1 = 2 * Double.pi * max(f - beat / 2, 0) / sampleRate
            let w2 = 2 * Double.pi * (f + beat / 2) / sampleRate
            slot.cr1 = Float(cos(w1)); slot.sr1 = Float(sin(w1))
            slot.cr2 = Float(cos(w2)); slot.sr2 = Float(sin(w2))
            slot.beat = true
        } else {
            let w = 2 * Double.pi * f / sampleRate
            slot.cr1 = Float(cos(w)); slot.sr1 = Float(sin(w))
        }
        let t60 = max(Double(decayS), 1e-3)
        let perSample = pow(10, -3 / (t60 * sampleRate))
        slot.decay = Float(perSample)
        slot.decay256 = pow(perSample, 256)
        slot.ampAnchor = Double(amplitude)
        slot.amp = amplitude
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
            while i < frameCount {
                let n = min(frameCount - i, 256 - (p.age & 255))
                var start = i
                let end = i + n
                if p.age < rampLength {
                    let rampEnd = min(end, i + (rampLength - p.age))
                    var rampIndex = p.age
                    while start < rampEnd {
                        let v = PartialBank.advance(&p) * p.amp * ramp[rampIndex]
                        left[start] += v * p.panL
                        right[start] += v * p.panR
                        p.amp *= p.decay
                        rampIndex += 1
                        start += 1
                    }
                }
                if p.beat {
                    var c1 = p.c1, s1 = p.s1, c2 = p.c2, s2 = p.s2, amp = p.amp
                    let cr1 = p.cr1, sr1 = p.sr1, cr2 = p.cr2, sr2 = p.sr2, d = p.decay
                    let pl = p.panL * 0.5, pr = p.panR * 0.5
                    while start < end {
                        let n1 = c1 * cr1 - s1 * sr1
                        s1 = c1 * sr1 + s1 * cr1
                        c1 = n1
                        let n2 = c2 * cr2 - s2 * sr2
                        s2 = c2 * sr2 + s2 * cr2
                        c2 = n2
                        let v = (s1 + s2) * amp
                        left[start] += v * pl
                        right[start] += v * pr
                        amp *= d
                        start += 1
                    }
                    p.c1 = c1; p.s1 = s1; p.c2 = c2; p.s2 = s2; p.amp = amp
                } else {
                    var c = p.c1, s = p.s1, amp = p.amp
                    let cr = p.cr1, sr = p.sr1, d = p.decay, pl = p.panL, pr = p.panR
                    while start < end {
                        let nc = c * cr - s * sr
                        s = c * sr + s * cr
                        c = nc
                        let v = s * amp
                        left[start] += v * pl
                        right[start] += v * pr
                        amp *= d
                        start += 1
                    }
                    p.c1 = c; p.s1 = s; p.amp = amp
                }
                p.age += n
                i = end
                if p.age & 255 == 0 {
                    // Renormalise the rotors and resync the amplitude from the exact Double envelope.
                    let k1 = 1.5 - 0.5 * (p.c1 * p.c1 + p.s1 * p.s1)
                    p.c1 *= k1; p.s1 *= k1
                    if p.beat {
                        let k2 = 1.5 - 0.5 * (p.c2 * p.c2 + p.s2 * p.s2)
                        p.c2 *= k2; p.s2 *= k2
                    }
                    p.ampAnchor *= p.decay256
                    p.amp = Float(p.ampAnchor)
                    if abs(p.ampAnchor) < PartialBank.releaseAmplitude {
                        p.active = false
                        active -= 1
                        break
                    }
                }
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

    /// One rotor step; returns the summed sine value (beat partials: s1 + s2 at half amplitude each).
    @inline(__always)
    private static func advance(_ p: inout Slot) -> Float {
        let n1 = p.c1 * p.cr1 - p.s1 * p.sr1
        p.s1 = p.c1 * p.sr1 + p.s1 * p.cr1
        p.c1 = n1
        if p.beat {
            let n2 = p.c2 * p.cr2 - p.s2 * p.sr2
            p.s2 = p.c2 * p.sr2 + p.s2 * p.cr2
            p.c2 = n2
            return 0.5 * (p.s1 + p.s2)
        }
        return p.s1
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
