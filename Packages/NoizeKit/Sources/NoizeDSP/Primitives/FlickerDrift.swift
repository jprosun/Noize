import Foundation

/// Dao động chậm kiểu 1/f ("flicker"): tổng các đường ngẫu nhiên nội suy mượt (smoothstep) mà độ dài đoạn tăng gấp đôi qua từng
/// quãng tám (kiểu Voss–McCartney mượt). Mỗi đoạn dài ngẫu nhiên ±30% quanh độ dài danh định nên không có chu kỳ.
/// Gọi `next()` đúng một lần mỗi nhịp điều khiển (ví dụ mỗi 32 mẫu); rng chỉ được gọi khi một đoạn kết thúc.
public struct FlickerDrift {
    private var rng: Rng
    private let octaves: Int
    private var v0 = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
    private var v1 = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
    private var pos = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
    private var len = (Float(1), Float(1), Float(1), Float(1), Float(1), Float(1))
    private let baseTicks: Float
    private let scale: Float

    /// `tickRate`: số lần gọi `next()` mỗi giây. `shortestPeriodS`: độ dài đoạn của quãng tám nhanh nhất.
    /// `octaves` 1…6: số quãng tám (đoạn dài nhất = shortest × 2^(octaves − 1)).
    public init(seed: UInt64, tickRate: Float, shortestPeriodS: Float, octaves: Int) {
        rng = Rng(seed: seed)
        self.octaves = min(max(octaves, 1), 6)
        baseTicks = max(1, tickRate * max(shortestPeriodS, 1e-3))
        scale = Float(self.octaves).squareRoot() / Float(self.octaves)
        for k in 0..<self.octaves {
            let start = rng.bipolar()
            let target = rng.bipolar()
            let l = baseTicks * Float(1 << k) * rng.range(0.7, 1.3)
            let p = rng.uniform() * l   // pha ban đầu ngẫu nhiên: các quãng tám không cùng bắt đầu đoạn
            set(k, start, target, p, l)
        }
    }

    /// Giá trị kế tiếp: trung bình 0, độ lệch chuẩn khoảng 0,5, |giá trị| ≤ √octaves.
    @inline(__always)
    public mutating func next() -> Float {
        var sum: Float = 0
        for k in 0..<octaves {
            var (a, b, p, l) = get(k)
            p += 1
            if p >= l {
                p -= l
                a = b
                b = rng.bipolar()
                l = baseTicks * Float(1 << k) * rng.range(0.7, 1.3)
            }
            set(k, a, b, p, l)
            let x = p / l
            sum += a + (b - a) * (x * x * (3 - 2 * x))   // smoothstep: dáng như nội suy cosine, không gọi cosf
        }
        return sum * scale
    }

    @inline(__always)
    private func get(_ k: Int) -> (Float, Float, Float, Float) {
        switch k {
        case 0: return (v0.0, v1.0, pos.0, len.0)
        case 1: return (v0.1, v1.1, pos.1, len.1)
        case 2: return (v0.2, v1.2, pos.2, len.2)
        case 3: return (v0.3, v1.3, pos.3, len.3)
        case 4: return (v0.4, v1.4, pos.4, len.4)
        default: return (v0.5, v1.5, pos.5, len.5)
        }
    }

    @inline(__always)
    private mutating func set(_ k: Int, _ a: Float, _ b: Float, _ p: Float, _ l: Float) {
        switch k {
        case 0: v0.0 = a; v1.0 = b; pos.0 = p; len.0 = l
        case 1: v0.1 = a; v1.1 = b; pos.1 = p; len.1 = l
        case 2: v0.2 = a; v1.2 = b; pos.2 = p; len.2 = l
        case 3: v0.3 = a; v1.3 = b; pos.3 = p; len.3 = l
        case 4: v0.4 = a; v1.4 = b; pos.4 = p; len.4 = l
        default: v0.5 = a; v1.5 = b; pos.5 = p; len.5 = l
        }
    }
}
