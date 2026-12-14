// Một thao tác chỉnh EQ từ đồ thị hoặc từ hàng chỉnh dải. Áp lên `EQSettings` bằng `applying(_:)`
// (giữ quy tắc cắt chói ≥ 2 × cắt trầm và kẹp −18…+6 dB), dùng cho cả giá trị hiện tạm khi kéo lẫn `model.updateEQ`.

import Foundation
import NoizeCore

enum EQEdit: Equatable {
    case band(index: Int, db: Double)
    case lowCut(Double)
    case highCut(Double)
}

extension EQSettings {
    func applying(_ edit: EQEdit) -> EQSettings {
        var result = self
        switch edit {
        case .band(let index, let db):
            guard result.bands.indices.contains(index) else { return self }
            result.bands[index] = min(EQSettings.gainRange.upperBound, max(EQSettings.gainRange.lowerBound, db))
        case .lowCut(let hz):
            let cuts = CutFilterRules.settingLow(hz, high: result.highCutHz,
                                                 lowRange: EQSettings.lowCutRange, highRange: EQSettings.highCutRange)
            result.lowCutHz = cuts.low
            result.highCutHz = cuts.high
        case .highCut(let hz):
            let cuts = CutFilterRules.settingHigh(hz, low: result.lowCutHz,
                                                  lowRange: EQSettings.lowCutRange, highRange: EQSettings.highCutRange)
            result.lowCutHz = cuts.low
            result.highCutHz = cuts.high
        }
        return result
    }
}
