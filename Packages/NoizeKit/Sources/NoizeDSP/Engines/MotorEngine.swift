import Foundation

// MARK: - Helpers dùng chung cho 12 engine của noize-sound-life
//
// 04b mục "LifeShared.swift" đề nghị một file riêng, nhưng thẻ W2-LIFE chỉ cho sửa 12 file engine,
// nên các tiện ích `Life…` (internal) nằm ở đây. Xem docs/CONTRACT-CHANGES.md.

enum LifeConst {
    /// Số mẫu mỗi khối điều khiển (đếm theo chỉ số mẫu tuyệt đối từ lúc tạo, không theo đầu khối render).
    static let controlBlock = 32
    /// −1 dBFS.
    static let peakLimit: Float = 0.891
}

enum LifePeak {
    /// Trần mềm −1 dBFS dùng chung cho mọi engine: tuyến tính dưới 0,7, không bao giờ vượt 0,891.
    @inline(__always) static func limit(_ x: Float) -> Float {
        let y = SoftClip.ceiling(x)
        return min(max(y, -LifeConst.peakLimit), LifeConst.peakLimit)
    }
}

enum LifeMath {
    /// dB → hệ số biên độ.
    @inline(__always) static func db(_ x: Float) -> Float { expf(x * 0.115_129_25) }
    /// Kẹp vào [lo, hi]; giá trị không hữu hạn trả về `lo`.
    @inline(__always) static func clamp(_ x: Float, _ lo: Float, _ hi: Float) -> Float {
        x.isFinite ? min(max(x, lo), hi) : lo
    }
}

/// Bảng tra một chu kỳ (cửa sổ Hann, bao hình âm tiết, xung gừ). Tạo trong init; `at` nội suy tuyến tính, x ∈ [0, 1].
final class LifeTable {
    let values: UnsafeMutablePointer<Float>
    let count: Int

    init(count: Int, _ f: (Float) -> Float) {
        self.count = max(count, 2)
        values = .allocate(capacity: self.count + 1)
        for i in 0...self.count { values[i] = f(Float(i) / Float(self.count)) }
    }

    deinit { values.deallocate() }

    @inline(__always) func at(_ x: Float) -> Float {
        let p = min(max(x, 0), 1) * Float(count)
        let i = min(Int(p), count - 1)
        let fraction = p - Float(i)
        return values[i] + (values[i + 1] - values[i]) * fraction
    }
}

/// Nội suy tuyến tính một giá trị điều khiển giữa hai khối điều khiển: không có bậc thang (zipper).
struct LifeRamp {
    var value: Float = 0
    private var step: Float = 0

    init(_ initial: Float = 0) { value = initial }

    /// Đặt đích đạt được sau `samples` mẫu.
    @inline(__always) mutating func set(_ target: Float, over samples: Int) {
        step = (target - value) / Float(max(samples, 1))
    }

    /// Nhảy thẳng tới giá trị.
    mutating func snap(_ x: Float) { value = x; step = 0 }

    @inline(__always) mutating func next() -> Float {
        value += step
        return value
    }
}

/// Phòng nhỏ 4 đường trễ (FDN-4, ma trận Householder, tắt dần theo tần số): thay `FDNReverb` 8 đường (khoảng 27 ns mỗi mẫu)
/// trong các engine có nhiều reverb. Tự tắt (và xóa đuôi) khi đầu vào im lặng và đuôi vang đã xuống dưới −120 dB, nên âm thưa
/// (đồng hồ, gõ phím, chim, suỵt) gần như không tốn CPU lúc nghỉ. `mix` công suất không đổi như `FDNReverb`;
/// phần ướt được chuẩn hóa để RMS ướt ≈ RMS khô với nhiễu trắng, không phụ thuộc `decayS`.
final class LifeRoom {
    private let buffer: UnsafeMutablePointer<Float>
    private let capacity: Int
    private var len = (0, 0, 0, 0)
    private var off = (0, 0, 0, 0)
    private var idx = (0, 0, 0, 0)
    private var d = (Float(0), Float(0), Float(0), Float(0))
    private var lf = (Float(0), Float(0), Float(0), Float(0))   // thành phần trầm của từng đường (bị cắt trong vòng hồi tiếp)
    private var cutCoefficient: Float = 0
    private var gain: Float = 0
    private var damp: Float = 0
    private var dry: Float = 1
    private var wet: Float = 0
    private var quiet = 0
    private var idle = false
    private let sampleRate: Double
    private static let base: [Double] = [1423, 1789, 2203, 2659]   // mẫu ở 48 kHz (30–55 ms)

    /// `size`, `damping`, `mix` trong 0…1; `decayS` là T60. `size` chỉ áp dụng lúc tạo.
    /// `lowCutHz`: highpass một cực trong vòng hồi tiếp, để đuôi vang không còn lại vài mode trầm trơn tru (nghe như ù kéo dài
    /// và làm máy dò lặp vòng nhầm); đặt dưới dải của nguồn.
    init(sampleRate: Double, size: Float, decayS: Float, damping: Float, mix: Float, lowCutHz: Float = 150) {
        self.sampleRate = max(sampleRate, 1)
        let scale = (0.35 + 0.65 * Double(min(max(size, 0), 1))) * self.sampleRate / 48_000
        var lengths = [Int](repeating: 0, count: 4)
        var total = 0
        for i in 0..<4 {
            lengths[i] = max(Int((LifeRoom.base[i] * scale).rounded()), 8)
            total += lengths[i]
        }
        capacity = total
        buffer = .allocate(capacity: total)
        buffer.initialize(repeating: 0, count: total)
        len = (lengths[0], lengths[1], lengths[2], lengths[3])
        off = (0, lengths[0], lengths[0] + lengths[1], lengths[0] + lengths[1] + lengths[2])
        cutCoefficient = Float(exp(-2 * Double.pi * Double(max(lowCutHz, 1)) / self.sampleRate))
        set(decayS: decayS, damping: damping, mix: mix)
    }

