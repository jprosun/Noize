import Foundation
import simd

/// Ve sầu (`insects`/`cicadas`), do `InsectsEngine` giao lại. Mỗi con là chuỗi xung tymbal (150–450 xung/giây, lệch nhịp
/// ±2%) kích bộ cộng hưởng bụng quanh `pitchHz` (±15% mỗi con, Q≈22) nên ra tiếng rè có cao độ; nửa số con kêu theo cụm
/// 12–30 Hz. Một đợt kêu: lên 0,8–2 s (to dần, nhịp nhanh dần, cao độ nhích 5%), giữ 3–15 s (rung nhẹ), tắt 1–3 s (nhịp
/// chậm dần), rồi nghỉ; nhiều con so le thành dàn đồng ca. `density`: số con (1–8) và độ dày; `pitchHz`: tần số cộng hưởng.
final class CicadaEngine: AlgoDelegate {
    private struct Bug {
        var phase = 0                     // 0 nghỉ, 1 lên, 2 giữ, 3 tắt
        var t: Float = 0
        var len: Float = 1
        var rest: Float = 1
        var ratio: Float = 1
        var rate: Float = 300
        var gateHz: Float = 0
        var amp: Float = 0.5
        var trem: Float = 0
        var tremHz: Float = 5
    }

    /// Tám con trong một làn SIMD: chuỗi xung, cổng cụm, cộng hưởng bụng (cực phức), pan.
    private struct Lanes {
        var phase = SIMD8<UInt32>(), inc = SIMD8<UInt32>()
        var prev = SIMD8<Float>()
        var gph = SIMD8<UInt32>(), ginc = SIMD8<UInt32>(), depth = SIMD8<Float>()
        var zr = SIMD8<Float>(), zi = SIMD8<Float>(), pr = SIMD8<Float>(), pi = SIMD8<Float>()
        var drive = SIMD8<Float>()
        var amp = SIMD8<Float>(), ampStep = SIMD8<Float>()
        var gl = SIMD8<Float>(), gr = SIMD8<Float>()
    }

    private struct State {
        var phase = 0
        var rng: Rng
        var pitch: Smoother
        var bursts = 0
    }

    private static let count = 8
    private static let kGain: Float = 21
    private let sampleRate: Double
    private let sr: Float
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>   // 0 density, 1 pitchHz
    private let bugs: UnsafeMutablePointer<Bug>
    private let lanes: UnsafeMutablePointer<Lanes>
    private let reflections: EarlyReflections
    private var st: State

    /// Số đợt kêu đã bắt đầu.
    var debugEventCount: Int { st.bursts }

