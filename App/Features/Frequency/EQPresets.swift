// Mẫu EQ (docs/02 mục 6.4). Chạm mẫu thay toàn bộ cắt trầm, cắt chói, độ nghiêng và 10 dải; giữ nguyên `notch`.
// "Tập trung" lấy từ docs/01 R-F05-5 (bộ âm "focus_deep" trong scenes.json dùng đúng giá trị này).

import Foundation
import NoizeCore

struct EQPreset: Hashable, Identifiable {
    let name: String
    let lowCutHz: Double
    let highCutHz: Double
    let tilt: Double
    let bands: [Double]

    var id: String { name }

    /// Cấu hình EQ của mẫu (không có `notch` riêng: nơi áp tự giữ `notch` hiện tại).
    var settings: EQSettings {
        var eq = EQSettings()
        eq.lowCutHz = lowCutHz
        eq.highCutHz = highCutHz
        eq.tilt = tilt
        eq.bands = bands
        return eq
    }

    /// Khớp khi mọi giá trị sai lệch không quá `tolerance` (mặc định 0,01).
    func matches(_ eq: EQSettings, tolerance: Double = 0.01) -> Bool {
        guard eq.bands.count == bands.count else { return false }
        guard abs(eq.lowCutHz - lowCutHz) <= tolerance, abs(eq.highCutHz - highCutHz) <= tolerance,
              abs(eq.tilt - tilt) <= tolerance else { return false }
        return zip(eq.bands, bands).allSatisfy { abs($0 - $1) <= tolerance }
    }
}

enum EQPresets {
    private static let flatBands = Array(repeating: 0.0, count: 10)

    static let all: [EQPreset] = [
        EQPreset(name: "Phẳng", lowCutHz: 20, highCutHz: 20_000, tilt: 0, bands: flatBands),
        EQPreset(name: "Ngủ sâu", lowCutHz: 20, highCutHz: 1_200, tilt: -0.3,
                 bands: [0, 1, 1, 0, 0, -2, -4, -6, -8, -10]),
        EQPreset(name: "Tập trung", lowCutHz: 80, highCutHz: 6_000, tilt: 0, bands: flatBands),
        EQPreset(name: "Trầm ấm", lowCutHz: 40, highCutHz: 10_000, tilt: -0.2,
                 bands: [1, 3, 4, 2, 0, -2, -4, -6, -8, -10]),
        EQPreset(name: "Che tiếng nói", lowCutHz: 80, highCutHz: 12_000, tilt: 0,
                 bands: [0, 0, 0, 2, 3, 3, 2, 0, 0, 0]),
        EQPreset(name: "Bớt ù", lowCutHz: 120, highCutHz: 20_000, tilt: 0,
                 bands: [-12, -8, -4, -1, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Sáng rõ", lowCutHz: 60, highCutHz: 20_000, tilt: 0.3,
                 bands: [-3, -2, -1, 0, 0, 1, 2, 3, 3, 2]),
        EQPreset(name: "Tai nghe nhỏ", lowCutHz: 30, highCutHz: 16_000, tilt: 0,
                 bands: [0, 0, 0, 0, 0, -1, -3, -4, -2, 0]),
        EQPreset(name: "Che ồn xe cộ", lowCutHz: 20, highCutHz: 8_000, tilt: 0,
                 bands: [2, 3, 2, 1, 0, 0, -1, -2, -3, -4])
    ]

    /// Mẫu khớp EQ hiện tại, nil nếu không mẫu nào khớp ("Tùy chỉnh").
    static func matching(_ eq: EQSettings) -> EQPreset? {
        all.first { $0.matches(eq) }
    }
}
