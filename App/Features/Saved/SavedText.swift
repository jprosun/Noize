// Quy tắc hiển thị thuần của tab Đã lưu (docs/02 mục 6.7, docs/01 F07 R-F07-2 và F08 R-F08-10).

import Foundation
import NoizeCore

enum SavedText {

    /// Thứ tự nhóm gợi ý: mục đích đã chọn (theo thứ tự chọn) trước, rồi các mục còn lại theo thứ tự mặc định.
    static func purposeOrder(selected: [Purpose]) -> [Purpose] {
        var result: [Purpose] = []
        for purpose in selected where !result.contains(purpose) { result.append(purpose) }
        for purpose in Purpose.allCases where !result.contains(purpose) { result.append(purpose) }
        return result
    }

    /// Tên nhóm: Ngủ, Tập trung, Thư giãn, Thiền, Che ồn, Ru bé, Tần số.
    static func groupTitle(_ purpose: Purpose) -> String {
        switch purpose {
        case .sleep: return "Ngủ"
        case .focus: return "Tập trung"
        case .relax: return "Thư giãn"
        case .meditate: return "Thiền"
        case .mask: return "Che ồn"
        case .baby: return "Ru bé"
        case .frequency: return "Tần số"
        }
    }

    /// 24 biểu tượng của bộ chọn ở SaveMixSheet, theo thứ tự trong docs/02 mục 6.7.
    static let symbols: [String] = [
        "moon.zzz", "moon.stars", "bed.double", "sparkles", "leaf", "drop",
        "cloud.rain", "wind", "flame", "sun.max", "sun.haze", "cup.and.saucer",
        "book", "headphones", "music.note", "bell", "heart", "brain.head.profile",
        "figure.mind.and.body", "house", "car", "airplane", "pawprint", "waveform"
    ]

    /// Tên đọc cho VoiceOver của từng biểu tượng.
    static func symbolName(_ symbol: String) -> String {
        switch symbol {
        case "moon.zzz": return "Trăng ngủ"
        case "moon.stars": return "Trăng sao"
        case "bed.double": return "Giường"
        case "sparkles": return "Lấp lánh"
        case "leaf": return "Lá"
        case "drop": return "Giọt nước"
        case "cloud.rain": return "Mưa"
        case "wind": return "Gió"
        case "flame": return "Lửa"
        case "sun.max": return "Mặt trời"
        case "sun.haze": return "Nắng sớm"
        case "cup.and.saucer": return "Tách trà"
        case "book": return "Sách"
        case "headphones": return "Tai nghe"
        case "music.note": return "Nốt nhạc"
        case "bell": return "Chuông"
        case "heart": return "Trái tim"
        case "brain.head.profile": return "Đầu óc"
        case "figure.mind.and.body": return "Thiền"
        case "house": return "Nhà"
        case "car": return "Xe hơi"
        case "airplane": return "Máy bay"
        case "pawprint": return "Dấu chân thú"
        default: return "Sóng âm"
        }
    }

    /// Số mix đã lưu tối đa (R-F08-4).
    static let maxSaved = 100
    /// Độ dài tên tối đa (R-F08-1).
    static let maxNameLength = 40
}

extension AppModel {
    /// Dòng phụ của một mix đã lưu: tóm tắt lớp, thêm " · 20 Hz–1,2 kHz" khi có cắt tần, thêm " · Thiếu n âm" khi âm nhập đã bị xóa.
    func savedSubtitle(for mix: MixState) -> String {
        var text = NoizeFormat.layerSummary(names: mix.layers.map { displayName(for: $0) })
        if mix.eq.lowCutHz > 20 || mix.eq.highCutHz < 20_000 {
            text += " · \(NoizeFormat.hz(mix.eq.lowCutHz))–\(NoizeFormat.hz(mix.eq.highCutHz))"
        }
        let missing = mix.layers.filter { layer in
            if let id = layer.importedID { return !importedSounds.contains { $0.id == id } }
            return catalog.sound(layer.soundID) == nil
        }.count
        if missing > 0 { text += " · Thiếu \(missing) âm" }
        return text
    }
}
