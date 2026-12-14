import Foundation
import simd

/// Mưa trên mái tôn (`rain`/`tin_roof`) và mưa ngoài cửa kính (`rain`/`window`), do `RainEngine` giao lại.
/// Mái tôn: mỗi hạt là một xung lực ngắn (chạm 0,2–0,5 ms, hạt to thì tối hơn) đập vào hai tấm tôn trái/phải; mỗi tấm
/// là thân tám mode với mode chính ở `resonanceHz`, cộng tiếng xì kim loại dày (khuếch tán allpass), tiếng thình trầm
/// của mái và giọt to từ cây/mái hiên gõ ngân. Máng xối róc rách (ồn dải hẹp + bọt van den Doel).
/// Cửa kính: mưa ngoài nghe qua kính (tối), hạt gõ "tách" lên kính kèm tiếng "bộp" của tấm kính, dòng nước chảy
/// xuống (chuỗi tiếng tách li ti), và hai chỗ nhỏ giọt ở bậu cửa (gần đều, "tõm" có bọt). Cả hai thở chậm kiểu 1/f.
/// Đợt 5: cửa kính thêm "dồn rồi thưa" chậm 8–32 s (mật độ hạt và mức, trong khoảng ±3 dB), vì mưa thật không đều đều;
/// độ sâu tăng dần trong 15 s đầu để âm bắt đầu đúng mức chuẩn.
/// `intensity`: mật độ và cỡ hạt; `distance`: xa thì tối và nhẹ hạt; `resonanceHz` (ẩn, mái tôn): mode chính của tấm.
final class RainSurfaceEngine: AlgoDelegate {
    enum Surface { case tin, glass }

    private struct State {
        var phase = 0
        var intensity: Smoother
        var distance: Smoother
        var resonance: Smoother
        var iNow: Float
        var dNow: Float
        var fNow: Float
        var rng: Rng
        var breath: FlickerDrift
        var gust: FlickerDrift
        var surge: FlickerDrift
        var surgeTicks = 0
        var drops: AlgoKit.Clock
        var heavy: AlgoKit.Clock
        var dripA: AlgoKit.Clock
        var dripB: AlgoKit.Clock
        var washNoise: AlgoKit.Pink2
        var washLP = AlgoKit.Biquad2()
        var washHP = AlgoKit.OnePole2()
        var trickleBP = AlgoKit.Biquad2()
        var contact = AlgoKit.OnePole2()
        var excDC = AlgoKit.OnePole2()
        var thud = AlgoKit.Biquad2()
        var shimmerBP = AlgoKit.Biquad2()
        var distLP = AlgoKit.Biquad2()
        var plateL = ModalBody()
        var plateR = ModalBody()
        var wash = AlgoKit.Ramp()
        var trickle = AlgoKit.Ramp()
        var trim = AlgoKit.Ramp()
        var dropGain = AlgoKit.Ramp()
        var trickleWalk: Float = 0.5
        var appliedRes: Float = -1
        var appliedDist: Float = -1
        var appliedContact: Float = -1
        var apIndex = 0
        var rivTicks = 0
        var rivNext = 0
        var rivPan: Float = 0
        var events = 0

