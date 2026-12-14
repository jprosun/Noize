import Foundation

// Owner: noize-dsp. Algorithms: docs/04-DSP-NEN-TANG.md, section "Điều khiển".

/// One-pole parameter smoother. `timeMs` is the time constant (63 %); 99 % after 4.6 × `timeMs`.
/// The state is Double: a Float state stalls about ulp × τ / 2 short of the target (0.4 % for a 3 s smoother).
public struct Smoother {
    private let a: Double
    private var y: Double

    public init(timeMs: Float, sampleRate: Double, initial: Float) {
        let samples = Double(timeMs) * max(sampleRate, 1) / 1000
        a = samples > 0 ? exp(-1 / samples) : 0
        y = Double(initial)
    }

    /// Moves one sample toward `target` and returns the smoothed value.
    @inline(__always)
    public mutating func next(_ target: Float) -> Float {
        let t = Double(target)
        y = t + a * (y - t) + 1e-20
        return Float(y)
    }

    /// True when `next(target)` would return the current value and leave the state unchanged (exact fixed point),
    /// so a caller may skip the per-sample update without changing a single bit.
    @inline(__always)
    public func isSettled(at target: Float) -> Bool {
        let t = Double(target)
        return t + a * (y - t) + 1e-20 == y
    }

    /// Jumps straight to `value`.
    public mutating func snap(_ value: Float) {
        y = Double(value)
    }

    /// Current smoothed value (does not advance).
    public var current: Float { Float(y) }
}

/// Sine LFO with a Float phase in [0, 1). Output −1…1.
public struct SineLFO {
    private let sampleRate: Double
    private var phase: Float
    private var increment: Float

    public init(rateHz: Float, sampleRate: Double, phase: Float = 0) {
        self.sampleRate = max(sampleRate, 1)
        self.phase = phase - phase.rounded(.down)
        increment = Float(Double(rateHz) / self.sampleRate)
    }

    public mutating func setRate(_ hz: Float) {
        increment = Float(Double(hz) / sampleRate)
    }

    @inline(__always)
    public mutating func next() -> Float {
        let out = sinf(2 * Float.pi * phase)
        phase += increment
        if phase >= 1 || phase < 0 { phase -= phase.rounded(.down) }
        return out
    }
}

/// Smooth random curve in 0…1: cosine interpolation between random targets, segment length
/// uniform in [minPeriodS, maxPeriodS]. Starts at 0.5. Draws exactly one random number per sample.
public struct RandomWalk {
    private var rng: Rng
    private let sampleRate: Double
    private let minPeriod: Float
    private let maxPeriod: Float
    private var v0: Float = 0.5
    private var v1: Float = 0.5
    private var position: Double = 0
    private var length: Double = 0

    public init(seed: UInt64, sampleRate: Double, minPeriodS: Float, maxPeriodS: Float) {
        rng = Rng(seed: seed)
        self.sampleRate = max(sampleRate, 1)
        minPeriod = max(min(minPeriodS, maxPeriodS), 0)
        maxPeriod = max(maxPeriodS, minPeriodS, 0)
    }

    @inline(__always)
    public mutating func next() -> Float {
        let r = rng.next()
        if position >= length {
            v0 = v1
            v1 = Rng.unitHigh(r)
            let seconds = minPeriod + (maxPeriod - minPeriod) * Rng.unitLow(r)
            length = max(1, Double(seconds) * sampleRate)
            position = 0
        }
        let shape = 0.5 - 0.5 * cosf(Float.pi * Float(position / length))
        position += 1
        return v0 + (v1 - v0) * shape
    }
}

/// Envelope: linear attack from the current level to `peak`, then exponential decay with T60 = `decayS`.
public struct ExpDecay {
    private enum Phase { case idle, attack, decay, release }

    private var phase = Phase.idle
    private var level: Float = 0
    private var step: Float = 0
    private var remaining = 0
    private var peak: Float = 0
    private var factor: Float = 1
    private var sampleRate: Double = 48_000

    public init() {}

    /// Starts (or retriggers from the current level) an attack of `attackMs`, then a decay of T60 `decayS`.
    public mutating func trigger(attackMs: Float, decayS: Float, peak: Float, sampleRate: Double) {
        self.sampleRate = max(sampleRate, 1)
        self.peak = peak
        let attackSamples = max(1, Int((Double(attackMs) * self.sampleRate / 1000).rounded()))
        remaining = attackSamples
        step = (peak - level) / Float(attackSamples)
        let t60 = max(Double(decayS), 1e-4)
        factor = Float(pow(10, -3 / (t60 * self.sampleRate)))
        phase = .attack
    }

    @inline(__always)
    public mutating func next() -> Float {
        switch phase {
        case .idle:
            return 0
        case .attack:
            remaining -= 1
            if remaining <= 0 {
                level = peak
                phase = .decay
            } else {
                level += step
            }
        case .decay:
            level *= factor
            if level < 1e-5 && level > -1e-5 {
                level = 0
                phase = .idle
            }
        case .release:
            remaining -= 1
            if remaining <= 0 {
                level = 0
                phase = .idle
            } else {
                level += step
            }
        }
        return level
    }

    /// Fades the current level linearly to 0 in `timeMs` (voice stealing without a click).
    public mutating func release(timeMs: Float) {
        guard phase != .idle else { return }
        let samples = max(1, Int((Double(timeMs) * sampleRate / 1000).rounded()))
        remaining = samples
        step = -level / Float(samples)
        phase = .release
    }

    /// False once the level is below 1e-5 after the attack (or a release finished).
    public var isActive: Bool { phase != .idle }

    /// Current envelope level (does not advance).
    public var current: Float { level }
}

/// Poisson event clock: events at an average rate, exponential intervals.
/// `tick()` draws exactly one random number per sample. Use either `tick()` every sample or
/// `nextIntervalSamples()` once per event, not both on the same clock.
public struct PoissonClock {
    private var rng: Rng
    private let sampleRate: Double
    private var mean: Double = 0       // samples between events; 0 means no events
    private var countdown: Double = 0

    public init(seed: UInt64, sampleRate: Double) {
        rng = Rng(seed: seed)
        self.sampleRate = max(sampleRate, 1)
    }

    /// Events per second; `rate ≤ 0` stops events. The pending countdown is rescaled so the change is smooth.
    public mutating func setRate(_ eventsPerSecond: Float) {
        guard eventsPerSecond > 0, eventsPerSecond.isFinite else {
            mean = 0
            return
        }
        let newMean = sampleRate / Double(eventsPerSecond)
        if mean > 0 {
            countdown *= newMean / mean
        } else {
            countdown = draw(newMean)
        }
        mean = newMean
    }

    /// True if an event falls on this sample.
    @inline(__always)
    public mutating func tick() -> Bool {
        let u = rng.uniform()
        guard mean > 0 else { return false }
        countdown -= 1
        if countdown <= 0 {
            countdown += -mean * Double(logf(1 - u))
            return true
        }
        return false
    }

    /// Samples from now until the next event (at least 1); `Int.max` when the rate is 0.
    /// Cheaper than calling `tick()` every sample: the caller counts down itself.
    public mutating func nextIntervalSamples() -> Int {
        guard mean > 0 else { return Int.max }
        var n = Int(countdown.rounded(.up))
        if n < 1 { n = 1 }
        countdown -= Double(n)
        countdown += draw(mean)
        return n
    }

    @inline(__always)
    private mutating func draw(_ m: Double) -> Double {
        -m * Double(logf(1 - rng.uniform()))
    }
}
