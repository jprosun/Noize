import Foundation
import simd

/// Đài phun nước (`water`/`fountain`), do `WaterEngine` giao lại. Nước từ vòi rơi xuống bể thành dòng giọt dày đặc:
/// mỗi giọt chạm mặt nước là một tiếng tóe ngắn (va chạm qua cộng hưởng rộng, 0,6–6 kHz) và hơn một nửa kéo theo một bọt
/// khí van den Doel (bán kính theo luật lũy thừa 0,6–4 mm, tức 0,8–5,5 kHz, cao độ trượt lên): bọt là phần nghe ra
/// "nước". Thỉnh thoảng một cục nước lớn rơi "lõm" (bọt 2–5 mm). Nền là màn tóe xa (ồn hồng lọc tối, biến động nhanh
/// kiểu 1/f), tia nước xì rất nhẹ, phản xạ sớm của quảng trường. Lưu lượng gió đổi chậm (1/f) nên không bao giờ tuần hoàn.
/// Đợt 5: nền, tia và tóe cao đã hạ (chúng là tiếng "xì xào" trên 4 kHz át bọt), bọt to và dày hơn.
/// `flow`: tần suất giọt, cỡ giọt, mức nền; `brightness` (ẩn): độ sáng nền và tóe.
final class FountainEngine: AlgoDelegate {
    private struct State {
        var phase = 0
        var flow: Smoother
        var bright: Smoother
        var flowNow: Float
        var brightNow: Float
        var lpHz: Float = 0
        var rng: Rng
        var bed: AlgoKit.Pink2
        var jet: AlgoKit.Noise2
        var bedHP = AlgoKit.OnePole2()
        var bedLP = AlgoKit.Biquad2()
        var jetBP = AlgoKit.Biquad2()
        var texL: FlickerDrift
        var texR: FlickerDrift
        var gust: FlickerDrift
        var jetDrift: FlickerDrift
        var gainL = AlgoKit.Ramp()
        var gainR = AlgoKit.Ramp()
        var jetGain = AlgoKit.Ramp()
        var splash: AlgoKit.Clock
        var plop: AlgoKit.Clock
        var events = 0

        init(seed: UInt64, sampleRate: Double, flow f: Float, brightness b: Float) {
            let tick = Float(sampleRate) / Float(AlgoKit.control)
            flow = AlgoKit.controlSmoother(timeMs: 800, sampleRate: sampleRate, initial: f)
            bright = AlgoKit.controlSmoother(timeMs: 500, sampleRate: sampleRate, initial: b)
            flowNow = f
            brightNow = b
            rng = Rng(seed: Rng.derive(seed, 1))
            bed = AlgoKit.Pink2(seed: Rng.derive(seed, 2))
            jet = AlgoKit.Noise2(seed: Rng.derive(seed, 3))
            texL = FlickerDrift(seed: Rng.derive(seed, 4), tickRate: tick, shortestPeriodS: 0.035, octaves: 4)
            texR = FlickerDrift(seed: Rng.derive(seed, 5), tickRate: tick, shortestPeriodS: 0.035, octaves: 4)
            gust = FlickerDrift(seed: Rng.derive(seed, 6), tickRate: tick, shortestPeriodS: 1.5, octaves: 4)
            jetDrift = FlickerDrift(seed: Rng.derive(seed, 7), tickRate: tick, shortestPeriodS: 0.4, octaves: 3)
            splash = AlgoKit.Clock(seed: Rng.derive(seed, 8), sampleRate: sampleRate, rate: Double(FountainEngine.splashRate(f)))
            plop = AlgoKit.Clock(seed: Rng.derive(seed, 9), sampleRate: sampleRate, rate: Double(FountainEngine.plopRate(f)))
            jetBP.setBandpass(2600, q: 0.7, sampleRate: sampleRate)
            bedHP.setCutoff(280, sampleRate: sampleRate)
        }
    }

    private static let kGain: Float = 2.35
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>
    private let impacts: ImpactBank
    private let bubbles: BubbleBank
    private let reflections: EarlyReflections
    private var st: State

    /// Giọt chạm mặt nước (tiếng tóe) kể từ lúc tạo hoặc reset.
    var debugEventCount: Int { st.events }
    /// Bật tắt lớp khi đo (1 nền, 2 tóe, 4 bọt, 8 tia, 16 cục lớn). Lớp tắt vẫn chạy để các lớp khác không đổi.
    var debugLayers = 31