    deinit { buffer.deallocate() }

    /// Đổi T60, tắt dần và mix đang chạy được (không đổi độ dài đường trễ).
    func set(decayS: Float, damping: Float, mix: Float) {
        let t60 = Double(max(decayS, 0.05))
        let meanLength = Double(len.0 + len.1 + len.2 + len.3) / 4
        let g = pow(10, -3 * meanLength / (t60 * sampleRate))
        gain = Float(g)
        let cutoff = min(1500 * pow(12, 1 - Double(min(max(damping, 0), 1))), 0.49 * sampleRate)
        damp = Float(exp(-2 * Double.pi * cutoff / sampleRate))
        let m = Double(min(max(mix, 0), 1))
        dry = Float(cos(m * Double.pi / 2))
        wet = Float(sin(m * Double.pi / 2) * (1 - g * g).squareRoot() * 0.707_106_8)
    }

    @inline(__always)
    func process(_ left: Float, _ right: Float) -> (Float, Float) {
        let input = 0.5 * (left + right)
        if abs(input) > 1e-7 {
            quiet = 0
            idle = false
        } else if idle {
            return (left * dry, right * dry)
        } else {
            quiet += 1
            // Đuôi vang đã xuống dưới −120 dB: xóa hẳn để không còn dư âm trầm trơn tru kéo dài (không nghe được,
            // nhưng làm máy dò lặp vòng và bộ lọc coi như "tín hiệu").
            if quiet >= 512, quiet & 63 == 0, d.0 * d.0 + d.1 * d.1 + d.2 * d.2 + d.3 * d.3 < 1e-12 {
                clear()
                return (left * dry, right * dry)
            }
        }
        let y0 = buffer[off.0 + idx.0], y1 = buffer[off.1 + idx.1]
        let y2 = buffer[off.2 + idx.2], y3 = buffer[off.3 + idx.3]
        let a = damp, b = 1 - damp
        d.0 = b * y0 + a * d.0 + 1e-20
        d.1 = b * y1 + a * d.1 + 1e-20
        d.2 = b * y2 + a * d.2 + 1e-20
        d.3 = b * y3 + a * d.3 + 1e-20
        let c = cutCoefficient, cb = 1 - cutCoefficient
        lf.0 = cb * d.0 + c * lf.0 + 1e-20
        lf.1 = cb * d.1 + c * lf.1 + 1e-20
        lf.2 = cb * d.2 + c * lf.2 + 1e-20
        lf.3 = cb * d.3 + c * lf.3 + 1e-20
        let e0 = d.0 - lf.0, e1 = d.1 - lf.1, e2 = d.2 - lf.2, e3 = d.3 - lf.3
        let s = 0.5 * (e0 + e1 + e2 + e3)
        buffer[off.0 + idx.0] = (e0 - s) * gain + input
        buffer[off.1 + idx.1] = (e1 - s) * gain - input
        buffer[off.2 + idx.2] = (e2 - s) * gain + input
        buffer[off.3 + idx.3] = (e3 - s) * gain - input
        idx.0 += 1; if idx.0 >= len.0 { idx.0 = 0 }
        idx.1 += 1; if idx.1 >= len.1 { idx.1 = 0 }
        idx.2 += 1; if idx.2 >= len.2 { idx.2 = 0 }
        idx.3 += 1; if idx.3 >= len.3 { idx.3 = 0 }
        return (left * dry + (e0 - e2) * wet, right * dry + (e1 - e3) * wet)
    }

