// Việc chạm vào thiết bị của Màn hình ngủ: độ sáng (docs/01 R-F13-4), giữ sáng màn hình (R-F13-3) và dời đồng hồ chống lưu ảnh (R-F13-5).

import UIKit

@MainActor
enum SleepScreenDevice {
    /// Độ sáng tối đa khi ở Màn hình ngủ.
    static let dimmedBrightness: CGFloat = 0.2

    private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
    }

    /// Hạ độ sáng xuống `min(hiện tại, 0,2)`; trả về độ sáng cũ để trả lại sau.
    static func dimScreen() -> CGFloat? {
        guard let screen else { return nil }
        let previous = screen.brightness
        screen.brightness = min(previous, dimmedBrightness)
        return previous
    }

    static func restoreScreen(to brightness: CGFloat?) {
        guard let brightness, let screen else { return }
        screen.brightness = brightness
    }

    static func setKeepAwake(_ keepAwake: Bool) {
        UIApplication.shared.isIdleTimerDisabled = keepAwake
    }

    /// Độ dời của đồng hồ theo phút (−8…+8 điểm mỗi chiều), cố định trong một phút, đổi giả ngẫu nhiên mỗi phút.
    nonisolated static func burnInShift(forMinute minute: Int) -> CGSize {
        var state = UInt64(truncatingIfNeeded: minute) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        state ^= state >> 29
        state = state &* 0xBF58_476D_1CE4_E5B9
        state ^= state >> 32
        let x = Int(state % 17) - 8
        let y = Int((state >> 20) % 17) - 8
        return CGSize(width: CGFloat(x), height: CGFloat(y))
    }
}
