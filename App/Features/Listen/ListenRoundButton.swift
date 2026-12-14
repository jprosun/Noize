// Nút tròn của tab Nghe (bánh răng 40, hẹn giờ 48, Màn hình ngủ 48): nền surface, viền border, vùng chạm tối thiểu 44.

import SwiftUI

struct ListenRoundButton: View {
    var symbol: String
    var diameter: CGFloat = NoizeSize.roundButtonLarge
    var iconSize: CGFloat = 18
    /// Nhãn nhỏ dưới biểu tượng (vd "42'" số phút còn lại của hẹn giờ).
    var caption: String?
    var accessibilityLabel: String
    var accessibilityValue: String = ""
    var accessibilityHint: String = ""
    var action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            ZStack {
                Circle().fill(NoizeColor.surface)
                Circle().strokeBorder(NoizeColor.border, lineWidth: 1)
                VStack(spacing: 0) {
                    Image(systemName: symbol)
                        .font(.system(size: caption == nil ? iconSize : iconSize - 2))
                        .foregroundStyle(NoizeColor.textPrimary)
                    if let caption {
                        Text(caption)
                            .noizeFont(.caption)
                            .monospacedDigit()
                            .foregroundStyle(NoizeColor.accent)
                    }
                }
            }
            .frame(width: diameter, height: diameter)
            .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget)
            .contentShape(Circle())
        }
        .buttonStyle(NoizePressStyle())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(accessibilityHint)
    }
}

struct ListenRoundButton_Previews: PreviewProvider {
    static var previews: some View {
        HStack(spacing: 16) {
            ListenRoundButton(symbol: "gearshape", diameter: NoizeSize.roundButton, accessibilityLabel: "Cài đặt") {}
            ListenRoundButton(symbol: "timer", caption: "42'", accessibilityLabel: "Hẹn giờ ngủ") {}
            ListenRoundButton(symbol: "moon.zzz", accessibilityLabel: "Màn hình ngủ") {}
        }
        .padding(20)
        .background(AppBackground())
    }
}
