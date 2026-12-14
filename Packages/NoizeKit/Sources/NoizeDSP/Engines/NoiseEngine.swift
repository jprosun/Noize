import Foundation

/// Engine "noise": coloured noises. Owner: noize-sound-nature. Spec: docs/04a-AM-THIEN-NHIEN.md §1.
/// Variants: white, pink, brown, grey, blue, violet, green, deep, soft.
/// Two identical colour chains fed by independent sources are mixed mid/side by `stereoWidth`. Both chains run
/// side by side in SIMD2 lanes (lane 0 = chain A, lane 1 = chain B).
public final class NoiseEngine: SoundGenerator {
    private enum Variant: Int {
        case white, pink, brown, grey, blue, violet, green, deep, soft

        init(name: String) {
            switch name {
            case "pink": self = .pink
            case "brown": self = .brown
            case "grey": self = .grey
            case "blue": self = .blue
            case "violet": self = .violet
            case "green": self = .green
            case "deep": self = .deep
            case "soft": self = .soft
            default: self = .white
            }
        }

        /// Output gain that brings each colour to −20 dBFS RMS (measured by NatureEngineTests).
        var gain: Float {
            switch self {
            case .white: return 1.0
            case .pink: return 1.0
            case .brown: return 1.404
            case .grey: return 0.5126
            case .blue: return 1.675
            case .violet: return 0.7071
            case .green: return 2.184
            case .deep: return 1.650
            case .soft: return 1.134
            }
        }
    }

    // MARK: SIMD2 helpers (chains A and B side by side)

    /// Kellet pink noise for L and R at once: the PinkNoise filter and level; one Rng draw feeds both channels.
    private struct StereoPink {
        private var rng: Rng
        private var b0 = SIMD2<Float>()
        private var b1 = SIMD2<Float>()
        private var b2 = SIMD2<Float>()
        private var b3 = SIMD2<Float>()
        private var b4 = SIMD2<Float>()
        private var b5 = SIMD2<Float>()
        private var b6 = SIMD2<Float>()

        init(seed: UInt64) { rng = Rng(seed: seed) }

        @inline(__always)
        mutating func next() -> SIMD2<Float> {
            let r = rng.next()
            let u = SIMD2<Float>(Float(r >> 40), Float((r >> 16) & 0xFF_FFFF))
            let w = u * (2 / 16_777_216) - 1
            b0 = b0 * 0.998_86 + w * 0.055_517_9 + 1e-20
            b1 = b1 * 0.993_32 + w * 0.075_075_9
            b2 = b2 * 0.969_00 + w * 0.153_852_0
            b3 = b3 * 0.866_50 + w * 0.310_485_6
            b4 = b4 * 0.550_00 + w * 0.532_952_2
            b5 = b5 * -0.761_6 - w * 0.016_898_0
            var pink = b0 + b1 + b2 + b3
            pink += b4 + b5 + b6 + w * 0.536_2
            b6 = w * 0.115_926
            return pink * 0.056_96
        }
    }

    /// White noise for L and R at once (uniform, RMS 0.1 like WhiteNoise); one Rng draw feeds both channels.
    private struct StereoWhite {
        private var rng: Rng

        init(seed: UInt64) { rng = Rng(seed: seed) }

        @inline(__always)
        mutating func next() -> SIMD2<Float> {
            let r = rng.next()
            let u = SIMD2<Float>(Float(r >> 40), Float((r >> 16) & 0xFF_FFFF))
            return (u * (2 / 16_777_216) - 1) * 0.173_205_08
        }
    }

    /// BrownNoise (leaky integrator, corner 20 Hz, RMS 0.1) for L and R at once.
    private struct StereoBrown {
        private var rng: Rng
        private let a: Float
        private let inputGain: Float
        private var y = SIMD2<Float>()

        init(seed: UInt64, sampleRate: Double) {
            rng = Rng(seed: seed)
            let ad = exp(-2 * Double.pi * 20 / max(sampleRate, 1))
            let g = 0.1 / ((1 / 3.0.squareRoot()) * ((1 - ad) / (1 + ad)).squareRoot())
            a = Float(ad)
            inputGain = Float((1 - ad) * g)
        }

