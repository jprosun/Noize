import Foundation
import simd

/// Engine "city": phố xa qua cửa sổ tầng cao (distant) và dòng xe cao tốc xa (highway). Nền ù trầm của thành phố cộng các xe
/// chạy ngang từ bên này sang bên kia (docs/04b mục 11, nâng độ thật ở noize-sound-algo).
///
/// Mỗi xe đi trên một đường thẳng cách người nghe `d` mét với vận tốc riêng (xe máy, ô tô, xe tải/buýt): mức theo khoảng
/// cách thật (≈ 1/r), pan theo góc nhìn, Doppler làm tiếng lốp và nhịp nổ máy cao lên khi tới gần rồi trầm xuống khi đi qua
/// ("vèooo"), xa thì tối hơn. Tiếng lốp là ồn qua cộng hưởng rộng; máy là ồn đó điều biên theo tần số nổ (không thành vạch
/// có cao độ). Xe chạy ở nửa tần số lấy mẫu (đã lọc dưới 4 kHz) trong nhóm SIMD8: distant 8 xe, highway 16 xe cùng lúc.
public final class CityEngine: SoundGenerator {
    private static let variantNames = ["distant", "highway"]
    private static let poolSize = 16
    private static let logSize = 128
    private static let soundSpeed: Float = 343

    private struct Vehicle {
        var active = false
        var elapsed: Float = 0
        var duration: Float = 3
        var dir: Float = 1
        var speed: Float = 12
        var lateral: Float = 15
        var half: Float = 30
        var gain: Float = 0.3
        var tireHz: Float = 900
        var q: Float = 0.7
        var fireHz: Float = 60
        var depth: Float = 0.2
    }

    /// Tám xe trong một làn SIMD: nguồn ồn, cộng hưởng lốp (cực phức), điều biên máy, lọc xa, pan.
    private struct Lanes {
        var noise = SIMD8<UInt32>(repeating: 1)
        var zr = SIMD8<Float>(), zi = SIMD8<Float>(), pr = SIMD8<Float>(), pi = SIMD8<Float>()
        var drive = SIMD8<Float>()
        var phase = SIMD8<UInt32>(), inc = SIMD8<UInt32>(), depth = SIMD8<Float>()
        var lp = SIMD8<Float>(), kLP = SIMD8<Float>(repeating: 0.3)
        var amp = SIMD8<Float>(), ampStep = SIMD8<Float>()
        var gl = SIMD8<Float>(), gr = SIMD8<Float>()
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
        var traffic: Smoother
        var walk: RandomWalk
        var gBase = LifeRamp(), gMid = LifeRamp()
        var nextVehicle: Float = 1
        var count = 0
        var logPos = 0
        var parity = 0
        var prevCars = SIMD2<Float>()
        var curCars = SIMD2<Float>()
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let targets: UnsafeMutablePointer<Float>      // 0 traffic
    private let vehicles: UnsafeMutablePointer<Vehicle>
    private let lanes: UnsafeMutablePointer<Lanes>
    private let log: UnsafeMutablePointer<LogEntry>
    private let s: UnsafeMutablePointer<State>
    private let outputGain: Float
    private let rhoCross: Float = 0.8                      // √(1 − 0,6²)
    private let pool: Int
    private let half: Float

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
        outputGain = index == 0 ? 0.81 : 0.32
        pool = index == 0 ? 8 : CityEngine.poolSize
        half = Float(config.sampleRate) * 0.5
        targets = .allocate(capacity: 1)
        targets[0] = LifeMath.clamp(config.value("traffic", index == 0 ? 0.4 : 0.8), 0, 1)
        vehicles = .allocate(capacity: CityEngine.poolSize)
        vehicles.initialize(repeating: Vehicle(), count: CityEngine.poolSize)
        lanes = .allocate(capacity: 2)
        lanes.initialize(repeating: Lanes(), count: 2)
        log = .allocate(capacity: CityEngine.logSize)
        log.initialize(repeating: LogEntry(), count: CityEngine.logSize)
        s = .allocate(capacity: 1)
        s.initialize(to: CityEngine.makeState(seed: seed, sampleRate: sampleRate, variant: index, targets: targets))
        seedLanes()
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        vehicles.deinitialize(count: CityEngine.poolSize)
        vehicles.deallocate()
        lanes.deinitialize(count: 2)
        lanes.deallocate()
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
        lanes.update(repeating: Lanes(), count: 2)
        log.update(repeating: LogEntry(), count: CityEngine.logSize)
        seedLanes()
    }

    func debugSmoothed(_ key: String) -> Float { key == "traffic" ? s.pointee.traffic.current : 0 }

