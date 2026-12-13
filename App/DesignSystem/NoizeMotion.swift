// Chuyển động (docs/02 mục 3.7).

import SwiftUI

enum NoizeMotion {
    static let press = Animation.easeOut(duration: 0.15)
    static let standard = Animation.easeInOut(duration: 0.25)
    static let panel = Animation.spring(response: 0.35, dampingFraction: 0.85)
    static let screen = Animation.easeInOut(duration: 0.3)
    static let toastIn = Animation.easeOut(duration: 0.25)
    static let toastOut = Animation.easeIn(duration: 0.2)
    static let breathe = Animation.easeInOut(duration: 4).repeatForever(autoreverses: true)
    /// Màn hình ngủ, màn thiền: điều khiển tự ẩn sau 10 giây, mờ 0,3 giây.
    static let controlsAutoHideDelay: TimeInterval = 10
    static let controlsAutoHideFade = Animation.easeOut(duration: 0.3)
    /// Thay mọi chuyển cảnh khi bật Giảm chuyển động.
    static let reduced = Animation.easeInOut(duration: 0.2)
}

private struct NoizeAnimationModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? NoizeMotion.reduced : animation, value: value)
    }
}

extension View {
    /// `.animation(_, value:)` nhưng chuyển thành mờ dần 0,2 giây khi bật Giảm chuyển động.
    func noizeAnimation<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(NoizeAnimationModifier(animation: animation, value: value))
    }
}
