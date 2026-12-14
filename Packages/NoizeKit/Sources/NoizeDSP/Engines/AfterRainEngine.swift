import Foundation
import simd

/// Giọt sau mưa (`drips`/`after_rain`), do `DripsEngine` giao lại. Tám chỗ nhỏ giọt cố định quanh hiên nhà, mỗi chỗ rơi
/// xuống một bề mặt riêng và giữ tính cách riêng (cỡ giọt, cao độ, vị trí, nhịp gần đều): vũng nước "tỏng" (va chạm +
/// bọt khí van den Doel cao độ trượt lên rõ), lá "tạch", máng tôn "tinh" (ba partial không hòa âm ngân dài), nền xi măng
/// "tộp" (tóe nhỏ), chậu nước "tõm" (bọt trầm + cộng hưởng lòng chậu). Thêm giọt lạc ngẫu nhiên, ống máng xa róc rách
/// (dòng bọt nhỏ đã lọc), mưa phùn còn sót rất nhỏ, giọt xa li ti. `space`: phòng vang LifeRoom + phản xạ sớm.
/// `rate`: tổng số giọt mỗi giây (80% từ tám chỗ, 20% giọt lạc).
/// Đợt 5: mưa phùn tối và nhỏ hơn, tiếng tóe cao của nền xi măng và máng tôn hạ xuống dưới 4,5 kHz, bọt vũng nước to hơn.
final class AfterRainEngine: AlgoDelegate {
    private enum Surface: Int { case puddle, leaf, metal, ground, pot }

    private struct Source {
        var surface = Surface.puddle
        var pan: Float = 0
        var loud: Float = 1
        var radius: Float = 2          // mm: bọt của vũng/chậu
        var pitch: Float = 3000        // Hz: tôn, lá
        var countdown: Double = 0      // mẫu tới giọt kế
        var period: Double = 1         // mẫu, theo rate lúc hẹn
    }

    private struct State {
        var phase = 0
        var rate: Smoother
        var space: Smoother
        var rateNow: Float
        var spaceNow: Float
        var rng: Rng
        var stray: AlgoKit.Clock
        var far: AlgoKit.Clock
        var gutter: AlgoKit.Clock
        var drizzle: AlgoKit.Pink2
        var drizzleLP = AlgoKit.Biquad2()
        var drift: FlickerDrift
        var drizzleGain = AlgoKit.Ramp()
        var gainRamp = AlgoKit.Ramp()
        var events = 0

        init(seed: UInt64, sampleRate: Double, rate r: Float, space sp: Float) {
            let tick = Float(sampleRate) / Float(AlgoKit.control)
            rate = AlgoKit.controlSmoother(timeMs: 1000, sampleRate: sampleRate, initial: r)
            space = AlgoKit.controlSmoother(timeMs: 300, sampleRate: sampleRate, initial: sp)
            rateNow = r
            spaceNow = sp
            rng = Rng(seed: Rng.derive(seed, 1))
            stray = AlgoKit.Clock(seed: Rng.derive(seed, 2), sampleRate: sampleRate, rate: Double(0.2 * r))
            far = AlgoKit.Clock(seed: Rng.derive(seed, 3), sampleRate: sampleRate, rate: 9)
            gutter = AlgoKit.Clock(seed: Rng.derive(seed, 4), sampleRate: sampleRate, rate: 16)
            drizzle = AlgoKit.Pink2(seed: Rng.derive(seed, 5))
            drift = FlickerDrift(seed: Rng.derive(seed, 6), tickRate: tick, shortestPeriodS: 2, octaves: 4)
            drizzleLP.setLowpass(2500, q: 0.707, sampleRate: sampleRate)
            gainRamp.snap(AfterRainEngine.rateTrim(r))
        }
    }

    private static let sourceCount = 8
    private static let kGain: Float = 16.6
    private let sampleRate: Double
    private let fs: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>
    private let sources: UnsafeMutablePointer<Source>
    private let impacts: ImpactBank
    private let bubbles: BubbleBank
    private let room: LifeRoom
    private let reflections: EarlyReflections
    private var st: State

    /// Giọt (mọi loại, kể cả giọt lạc; không tính giọt xa và bọt ống máng) kể từ lúc tạo hoặc reset.
    var debugEventCount: Int { st.events }
    /// Bật tắt lớp khi đo (1 mưa phùn, 2 tám chỗ nhỏ giọt, 4 giọt lạc, 8 giọt xa, 16 ống máng). Rng vẫn chạy như cũ.
    var debugLayers = 31
    private var muted = false