    private func seedLanes() {
        var rng = Rng(seed: Rng.derive(seed, 7))
        for g in 0..<2 {
            for l in 0..<8 { lanes[g].noise[l] = UInt32(truncatingIfNeeded: rng.next() >> 17) | 1 }
        }
    }

    private static func makeState(seed: UInt64, sampleRate: Double, variant: Int, targets: UnsafeMutablePointer<Float>) -> State {
        let cr = sampleRate / Double(LifeConst.controlBlock)
        var rng = Rng(seed: Rng.derive(seed, 0))
        var st = State(
            rng: rng,
            brownL: BrownNoise(seed: Rng.derive(seed, 1), sampleRate: sampleRate),
            brownR: BrownNoise(seed: Rng.derive(seed, 2), sampleRate: sampleRate),
            pink: PinkNoise(seed: Rng.derive(seed, 3)),
            traffic: Smoother(timeMs: 2000, sampleRate: cr, initial: targets[0]),
            walk: RandomWalk(seed: Rng.derive(seed, 6), sampleRate: cr, minPeriodS: 10, maxPeriodS: 30))
        let lp: Float = variant == 0 ? 400 : 800
        st.lpL.setLowpass(lp, q: 0.707, sampleRate: sampleRate)
        st.lpR.setLowpass(lp, q: 0.707, sampleRate: sampleRate)
        st.midBp.setBandpass(630, q: 0.45, sampleRate: sampleRate)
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
        for i in 0..<pool where !vehicles[i].active { slot = i; break }
        // Bể đầy thì bỏ qua xe mới (highway lúc đông vẫn liền mạch nhờ nhiều xe chồng nhau)
        let pick = st.pointee.rng.uniform()
        var kind = 1      // 0 xe máy, 1 ô tô, 2 xe tải/buýt
        if variant == 0 { kind = pick < 0.5 ? 0 : (pick < 0.85 ? 1 : 2) } else { kind = pick < 0.7 ? 1 : 2 }
        let dir: Float = st.pointee.rng.chance(0.5) ? 1 : -1
        var v = Vehicle()
        v.active = true
        v.dir = dir
        let highway = variant == 1
        switch kind {
        case 0:
            v.speed = st.pointee.rng.range(9, 13)
            v.tireHz = st.pointee.rng.range(1100, 1500)
            v.q = 0.9
            v.fireHz = st.pointee.rng.range(38, 55)
            v.depth = 0.55
            v.gain = 0.55
        case 1:
            v.speed = highway ? st.pointee.rng.range(25, 33) : st.pointee.rng.range(10, 15)
            v.tireHz = st.pointee.rng.range(750, 1000)
            v.q = 0.7
            v.fireHz = st.pointee.rng.range(50, 80)
            v.depth = 0.2
            v.gain = 1
        default:
            v.speed = highway ? st.pointee.rng.range(20, 25) : st.pointee.rng.range(8, 12)
            v.tireHz = st.pointee.rng.range(420, 600)
            v.q = 0.6
            v.fireHz = st.pointee.rng.range(25, 40)
            v.depth = 0.35
            v.gain = 1.6
        }
        v.lateral = highway ? st.pointee.rng.range(35, 70) : st.pointee.rng.range(10, 22)
        v.half = 2.2 * v.lateral
        v.duration = 2 * v.half / v.speed
        v.gain *= highway ? st.pointee.rng.range(0.2, 0.6) : st.pointee.rng.range(0.15, 0.5)
        if slot >= 0 {
            vehicles[slot] = v
            log[st.pointee.logPos % CityEngine.logSize] = LogEntry(start: st.pointee.index,
                                                                    duration: Int(v.duration * sr), dir: Int(dir))
            st.pointee.logPos += 1
            st.pointee.count += 1
            let (gl, gr) = FastMath.pan(-0.9 * dir)
            lanes[slot >> 3].gl[slot & 7] = gl
            lanes[slot >> 3].gr[slot & 7] = gr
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
        let k = 2 / Float(LifeConst.controlBlock)
        let darkBase: Float = variant == 0 ? 2500 : 4000
        for i in 0..<pool {
            let g = i >> 3, l = i & 7
            var v = vehicles[i]
            var target: Float = 0
            if v.active {
                v.elapsed += dt
                if v.elapsed >= v.duration {
                    v.active = false
                } else {
                    let p = -v.half + v.speed * v.elapsed                    // vị trí dọc đường, âm = đang tới
                    let r = sqrtf(p * p + v.lateral * v.lateral)
                    let closeness = v.lateral / r
                    let t = v.elapsed / v.duration
                    let edge = min(1, min(t, 1 - t) / 0.08)                    // vào ra mượt ở hai đầu
                    target = v.gain * powf(closeness, 1.3) * edge * edge
                    let doppler = CityEngine.soundSpeed / (CityEngine.soundSpeed + v.speed * p / r)
                    let fc = v.tireHz * doppler
                    let w = 2 * Float.pi * fc / half
                    let radius = expf(-Float.pi * fc / (v.q * half))
                    let (c, sn) = FastMath.unitRotor(w)
                    lanes[g].pr[l] = radius * c
                    lanes[g].pi[l] = radius * sn
                    lanes[g].drive[l] = 1 - radius
                    lanes[g].inc[l] = UInt32(min(v.fireHz * doppler / half, 0.49) * 4_294_967_296)
                    lanes[g].depth[l] = v.depth
                    let cutoff = darkBase * (0.55 + 0.45 * closeness)
                    lanes[g].kLP[l] = min(1, 2 * Float.pi * cutoff / half)
                    let (gl, gr) = FastMath.pan(0.9 * v.dir * p / r)
                    lanes[g].gl[l] = gl
                    lanes[g].gr[l] = gr
                }
                vehicles[i] = v
            }
            lanes[g].ampStep[l] = (target - lanes[g].amp[l]) * k
        }
        let n = LifeConst.controlBlock
        let level = (0.7 + 0.6 * traffic) * wander
        st.pointee.gBase.set(level, over: n)
        st.pointee.gMid.set(0.25 * level, over: n)
        st.pointee.tick &+= 1
    }

    @inline(__always)
    private static func renderLanes(_ g: inout Lanes) -> SIMD2<Float> {
        var x = g.noise
        x ^= x &<< 13
        x ^= x &>> 17
        x ^= x &<< 5
        g.noise = x
        // bit ngẫu nhiên → số thực [1, 2) bằng cách gắn số mũ (không cần đổi kiểu từng phần tử)
        let mant = SIMD8<UInt32>(repeating: 0x3F80_0000)
        let wn = (unsafeBitCast((x &>> 9) | mant, to: SIMD8<Float>.self) - 1.5) * 3.4
        g.phase &+= g.inc                                                      // pha số nguyên tự quay vòng
        let q = (unsafeBitCast((g.phase &>> 9) | mant, to: SIMD8<Float>.self) - 1.5) * 2
        let one = SIMD8<Float>(repeating: 1)
        let wave = 4 * q * (one - simd_abs(q))                                 // ≈ sin(π q)
        let a = g.zr * g.pr - g.zi * g.pi + wn * g.drive + 1e-20
        let b = g.zr * g.pi + g.zi * g.pr
        g.zr = a
        g.zi = b
        g.amp += g.ampStep
        let engine = one + g.depth * wave
        let y = b * engine * g.amp
        g.lp += (y - g.lp) * g.kLP
        let l = g.lp * g.gl, r = g.lp * g.gr
        let hl = l.lowHalf + l.highHalf, hr = r.lowHalf + r.highHalf
        return SIMD2(hl.sum(), hr.sum())
    }

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        var la = lanes[0], lb = lanes[1]
        let two = pool > 8
        for i in 0..<n {
            let gb = st.pointee.gBase.next(), gm = st.pointee.gMid.next()
            let b1 = st.pointee.brownL.next(), b2 = st.pointee.brownR.next()
            let br = 0.6 * b1 + rhoCross * b2
            var l = st.pointee.lpL.process(b1) * gb
            var r = st.pointee.lpR.process(br) * gb
            let mid = st.pointee.midBp.process(st.pointee.pink.next()) * gm
            l += mid
            r += mid
            // xe ở nửa tần số lấy mẫu, nội suy tuyến tính (trễ 2 mẫu); chẵn lẻ theo mẫu tuyệt đối
            var cars: SIMD2<Float>
            if st.pointee.parity == 0 {
                var c = CityEngine.renderLanes(&la)
                if two { c += CityEngine.renderLanes(&lb) }
                st.pointee.prevCars = st.pointee.curCars
                st.pointee.curCars = c
                cars = st.pointee.prevCars
            } else {
                cars = 0.5 * (st.pointee.prevCars + st.pointee.curCars)
            }
            st.pointee.parity ^= 1
            l += 2.6 * cars.x
            r += 2.6 * cars.y
            st.pointee.index += 1
            left[i] = LifePeak.limit(l * outputGain)
            right[i] = LifePeak.limit(r * outputGain)
        }
        lanes[0] = la
        lanes[1] = lb
    }
}
