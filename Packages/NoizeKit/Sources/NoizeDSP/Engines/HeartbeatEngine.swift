import Foundation

/// Engine "heartbeat": calm = "thình… thịch" áp tai lên ngực; womb = nhịp đục chìm trong tiếng ù và tiếng máu "vù" (docs/04b mục 5).
/// Mỗi nhịp gồm S1 và S2: sine trượt tần số × bao hình ngắn, làm giàu họa âm bằng SoftClip để loa điện thoại vẫn nghe được,
/// cộng một chớp nhiễu mềm. Nhịp có co giãn tự nhiên (HRV ±2%), đổi bpm chuyển dần qua 3 nhịp.
public final class HeartbeatEngine: SoundGenerator {
    private static let variantNames = ["calm", "womb"]

    private struct Voice {
        var osc: SineOsc
        var body: SineOsc                // thành phần thân ~3× tần số gốc (120–200 Hz) để loa điện thoại vẫn phát ra
        var env = ExpDecay()
        var t: Float = 0                // giây từ lúc kích (cập nhật ở khối điều khiển)
        var f0: Float = 42, df: Float = 18, tau: Float = 0.03
        var active = false
        var clickPos = 0
        var clickLen = 0
        var clickAmp: Float = 0
        var bodyGain: Float = 0.55
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var now: Double = 0
        var nextBeat: Double = 0
        var nextS2: Double = 0
        var nextVu: Double = 0
        var s2Pending = false
        var vuPending = false
        var s1: Voice, s2: Voice
        var click: WhiteNoise
        var clickLp = OnePole()
        var voiceLp = Biquad()
        var brownL: BrownNoise, brownR: BrownNoise
        var bgLpL = Biquad(), bgLpR = Biquad()
        var vuNoise: PinkNoise
        var vuBp = Biquad()
        var vuEnv = ExpDecay()
        var floorNoise: PinkNoise
        var floorLp = OnePole()
        var walk: RandomWalk
        var hrvSlow: Float = 0
        var currentPeriod: Double = 1
        var transStart: Double = 1
        var transCount = 3
        var lastTargetBpm: Float = 0
        var beats = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 bpm
    private let hann: LifeTable
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float
    private let backgroundGain: Float
    private let vuGain: Float
    private let floorGain: Float                  // nền nhiễu mỏng (hơi thở, ồn ngực/bụng) — giữ phổ không toàn tần thấp

