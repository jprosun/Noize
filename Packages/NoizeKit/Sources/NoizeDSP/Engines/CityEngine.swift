import Foundation

/// Engine "city": phố xa qua cửa sổ tầng cao (distant) và dòng xe cao tốc xa (highway). Nền ù trầm của thành phố cộng các xe
/// chạy ngang từ bên này sang bên kia (docs/04b mục 11).
///
/// Mỗi xe là một đường cong độ to (tăng `(t/p)²`, giảm `((1−t)/(1−p))^1,6`), tâm phổ quét `f_hi → f_lo` và pan quét `±0,9`.
/// Để rẻ CPU, mọi xe dùng chung một dàn lọc bandpass 4 dải (và một nguồn nhiễu tiếng lốp): ở khối điều khiển, mỗi xe đóng góp
/// độ lợi vào các dải (nội suy theo tần số tâm) và vào hai kênh (theo pan); mỗi mẫu chỉ còn nhân độ lợi tổng với 5 tín hiệu.
public final class CityEngine: SoundGenerator {
    private static let variantNames = ["distant", "highway"]
    private static let bandCenters: [Float] = [300, 550, 1000, 1800]
    private static let poolSize = 16
    private static let logSize = 128

    private struct Vehicle {
        var active = false
        var elapsed: Float = 0
        var duration: Float = 3
        var peak: Float = 0.5
        var dir: Float = 1
        var fHi: Float = 1200, fLo: Float = 600
        var gain: Float = 0.3
        var tire: Float = 1
        var amHz: Float = 0
        var amPhase: Float = 0
    }

    private struct LogEntry {
        var start: Int64 = 0
        var duration: Int = 0
        var dir: Int = 1
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var index: Int64 = 0
        var brownL: BrownNoise, brownR: BrownNoise
        var lpL = Biquad(), lpR = Biquad()
        var pink: PinkNoise
        var midBp = Biquad()
        var bank0 = Biquad(), bank1 = Biquad(), bank2 = Biquad(), bank3 = Biquad()
        var bankNoise: PinkNoise
        var tireNoise: BrownNoise
        var tireLp = OnePole()
        var traffic: Smoother
        var walk: RandomWalk
        var gBase = LifeRamp(), gMid = LifeRamp()
        var gL0 = LifeRamp(), gL1 = LifeRamp(), gL2 = LifeRamp(), gL3 = LifeRamp(), gLT = LifeRamp()
        var gR0 = LifeRamp(), gR1 = LifeRamp(), gR2 = LifeRamp(), gR3 = LifeRamp(), gRT = LifeRamp()
        var nextVehicle: Float = 1
        var count = 0
        var logPos = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 traffic
    private let vehicles: UnsafeMutablePointer<Vehicle>
    private let log: UnsafeMutablePointer<LogEntry>
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float
    private let rhoCross: Float = 0.8                      // √(1 − 0,6²)

    /// Số xe đã xuất hiện.
    var debugVehicleCount: Int { s.pointee.count }
    var debugEventCount: Int { s.pointee.count }

