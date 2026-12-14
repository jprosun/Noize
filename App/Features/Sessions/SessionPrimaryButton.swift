// Nút chính cao 52, bo 14, nền `accent` (docs/02 mục 6.5). Dùng ở sheet thiết lập, màn chạy phiên, Lần đầu mở.

import SwiftUI

struct SessionPrimaryButton: View {
    let title: String
    var systemImage: String?
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            guard isEnabled else { return }
            NoizeHaptics.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 16, weight: .semibold))
                }
                Text(title).noizeFont(.headline).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(NoizeColor.onAccent)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.accent))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous))
        }
        .buttonStyle(NoizePressStyle())
        .disabled(!isEnabled)
        .accessibilityAddTraits(.isButton)
    }
}

/// Nút phụ: chữ màu, không nền, vùng chạm 44.
struct SessionTextButton: View {
    let title: String
    var color: Color = NoizeColor.textSecondary
    let action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            Text(title)
                .noizeFont(.bodyStrong)
                .foregroundStyle(color)
                .padding(.horizontal, NoizeSpacing.md)
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(NoizePressStyle())
    }
}

struct SessionPrimaryButton_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 12) {
            SessionPrimaryButton(title: "Bắt đầu") {}
            SessionPrimaryButton(title: "Tạm dừng", systemImage: "pause.fill") {}
            SessionPrimaryButton(title: "Bắt đầu", isEnabled: false) {}
            SessionTextButton(title: "Kết thúc") {}
        }
        .padding(20)
        .background(AppBackground())
    }
}