    /// `process(_:_:)` cho cả khối, ghi đè tại chỗ. Cùng phép tính, cùng thứ tự (khớp từng bit), nhưng trạng thái nằm
    /// trong biến cục bộ suốt vòng lặp thay vì nạp lại qua class mỗi mẫu.
    func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        let buf = buffer
        let p0 = buf + off.0, p1 = buf + off.1, p2 = buf + off.2, p3 = buf + off.3
        let n0 = len.0, n1 = len.1, n2 = len.2, n3 = len.3
        var i0 = idx.0, i1 = idx.1, i2 = idx.2, i3 = idx.3
        var d0 = d.0, d1 = d.1, d2 = d.2, d3 = d.3
        var l0 = lf.0, l1 = lf.1, l2 = lf.2, l3 = lf.3
        var quiet = self.quiet, idle = self.idle
        let a = damp, b = 1 - damp
        let c = cutCoefficient, cb = 1 - cutCoefficient
        let gain = self.gain, dry = self.dry, wet = self.wet
        for frame in 0..<frameCount {
            let left0 = left[frame], right0 = right[frame]
            let input = 0.5 * (left0 + right0)
            if abs(input) > 1e-7 {
                quiet = 0
                idle = false
            } else if idle {
                left[frame] = left0 * dry
                right[frame] = right0 * dry
                continue
            } else {
                quiet += 1
                if quiet >= 512, quiet & 63 == 0, d0 * d0 + d1 * d1 + d2 * d2 + d3 * d3 < 1e-12 {
                    buf.update(repeating: 0, count: capacity)
                    i0 = 0; i1 = 0; i2 = 0; i3 = 0
                    d0 = 0; d1 = 0; d2 = 0; d3 = 0
                    l0 = 0; l1 = 0; l2 = 0; l3 = 0
                    idle = true
                    left[frame] = left0 * dry
                    right[frame] = right0 * dry
                    continue
                }
            }
            let y0 = p0[i0], y1 = p1[i1]
            let y2 = p2[i2], y3 = p3[i3]
            d0 = b * y0 + a * d0 + 1e-20
            d1 = b * y1 + a * d1 + 1e-20
            d2 = b * y2 + a * d2 + 1e-20
            d3 = b * y3 + a * d3 + 1e-20
            l0 = cb * d0 + c * l0 + 1e-20
            l1 = cb * d1 + c * l1 + 1e-20
            l2 = cb * d2 + c * l2 + 1e-20
            l3 = cb * d3 + c * l3 + 1e-20
            let e0 = d0 - l0, e1 = d1 - l1, e2 = d2 - l2, e3 = d3 - l3
            let sum = 0.5 * (e0 + e1 + e2 + e3)
            p0[i0] = (e0 - sum) * gain + input
            p1[i1] = (e1 - sum) * gain - input
            p2[i2] = (e2 - sum) * gain + input
            p3[i3] = (e3 - sum) * gain - input
            i0 += 1; if i0 >= n0 { i0 = 0 }
            i1 += 1; if i1 >= n1 { i1 = 0 }
            i2 += 1; if i2 >= n2 { i2 = 0 }
            i3 += 1; if i3 >= n3 { i3 = 0 }
            left[frame] = left0 * dry + (e0 - e2) * wet
            right[frame] = right0 * dry + (e1 - e3) * wet
        }
        idx = (i0, i1, i2, i3)
        d = (d0, d1, d2, d3)
        lf = (l0, l1, l2, l3)
        self.quiet = quiet
        self.idle = idle
    }

    /// Xóa đuôi vang (cho `SoundGenerator.reset()`).
    func reset() {
        clear()
        idle = false
        quiet = 0
    }

    private func clear() {
        buffer.update(repeating: 0, count: capacity)
        idx = (0, 0, 0, 0)
        d = (0, 0, 0, 0)
        lf = (0, 0, 0, 0)
        idle = true
    }
}

// MARK: - MotorEngine

/// Engine "motor": quạt, máy lạnh, tủ lạnh, máy hút bụi, máy sấy, máy giặt, khoang máy bay, xe đêm, phi thuyền.
/// Nhiễu màu qua lọc + ù họa âm + nét riêng của từng loại máy (docs/04b mục 6).
/// Mọi điều biến chậm tính ở khối điều khiển 32 mẫu rồi nội suy tuyến tính theo mẫu; ù họa âm dùng bộ quay (rotor)
/// thay cho `SineOsc` để rẻ hơn (không đa thức sin mỗi mẫu).
public final class MotorEngine: SoundGenerator {
    private static let variantNames = ["fan", "ceiling_fan", "ac", "fridge", "vacuum", "hair_dryer",
                                       "washer", "airplane", "car", "spaceship"]

    /// Hằng số của một variant (bảng mục 6.5).
    private struct Spec {
        var wPink: Float = 0, wBrown: Float = 0, wWhite: Float = 0
        var hp: Float = 100
        var lpBase: Float = 3000, lpSpeed: Float = 0
        var levelBase: Float = 0.6, levelSpeed: Float = 0
        var rho: Float = 0.6
        var humBase: Float = 1, humSpeed: Float = 0
        var humDb: Float = -24, humDbSlope: Float = 0
        var wobble: Float = 0, wobbleMin: Float = 2, wobbleMax: Float = 6
        var rumble: Float = 0, rumbleLp: Float = 150
        var outputGain: Float = 1
        var harmonics: [Float] = [1]
        var detune: Float = 0                       // spaceship: δ_k = ± detune · k
    }

    private struct State {
        var rng: Rng
        var ctl = 0
        var tick = 0
        var pinkL: PinkNoise, pinkR: PinkNoise
        var brownL: BrownNoise, brownR: BrownNoise
        var whiteL: WhiteNoise, whiteR: WhiteNoise
        var rumble: BrownNoise
        var hpL = Biquad(), hpR = Biquad(), lpL = Biquad(), lpR = Biquad()
        var rl = Biquad()
        var xbp = Biquad()
        var speed: Smoother, hum: Smoother
        var tireMod: Smoother, lpMod: Smoother
        var walkA: RandomWalk, walkB: RandomWalk
        var gMain = LifeRamp(), gHum = LifeRamp(), gRumble = LifeRamp(), gExtra = LifeRamp()
        var gPan = LifeRamp()
        var extraOn = false
        var bump = ExpDecay()
        var bumpC: Float = 1, bumpS: Float = 0, bumpCr: Float = 1, bumpSr: Float = 0
        var bumpBoost: Float = 1
        // pha chạy ở tốc độ điều khiển
        var amPhase: Float = 0, fmPhase: Float = 0, vPhase: Float = 0, rotPhase: Float = 0, gasPhase: Float = 0
        var gasRate: Float = 10
        // sự kiện
        var timer: Float = 0            // đếm ngược sự kiện chính (giây)
        var timer2: Float = 0           // đếm ngược sự kiện phụ (xóc xe)
        var phase = 0                   // máy trạng thái ngắn (gas, mặt đường, lồng giặt)
        var phaseT: Float = 0
        var phaseLen: Float = 0
        var washRun: Float = 1
        var roadTire: Float = 0, roadLp: Float = 1
        var events = 0
    }

