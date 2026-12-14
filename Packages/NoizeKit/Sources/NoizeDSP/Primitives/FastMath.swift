import Foundation

/// Sin, cos, pan rẻ cho lúc kích giọng (hàng nghìn lần mỗi giây): đa thức Taylor bậc 9 trên [−π/2, π/2]
/// (sai số dưới 4e-6), không gọi thư viện toán. Nội bộ của NoizeDSP.
enum FastMath {
    /// sin(x) với |x| ≤ π/2.
    @inline(__always) static func sinHalfPi(_ x: Float) -> Float {
        let x2 = x * x
        return x * (1 + x2 * (-1 / 6 + x2 * (1 / 120 + x2 * (-1 / 5040 + x2 * (1 / 362_880)))))
    }

    /// (cos x, sin x) với x ∈ [0, π], chuẩn hóa về đúng độ dài 1 (bộ quay không lớn dần).
    @inline(__always) static func unitRotor(_ x: Float) -> (Float, Float) {
        let a = min(max(x, 0), Float.pi)
        let s = sinHalfPi(a <= Float.pi / 2 ? a : Float.pi - a)
        let c = sinHalfPi(Float.pi / 2 - a)
        let k = 1 / (c * c + s * s).squareRoot()
        return (c * k, s * k)
    }

    /// Độ lợi pan công suất không đổi như `Panner.gains`.
    @inline(__always) static func pan(_ p: Float) -> (left: Float, right: Float) {
        let theta = (min(max(p, -1), 1) + 1) * (Float.pi / 4)
        return (sinHalfPi(Float.pi / 2 - theta), sinHalfPi(theta))
    }
}
