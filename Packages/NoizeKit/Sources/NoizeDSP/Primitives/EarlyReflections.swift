import Foundation

/// Phản xạ sớm: sáu nhánh trễ 4–45 ms (theo `sizeMs`), xen kẽ hai kênh, mỗi nhánh nhỏ dần, qua thấp qua một cực
/// (tường hút âm cao). Cho cảm giác có phòng, có mặt đất, có tường mà không làm nhòe như vang dài; rẻ (đọc trễ số nguyên).
public final class EarlyReflections {
    private let buffer: UnsafeMutablePointer<Float>
    private let mask: Int
    private var write = 0
    private var tapDelay = (0, 0, 0, 0, 0, 0)
    private var tapGain = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
    private var lpL: Float = 0
    private var lpR: Float = 0
    private var damp: Float = 0
    private var mix: Float = 0

    /// `sizeMs`: trễ của nhánh xa nhất (8–45 ms). `seed` làm lệch nhẹ từng nhánh để hai engine không giống nhau.
    public init(sampleRate: Double, seed: UInt64, sizeMs: Float, dampingHz: Float, mix: Float) {
        let fs = max(sampleRate, 1)
        var cap = 1
        while cap < Int(0.05 * fs) + 4 { cap <<= 1 }
        buffer = .allocate(capacity: cap)
        buffer.initialize(repeating: 0, count: cap)
        mask = cap - 1
        var rng = Rng(seed: seed)
        let size = Double(min(max(sizeMs, 8), 45))
        let fractions: [Double] = [0.19, 0.31, 0.46, 0.6, 0.79, 1.0]
        var d = [Int](repeating: 1, count: 6)
        var g = [Float](repeating: 0, count: 6)
        for k in 0..<6 {
            let ms = size * fractions[k] * Double(rng.range(0.92, 1.08))
            d[k] = max(1, min(cap - 2, Int(ms * fs / 1000)))
            g[k] = 0.55 * powf(0.78, Float(k))
        }
        tapDelay = (d[0], d[1], d[2], d[3], d[4], d[5])
        tapGain = (g[0], g[1], g[2], g[3], g[4], g[5])
        damp = Float(exp(-2 * Double.pi * Double(max(dampingHz, 200)) / fs))
        self.mix = min(max(mix, 0), 1)
    }

    deinit { buffer.deallocate() }

    /// Đổi mức phản xạ (0…1) khi đang chạy.
    public func setMix(_ value: Float) { mix = min(max(value, 0), 1) }

    /// Xử lý tại chỗ `frameCount` mẫu stereo: khô + phản xạ × mix. Nhánh chẵn sang trái, lẻ sang phải.
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        let m = mask
        let buf = buffer
        let (d0, d1, d2, d3, d4, d5) = tapDelay
        let (g0, g1, g2, g3, g4, g5) = tapGain
        let k = damp, mx = mix
        var w = write, yl = lpL, yr = lpR
        for i in 0..<frameCount {
            let x = 0.5 * (left[i] + right[i])
            buf[w] = x
            let a = buf[(w &- d0) & m] * g0 + buf[(w &- d2) & m] * g2 + buf[(w &- d4) & m] * g4
            let b = buf[(w &- d1) & m] * g1 + buf[(w &- d3) & m] * g3 + buf[(w &- d5) & m] * g5
            w = (w &+ 1) & m
            yl = a + k * (yl - a) + 1e-20
            yr = b + k * (yr - b) + 1e-20
            left[i] += yl * mx
            right[i] += yr * mx
        }
        write = w
        lpL = yl
        lpR = yr
    }

    /// Xóa bộ đệm.
    public func reset() {
        buffer.update(repeating: 0, count: mask + 1)
        write = 0
        lpL = 0
        lpR = 0
    }
}
