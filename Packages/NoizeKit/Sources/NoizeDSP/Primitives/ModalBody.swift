import Foundation
import simd

/// Thân cộng hưởng tám mode (tấm tôn, mạn thuyền, thân toa tàu, chén sứ): tám cực phức tắt dần chạy song song
/// trong một làn SIMD. `strike` cộng xung vào từng mode với trọng số riêng (chỗ gõ khác nhau làm mode kêu khác nhau),
/// `process` vừa đưa tín hiệu vào vừa trả tổng các mode đã nhân độ lợi. Đầu ra là phần ảo nên xung bắt đầu từ 0.
public struct ModalBody {
    private var zr = SIMD8<Float>()
    private var zi = SIMD8<Float>()
    private var pr = SIMD8<Float>()
    private var pi = SIMD8<Float>()
    private var gain = SIMD8<Float>()
    /// Độ lợi đầu vào liên tục của từng mode, đã bù độ lợi đỉnh của cực.
    private var drive = SIMD8<Float>()

    /// Thân im lặng (mọi mode độ lợi 0); gọi `tune` trước khi dùng.
    public init() {}

    /// Đặt tần số (Hz), Q và độ lợi của tám mode. Không xóa trạng thái, nên đổi được khi đang ngân.
    public mutating func tune(frequencies: SIMD8<Float>, q: SIMD8<Float>, gains: SIMD8<Float>, sampleRate: Double) {
        let fs = Float(max(sampleRate, 1))
        for k in 0..<8 {
            let f = min(max(frequencies[k], 10), 0.45 * fs)
            let qq = min(max(q[k], 0.5), 2000)
            let r = expf(-Float.pi * f / (qq * fs))
            let w = 2 * Float.pi * f / fs
            pr[k] = r * cosf(w)
            pi[k] = r * sinf(w)
            drive[k] = min(1, 2 * (1 - r))
        }
        gain = gains
    }

    /// Gõ: cộng `amplitude × weights[k]` vào mode k (tiếng ngân bắt đầu ở biên độ đó).
    @inline(__always)
    public mutating func strike(amplitude: Float, weights: SIMD8<Float>) {
        zr += weights * amplitude
    }

    /// Một mẫu: đưa `x` vào mọi mode (đã bù độ lợi đỉnh) và trả tổng đầu ra.
    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        let a = zr * pr - zi * pi + drive * x + 1e-20   // chống số dưới chuẩn khi im lâu
        let b = zr * pi + zi * pr
        zr = a
        zi = b
        let v = b * gain
        let h = v.lowHalf + v.highHalf
        return (h.lowHalf + h.highHalf).sum()
    }

    /// Xóa tiếng ngân.
    public mutating func silence() {
        zr = SIMD8()
        zi = SIMD8()
    }
}
