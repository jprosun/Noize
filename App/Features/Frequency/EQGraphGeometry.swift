// Hình học của EQGraph (docs/02 mục 4.14): trục ngang log 20 Hz – 20 kHz, trục dọc +6 dB (đỉnh) tới −18 dB (đáy).

import CoreGraphics
import Foundation

struct EQGraphGeometry {
    static let minHz = 20.0
    static let maxHz = 20_000.0
    static let topDB = 6.0
    static let bottomDB = -18.0
    static let dbSpan = 24.0

    /// Vùng vẽ (không gồm nhãn trục).
    let plot: CGRect

    /// Khung đầy đủ: lề trái 40, phải 14, trên 36, cao 168 (máy thấp 150). Khung nhỏ chỉ đọc: lề 14, cao 80.
    static func make(isMini: Bool, isCompactHeight: Bool, width: CGFloat) -> EQGraphGeometry {
        if isMini {
            return EQGraphGeometry(plot: CGRect(x: 14, y: 10, width: max(1, width - 28), height: 80))
        }
        let height: CGFloat = isCompactHeight ? 150 : 168
        return EQGraphGeometry(plot: CGRect(x: 40, y: 36, width: max(1, width - 40 - 14), height: height))
    }

    /// Chiều cao khung chứa: đầy đủ 238 (máy thấp 214), nhỏ 100.
    static func frameHeight(isMini: Bool, isCompactHeight: Bool) -> CGFloat {
        if isMini { return 100 }
        return isCompactHeight ? 214 : 238
    }

    func x(forHz hz: Double) -> CGFloat {
        let clamped = min(Self.maxHz, max(Self.minHz, hz))
        return plot.minX + plot.width * CGFloat(log10(clamped / Self.minHz) / 3)
    }

    func hz(forX x: CGFloat) -> Double {
        let fraction = Double(min(1, max(0, (x - plot.minX) / plot.width)))
        return Self.minHz * pow(10, 3 * fraction)
    }

    func y(forDB db: Double) -> CGFloat {
        plot.minY + CGFloat(Self.topDB - db) * plot.height / CGFloat(Self.dbSpan)
    }

    /// Độ đổi dB ứng với khoảng kéo dọc `dy` (kéo xuống = giảm).
    func db(forDeltaY dy: CGFloat) -> Double {
        -Double(dy) * Self.dbSpan / Double(plot.height)
    }
}
