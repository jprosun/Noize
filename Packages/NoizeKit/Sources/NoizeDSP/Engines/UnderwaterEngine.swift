import Foundation
import simd

/// Engine "underwater" (dưới nước, bể cá). Owner: noize-sound-algo (trước đó noize-sound-nature, docs/04a §7).
/// deep: như đang lặn. Ù trầm áp suất (ồn nâu lọc hai tầng, cắt và mức trôi kiểu 1/f), sóng ngầm xa (ồn hồng tối),
/// và những chuỗi bọt khí từ người lặn/khe đá: mỗi chuỗi 3–12 bọt lớn (bán kính 2,5–9 mm theo luật lũy thừa, tức
/// 365–1300 Hz) cách nhau 40–90 ms, mô hình van den Doel với cao độ trượt lên rõ ("bục bục" trầm, nghẹt).
/// aquarium: ngồi cạnh bể cá. Máy bơm màng rung ở điện lưới 50 Hz (họa âm 100 Hz trội, rè nhẹ) và rung tủ; đá sủi
/// thả dòng bọt nhỏ liên tục (0,6–2,4 mm, 1,4–5,5 kHz); bọt vỡ lách tách ở mặt nước (1,2–3,5 kHz); máy lọc đổ nước xuống
/// róc rách (ồn quanh 800 Hz biến động nhanh, giọt kèm bọt 1,8–5,5 mm); thỉnh thoảng bọt to "bóp". Phòng nhỏ (phản xạ sớm).
/// Đợt 5 (aquarium): bọt sủi trước đây nhỏ tới 0,35 mm (9 kHz) nghe thành tiếng xì xào, nay lớn hơn; ồn máy lọc nhỏ đi,
/// giọt máy lọc kéo theo bọt thường hơn, bọt to dày hơn. Biến thể deep giữ nguyên từng bit.
public final class UnderwaterEngine: SoundGenerator {
    private enum Variant {
        case deep, aquarium
        init(name: String) { self = name == "aquarium" ? .aquarium : .deep }
        var gain: Float { self == .deep ? 1.6 : 2.66 }
    }

    /// Bọt chờ phát của chuỗi bọt (deep), tính bằng nhịp điều khiển.
    private struct Pending {
        var ticks = -1
        var radius: Float = 0
        var amp: Float = 0
        var pan: Float = 0
        var rise: Float = 0
    }

    private struct State {
        var phase = 0
        var bubbles: Smoother
        var bubblesNow: Float
        var rng: Rng
        var noiseA: AlgoKit.Brown2
        var noiseB: AlgoKit.Pink2
        var hp = AlgoKit.OnePole2()
        var lp1 = AlgoKit.Biquad2()
        var lp2 = AlgoKit.Biquad2()
        var band = AlgoKit.Biquad2()
        var rumble = AlgoKit.Biquad2()
        var driftA: FlickerDrift
        var driftB: FlickerDrift
        var driftC: FlickerDrift
        var texture: FlickerDrift
        var gainA = AlgoKit.Ramp()
        var gainB = AlgoKit.Ramp()
        var gainC = AlgoKit.Ramp()
        var cut: Float = 0
        var clockA: AlgoKit.Clock      // deep: chuỗi bọt; aquarium: sủi
        var clockB: AlgoKit.Clock      // aquarium: bọt vỡ mặt nước
        var clockC: AlgoKit.Clock      // aquarium: giọt máy lọc
        var clockD: AlgoKit.Clock      // aquarium: bọt to
        // Họa âm máy bơm: bộ quay 50, 100, 150, 200 Hz.
        var hc = SIMD4<Float>(1, 1, 1, 1)
        var hs = SIMD4<Float>()
        var hcr = SIMD4<Float>()
        var hsr = SIMD4<Float>()
        var humAmp = SIMD4<Float>()
        var renorm = 0
        var events = 0