        init(surface: Surface, seed: UInt64, sampleRate: Double, intensity i: Float, distance d: Float, resonance f: Float) {
            let tick = Float(sampleRate) / Float(AlgoKit.control)
            intensity = AlgoKit.controlSmoother(timeMs: 1500, sampleRate: sampleRate, initial: i)
            distance = AlgoKit.controlSmoother(timeMs: 300, sampleRate: sampleRate, initial: d)
            resonance = AlgoKit.controlSmoother(timeMs: 500, sampleRate: sampleRate, initial: f)
            iNow = i
            dNow = d
            fNow = f
            rng = Rng(seed: Rng.derive(seed, 1))
            breath = FlickerDrift(seed: Rng.derive(seed, 2), tickRate: tick, shortestPeriodS: 1.5, octaves: 4)
            gust = FlickerDrift(seed: Rng.derive(seed, 3), tickRate: tick, shortestPeriodS: 6, octaves: 3)
            surge = FlickerDrift(seed: Rng.derive(seed, 21), tickRate: tick, shortestPeriodS: 8, octaves: 3)
            drops = AlgoKit.Clock(seed: Rng.derive(seed, 4), sampleRate: sampleRate, rate: 100)
            heavy = AlgoKit.Clock(seed: Rng.derive(seed, 5), sampleRate: sampleRate, rate: 1)
            dripA = AlgoKit.Clock(seed: Rng.derive(seed, 6), sampleRate: sampleRate, rate: 1, jitter: surface == .tin ? -1 : 0.22)
            dripB = AlgoKit.Clock(seed: Rng.derive(seed, 7), sampleRate: sampleRate, rate: 0.6, jitter: 0.3)
            washNoise = AlgoKit.Pink2(seed: Rng.derive(seed, 8))
            washHP.setCutoff(surface == .tin ? 250 : 200, sampleRate: sampleRate)
            thud.setBandpass(170, q: 1.1, sampleRate: sampleRate)
            excDC.setCutoff(40, sampleRate: sampleRate)
            shimmerBP.setBandpass(5200, q: 0.8, sampleRate: sampleRate)
            if surface == .tin {
                trickleBP.setBandpass(1700, q: 1.3, sampleRate: sampleRate)
            } else {
                trickleBP.setBandpass(2100, q: 2, sampleRate: sampleRate)
                washLP.setLowpass(2600, q: 0.6, sampleRate: sampleRate)
                // Tấm kính lớn: mode trầm, tắt nhanh vì khung kẹp.
                plateL.tune(frequencies: SIMD8(190, 330, 520, 760, 1050, 1420, 1900, 2600), q: SIMD8(10, 14, 16, 18, 20, 22, 24, 26),
                            gains: SIMD8(1, 0.85, 0.7, 0.55, 0.45, 0.35, 0.28, 0.2), sampleRate: sampleRate)
                plateR.tune(frequencies: SIMD8(205, 352, 545, 790, 1095, 1470, 1975, 2690), q: SIMD8(10, 14, 16, 18, 20, 22, 24, 26),
                            gains: SIMD8(1, 0.8, 0.72, 0.5, 0.47, 0.33, 0.3, 0.2), sampleRate: sampleRate)
            }
        }
    }

    private static let apSize = 128
    private static let apDelays = (41, 67, 103)
    private static let apGain: Float = 0.68
    private let surface: Surface
    private let sampleRate: Double
    private let seed: UInt64
    private let targets: UnsafeMutablePointer<Float>   // 0 intensity, 1 distance, 2 resonanceHz
    private let exc: UnsafeMutablePointer<SIMD2<Float>>
    private let ap: UnsafeMutablePointer<SIMD2<Float>>
    private let impacts: ImpactBank
    private let bubbles: BubbleBank
    private let reflections: EarlyReflections
    private var st: State

    /// Chỉ dùng khi đo. Mái tôn: 1 mưa nền, 2 tấm tôn, 4 xì kim loại, 8 thình, 16 máng xối, 32 giọt to.
    /// Cửa kính: 1 mưa ngoài, 2 tiếng tách trên kính, 4 dòng chảy, 8 tấm kính, 16 giọt bậu cửa.
    var debugLayers = 0xFF

    private func lf(_ bit: Int) -> Float { debugLayers & bit != 0 ? 1 : 0 }

    /// Hạt mưa (mái tôn) hoặc tiếng gõ lên kính (cửa kính) kể từ lúc tạo hoặc reset.
    var debugEventCount: Int { st.events }

