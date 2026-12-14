// Đệm dưới cho nội dung tab (docs/02 mục 5): thanh tab nổi cao 66 + 12 pt hở, cộng mini player 58 + 12 nếu đang hiện.
// Thanh tab và mini player đặt bằng `safeAreaInset` ở RootView nhưng vùng an toàn đó không chắc truyền xuống nội dung từng tab,
// nên đo phần vùng an toàn dưới đã có (ngoài thanh vuốt home) và chỉ bù phần còn thiếu.

import UIKit

@MainActor
enum ListenTabInset {
    /// Khoảng đệm dưới cần thêm. `measuredSafeBottom` là `GeometryProxy.safeAreaInsets.bottom` đo được trong tab.
    static func bottomPadding(measuredSafeBottom: CGFloat, showsMiniPlayer: Bool) -> CGFloat {
        let deviceBottom = windowBottomInset
        let barGap: CGFloat = deviceBottom > 0 ? 4 : 12            // khớp FloatingTabBar
        var needed = NoizeSize.tabBarHeight + barGap + NoizeSpacing.sm
        if showsMiniPlayer { needed += NoizeSize.miniPlayerHeight + NoizeSpacing.sm }
        let alreadyInset = max(0, measuredSafeBottom - deviceBottom)
        return max(0, needed - alreadyInset)
    }

    private static var windowBottomInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows }
            .flatMap { $0 }
            .first { $0.isKeyWindow }?
            .safeAreaInsets.bottom ?? 0
    }
}
