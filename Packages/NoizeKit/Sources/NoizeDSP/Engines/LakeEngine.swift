import Foundation
import simd

/// Sóng hồ vỗ (`waves`/`lake`), do `WavesEngine` giao lại. Mỗi con sóng nhỏ: tiếng nước dâng "xào" lên (ồn hồng mở dần),
/// cú vỗ "óc" vào mạn thuyền/đá (va chạm trầm + thân thuyền rỗng tám mode, tóe cao, vài cú vỗ phụ lệch nhau), rồi nước
/// rút róc rách qua sỏi: dòng bọt van den Doel (1,5–5 mm) và tiếng tách nhỏ thưa dần, cùng tiếng xả nước tắt dần.
/// Nền hồ không bao giờ im (ồn hồng tối, sóng lăn tăn xa). Nhịp sóng lệch ±32%, cứ 3–6 con có một con lớn; dao động
/// chậm kiểu 1/f. `period` áp dụng từ con kế; `size`: độ lớn, độ sáng cú vỗ, độ dày bọt; `distance` (ẩn): lọc xa, vọng.
/// Đợt 5: tiếng xả nước (ồn) tối và nhỏ đi, tóe cao hạ xuống 1,2–3,2 kHz, cú vỗ và bọt róc rách to hơn để tiếng nước
/// có cao độ không bị tiếng xì xào trên 4 kHz át.
final class LakeEngine: AlgoDelegate {
    private struct Wave {
        var active = false
        var t: Float = 0
        var amp: Float = 0
        var pan: Float = 0
        var slapAt: Float = 0.5
        var slapped = false
        var drain: Float = 0       // bọt/giây lúc bắt đầu rút
        var drainTau: Float = 0.6
    }

    private struct Pending {
        var ticks = -1
        var amp: Float = 0
        var pan: Float = 0
    }

    private struct State {
        var phase = 0
        var size: Smoother
        var distance: Smoother
        var sizeNow: Float
        var distanceNow: Float
        var rng: Rng
        var swashNoise: AlgoKit.Pink2
        var washNoise: AlgoKit.Noise2
        var bedNoise: AlgoKit.Pink2
        var swashLP = AlgoKit.Biquad2()
        var swashHP = AlgoKit.OnePole2()
        var washHP = AlgoKit.OnePole2()
        var washLP = AlgoKit.Biquad2()
        var bedLP = AlgoKit.Biquad2()
        var distLP = AlgoKit.Biquad2()
        var hull = ModalBody()
        var drift: FlickerDrift
        var swashL = AlgoKit.Ramp(), swashR = AlgoKit.Ramp()
        var washL = AlgoKit.Ramp(), washR = AlgoKit.Ramp()
        var bedGain = AlgoKit.Ramp()
        var swashCut: Float = 0
        var distCut: Float = 0
        var untilWave: Double
        var bigIn: Int
        var gurgle: AlgoKit.Clock
        var ripple: AlgoKit.Clock
        var trim = AlgoKit.Ramp()
        var events = 0

        init(seed: UInt64, sampleRate: Double, size sz: Float, distance d: Float) {
            let tick = Float(sampleRate) / Float(AlgoKit.control)
            size = AlgoKit.controlSmoother(timeMs: 2000, sampleRate: sampleRate, initial: sz)
            distance = AlgoKit.controlSmoother(timeMs: 1000, sampleRate: sampleRate, initial: d)
            sizeNow = sz
            distanceNow = d
            rng = Rng(seed: Rng.derive(seed, 1))
            swashNoise = AlgoKit.Pink2(seed: Rng.derive(seed, 2))
            washNoise = AlgoKit.Noise2(seed: Rng.derive(seed, 3))
            bedNoise = AlgoKit.Pink2(seed: Rng.derive(seed, 4))
            drift = FlickerDrift(seed: Rng.derive(seed, 5), tickRate: tick, shortestPeriodS: 3, octaves: 4)
            gurgle = AlgoKit.Clock(seed: Rng.derive(seed, 6), sampleRate: sampleRate, rate: 0)
            ripple = AlgoKit.Clock(seed: Rng.derive(seed, 7), sampleRate: sampleRate, rate: 2.5)
            untilWave = Double(rng.range(0.1, 0.8)) * sampleRate
            bigIn = 3 + Int(rng.uniform() * 4)
            washHP.setCutoff(500, sampleRate: sampleRate)
            swashHP.setCutoff(160, sampleRate: sampleRate)
            washLP.setLowpass(2400, q: 0.707, sampleRate: sampleRate)
            bedLP.setLowpass(480, q: 0.707, sampleRate: sampleRate)
            // Thân thuyền gỗ rỗng: mode trầm, Q vừa.
            hull.tune(frequencies: SIMD8(92, 141, 207, 288, 377, 518, 705, 940), q: SIMD8(9, 12, 14, 16, 18, 20, 22, 24),
                      gains: SIMD8(1, 0.9, 0.8, 0.7, 0.55, 0.45, 0.35, 0.25), sampleRate: sampleRate)
        }
    }