    private let sr: Float
    private let sampleRate: Double
    private let seed: UInt64
    private let variant: Int
    private let spec: Spec
    private let targets: UnsafeMutablePointer<Float>      // 0 speed, 1 humHz
    private let harmonicNumber: UnsafeMutablePointer<Float>
    private let harmonicAmp: UnsafeMutablePointer<Float>
    private let harmonicDetune: UnsafeMutablePointer<Float>
    private let rotC: UnsafeMutablePointer<Float>         // bộ quay: trạng thái
    private let rotS: UnsafeMutablePointer<Float>
    private let rotCr: UnsafeMutablePointer<Float>        // bước quay
    private let rotSr: UnsafeMutablePointer<Float>
    private let rotA: UnsafeMutablePointer<Float>         // biên độ từng họa âm (0 khi vượt 0,45·sr)
    private let harmonicCount: Int
    private let rhoCross: Float
    private let s: UnsafeMutablePointer<State>

    /// Số sự kiện đã xảy ra: gas tủ lạnh, đổi mặt đường và xóc xe, lần dừng của lồng giặt.
    var debugEventCount: Int { s.pointee.events }

    public init(config: GeneratorConfig) {
        sampleRate = config.sampleRate
        sr = Float(config.sampleRate)
        seed = config.seed
        let index = MotorEngine.variantNames.firstIndex(of: config.variant) ?? 0
        variant = index
        let sp = MotorEngine.makeSpec(index)
        spec = sp
        rhoCross = (1 - sp.rho * sp.rho).squareRoot()
        targets = .allocate(capacity: 2)
        targets[0] = LifeMath.clamp(config.value("speed", 0.5), 0, 1)
        targets[1] = LifeMath.clamp(config.value("humHz", 50), 30, 400)
        let amps = sp.harmonics.enumerated().filter { $0.element > 0 }
        let count = amps.count
        harmonicCount = count
        let cap = max(count, 1)
        harmonicNumber = .allocate(capacity: cap)
        harmonicAmp = .allocate(capacity: cap)
        harmonicDetune = .allocate(capacity: cap)
        rotC = .allocate(capacity: cap)
        rotS = .allocate(capacity: cap)
        rotCr = .allocate(capacity: cap)
        rotSr = .allocate(capacity: cap)
        rotA = .allocate(capacity: cap)
        for (j, item) in amps.enumerated() {
            let k = Float(item.offset + 1)
            harmonicNumber[j] = k
            harmonicAmp[j] = 0.141 * item.element
            harmonicDetune[j] = sp.detune * k * (Int(k) % 2 == 1 ? 1 : -1)
        }
        s = .allocate(capacity: 1)
        s.initialize(to: MotorEngine.makeState(seed: seed, sampleRate: sampleRate, variant: index, spec: sp, targets: targets))
        MotorEngine.makeRotors(rotC, rotS, rotCr, rotSr, rotA, count: count, seed: seed)
    }

    deinit {
        s.deinitialize(count: 1)
        s.deallocate()
        for p in [targets, harmonicNumber, harmonicAmp, harmonicDetune, rotC, rotS, rotCr, rotSr, rotA] { p.deallocate() }
    }

    public func setParameter(_ key: String, value: Float) {
        guard value.isFinite else { return }
        switch key {
        case "speed": targets[0] = LifeMath.clamp(value, 0, 1)
        case "humHz": targets[1] = LifeMath.clamp(value, 30, 400)
        default: break
        }
    }

    public func reset() {
        s.pointee = MotorEngine.makeState(seed: seed, sampleRate: sampleRate, variant: variant, spec: spec, targets: targets)
        MotorEngine.makeRotors(rotC, rotS, rotCr, rotSr, rotA, count: harmonicCount, seed: seed)
    }

