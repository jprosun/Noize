// Tên, biểu tượng, màu và câu chữ của bốn loại phiên (docs/02 mục 6.5, 9). Chỉ chứa dữ liệu hiển thị.

import SwiftUI
import NoizeCore

enum SessionDisplay {
    static func title(_ kind: SessionKind) -> String {
        switch kind {
        case .sleep: return "Ngủ"
        case .pomodoro: return "Tập trung"
        case .meditation: return "Thiền"
        case .breathing: return "Thở"
        }
    }

    static func symbol(_ kind: SessionKind) -> String {
        switch kind {
        case .sleep: return "moon.zzz"
        case .pomodoro: return "timer"
        case .meditation: return "sparkles"
        case .breathing: return "wind"
        }
    }

    static func subtitle(_ kind: SessionKind) -> String {
        switch kind {
        case .sleep: return "Hẹn giờ tắt, nhỏ dần"
        case .pomodoro: return "Pomodoro 25 / 5"
        case .meditation: return "Chuông đầu, giữa, cuối"
        case .breathing: return "4 kiểu thở có hướng dẫn"
        }
    }

    /// Hai mã màu gradient của thẻ ở tab Phiên.
    static func gradient(_ kind: SessionKind) -> [Color] {
        switch kind {
        case .sleep: return [Color(hex: "#4F55DE"), Color(hex: "#8C5CF2")]
        case .pomodoro: return [Color(hex: "#0D737A"), Color(hex: "#2BB09C")]
        case .meditation: return [Color(hex: "#854D0E"), Color(hex: "#EAB308")]
        case .breathing: return [Color(hex: "#155E75"), Color(hex: "#22D3EE")]
        }
    }

    static func bellName(_ kind: BellKind) -> String {
        switch kind {
        case .singingBowl: return "Chuông xoay"
        case .templeBell: return "Chuông chùa"
        case .gong: return "Cồng"
        case .chime: return "Chuông gió"
        }
    }

    /// "10 giây", "1 phút", "10 phút".
    static func fadeLabel(seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) giây" }
        if seconds % 60 == 0 { return "\(seconds / 60) phút" }
        return "\(seconds / 60) phút \(seconds % 60) giây"
    }

    /// Thêm giá trị đang dùng vào danh sách lựa chọn nếu chưa có (R-F09-2), giữ thứ tự tăng dần.
    static func options(_ base: [Int], including current: Int?) -> [Int] {
        guard let current, !base.contains(current) else { return base }
        return (base + [current]).sorted()
    }

    /// Câu hiển thị ở trạng thái "Xong phiên" (docs/02 mục 6.5).
    static func completionText(kind: SessionKind, spec: TimerSpec?, snapshot: SessionSnapshot?) -> String {
        switch kind {
        case .sleep:
            return "Đã hết giờ hẹn. Chúc bạn ngủ ngon."
        case .pomodoro:
            let cycles = spec?.pomodoro?.totalCycles ?? snapshot?.totalCycles ?? 1
            return "Bạn đã hoàn thành \(cycles) chu kỳ tập trung."
        case .meditation:
            let minutes = spec?.meditation?.minutes ?? spec?.minutes ?? 0
            return "Bạn đã thiền \(minutes) phút."
        case .breathing:
            let minutes = spec?.breathing?.minutes ?? spec?.minutes ?? 0
            return "Bạn đã thở \(minutes) phút."
        }
    }
}

extension NoizeColor {
    /// Chấm "chưa tới" của dãy chu kỳ và tiến độ Lần đầu mở: `#FFFFFF33` ở nền tối (docs/02 mục 6.5), đậm lên ở nền sáng để còn thấy.
    static let dotIdle = Color(dark: "#FFFFFF33", light: "#1C203333")
}
