// Chuỗi và quy tắc sắp xếp thuần của tab Nghe (docs/02 mục 6.1), tách khỏi view để dễ kiểm.

import Foundation
import NoizeCore

enum ListenText {

    /// Lời chào theo giờ: 05–10 sáng, 11–13 trưa, 14–17 chiều, 18–20 tối, còn lại "Chúc ngủ ngon".
    static func greeting(at date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<11: return "Chào buổi sáng"
        case 11..<14: return "Buổi trưa nhẹ nhàng"
        case 14..<18: return "Chào buổi chiều"
        case 18..<21: return "Buổi tối thư thái"
        default: return "Chúc ngủ ngon"
        }
    }

    /// "1 phút", "10 giây", "90 giây": thời gian nhỏ dần của hẹn giờ ngủ.
    static func fadeOut(seconds: Int) -> String {
        if seconds >= 60 && seconds % 60 == 0 { return "\(seconds / 60) phút" }
        return "\(seconds) giây"
    }

    /// 12 bộ đầu cho hàng "Bộ nhanh": bộ thuộc mục đích đã chọn (theo thứ tự trong `purposes`) rồi các bộ còn lại theo thứ tự gốc.
    static func quickScenes(from scenes: [ScenePreset], purposes: [Purpose], limit: Int = 12) -> [ScenePreset] {
        var result: [ScenePreset] = []
        var usedIDs = Set<String>()
        var seenPurposes = Set<Purpose>()
        for purpose in purposes where seenPurposes.insert(purpose).inserted {
            for scene in scenes where scene.purpose == purpose && usedIDs.insert(scene.id).inserted {
                result.append(scene)
            }
        }
        for scene in scenes where usedIDs.insert(scene.id).inserted {
            result.append(scene)
        }
        return Array(result.prefix(limit))
    }

    /// Số phút còn lại làm tròn lên (tối thiểu 1 khi còn thời gian), dùng cho nhãn nhỏ "42'" và Màn hình ngủ.
    static func remainingMinutes(_ seconds: Double) -> Int {
        guard seconds > 0 else { return 0 }
        return max(1, Int((seconds / 60).rounded(.up)))
    }
}

extension AppModel {
    /// Tên mix hiện tại kèm hậu tố "(đã chỉnh)" khi người dùng đã sửa mix bắt nguồn từ bộ âm hoặc mix đã lưu (01, label.edited).
    var listenDisplayTitle: String {
        mix.isEdited == true ? "\(mix.title) (đã chỉnh)" : mix.title
    }

    /// Dòng phụ dưới tên mix ở tab Nghe (docs/02 mục 6.1 điểm 3).
    var listenSubtitle: String {
        if mix.layers.isEmpty { return "Chưa có âm nào · chọn một bộ bên dưới" }
        if let session {
            let remaining = session.remainingSeconds.map { NoizeFormat.duration($0) }
            if session.kind == .sleep {
                var text = remaining.map { "Còn \($0)" } ?? session.phaseLabel
                if let fade = sessionSpec?.fadeOutSeconds {
                    text += " · nhỏ dần \(ListenText.fadeOut(seconds: fade))"
                }
                return text
            }
            var parts = [session.title, session.phaseLabel]
            if let remaining { parts.append("còn \(remaining)") }
            return parts.joined(separator: " · ")
        }
        return isPlaying ? "Đang phát · \(mix.layers.count) lớp" : "Đã dừng · chạm để phát"
    }
}
