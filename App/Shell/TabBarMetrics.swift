// Số đo thanh tab nổi và đệm dưới cho nội dung từng tab (docs/02 mục 5): chiều cao thanh tab + 12, cộng 58 + 12 nếu mini player đang hiện.
//
// Thanh tab và mini player nổi lên trên TabView (overlay) nên không chiếm chỗ. RootView đặt `\.tabContentInset` cho từng tab,
// và nội dung cuộn của tab gọi `.noizeTabBottomInset()` ở cuối (hoặc đọc `@Environment(\.tabContentInset)` cho List) để mục cuối dừng
// ở trên thanh, còn nội dung vẫn cuộn xuống dưới thanh nổi. Không dùng `safeAreaInset` cho từng tab: trong TabView nó làm lộ nền đen ở đáy.
// Tab Âm thanh chỉ cộng thêm chiều cao khay trộn đang mở.

import SwiftUI

enum TabBarMetrics {
    /// Khoảng hở giữa đáy thanh tab nổi và đáy vùng an toàn: 4 khi máy có thanh vuốt home (`homeInset` > 0), 12 khi không.
    static func barBottomGap(homeInset: CGFloat) -> CGFloat { homeInset > 0 ? 4 : 12 }

    /// Khoảng hở giữa thanh tab (hoặc mini player) và nội dung phía trên.
    static let breathing: CGFloat = 12

    /// Khoảng phải chừa dưới nội dung một tab, tính từ đáy vùng an toàn của máy.
    /// `homeInset` lấy từ `GeometryProxy.safeAreaInsets.bottom` ở RootView (không đọc UIApplication trong `body`: làm RootView ngừng cập nhật).
    static func contentInset(homeInset: CGFloat, showsMiniPlayer: Bool) -> CGFloat {
        var inset = barBottomGap(homeInset: homeInset) + NoizeSize.tabBarHeight + breathing
        if showsMiniPlayer { inset += NoizeSize.miniPlayerHeight + breathing }
        return inset
    }
}

private struct TabContentInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Đệm dưới (pt) nội dung tab cần chừa cho thanh tab nổi và mini player; 0 khi thanh tab ẩn (bàn phím mở) hoặc ngoài tab.
    var tabContentInset: CGFloat {
        get { self[TabContentInsetKey.self] }
        set { self[TabContentInsetKey.self] = newValue }
    }
}

private struct TabBottomInset: ViewModifier {
    @Environment(\.tabContentInset) private var inset

    func body(content: Content) -> some View {
        content
            .padding(.bottom, inset)
            .noizeAnimation(NoizeMotion.panel, value: inset)
    }
}

extension View {
    /// Cộng đệm dưới bằng `\.tabContentInset`. Gọi ở cuối nội dung cuộn của tab (trong ScrollView).
    func noizeTabBottomInset() -> some View {
        modifier(TabBottomInset())
    }
}
