// Các mảnh giao diện dùng chung cho sheet của Âm thanh, Mixer, Tần số (chưa có sheet chuẩn ở DesignSystem).

import SwiftUI

/// Nút chữ "Xong" ở đầu sheet (docs/02 mục 4.18).
struct MixerSheetDoneButton: View {
    var action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            Text("Xong")
                .noizeFont(.bodyStrong)
                .foregroundStyle(NoizeColor.accent)
                .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Nút tròn 40 với biểu tượng; `isOn` tô nền nhấn.
struct MixerRoundButton: View {
    var symbol: String
    var label: String
    var isOn = false
    var tint: Color = NoizeColor.textPrimary
    var action: () -> Void

    var body: some View {
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            MixerRoundIcon(symbol: symbol, isOn: isOn, tint: tint)
        }
        .buttonStyle(NoizePressStyle())
        .accessibilityLabel(label)
    }
}

/// Phần hình của nút tròn, dùng được làm nhãn của `ConfirmButton`.
struct MixerRoundIcon: View {
    var symbol: String
    var isOn = false
    var tint: Color = NoizeColor.textPrimary

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(isOn ? NoizeColor.onAccent : tint)
            .frame(width: NoizeSize.roundButton, height: NoizeSize.roundButton)
            .background(Circle().fill(isOn ? NoizeColor.accent : NoizeColor.surface))
            .overlay(Circle().strokeBorder(NoizeColor.border, lineWidth: isOn ? 0 : 1))
            .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget)
            .contentShape(Rectangle())
    }
}

/// Băng cảnh báo nhỏ: biểu tượng + chữ màu `warning`, nền `warning` mờ.
struct MixerWarningBanner: View {
    var text: String
    var symbol = "exclamationmark.triangle"

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
            Text(text).noizeFont(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(NoizeColor.warning)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).fill(NoizeColor.warning.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: NoizeRadius.field, style: .continuous).strokeBorder(NoizeColor.warning.opacity(0.3), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
