// Đường đáp ứng của masterEQ (docs/02 mục 4.14, docs/06 "Bảng dải của masterEQ"): cộng dB của các bộ lọc RBJ ở 48 000 Hz.
// Hai highPass Q 0,707 tại cắt trầm (bỏ qua khi 20), lowShelf 300 Hz gain −4 × tilt, 10 peaking Q 1,41 tại các dải,
// highShelf 3 kHz gain +6 × tilt, hai lowPass Q 0,707 tại cắt chói (bỏ qua khi 20 000).

import Foundation
import NoizeCore

enum EQResponse {
    static let sampleRate = 48_000.0
    static let butterworthQ = 0.7071067811865476
    static let bandQ = 1.41

    struct Biquad {
        var b0: Double, b1: Double, b2: Double
        var a0: Double, a1: Double, a2: Double

        /// Biên độ (dB) tại tần số `hz`.
        func magnitudeDB(atHz hz: Double) -> Double {
            let w = 2 * Double.pi * hz / EQResponse.sampleRate
            let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
            let numRe = b0 + b1 * c1 + b2 * c2
            let numIm = -(b1 * s1 + b2 * s2)
            let denRe = a0 + a1 * c1 + a2 * c2
            let denIm = -(a1 * s1 + a2 * s2)
            let num = numRe * numRe + numIm * numIm
            let den = denRe * denRe + denIm * denIm
            guard num > 0, den > 0 else { return -120 }
            return 10 * log10(num / den)
        }
    }

    // MARK: Hệ số RBJ

    static func lowPass(hz: Double, q: Double) -> Biquad {
        let w0 = 2 * Double.pi * hz / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        return Biquad(b0: (1 - cosw) / 2, b1: 1 - cosw, b2: (1 - cosw) / 2,
                      a0: 1 + alpha, a1: -2 * cosw, a2: 1 - alpha)
    }

    static func highPass(hz: Double, q: Double) -> Biquad {
        let w0 = 2 * Double.pi * hz / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        return Biquad(b0: (1 + cosw) / 2, b1: -(1 + cosw), b2: (1 + cosw) / 2,
                      a0: 1 + alpha, a1: -2 * cosw, a2: 1 - alpha)
    }

    static func peaking(hz: Double, gainDB: Double, q: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * hz / sampleRate
        let cosw = cos(w0), alpha = sin(w0) / (2 * q)
        return Biquad(b0: 1 + alpha * a, b1: -2 * cosw, b2: 1 - alpha * a,
                      a0: 1 + alpha / a, a1: -2 * cosw, a2: 1 - alpha / a)
    }

    /// Shelf độ dốc S = 1.
    static func lowShelf(hz: Double, gainDB: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * hz / sampleRate
        let cosw = cos(w0)
        let alpha = sin(w0) / 2 * (2.0).squareRoot()
        let beta = 2 * a.squareRoot() * alpha
        return Biquad(b0: a * ((a + 1) - (a - 1) * cosw + beta),
                      b1: 2 * a * ((a - 1) - (a + 1) * cosw),
                      b2: a * ((a + 1) - (a - 1) * cosw - beta),
                      a0: (a + 1) + (a - 1) * cosw + beta,
                      a1: -2 * ((a - 1) + (a + 1) * cosw),
                      a2: (a + 1) + (a - 1) * cosw - beta)
    }

    static func highShelf(hz: Double, gainDB: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * hz / sampleRate
        let cosw = cos(w0)
        let alpha = sin(w0) / 2 * (2.0).squareRoot()
        let beta = 2 * a.squareRoot() * alpha
        return Biquad(b0: a * ((a + 1) + (a - 1) * cosw + beta),
                      b1: -2 * a * ((a - 1) + (a + 1) * cosw),
                      b2: a * ((a + 1) + (a - 1) * cosw - beta),
                      a0: (a + 1) - (a - 1) * cosw + beta,
                      a1: 2 * ((a - 1) - (a + 1) * cosw),
                      a2: (a + 1) - (a - 1) * cosw - beta)
    }

    // MARK: Chuỗi bộ lọc và đường cong

    /// Các bộ lọc đang có tác dụng của một cấu hình EQ.
    static func filters(for eq: EQSettings) -> [Biquad] {
        var result: [Biquad] = []
        if eq.lowCutHz > 20.5 {
            let filter = highPass(hz: eq.lowCutHz, q: butterworthQ)
            result.append(filter)
            result.append(filter)
        }
        if eq.tilt != 0 {
            result.append(lowShelf(hz: 300, gainDB: -4 * eq.tilt))
            result.append(highShelf(hz: 3_000, gainDB: 6 * eq.tilt))
        }
        for (index, frequency) in EQSettings.bandFrequencies.enumerated() where eq.bands.indices.contains(index) {
            let gain = eq.bands[index]
            if gain != 0 { result.append(peaking(hz: frequency, gainDB: gain, q: bandQ)) }
        }
        if eq.highCutHz < 19_999.5 {
            let filter = lowPass(hz: eq.highCutHz, q: butterworthQ)
            result.append(filter)
            result.append(filter)
        }
        return result
    }

    /// Tần số của điểm thứ `index` trong `count` điểm log đều từ 20 Hz tới 20 kHz.
    static func frequency(at index: Int, of count: Int) -> Double {
        guard count > 1 else { return 20 }
        return 20 * pow(1_000, Double(index) / Double(count - 1))
    }

    /// Đáp ứng tổng (dB) tại `points` tần số log đều, 20 Hz → 20 kHz. Chưa kẹp vào khoảng vẽ.
    static func curve(eq: EQSettings, points: Int = 160) -> [Double] {
        let chain = filters(for: eq)
        return (0..<points).map { index in
            let hz = frequency(at: index, of: points)
            return chain.reduce(0.0) { $0 + $1.magnitudeDB(atHz: hz) }
        }
    }
}
