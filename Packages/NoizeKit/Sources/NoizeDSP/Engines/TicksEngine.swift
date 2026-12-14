import Foundation

/// Engine "ticks" (clock): đồng hồ treo tường trong phòng yên, "tích… tắc…" chính xác tuyệt đối (docs/04b mục 8).
/// Lưới nhịp giữ bằng `Double` (không cộng dồn sai số); mỗi lần gõ kích một chớp nhiễu rất ngắn vào các bộ cộng hưởng,
/// tích sáng hơn tắc; biên độ, tần số cộng hưởng và độ tắt thay đổi nhẹ nên không có hai tiếng giống hệt nhau.
public final class TicksEngine: SoundGenerator {
    private struct State {
        var rng: Rng
        var index: Int64 = 0
        var next: Double = 0
        var noise: WhiteNoise
        var env = ExpDecay()
        var bpA = Biquad(), bpB = Biquad(), wood = Biquad()
        var ringLeft = 0
        var tock = false
        var count = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>      // 0 bpm
    private let room: LifeRoom
    private let panL: Float
    private let panR: Float
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float = 34.5

    /// Số nhịp (tích hoặc tắc) đã kích.
    var debugEventCount: Int { s.pointee.count }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("bpm", 60), 40, 120)
        let gains = Panner.gains(pan: 0.15)
        panL = gains.left
        panR = gains.right
        room = LifeRoom(sampleRate: config.sampleRate, size: 0.25, decayS: 0.35, damping: 0.6, mix: 0.12, lowCutHz: 300)
        s = .allocate(capacity: 1)
        s.initialize(to: TicksEngine.makeState(seed: seed, sampleRate: sampleRate))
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
        s.pointee = TicksEngine.makeState(seed: seed, sampleRate: sampleRate)
        room.reset()
    }

    func debugSmoothed(_ key: String) -> Float { key == "bpm" ? targets[0] : 0 }

    private static func makeState(seed: UInt64, sampleRate: Double) -> State {
        var rng = Rng(seed: Rng.derive(seed, 0))
        var st = State(rng: rng, noise: WhiteNoise(seed: Rng.derive(seed, 1)))
        st.wood.setBandpass(900, q: 3, sampleRate: sampleRate)
        st.next = Double(rng.range(0.2, 0.7)) * sampleRate      // nhịp đầu tiên không rơi đúng mẫu 0
        st.rng = rng
        return st
    }

    /// Một lần gõ: tích (sáng) rồi tắc (trầm, ×0,85) luân phiên.
    private func strike() {
        let st = s
        let tock = st.pointee.tock
        let f1: Float = tock ? 2400 : 3000, f2: Float = tock ? 5100 : 6200
        let jitter1 = 1 + 0.02 * st.pointee.rng.bipolar(), jitter2 = 1 + 0.02 * st.pointee.rng.bipolar()
        st.pointee.bpA.setBandpass(f1 * jitter1, q: 5, sampleRate: sampleRate)
        st.pointee.bpB.setBandpass(f2 * jitter2, q: 8, sampleRate: sampleRate)
        st.pointee.bpA.reset(); st.pointee.bpB.reset(); st.pointee.wood.reset()
        let decay = (tock ? 0.0009 : 0.0006) * (1 + 0.15 * st.pointee.rng.bipolar())
        let amp = (tock ? 0.85 : 1.0) * (1 + 0.04 * st.pointee.rng.bipolar())
        st.pointee.env.trigger(attackMs: 0.2, decayS: decay, peak: amp, sampleRate: sampleRate)
        st.pointee.ringLeft = Int(0.1 * sampleRate)
        st.pointee.tock.toggle()
        st.pointee.count += 1
    }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        let st = s
        for i in 0..<frameCount {
            if st.pointee.index >= Int64(st.pointee.next) {
                strike()
                st.pointee.next += Double(60 / targets[0]) * sampleRate     // đọc bpm mới từ nhịp kế
            }
            st.pointee.index += 1
            var y: Float = 0
            if st.pointee.ringLeft > 0 {
                st.pointee.ringLeft -= 1
                let x = st.pointee.noise.next() * st.pointee.env.next()
                y = st.pointee.bpA.process(x) + 0.4 * st.pointee.bpB.process(x) + 0.3 * st.pointee.wood.process(x)
            }
            let (wl, wr) = room.process(y * panL, y * panR)
            left[i] = LifePeak.limit(wl * outputGain)
            right[i] = LifePeak.limit(wr * outputGain)
        }
    }
}
