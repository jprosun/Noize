// Bề mặt thanh nổi (thanh tab, khay trộn, mini player, toast) theo docs/02 mục 3.6:
// vật liệu mờ + surfaceFloating, viền 1 pt, bóng. Giảm độ trong suốt: nền đặc.

import SwiftUI

private struct NoizeFloatingSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        content
            .background {
                if reduceTransparency {
                    shape.fill(NoizeColor.surfaceSolid)
                } else {
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(NoizeColor.surfaceFloating)
                    }
                }
            }
            .overlay(shape.strokeBorder(NoizeColor.border, lineWidth: 1))
            .shadow(color: isDark ? Color(hex: "#00000059") : Color(hex: "#1C20331F"),
                    radius: isDark ? 15 : 12, x: 0, y: isDark ? 10 : 6)
    }
}

extension View {
    /// Nền thanh nổi bo `cornerRadius`.
    func noizeFloatingSurface(cornerRadius: CGFloat) -> some View {
        modifier(NoizeFloatingSurface(cornerRadius: cornerRadius))
    }
}