    private static let waveCapacity = 4
    private static let pendingCapacity = 16
    private static let kGain: Float = 19.7
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>   // 0 period, 1 size, 2 distance
    private let waves: UnsafeMutablePointer<Wave>
    private let pending: UnsafeMutablePointer<Pending>
    private let impacts: ImpactBank
    private let bubbles: BubbleBank
    private let reflections: EarlyReflections
    private var st: State

    /// Chỉ dùng khi đo: bit 1 nước dâng, 2 nước rút, 4 nền, 8 cú vỗ, 16 róc rách, 32 lăn tăn xa.
    var debugLayers = 0xFF

    private func lf(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    /// Con sóng đã bắt đầu kể từ lúc tạo hoặc reset.
    var debugEventCount: Int { st.events }

    init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        targets = .allocate(capacity: 3)
        targets[0] = AlgoKit.clamp(config.value("period", 4), 4, 20)
        targets[1] = AlgoKit.clamp(config.value("size", 0.25), 0, 1)
        targets[2] = AlgoKit.clamp(config.value("distance", 0.2), 0, 1)
        waves = .allocate(capacity: LakeEngine.waveCapacity)
        waves.initialize(repeating: Wave(), count: LakeEngine.waveCapacity)
        pending = .allocate(capacity: LakeEngine.pendingCapacity)
        pending.initialize(repeating: Pending(), count: LakeEngine.pendingCapacity)
        impacts = ImpactBank(capacity: 32, sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 10))
        bubbles = BubbleBank(capacity: 32, sampleRate: config.sampleRate)
        reflections = EarlyReflections(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 11),
                                       sizeMs: 38, dampingHz: 3500, mix: 0.25)
        st = State(seed: config.seed, sampleRate: config.sampleRate, size: targets[1], distance: targets[2])
        st.trim.snap(LakeEngine.trim(size: targets[1], period: targets[0]))
    }

    deinit {
        targets.deallocate()
        waves.deinitialize(count: LakeEngine.waveCapacity)
        waves.deallocate()
        pending.deinitialize(count: LakeEngine.pendingCapacity)
        pending.deallocate()
    }

    func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "period": targets[0] = min(max(value, 4), 20)
        case "size": targets[1] = min(max(value, 0), 1)
        case "distance": targets[2] = min(max(value, 0), 1)
        default: break
        }
    }

    func reset() {
        for i in 0..<LakeEngine.waveCapacity { waves[i] = Wave() }
        for i in 0..<LakeEngine.pendingCapacity { pending[i] = Pending() }
        impacts.reset()
        bubbles.reset()
        reflections.reset()
        st = State(seed: seed, sampleRate: sampleRate, size: targets[1], distance: targets[2])
        st.trim.snap(LakeEngine.trim(size: targets[1], period: targets[0]))
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "period": return targets[0]
        case "size": return st.sizeNow
        case "distance": return st.distanceNow
        default: return 0
        }
    }

    /// Bù mức để mọi `size`, `period` nằm trong −28…−14 dBFS: −4 dB mỗi đơn vị size quanh 0,25; chu kỳ dài thì sóng
    /// thưa nên nâng lại theo căn bậc 0,4 của chu kỳ.
    private static func trim(size: Float, period: Float) -> Float {
        AlgoKit.db(-4 * (size - 0.25)) * powf(period / 4, 0.4)
    }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = st
        defer { st = s }
        var offset = 0
        while offset < frameCount {
            if s.phase == 0 { control(&s) }
            let n = min(frameCount - offset, AlgoKit.control - s.phase)
            segment(&s, left + offset, right + offset, n)
            s.phase = (s.phase + n) & (AlgoKit.control - 1)
            offset += n
        }
    }

    private func control(_ s: inout State) {
        s.sizeNow = s.size.next(targets[1])
        s.distanceNow = s.distance.next(targets[2])
        let size = s.sizeNow, dist = s.distanceNow
        let dt = Float(AlgoKit.control) / Float(sampleRate)
        let drift = s.drift.next()
        s.trim.aim(LakeEngine.trim(size: size, period: targets[0]))
        // Lịch con sóng.
        s.untilWave -= Double(AlgoKit.control)
        if s.untilWave <= 0 {
            startWave(&s, size: size)
            let p = Double(targets[0]) * Double(s.rng.range(0.68, 1.32))
            s.untilWave += p * sampleRate
        }
        // Đường bao của các con sóng đang chạy.
        var swL: Float = 0, swR: Float = 0, waL: Float = 0, waR: Float = 0, drain: Float = 0
        var drainPan: Float = 0
        for i in 0..<LakeEngine.waveCapacity where waves[i].active {
            var w = waves[i]
            w.t += dt
            let (gl, gr) = FastMath.pan(w.pan)
            if w.t < w.slapAt {
                let x = w.t / w.slapAt
                let e = w.amp * x * x * (3 - 2 * x)
                swL += e * gl
                swR += e * gr
            } else {
                if !w.slapped {
                    w.slapped = true
                    slap(&s, w)
                }
                let after = w.t - w.slapAt
                let e = w.amp * expf(-after / 0.45)
                swL += e * gl
                swR += e * gr
                let wash = w.amp * expf(-after / (0.5 * w.drainTau)) * min(1, after / 0.05)
                waL += wash * gl
                waR += wash * gr
                let d = w.drain * expf(-after / w.drainTau)
                if d > drain { drainPan = w.pan }
                drain += d
                if after > 5 { w.active = false }
            }
            waves[i] = w
        }
        s.swashL.aim(1.0 * swL / (1 + 0.9 * swL) * lf(1))
        s.swashR.aim(1.0 * swR / (1 + 0.9 * swR) * lf(1))
        s.washL.aim(0.1 * waL * lf(2))
        s.washR.aim(0.1 * waR * lf(2))
        s.bedGain.aim(0.04 * (1 + 2 * dist) * (0.5 + 0.5 * size) * AlgoKit.db(2 * drift) * lf(4))
        let cut = 380 + 520 * min(1, swL + swR) + 900 * size
        if abs(cut - s.swashCut) > 8 {
            s.swashCut = cut
            s.swashLP.setLowpass(cut, q: 0.6, sampleRate: sampleRate)
        }
        let dcut = 11_000 * powf(0.1, dist)
        if abs(dcut - s.distCut) > 0.01 * dcut {
            s.distCut = dcut
            s.distLP.setLowpass(dcut, q: 0.707, sampleRate: sampleRate)
        }
        reflections.setMix(0.18 + 0.3 * dist)
        // Nước rút qua sỏi: bọt và tiếng tách thưa dần.
        s.gurgle.setRate(Double(drain))
        for _ in 0..<s.gurgle.take(AlgoKit.control) {
            let pan = min(max(drainPan + s.rng.range(-0.3, 0.3), -1), 1)
            if s.rng.chance(0.65) {
                let r = BubbleBank.powerLawRadius(minMM: 1.5, maxMM: 5, exponent: 2.3, u: s.rng.uniform())
                bubbles.trigger(radiusMM: r, amplitude: 0.016 * r * s.rng.range(0.55, 1) * lf(16), pan: pan,
                                rise: s.rng.range(0.15, 0.5), attackMs: 0.6)
            } else {
                impacts.trigger(frequencyHz: s.rng.range(900, 3200), q: s.rng.range(1, 2.5), amplitude: s.rng.range(0.012, 0.035) * lf(16),
                                attackMs: 0.1, decayMs: s.rng.range(2, 5), click: 0, pan: pan)
            }
        }
        // Sóng lăn tăn xa: cú vỗ rất nhỏ, tối.
        for _ in 0..<s.ripple.take(AlgoKit.control) {
            impacts.trigger(frequencyHz: s.rng.range(250, 700), q: 1.3, amplitude: s.rng.range(0.008, 0.025) * (0.5 + size) * lf(32),
                            attackMs: 1, decayMs: s.rng.range(15, 40), click: 0, pan: s.rng.range(-1, 1))
        }
        // Cú vỗ phụ đã hẹn.
        for i in 0..<LakeEngine.pendingCapacity where pending[i].ticks >= 0 {
            if pending[i].ticks == 0 {
                let p = pending[i]
                impacts.trigger(frequencyHz: s.rng.range(300, 800), q: 1.4, amplitude: p.amp * lf(8), attackMs: 0.8,
                                decayMs: s.rng.range(12, 30), click: 0, pan: p.pan)
                s.hull.strike(amplitude: 0.05 * p.amp * lf(8), weights: LakeEngine.weights(&s.rng))
                pending[i].ticks = -1
            } else {
                pending[i].ticks -= 1
            }
        }
    }

    private static func weights(_ rng: inout Rng) -> SIMD8<Float> {
        var w = SIMD8<Float>()
        for k in 0..<8 { w[k] = rng.range(0.15, 1) }
        return w
    }

    private func startWave(_ s: inout State, size: Float) {
        s.events += 1
        s.bigIn -= 1
        var big: Float = 1
        if s.bigIn <= 0 {
            big = 1.3
            s.bigIn = 3 + Int(s.rng.uniform() * 4)
        }
        var w = Wave()
        w.active = true
        w.amp = (0.3 + 0.7 * size) * big * s.rng.range(0.75, 1.1)
        w.pan = s.rng.range(-0.5, 0.5)
        w.slapAt = s.rng.range(0.35, 0.7)
        w.drain = (20 + 50 * size) * big * s.rng.range(0.7, 1.2)
        w.drainTau = s.rng.range(0.4, 0.9)
        var slot = 0
        var oldest: Float = -1
        for i in 0..<LakeEngine.waveCapacity {
            if !waves[i].active { slot = i; break }
            if waves[i].t > oldest { oldest = waves[i].t; slot = i }
        }
        waves[slot] = w
    }

    /// Cú vỗ chính: tiếng "óc" trầm, thân thuyền ngân, tóe cao, rồi 1–3 cú phụ.
    private func slap(_ s: inout State, _ w: Wave) {
        let size = s.sizeNow
        let a = w.amp * lf(8)
        impacts.trigger(frequencyHz: s.rng.range(260, 650), q: s.rng.range(1.2, 2), amplitude: 0.4 * a, attackMs: 1.2,
                        decayMs: s.rng.range(18, 40), click: 0, pan: w.pan)
        s.hull.strike(amplitude: 0.045 * a, weights: LakeEngine.weights(&s.rng))
        impacts.trigger(frequencyHz: s.rng.range(1200, 3200) * (0.8 + 0.4 * size), q: 1.2, amplitude: 0.12 * a * (0.5 + size),
                        attackMs: 0.5, decayMs: s.rng.range(8, 20), click: 0, pan: w.pan + s.rng.range(-0.1, 0.1))
        let extra = 1 + Int(s.rng.uniform() * 3)
        let tickS = Float(AlgoKit.control) / Float(sampleRate)
        for _ in 0..<extra {
            let delay = s.rng.range(0.06, 0.25)
            let p = Pending(ticks: Int(delay / tickS), amp: 0.2 * a * s.rng.range(0.4, 1),
                            pan: min(max(w.pan + s.rng.range(-0.25, 0.25), -1), 1))
            for i in 0..<LakeEngine.pendingCapacity where pending[i].ticks < 0 {
                pending[i] = p
                break
            }
        }
    }

    private func segment(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            let sl = s.swashLP.process(s.swashNoise.next())
            let sw = sl - s.swashHP.lowpass(sl)
            let wx = s.washNoise.next()
            let wa = s.washLP.process(wx - s.washHP.lowpass(wx))
            let bed = s.bedLP.process(s.bedNoise.next()) * s.bedGain.next()
            let hull = s.hull.process(0)
            l[i] = sw.x * s.swashL.next() + wa.x * s.washL.next() + bed.x + hull * 0.8
            r[i] = sw.y * s.swashR.next() + wa.y * s.washR.next() + bed.y + hull * 0.6
        }
        impacts.render(addingTo: l, right: r, frameCount: n)
        bubbles.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = LakeEngine.kGain
        for i in 0..<n {
            let y = s.distLP.process(SIMD2(l[i], r[i])) * (s.trim.next() * k)
            l[i] = SoftClip.ceiling(y.x)
            r[i] = SoftClip.ceiling(y.y)
        }
    }
}