    init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        fs = max(config.sampleRate, 1)
        seed = config.seed
        targets = .allocate(capacity: 2)
        targets[0] = AlgoKit.clamp(config.value("rate", 3), 0.2, 10)
        targets[1] = AlgoKit.clamp(config.value("space", 0.3), 0, 1)
        sources = .allocate(capacity: AfterRainEngine.sourceCount)
        sources.initialize(repeating: Source(), count: AfterRainEngine.sourceCount)
        impacts = ImpactBank(capacity: 40, sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 10))
        bubbles = BubbleBank(capacity: 24, sampleRate: config.sampleRate)
        room = LifeRoom(sampleRate: config.sampleRate, size: 0.55, decayS: 0.9, damping: 0.45, mix: 0.2, lowCutHz: 120)
        reflections = EarlyReflections(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 11),
                                       sizeMs: 24, dampingHz: 4500, mix: 0.25)
        st = State(seed: config.seed, sampleRate: config.sampleRate, rate: targets[0], space: targets[1])
        placeSources()
    }

    deinit {
        targets.deallocate()
        sources.deinitialize(count: AfterRainEngine.sourceCount)
        sources.deallocate()
    }

    func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "rate": targets[0] = min(max(value, 0.2), 10)
        case "space": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    func reset() {
        impacts.reset()
        bubbles.reset()
        room.reset()
        reflections.reset()
        st = State(seed: seed, sampleRate: sampleRate, rate: targets[0], space: targets[1])
        placeSources()
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "rate": return st.rateNow
        case "space": return st.spaceNow
        default: return 0
        }
    }

    /// Giọt dày thì từng giọt nhỏ đi (−5 dB mỗi thập phân quanh 3 giọt/giây), để mọi mức `rate` nằm trong −28…−14 dBFS.
    private static func rateTrim(_ rate: Float) -> Float { AlgoKit.db(-5 * log10f(max(rate, 0.2) / 3)) }

    /// Mỗi chỗ nhỏ giọt một bề mặt, vị trí, cỡ giọt riêng (cố định theo seed).
    private func placeSources() {
        var rng = Rng(seed: Rng.derive(seed, 20))
        let kinds: [Surface] = [.puddle, .puddle, .leaf, .metal, .puddle, .ground, .leaf, .pot]
        let period = Double(AfterRainEngine.sourceCount) / (0.8 * Double(st.rateNow)) * fs
        for i in 0..<AfterRainEngine.sourceCount {
            var src = Source()
            src.surface = kinds[i]
            src.pan = rng.range(-0.8, 0.8)
            src.loud = rng.range(0.55, 1)
            src.radius = rng.range(1.4, 3.0)
            src.pitch = src.surface == .metal ? rng.range(1800, 3000) : rng.range(1200, 2600)
            src.period = period
            src.countdown = Double(rng.uniform()) * period
            sources[i] = src
        }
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
        s.rateNow = s.rate.next(targets[0])
        s.spaceNow = s.space.next(targets[1])
        let sp = s.spaceNow
        room.set(decayS: 0.35 + 1.9 * sp, damping: 0.45, mix: 0.06 + 0.42 * sp)
        reflections.setMix(0.12 + 0.3 * sp)
        s.gainRamp.aim(AfterRainEngine.rateTrim(s.rateNow))
        s.drizzleGain.aim((debugLayers & 1 != 0 ? 0.008 : 0) * AlgoKit.db(3 * s.drift.next()))
        let n = AlgoKit.control
        // Tám chỗ nhỏ giọt: gần đều (±15%); rate đổi quá 2 lần thì hẹn lại theo chu kỳ mới.
        let period = Double(AfterRainEngine.sourceCount) / (0.8 * Double(s.rateNow)) * fs
        muted = debugLayers & 2 == 0
        for i in 0..<AfterRainEngine.sourceCount {
            var src = sources[i]
            let ratio = period / src.period
            if ratio > 2 || ratio < 0.5 {
                src.countdown *= ratio
                src.period = period
            }
            var guardCount = 0
            while src.countdown < Double(n) && guardCount < 4 {
                drop(&s, src)
                src.period = period
                src.countdown += period * Double(s.rng.range(0.85, 1.15))
                guardCount += 1
            }
            src.countdown -= Double(n)
            sources[i] = src
        }
        s.stray.setRate(Double(0.2 * s.rateNow))
        for _ in 0..<s.stray.take(n) {
            var src = Source()
            let k = s.rng.uniform()
            src.surface = k < 0.45 ? .puddle : (k < 0.75 ? .leaf : (k < 0.9 ? .ground : .metal))
            src.pan = s.rng.range(-0.9, 0.9)
            src.loud = s.rng.range(0.3, 0.8)
            src.radius = s.rng.range(1.2, 3.2)
            src.pitch = src.surface == .metal ? s.rng.range(1800, 3200) : s.rng.range(1200, 2800)
            muted = debugLayers & 4 == 0
            drop(&s, src)
        }
        muted = debugLayers & 8 == 0
        for _ in 0..<s.far.take(n) { farDrop(&s) }
        for _ in 0..<s.gutter.take(n) {
            let r = BubbleBank.powerLawRadius(minMM: 1.6, maxMM: 6, exponent: 2.2, u: s.rng.uniform())
            let a = 0.0045 * r * s.rng.range(0.4, 1)
            let pan = 0.75 + s.rng.range(-0.1, 0.1)
            let rise = s.rng.range(0.1, 0.4)
            if debugLayers & 16 != 0 { bubbles.trigger(radiusMM: r, amplitude: a, pan: pan, rise: rise, attackMs: 2) }
        }
    }

    /// Một giọt chạm bề mặt của chỗ nhỏ giọt `src`.
    private func drop(_ s: inout State, _ src: Source) {
        s.events += 1
        let a = src.loud * s.rng.range(0.8, 1.15) * (muted ? 0 : 1)
        let pan = src.pan
        switch src.surface {
        case .puddle:
            // Va chạm nặng tiếng + bọt kéo theo (cao độ trượt lên rõ: "tỏng").
            impacts.trigger(frequencyHz: s.rng.range(380, 900), q: 1.2, amplitude: 0.08 * a, attackMs: 0.3,
                            decayMs: s.rng.range(3, 6), click: 0, pan: pan)
            if s.rng.chance(0.8) {
                let r = src.radius * s.rng.range(0.94, 1.06)
                bubbles.trigger(radiusMM: r, amplitude: 0.42 * a, pan: pan, rise: s.rng.range(0.25, 0.6), attackMs: 0.5)
            }
            if s.rng.chance(0.25) {
                bubbles.trigger(radiusMM: src.radius * s.rng.range(0.6, 0.8), amplitude: 0.1 * a, pan: pan,
                                rise: s.rng.range(0.1, 0.4), attackMs: 0.3)
            }
        case .leaf:
            impacts.trigger(frequencyHz: src.pitch * s.rng.range(0.9, 1.1), q: s.rng.range(1.5, 2.5), amplitude: 0.2 * a,
                            attackMs: 0.1, decayMs: s.rng.range(4, 8), click: 0.15, pan: pan)
            impacts.trigger(frequencyHz: s.rng.range(220, 420), q: 3, amplitude: 0.08 * a, attackMs: 0.5,
                            decayMs: 10, click: 0.3, pan: pan)
        case .metal:
            // Ba partial không hòa âm của máng tôn, ngân 40–150 ms.
            let f0 = src.pitch * s.rng.range(0.99, 1.01)
            impacts.trigger(frequencyHz: f0, q: s.rng.range(90, 140), amplitude: 0.05 * a, attackMs: 0.05,
                            decayMs: 1, click: 1, pan: pan)
            impacts.trigger(frequencyHz: f0 * 2.31, q: s.rng.range(80, 120), amplitude: 0.012 * a, attackMs: 0.05,
                            decayMs: 1, click: 1, pan: pan)
            impacts.trigger(frequencyHz: f0 * 0.53, q: 40, amplitude: 0.03 * a, attackMs: 0.05,
                            decayMs: 1, click: 1, pan: pan)
            impacts.trigger(frequencyHz: s.rng.range(2500, 4500), q: 1, amplitude: 0.025 * a, attackMs: 0.05,
                            decayMs: 1.5, click: 0, pan: pan)
        case .ground:
            impacts.trigger(frequencyHz: s.rng.range(600, 1200), q: 0.8, amplitude: 0.14 * a, attackMs: 0.2,
                            decayMs: 2.5, click: 0, pan: pan)
            impacts.trigger(frequencyHz: s.rng.range(2000, 3800), q: 1, amplitude: 0.06 * a, attackMs: 0.05,
                            decayMs: s.rng.range(1.5, 4), click: 0, pan: pan)
        case .pot:
            let r = src.radius * 1.5 * s.rng.range(0.95, 1.05)
            bubbles.trigger(radiusMM: r, amplitude: 0.28 * a, pan: pan, rise: s.rng.range(0.2, 0.5), attackMs: 0.4)
            impacts.trigger(frequencyHz: s.rng.range(330, 380), q: 14, amplitude: 0.05 * a, attackMs: 0.3,
                            decayMs: 3, click: 0.6, pan: pan)
        }
    }

    /// Giọt ở xa: nhỏ, tối (bọt hoặc tiếng tách), làm nền có chiều sâu.
    private func farDrop(_ s: inout State) {
        let pan = s.rng.range(-1, 1)
        let a = s.rng.range(0.006, 0.02) * (muted ? 0 : 1)
        if s.rng.chance(0.5) {
            bubbles.trigger(radiusMM: s.rng.range(1.5, 3.5), amplitude: a, pan: pan, rise: 0.3, attackMs: 1)
        } else {
            impacts.trigger(frequencyHz: s.rng.range(700, 1800), q: 1.2, amplitude: a, attackMs: 0.3, decayMs: 4,
                            click: 0, pan: pan)
        }
    }

    private func segment(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            let d = s.drizzleLP.process(s.drizzle.next()) * s.drizzleGain.next()
            l[i] = d.x
            r[i] = d.y
        }
        impacts.render(addingTo: l, right: r, frameCount: n)
        bubbles.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = AfterRainEngine.kGain
        for i in 0..<n {
            let (a, b) = room.process(l[i], r[i])
            let g = s.gainRamp.next() * k
            l[i] = SoftClip.ceiling(a * g)
            r[i] = SoftClip.ceiling(b * g)
        }
    }
}
