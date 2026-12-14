import Foundation
import simd

/// Tiện ích nội bộ dùng chung cho các engine do noize-sound-algo nâng độ thật (after_rain, mưa mái tôn,
/// mưa cửa kính, dưới nước, bể cá, tiếng người, ếch, ve, cú, phố, tàu). Không phải API công khai.
/// Đợt 6 đã gỡ FountainEngine và LakeEngine; mọi thành phần ở đây vẫn có engine khác dùng.
enum AlgoKit {
    /// Mẫu mỗi nhịp điều khiển, đếm theo chỉ số mẫu tuyệt đối từ lúc tạo.
    static let control = 32

    @inline(__always) static func db(_ x: Float) -> Float { expf(x * 0.115_129_25) }

    @inline(__always) static func clamp(_ x: Float, _ lo: Float, _ hi: Float) -> Float {
        x.isFinite ? min(max(x, lo), hi) : lo
    }

    /// Smoother chạy ở nhịp điều khiển (gọi `next` mỗi 32 mẫu).
    static func controlSmoother(timeMs: Float, sampleRate: Double, initial: Float) -> Smoother {
        Smoother(timeMs: timeMs, sampleRate: sampleRate / Double(control), initial: initial)
    }

    /// Đồng hồ sự kiện đếm ngược theo mẫu: Poisson (`jitter < 0`) hoặc gần đều (khoảng = trung bình × U(1 − jitter, 1 + jitter)).
    /// Thời điểm sự kiện là mẫu tuyệt đối nên đầu ra không phụ thuộc cách chia khối. Đổi tốc độ thì co giãn phần còn chờ.
    struct Clock {
        private(set) var countdown: Double
        private var rate: Double
        private var rng: Rng
        private let fs: Double
        let jitter: Double

        init(seed: UInt64, sampleRate: Double, rate: Double, jitter: Double = -1, phase: Double? = nil) {
            rng = Rng(seed: seed)
            fs = max(sampleRate, 1)
            self.rate = max(rate, 0)
            self.jitter = jitter
            countdown = .infinity
            if self.rate > 0 {
                if let p = phase {
                    countdown = p * fs / self.rate
                } else {
                    countdown = drawInterval()
                }
            }
        }

        /// Số mẫu tới sự kiện kế (0 = ngay mẫu này).
        @inline(__always) var until: Int { countdown >= 1e12 ? Int(1 << 40) : max(0, Int(countdown)) }
        @inline(__always) var due: Bool { countdown < 1 }
        @inline(__always) mutating func advance(_ n: Int) { countdown -= Double(n) }

        /// Số sự kiện rơi vào `n` mẫu tới, rồi tiến `n` mẫu. Gọi ở mỗi nhịp điều khiển: sự kiện bắt đầu ở đầu nhịp
        /// (lệch tối đa 0,7 ms, không nghe ra), đoạn render không bị chia nhỏ.
        @inline(__always) mutating func take(_ n: Int) -> Int {
            var k = 0
            while countdown < Double(n) && k < 256 {
                k += 1
                reschedule()
            }
            countdown -= Double(n)
            return k
        }

        /// Sau khi xử lý sự kiện: hẹn sự kiện kế.
        mutating func reschedule() {
            countdown = rate > 0 ? countdown + drawInterval() : .infinity
        }

        mutating func setRate(_ r: Double) {
            let newRate = max(r, 0)
            guard newRate != rate else { return }
            if newRate <= 0 {
                countdown = .infinity
            } else if rate <= 0 || !countdown.isFinite {
                rate = newRate
                countdown = drawInterval()
            } else {
                countdown *= rate / newRate
            }
            rate = newRate
        }

        private mutating func drawInterval() -> Double {
            let mean = fs / rate
            if jitter < 0 { return Double(rng.exponential(mean: 1)) * mean }
            return mean * Double(rng.range(Float(1 - jitter), Float(1 + jitter)))
        }
    }

    /// Ồn trắng stereo rẻ: hai xorshift32 vô hướng (nhanh hơn vector SIMD2<UInt32>), đều trong [−1, 1).
    struct Noise2 {
        private var a: UInt32
        private var b: UInt32
        init(seed: UInt64) {
            var r = Rng(seed: seed)
            a = UInt32(truncatingIfNeeded: r.next() >> 13) | 1
            b = UInt32(truncatingIfNeeded: r.next() >> 21) | 1
        }
        @inline(__always) mutating func next() -> SIMD2<Float> {
            a ^= a << 13; a ^= a >> 17; a ^= a << 5
            b ^= b << 13; b ^= b >> 17; b ^= b << 5
            return SIMD2(Float(Int32(bitPattern: a)), Float(Int32(bitPattern: b))) * (1 / 2_147_483_648)
        }
        /// Một kênh (rẻ hơn khi chỉ cần mono).
        @inline(__always) mutating func mono() -> Float {
            a ^= a << 13; a ^= a >> 17; a ^= a << 5
            return Float(Int32(bitPattern: a)) * (1 / 2_147_483_648)
        }
    }

