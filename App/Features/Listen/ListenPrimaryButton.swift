// Nút chính của sheet (docs/02 mục 6.1 và 6.7): cao 52, bo 14, nền `accent`, chữ `onAccent`. Tắt thì mờ 0,4.

import SwiftUI

struct ListenPrimaryButton: View {
    var title: String
    var isEnabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            Text(title)
                .noizeFont(.bodyStrong)
                .foregroundStyle(NoizeColor.onAccent)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.accent))
                .contentShape(Rectangle())
        }
        .buttonStyle(NoizePressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

struct ListenPrimaryButton_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 12) {
            ListenPrimaryButton(title: "Bắt đầu hẹn giờ") {}
            ListenPrimaryButton(title: "Bắt đầu hẹn giờ", isEnabled: false) {}
        }
        .padding(20)
        .background(AppBackground())
    }
}