    init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        seed = config.seed
        targets = .allocate(capacity: 2)
        targets[0] = AlgoKit.clamp(config.value("flow", 0.6), 0, 1)
        targets[1] = AlgoKit.clamp(config.value("brightness", 0.7), 0, 1)
        impacts = ImpactBank(capacity: 32, sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 10))
        bubbles = BubbleBank(capacity: 48, sampleRate: config.sampleRate)
        reflections = EarlyReflections(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 11),
                                       sizeMs: 30, dampingHz: 4000, mix: 0.3)
        st = State(seed: config.seed, sampleRate: config.sampleRate, flow: targets[0], brightness: targets[1])
    }

    deinit { targets.deallocate() }

    func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "flow": targets[0] = min(max(value, 0), 1)
        case "brightness": targets[1] = min(max(value, 0), 1)
        default: break
        }
    }

    func reset() {
        impacts.reset()
        bubbles.reset()
        reflections.reset()
        st = State(seed: seed, sampleRate: sampleRate, flow: targets[0], brightness: targets[1])
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "flow": return st.flowNow
        case "brightness": return st.brightNow
        default: return 0
        }
    }

    /// Giọt chạm mặt nước mỗi giây.
    private static func splashRate(_ flow: Float) -> Float { 150 + 600 * flow }
    /// Cục nước lớn mỗi giây.
    private static func plopRate(_ flow: Float) -> Float { 0.8 + 3 * flow }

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
        s.flowNow = s.flow.next(targets[0])
        s.brightNow = s.bright.next(targets[1])
        let f = s.flowNow
        let gust = s.gust.next()
        let lp = 1800 * powf(3.2, s.brightNow)
        if abs(lp - s.lpHz) > 0.002 * lp {
            s.lpHz = lp
            s.bedLP.setLowpass(lp, q: 0.707, sampleRate: sampleRate)
        }
        let bedLevel = 0.3 * (0.45 + 0.55 * f) * AlgoKit.db(1.5 * gust)
        let on = debugLayers & 1 != 0 ? Float(1) : 0
        s.gainL.aim(on * bedLevel * AlgoKit.db(4.5 * s.texL.next()))
        s.gainR.aim(on * bedLevel * AlgoKit.db(4.5 * s.texR.next()))
        let jetOn = debugLayers & 8 != 0 ? Float(1) : 0
        s.jetGain.aim(jetOn * 0.2 * (0.05 + 0.08 * f) * AlgoKit.db(2 * s.jetDrift.next()))
        s.splash.setRate(Double(FountainEngine.splashRate(f) * (1 + 0.22 * gust)))
        s.plop.setRate(Double(FountainEngine.plopRate(f)))
        for _ in 0..<s.splash.take(AlgoKit.control) { splash(&s) }
        for _ in 0..<s.plop.take(AlgoKit.control) { plop(&s) }
    }

    private func segment(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        continuous(&s, l, r, n)
        impacts.render(addingTo: l, right: r, frameCount: n)
        bubbles.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = FountainEngine.kGain
        for i in 0..<n {
            l[i] = SoftClip.ceiling(l[i] * k)
            r[i] = SoftClip.ceiling(r[i] * k)
        }
    }

    @inline(__always)
    private func continuous(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            let x = s.bed.next()
            let bed = s.bedLP.process(x - s.bedHP.lowpass(x))
            let jet = s.jetBP.process(s.jet.next()) * s.jetGain.next()
            let gl = s.gainL.next(), gr = s.gainR.next()
            l[i] = bed.x * gl + jet.x
            r[i] = bed.y * gr + jet.y
        }
    }

    /// Một giọt rơi xuống bể: tiếng tóe, thường kéo theo một bọt.
    private func splash(_ s: inout State) {
        s.events += 1
        let f = s.flowNow
        let size = powf(s.rng.uniform(), 2.2)
        let pan = s.rng.range(-0.85, 0.85)
        let bright = 0.75 + 0.35 * s.brightNow
        let hz = min(6000, max(600, (900 + 3800 * (1 - size)) * s.rng.range(0.7, 1.2) * bright))
        let amp = 1.4 * (0.05 + 0.3 * size) * s.rng.range(0.6, 1)
        let q = s.rng.range(0.7, 2.0)
        let decay = 0.8 + 3 * size
        if debugLayers & 2 != 0 {
            impacts.trigger(frequencyHz: hz, q: q, amplitude: amp, attackMs: 0.05, decayMs: decay, click: 0, pan: pan)
        }
        let u = s.rng.uniform()
        if s.rng.chance(0.35 + 0.25 * f) {
            // Bọt kéo theo: nhiều bọt nhỏ, ít bọt lớn; biên độ tỉ lệ bán kính.
            let radius = BubbleBank.powerLawRadius(minMM: 0.6, maxMM: 4.0, exponent: 2.6, u: u)
            let a = 0.08 * radius * s.rng.range(0.55, 1)
            let rise = s.rng.range(0.05, 0.35)
            let p = min(max(pan + s.rng.range(-0.05, 0.05), -1), 1)
            if debugLayers & 4 != 0 {
                bubbles.trigger(radiusMM: radius, amplitude: a, pan: p, rise: rise, attackMs: 0.2)
            }
        }
    }

    /// Một cục nước lớn: tiếng "lõm" trầm hơn và một bọt to cao độ trượt lên rõ.
    private func plop(_ s: inout State) {
        let pan = s.rng.range(-0.7, 0.7)
        let hz = s.rng.range(350, 900)
        let amp = s.rng.range(0.2, 0.5)
        let decay = s.rng.range(6, 14)
        let radius = s.rng.range(2.2, 5.5)
        let a = s.rng.range(0.17, 0.37)
        let rise = s.rng.range(0.15, 0.45)
        let q = s.rng.range(1.0, 1.6)
        guard debugLayers & 16 != 0 else { return }
        impacts.trigger(frequencyHz: hz, q: q, amplitude: amp, attackMs: 0.3, decayMs: decay,
                        click: 0, pan: pan)
        bubbles.trigger(radiusMM: radius, amplitude: a, pan: pan, rise: rise, attackMs: 0.5)
    }
}
