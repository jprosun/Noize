import Foundation

/// Engine "train" (night_train): ngồi trong toa tàu đêm. Tiếng ầm trầm liên tục, "cạch cạch… cạch cạch" theo từng khớp ray
/// (hai giá chuyển hướng, mỗi giá hai trục), toa lắc nhẹ làm âm lúc đục lúc trong; thỉnh thoảng qua ghi hoặc qua cầu
/// (docs/04b mục 7). Tốc độ tàu đổi từ từ (làm mượt 3 giây).
/// Nâng độ thật (noize-sound-algo): mỗi tiếng cạch là va chạm ồn qua cộng hưởng 280–650 Hz kèm "tách" kim loại ở giá gần,
/// và gõ vào thân toa tám mode (38–330 Hz) nên toa ngân "bùm" theo; khớp ray to nhỏ không đều, thỉnh thoảng một khớp xấu;
/// toa trước và toa sau cạch nhỏ, đục hơn ở độ lệch cố định trong chu kỳ; tiếng lăn bánh có tâm dải tăng theo tốc độ.
public final class TrainEngine: SoundGenerator {
    private struct Pending {
        var t: Float = -1
        var amp: Float = 0
        var pan: Float = 0
        var near: Float = 1
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var brownL: BrownNoise, brownR: BrownNoise
        var hpL = Biquad(), hpR = Biquad(), lpL = Biquad(), lpR = Biquad()
        var pink: PinkNoise
        var midBp = Biquad()
        var peakL = Biquad(), peakR = Biquad()
        var cutL = Biquad(), cutR = Biquad()
        var lfoPhase: Float = 0
        var walk: RandomWalk
        var speed: Smoother, bridge: Smoother
        var gRumble = LifeRamp(), gMid = LifeRamp()
        var jointTimer: Float = 0
        var switchTimer: Float = 0          // đếm ngược tới lần qua ghi kế
        var switchBurst = 0                 // số tiếng cạch còn lại trong cụm qua ghi
        var switchGap: Float = 0
        var bridgeTimer: Float = 0
        var bridgeLeft: Float = 0
        var bridgeOn = false
        var joints = 0
        var body = ModalBody()
        var midHz: Float = 0
    }

    private static let pendingCount = 16

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 speed
    private let pending: UnsafeMutablePointer<Pending>
    private let impacts: ImpactBank
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float = 1.62
    private let rhoCross: Float = 0.6                      // √(1 − 0,8²)

