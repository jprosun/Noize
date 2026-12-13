// Rung (docs/02 mục 3.8). RootView gán `isEnabled` theo `model.settings.haptics`.

import UIKit

@MainActor
enum NoizeHaptics {
    static var isEnabled = true

    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    /// Gọi trước khi cần rung nhanh (vd. bắt đầu kéo thanh trượt).
    static func prepare() {
        guard isEnabled else { return }
        light.prepare()
        selection.prepare()
    }

    /// Phát/dừng, bật tắt ô âm, chọn bộ âm, chọn chip.
    static func tap() {
        guard isEnabled else { return }
        light.impactOccurred()
    }

    /// Thanh trượt qua nấc, đổi phân đoạn, đổi giá trị Picker.
    static func select() {
        guard isEnabled else { return }
        selection.selectionChanged()
    }

    /// Bắt đầu nghe thử khi giữ lâu, bắt đầu kéo điểm EQ.
    static func press() {
        guard isEnabled else { return }
        medium.impactOccurred()
    }

    /// Lưu mix, kết thúc phiên tự nhiên, nhập âm xong.
    static func success() {
        guard isEnabled else { return }
        notification.notificationOccurred(.success)
    }

    /// Đủ 8 lớp, âm lượng chạm giới hạn.
    static func warning() {
        guard isEnabled else { return }
        notification.notificationOccurred(.warning)
    }

    /// Lỗi phát, lỗi nhập file.
    static func error() {
        guard isEnabled else { return }
        notification.notificationOccurred(.error)
    }

    /// Đầu mỗi pha thở (người gọi tự kiểm `BreathingConfig.haptics`).
    static func breath() {
        guard isEnabled else { return }
        soft.impactOccurred()
    }
}
