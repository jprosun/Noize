// Tên và biểu tượng của 7 mục đích (docs/02 mục 6.8). Dùng ở Cài đặt, Lần đầu mở, nhóm gợi ý của tab Đã lưu.

import Foundation
import NoizeCore

extension Purpose {
    /// Tên đầy đủ: "Giảm căng thẳng, thư giãn", "Tần số và sóng não"...
    var displayName: String {
        switch self {
        case .sleep: return "Ngủ"
        case .focus: return "Tập trung"
        case .relax: return "Giảm căng thẳng, thư giãn"
        case .meditate: return "Thiền"
        case .mask: return "Che ồn"
        case .baby: return "Ru bé"
        case .frequency: return "Tần số và sóng não"
        }
    }

    /// Tên ngắn cho tên nhóm: Ngủ, Tập trung, Thư giãn, Thiền, Che ồn, Ru bé, Tần số.
    var shortName: String {
        switch self {
        case .sleep: return "Ngủ"
        case .focus: return "Tập trung"
        case .relax: return "Thư giãn"
        case .meditate: return "Thiền"
        case .mask: return "Che ồn"
        case .baby: return "Ru bé"
        case .frequency: return "Tần số"
        }
    }

    /// SF Symbol có từ iOS 16; qua `SymbolImage(name:fallback:)` với `fallbackSymbol`.
    var symbol: String {
        switch self {
        case .sleep: return "moon.zzz"
        case .focus: return "target"
        case .relax: return "leaf"
        case .meditate: return "sparkles"
        case .mask: return "shield"
        case .baby: return "heart"
        case .frequency: return "waveform.path.ecg"
        }
    }

    /// Dùng khi máy không có `symbol`.
    var fallbackSymbol: String {
        switch self {
        case .sleep: return "moon"
        case .focus: return "scope"
        case .relax: return "leaf"
        case .meditate: return "star"
        case .mask: return "shield"
        case .baby: return "heart"
        case .frequency: return "waveform"
        }
    }

    /// "Tần số" luôn đứng cuối thứ tự mục đích (docs/01 R-F17-4); các mục khác giữ thứ tự chọn.
    static func frequencyLast(_ purposes: [Purpose]) -> [Purpose] {
        purposes.filter { $0 != .frequency } + purposes.filter { $0 == .frequency }
    }
}