    /// (mẫu bắt đầu, độ dài mẫu, hướng ±1) của tối đa 128 xe gần nhất, theo thứ tự thời gian.
    var debugVehicleLog: [(start: Int64, duration: Int, dir: Int)] {
        let n = min(s.pointee.count, CityEngine.logSize)
        let first = s.pointee.count - n
        return (0..<n).map { i in
            let e = log[(first + i) % CityEngine.logSize]
            return (e.start, e.duration, e.dir)
        }
    }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = CityEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        outputGain = index == 0 ? 1.03 : 0.71
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("traffic", index == 0 ? 0.4 : 0.8), 0, 1)
        vehicles = .allocate(capacity: CityEngine.poolSize)
        vehicles.initialize(repeating: Vehicle(), count: CityEngine.poolSize)
        log = .allocate(capacity: CityEngine.logSize)
        log.initialize(repeating: LogEntry(), count: CityEngine.logSize)
        s = .allocate(capacity: 1)
        s.initialize(to: CityEngine.makeState(seed: seed, sampleRate: sampleRate, variant: index, targets: targets))
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        vehicles.deinitialize(count: CityEngine.poolSize)
        vehicles.deallocate()
        log.deinitialize(count: CityEngine.logSize)
        log.deallocate()
        targets.deallocate()
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        if key == "traffic" { targets[0] = LifeMath.clamp(value, 0, 1) }
    }

    public func reset() {
        s.pointee = CityEngine.makeState(seed: seed, sampleRate: sampleRate, variant: variant, targets: targets)
        vehicles.update(repeating: Vehicle(), count: CityEngine.poolSize)
        log.update(repeating: LogEntry(), count: CityEngine.logSize)
    }

    func debugSmoothed(_ key: String) -> Float { key == "traffic" ? s.pointee.traffic.current : 0 }

    private static func makeState(seed: UInt64, sampleRate: Double, variant: Int, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var rng = Rng(seed: Rng.derive(seed, 0))
        var st = State(
            rng: rng,
            brownL: BrownNoise(seed: Rng.derive(seed, 1), sampleRate: sampleRate),
            brownR: BrownNoise(seed: Rng.derive(seed, 2), sampleRate: sampleRate),
            pink: PinkNoise(seed: Rng.derive(seed, 3)),
            bankNoise: PinkNoise(seed: Rng.derive(seed, 4)),
            tireNoise: BrownNoise(seed: Rng.derive(seed, 5), sampleRate: sampleRate),
            traffic: Smoother(timeMs: 2000, sampleRate: cr, initial: targets[0]),
            walk: RandomWalk(seed: Rng.derive(seed, 6), sampleRate: cr, minPeriodS: 10, maxPeriodS: 30))
        let lp: Float = variant == 0 ? 400 : 800
        st.lpL.setLowpass(lp, q: 0.707, sampleRate: sampleRate)
        st.lpR.setLowpass(lp, q: 0.707, sampleRate: sampleRate)
        st.midBp.setBandpass(630, q: 0.45, sampleRate: sampleRate)
        st.bank0.setBandpass(CityEngine.bandCenters[0], q: 1, sampleRate: sampleRate)
        st.bank1.setBandpass(CityEngine.bandCenters[1], q: 1, sampleRate: sampleRate)
        st.bank2.setBandpass(CityEngine.bandCenters[2], q: 1, sampleRate: sampleRate)
        st.bank3.setBandpass(CityEngine.bandCenters[3], q: 1, sampleRate: sampleRate)
        st.tireLp.setLowpass(cutoffHz: 200, sampleRate: sampleRate)
        st.nextVehicle = rng.exponential(mean: 1 / CityEngine.rate(variant, targets[0]))
        st.rng = rng
        return st
    }

    private static func rate(_ variant: Int, _ traffic: Float) -> Float {
        variant == 0 ? 0.05 + 0.5 * traffic : 0.3 + 1.5 * traffic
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

    private func spawn() {
        let st = s
        var slot = -1
        for i in 0..<CityEngine.poolSize where !vehicles[i].active { slot = i; break }
        // Bể đầy thì bỏ qua xe mới (highway lúc đông vẫn liền mạch nhờ nhiều xe chồng nhau)
        let pick = st.pointee.rng.uniform()
        var kind = 1      // 0 xe máy, 1 ô tô, 2 xe tải
        if variant == 0 { kind = pick < 0.5 ? 0 : (pick < 0.85 ? 1 : 2) } else { kind = pick < 0.7 ? 1 : 2 }
        let dir: Float = st.pointee.rng.chance(0.5) ? 1 : -1
        var v = Vehicle()
        v.active = true
        v.dir = dir
        v.peak = st.pointee.rng.range(0.4, 0.6)
        switch kind {
        case 0: v.fHi = 1500; v.fLo = 900; v.duration = st.pointee.rng.range(2, 4); v.tire = 0.6
            v.amHz = st.pointee.rng.range(35, 50); v.amPhase = st.pointee.rng.uniform()
        case 1: v.fHi = 1200; v.fLo = 600; v.duration = st.pointee.rng.range(3, 6); v.tire = 1.0
        default: v.fHi = 700; v.fLo = 350; v.duration = st.pointee.rng.range(5, 8); v.tire = 1.6
        }
        v.gain = variant == 0 ? st.pointee.rng.range(0.15, 0.5) : st.pointee.rng.range(0.2, 0.6)
        if slot >= 0 {
            vehicles[slot] = v
            log[st.pointee.logPos % CityEngine.logSize] = LogEntry(start: st.pointee.index,
                                                                    duration: Int(v.duration * sr), dir: Int(dir))
            st.pointee.logPos += 1
            st.pointee.count += 1
        }
        st.pointee.nextVehicle = st.pointee.rng.exponential(mean: 1 / CityEngine.rate(variant, targets[0]))
    }

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let traffic = st.pointee.traffic.next(targets[0])
        let wander = LifeMath.db((2 * st.pointee.walk.next() - 1) * 2)           // ±2 dB, chu kỳ 10–30 s
        st.pointee.nextVehicle -= dt
        if st.pointee.nextVehicle <= 0 { spawn() }

        var gL: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)
        var gR: (Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0)
        for i in 0..<CityEngine.poolSize where vehicles[i].active {
            vehicles[i].elapsed += dt
            let t = vehicles[i].elapsed / vehicles[i].duration
            if t >= 1 { vehicles[i].active = false; continue }
            let p = vehicles[i].peak
            let envelope = t < p ? (t / p) * (t / p) : powf((1 - t) / (1 - p), 1.6)
            var amp = vehicles[i].gain * envelope
            if vehicles[i].amHz > 0 {
                vehicles[i].amPhase += vehicles[i].amHz * dt
                vehicles[i].amPhase -= vehicles[i].amPhase.rounded(.down)
                amp *= 0.75 + 0.25 * sinf(2 * Float.pi * vehicles[i].amPhase)
            }
            // tâm phổ quét f_hi → f_lo, đưa về trọng số của 4 dải theo thang log
            let f = vehicles[i].fHi * powf(vehicles[i].fLo / vehicles[i].fHi, t)
            let u = min(max(logf(f / 300) / logf(1800.0 / 300.0) * 3, 0), 3)
            let k = min(Int(u), 2)
            let frac = u - Float(k)
            let pan = vehicles[i].dir * (-0.9 + 1.8 * t)
            let gains = Panner.gains(pan: pan)
            let a = amp * 1.414, tire = amp * vehicles[i].tire * 0.5
            let w0 = a * (1 - frac), w1 = a * frac
            switch k {
            case 0:
                gL.0 += w0 * gains.left; gL.1 += w1 * gains.left; gR.0 += w0 * gains.right; gR.1 += w1 * gains.right
            case 1:
                gL.1 += w0 * gains.left; gL.2 += w1 * gains.left; gR.1 += w0 * gains.right; gR.2 += w1 * gains.right
            default:
                gL.2 += w0 * gains.left; gL.3 += w1 * gains.left; gR.2 += w0 * gains.right; gR.3 += w1 * gains.right
            }
            gL.4 += tire * gains.left
            gR.4 += tire * gains.right
        }
        let n = LifeConst.controlBlock
        st.pointee.gL0.set(gL.0, over: n); st.pointee.gL1.set(gL.1, over: n); st.pointee.gL2.set(gL.2, over: n)
        st.pointee.gL3.set(gL.3, over: n); st.pointee.gLT.set(gL.4, over: n)
        st.pointee.gR0.set(gR.0, over: n); st.pointee.gR1.set(gR.1, over: n); st.pointee.gR2.set(gR.2, over: n)
        st.pointee.gR3.set(gR.3, over: n); st.pointee.gRT.set(gR.4, over: n)
        let level = (0.7 + 0.6 * traffic) * wander
        st.pointee.gBase.set(level, over: n)
        st.pointee.gMid.set(0.25 * level, over: n)
        st.pointee.tick &+= 1
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        for i in 0..<n {
            let gb = st.pointee.gBase.next(), gm = st.pointee.gMid.next()
            let b1 = st.pointee.brownL.next(), b2 = st.pointee.brownR.next()
            let br = 0.6 * b1 + rhoCross * b2
            var l = st.pointee.lpL.process(b1) * gb
            var r = st.pointee.lpR.process(br) * gb
            let mid = st.pointee.midBp.process(st.pointee.pink.next()) * gm
            l += mid
            r += mid
            // xe: dàn bandpass dùng chung + nhiễu lốp
            let x = st.pointee.bankNoise.next()
            let y0 = st.pointee.bank0.process(x), y1 = st.pointee.bank1.process(x)
            let y2 = st.pointee.bank2.process(x), y3 = st.pointee.bank3.process(x)
            let tire = st.pointee.tireLp.process(st.pointee.tireNoise.next())
            l += y0 * st.pointee.gL0.next() + y1 * st.pointee.gL1.next() + y2 * st.pointee.gL2.next()
                + y3 * st.pointee.gL3.next() + tire * st.pointee.gLT.next()
            r += y0 * st.pointee.gR0.next() + y1 * st.pointee.gR1.next() + y2 * st.pointee.gR2.next()
                + y3 * st.pointee.gR3.next() + tire * st.pointee.gRT.next()
            st.pointee.index += 1
            left[i] = LifePeak.limit(l * outputGain)
            right[i] = LifePeak.limit(r * outputGain)
        }
    }
}