    /// Số khớp ray đã đi qua.
    var debugEventCount: Int { s.pointee.joints }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("speed", 0.5), 0, 1)
        pending = .allocate(capacity: TrainEngine.pendingCount)
        pending.initialize(repeating: Pending(), count: TrainEngine.pendingCount)
        impacts = ImpactBank(capacity: 24, sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 100))
        s = .allocate(capacity: 1)
        s.initialize(to: TrainEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets))
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        pending.deinitialize(count: TrainEngine.pendingCount)
        pending.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "speed" { targets[0] = LifeMath.clamp(value, 0, 1) }
    }

    public func reset() {
        s.pointee = TrainEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets)
        for i in 0..<TrainEngine.pendingCount { pending[i] = Pending() }
        impacts.reset()
    }

    func debugSmoothed(_ key: String) -> Float { key == "speed" ? s.pointee.speed.current : 0 }

    private static func makeState(seed: UInt64, sampleRate: Double, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var rng = Rng(seed: Rng.derive(seed, 0))
        var st = State(
            rng: rng,
            brownL: BrownNoise(seed: Rng.derive(seed, 1), sampleRate: sampleRate),
            brownR: BrownNoise(seed: Rng.derive(seed, 2), sampleRate: sampleRate),
            pink: PinkNoise(seed: Rng.derive(seed, 3)),
            walk: RandomWalk(seed: Rng.derive(seed, 4), sampleRate: cr, minPeriodS: 4, maxPeriodS: 10),
            speed: Smoother(timeMs: 3000, sampleRate: cr, initial: targets[0]),
            bridge: Smoother(timeMs: 1000, sampleRate: cr, initial: 0))
        st.hpL.setHighpass(30, q: 0.707, sampleRate: sampleRate)
        st.hpR.setHighpass(30, q: 0.707, sampleRate: sampleRate)
        st.midBp.setBandpass(450, q: 0.5, sampleRate: sampleRate)
        st.cutL.setLowpass(3000, q: 0.707, sampleRate: sampleRate)
        st.cutR.setLowpass(3000, q: 0.707, sampleRate: sampleRate)
        // thân toa: sàn và vỏ thép, mode trầm tắt nhanh
        st.body.tune(frequencies: SIMD8(38, 55, 72, 96, 130, 175, 240, 330), q: SIMD8(6, 7, 8, 9, 10, 11, 12, 14),
                     gains: SIMD8(1, 0.9, 0.8, 0.7, 0.55, 0.45, 0.35, 0.25), sampleRate: sampleRate)
        st.lfoPhase = rng.uniform()
        st.jointTimer = rng.range(0.2, 1.0)
        st.switchTimer = rng.range(20, 120)
        st.bridgeTimer = rng.range(30, 150)
        st.rng = rng
        return st
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var done = 0
        while done < frameCount {
            if s.pointee.ctl == 0 {
                control()
                s.pointee.ctl = LifeConst.controlBlock
            }
            let n = min(s.pointee.ctl, frameCount - done)
            process(left + done, right + done, n)
            s.pointee.ctl -= n
            done += n
        }
    }

    /// Một tiếng cạch: bánh xe dập qua khe ray. `near` 0…1: giá gần chỗ ngồi thì sáng và rõ hơn.
    private func startClack(amp: Float, pan: Float, near: Float = 1) {
        let st = s
        let sign: Float = st.pointee.rng.chance(0.5) ? 1 : -1
        impacts.trigger(frequencyHz: st.pointee.rng.range(280, 650), q: st.pointee.rng.range(1.6, 3), amplitude: 0.5 * amp,
                        attackMs: 0.8, decayMs: st.pointee.rng.range(18, 40), click: 0.6 * sign, pan: pan)
        if near > 0.5 {
            impacts.trigger(frequencyHz: st.pointee.rng.range(1500, 2600), q: st.pointee.rng.range(4, 8), amplitude: 0.12 * amp * near,
                            attackMs: 0.3, decayMs: st.pointee.rng.range(6, 12), click: 0, pan: pan)
        }
        var w = SIMD8<Float>()
        for k in 0..<8 { w[k] = st.pointee.rng.range(0.2, 1) * (st.pointee.rng.chance(0.5) ? 1 : -1) }
        st.pointee.body.strike(amplitude: 0.12 * amp, weights: w)
    }

    private func schedule(_ t: Float, amp: Float, pan: Float, near: Float) {
        for i in 0..<TrainEngine.pendingCount where pending[i].t < 0 {
            pending[i] = Pending(t: t, amp: amp, pan: pan, near: near)
            return
        }
    }

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        let sp = st.pointee.speed.next(targets[0])
        let vMs = (30 + 60 * sp) / 3.6                       // m/s
        let delta = 2.5 / vMs                                // khoảng hai trục trong cặp
        let bogie = 14 / vMs                                 // giá sau đến sau giá trước
        // toa lắc: tần số cắt của ầm lúc đục lúc trong
        st.pointee.lfoPhase += 0.3 * dt
        st.pointee.lfoPhase -= st.pointee.lfoPhase.rounded(.down)
        let walk = st.pointee.walk.next()
        var lpHz = 250 * (1 + 0.25 * sinf(2 * Float.pi * st.pointee.lfoPhase) + 0.1 * (walk - 0.5))

        // qua cầu: ầm rỗng hơn 5–10 giây
        st.pointee.bridgeTimer -= dt
        if st.pointee.bridgeOn {
            st.pointee.bridgeLeft -= dt
            if st.pointee.bridgeLeft <= 0 { st.pointee.bridgeOn = false; st.pointee.bridgeTimer = st.pointee.rng.range(120, 240) }
        } else if st.pointee.bridgeTimer <= 0 {
            st.pointee.bridgeOn = true
            st.pointee.bridgeLeft = st.pointee.rng.range(5, 10)
        }
        let bridge = st.pointee.bridge.next(st.pointee.bridgeOn ? 1 : 0)
        lpHz *= 1 - 0.15 * bridge

        // lịch cạch đang chờ
        for i in 0..<TrainEngine.pendingCount where pending[i].t >= 0 {
            pending[i].t -= dt
            if pending[i].t < 0 {
                startClack(amp: pending[i].amp, pan: pending[i].pan, near: pending[i].near)
                pending[i].t = -1
            }
        }

        // khớp ray kế: 4 tiếng cạch (giá trước: 0 và Δ; giá sau: bogie và bogie + Δ); khớp to nhỏ không đều
        st.pointee.jointTimer -= dt
        if st.pointee.jointTimer <= 0 {
            let jointPeriod = 25 / vMs
            st.pointee.jointTimer += jointPeriod * (1 + 0.03 * st.pointee.rng.bipolar())
            var q = st.pointee.rng.range(0.7, 1.25)
            if st.pointee.rng.chance(0.07) { q *= 1.6 }
            let a0 = q * 1.0 * (1 + 0.15 * st.pointee.rng.bipolar())
            let a1 = q * 0.85 * (1 + 0.15 * st.pointee.rng.bipolar())
            let a2 = q * 0.6 * (1 + 0.15 * st.pointee.rng.bipolar())
            let a3 = q * 0.5 * (1 + 0.15 * st.pointee.rng.bipolar())
            schedule(delta, amp: a1, pan: -0.15, near: 1)
            schedule(bogie, amp: a2, pan: 0.15, near: 0.4)
            schedule(bogie + delta, amp: a3, pan: 0.15, near: 0.4)
            // toa trước (dài 24,3 m) và toa sau (26,2 m): cạch nhỏ, đục, lệch cố định trong chu kỳ
            let ahead = 20.8 / vMs, behind = 4.7 / vMs
            schedule(ahead, amp: 0.3 * q, pan: -0.5, near: 0)
            schedule(ahead + delta, amp: 0.26 * q, pan: -0.5, near: 0)
            schedule(behind, amp: 0.28 * q, pan: 0.5, near: 0)
            schedule(behind + delta, amp: 0.24 * q, pan: 0.5, near: 0)
            st.pointee.joints += 1
            startClack(amp: a0, pan: -0.15, near: 1)
        }

        // qua ghi: cụm 3–6 tiếng cạch không đều trong 1,5 giây
        st.pointee.switchTimer -= dt
        if st.pointee.switchBurst == 0 {
            if st.pointee.switchTimer <= 0 {
                st.pointee.switchBurst = Int(st.pointee.rng.range(3, 7))
                st.pointee.switchGap = 0
            }
        } else {
            st.pointee.switchGap -= dt
            if st.pointee.switchGap <= 0 {
                startClack(amp: st.pointee.rng.range(0.6, 1.0), pan: st.pointee.rng.range(-0.3, 0.3))
                st.pointee.switchBurst -= 1
                st.pointee.switchGap = st.pointee.rng.range(0.1, 0.45)
                if st.pointee.switchBurst == 0 { st.pointee.switchTimer = st.pointee.rng.range(60, 180) }
            }
        }

        let n = LifeConst.controlBlock
        let level = 0.7 + 0.6 * sp
        st.pointee.gRumble.set(level, over: n)
        st.pointee.gMid.set(0.3 * level * (0.6 + 0.8 * sp), over: n)
        // tiếng lăn bánh: độ nhám ray có bước sóng cố định nên tâm dải đi theo tốc độ
        let midHz = 300 + 400 * sp
        if abs(midHz - st.pointee.midHz) > 5 {
            st.pointee.midHz = midHz
            st.pointee.midBp.setBandpass(midHz, q: 0.5, sampleRate: sampleRate)
        }
        switch tick & 3 {
        case 0: st.pointee.lpL.setLowpass(lpHz, q: 0.707, sampleRate: sampleRate)
        case 1: st.pointee.lpR.setLowpass(lpHz, q: 0.707, sampleRate: sampleRate)
        case 2: st.pointee.peakL.setPeak(150, q: 1, gainDb: 2 * bridge, sampleRate: sampleRate)
        default: st.pointee.peakR.setPeak(150, q: 1, gainDb: 2 * bridge, sampleRate: sampleRate)
        }
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let useBridge = st.pointee.bridgeOn || st.pointee.bridge.current > 0.01
        for i in 0..<n {
            let gr = st.pointee.gRumble.next(), gm = st.pointee.gMid.next()
            let b1 = st.pointee.brownL.next(), b2 = st.pointee.brownR.next()
            let bl = b1, br = 0.8 * b1 + rhoCross * b2
            var l = st.pointee.lpL.process(st.pointee.hpL.process(bl)) * gr
            var r = st.pointee.lpR.process(st.pointee.hpR.process(br)) * gr
            if useBridge {
                l = st.pointee.peakL.process(l)
                r = st.pointee.peakR.process(r)
            }
            let mid = st.pointee.midBp.process(st.pointee.pink.next()) * gm
            l += mid
            r += mid
            let boom = st.pointee.body.process(0)
            left[i] = l + boom
            right[i] = r + 0.9 * boom
        }
        impacts.render(addingTo: left, right: right, frameCount: n)
        for i in 0..<n {
            let l = st.pointee.cutL.process(left[i]), r = st.pointee.cutR.process(right[i])
            left[i] = LifePeak.limit(l * outputGain)
            right[i] = LifePeak.limit(r * outputGain)
        }
    }
}
