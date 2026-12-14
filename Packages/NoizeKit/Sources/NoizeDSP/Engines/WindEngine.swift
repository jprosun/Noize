import Foundation

/// Engine "wind". Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §8.
/// Variants: soft, strong, forest, mountain. A gust curve g(t) from two random walks drives a resonant
/// pink-noise core; variants add a whistle and slaps (strong), leaf rustle (forest) or a low howl (mountain).
public final class WindEngine: SoundGenerator {
    private enum Variant {
        case soft, strong, forest, mountain

        init(name: String) {
            switch name {
            case "strong": self = .strong
            case "forest": self = .forest
            case "mountain": self = .mountain
            default: self = .soft
            }
        }

        /// Exponent of the core level curve (see `coreLevel`).
        var depth: Float {
            switch self {
            case .soft: return 2.6
            case .strong: return 3.0
            case .forest: return 2.0
            case .mountain: return 2.6
            }
        }

        /// Output gain to −20 dBFS RMS at the catalog params (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .soft: return 6.238
            case .strong: return 2.424
            case .forest: return 4.814
            case .mountain: return 2.894
            }
        }

        var coreQ: Float {
            switch self {
            case .soft: return 0.7
            case .strong: return 1.6
            case .forest: return 0.9
            case .mountain: return 1.2
            }
        }
    }

    /// Linear per-sample ramp toward the value computed at the last control tick.
    private struct Ramp {
        var value: Float
        var step: Float = 0
        init(_ value: Float) { self.value = value }
        mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(WindEngine.controlPeriod)) }
        @inline(__always) mutating func next() -> Float {
            value += step
            return value
        }
    }

    /// Everything the render thread mutates. Rebuilt from the seed by `reset()`.
    private struct State {
        var strengthSmoother: Smoother
        var gustSmoother: Smoother
        var gSmoother: Smoother
        var gDelaySmoother: Smoother
        var strength: Float
        var gustiness: Float
        var g: Float = 0
        var gDelayed: Float = 0
        var controlPhase = 0

        var slow: RandomWalk
        var fast: RandomWalk
        var howlWalk: RandomWalk
        var coreL: PinkNoise
        var coreR: PinkNoise
        var svfL = SVF()
        var svfR = SVF()
        var lpL = Biquad()
        var lpR = Biquad()
        var coreGain = Ramp(0)
        // strong
        var whistleNoise: WhiteNoise
        var whistleBP = Biquad()
        var whistleGain = Ramp(0)
        var slapNoise: BrownNoise
        var slapLP = Biquad()
        var slapGain = Ramp(0)
        // forest
        var velvetL: VelvetNoise
        var velvetR: VelvetNoise
        var rustleHPL = Biquad()
        var rustleHPR = Biquad()
        var rustleLPL = Biquad()
        var rustleLPR = Biquad()
        var rustleGain = Ramp(0)
        // mountain
        var lowHowlNoise: PinkNoise
        var lowHowlBP = Biquad()
        var lowHowlGain = Ramp(0)
        let lowHowlQ: Float

        init(seed: UInt64, sampleRate: Double, variant: Variant, strength: Float, gustiness: Float) {
            let controlRate = sampleRate / Double(WindEngine.controlPeriod)
            self.strength = strength
            self.gustiness = gustiness
            strengthSmoother = Smoother(timeMs: 2000, sampleRate: controlRate, initial: strength)
            gustSmoother = Smoother(timeMs: 2000, sampleRate: controlRate, initial: gustiness)
            gSmoother = Smoother(timeMs: 50, sampleRate: controlRate, initial: 0)
            gDelaySmoother = Smoother(timeMs: 300, sampleRate: controlRate, initial: 0)
            // Fixed seeding order (docs/04a "Ngẫu nhiên").
            var seeder = Rng(seed: seed)
            let isMountain = variant == .mountain
            slow = RandomWalk(seed: seeder.next(), sampleRate: controlRate,
                              minPeriodS: isMountain ? 10 : 6, maxPeriodS: isMountain ? 30 : 20)
            fast = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 1, maxPeriodS: 4)
            howlWalk = RandomWalk(seed: seeder.next(), sampleRate: controlRate, minPeriodS: 5, maxPeriodS: 15)
            coreL = PinkNoise(seed: seeder.next())
            coreR = PinkNoise(seed: seeder.next())
            whistleNoise = WhiteNoise(seed: seeder.next())
            slapNoise = BrownNoise(seed: seeder.next(), sampleRate: sampleRate)
            velvetL = VelvetNoise(seed: seeder.next(), density: 2000, sampleRate: sampleRate)
            velvetR = VelvetNoise(seed: seeder.next(), density: 2000, sampleRate: sampleRate)
            lowHowlNoise = PinkNoise(seed: seeder.next())
            var qRng = Rng(seed: seeder.next())
            lowHowlQ = qRng.range(8, 15)
            slapLP.setLowpass(80, q: 0.707, sampleRate: sampleRate)
            rustleHPL.setHighpass(3000, q: 0.707, sampleRate: sampleRate)
            rustleHPR.setHighpass(3000, q: 0.707, sampleRate: sampleRate)
            rustleLPL.setLowpass(9000, q: 0.707, sampleRate: sampleRate)
            rustleLPR.setLowpass(9000, q: 0.707, sampleRate: sampleRate)
            // Start the gust curve at its first value (both walks start at 0.5) so nothing fades in from silence.
            let g0 = WindEngine.gustTarget(variant: variant, strength: strength, gustiness: gustiness,
                                           slow: 0.5, fast: 0.5)
            gSmoother.snap(g0)
            gDelaySmoother.snap(g0)
            g = g0
            gDelayed = g0
            coreGain = Ramp(WindEngine.coreLevel(variant: variant, g: g0, strength: strength))
            whistleGain = Ramp(0.25 * g0 * g0)
            slapGain = Ramp(0.3 * 0.25)
            rustleGain = Ramp(0.35 * WindEngine.rustleBoost * g0)
            lowHowlGain = Ramp(0.4 * (0.5 + 0.5 * g0))
        }
    }

    private static let controlPeriod = 32
    /// Rustle level boost so the 3–9 kHz leaves sit clearly above the core (velvet noise is only −20 dBFS broadband).
    private static let rustleBoost: Float = 2.0

    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] strength, [1] gustiness. Written by the main thread, read by the render thread.
    private let targets: UnsafeMutablePointer<Float>
    private var state: State
    internal var debugEventCount = 0

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        variant = Variant(name: config.variant)
        kGain = variant.gain
        targets = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        targets[0] = min(max(config.value("strength", 0.5), 0), 1)
        targets[1] = min(max(config.value("gustiness", 0.5), 0), 1)
        state = State(seed: config.seed, sampleRate: config.sampleRate, variant: variant,
                      strength: targets[0], gustiness: targets[1])
    }

    deinit {
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "strength": targets[0] = min(max(value, 0), 1)
        case "gustiness": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = state
        defer { state = s }
        let gain = kGain
        let variant = self.variant
        for i in 0..<frameCount {
            if s.controlPhase == 0 { updateControl(&s) }
            s.controlPhase = (s.controlPhase + 1) & (WindEngine.controlPeriod - 1)
            let cg = s.coreGain.next()
            let oL = s.svfL.process(s.coreL.next())
            let oR = s.svfR.process(s.coreR.next())
            var l = s.lpL.process((0.7 * oL.bp + 0.3 * oL.lp) * cg)
            var r = s.lpR.process((0.7 * oR.bp + 0.3 * oR.lp) * cg)
            switch variant {
            case .soft:
                break
            case .strong:
                let whistle = s.whistleBP.process(s.whistleNoise.next()) * s.whistleGain.next()
                let slap = s.slapLP.process(s.slapNoise.next()) * s.slapGain.next()
                l += whistle + slap
                r += whistle + slap
            case .forest:
                let rg = s.rustleGain.next()
                l += s.rustleLPL.process(s.rustleHPL.process(s.velvetL.next())) * rg
                r += s.rustleLPR.process(s.rustleHPR.process(s.velvetR.next())) * rg
            case .mountain:
                let howl = s.lowHowlBP.process(s.lowHowlNoise.next()) * s.lowHowlGain.next()
                l += howl
                r += howl
            }
            left[i] = SoftClip.ceiling(l * gain)
            right[i] = SoftClip.ceiling(r * gain)
        }
    }

    public func reset() {
        state = State(seed: seed, sampleRate: sampleRate, variant: variant,
                      strength: targets[0], gustiness: targets[1])
    }

    /// Current smoothed value of a parameter (tests only).
    internal func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "strength": return state.strength
        case "gustiness": return state.gustiness
        default: return 0
        }
    }

    // MARK: Private

    @inline(__always)
    private static func gustTarget(variant: Variant, strength: Float, gustiness: Float,
                                   slow: Float, fast: Float) -> Float {
        var raw = strength * (0.7 + 0.3 * slow) + gustiness * 0.8 * (fast * fast - 0.3)
        raw = min(max(raw, 0), 1)
        if variant == .soft { raw = 0.6 * raw + 0.15 }
        return raw
    }

    /// Core level: docs/04a's 0.3 + 0.7 g moves the 200 ms envelope only a third to a half of the §8 "độ động"
    /// ranges. Gusts are widened around the strength baseline b = 0.3 + 0.7 · g_base (g_base = mean g for the
    /// strength): level = b · ((0.3 + 0.7 g) / b)^depth, capped at 3 b. The long-term level still follows the spec's
    /// mapping of strength, so strength 0 keeps a light wind.
    @inline(__always)
    private static func coreLevel(variant: Variant, g: Float, strength: Float) -> Float {
        var gBase = 0.85 * strength
        if variant == .soft { gBase = 0.6 * gBase + 0.15 }
        let base = 0.3 + 0.7 * gBase
        let shaped = base * min(powf((0.3 + 0.7 * g) / base, variant.depth), 3)
        return shaped * (variant == .forest ? 0.708 : 1)   // forest: core −3 dB
    }

    private func updateControl(_ s: inout State) {
        let fs = sampleRate
        s.strength = s.strengthSmoother.next(targets[0])
        s.gustiness = s.gustSmoother.next(targets[1])
        let slowValue = s.slow.next()
        let fastValue = s.fast.next()
        s.g = s.gSmoother.next(WindEngine.gustTarget(variant: variant, strength: s.strength,
                                                     gustiness: s.gustiness, slow: slowValue, fast: fastValue))
        let g = s.g
        let q = variant.coreQ * (1 + 0.6 * s.strength)
        let cutoff = 250 + 900 * g
        s.svfL.set(cutoffHz: cutoff, q: q, sampleRate: fs)
        s.svfR.set(cutoffHz: cutoff, q: q, sampleRate: fs)
        var lpHz = 800 + 6000 * g
        if variant == .soft { lpHz = min(lpHz, 3500) }
        s.lpL.setLowpass(lpHz, q: 0.707, sampleRate: fs)
        s.lpR.setLowpass(lpHz, q: 0.707, sampleRate: fs)
        s.coreGain.aim(WindEngine.coreLevel(variant: variant, g: g, strength: s.strength))
        switch variant {
        case .soft:
            break
        case .strong:
            s.whistleBP.setBandpass(400 + 500 * g, q: 12, sampleRate: fs)
            s.whistleGain.aim(0.25 * g * g)
            s.slapGain.aim(0.3 * fastValue * fastValue)
        case .forest:
            s.gDelayed = s.gDelaySmoother.next(g)
            let density = 2000 + 4000 * s.gDelayed
            s.velvetL.setDensity(density)
            s.velvetR.setDensity(density)
            s.rustleGain.aim(0.35 * WindEngine.rustleBoost * s.gDelayed)
        case .mountain:
            let centre = 120 + 180 * s.howlWalk.next()
            s.lowHowlBP.setBandpass(centre, q: s.lowHowlQ, sampleRate: fs)
            s.lowHowlGain.aim(0.4 * (0.5 + 0.5 * g))
        }
    }
}