    init(config: GeneratorConfig) {
        let surface: Surface = config.variant == "tin_roof" ? .tin : .glass
        self.surface = surface
        sampleRate = config.sampleRate
        seed = config.seed
        targets = .allocate(capacity: 3)
        targets[0] = AlgoKit.clamp(config.value("intensity", surface == .tin ? 0.55 : 0.5), 0, 1)
        targets[1] = AlgoKit.clamp(config.value("distance", surface == .tin ? 0.15 : 0.7), 0, 1)
        targets[2] = AlgoKit.clamp(config.value("resonanceHz", 2800), 0, 6000)
        exc = .allocate(capacity: AlgoKit.control)
        exc.initialize(repeating: SIMD2(), count: AlgoKit.control)
        ap = .allocate(capacity: 3 * RainSurfaceEngine.apSize)
        ap.initialize(repeating: SIMD2(), count: 3 * RainSurfaceEngine.apSize)
        impacts = ImpactBank(capacity: 24, sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 10))
        bubbles = BubbleBank(capacity: 16, sampleRate: config.sampleRate)
        reflections = EarlyReflections(sampleRate: config.sampleRate, seed: Rng.derive(config.seed, 11),
                                       sizeMs: surface == .tin ? 20 : 12, dampingHz: 4500, mix: surface == .tin ? 0.18 : 0.22)
        st = State(surface: surface, seed: config.seed, sampleRate: config.sampleRate,
                   intensity: targets[0], distance: targets[1], resonance: targets[2])
        st.trim.snap(trim(targets[0]))
    }

    deinit {
        targets.deallocate()
        exc.deinitialize(count: AlgoKit.control)
        exc.deallocate()
        ap.deinitialize(count: 3 * RainSurfaceEngine.apSize)
        ap.deallocate()
    }

    func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "intensity": targets[0] = min(max(value, 0), 1)
        case "distance": targets[1] = min(max(value, 0), 1)
        case "resonanceHz": targets[2] = min(max(value, 0), 6000)
        default: break
        }
    }

    func reset() {
        for i in 0..<AlgoKit.control { exc[i] = SIMD2() }
        for i in 0..<(3 * RainSurfaceEngine.apSize) { ap[i] = SIMD2() }
        impacts.reset()
        bubbles.reset()
        reflections.reset()
        st = State(surface: surface, seed: seed, sampleRate: sampleRate,
                   intensity: targets[0], distance: targets[1], resonance: targets[2])
        st.trim.snap(trim(targets[0]))
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "intensity": return st.iNow
        case "distance": return st.dNow
        case "resonanceHz": return st.fNow
        default: return 0
        }
    }

    /// Bù mức theo `intensity` quanh giá trị catalog để đi 0 → 1 tăng khoảng 8 dB (spec: 5–12 dB).
    private func trim(_ i: Float) -> Float {
        surface == .tin ? AlgoKit.db(-6 * (i - 0.55)) : AlgoKit.db(-4 * (i - 0.5))
    }

    private var kGain: Float { surface == .tin ? 2.7 : 24.4 }

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        var s = st
        defer { st = s }
        var offset = 0
        while offset < frameCount {
            if s.phase == 0 {
                if surface == .tin { controlTin(&s) } else { controlGlass(&s) }
            }
            let n = min(frameCount - offset, AlgoKit.control - s.phase)
            if surface == .tin {
                segmentTin(&s, left + offset, right + offset, n)
            } else {
                segmentGlass(&s, left + offset, right + offset, n)
            }
            s.phase = (s.phase + n) & (AlgoKit.control - 1)
            offset += n
        }
    }

    // MARK: Control

    /// Chung: làm mượt tham số, hơi thở, mật độ hiệu dụng.
    private func common(_ s: inout State) -> (iEff: Float, breath: Float) {
        s.iNow = s.intensity.next(targets[0])
        s.dNow = s.distance.next(targets[1])
        s.fNow = s.resonance.next(targets[2])
        let breath = s.breath.next()
        let gust = s.gust.next()
        let iEff = min(max(s.iNow * (1 + 0.24 * breath + 0.12 * gust), 0), 1)
        s.trim.aim(trim(s.iNow))
        return (iEff, breath)
    }

    private func controlTin(_ s: inout State) {
        let (iEff, breath) = common(&s)
        let d = s.dNow
        for k in 0..<AlgoKit.control { exc[k] = SIMD2() }
        if abs(s.fNow - s.appliedRes) > 0.5 {
            s.appliedRes = s.fNow
            tunePlates(&s, centre: max(s.fNow, 300))
        }
        if abs(d - s.appliedDist) > 1e-4 {
            s.appliedDist = d
            s.distLP.setLowpass(16_000 * powf(0.18, d), q: 0.707, sampleRate: sampleRate)
            s.washLP.setLowpass(9000 * powf(0.3, d), q: 0.6, sampleRate: sampleRate)
        }
        let contactHz = (6500 - 2500 * iEff) * (1 - 0.5 * d)
        if abs(contactHz - s.appliedContact) > 40 {
            s.appliedContact = contactHz
            s.contact.setCutoff(contactHz, sampleRate: sampleRate)
        }
        s.dropGain.aim(1 - 0.3 * d)
        s.wash.aim(0.22 * (0.25 + 0.75 * iEff) * AlgoKit.db(2.2 * breath) * lf(1))
        // Hạt mưa: xung lực đặt đúng mẫu trong tick, hạt to hiếm (luật lũy thừa).
        s.drops.setRate(Double(150 * powf(10, 1.2 * iEff)))
        let maxR = 1.6 + 1.8 * iEff
        let plates = lf(2) + lf(4) + lf(8) > 0 ? Float(1) : 0
        for _ in 0..<s.drops.take(AlgoKit.control) {
            s.events += 1
            let r = BubbleBank.powerLawRadius(minMM: 0.5, maxMM: maxR, exponent: 2.4, u: s.rng.uniform())
            let a = 0.6 * powf(r / 1.5, 1.2) * plates
            let (gl, gr) = FastMath.pan(s.rng.range(-0.9, 0.9))
            let at = min(Int(s.rng.uniform() * Float(AlgoKit.control)), AlgoKit.control - 1)
            exc[at] += SIMD2(a * gl, a * gr)
        }
        // Giọt to từ cây/mái hiên: gõ cả tấm, ngân rõ.
        s.heavy.setRate(Double(0.4 + 2.2 * iEff))
        for _ in 0..<s.heavy.take(AlgoKit.control) {
            let a = s.rng.range(0.008, 0.025) * lf(32)
            let (gl, gr) = FastMath.pan(s.rng.range(-0.8, 0.8))
            s.plateL.strike(amplitude: a * gl, weights: RainSurfaceEngine.weights(&s.rng))
            s.plateR.strike(amplitude: a * gr, weights: RainSurfaceEngine.weights(&s.rng))
            let at = min(Int(s.rng.uniform() * Float(AlgoKit.control)), AlgoKit.control - 1)
            exc[at] += SIMD2(gl, gr) * (12 * a)
        }
        // Máng xối: nước chảy róc rách và bọt ở miệng ống xả (bên phải).
        s.trickleWalk += 0.25 * (s.rng.uniform() - s.trickleWalk)
        s.trickle.aim(0.09 * (0.15 + 0.85 * iEff) * (0.5 + s.trickleWalk) * lf(16))
        s.dripA.setRate(Double(3 + 14 * iEff))
        for _ in 0..<s.dripA.take(AlgoKit.control) {
            let r = BubbleBank.powerLawRadius(minMM: 1, maxMM: 4, exponent: 2.2, u: s.rng.uniform())
            bubbles.trigger(radiusMM: r, amplitude: 0.036 * r * s.rng.range(0.4, 1) * lf(16), pan: s.rng.range(0.55, 0.9),
                            rise: s.rng.range(0.1, 0.4), attackMs: 0.5)
        }
        reflections.setMix(0.14 + 0.2 * d)
    }

    private func tunePlates(_ s: inout State, centre f: Float) {
        let ratio = SIMD8<Float>(0.27, 0.43, 0.61, 0.79, 1.0, 1.31, 1.68, 2.17)
        let q = SIMD8<Float>(12, 18, 22, 24, 70, 30, 34, 38)
        s.plateL.tune(frequencies: ratio * f, q: q, gains: SIMD8(0.4, 0.5, 0.55, 0.3, 1, 0.28, 0.35, 0.25), sampleRate: sampleRate)
        var rr = ratio * (f * 1.012)
        rr[4] = f * 1.006
        s.plateR.tune(frequencies: rr, q: q, gains: SIMD8(0.45, 0.42, 0.6, 0.27, 1, 0.33, 0.3, 0.28), sampleRate: sampleRate)
    }

    private static func weights(_ rng: inout Rng) -> SIMD8<Float> {
        var w = SIMD8<Float>()
        // Dấu theo hình dạng mode tại chỗ gõ: ngẫu nhiên, nên tổng các tiếng ngân không dồn thành DC.
        for k in 0..<8 { w[k] = rng.range(0.1, 1) * (rng.chance(0.5) ? 1 : -1) }
        return w
    }

    private func controlGlass(_ s: inout State) {
        let (iBase, breath) = common(&s)
        // Mưa dồn rồi thưa (8–32 s): mật độ hạt và mức đổi chậm (độ lệch chuẩn khoảng 6% và 0,4 dB, tối đa khoảng ±21% và
        // ±1,4 dB), cộng với hơi thở và cơn gió sẵn có. Độ sâu tăng dần trong 15 s đầu.
        let surgeRampTicks = Int(15 * sampleRate) / AlgoKit.control
        if s.surgeTicks < surgeRampTicks { s.surgeTicks += 1 }
        let surge = s.surge.next() * Float(s.surgeTicks) / Float(max(1, surgeRampTicks))
        let iEff = min(max(iBase * (1 + 0.12 * surge), 0), 1)
        s.trim.aim(trim(s.iNow) * AlgoKit.db(0.8 * surge))
        let d = s.dNow
        if abs(d - s.appliedDist) > 1e-4 {
            s.appliedDist = d
            s.washLP.setLowpass(7000 * powf(0.3, d), q: 0.6, sampleRate: sampleRate)
        }
        s.dropGain.aim(1 - 0.45 * d)
        s.wash.aim(0.11 * (0.25 + 0.75 * iEff) * AlgoKit.db(1.4 * breath) * lf(1))
        let near = 1 - 0.45 * d
        // Hạt gõ lên kính: "tách" sáng rất ngắn + "bộp" của tấm kính.
        s.drops.setRate(Double(8 * powf(10, 1.1 * iEff)))
        let maxR = 1.4 + 1.6 * iEff
        for _ in 0..<s.drops.take(AlgoKit.control) {
            s.events += 1
            let r = BubbleBank.powerLawRadius(minMM: 0.6, maxMM: maxR, exponent: 2.4, u: s.rng.uniform())
            let a = 0.2 * powf(r / 1.5, 0.8) * near
            let pan = s.rng.range(-0.95, 0.95)
            impacts.trigger(frequencyHz: s.rng.range(2200, 4400) * (1.2 - 0.2 * r / 1.5), q: s.rng.range(1.2, 2.2),
                            amplitude: a * lf(2), attackMs: 0.15 + 0.3 * d, decayMs: s.rng.range(0.6, 1.8), click: 0, pan: pan)
            let (gl, gr) = FastMath.pan(pan)
            let pane = 0.075 * a * lf(8)
            s.plateL.strike(amplitude: pane * gl, weights: RainSurfaceEngine.weights(&s.rng))
            s.plateR.strike(amplitude: pane * gr, weights: RainSurfaceEngine.weights(&s.rng))
        }
        // Dòng nước chảy xuống kính: chuỗi tiếng tách li ti khi các hạt nhập nhau, kèm tiếng rỉ rất khẽ.
        s.heavy.setRate(Double(0.15 + 0.4 * iEff))
        for _ in 0..<s.heavy.take(AlgoKit.control) where s.rivTicks <= 0 {
            s.rivTicks = Int(s.rng.range(1, 3) * Float(sampleRate) / Float(AlgoKit.control))
            s.rivNext = 0
            s.rivPan = s.rng.range(-0.8, 0.8)
        }
        var rivEnv: Float = 0
        if s.rivTicks > 0 {
            s.rivTicks -= 1
            rivEnv = 1
            s.rivNext -= 1
            if s.rivNext <= 0 {
                s.rivNext = Int(s.rng.range(0.025, 0.11) * Float(sampleRate) / Float(AlgoKit.control))
                s.rivPan = min(max(s.rivPan + s.rng.range(-0.04, 0.04), -1), 1)
                impacts.trigger(frequencyHz: s.rng.range(3500, 7500), q: s.rng.range(2, 4), amplitude: s.rng.range(0.015, 0.05) * lf(4),
                                attackMs: 0.05, decayMs: s.rng.range(0.4, 1), click: 0, pan: s.rivPan)
            }
        }
        s.trickleWalk += 0.3 * (s.rng.uniform() - s.trickleWalk)
        s.trickle.aim(0.012 * rivEnv * (0.4 + s.trickleWalk) * lf(4))
        // Hai chỗ nhỏ giọt ở bậu cửa: gần đều, nhanh dần theo mưa.
        s.dripA.setRate(Double(0.5 + 1.5 * iEff))
        for _ in 0..<s.dripA.take(AlgoKit.control) { sillDrip(&s, base: 3.4, pan: 0.6) }
        s.dripB.setRate(Double(0.3 + 1.0 * iEff))
        for _ in 0..<s.dripB.take(AlgoKit.control) { sillDrip(&s, base: 2.7, pan: -0.45) }
        reflections.setMix(0.16 + 0.12 * d)
    }

    private func sillDrip(_ s: inout State, base: Float, pan: Float) {
        let on = lf(16)
        let r = base * s.rng.range(0.9, 1.1)
        bubbles.trigger(radiusMM: r, amplitude: s.rng.range(0.015, 0.027) * on, pan: pan, rise: s.rng.range(0.2, 0.45), attackMs: 0.5)
        impacts.trigger(frequencyHz: s.rng.range(700, 1200), q: 1.3, amplitude: 0.021 * on, attackMs: 0.3, decayMs: 3, click: 0, pan: pan)
    }

    // MARK: Render

    private func segmentTin(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let size = RainSurfaceEngine.apSize
        let mask = size - 1
        let (d0, d1, d2) = RainSurfaceEngine.apDelays
        let g = RainSurfaceEngine.apGain
        let a0 = ap, a1 = ap + size, a2 = ap + 2 * size
        let kPlate = 9.0 * lf(2), kShim = 1.2 * lf(4), kThud = 3.1 * lf(8)
        var w = s.apIndex
        let base = s.phase
        for i in 0..<n {
            // Lực của hạt chỉ một chiều; tấm chỉ phát ra phần biến thiên nên bỏ thành phần DC trước các mode.
            let xc = s.contact.lowpass(exc[base + i])
            let x = xc - s.excDC.lowpass(xc)
            let pl = s.plateL.process(x.x)
            let pr = s.plateR.process(x.y)
            // Xì kim loại: ba allpass ngắn nối tiếp làm dày mode cao của tấm.
            let t0 = a0[(w &- d0) & mask]
            let v0 = x + g * t0
            a0[w] = v0
            let y0 = t0 - g * v0
            let t1 = a1[(w &- d1) & mask]
            let v1 = y0 + g * t1
            a1[w] = v1
            let y1 = t1 - g * v1
            let t2 = a2[(w &- d2) & mask]
            let v2 = y1 + g * t2
            a2[w] = v2
            let y2 = t2 - g * v2
            w = (w + 1) & mask
            let sh = s.shimmerBP.process(y2)
            let th = s.thud.process(x)
            let nz = s.washNoise.next()
            let wa = s.washLP.process(nz - s.washHP.lowpass(nz)) * s.wash.next()
            let tr = s.trickleBP.process(nz) * s.trickle.next()
            let dg = s.dropGain.next()
            let hit = (sh * kShim + th * kThud) * dg
            l[i] = pl * kPlate * dg + hit.x + wa.x + tr.x
            r[i] = pr * kPlate * dg + hit.y + wa.y + tr.y
        }
        s.apIndex = w
        bubbles.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = kGain
        for i in 0..<n {
            let y = s.distLP.process(SIMD2(l[i], r[i])) * (s.trim.next() * k)
            l[i] = SoftClip.ceiling(y.x)
            r[i] = SoftClip.ceiling(y.y)
        }
    }

    private func segmentGlass(_ s: inout State, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            let nz = s.washNoise.next()
            let wa = s.washLP.process(nz - s.washHP.lowpass(nz)) * s.wash.next()
            let tr = s.trickleBP.process(nz) * s.trickle.next()
            let dg = s.dropGain.next()
            l[i] = wa.x + tr.x + s.plateL.process(0) * dg
            r[i] = wa.y + tr.y + s.plateR.process(0) * dg
        }
        impacts.render(addingTo: l, right: r, frameCount: n)
        bubbles.render(addingTo: l, right: r, frameCount: n)
        reflections.process(left: l, right: r, frameCount: n)
        let k = kGain
        for i in 0..<n {
            let t = s.trim.next() * k
            l[i] = SoftClip.ceiling(l[i] * t)
            r[i] = SoftClip.ceiling(r[i] * t)
        }
    }
}