        init(variant: Variant, seed: UInt64, sampleRate: Double, bubbles b: Float) {
            let tick = Float(sampleRate) / Float(AlgoKit.control)
            bubbles = AlgoKit.controlSmoother(timeMs: 1000, sampleRate: sampleRate, initial: b)
            bubblesNow = b
            rng = Rng(seed: Rng.derive(seed, 1))
            noiseA = AlgoKit.Brown2(seed: Rng.derive(seed, 2), sampleRate: sampleRate)
            noiseB = AlgoKit.Pink2(seed: Rng.derive(seed, 3))
            driftA = FlickerDrift(seed: Rng.derive(seed, 5), tickRate: tick, shortestPeriodS: 3, octaves: 4)
            driftB = FlickerDrift(seed: Rng.derive(seed, 6), tickRate: tick, shortestPeriodS: 4, octaves: 4)
            driftC = FlickerDrift(seed: Rng.derive(seed, 7), tickRate: tick, shortestPeriodS: 1.5, octaves: 4)
            texture = FlickerDrift(seed: Rng.derive(seed, 8), tickRate: tick, shortestPeriodS: 0.04, octaves: 4)
            let fs = sampleRate
            switch variant {
            case .deep:
                clockA = AlgoKit.Clock(seed: Rng.derive(seed, 9), sampleRate: fs, rate: Double(UnderwaterEngine.chainRate(b)))
                clockB = AlgoKit.Clock(seed: Rng.derive(seed, 10), sampleRate: fs, rate: 0)
                clockC = AlgoKit.Clock(seed: Rng.derive(seed, 11), sampleRate: fs, rate: 0)
                clockD = AlgoKit.Clock(seed: Rng.derive(seed, 12), sampleRate: fs, rate: 0)
                hp.setCutoff(25, sampleRate: fs)
                lp1.setLowpass(260, q: 0.5412, sampleRate: fs)
                lp2.setLowpass(260, q: 1.3066, sampleRate: fs)
                band.setLowpass(520, q: 0.707, sampleRate: fs)
            case .aquarium:
                clockA = AlgoKit.Clock(seed: Rng.derive(seed, 9), sampleRate: fs, rate: Double(200 + 400 * b))
                clockB = AlgoKit.Clock(seed: Rng.derive(seed, 10), sampleRate: fs, rate: Double(15 + 50 * b))
                clockC = AlgoKit.Clock(seed: Rng.derive(seed, 11), sampleRate: fs, rate: 55)
                clockD = AlgoKit.Clock(seed: Rng.derive(seed, 12), sampleRate: fs, rate: Double(0.3 + 2 * b))
                hp.setCutoff(30, sampleRate: fs)
                band.setBandpass(800, q: 0.8, sampleRate: fs)
                rumble.setLowpass(110, q: 0.707, sampleRate: fs)
                let freqs = SIMD4<Float>(50, 100, 150, 200)
                // Pha đầu của từng họa âm theo seed: hai bể cá khác seed không cùng pha máy bơm.
                var phaseRng = Rng(seed: Rng.derive(seed, 13))
                for k in 0..<4 {
                    let w = 2 * Double.pi * Double(freqs[k]) / fs
                    hcr[k] = Float(cos(w))
                    hsr[k] = Float(sin(w))
                    let phi = 2 * Float.pi * phaseRng.uniform()
                    hc[k] = cosf(phi)
                    hs[k] = sinf(phi)
                }
                humAmp = SIMD4<Float>(0.010, 0.016, 0.004, 0.0025)
            }
        }
    }

    private static let pendingCapacity = 48
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Variant
    private let targets: UnsafeMutablePointer<Float>
    private let pending: UnsafeMutablePointer<Pending>
    private let bubbleBank: BubbleBank
    private let impacts: ImpactBank
    private let reflections: EarlyReflections
    private var st: State

