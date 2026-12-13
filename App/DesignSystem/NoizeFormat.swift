// Định dạng số (docs/02 mục 3.9), locale vi_VN.

import Foundation
import NoizeCore

enum NoizeFormat {
    private static let minus = "\u{2212}"

    /// Số thập phân kiểu Việt: dấu phẩy, bỏ ",0".
    private static func decimal(_ value: Double, maxFraction: Int = 1) -> String {
        let factor = pow(10.0, Double(maxFraction))
        let rounded = (value * factor).rounded() / factor
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        return String(format: "%.\(maxFraction)f", rounded).replacingOccurrences(of: ".", with: ",")
    }

    /// "432 Hz", "136,1 Hz", "1,2 kHz", "10 kHz".
    static func hz(_ value: Double) -> String {
        if value < 1000 { return "\(decimal(value)) Hz" }
        return "\(decimal(value / 1000)) kHz"
    }

    /// Chỉ phần số của Hz (cho vai trò `hz` kèm đơn vị riêng): "432", "136,1".
    static func hzNumber(_ value: Double) -> String { decimal(value) }

    /// Cắt trầm: 20 Hz hoặc thấp hơn hiện "Tắt".
    static func lowCut(_ value: Double) -> String { value <= 20 ? "Tắt" : hz(value) }

    /// Cắt chói: 20 000 Hz hoặc cao hơn hiện "Tắt".
    static func highCut(_ value: Double) -> String { value >= 20_000 ? "Tắt" : hz(value) }

    /// "80%" từ 0…1.
    static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    /// "+4 dB", "−2,5 dB", "0 dB".
    static func db(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == 0 { return "0 dB" }
        let sign = rounded > 0 ? "+" : minus
        return "\(sign)\(decimal(abs(rounded))) dB"
    }

    /// "42:18" hoặc "1:05:00".
    static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    /// "42 phút", "1 giờ 30 phút", "2 giờ".
    static func minutesText(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) phút" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) giờ" : "\(h) giờ \(m) phút"
    }

    /// Dành cho VoiceOver: "42 phút 18 giây".
    static func spokenDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) giờ") }
        if m > 0 { parts.append("\(m) phút") }
        if s > 0 || parts.isEmpty { parts.append("\(s) giây") }
        return parts.joined(separator: " ")
    }

    /// "Chủ Nhật, 13 tháng 12".
    static func dateLine(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "EEEE, d 'tháng' M"
        let text = formatter.string(from: date)
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// Tên các lớp nối bằng " + ", tối đa 3 tên rồi " +n".
    static func layerSummary(names: [String]) -> String {
        let shown = names.prefix(3).joined(separator: " + ")
        let extra = names.count - 3
        return extra > 0 ? "\(shown) +\(extra)" : shown
    }

    /// "20–20.000" với dấu chấm ngăn nghìn kiểu Việt.
    static func integerGrouped(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(Int(value))
    }
}