    /// Ồn hồng stereo (bộ lọc Paul Kellet bản rút gọn, tính vô hướng từng kênh), RMS khoảng 0,1 như `PinkNoise`.
    struct Pink2 {
        private var a: UInt32
        private var b: UInt32
        private var l0: Float = 0, l1: Float = 0, l2: Float = 0
        private var r0: Float = 0, r1: Float = 0, r2: Float = 0
        init(seed: UInt64) {
            var r = Rng(seed: seed)
            a = UInt32(truncatingIfNeeded: r.next() >> 13) | 1
            b = UInt32(truncatingIfNeeded: r.next() >> 21) | 1
        }
        @inline(__always) mutating func next() -> SIMD2<Float> {
            a ^= a << 13; a ^= a >> 17; a ^= a << 5
            b ^= b << 13; b ^= b >> 17; b ^= b << 5
            let wl = Float(Int32(bitPattern: a)) * (1 / 2_147_483_648)
            let wr = Float(Int32(bitPattern: b)) * (1 / 2_147_483_648)
            l0 = 0.99765 * l0 + wl * 0.0990460
            l1 = 0.96300 * l1 + wl * 0.2965164
            l2 = 0.57000 * l2 + wl * 1.0526913
            r0 = 0.99765 * r0 + wr * 0.0990460
            r1 = 0.96300 * r1 + wr * 0.2965164
            r2 = 0.57000 * r2 + wr * 1.0526913
            return SIMD2(l0 + l1 + l2 + wl * 0.1848, r0 + r1 + r2 + wr * 0.1848) * 0.0565
        }
    }

    /// Ồn nâu stereo (tích phân rò 20 Hz), RMS khoảng 0,1.
    struct Brown2 {
        private var white: Noise2
        private var y = SIMD2<Float>()
        private let a: Float
        private let g: Float
        init(seed: UInt64, sampleRate: Double) {
            white = Noise2(seed: seed)
            let aa = exp(-2 * Double.pi * 20 / max(sampleRate, 1))
            a = Float(aa)
            g = Float(0.1 / ((1 / 3.0.squareRoot()) * ((1 - aa) / (1 + aa)).squareRoot()))
        }
        @inline(__always) mutating func next() -> SIMD2<Float> {
            y = a * y + (1 - a) * g * white.next()
            return y
        }
    }

    /// Biquad RBJ stereo (hai kênh cùng hệ số), dạng chuyển vị II.
    struct Biquad2 {
        private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
        private var z1 = SIMD2<Float>(), z2 = SIMD2<Float>()

        mutating func setLowpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = Biquad2.prep(hz, q, sampleRate)
            assign((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + alpha, -2 * c, 1 - alpha)
        }
        mutating func setHighpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = Biquad2.prep(hz, q, sampleRate)
            assign((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + alpha, -2 * c, 1 - alpha)
        }
        mutating func setBandpass(_ hz: Float, q: Float, sampleRate: Double) {
            let (c, alpha) = Biquad2.prep(hz, q, sampleRate)
            assign(alpha, 0, -alpha, 1 + alpha, -2 * c, 1 - alpha)
        }
        mutating func setPeak(_ hz: Float, q: Float, gainDb: Float, sampleRate: Double) {
            let (c, alpha) = Biquad2.prep(hz, q, sampleRate)
            let a = pow(10, Double(gainDb) / 40)
            assign(1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a)
        }
        @inline(__always) mutating func process(_ x: SIMD2<Float>) -> SIMD2<Float> {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2 + 1e-20
            z2 = b2 * x - a2 * y
            return y
        }
        mutating func clear() { z1 = SIMD2(); z2 = SIMD2() }

        private static func prep(_ hz: Float, _ q: Float, _ fs: Double) -> (Double, Double) {
            let f = min(max(Double(hz), 10), 0.49 * fs)
            let w = 2 * Double.pi * f / fs
            return (cos(w), sin(w) / (2 * Double(max(q, 0.05))))
        }
        private mutating func assign(_ nb0: Double, _ nb1: Double, _ nb2: Double, _ a0: Double, _ na1: Double, _ na2: Double) {
            b0 = Float(nb0 / a0); b1 = Float(nb1 / a0); b2 = Float(nb2 / a0)
            a1 = Float(na1 / a0); a2 = Float(na2 / a0)
        }
    }

    /// Thấp qua một cực stereo.
    struct OnePole2 {
        private var y = SIMD2<Float>()
        private var a: Float = 0
        mutating func setCutoff(_ hz: Float, sampleRate: Double) {
            a = Float(exp(-2 * Double.pi * Double(max(hz, 1)) / max(sampleRate, 1)))
        }
        @inline(__always) mutating func lowpass(_ x: SIMD2<Float>) -> SIMD2<Float> {
            y = x + a * (y - x) + 1e-20
            return y
        }
        mutating func clear() { y = SIMD2() }
    }

    /// Tổng tám làn (ba phép cộng vector, rẻ hơn `sum()`).
    @inline(__always) static func total(_ v: SIMD8<Float>) -> Float {
        let a = v.lowHalf + v.highHalf
        let b = a.lowHalf + a.highHalf
        return b[0] + b[1]
    }

    /// Nội suy tuyến tính một giá trị điều khiển qua 32 mẫu (không bậc thang).
    struct Ramp {
        private(set) var value: Float = 0
        private var step: Float = 0
        init(_ v: Float = 0) { value = v }
        @inline(__always) mutating func aim(_ target: Float) { step = (target - value) * (1 / Float(AlgoKit.control)) }
        @inline(__always) mutating func next() -> Float { value += step; return value }
        mutating func snap(_ v: Float) { value = v; step = 0 }
    }
}

/// Engine nâng cấp mà engine gốc giao lại cho một variant (giữ id, variant, tham số); có móc gỡ lỗi như engine gốc.
protocol AlgoDelegate: SoundGenerator {
    var debugEventCount: Int { get }
    func debugSmoothed(_ key: String) -> Float
}