    /// deep: chuỗi bọt đã bắt đầu; aquarium: bọt sủi của đá sủi. Kể từ lúc tạo hoặc reset.
    internal var debugEventCount: Int { st.events }
    /// Lớp khi đo. deep: 1 ù nền, 2 chuỗi bọt. aquarium: 1 máy bơm và rung tủ, 2 sủi, 4 máy lọc, 8 bọt vỡ mặt nước,
    /// 16 bọt to. Lớp tắt vẫn rút ngẫu nhiên như cũ.
    internal var debugLayers = 31

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        variant = Variant(name: config.variant)
        targets = .allocate(capacity: 1)
        targets[0] = AlgoKit.clamp(config.value("bubbles", 0.4), 0, 1)
        pending = .allocate(capacity: UnderwaterEngine.pendingCapacity)
        pending.initialize(repeating: Pending(), count: UnderwaterEngine.pendingCapacity)
        bubbleBank = BubbleBank(capacity: variant == .deep ? 24 : 40, sampleRate: config.sampleRate)
        impacts = ImpactBank(capacity: 24, sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 20))
        reflections = EarlyReflections(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 21),
                                       sizeMs: variant == .deep ? 40 : 14, dampingHz: variant == .deep ? 900 : 5000,
                                       mix: variant == .deep ? 0.35 : 0.22)
        st = State(variant: variant, seed: config.seed, sampleRate: config.sampleRate, bubbles: targets[0])
    }

    deinit {
        targets.deallocate()
        pending.deinitialize(count: UnderwaterEngine.pendingCapacity)
        pending.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite, key == "bubbles" else { return }
        targets[0] = min(max(value, 0), 1)
    }

    public func reset() {
        for i in 0..<UnderwaterEngine.pendingCapacity { pending[i] = Pending() }
        bubbleBank.reset()
        impacts.reset()
        reflections.reset()
        st = State(variant: variant, seed: seed, sampleRate: sampleRate, bubbles: targets[0])
    }

    /// Giá trị đã làm mượt của tham số (chỉ cho test).
    internal func debugSmoothed(_ key: String) -> Float { key == "bubbles" ? st.bubblesNow : 0 }

    /// Chuỗi bọt mỗi giây ở deep: 0,3 + 8 · bubbles² (docs/04a §7.4).
    private static func chainRate(_ b: Float) -> Float { 0.3 + 8 * b * b }

    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = st
        defer { st = s }
        var offset = 0
        while offset < frameCount {
            if s.phase == 0 {
                if variant == .deep { controlDeep(&s) } else { controlAquarium(&s) }
            }
            let n = min(frameCount - offset, AlgoKit.control - s.phase)
            if variant == .deep { segmentDeep(&s, left + offset, right + offset, n) } else {
                segmentAquarium(&s, left + offset, right + offset, n)
            }
            s.phase = (s.phase + n) & (AlgoKit.control - 1)
            offset += n
        }
    }

    // MARK: deep

    private func controlDeep(_ s: inout State) {
        s.bubblesNow = s.bubbles.next(targets[0])
        let a = s.driftA.next(), b = s.driftB.next(), c = s.driftC.next()
        // Cắt của ù trôi 160–420 Hz; mức ±3 dB; sóng ngầm xa theo nhịp riêng.
        let cut = 260 + 120 * a
        if abs(cut - s.cut) > 2 {
            s.cut = cut
            s.lp1.setLowpass(cut, q: 0.5412, sampleRate: sampleRate)
            s.lp2.setLowpass(cut, q: 1.3066, sampleRate: sampleRate)
        }
        let bedOn: Float = debugLayers & 1 != 0 ? 1 : 0
        s.gainA.aim(bedOn * 1.0 * AlgoKit.db(3 * b))
        s.gainB.aim(bedOn * 0.11 * AlgoKit.db(4 * c))
        s.clockA.setRate(Double(UnderwaterEngine.chainRate(s.bubblesNow)))
        for _ in 0..<s.clockA.take(AlgoKit.control) { startChain(&s) }
        firePending()
    }

    /// Một chuỗi bọt: n bọt lớn nổi lên liên tiếp, bọt sau thường nhỏ hơn và cao hơn một chút.
    private func startChain(_ s: inout State) {
        s.events += 1
        let count = 3 + Int(s.rng.uniform() * 10)
        let pan = s.rng.range(-0.6, 0.6)
        let drift = s.rng.range(-0.1, 0.1)
        let base = BubbleBank.powerLawRadius(minMM: 3, maxMM: 9, exponent: 1.8, u: s.rng.uniform())
        let loud = s.rng.range(0.5, 1) * (debugLayers & 2 != 0 ? 1 : 0)
        let tickS = Float(AlgoKit.control) / Float(sampleRate)
        var t: Float = 0
        for k in 0..<count {
            let r = base * s.rng.range(0.7, 1.1) / (1 + 0.05 * Float(k))
            let p = Pending(ticks: Int(t / tickS), radius: max(2.5, r), amp: loud * s.rng.range(0.15, 0.35),
                            pan: min(max(pan + drift * Float(k) / Float(count), -1), 1), rise: s.rng.range(0.3, 0.6))
            enqueue(p)
            t += s.rng.range(0.04, 0.09)
        }
    }

    private func enqueue(_ p: Pending) {
        for i in 0..<UnderwaterEngine.pendingCapacity where pending[i].ticks < 0 {
            pending[i] = p
            return
        }
    }

    private func firePending() {
        for i in 0..<UnderwaterEngine.pendingCapacity where pending[i].ticks >= 0 {
            if pending[i].ticks == 0 {
                let p = pending[i]
                bubbleBank.trigger(radiusMM: p.radius, amplitude: p.amp, pan: p.pan, rise: p.rise, attackMs: 3)
                pending[i].ticks = -1
            } else {
                pending[i].ticks -= 1
            }
        }
    }

    private func segmentDeep(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            let x = s.noiseA.next()
            let lowCut = x - s.hp.lowpass(x)
            let bed = s.lp2.process(s.lp1.process(lowCut)) * s.gainA.next()
            let far = s.band.process(s.noiseB.next()) * s.gainB.next()
            l[i] = bed.x + far.x
            r[i] = bed.y + far.y
        }
        bubbleBank.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = variant.gain
        for i in 0..<n {
            l[i] = SoftClip.ceiling(l[i] * k)
            r[i] = SoftClip.ceiling(r[i] * k)
        }
    }

    // MARK: aquarium

    private func controlAquarium(_ s: inout State) {
        s.bubblesNow = s.bubbles.next(targets[0])
        let b = s.bubblesNow
        // Chuẩn hóa bộ quay họa âm mỗi 8 nhịp (mốc tuyệt đối, không phụ thuộc cách chia khối).
        s.renorm += 1
        if s.renorm >= 8 {
            s.renorm = 0
            let k = 1.5 - 0.5 * (s.hc * s.hc + s.hs * s.hs)
            s.hc *= k
            s.hs *= k
        }
        let tex = s.texture.next(), a = s.driftA.next(), c = s.driftC.next()
        let humOn: Float = debugLayers & 1 != 0 ? 1 : 0
        let filterOn: Float = debugLayers & 4 != 0 ? 1 : 0
        s.gainA.aim(humOn * AlgoKit.db(0.6 * a))                        // máy bơm: dao động rất nhẹ
        s.gainB.aim(filterOn * 0.22 * AlgoKit.db(5 * tex) * AlgoKit.db(1.5 * c))   // nước máy lọc rơi
        s.gainC.aim(humOn * 0.16)                                       // rung tủ
        s.clockA.setRate(Double(200 + 400 * b))
        s.clockB.setRate(Double(15 + 50 * b))
        s.clockD.setRate(Double(0.3 + 2 * b))
        let n = AlgoKit.control
        let fizzLevel = 0.1 + 0.25 * b
        for _ in 0..<s.clockA.take(n) {
            s.events += 1
            let r = BubbleBank.powerLawRadius(minMM: 0.6, maxMM: 2.4, exponent: 2.2, u: s.rng.uniform())
            let amp = 0.2 * fizzLevel * r * s.rng.range(0.4, 1)
            let pan = s.rng.range(-0.3, 0.3)
            let rise = s.rng.range(0.05, 0.25)
            if debugLayers & 2 != 0 { bubbleBank.trigger(radiusMM: r, amplitude: amp, pan: pan, rise: rise, attackMs: 0.3) }
        }
        for _ in 0..<s.clockB.take(n) {
            // Bọt vỡ ở mặt nước: tiếng tách nhỏ, cao.
            let hz = s.rng.range(1200, 3500)
            let amp = s.rng.range(0.05, 0.15)
            let pan = s.rng.range(-0.35, 0.35)
            if debugLayers & 8 != 0 {
                impacts.trigger(frequencyHz: hz, q: s.rng.range(1.5, 4), amplitude: amp, attackMs: 0.05, decayMs: 2,
                                click: 0.2, pan: pan)
            }
        }
        for _ in 0..<s.clockC.take(n) {
            // Giọt nước máy lọc chạm mặt nước, khoảng một nửa kéo theo bọt.
            let pan = 0.55 + s.rng.range(-0.15, 0.15)
            let hz = s.rng.range(900, 3200)
            let amp = s.rng.range(0.02, 0.06)
            let u = s.rng.uniform()
            let withBubble = s.rng.chance(0.8)
            guard debugLayers & 4 != 0 else { continue }
            impacts.trigger(frequencyHz: hz, q: 1.3, amplitude: amp, attackMs: 0.1, decayMs: 2.5, click: 0, pan: pan)
            if withBubble {
                let r = BubbleBank.powerLawRadius(minMM: 1.8, maxMM: 5.5, exponent: 2.2, u: u)
                bubbleBank.trigger(radiusMM: r, amplitude: 0.016 * r, pan: pan, rise: 0.25, attackMs: 0.5)
            }
        }
        for _ in 0..<s.clockD.take(n) {
            let r = s.rng.range(4, 8)
            let pan = s.rng.range(-0.3, 0.3)
            let hz = s.rng.range(300, 700)
            guard debugLayers & 16 != 0 else { continue }
            bubbleBank.trigger(radiusMM: r, amplitude: 0.2, pan: pan, rise: 0.4, attackMs: 1)
            impacts.trigger(frequencyHz: hz, q: 1.5, amplitude: 0.05, attackMs: 0.5, decayMs: 8, click: 0.3, pan: pan)
        }
    }

    private func segmentAquarium(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            // Họa âm máy bơm (bộ quay), rè nhẹ ở 100 Hz bằng méo mềm.
            let nc = s.hc * s.hcr - s.hs * s.hsr
            let ns = s.hc * s.hsr + s.hs * s.hcr
            s.hc = nc
            s.hs = ns
            let g = s.gainA.next()
            let tone = ns * s.humAmp
            let buzz = ns[1] * ns[1] * ns[1] * 0.004
            let hum = (tone[0] + tone[1] + tone[2] + tone[3] + buzz) * g
            let rum = s.rumble.process(s.noiseA.next()) * s.gainC.next()
            let water = s.band.process(s.noiseB.next()) * s.gainB.next()
            l[i] = hum + rum.x + water.x
            r[i] = hum * 0.9 + rum.y + water.y
        }
        bubbleBank.render(addingTo: l, right: r, frameCount: n)
        impacts.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = variant.gain
        for i in 0..<n {
            l[i] = SoftClip.ceiling(l[i] * k)
            r[i] = SoftClip.ceiling(r[i] * k)
        }
    }
}
