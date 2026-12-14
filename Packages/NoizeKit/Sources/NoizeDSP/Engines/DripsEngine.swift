import Foundation

/// Engine "drips". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §6.
/// Variants: cave, after_rain. A few fixed drip points (own pitch, pan, loudness, nearly regular period)
/// plus stray drops; each "tỏng" is a falling-pitch sine with a noise tick. after_rain mixes in leaf
/// "tạch" and metal "tinh" drops. Dry drops feed an FDN reverb sized by `space`.
public final class DripsEngine: SoundGenerator {
    private enum Variant {
        case cave, afterRain

        init(name: String) {
            self = name == "after_rain" ? .afterRain : .cave
        }

        /// Output gain to −20 dBFS active RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .cave: return 2.416
            case .afterRain: return 3.4
            }
        }

        var sourceCount: Int { self == .cave ? 5 : 8 }
    }

    private enum Surface {
        static let plop = 0      // "tỏng": falling sine + tick
        static let tick = 1      // "tạch": band-passed noise burst
        static let ping = 2      // "tinh": short metallic sine ring
    }

    /// One drop: sine with exponential pitch fall and envelope, plus a band-passed noise tick.
    private struct Drop {
        var surface = 0
        var osc = SineOsc(sampleRate: 48_000)
        var env = ExpDecay()
        var f0: Float = 0
        var fall: Float = 1           // e^(−t/0.02), refreshed every 8 samples
        var fallStep: Float = 1
        var age = 0
        var noise = WhiteNoise(seed: 0)
        var tickEnv = ExpDecay()
        var bp = Biquad()
        var gl: Float = 0
        var gr: Float = 0
        var level: Float = 0
        var active = false
    }

    /// A fixed drip point.
    private struct Source {
        var f0: Float = 1000
        var gl: Float = 0
        var gr: Float = 0
        var loudness: Float = 1
        var due = 0                   // absolute sample of the next drop
        var scheduledRate: Float = 1
    }

    private struct State {
        var rateSmoother: Smoother
        var spaceSmoother: Smoother
        var rate: Float
        var space: Float
        var appliedSpace: Float = -1
        var mix: Float = 0
        var trim: Float = 1
        var trimStep: Float = 0
        var controlPhase = 0
        var now = 0
        var rng: Rng
        var strayClock: PoissonClock
        var bedBrown: BrownNoise
        var bedPink: PinkNoise
        var bedHP = Biquad()
        var bedLP = Biquad()
        var eventCount = 0

        init(seed: UInt64, sampleRate: Double, variant: Variant, rate: Float, space: Float) {
            let controlRate = sampleRate / Double(DripsEngine.controlPeriod)
            self.rate = rate
            self.space = space
            trim = DripsEngine.levelTrim(variant: variant, rate: rate, space: space)
            rateSmoother = Smoother(timeMs: 1000, sampleRate: controlRate, initial: rate)
            spaceSmoother = Smoother(timeMs: 300, sampleRate: controlRate, initial: space)
            var seeder = Rng(seed: seed)
            rng = Rng(seed: seeder.next())
            strayClock = PoissonClock(seed: seeder.next(), sampleRate: sampleRate)
            bedBrown = BrownNoise(seed: seeder.next(), sampleRate: sampleRate)
            bedPink = PinkNoise(seed: seeder.next())
        }
    }

    // MARK: Constants

    private static let controlPeriod = 32
    private static let unitNoise: Float = 1 / 0.173_205_08
    private static let dropCapacity = 16
    private static let maxSources = 8
    private static let eventCapacity = 32 + 8
    /// Period jitter ±20 % (docs/04a ±15 % gives a coefficient of variation of only 0.087, at the edge of the
    /// 0.08–0.25 test; see docs/progress/noize-sound-nature.md).
    private static let jitter: Float = 0.20
    /// Drop level relative to the spec amplitudes (a ±1 sine); sets dry drops well above the bed.
    private static let dropLevel: Float = 0.5

    /// after_rain drizzle bed. With the spec's 0.06 the active RMS rests on sparse plops whose crest (~24 dB) pushes
    /// the loud ones far into the soft ceiling at −20 dBFS; 0.16 (about 4 dB under the plops) steadies the level.
    private static let drizzleLevel: Float = 0.16

    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] rate, [1] space.
    private let targets: UnsafeMutablePointer<Float>
    private let drops: UnsafeMutablePointer<Drop>
    private let sources: UnsafeMutablePointer<Source>
    private let events: UnsafeMutablePointer<Int>
    private let wetL: UnsafeMutablePointer<Float>
    private let wetR: UnsafeMutablePointer<Float>
    private let reverb: FDNReverb
    private let reverbSize: Float
    private var state: State

    /// Variant đã nâng độ thật (noize-sound-algo) chạy ở engine riêng; nil với các variant giữ nguyên.
    private let algo: AlgoDelegate?

    internal var debugEventCount: Int { algo?.debugEventCount ?? state.eventCount }
    /// Absolute sample of every drop of source 0 (tests: regularity). Filled only while `debugRecordSource0` is on;
    /// turning it on reserves room for 4096 drops so render never grows the array, and later drops are dropped.
    internal private(set) var debugSource0Times: [Int] = []
    internal var debugRecordSource0 = false {
        didSet { if debugRecordSource0 { debugSource0Times.reserveCapacity(DripsEngine.debugTimesCapacity) } }
    }
    private static let debugTimesCapacity = 4096

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        variant = Variant(name: config.variant)
        algo = variant == .afterRain ? AfterRainEngine(config: config) : nil
        kGain = variant.gain
        targets = .allocate(capacity: 2)
        targets[0] = min(max(config.value("rate", 1.5), 0.2), 10)
        targets[1] = min(max(config.value("space", 0.6), 0), 1)
        drops = .allocate(capacity: DripsEngine.dropCapacity)
        drops.initialize(repeating: Drop(), count: DripsEngine.dropCapacity)
        sources = .allocate(capacity: DripsEngine.maxSources)
        sources.initialize(repeating: Source(), count: DripsEngine.maxSources)
        events = .allocate(capacity: DripsEngine.eventCapacity)
        events.initialize(repeating: 0, count: DripsEngine.eventCapacity)
        wetL = .allocate(capacity: DripsEngine.controlPeriod)
        wetL.initialize(repeating: 0, count: DripsEngine.controlPeriod)
        wetR = .allocate(capacity: DripsEngine.controlPeriod)
        wetR.initialize(repeating: 0, count: DripsEngine.controlPeriod)
        reverbSize = 0.3 + 0.7 * targets[1]
        reverb = FDNReverb(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 77))
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant, rate: targets[0],
                      space: targets[1])
        setUpSources(&state)
        configureSpace(&state)
    }

    deinit {
        targets.deallocate()
        drops.deinitialize(count: DripsEngine.dropCapacity)
        drops.deallocate()
        sources.deinitialize(count: DripsEngine.maxSources)
        sources.deallocate()
        events.deallocate()
        wetL.deallocate()
        wetR.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        if let a = algo { a.setParameter(key, value: value); return }
        guard value.isFinite else { return }
        switch key {
        case "rate": targets[0] = min(max(value, 0.2), 10)
        case "space": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        if let a = algo { a.render(left: left, right: right, frameCount: frameCount); return }
        var s = state
        defer { state = s }
        var offset = 0
        while offset < frameCount {
            if s.controlPhase == 0 { updateControl(&s) }
            let n = min(frameCount - offset, DripsEngine.controlPeriod - s.controlPhase)
            renderSegment(&s, left + offset, right + offset, n)
            s.controlPhase = (s.controlPhase + n) & (DripsEngine.controlPeriod - 1)
            s.now += n
            offset += n
        }
    }

    public func reset() {
        if let a = algo { a.reset(); return }
        for i in 0..<DripsEngine.dropCapacity { drops[i] = Drop() }
        reverb.reset()
        state = State(seed: seed, sampleRate: sampleRate, variant: variant, rate: targets[0], space: targets[1])
        setUpSources(&state)
        configureSpace(&state)
    }

    /// Current smoothed value of a parameter (tests only).
    /// Bit mask of layers rendered (tests and tuning): 1 bed, 2 "tỏng" plops, 4 "tạch" ticks, 8 "tinh" rings.
    /// Muted drops still take their slots, so the other layers render exactly as in the mix.
    internal var debugLayers = 15

    @inline(__always)
    private func layer(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    internal func debugSmoothed(_ key: String) -> Float {
        if let a = algo { return a.debugSmoothed(key) }
        switch key {
        case "rate": return state.rate
        case "space": return state.space
        default: return 0
        }
    }

    // MARK: Setup and control

    private func setUpSources(_ s: inout State) {
        let n = variant.sourceCount
        let period = Float(n) / (0.8 * s.rate)
        for i in 0..<n {
            var src = Source()
            src.f0 = variant == .cave ? s.rng.range(700, 2200) : s.rng.range(900, 2500)
            let gains = Panner.gains(pan: s.rng.range(-0.8, 0.8))
            src.gl = gains.left
            src.gr = gains.right
            src.loudness = s.rng.range(0.5, 1)
            // First drop somewhere within the first period so the points do not start together.
            src.due = Int(s.rng.uniform() * period * Float(sampleRate))
            src.scheduledRate = s.rate
            sources[i] = src
        }
        s.strayClock.setRate(0.2 * s.rate)
    }

    private func configureSpace(_ s: inout State) {
        s.appliedSpace = s.space
        s.mix = 0.15 + 0.6 * s.space
        reverb.set(size: reverbSize, decayS: 0.8 + 5.2 * s.space, damping: 0.35, mix: 1)
        let fs = sampleRate
        if variant == .cave {
            s.bedHP.setHighpass(25, q: 0.707, sampleRate: fs)
            s.bedLP.setLowpass(120, q: 0.707, sampleRate: fs)
        } else {
            s.bedLP.setLowpass(4000, q: 0.707, sampleRate: fs)
        }
    }

    /// Level trim around the catalog setting: −3.5 dB per decade of rate and −2 dB per unit of space. Drop energy
    /// grows with the rate (0.2 → 10 drops/s is 17 dB) and the wet tail with space; without the trim the extremes
    /// leave the −28 … −14 dBFS window of docs/04a "Đo mức".
    private static func levelTrim(variant: Variant, rate: Float, space: Float) -> Float {
        let reference: (rate: Float, space: Float) = variant == .cave ? (1.2, 0.85) : (3, 0.3)
        let db = -3.5 * log10f(rate / reference.rate) - 2 * (space - reference.space)
        return powf(10, db / 20)
    }

    private func updateControl(_ s: inout State) {
        s.rate = s.rateSmoother.next(targets[0])
        s.space = s.spaceSmoother.next(targets[1])
        let trim = DripsEngine.levelTrim(variant: variant, rate: s.rate, space: s.space)
        s.trimStep = (trim - s.trim) / Float(DripsEngine.controlPeriod)
        if abs(s.space - s.appliedSpace) > 1e-4 {
            s.appliedSpace = s.space
            s.mix = 0.15 + 0.6 * s.space
            reverb.set(size: reverbSize, decayS: 0.8 + 5.2 * s.space, damping: 0.35, mix: 1)
        }
        s.strayClock.setRate(0.2 * s.rate)
        // A rate change of more than 2× re-times the pending drops so no point waits on its old period.
        for i in 0..<variant.sourceCount {
            let ratio = s.rate / sources[i].scheduledRate
            if ratio > 2 || ratio < 0.5 {
                let remaining = Float(max(sources[i].due - s.now, 0))
                sources[i].due = s.now + Int(remaining / ratio)
                sources[i].scheduledRate = s.rate
            }
        }
    }

    // MARK: Segment

    private enum Kind {
        static let source = 0
        static let stray = 1
    }

    private func renderSegment(_ s: inout State, _ left: UnsafeMutablePointer<Float>,
                               _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        var count = 0
        for k in 0..<n where s.strayClock.tick() {
            events[count] = k << 16 | Kind.stray << 8
            count += 1
        }
        for i in 0..<variant.sourceCount {
            let at = sources[i].due - s.now
            if at >= 0 && at < n {
                events[count] = at << 16 | Kind.source << 8 | i
                count += 1
            }
        }
        if count > 1 {
            for i in 1..<count {
                let key = events[i]
                var j = i - 1
                while j >= 0 && events[j] > key {
                    events[j + 1] = events[j]
                    j -= 1
                }
                events[j + 1] = key
            }
        }

        // Bed. cave: into the reverb with the drops; after_rain: added after the reverb.
        let cave = variant == .cave
        let bedMute = layer(1)
        for k in 0..<n {
            if cave {
                let b = s.bedLP.process(s.bedHP.process(s.bedBrown.next())) * (0.03 * bedMute)
                left[k] = b
                right[k] = b
                wetL[k] = 0
            } else {
                left[k] = 0
                right[k] = 0
                wetL[k] = s.bedLP.process(s.bedPink.next()) * (DripsEngine.drizzleLevel * bedMute)
            }
        }

        var position = 0
        for e in 0..<count {
            let key = events[e]
            let at = key >> 16
            renderDrops(left, right, from: position, to: at)
            position = at
            if (key >> 8) & 0xFF == Kind.source {
                let i = key & 0xFF
                let src = sources[i]
                triggerDrop(&s, f0: src.f0, gl: src.gl, gr: src.gr, loudness: src.loudness)
                if debugRecordSource0 && i == 0 && debugSource0Times.count < DripsEngine.debugTimesCapacity {
                    debugSource0Times.append(s.now + at)
                }
                let period = Float(variant.sourceCount) / (0.8 * s.rate)
                let next = period * s.rng.range(1 - DripsEngine.jitter, 1 + DripsEngine.jitter)
                sources[i].due = s.now + at + max(1, Int(next * Float(sampleRate)))
                sources[i].scheduledRate = s.rate
            } else {
                let f0 = variant == .cave ? s.rng.range(700, 2200) : s.rng.range(900, 2500)
                let gains = Panner.gains(pan: s.rng.range(-0.8, 0.8))
                triggerDrop(&s, f0: f0, gl: gains.left, gr: gains.right, loudness: s.rng.range(0.5, 1))
            }
        }
        renderDrops(left, right, from: position, to: n)

        // Reverb: out = dry · (1 − 0.5 · mix) + wet · mix.
        let dryGain = 1 - 0.5 * s.mix
        let wetGain = s.mix
        let gain = kGain
        var trim = s.trim
        let trimStep = s.trimStep
        for k in 0..<n {
            let wet = reverb.process(left[k], right[k])
            let bed = wetL[k]
            trim += trimStep
            let g = gain * trim
            left[k] = SoftClip.ceiling((left[k] * dryGain + wet.0 * wetGain + bed) * g)
            right[k] = SoftClip.ceiling((right[k] * dryGain + wet.1 * wetGain + bed) * g)
        }
        s.trim = trim
    }

    private func renderDrops(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, from: Int, to: Int) {
        guard to > from else { return }
        for v in 0..<DripsEngine.dropCapacity where drops[v].active {
            var d = drops[v]
            var e: Float = 0
            switch d.surface {
            case Surface.plop:
                for k in from..<to {
                    if d.age & 7 == 0 {
                        d.osc.setFrequency(d.f0 * (1 - 0.15 * (1 - d.fall)))
                        d.fall *= d.fallStep
                    }
                    d.age += 1
                    e = d.env.next()
                    let y = d.osc.next() * e + d.bp.process(d.noise.next() * d.tickEnv.next())
                    left[k] += y * d.gl
                    right[k] += y * d.gr
                }
            case Surface.tick:
                for k in from..<to {
                    e = d.tickEnv.next()
                    let y = d.bp.process(d.noise.next() * e)
                    left[k] += y * d.gl
                    right[k] += y * d.gr
                }
            default:
                for k in from..<to {
                    e = d.env.next()
                    let y = d.osc.next() * e + d.bp.process(d.noise.next() * d.tickEnv.next())
                    left[k] += y * d.gl
                    right[k] += y * d.gr
                }
            }
            d.level = e
            if !d.env.isActive && !d.tickEnv.isActive { d.active = false }
            drops[v] = d
        }
    }

    private func triggerDrop(_ s: inout State, f0 sourceHz: Float, gl: Float, gr: Float, loudness: Float) {
        s.eventCount += 1
        let fs = sampleRate
        var surface = Surface.plop
        if variant == .afterRain {
            let u = s.rng.uniform()
            surface = u < 0.5 ? Surface.plop : (u < 0.8 ? Surface.tick : Surface.ping)
        }
        var slot = 0
        var lowest = Float.greatestFiniteMagnitude
        for v in 0..<DripsEngine.dropCapacity {
            if !drops[v].active { slot = v; break }
            if drops[v].level < lowest { lowest = drops[v].level; slot = v }
        }
        let amplitude = loudness * DripsEngine.dropLevel
            * layer(surface == Surface.plop ? 2 : (surface == Surface.tick ? 4 : 8))
        var d = Drop()
        d.surface = surface
        d.noise = WhiteNoise(seed: s.rng.next())
        d.gl = gl
        d.gr = gr
        d.level = 1
        d.active = true
        switch surface {
        case Surface.plop:
            d.osc = SineOsc(sampleRate: fs)
            d.f0 = sourceHz * s.rng.range(0.97, 1.03)
            d.fallStep = Float(exp(-8 / (0.02 * fs)))
            d.env.trigger(attackMs: 0.5, decayS: s.rng.range(0.040, 0.120), peak: amplitude, sampleRate: fs)
            d.tickEnv.trigger(attackMs: 0.1, decayS: 0.002, peak: 0.3 * amplitude * DripsEngine.unitNoise, sampleRate: fs)
            d.bp.setBandpass(3000, q: 1, sampleRate: fs)
        case Surface.tick:
            d.tickEnv.trigger(attackMs: 0.2, decayS: 0.004, peak: amplitude * DripsEngine.unitNoise, sampleRate: fs)
            d.bp.setBandpass(s.rng.range(1000, 3000), q: 1.5, sampleRate: fs)
        default:
            // "tinh": a 3–5 kHz ring of about 60 ms (docs/04a diagram) with a faint tick.
            let hz = s.rng.range(3000, 5000)
            d.osc = SineOsc(sampleRate: fs)
            d.osc.setFrequency(hz)
            d.env.trigger(attackMs: 0.3, decayS: 0.060, peak: 0.6 * amplitude, sampleRate: fs)
            d.tickEnv.trigger(attackMs: 0.1, decayS: 0.001, peak: 0.2 * amplitude * DripsEngine.unitNoise, sampleRate: fs)
            d.bp.setBandpass(hz, q: 4, sampleRate: fs)
        }
        drops[slot] = d
    }
}
