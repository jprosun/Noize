// Chỗ thanh tab nổi chiếm ở đáy màn hình. docs/02 mục 5 đòi mọi tab cộng đệm dưới = chiều cao thanh tab + 12.
// Kiểm trên máy ảo: tab không nhận vùng an toàn của thanh tab nổi (chỉ có vùng an toàn của máy), nên mỗi tab tự đệm
// `scrollPadding` (đã trừ vùng an toàn đo được); khay trộn đặt tuyệt đối từ đáy màn hình (`barTopFromScreenBottom`).

import SwiftUI
import UIKit

enum TabBarClearance {
    /// Khoảng đệm giữa nội dung và đỉnh thanh tab (docs/02 mục 5).
    static let gap: CGFloat = 12
    /// Chiều cao mini player cộng khoảng cách tới thanh tab (docs/02 mục 4.10).
    static let miniPlayer: CGFloat = NoizeSize.miniPlayerHeight + 12

    private static var deviceBottomInset: CGFloat {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.windows }
            .flatMap { $0 }
            .first { $0.isKeyWindow }
        return window?.safeAreaInsets.bottom ?? 0
    }

    /// Khoảng từ mép dưới màn hình tới đỉnh thanh tab nổi (theo FloatingTabBar: cao 66, cách đáy 4 hoặc 12).
    static var barTopFromScreenBottom: CGFloat {
        let inset = deviceBottomInset
        return inset + (inset > 0 ? 4 : 12) + NoizeSize.tabBarHeight
    }

    /// Đệm dưới cho nội dung cuộn: chừa thanh tab, khoảng đệm, và `extra` (khay trộn, mini player...).
    /// `safeAreaBottom` là vùng an toàn dưới mà khung cuộn đã tự chừa (đo bằng `trackContainerMetrics`, không gắn
    /// `safeAreaInset` của chính mình vào đó); nếu RootView truyền chỗ thanh tab xuống thì phần đó được trừ, không đệm hai lần.
    static func scrollPadding(extra: CGFloat = 0, safeAreaBottom: CGFloat) -> CGFloat {
        max(NoizeSpacing.md, barTopFromScreenBottom + gap + extra - safeAreaBottom)
    }
}

/// Kích thước và vùng an toàn của khung chứa một tab, đo bằng `trackContainerMetrics`.
struct ContainerMetrics: Equatable {
    var size = CGSize(width: 375, height: 667)
    var safeTop: CGFloat = 0
    var safeBottom: CGFloat = 0

    /// Chiều cao màn hình (khung chứa cộng vùng an toàn trên và dưới).
    var screenHeight: CGFloat { size.height + safeTop + safeBottom }
}

private struct ContainerMetricsKey: PreferenceKey {
    static var defaultValue = ContainerMetrics()
    static func reduce(value: inout ContainerMetrics, nextValue: () -> ContainerMetrics) {
        value = nextValue()
    }
}

extension View {
    /// Đo khung chứa bằng lớp phủ ẩn rồi ghi vào `metrics`. Dùng thay cho GeometryReader bọc cả màn
    /// để các thuộc tính @AppStorage, @SceneStorage của màn vẫn cập nhật bình thường.
    func trackContainerMetrics(_ metrics: Binding<ContainerMetrics>) -> some View {
        // Dùng overlay (không dùng background): nền bỏ qua vùng an toàn nên sẽ đo ra 0.
        overlay(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: ContainerMetricsKey.self,
                    value: ContainerMetrics(size: proxy.size,
                                            safeTop: proxy.safeAreaInsets.top,
                                            safeBottom: proxy.safeAreaInsets.bottom))
            }
            .allowsHitTesting(false)
        )
        .onPreferenceChange(ContainerMetricsKey.self) { newValue in
            if metrics.wrappedValue != newValue { metrics.wrappedValue = newValue }
        }
    }
}
