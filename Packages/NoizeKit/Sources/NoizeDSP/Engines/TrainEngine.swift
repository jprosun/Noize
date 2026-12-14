import Foundation

/// Engine "train" (night_train): ngồi trong toa tàu đêm. Tiếng ầm trầm liên tục, "cạch cạch… cạch cạch" theo từng khớp ray
/// (hai giá chuyển hướng, mỗi giá hai trục), toa lắc nhẹ làm âm lúc đục lúc trong; thỉnh thoảng qua ghi hoặc qua cầu
/// (docs/04b mục 7). Tốc độ tàu đổi từ từ (làm mượt 3 giây).
public final class TrainEngine: SoundGenerator {
    private struct Clack {
        var bp1 = Biquad(), bp2 = Biquad()
        var thump: SineOsc
        var thumpEnv = ExpDecay()
        var noise: WhiteNoise
        var lp = OnePole()
        var noisePos = 0, noiseLen = 1
        var impulse: Float = 0
        var amp: Float = 0
        var panL: Float = 0, panR: Float = 0
        var ringLeft = 0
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
        var pendingT: (Float, Float, Float, Float) = (-1, -1, -1, -1)
        var pendingAmp: (Float, Float, Float, Float) = (0, 0, 0, 0)
        var pendingPan: (Float, Float, Float, Float) = (0, 0, 0, 0)
        var switchTimer: Float = 0          // đếm ngược tới lần qua ghi kế
        var switchBurst = 0                 // số tiếng cạch còn lại trong cụm qua ghi
        var switchGap: Float = 0
        var bridgeTimer: Float = 0
        var bridgeLeft: Float = 0
        var bridgeOn = false
        var joints = 0
        var voiceCursor = 0
    }

