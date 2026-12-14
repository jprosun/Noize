// Kích thước và vùng an toàn của khung chứa một view, đo bằng lớp phủ ẩn (GeometryReader + PreferenceKey).
// Dùng để tính chiều cao tối đa của khay trộn (60% màn hình). Không đọc UIApplication/cửa sổ trong `body`.

import SwiftUI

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