    init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 2)
        targets[0] = AlgoKit.clamp(config.value("density", 0.7), 0, 1)
        targets[1] = AlgoKit.clamp(config.value("pitchHz", 6000), 2000, 8000)
        bugs = .allocate(capacity: CicadaEngine.count)
        bugs.initialize(repeating: Bug(), count: CicadaEngine.count)
        lanes = .allocate(capacity: 1)
        lanes.initialize(to: Lanes())
        reflections = EarlyReflections(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 9), sizeMs: 28,
                                       dampingHz: 7000, mix: 0.15)
        st = State(rng: Rng(seed: Rng.derive(config.seed, 1)),
                   pitch: AlgoKit.controlSmoother(timeMs: 300, sampleRate: config.sampleRate, initial: targets[1]))
        setup()
    }

    deinit {
        targets.deallocate()
        bugs.deinitialize(count: CicadaEngine.count)
        bugs.deallocate()
        lanes.deinitialize(count: 1)
        lanes.deallocate()
    }

    func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "density": targets[0] = min(max(value, 0), 1)
        case "pitchHz": targets[1] = min(max(value, 2000), 8000)
        default: break
        }
    }

    func reset() {
        st = State(rng: Rng(seed: Rng.derive(seed, 1)),
                   pitch: AlgoKit.controlSmoother(timeMs: 300, sampleRate: sampleRate, initial: targets[1]))
        lanes.pointee = Lanes()
        reflections.reset()
        setup()
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "pitchHz": return st.pitch.current
        case "density": return targets[0]
        default: return 0
        }
    }

    private func setup() {
        for i in 0..<CicadaEngine.count {
            var rng = Rng(seed: Rng.derive(seed, UInt64(200 + i)))
            var b = Bug()
            b.ratio = rng.range(0.85, 1.15)
            b.rate = rng.range(150, 450)
            b.gateHz = rng.chance(0.5) ? rng.range(12, 30) : 0
            let dist = rng.uniform()
            b.amp = 0.3 + 0.7 * powf(1 - dist, 1.5)
            b.tremHz = rng.range(4, 8)
            b.rest = rng.range(0, 6)
            bugs[i] = b
            let (gl, gr) = FastMath.pan(rng.range(-0.85, 0.85))
            lanes.pointee.gl[i] = gl
            lanes.pointee.gr[i] = gr
            lanes.pointee.phase[i] = UInt32(truncatingIfNeeded: rng.next() >> 32)
            lanes.pointee.gph[i] = UInt32(truncatingIfNeeded: rng.next() >> 32)
            lanes.pointee.depth[i] = b.gateHz > 0 ? 0.75 : 0
            lanes.pointee.ginc[i] = UInt32(b.gateHz / sr * 4_294_967_296)
        }
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var offset = 0
        while offset < frameCount {
            if st.phase == 0 { control() }
            let n = min(frameCount - offset, AlgoKit.control - st.phase)
            segment(left + offset, right + offset, n)
            st.phase = (st.phase + n) & (AlgoKit.control - 1)
            offset += n
        }
    }

    private func control() {
        let dt = Float(AlgoKit.control) / sr
        let density = targets[0]
        let pitch = st.pitch.next(targets[1])
        let wanted = 1 + Int((7 * density).rounded())
        let k = 1 / Float(AlgoKit.control)
        for i in 0..<CicadaEngine.count {
            var b = bugs[i]
            var level: Float = 0
            var speed: Float = 1
            var lift: Float = 1
            switch b.phase {
            case 0:
                b.rest -= dt
                if b.rest <= 0 {
                    if i < wanted {
                        b.phase = 1
                        b.t = 0
                        b.len = st.rng.range(0.8, 2)
                        st.bursts += 1
                    } else {
                        b.rest = 1                       // con thừa: chờ tiếp
                    }
                }
            case 1:
                b.t += dt
                let e = min(b.t / b.len, 1)
                level = e * e
                speed = 0.6 + 0.4 * e
                lift = 1 + 0.05 * e
                if b.t >= b.len {
                    b.phase = 2
                    b.t = 0
                    b.len = st.rng.range(3, 15)
                }
            case 2:
                b.t += dt
                b.trem += b.tremHz * dt
                b.trem -= b.trem.rounded(.down)
                level = 1 - 0.2 * (0.5 + 0.5 * sinf(2 * Float.pi * b.trem))
                lift = 1.05
                if b.t >= b.len {
                    b.phase = 3
                    b.t = 0
                    b.len = st.rng.range(1, 3)
                }
            default:
                b.t += dt
                let x = min(b.t / b.len, 1)
                level = expf(-4.6 * x)
                speed = 1 - 0.35 * x
                lift = 1.05 - 0.04 * x
                if b.t >= b.len {
                    b.phase = 0
                    b.rest = st.rng.range(2, 15) * max(1.5 - density, 0.2)
                    level = 0
                }
            }
            bugs[i] = b
            let jitter = 1 + 0.04 * (st.rng.uniform() - 0.5)
            lanes.pointee.inc[i] = UInt32(min(b.rate * speed * jitter / sr, 0.45) * 4_294_967_296)
            let fc = min(pitch * b.ratio * lift, 0.42 * sr)
            let radius = expf(-Float.pi * fc / (22 * sr))
            let (c, s) = FastMath.unitRotor(2 * Float.pi * fc / sr)
            lanes.pointee.pr[i] = radius * c
            lanes.pointee.pi[i] = radius * s
            lanes.pointee.drive[i] = 1 - radius
            lanes.pointee.ampStep[i] = (level * b.amp - lanes.pointee.amp[i]) * k
        }
    }

    private func segment(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        var g = lanes.pointee
        let mant = SIMD8<UInt32>(repeating: 0x3F80_0000)
        let one = SIMD8<Float>(repeating: 1)
        let half = SIMD8<Float>(repeating: 0.5)
        for i in 0..<n {
            g.phase &+= g.inc
            let saw = (unsafeBitCast((g.phase &>> 9) | mant, to: SIMD8<Float>.self) - 1.5) * 2
            let pulse = g.prev - saw                     // ≈ 2 ở mỗi lần tymbal bật, gần 0 còn lại
            g.prev = saw
            g.gph &+= g.ginc
            let q = (unsafeBitCast((g.gph &>> 9) | mant, to: SIMD8<Float>.self) - 1.5) * 2
            let wave = 4 * q * (one - simd_abs(q))
            let gate = one - g.depth * half * (one - wave)
            g.amp += g.ampStep
            let x = pulse * gate * g.amp
            let a = g.zr * g.pr - g.zi * g.pi + x * g.drive + 1e-20
            let b = g.zr * g.pi + g.zi * g.pr
            g.zr = a
            g.zi = b
            let yl = b * g.gl, yr = b * g.gr
            let hl = yl.lowHalf + yl.highHalf, hr = yr.lowHalf + yr.highHalf
            l[i] = hl.sum()
            r[i] = hr.sum()
        }
        lanes.pointee = g
        reflections.process(left: l, right: r, frameCount: n)
        let k = CicadaEngine.kGain
        for i in 0..<n {
            l[i] = SoftClip.ceiling(l[i] * k)
            r[i] = SoftClip.ceiling(r[i] * k)
        }
    }
}
