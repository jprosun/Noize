// ButtonStyle: thu nhỏ 0,96 khi nhấn (`NoizeMotion.press`). Dùng: `.buttonStyle(NoizePressStyle())`.

import SwiftUI

struct NoizePressStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(NoizeMotion.press, value: configuration.isPressed)
    }
}