    func debugSmoothed(_ key: String) -> Float {
        switch key {
        case "speed": return s.pointee.speed.current
        case "humHz": return s.pointee.hum.current
        default: return 0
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

    // MARK: Construction

    private static func makeSpec(_ v: Int) -> Spec {
        var p = Spec()
        switch v {
        case 0:   // fan
            p.wPink = 1; p.hp = 180; p.lpBase = 3500; p.lpSpeed = 4000
            p.levelBase = 0.55; p.levelSpeed = 0.9; p.rho = 0.6
            p.humBase = 0.9; p.humSpeed = 0.2; p.harmonics = [1, 0.5, 0.25, 0.12]; p.humDb = -24
            p.wobble = 0.003; p.wobbleMin = 2; p.wobbleMax = 6
            p.outputGain = 1.64
        case 1:   // ceiling_fan
            p.wPink = 1; p.hp = 120; p.lpBase = 2200; p.lpSpeed = 1300
            p.levelBase = 0.7; p.levelSpeed = 0.6; p.rho = 0.5
            p.harmonics = [1, 0.3]; p.humDb = -30
            p.outputGain = 2.14
        case 2:   // ac
            p.wPink = 1; p.hp = 150; p.lpBase = 2500; p.lpSpeed = 2000
            p.levelBase = 0.6; p.levelSpeed = 0.6; p.rho = 0.7
            p.harmonics = [1, 0.7]; p.humDb = -28
            p.outputGain = 1.99
        case 3:   // fridge
            p.wPink = 0.5; p.wBrown = 0.5; p.hp = 60; p.lpBase = 1500
            p.levelBase = 0.35; p.rho = 0.8
            p.harmonics = [1, 0.8, 0.4, 0.2]; p.humDb = -9.2; p.humDbSlope = 4
            p.outputGain = 1.8
        case 4:   // vacuum
            p.wWhite = 1; p.hp = 300; p.lpBase = 6000; p.lpSpeed = 3000
            p.levelBase = 0.7; p.levelSpeed = 0.4; p.rho = 0.6
            p.humBase = 0.85; p.humSpeed = 0.3; p.harmonics = [0.2, 0.15, 0, 0, 0.6, 0.8, 0.5, 0.3]; p.humDb = -14
            p.wobble = 0.005; p.wobbleMin = 1; p.wobbleMax = 4
            p.outputGain = 1.63
        case 5:   // hair_dryer
            p.wWhite = 0.6; p.wPink = 0.4; p.hp = 400; p.lpBase = 5000; p.lpSpeed = 3000
            p.levelBase = 0.7; p.levelSpeed = 0.4; p.rho = 0.5
            p.humBase = 0.9; p.humSpeed = 0.2; p.harmonics = [0.3, 0.2, 0, 1, 0, 0, 0, 0.4]; p.humDb = -16
            p.outputGain = 2.36
        case 6:   // washer
            p.wPink = 1; p.hp = 200; p.lpBase = 1200; p.levelBase = 0.8; p.rho = 0.5
            p.rumble = 0.15; p.rumbleLp = 150
            p.harmonics = [1, 0.5, 0.25]; p.humDb = -26
            p.outputGain = 3.42
        case 7:   // airplane
            p.wPink = 1; p.hp = 300; p.lpBase = 3000; p.levelBase = 0.8; p.levelSpeed = 0.3; p.rho = 0.7
            p.rumble = 0.3; p.rumbleLp = 150
            p.humBase = 0.95; p.humSpeed = 0.1; p.harmonics = [1, 0.6, 0.4, 0.3, 0.2, 0.1]; p.humDb = -20
            p.wobble = 0.002; p.wobbleMin = 5; p.wobbleMax = 12
            p.outputGain = 1.76
        case 8:   // car
            p.wPink = 1; p.hp = 200; p.lpBase = 1500; p.levelBase = 0.6; p.levelSpeed = 0.6; p.rho = 0.6
            p.rumble = 0.12; p.rumbleLp = 120
            p.humBase = 0.8; p.humSpeed = 0.4; p.harmonics = [1, 0.7, 0.4, 0.2]; p.humDb = -17
            p.wobble = 0.01; p.wobbleMin = 3; p.wobbleMax = 10
            p.outputGain = 2.04
        default:  // spaceship
            p.wBrown = 1; p.hp = 20; p.lpBase = 2500; p.levelBase = 0.6; p.rho = 0.55
            p.humBase = 0.95; p.humSpeed = 0.1; p.harmonics = [1, 0.5, 0.35, 0.25, 0.15, 0.1]; p.humDb = -6
            p.detune = 0.0015
            p.outputGain = 1.35
        }
        return p
    }

    private static func makeState(seed: UInt64, sampleRate: Double, variant: Int, spec: Spec,
                                  targets: UnsafeMutablePointer<Float>) -> State {
        var rng = Rng(seed: Rng.derive(seed, 0))
        let controlRate = sampleRate / Double(LifeConst.controlBlock)
        var st = State(
            rng: rng,
            pinkL: PinkNoise(seed: Rng.derive(seed, 1)), pinkR: PinkNoise(seed: Rng.derive(seed, 2)),
            brownL: BrownNoise(seed: Rng.derive(seed, 3), sampleRate: sampleRate),
            brownR: BrownNoise(seed: Rng.derive(seed, 4), sampleRate: sampleRate),
            whiteL: WhiteNoise(seed: Rng.derive(seed, 5)), whiteR: WhiteNoise(seed: Rng.derive(seed, 6)),
            rumble: BrownNoise(seed: Rng.derive(seed, 7), sampleRate: sampleRate),
            speed: Smoother(timeMs: 400, sampleRate: controlRate, initial: targets[0]),
            hum: Smoother(timeMs: 300, sampleRate: controlRate, initial: targets[1]),
            tireMod: Smoother(timeMs: 700, sampleRate: controlRate, initial: 0),
            lpMod: Smoother(timeMs: 700, sampleRate: controlRate, initial: 1),
            walkA: RandomWalk(seed: Rng.derive(seed, 11), sampleRate: controlRate,
                              minPeriodS: variant == 9 ? 8 : spec.wobbleMin, maxPeriodS: variant == 9 ? 20 : spec.wobbleMax),
            walkB: RandomWalk(seed: Rng.derive(seed, 12), sampleRate: controlRate,
                              minPeriodS: variant == 2 ? 5 : 8, maxPeriodS: variant == 2 ? 15 : 20)
        )
        st.hpL.setHighpass(spec.hp, q: 0.707, sampleRate: sampleRate)
        st.hpR.setHighpass(spec.hp, q: 0.707, sampleRate: sampleRate)
        if spec.rumble > 0 { st.rl.setLowpass(spec.rumbleLp, q: 0.707, sampleRate: sampleRate) }
        // xóc xe: sine 35 Hz
        let wb = 2 * Double.pi * 35 / sampleRate
        st.bumpCr = Float(cos(wb)); st.bumpSr = Float(sin(wb))
        st.amPhase = rng.uniform()
        st.vPhase = rng.uniform()
        st.rotPhase = rng.uniform()
        switch variant {
        case 3: st.timer = rng.range(5, 40)         // gas đầu tiên
        case 6: st.timer = rng.range(3, 12)         // lần dừng đầu của lồng giặt
        case 8:
            st.timer = rng.range(8, 30)             // đổi mặt đường đầu
            st.timer2 = rng.range(5, 40)            // xóc đầu
        default: break
        }
        st.rng = rng
        return st
    }

    private static func makeRotors(_ c: UnsafeMutablePointer<Float>, _ s: UnsafeMutablePointer<Float>,
                                   _ cr: UnsafeMutablePointer<Float>, _ sr: UnsafeMutablePointer<Float>,
                                   _ a: UnsafeMutablePointer<Float>, count: Int, seed: UInt64) {
        var rng = Rng(seed: Rng.derive(seed, 20))
        for j in 0..<max(count, 0) {
            let phase = 2 * Float.pi * rng.uniform()      // pha khởi đầu ngẫu nhiên: không có quá độ gắt lúc bật
            c[j] = cosf(phase)
            s[j] = sinf(phase)
            cr[j] = 1
            sr[j] = 0
            a[j] = 0
        }
    }

    // MARK: Control block (mỗi 32 mẫu)

    private func control() {
        let st = s
        let dt = Float(LifeConst.controlBlock) / sr
        let sp = st.pointee.speed.next(targets[0])
        let hz = st.pointee.hum.next(targets[1])
        let wA = st.pointee.walkA.next()
        let wB = st.pointee.walkB.next()
        let tick = st.pointee.tick
        st.pointee.tick = tick &+ 1
        var level = spec.levelBase + spec.levelSpeed * sp
        var lp = spec.lpBase + spec.lpSpeed * sp
        var humLevel: Float = 1
        var rumbleLevel: Float = 1
        var extraLevel: Float = 0
        var pan: Float = 0
        var wobble = spec.wobble * (2 * wA - 1)
        var extraCenter: Float = 900
        var extraQ: Float = 1

        switch variant {
        case 0:   // fan: nhịp cánh quạt
            let rate = 12 + 14 * sp
            st.pointee.amPhase += rate * dt
            st.pointee.amPhase -= st.pointee.amPhase.rounded(.down)
            level *= 1 + 0.06 * sinf(2 * Float.pi * st.pointee.amPhase)
        case 1:   // ceiling_fan: "vù… vù…" theo cánh, đổi hướng nhẹ theo vòng quay
            let b = (2 + 1.5 * sp) * (1 + 0.02 * (2 * wA - 1))
            st.pointee.vPhase += b * dt
            st.pointee.vPhase -= st.pointee.vPhase.rounded(.down)
            st.pointee.rotPhase += b / 3 * dt
            st.pointee.rotPhase -= st.pointee.rotPhase.rounded(.down)
            let v = 0.825 - 0.175 * cosf(2 * Float.pi * st.pointee.vPhase)
            level *= v
            extraLevel = 0.3 * v
            extraCenter = 600 + 300 * v
            extraQ = 1
            pan = 0.15 * sinf(2 * Float.pi * st.pointee.rotPhase)
        case 2:   // ac: luồng gió lên xuống chậm
            level *= LifeMath.db((2 * wB - 1) * 1.5)
        case 3:   // fridge: AM nhẹ của ù, gas sủi thỉnh thoảng
            st.pointee.fmPhase += 0.3 * dt
            st.pointee.fmPhase -= st.pointee.fmPhase.rounded(.down)
            humLevel *= 1 + 0.005 * sinf(2 * Float.pi * st.pointee.fmPhase)
            st.pointee.timer -= dt
            if st.pointee.phase == 0 {
                if st.pointee.timer <= 0 {
                    st.pointee.phase = 1
                    st.pointee.phaseT = 0
                    st.pointee.phaseLen = st.pointee.rng.range(1, 2)
                    st.pointee.gasRate = st.pointee.rng.range(8, 15)
                    st.pointee.events += 1
                }
            } else {
                st.pointee.phaseT += dt
                st.pointee.gasPhase += st.pointee.gasRate * dt
                st.pointee.gasPhase -= st.pointee.gasPhase.rounded(.down)
                let up = min(st.pointee.phaseT / 0.3, 1)
                let down = min(max((st.pointee.phaseLen - st.pointee.phaseT) / 0.3, 0), 1)
                let am = 0.6 + 0.4 * sinf(2 * Float.pi * st.pointee.gasPhase)
                extraLevel = 0.2 * min(up, down) * am
                extraCenter = 900
                extraQ = 1.5
                if st.pointee.phaseT >= st.pointee.phaseLen {
                    st.pointee.phase = 0
                    st.pointee.timer = st.pointee.rng.range(30, 90)
                }
            }
        case 4, 7:   // vacuum không thêm gì; airplane: mức trôi ±1 dB
            if variant == 7 { level *= LifeMath.db((2 * wB - 1) * 1.0) }
        case 5:   // hair_dryer: AM 30 Hz sâu 0,04
            st.pointee.amPhase += 30 * dt
            st.pointee.amPhase -= st.pointee.amPhase.rounded(.down)
            let am = 1 + 0.04 * sinf(2 * Float.pi * st.pointee.amPhase)
            level *= am
            humLevel *= am
        case 6:   // washer: sóng sánh, dừng và đảo chiều
            washerStep(dt: dt)
            let w = 0.5 + 0.5 * sp
            st.pointee.fmPhase += w * dt
            st.pointee.fmPhase -= st.pointee.fmPhase.rounded(.down)
            let q = 0.5 - 0.5 * cosf(2 * Float.pi * st.pointee.fmPhase)
            let g = 0.25 + 0.75 * q * q
            let run = st.pointee.washRun
            let gEff = run * g + (1 - run) * 0.1
            level *= gEff
            extraLevel = 0.5 * gEff
            extraCenter = 400 + 500 * gEff
            extraQ = 1.2
            rumbleLevel *= 0.15 + 0.85 * run
            humLevel *= 0.4 + 0.6 * run
        case 8:   // car: nhấp ga, đổi mặt đường, xóc
            carStep(dt: dt)
            level *= LifeMath.db(st.pointee.tireMod.next(st.pointee.roadTire)) * st.pointee.bumpBoost
            lp *= st.pointee.lpMod.next(st.pointee.roadLp)
            st.pointee.bumpBoost = 1 + (st.pointee.bumpBoost - 1) * expf(-dt / 0.06)   // tắt trong ~150 ms
        default:  // spaceship: nhánh bandpass quét chậm, mức thở ±1,5 dB, bộ lọc trôi 0,05 Hz (đợt 5: bớt tĩnh, bớt mono)
            extraLevel = 0.25
            extraCenter = 300 + 900 * wA
            extraQ = 2
            wobble = 0
            st.pointee.amPhase += 0.05 * dt
            st.pointee.amPhase -= st.pointee.amPhase.rounded(.down)
            level *= LifeMath.db((2 * wB - 1) * 1.5)
            lp *= 1 + 0.2 * sinf(2 * Float.pi * st.pointee.amPhase)
        }

        // Tần số ù: cập nhật bước quay mỗi 4 khối (128 mẫu); chuỗi họa âm tính bằng đệ quy Chebyshev.
        if tick & 3 == 0 {
            updateHum(fundamental: hz * (spec.humBase + spec.humSpeed * sp) * (1 + wobble))
        }
        let humDb = spec.humDb + spec.humDbSlope * sp
        let humScale = LifeMath.db(humDb) * humLevel

        // Bộ lọc chính: so le L và R, mỗi 8 khối (256 mẫu) một lần cho mỗi kênh.
        if tick & 7 == 0 { st.pointee.lpL.setLowpass(lp, q: 0.707, sampleRate: sampleRate) }
        if tick & 7 == 4 { st.pointee.lpR.setLowpass(lp, q: 0.707, sampleRate: sampleRate) }
        let on = extraLevel > 0 || st.pointee.gExtra.value > 1e-5
        st.pointee.extraOn = on
        if on && tick & 1 == 0 { st.pointee.xbp.setBandpass(extraCenter, q: extraQ, sampleRate: sampleRate) }
        let n = LifeConst.controlBlock
        st.pointee.gMain.set(level, over: n)
        st.pointee.gHum.set(humScale, over: n)
        st.pointee.gRumble.set(spec.rumble * rumbleLevel, over: n)
        st.pointee.gExtra.set(extraLevel, over: n)
        st.pointee.gPan.set(pan, over: n)
    }

    /// Đặt bước quay của từng họa âm. Họa âm k có tần số k·f·(1 + δ_k); họa âm vượt 0,45·sr bị tắt.
    private func updateHum(fundamental f: Float) {
        let limit = 0.45 * sr
        let w = 2 * Float.pi * f / sr
        if spec.detune == 0 {
            // cos(kw), sin(kw) bằng đệ quy: x_k = 2·cos(w)·x_{k−1} − x_{k−2}
            let c1 = cosf(w), s1 = sinf(w)
            var cPrev: Float = 1, sPrev: Float = 0
            var cCur = c1, sCur = s1
            var next = 1
            for j in 0..<harmonicCount {
                let k = Int(harmonicNumber[j])
                while next < k {
                    let cNew = 2 * c1 * cCur - cPrev, sNew = 2 * c1 * sCur - sPrev
                    cPrev = cCur; sPrev = sCur; cCur = cNew; sCur = sNew
                    next += 1
                }
                rotCr[j] = cCur
                rotSr[j] = sCur
                rotA[j] = Float(k) * f < limit ? harmonicAmp[j] : 0
            }
        } else {
            for j in 0..<harmonicCount {
                let fk = harmonicNumber[j] * f * (1 + harmonicDetune[j])
                let wk = 2 * Float.pi * fk / sr
                rotCr[j] = cosf(wk)
                rotSr[j] = sinf(wk)
                rotA[j] = fk < limit ? harmonicAmp[j] : 0
            }
        }
    }

    private func washerStep(dt: Float) {
        let st = s
        st.pointee.timer -= dt
        switch st.pointee.phase {
        case 0:
            if st.pointee.timer <= 0 {
                st.pointee.phase = 1          // dừng: g về 0,1 trong 400 ms
                st.pointee.phaseT = 0
                st.pointee.events += 1
            }
            st.pointee.washRun = 1
        case 1:
            st.pointee.phaseT += dt
            st.pointee.washRun = max(0, 1 - st.pointee.phaseT / 0.4)
            if st.pointee.phaseT >= 0.4 {
                st.pointee.phase = 2
                st.pointee.phaseT = 0
                st.pointee.phaseLen = st.pointee.rng.range(1, 2)
            }
        case 2:
            st.pointee.washRun = 0
            st.pointee.phaseT += dt
            if st.pointee.phaseT >= st.pointee.phaseLen {
                st.pointee.phase = 3
                st.pointee.phaseT = 0
                st.pointee.fmPhase = st.pointee.rng.uniform()   // đảo chiều: pha sóng sánh đặt lại ngẫu nhiên
            }
        default:
            st.pointee.phaseT += dt
            st.pointee.washRun = min(st.pointee.phaseT / 0.6, 1)
            if st.pointee.phaseT >= 0.6 {
                st.pointee.phase = 0
                st.pointee.timer = st.pointee.rng.range(8, 15)
            }
        }
    }

    private func carStep(dt: Float) {
        let st = s
        st.pointee.timer -= dt
        st.pointee.timer2 -= dt
        if st.pointee.phase == 0 {
            if st.pointee.timer <= 0 {
                st.pointee.phase = 1          // đổi mặt đường 5–15 giây
                st.pointee.phaseT = 0
                st.pointee.phaseLen = st.pointee.rng.range(5, 15)
                st.pointee.roadTire = st.pointee.rng.range(-3, 3)
                st.pointee.roadLp = 1 + st.pointee.rng.range(-0.25, 0.25)
                st.pointee.events += 1
            }
        } else {
            st.pointee.phaseT += dt
            if st.pointee.phaseT >= st.pointee.phaseLen {
                st.pointee.phase = 0
                st.pointee.roadTire = 0
                st.pointee.roadLp = 1
                st.pointee.timer = st.pointee.rng.range(20, 60)
            }
        }
        if st.pointee.timer2 <= 0 {
            st.pointee.timer2 = st.pointee.rng.exponential(mean: 40) + 8
            st.pointee.bump.trigger(attackMs: 5, decayS: 0.12, peak: 1, sampleRate: sampleRate)
            st.pointee.bumpBoost = 1.26     // +2 dB trong ~150 ms
            st.pointee.events += 1
        }
    }

    // MARK: Per-sample

    private func process(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        let st = s
        let wP = spec.wPink, wB = spec.wBrown, wW = spec.wWhite
        let rho = spec.rho, rhoX = rhoCross
        let gain = spec.outputGain
        let hasRumble = spec.rumble > 0
        let hasBump = variant == 8
        let extraOn = st.pointee.extraOn
        let hn = harmonicCount
        for i in 0..<n {
            let gm = st.pointee.gMain.next()
            let gh = st.pointee.gHum.next()
            let gp = st.pointee.gPan.next()
            var nl: Float = 0, nr: Float = 0
            if wP != 0 { nl += wP * st.pointee.pinkL.next(); nr += wP * st.pointee.pinkR.next() }
            if wB != 0 { nl += wB * st.pointee.brownL.next(); nr += wB * st.pointee.brownR.next() }
            if wW != 0 { nl += wW * st.pointee.whiteL.next(); nr += wW * st.pointee.whiteR.next() }
            let mr = rho * nl + rhoX * nr
            var l = st.pointee.lpL.process(st.pointee.hpL.process(nl)) * gm
            var r = st.pointee.lpR.process(st.pointee.hpR.process(mr)) * gm
            var common: Float = 0                       // phần mono: ù, gầm, nhánh quét
            if hasRumble {
                common += st.pointee.rl.process(st.pointee.rumble.next()) * st.pointee.gRumble.next()
            }
            if extraOn {
                common += st.pointee.xbp.process(nl) * st.pointee.gExtra.next()
            }
            var h: Float = 0
            for j in 0..<hn {
                let c = rotC[j], sn = rotS[j]
                rotC[j] = c * rotCr[j] - sn * rotSr[j]
                rotS[j] = c * rotSr[j] + sn * rotCr[j]
                h += sn * rotA[j]
            }
            common += h * gh
            if hasBump {
                let c = st.pointee.bumpC, sn = st.pointee.bumpS
                st.pointee.bumpC = c * st.pointee.bumpCr - sn * st.pointee.bumpSr
                st.pointee.bumpS = c * st.pointee.bumpSr + sn * st.pointee.bumpCr
                common += sn * st.pointee.bump.next() * 0.12
            }
            l = (l + common) * gain * (1 - gp)
            r = (r + common) * gain * (1 + gp)
            left[i] = LifePeak.limit(l)
            right[i] = LifePeak.limit(r)
        }
        // Chuẩn hóa lại bộ quay mỗi khối (Newton: k = 1,5 − 0,5·|z|²).
        for j in 0..<hn {
            let c = rotC[j], sn = rotS[j]
            let k = 1.5 - 0.5 * (c * c + sn * sn)
            rotC[j] = c * k
            rotS[j] = sn * k
        }
        let c = st.pointee.bumpC, sn = st.pointee.bumpS
        let k = 1.5 - 0.5 * (c * c + sn * sn)
        st.pointee.bumpC = c * k
        st.pointee.bumpS = sn * k
    }
}
