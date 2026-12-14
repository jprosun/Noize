import Foundation

/// Engine "purr" (cat): mèo nằm sát bên gừ gừ đều, rung trầm như động cơ nhỏ, nhịp thở luân phiên (docs/04b mục 4).
/// Nhiễu hồng nhân với xung gừ lấy từ bảng (không phải sóng vuông) → lowpass + peak theo pha thở → hơi hít vào nhẹ.
/// Mọi giá trị theo pha thở đi qua `Smoother` nên chuyển pha êm, không "phụt".
public final class PurrEngine: SoundGenerator {
    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var noiseL: PinkNoise, noiseR: PinkNoise, hissNoise: PinkNoise
        var lpL = Biquad(), lpR = Biquad(), pkL = Biquad(), pkR = Biquad(), hissBp = Biquad()
        var rate: Smoother, depth: Smoother
        var lpHz: Smoother, pkHz: Smoother, level: Smoother, factor: Smoother
        var gLevel = LifeRamp(), gDepth = LifeRamp(), gHiss = LifeRamp()
        var phi: Double = 0
        var incBase: Double = 0
        var jitter: Float = 1
        var amp: Float = 1
        // pha thở: 0 thở ra, 1 quãng ngắt trước hít vào, 2 hít vào, 3 quãng ngắt trước thở ra
        var breath = 0
        var breathT: Float = 0
        var breathLen: Float = 2
        var cycles = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 rateHz, 1 depth
    private let pulse: LifeTable
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float = 2.9
    private let rhoCross: Float = 0.435_889_9

