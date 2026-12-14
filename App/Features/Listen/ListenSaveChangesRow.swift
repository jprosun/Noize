// Hàng lưu dưới tên mix ở tab Nghe (docs/02 mục 6.1 điểm 3b): chỉ hiện khi mix đang chỉnh bắt nguồn từ một mix đã lưu và đã bị sửa.
// "Lưu thay đổi" ghi đè mix đã lưu (`model.overwriteSaved(id:)`); "Lưu thành mix mới" mở `SaveMixSheet(mode: .new)`.
// Từ cỡ chữ lớn hai nút tự xếp thành hai dòng (ViewThatFits).

import SwiftUI

struct ListenSaveChangesRow: View {
    @EnvironmentObject private var model: AppModel
    var onSaveAsNew: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NoizeSpacing.xs) { buttons }
            VStack(spacing: NoizeSpacing.xxs) { buttons }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var buttons: some View {
        if let saved = model.sourceSavedMix {
            pill("Lưu thay đổi", filled: true) {
                NoizeHaptics.success()
                model.overwriteSaved(id: saved.id)
            }
            .accessibilityLabel("Lưu thay đổi vào “\(saved.name)”")
            .accessibilityHint("Ghi các chỉnh sửa vào mix đã lưu")
            .accessibilityIdentifier("listen.saveChanges")
        }
        pill("Lưu thành mix mới", filled: false) {
            NoizeHaptics.tap()
            onSaveAsNew()
        }
        .accessibilityHint("Mở bảng đặt tên để lưu thành một mix riêng")
        .accessibilityIdentifier("listen.saveAsNew")
    }

    /// Capsule cao 36 trong vùng chạm 44. `filled`: nền `accent`; còn lại chỉ có viền.
    private func pill(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .noizeFont(.callout)
                .foregroundStyle(filled ? NoizeColor.onAccent : NoizeColor.accent)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .background(Capsule().fill(filled ? NoizeColor.accent : Color.clear))
                .overlay(Capsule().strokeBorder(NoizeColor.accent, lineWidth: 1.5))
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Capsule())
        }
        .buttonStyle(NoizePressStyle())
    }
}

struct ListenSaveChangesRow_Previews: PreviewProvider {
    private static func editedModel() -> AppModel {
        let model = PreviewData.model(.savedMixes)
        if let saved = model.savedMixes.first {
            model.applySaved(saved, autoplay: false)
            if let layer = model.mix.layers.first { model.setLayerVolume(id: layer.id, volume: 0.3) }
        }
        return model
    }

    static var previews: some View {
        Group {
            ListenSaveChangesRow(onSaveAsNew: {})
                .environmentObject(editedModel())
                .padding(20)
                .background(AppBackground())
            ListenSaveChangesRow(onSaveAsNew: {})
                .environmentObject(editedModel())
                .padding(20)
                .background(AppBackground())
                .environment(\.dynamicTypeSize, .accessibility2)
                .preferredColorScheme(.light)
        }
    }
}
