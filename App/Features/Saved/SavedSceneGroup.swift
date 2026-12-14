// Một nhóm gợi ý theo mục đích ở tab Đã lưu (docs/02 mục 6.7 điểm 3): tên nhóm `headline` rồi hàng SceneCard cỡ thường cuộn ngang.

import SwiftUI
import NoizeCore

struct SavedSceneGroup: View {
    let title: String
    let scenes: [ScenePreset]

    var body: some View {
        VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
            Text(title)
                .noizeFont(.headline)
                .foregroundStyle(NoizeColor.textPrimary)
                .padding(.horizontal, NoizeSpacing.screen)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NoizeSpacing.sm) {
                    ForEach(scenes) { scene in
                        ModelSceneCard(scene: scene, size: .regular)
                    }
                }
                // Đệm 3 pt để vòng "đang dùng" nhô ra 2 pt không bị cắt.
                .padding(.vertical, 3)
                .padding(.horizontal, NoizeSpacing.screen)
            }
        }
        .padding(.top, NoizeSpacing.md)
    }
}

struct SavedSceneGroup_Previews: PreviewProvider {
    static var previews: some View {
        let scenes = PreviewData.scenes
        SavedSceneGroup(title: "Ngủ", scenes: Array(scenes.prefix(4)))
            .environmentObject(PreviewData.model(.empty))
            .padding(.vertical, 20)
            .background(AppBackground())
    }
}