    /// Số chu kỳ gừ đã chạy.
    var debugEventCount: Int { s.pointee.cycles }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 2)
        targets[0] = LifeMath.clamp(config.value("rateHz", 25), 18, 32)
        targets[1] = LifeMath.clamp(config.value("depth", 0.7), 0, 1)
        // p(φ): lên sin² trong 12% đầu rồi tắt hàm mũ.
        pulse = LifeTable(count: 256) { x in
            if x < 0.12 { let v = sinf(Float.pi * x / 0.24); return v * v }
            return expf(-(x - 0.12) * 9)
        }
        s = .allocate(capacity: 1)
        s.initialize(to: PurrEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets))
        enterBreath(0)
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "rateHz": targets[0] = LifeMath.clamp(value, 18, 32)
        case "depth": targets[1] = LifeMath.clamp(value, 0, 1)
        default: break
        }
    }

    public func reset() {
        s.pointee = PurrEngine.makeState(seed: seed, sampleRate: sampleRate, targets: targets)
        enterBreath(0)
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "rateHz": return s.pointee.rate.current
        case "depth": return s.pointee.depth.current
        default: return 0
        }
    }

    private static func makeState(seed: UInt64, sampleRate: Double, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var st = State(
            rng: Rng(seed: Rng.derive(seed, 0)),
            noiseL: PinkNoise(seed: Rng.derive(seed, 1)), noiseR: PinkNoise(seed: Rng.derive(seed, 2)),
            hissNoise: PinkNoise(seed: Rng.derive(seed, 3)),
            rate: Smoother(timeMs: 300, sampleRate: cr, initial: targets[0]),
            depth: Smoother(timeMs: 200, sampleRate: cr, initial: targets[1]),
            lpHz: Smoother(timeMs: 150, sampleRate: cr, initial: 400),
            pkHz: Smoother(timeMs: 150, sampleRate: cr, initial: 160),
            level: Smoother(timeMs: 25, sampleRate: cr, initial: 1),
            factor: Smoother(timeMs: 150, sampleRate: cr, initial: 1))
        st.hissBp.setBandpass(1200, q: 0.8, sampleRate: sampleRate)
        st.phi = Double(st.rng.uniform())
        st.gLevel.snap(1)
        st.gDepth.snap(targets[1])
        return st
    }

    /// Vào một pha thở: độ dài ngẫu nhiên (thở ra 1,6–2,2 s, hít vào 1,2–1,8 s, quãng ngắt 40–80 ms).
    private func enterBreath(_ phase: Int) {
        let st = s
        st.pointee.breath = phase
        st.pointee.breathT = 0
        switch phase {
        case 0: st.pointee.breathLen = st.pointee.rng.range(1.6, 2.2)
        case 2: st.pointee.breathLen = st.pointee.rng.range(1.2, 1.8)
        default: st.pointee.breathLen = st.pointee.rng.range(0.04, 0.08)
        }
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
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        st.pointee.breathT += dt
        if st.pointee.breathT >= st.pointee.breathLen {
            enterBreath((st.pointee.breath + 1) & 3)
        }
        // đích theo pha
        var lpT: Float = 400, pkT: Float = 160, levelT: Float = 1, factorT: Float = 1, hiss: Float = 0
        switch st.pointee.breath {
        case 0: break
        case 2:
            lpT = 480; pkT = 210; levelT = 0.75; factorT = 1.06
            let x = st.pointee.breathT / st.pointee.breathLen
            let w = sinf(Float.pi * min(x, 1))
            hiss = 0.03 * w * w
        case 1:      // ngắt giữa thở ra và hít vào: giữ giá trị thở ra, tụt độ to
            levelT = 0.4
        default:
            lpT = 480; pkT = 210; factorT = 1.06; levelT = 0.4
        }
        let lp = st.pointee.lpHz.next(lpT), pk = st.pointee.pkHz.next(pkT)
        let level = st.pointee.level.next(levelT)
        let factor = st.pointee.factor.next(factorT)
        let rate = st.pointee.rate.next(targets[0])
        let depth = st.pointee.depth.next(targets[1])
        st.pointee.incBase = Double(rate * factor) / sampleRate
        let n = LifeConst.controlBlock
        st.pointee.gLevel.set(level, over: n)
        st.pointee.gDepth.set(depth, over: n)
        st.pointee.gHiss.set(hiss, over: n)
        // hệ số lọc: so le bốn bộ, mỗi bộ cập nhật mỗi 4 khối
        switch tick & 3 {
        case 0: st.pointee.lpL.setLowpass(lp, q: 0.7, sampleRate: sampleRate)
        case 1: st.pointee.lpR.setLowpass(lp, q: 0.7, sampleRate: sampleRate)
        case 2: st.pointee.pkL.setPeak(pk, q: 2, gainDb: 6, sampleRate: sampleRate)
        default: st.pointee.pkR.setPeak(pk, q: 2, gainDb: 6, sampleRate: sampleRate)
        }
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        for i in 0..<n {
            st.pointee.phi += st.pointee.incBase * Double(st.pointee.jitter)
            if st.pointee.phi >= 1 {
                st.pointee.phi -= 1
                st.pointee.amp = 1 + 0.08 * st.pointee.rng.bipolar()
                st.pointee.jitter = 1 + 0.03 * st.pointee.rng.bipolar()
                st.pointee.cycles += 1
            }
            let p = pulse.at(Float(st.pointee.phi))
            let depth = st.pointee.gDepth.next()
            let m = (1 - depth + depth * p) * st.pointee.amp * st.pointee.gLevel.next()
            let n1 = st.pointee.noiseL.next(), n2 = st.pointee.noiseR.next()
            let nl = n1, nr = 0.9 * n1 + rhoCross * n2
            let l = st.pointee.pkL.process(st.pointee.lpL.process(nl * m))
            let r = st.pointee.pkR.process(st.pointee.lpR.process(nr * m))
            let hiss = st.pointee.hissBp.process(st.pointee.hissNoise.next()) * st.pointee.gHiss.next()
            left[i] = LifePeak.limit((l + hiss) * outputGain)
            right[i] = LifePeak.limit((r + hiss) * outputGain)
        }
    }
}
