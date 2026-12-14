// Nhãn mục "ĐANG PHÁT" của tab Nghe (docs/02 mục 6.1 điểm 4). Khi mix đang chỉnh bắt nguồn từ một mix đã lưu và đã bị sửa
// (`mix.sourceID == "saved:<id>"`, `mix.isEdited == true`) cùng hàng có hai nút lưu:
//   - "Lưu thay đổi": `model.overwriteSaved(id:)` ghi đè mix đã lưu.
//   - "Lưu mới" (VoiceOver: "Lưu thành mix mới"): mở `SaveMixSheet(mode: .new)`.
// Hai nút nằm trong chính hàng nhãn và chiếm đúng chiều cao của `SectionHeader` thường, nên tab Nghe không cao thêm
// và `ViewThatFits` của ListenView vẫn chọn bố cục như lúc chưa có nút. Từ cỡ chữ trợ năng, hai nút xuống một dòng riêng
// (lúc đó trang đã cuộn được).

import SwiftUI

struct ListenLayersHeader: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var onSaveAsNew: () -> Void

    var body: some View {
        if !model.isEditingSavedMix {
            SectionHeader("Đang phát")
        } else if dynamicTypeSize >= .accessibility1 {
            VStack(spacing: 0) {
                SectionHeader("Đang phát")
                VStack(spacing: NoizeSpacing.xxs) { actions(isInline: false) }
                    .frame(maxWidth: .infinity)
            }
        } else {
            // Cao đúng bằng SectionHeader thường (đệm trên 20 + chữ 12 pt + đệm dưới 10 ≈ 44): nút cao 30, đệm 10 và 4.
            HStack(spacing: NoizeSpacing.xs) {
                Text("Đang phát".uppercased())
                    .noizeFont(.sectionLabel)
                    .foregroundStyle(NoizeColor.textSecondary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: NoizeSpacing.xs)
                actions(isInline: true)
            }
            .padding(.top, 10)
            .padding(.bottom, 4)
        }
    }

    @ViewBuilder private func actions(isInline: Bool) -> some View {
        if let saved = model.sourceSavedMix {
            SavePill(title: "Lưu thay đổi", isFilled: true, isInline: isInline) {
                NoizeHaptics.success()
                model.overwriteSaved(id: saved.id)
            }
            .accessibilityLabel("Lưu thay đổi vào “\(saved.name)”")
            .accessibilityHint("Ghi các chỉnh sửa vào mix đã lưu")
            .accessibilityIdentifier("listen.saveChanges")
        }
        SavePill(title: isInline ? "Lưu mới" : "Lưu thành mix mới", isFilled: false, isInline: isInline) {
            NoizeHaptics.tap()
            onSaveAsNew()
        }
        .accessibilityLabel("Lưu thành mix mới")
        .accessibilityHint("Mở bảng đặt tên để lưu thành một mix riêng")
        .accessibilityIdentifier("listen.saveAsNew")
    }
}

/// Capsule lưu. `isInline`: cao 30 trong hàng nhãn, vùng chạm vẫn 44 (đệm âm giữ chiều cao bố cục 30); không thì cao 36 trong vùng chạm 44.
private struct SavePill: View {
    var title: String
    var isFilled: Bool
    var isInline: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(NoizePressStyle())
        // Nút nhỏ trong hàng nhãn: không cho cỡ chữ lớn đẩy nút tràn khỏi hàng.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder private var label: some View {
        let text = Text(title)
            .noizeFont(.callout)
            .foregroundStyle(isFilled ? NoizeColor.onAccent : NoizeColor.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, isInline ? 12 : 16)
            .frame(height: isInline ? 30 : 36)
            .background(Capsule().fill(isFilled ? NoizeColor.accent : Color.clear))
            .overlay(Capsule().strokeBorder(NoizeColor.accent, lineWidth: 1.5))
        if isInline {
            text
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .padding(.vertical, -7)
        } else {
            text
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Capsule())
        }
    }
}

struct ListenLayersHeader_Previews: PreviewProvider {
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
            ListenLayersHeader(onSaveAsNew: {})
                .environmentObject(editedModel())
                .padding(.horizontal, NoizeSpacing.screen)
                .background(AppBackground())
            ListenLayersHeader(onSaveAsNew: {})
                .environmentObject(PreviewData.model(.threeLayersSleep))
                .padding(.horizontal, NoizeSpacing.screen)
                .background(AppBackground())
                .preferredColorScheme(.light)
            ListenLayersHeader(onSaveAsNew: {})
                .environmentObject(editedModel())
                .padding(.horizontal, NoizeSpacing.screen)
                .background(AppBackground())
                .environment(\.dynamicTypeSize, .accessibility2)
        }
    }
}