        @inline(__always)
        mutating func next() -> SIMD2<Float> {
            let r = rng.next()
            let u = SIMD2<Float>(Float(r >> 40), Float((r >> 16) & 0xFF_FFFF))
            let w = u * (2 / 16_777_216) - 1
            y = y * a + w * inputGain + 1e-20
            return y
        }
    }

    /// RBJ biquad (DF2T) filtering both lanes with one design.
    private struct StereoBiquad {
        private var b0: Float = 1
        private var b1: Float = 0
        private var b2: Float = 0
        private var a1: Float = 0
        private var a2: Float = 0
        private var z1 = SIMD2<Float>()
        private var z2 = SIMD2<Float>()

        mutating func setLowpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, q, sampleRate)
            assign((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha)
        }

        mutating func setHighpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, q, sampleRate)
            assign((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha)
        }

        mutating func setPeak(_ hz: Float, q: Float, gainDb: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, q, sampleRate)
            let a = pow(10, Double(gainDb) / 40)
            assign(1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a)
        }

        /// Low shelf with slope S = 1.
        mutating func setLowShelf(_ hz: Float, gainDb: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, 0.707_106_78, sampleRate)
            let a = pow(10, Double(gainDb) / 40)
            let k = 2 * a.squareRoot() * alpha
            assign(a * ((a + 1) - (a - 1) * c + k), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - k),
                   (a + 1) + (a - 1) * c + k, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - k)
        }

        /// High shelf with slope S = 1.
        mutating func setHighShelf(_ hz: Float, gainDb: Float, sampleRate: Double) {
            let (c, alpha) = StereoBiquad.prepare(hz, 0.707_106_78, sampleRate)
            let a = pow(10, Double(gainDb) / 40)
            let k = 2 * a.squareRoot() * alpha
            assign(a * ((a + 1) + (a - 1) * c + k), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - k),
                   (a + 1) - (a - 1) * c + k, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - k)
        }

        @inline(__always)
        mutating func process(_ x: SIMD2<Float>) -> SIMD2<Float> {
            let y = x * b0 + z1
            z1 = x * b1 - y * a1 + z2 + 1e-20
            z2 = x * b2 - y * a2
            return y
        }

        private static func prepare(_ hz: Float, _ q: Float, _ sampleRate: Double) -> (Double, Double) {
            let fs = max(sampleRate, 1)
            let w0 = 2 * Double.pi * min(max(Double(hz), 10), 0.49 * fs) / fs
            return (cos(w0), sin(w0) / (2 * max(Double(q), 1e-3)))
        }

        private mutating func assign(_ nb0: Double, _ nb1: Double, _ nb2: Double, _ a0: Double, _ na1: Double,
                                     _ na2: Double) {
            let inv = 1 / a0
            b0 = Float(nb0 * inv)
            b1 = Float(nb1 * inv)
            b2 = Float(nb2 * inv)
            a1 = Float(na1 * inv)
            a2 = Float(na2 * inv)
        }
    }

    /// Both colour chains (A, B) and the width control.
    private struct State {
        var white: StereoWhite
        var pink: StereoPink
        var brown: StereoBrown
        var f0 = StereoBiquad()
        var f1 = StereoBiquad()
        var f2 = StereoBiquad()
        var f3 = StereoBiquad()
        var f4 = StereoBiquad()
        var previous = SIMD2<Float>()
        var widthSmoother: Smoother
        var width: Float
        var norm: Float
        var controlPhase = 0

        init(variant: Variant, seed: UInt64, sampleRate fs: Double, width w: Float) {
            var seeder = Rng(seed: seed)
            let chainSeed = seeder.next()
            white = StereoWhite(seed: chainSeed)
            pink = StereoPink(seed: chainSeed)
            brown = StereoBrown(seed: chainSeed, sampleRate: fs)
            width = w
            norm = 1 / (1 + w * w).squareRoot()
            widthSmoother = Smoother(timeMs: 200, sampleRate: fs / Double(NoiseEngine.controlPeriod), initial: w)
            switch variant {
            case .brown:
                f0.setHighpass(20, q: 0.707, sampleRate: fs)
            case .grey:
                // Inverse A-weighting capped at about +12 dB.
                f0.setLowShelf(250, gainDb: 9, sampleRate: fs)
                f1.setPeak(100, q: 0.7, gainDb: 4, sampleRate: fs)
                f2.setPeak(3000, q: 1.0, gainDb: -2, sampleRate: fs)
                f3.setHighShelf(10_000, gainDb: 5, sampleRate: fs)
                f4.setHighpass(25, q: 0.707, sampleRate: fs)
            case .green:
                f0.setHighpass(210, q: 0.707, sampleRate: fs)
                f1.setLowpass(1190, q: 0.707, sampleRate: fs)
            case .deep:
                f0.setHighpass(25, q: 0.707, sampleRate: fs)
                f1.setLowpass(180, q: 0.5412, sampleRate: fs)
                f2.setLowpass(180, q: 1.3066, sampleRate: fs)
            case .soft:
                f0.setLowpass(3000, q: 0.707, sampleRate: fs)
            case .white, .pink, .blue, .violet:
                break
            }
        }
    }

    private static let controlPeriod = 32

    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Variant
    private let kGain: Float
    /// [0] stereoWidth. Written by the main thread, read by the render thread.
    private let targets: UnsafeMutablePointer<Float>
    private var state: State
    internal var debugEventCount = 0

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        variant = Variant(name: config.variant)
        kGain = variant.gain
        targets = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        targets[0] = min(max(config.value("stereoWidth", 0.8), 0), 1)
        state = State(variant: variant, seed: config.seed, sampleRate: config.sampleRate, width: targets[0])
    }

    deinit {
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "stereoWidth": targets[0] = min(max(value, 0), 1)
        default: break
        }
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        // Work on a local copy: no exclusivity checks on class properties inside the sample loop.
        var s = state
        defer { state = s }
        switch variant {
        case .white:
            run(&s, left, right, frameCount) { $0.white.next() }
        case .pink:
            run(&s, left, right, frameCount) { $0.pink.next() }
        case .brown:
            run(&s, left, right, frameCount) { $0.f0.process($0.brown.next()) }
        case .grey:
            run(&s, left, right, frameCount) {
                $0.f4.process($0.f3.process($0.f2.process($0.f1.process($0.f0.process($0.pink.next())))))
            }
        case .blue:
            run(&s, left, right, frameCount) {
                let x = $0.pink.next()
                let y = x - $0.previous
                $0.previous = x
                return y
            }
        case .violet:
            run(&s, left, right, frameCount) {
                let x = $0.white.next()
                let y = x - $0.previous
                $0.previous = x
                return y
            }
        case .green:
            run(&s, left, right, frameCount) {
                let x = $0.pink.next()
                return $0.f1.process($0.f0.process(x)) + x * 0.08
            }
        case .deep:
            run(&s, left, right, frameCount) { $0.f2.process($0.f1.process($0.f0.process($0.brown.next()))) }
        case .soft:
            run(&s, left, right, frameCount) { $0.f0.process($0.pink.next()) }
        }
    }

    /// Mid/side mix of the two chains: L = (a + w·b)·norm·kGain, R = (a − w·b)·norm·kGain, then the soft ceiling.
    @inline(__always)
    private func run(_ s: inout State, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
                     _ frameCount: Int, _ chains: (inout State) -> SIMD2<Float>) {
        let gain = kGain
        for i in 0..<frameCount {
            if s.controlPhase == 0 {
                s.width = s.widthSmoother.next(targets[0])
                s.norm = 1 / (1 + s.width * s.width).squareRoot()
            }
            s.controlPhase = (s.controlPhase + 1) & (NoiseEngine.controlPeriod - 1)
            let ab = chains(&s)
            let g = s.norm * gain
            let b = ab[1] * s.width
            left[i] = SoftClip.ceiling((ab[0] + b) * g)
            right[i] = SoftClip.ceiling((ab[0] - b) * g)
        }
    }

    public func reset() {
        state = State(variant: variant, seed: seed, sampleRate: sampleRate, width: targets[0])
    }

    /// Current smoothed value of a parameter (tests only).
    internal func debugSmoothed(_ key: String) -> Float {
        key == "stereoWidth" ? state.width : 0
    }
}