    /// Số nhịp tim (S1) đã kích.
    var debugEventCount: Int { s.pointee.beats }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = HeartbeatEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        outputGain = index == 0 ? 0.5 : 0.7
        backgroundGain = index == 0 ? 0 : 0.6
        vuGain = index == 0 ? 0 : 0.5
        floorGain = index == 0 ? 0.04 : 0.2
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("bpm", index == 0 ? 60 : 72), 40, 120)
        hann = LifeTable(count: 256) { x in 0.5 - 0.5 * cosf(2 * Float.pi * x) }
        s = .allocate(capacity: 1)
        s.initialize(to: HeartbeatEngine.makeState(seed: seed, sampleRate: sampleRate, variant: index, targets: targets))
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "bpm" { targets[0] = LifeMath.clamp(value, 40, 120) }
    }

    public func reset() {
        s.pointee = HeartbeatEngine.makeState(seed: seed, sampleRate: sampleRate, variant: variant, targets: targets)
    }

    func debugSmoothed(_ key: String) -> Float {
        key == "bpm" ? Float(60 / s.pointee.currentPeriod) : 0
    }

    private static func makeState(seed: UInt64, sampleRate: Double, variant: Int,
                                  targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var rng = Rng(seed: Rng.derive(seed, 0))
        var st = State(
            rng: rng,
            s1: Voice(osc: SineOsc(sampleRate: sampleRate, phase: 0), body: SineOsc(sampleRate: sampleRate, phase: 0.25)),
            s2: Voice(osc: SineOsc(sampleRate: sampleRate, phase: 0), body: SineOsc(sampleRate: sampleRate, phase: 0.25)),
            click: WhiteNoise(seed: Rng.derive(seed, 1)),
            brownL: BrownNoise(seed: Rng.derive(seed, 2), sampleRate: sampleRate),
            brownR: BrownNoise(seed: Rng.derive(seed, 3), sampleRate: sampleRate),
            vuNoise: PinkNoise(seed: Rng.derive(seed, 4)),
            floorNoise: PinkNoise(seed: Rng.derive(seed, 6)),
            walk: RandomWalk(seed: Rng.derive(seed, 5), sampleRate: cr, minPeriodS: 4, maxPeriodS: 10))
        st.clickLp.setLowpass(cutoffHz: 600, sampleRate: sampleRate)
        st.floorLp.setLowpass(cutoffHz: 1800, sampleRate: sampleRate)
        st.voiceLp.setLowpass(variant == 0 ? 900 : 200, q: 0.707, sampleRate: sampleRate)
        st.bgLpL.setLowpass(300, q: 0.707, sampleRate: sampleRate)
        st.bgLpR.setLowpass(300, q: 0.707, sampleRate: sampleRate)
        st.vuBp.setBandpass(250, q: 0.9, sampleRate: sampleRate)
        st.currentPeriod = Double(60 / targets[0])
        st.transStart = st.currentPeriod
        st.lastTargetBpm = targets[0]
        st.nextBeat = Double(rng.range(0.15, 0.5)) * sampleRate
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

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        st.pointee.hrvSlow = 0.02 * (2 * st.pointee.walk.next() - 1)
        if st.pointee.s1.active {
            st.pointee.s1.t += dt
            let f = st.pointee.s1.f0 + st.pointee.s1.df * expf(-st.pointee.s1.t / st.pointee.s1.tau)
            st.pointee.s1.osc.setFrequency(f)
            st.pointee.s1.body.setFrequency(3 * f)
            if !st.pointee.s1.env.isActive { st.pointee.s1.active = false }
        }
        if st.pointee.s2.active {
            st.pointee.s2.t += dt
            let f = st.pointee.s2.f0 + st.pointee.s2.df * expf(-st.pointee.s2.t / st.pointee.s2.tau)
            st.pointee.s2.osc.setFrequency(f)
            st.pointee.s2.body.setFrequency(3 * f)
            if !st.pointee.s2.env.isActive { st.pointee.s2.active = false }
        }
    }

    /// Kích S1, hẹn S2 và "vù"; tính chu kỳ tới (HRV, chuyển bpm qua 3 nhịp).
    private func beat() {
        let st = s
        let a1 = 1 + 0.06 * st.pointee.rng.bipolar()
        st.pointee.s1.f0 = 42 * (1 + 0.15 * st.pointee.rng.bipolar())
        st.pointee.s1.df = 18 * (1 + 0.3 * st.pointee.rng.bipolar())
        st.pointee.s1.tau = 0.03 * (1 + 0.3 * st.pointee.rng.bipolar())
        st.pointee.s1.bodyGain = 0.55 * (1 + 0.3 * st.pointee.rng.bipolar())
        st.pointee.s1.t = 0
        st.pointee.s1.osc.setFrequency(60)
        st.pointee.s1.body.setFrequency(180)
        st.pointee.s1.env.trigger(attackMs: 8, decayS: 0.035, peak: a1, sampleRate: sampleRate)
        st.pointee.s1.active = true
        st.pointee.s1.clickPos = 0
        st.pointee.s1.clickLen = max(Int(0.006 * sampleRate), 1)
        st.pointee.s1.clickAmp = 0.2
        st.pointee.beats += 1

        // chu kỳ: bpm đổi thì chuyển tuyến tính qua 3 nhịp
        let target = targets[0]
        if target != st.pointee.lastTargetBpm {
            st.pointee.lastTargetBpm = target
            st.pointee.transStart = st.pointee.currentPeriod
            st.pointee.transCount = 0
        }
        if st.pointee.transCount < 3 { st.pointee.transCount += 1 }
        let goal = Double(60 / target)
        let fraction = Double(st.pointee.transCount) / 3
        st.pointee.currentPeriod = st.pointee.transStart + (goal - st.pointee.transStart) * fraction
        let hrv = min(max(st.pointee.hrvSlow + 0.007 * st.pointee.rng.bipolar(), -0.02), 0.02)
        let period = st.pointee.currentPeriod * Double(1 + hrv)

        let s2Offset = min(max(0.3 * period, 0.15), 0.33)
        st.pointee.nextS2 = st.pointee.now + s2Offset * sampleRate
        st.pointee.s2Pending = true
        if variant == 1 {
            st.pointee.nextVu = st.pointee.now + 0.08 * period * sampleRate
            st.pointee.vuPending = true
        }
        st.pointee.nextBeat += period * sampleRate
    }

    private func triggerS2() {
        let st = s
        let a2 = 0.7 * (1 + 0.06 * st.pointee.rng.bipolar())
        st.pointee.s2.f0 = 50 * (1 + 0.15 * st.pointee.rng.bipolar())
        st.pointee.s2.df = 15 * (1 + 0.3 * st.pointee.rng.bipolar())
        st.pointee.s2.tau = 0.025 * (1 + 0.3 * st.pointee.rng.bipolar())
        st.pointee.s2.bodyGain = 0.55 * (1 + 0.3 * st.pointee.rng.bipolar())
        st.pointee.s2.t = 0
        st.pointee.s2.osc.setFrequency(65)
        st.pointee.s2.body.setFrequency(195)
        st.pointee.s2.env.trigger(attackMs: 8, decayS: 0.025, peak: a2, sampleRate: sampleRate)
        st.pointee.s2.active = true
        st.pointee.s2.clickPos = 0
        st.pointee.s2.clickLen = max(Int(0.006 * sampleRate), 1)
        st.pointee.s2.clickAmp = 0.15
        st.pointee.s2Pending = false
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let womb = variant == 1
        for i in 0..<n {
            st.pointee.now += 1
            if st.pointee.now >= st.pointee.nextBeat { beat() }
            if st.pointee.s2Pending && st.pointee.now >= st.pointee.nextS2 { triggerS2() }
            if st.pointee.vuPending && st.pointee.now >= st.pointee.nextVu {
                let peak = 0.6 * (1 + 0.1 * st.pointee.rng.bipolar())
                st.pointee.vuEnv.trigger(attackMs: 80, decayS: 0.25 * 6.908, peak: peak, sampleRate: sampleRate)
                st.pointee.vuPending = false
            }
            var x: Float = 0
            if st.pointee.s1.active {
                let e1 = st.pointee.s1.env.next()
                x += (st.pointee.s1.osc.next() + st.pointee.s1.bodyGain * st.pointee.s1.body.next()) * e1
            }
            if st.pointee.s2.active {
                let e2 = st.pointee.s2.env.next()
                x += (st.pointee.s2.osc.next() + st.pointee.s2.bodyGain * st.pointee.s2.body.next()) * e2
            }
            // làm giàu họa âm để loa điện thoại (kém dưới 150 Hz) vẫn phát ra 120–400 Hz
            var y = 0.7 * SoftClip.process(3 * x) + 0.3 * x
            if st.pointee.s1.clickPos < st.pointee.s1.clickLen {
                let w = hann.at(Float(st.pointee.s1.clickPos) / Float(st.pointee.s1.clickLen))
                y += st.pointee.clickLp.process(st.pointee.click.next() * w) * st.pointee.s1.clickAmp
                st.pointee.s1.clickPos += 1
            }
            if st.pointee.s2.clickPos < st.pointee.s2.clickLen {
                let w = hann.at(Float(st.pointee.s2.clickPos) / Float(st.pointee.s2.clickLen))
                y += st.pointee.clickLp.process(st.pointee.click.next() * w) * st.pointee.s2.clickAmp
                st.pointee.s2.clickPos += 1
            }
            var beatSignal = st.pointee.voiceLp.process(y) + st.pointee.floorLp.process(st.pointee.floorNoise.next()) * floorGain
            var outL = beatSignal, outR = beatSignal
            if womb {
                beatSignal *= 1.2
                let b1 = st.pointee.brownL.next(), b2 = st.pointee.brownR.next()
                let bl = b1, br = 0.7 * b1 + 0.714_142_8 * b2
                let vu = st.pointee.vuBp.process(st.pointee.vuNoise.next()) * st.pointee.vuEnv.next() * vuGain
                outL = beatSignal + st.pointee.bgLpL.process(bl) * backgroundGain + vu
                outR = beatSignal + st.pointee.bgLpR.process(br) * backgroundGain + vu
            }
            left[i] = LifePeak.limit(outL * outputGain)
            right[i] = LifePeak.limit(outR * outputGain)
        }
    }
}
