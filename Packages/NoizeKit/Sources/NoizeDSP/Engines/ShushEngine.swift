import Foundation

/// Engine "shush" (baby): người lớn ghé sát tai bé "suỵt… suỵt…" đều, mềm ở đầu và cuối mỗi tiếng, có quãng nghỉ lấy hơi.
/// Nhiễu hồng hai kênh (ρ 0,9) → highpass 2 kHz hai tầng → lowpass 6 kHz → peak 3,2 kHz → bao hình "shhh" → phòng nhỏ.
/// Mỗi chu kỳ ngẫu nhiên về độ dài, độ mạnh và tâm peak (docs/04b mục 12).
public final class ShushEngine: SoundGenerator {
    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var noiseL: PinkNoise, noiseR: PinkNoise
        var hp1L = Biquad(), hp2L = Biquad(), lpL = Biquad(), pkL = Biquad()
        var hp1R = Biquad(), hp2R = Biquad(), lpR = Biquad(), pkR = Biquad()
        var peak: Smoother
        var peakTarget: Float = 3200
        var pos = 0, total = 1, duration = 0, attack = 1, decayLen = 1
        var invAttack: Float = 1, invDecay: Float = 1, invBody: Float = 1
        var amp: Float = 1
        var cycles = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 rate
    private let rise: LifeTable                            // sin²(π·x/2)
    private let room: LifeRoom
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float = 3.4
    private let rho: Float = 0.9
    private let rhoCross: Float = 0.435_889_9

    /// Số tiếng suỵt (chu kỳ) đã bắt đầu.
    var debugEventCount: Int { s.pointee.cycles }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("rate", 0.7), 0.3, 1.5)
        rise = LifeTable(count: 256) { x in let v = sinf(0.5 * Float.pi * x); return v * v }
        room = LifeRoom(sampleRate: config.sampleRate, size: 0.2, decayS: 0.3, damping: 0.6, mix: 0.08, lowCutHz: 1200)
        s = .allocate(capacity: 1)
        s.initialize(to: ShushEngine.makeState(seed: seed, sampleRate: sampleRate))
        newCycle()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "rate" { targets[0] = LifeMath.clamp(value, 0.3, 1.5) }
    }

    public func reset() {
        s.pointee = ShushEngine.makeState(seed: seed, sampleRate: sampleRate)
        room.reset()
        newCycle()
    }

    func debugSmoothed(_ key: String) -> Float {
        key == "rate" ? targets[0] : 0
    }

    private static func makeState(seed: UInt64, sampleRate: Double) -> State {
        let controlRate = sampleRate / Double(LifeConst.controlBlock)
        var st = State(rng: Rng(seed: Rng.derive(seed, 0)),
                       noiseL: PinkNoise(seed: Rng.derive(seed, 1)), noiseR: PinkNoise(seed: Rng.derive(seed, 2)),
                       peak: Smoother(timeMs: 60, sampleRate: controlRate, initial: 3200))
        st.hp1L.setHighpass(2000, q: 0.7, sampleRate: sampleRate)
        st.hp2L.setHighpass(2000, q: 0.7, sampleRate: sampleRate)
        st.hp1R.setHighpass(2000, q: 0.7, sampleRate: sampleRate)
        st.hp2R.setHighpass(2000, q: 0.7, sampleRate: sampleRate)
        st.lpL.setLowpass(6000, q: 0.7, sampleRate: sampleRate)
        st.lpR.setLowpass(6000, q: 0.7, sampleRate: sampleRate)
        st.pkL.setPeak(3200, q: 1, gainDb: 3, sampleRate: sampleRate)
        st.pkR.setPeak(3200, q: 1, gainDb: 3, sampleRate: sampleRate)
        return st
    }

    /// Chu kỳ mới: T = 1/rate ± 6%, tiếng suỵt chiếm 70%, nghỉ 30% ± 10%; biên độ ± 8%, tâm peak ± 5%.
    private func newCycle() {
        let st = s
        let t = sr / targets[0] * (1 + 0.06 * st.pointee.rng.bipolar())
        let rest = 0.3 * t * (1 + 0.1 * st.pointee.rng.bipolar())
        let duration = max(t - rest, 0.05 * sr)
        var attack = 0.12 * sr, decay = 0.25 * sr
        if duration < 0.4 * sr {
            attack = 0.3 * duration
            decay = 0.4 * duration
        }
        let body = max(duration - attack - decay, 1)
        st.pointee.total = max(Int(t), 1)
        st.pointee.duration = Int(duration)
        st.pointee.attack = max(Int(attack), 1)
        st.pointee.decayLen = max(Int(decay), 1)
        st.pointee.invAttack = 1 / Float(st.pointee.attack)
        st.pointee.invDecay = 1 / Float(st.pointee.decayLen)
        st.pointee.invBody = 1 / body
        st.pointee.amp = 1 + 0.08 * st.pointee.rng.bipolar()
        st.pointee.peakTarget = 3200 * (1 + 0.05 * st.pointee.rng.bipolar())
        st.pointee.pos = 0
        st.pointee.cycles += 1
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
        let center = st.pointee.peak.next(st.pointee.peakTarget)
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        if tick & 3 == 0 { st.pointee.pkL.setPeak(center, q: 1, gainDb: 3, sampleRate: sampleRate) }
        if tick & 3 == 2 { st.pointee.pkR.setPeak(center, q: 1, gainDb: 3, sampleRate: sampleRate) }
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        for i in 0..<n {
            // bao hình "shhh": lên sin², thân phồng nhẹ, tắt cos²
            let pos = st.pointee.pos
            var env: Float = 0
            if pos < st.pointee.duration {
                if pos < st.pointee.attack {
                    env = rise.at(Float(pos) * st.pointee.invAttack)
                } else if pos >= st.pointee.duration - st.pointee.decayLen {
                    env = rise.at(Float(st.pointee.duration - pos) * st.pointee.invDecay)
                } else {
                    let u = Float(pos - st.pointee.attack) * st.pointee.invBody
                    env = 1 + 0.12 * 4 * u * (1 - u)
                }
                env *= st.pointee.amp
            }
            st.pointee.pos = pos + 1
            if pos + 1 >= st.pointee.total { newCycle() }

            let n1 = st.pointee.noiseL.next(), n2 = st.pointee.noiseR.next()
            let nl = n1, nr = rho * n1 + rhoCross * n2
            var l = st.pointee.hp2L.process(st.pointee.hp1L.process(nl))
            var r = st.pointee.hp2R.process(st.pointee.hp1R.process(nr))
            l = st.pointee.pkL.process(st.pointee.lpL.process(l)) * env
            r = st.pointee.pkR.process(st.pointee.lpR.process(r)) * env
            let (wl, wr) = room.process(l, r)
            left[i] = LifePeak.limit(wl * outputGain)
            right[i] = LifePeak.limit(wr * outputGain)
        }
    }
}
