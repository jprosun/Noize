// Tên và biểu tượng của 7 mục đích (docs/02 mục 6.8). Bản riêng của noize-ui-sessions có hậu tố Local:
// docs/02 giao `extension Purpose` cho `App/DesignSystem/PurposeUI.swift` nhưng file đó chưa có (xem docs/CONTRACT-CHANGES.md).
// Khi lead thêm PurposeUI.swift thì đổi các chỗ gọi sang đó và xóa file này.

import Foundation
import NoizeCore

enum PurposeInfoLocal {
    static func displayName(_ purpose: Purpose) -> String {
        switch purpose {
        case .sleep: return "Ngủ"
        case .focus: return "Tập trung"
        case .relax: return "Giảm căng thẳng, thư giãn"
        case .meditate: return "Thiền"
        case .mask: return "Che ồn"
        case .baby: return "Ru bé"
        case .frequency: return "Tần số và sóng não"
        }
    }

    static func symbol(_ purpose: Purpose) -> String {
        switch purpose {
        case .sleep: return "moon.zzz"
        case .focus: return "target"
        case .relax: return "leaf"
        case .meditate: return "sparkles"
        case .mask: return "shield"
        case .baby: return "heart"
        case .frequency: return "waveform.path.ecg"
        }
    }

    /// Dùng khi máy không có `symbol` (qua `SymbolImage`).
    static func fallbackSymbol(_ purpose: Purpose) -> String {
        switch purpose {
        case .sleep: return "moon"
        case .focus: return "scope"
        case .relax: return "leaf"
        case .meditate: return "star"
        case .mask: return "shield"
        case .baby: return "heart"
        case .frequency: return "waveform"
        }
    }

    /// "Tần số" luôn đứng cuối thứ tự mục đích (R-F17-4); các mục khác giữ thứ tự chọn.
    static func normalized(_ purposes: [Purpose]) -> [Purpose] {
        purposes.filter { $0 != .frequency } + purposes.filter { $0 == .frequency }
    }
}