    private static let voiceCount = 8

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 speed
    private let voices: UnsafeMutablePointer<Clack>
    private let hann: LifeTable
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
        hann = LifeTable(count: 256) { x in 0.5 - 0.5 * cosf(2 * Float.pi * x) }
        voices = .allocate(capacity: TrainEngine.voiceCount)
        for i in 0..<TrainEngine.voiceCount {
            voices.advanced(by: i).initialize(to: Clack(thump: SineOsc(sampleRate: config.sampleRate, phase: 0),
                                                       noise: WhiteNoise(seed: Rng.derive(config.seed, UInt64(100 + i)))))
        }
        s = .allocate(capacity: 1)
        s.initialize(to: TrainEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets))
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        voices.deinitialize(count: TrainEngine.voiceCount)
        voices.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "speed" { targets[0] = LifeMath.clamp(value, 0, 1) }
    }

    public func reset() {
        s.pointee = TrainEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets)
        for i in 0..<TrainEngine.voiceCount {
            voices[i] = Clack(thump: SineOsc(sampleRate: sampleRate, phase: 0),
                              noise: WhiteNoise(seed: Rng.derive(seed, UInt64(100 + i))))
        }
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

    /// Lấy giọng cạch: giọng rảnh, nếu hết thì cướp giọng sắp tắt nhất.
    private func startClack(amp: Float, pan: Float) {
        let st = s
        var index = -1
        var fewest = Int.max
        for i in 0..<TrainEngine.voiceCount {
            if voices[i].ringLeft == 0 { index = i; break }
            if voices[i].ringLeft < fewest { fewest = voices[i].ringLeft; index = i }
        }
        let f1 = 420 * (1 + 0.04 * st.pointee.rng.bipolar()), f2 = 1900 * (1 + 0.04 * st.pointee.rng.bipolar())
        voices[index].bp1.setBandpass(f1, q: 8, sampleRate: sampleRate)
        voices[index].bp2.setBandpass(f2, q: 12, sampleRate: sampleRate)
        voices[index].bp1.reset(); voices[index].bp2.reset()
        voices[index].thump.setFrequency(70)
        voices[index].thumpEnv.trigger(attackMs: 2, decayS: 0.04, peak: 1, sampleRate: sampleRate)
        voices[index].noisePos = 0
        voices[index].noiseLen = max(Int(0.010 * sampleRate), 1)
        voices[index].impulse = 10.0 * amp
        voices[index].amp = amp
        let gains = Panner.gains(pan: pan)
        voices[index].panL = gains.left
        voices[index].panR = gains.right
        voices[index].ringLeft = Int(0.12 * sampleRate)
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
        if st.pointee.pendingT.0 >= 0 { st.pointee.pendingT.0 -= dt; if st.pointee.pendingT.0 < 0 { startClack(amp: st.pointee.pendingAmp.0, pan: st.pointee.pendingPan.0); st.pointee.pendingT.0 = -1 } }
        if st.pointee.pendingT.1 >= 0 { st.pointee.pendingT.1 -= dt; if st.pointee.pendingT.1 < 0 { startClack(amp: st.pointee.pendingAmp.1, pan: st.pointee.pendingPan.1); st.pointee.pendingT.1 = -1 } }
        if st.pointee.pendingT.2 >= 0 { st.pointee.pendingT.2 -= dt; if st.pointee.pendingT.2 < 0 { startClack(amp: st.pointee.pendingAmp.2, pan: st.pointee.pendingPan.2); st.pointee.pendingT.2 = -1 } }
        if st.pointee.pendingT.3 >= 0 { st.pointee.pendingT.3 -= dt; if st.pointee.pendingT.3 < 0 { startClack(amp: st.pointee.pendingAmp.3, pan: st.pointee.pendingPan.3); st.pointee.pendingT.3 = -1 } }

        // khớp ray kế: 4 tiếng cạch (giá trước: 0 và Δ; giá sau: bogie và bogie + Δ)
        st.pointee.jointTimer -= dt
        if st.pointee.jointTimer <= 0 {
            let jointPeriod = 25 / vMs
            st.pointee.jointTimer += jointPeriod * (1 + 0.03 * st.pointee.rng.bipolar())
            let a0 = 1.0 * (1 + 0.15 * st.pointee.rng.bipolar())
            let a1 = 0.85 * (1 + 0.15 * st.pointee.rng.bipolar())
            let a2 = 0.6 * (1 + 0.15 * st.pointee.rng.bipolar())
            let a3 = 0.5 * (1 + 0.15 * st.pointee.rng.bipolar())
            st.pointee.pendingT = (0, delta, bogie, bogie + delta)
            st.pointee.pendingAmp = (a0, a1, a2, a3)
            st.pointee.pendingPan = (-0.15, -0.15, 0.15, 0.15)
            st.pointee.joints += 1
            // mục 0 chạy ngay trong khối này
            startClack(amp: a0, pan: -0.15)
            st.pointee.pendingT.0 = -1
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
        st.pointee.gMid.set(0.3 * level, over: n)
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
            // tiếng cạch
            var cl: Float = 0, cr: Float = 0
            for v in 0..<TrainEngine.voiceCount where voices[v].ringLeft > 0 {
                var x = voices[v].impulse
                voices[v].impulse = 0
                var y = voices[v].bp1.process(x) + 0.5 * voices[v].bp2.process(x)
                x = 0
                y += voices[v].thump.next() * voices[v].thumpEnv.next() * 0.5 * voices[v].amp
                if voices[v].noisePos < voices[v].noiseLen {
                    let w = hann.at(Float(voices[v].noisePos) / Float(voices[v].noiseLen))
                    y += voices[v].lp.process(voices[v].noise.next() * w) * 0.3 * voices[v].amp
                    voices[v].noisePos += 1
                }
                voices[v].ringLeft -= 1
                cl += y * voices[v].panL
                cr += y * voices[v].panR
            }
            l += st.pointee.cutL.process(cl)
            r += st.pointee.cutR.process(cr)
            left[i] = LifePeak.limit(l * outputGain)
            right[i] = LifePeak.limit(r * outputGain)
        }
    }
}
