import Foundation

/// Engine "thunder". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §3.
/// Variant: distant. Irregularly spaced distant rolls: low-passed brown noise with a slow swell, a long
/// exponential tail and rumbling ripples, sometimes opened by a few muffled booms; each roll delays its
/// right channel by 5–15 ms for width. Near silence between rolls.
public final class ThunderEngine: SoundGenerator {
    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(ThunderEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    /// One roll of thunder.
    private struct Strike {
        var active = false
        var age = 0
        var attackS: Float = 1
        var decayTau: Float = 1        // seconds, D / 3
        var peak: Float = 0
        var envelope: Float = 0
        var gain = Ramp(0)
        var ripple = RandomWalk(seed: 0, sampleRate: 1500, minPeriodS: 0.2, maxPeriodS: 0.8)
        var rumbleL = BrownNoise(seed: 0)
        var rumbleR = BrownNoise(seed: 0)
        var hpL = Biquad()
        var hpR = Biquad()
        var lpL = Biquad()
        var lpR = Biquad()
        var delay = 0
        var writeIndex = 0
    }

    /// Muffled "đùng" at the start of a roll.
    private struct Boom {
        var active = false
        var started = false
        var strike = 0
        var due = 0
        var decayS: Float = 0.4
        var amplitude: Float = 0
        var noise = BrownNoise(seed: 0)
        var lp = Biquad()
        var env = ExpDecay()
        var gl: Float = 0
        var gr: Float = 0
    }

    private struct State {
        var intensitySmoother: Smoother
        var intensity: Float
        var appliedIntensity: Float = -1
        var controlPhase = 0
        var now = 0
        var countdown = 0                 // samples until the next roll
        var rng: Rng
        var eventCount = 0
        var lastStart = -1
        var startTimes = 0

        init(seed: UInt64, sampleRate: Double, intensity: Float, interval: Float) {
            let controlRate = sampleRate / Double(ThunderEngine.controlPeriod)
            self.intensity = intensity
            intensitySmoother = Smoother(timeMs: 500, sampleRate: controlRate, initial: intensity)
            var seeder = Rng(seed: seed)
            rng = Rng(seed: seeder.next())
            // First roll early so the user hears something soon (docs/04a §3.5.1).
            let first = rng.range(3, max(4, 0.5 * interval))
            countdown = Int(Double(first) * sampleRate)
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    /// Five rolls can overlap at the shortest interval (7.5 s apart, up to ~33 s long), so no roll is ever cut.
    private static let strikeCapacity = 5
    private static let boomsPerStrike = 5
    /// Output gain to −20 dBFS active RMS at the catalog params (measured by NatureEngineTests).
    private static let kGain: Float = 7.6
    /// A roll ends when its envelope falls 70 dB below the peak.
    private static let endLevel: Float = 3.162e-4

    private let sampleRate: Double
    private let seed: UInt64
    /// [0] interval, [1] intensity.
    private let targets: UnsafeMutablePointer<Float>
    private let strikes: UnsafeMutablePointer<Strike>
    private let booms: UnsafeMutablePointer<Boom>
    private let delayCapacity: Int
    private let delayMask: Int
    private let delayBuffer: UnsafeMutablePointer<Float>
    private let tmpL: UnsafeMutablePointer<Float>
    private let tmpR: UnsafeMutablePointer<Float>
    private var state: State

    internal var debugEventCount: Int { state.eventCount }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        targets = .allocate(capacity: 2)
        targets[0] = min(max(config.value("interval", 60), 15), 240)
        targets[1] = min(max(config.value("intensity", 0.6), 0), 1)
        strikes = .allocate(capacity: ThunderEngine.strikeCapacity)
        strikes.initialize(repeating: Strike(), count: ThunderEngine.strikeCapacity)
        let boomCount = ThunderEngine.strikeCapacity * ThunderEngine.boomsPerStrike
        booms = .allocate(capacity: boomCount)
        booms.initialize(repeating: Boom(), count: boomCount)
        var capacity = 4
        while capacity < Int(0.02 * config.sampleRate) + 2 { capacity <<= 1 }
        delayCapacity = capacity
        delayMask = capacity - 1
        delayBuffer = .allocate(capacity: capacity * ThunderEngine.strikeCapacity)
        delayBuffer.initialize(repeating: 0, count: capacity * ThunderEngine.strikeCapacity)
        tmpL = .allocate(capacity: ThunderEngine.controlPeriod)
        tmpL.initialize(repeating: 0, count: ThunderEngine.controlPeriod)
        tmpR = .allocate(capacity: ThunderEngine.controlPeriod)
        tmpR.initialize(repeating: 0, count: ThunderEngine.controlPeriod)
        state = State(seed: config.seed, sampleRate: config.sampleRate, intensity: targets[1], interval: targets[0])
    }

    deinit {
        targets.deallocate()
        strikes.deinitialize(count: ThunderEngine.strikeCapacity)
        strikes.deallocate()
        booms.deinitialize(count: ThunderEngine.strikeCapacity * ThunderEngine.boomsPerStrike)
        booms.deallocate()
        delayBuffer.deallocate()
        tmpL.deallocate()
        tmpR.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "interval": targets[0] = min(max(value, 15), 240)
        case "intensity": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = state
        defer { state = s }
        var offset = 0
        while offset < frameCount {
            if s.controlPhase == 0 { updateControl(&s) }
            let n = min(frameCount - offset, ThunderEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (ThunderEngine.controlPeriod - 1)
            s.now += n
            s.countdown -= n
            offset += n
        }
    }

    public func reset() {
        for i in 0..<ThunderEngine.strikeCapacity { strikes[i] = Strike() }
        for i in 0..<(ThunderEngine.strikeCapacity * ThunderEngine.boomsPerStrike) { booms[i] = Boom() }
        delayBuffer.update(repeating: 0, count: delayCapacity * ThunderEngine.strikeCapacity)
        state = State(seed: seed, sampleRate: sampleRate, intensity: targets[1], interval: targets[0])
    }

    /// Current smoothed value of a parameter (tests only). `interval` applies from the next roll.
    /// Bit mask of layers rendered (tests and tuning): 1 rolling rumble, 2 booms.
    internal var debugLayers = 3

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "interval": return targets[0]
        case "intensity": return state.intensity
        default: return 0
        }
    }

    // MARK: Control

    private func updateControl(_ s: inout State) {
        let fs = sampleRate
        s.intensity = s.intensitySmoother.next(targets[1])
        let retune = abs(s.intensity - s.appliedIntensity) > 1e-5
        if retune { s.appliedIntensity = s.intensity }
        let fc = 150 + 350 * s.intensity
        if s.countdown <= 0 { startStrike(&s) }
        for i in 0..<ThunderEngine.strikeCapacity where strikes[i].active {
            var st = strikes[i]
            if retune || st.age == 0 {
                st.lpL.setLowpass(fc, q: 0.707, sampleRate: fs)
                st.lpR.setLowpass(fc, q: 0.707, sampleRate: fs)
            }
            let t = Float(st.age) / Float(fs)
            let e = t < st.attackS ? t / st.attackS : expf(-(t - st.attackS) / st.decayTau)
            st.envelope = e
            let ripple = 0.55 + 0.45 * st.ripple.next()
            st.gain.aim(st.peak * e * ripple)
            if t > st.attackS && e < ThunderEngine.endLevel && !hasLiveBooms(i) {
                st.active = false
                st.gain = Ramp(0)
            }
            strikes[i] = st
        }
    }

    private func hasLiveBooms(_ strike: Int) -> Bool {
        let base = strike * ThunderEngine.boomsPerStrike
        for b in base..<(base + ThunderEngine.boomsPerStrike) where booms[b].active { return true }
        return false
    }

    private func startStrike(_ s: inout State) {
        let fs = sampleRate
        var rng = s.rng
        defer { s.rng = rng }
        s.eventCount += 1
        let interval = targets[0]
        s.countdown += max(1, Int(Double(interval * rng.range(0.5, 1.5)) * fs))
        var slot = -1
        var quietest = Float.greatestFiniteMagnitude
        var quietestIndex = 0
        var anyActive = false
        for i in 0..<ThunderEngine.strikeCapacity {
            if !strikes[i].active {
                if slot < 0 { slot = i }
            } else {
                anyActive = true
                if strikes[i].envelope < quietest {
                    quietest = strikes[i].envelope
                    quietestIndex = i
                }
            }
        }
        if slot < 0 { slot = quietestIndex }
        let intensity = s.intensity
        var st = Strike()
        st.active = true
        st.peak = (0.35 + 0.65 * intensity) * (anyActive ? 0.708 : 1)    // −3 dB over a running roll
        st.attackS = rng.range(0.3, 1.2)
        let duration = rng.range(4, 10) * (0.8 + 0.4 * intensity)
        st.decayTau = duration / 3
        st.ripple = RandomWalk(seed: rng.next(), sampleRate: fs / Double(ThunderEngine.controlPeriod),
                               minPeriodS: 0.2, maxPeriodS: 0.8)
        st.rumbleL = BrownNoise(seed: rng.next(), sampleRate: fs)
        st.rumbleR = BrownNoise(seed: rng.next(), sampleRate: fs)
        st.hpL.setHighpass(30, q: 0.707, sampleRate: fs)
        st.hpR.setHighpass(30, q: 0.707, sampleRate: fs)
        st.delay = Int(Double(rng.range(0.005, 0.015)) * fs)
        let boomCount = Int(rng.uniform() * (1 + 4 * intensity))
        let base = slot * ThunderEngine.boomsPerStrike
        for b in 0..<ThunderEngine.boomsPerStrike {
            var boom = Boom()
            if b < boomCount {
                boom.active = true
                boom.strike = slot
                boom.due = s.now + Int(Double(rng.range(0, 1.5)) * fs)
                boom.decayS = rng.range(0.25, 0.6)
                boom.amplitude = rng.range(0.6, 1.0) * st.peak
                boom.noise = BrownNoise(seed: rng.next(), sampleRate: fs)
                boom.lp.setLowpass(250, q: 0.707, sampleRate: fs)
                let gains = Panner.gains(pan: rng.range(-0.6, 0.6))
                boom.gl = gains.left
                boom.gr = gains.right
            }
            booms[base + b] = boom
        }
        delayBuffer.advanced(by: slot * delayCapacity).update(repeating: 0, count: delayCapacity)
        strikes[slot] = st
    }

    // MARK: Segment

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        for k in 0..<n {
            left[k] = 0
            right[k] = 0
        }
        let rumbleMute = layer(1), boomMute = layer(2)
        for i in 0..<ThunderEngine.strikeCapacity where strikes[i].active {
            var st = strikes[i]
            for k in 0..<n {
                let g = st.gain.next() * rumbleMute
                tmpL[k] = st.lpL.process(st.hpL.process(st.rumbleL.next())) * g
                tmpR[k] = st.lpR.process(st.hpR.process(st.rumbleR.next())) * g
            }
            let base = i * ThunderEngine.boomsPerStrike
            for b in base..<(base + ThunderEngine.boomsPerStrike) where booms[b].active {
                var boom = booms[b]
                var from = 0
                if !boom.started {
                    let at = boom.due - s.now
                    if at >= n {
                        continue
                    }
                    from = max(at, 0)
                    boom.env.trigger(attackMs: 5, decayS: boom.decayS, peak: boom.amplitude * boomMute,
                                     sampleRate: sampleRate)
                    boom.started = true
                }
                for k in from..<n {
                    let y = boom.lp.process(boom.noise.next()) * boom.env.next()
                    tmpL[k] += y * boom.gl
                    tmpR[k] += y * boom.gr
                }
                if !boom.env.isActive { boom.active = false }
                booms[b] = boom
            }
            // Right channel of this roll through its own 5–15 ms delay.
            let line = delayBuffer.advanced(by: i * delayCapacity)
            for k in 0..<n {
                line[st.writeIndex & delayMask] = tmpR[k]
                let delayed = line[(st.writeIndex - st.delay) & delayMask]
                st.writeIndex += 1
                left[k] += tmpL[k]
                right[k] += delayed
            }
            st.age += n
            strikes[i] = st
        }
        let gain = ThunderEngine.kGain
        for k in 0..<n {
            left[k] = SoftClip.ceiling(left[k] * gain)
            right[k] = SoftClip.ceiling(right[k] * gain)
        }
    }
}
