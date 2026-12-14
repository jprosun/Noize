// Chủ sở hữu: lead. Rung khi đổi pha Pomodoro, thiền (R-SES-4). Người gọi kiểm `settings.haptics` trước.
// Rung bài thở do SessionRunView lo (docs/CONTRACT-CHANGES.md), không ở đây.

import UIKit

@MainActor
enum SessionHaptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)

    /// Đổi pha Pomodoro, thiền: rung nhẹ.
    static func phaseChanged() {
        light.impactOccurred()
    }
}
