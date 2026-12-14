// Hàng "BỘ NHANH" ở tab Nghe (docs/02 mục 6.1 điểm 5): 12 SceneCard gọn cuộn ngang, bộ theo mục đích đã chọn lên trước.

import SwiftUI

struct ListenSceneRow: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoizeSpacing.gutter) {
                ForEach(ListenText.quickScenes(from: model.scenes, purposes: model.settings.purposes)) { scene in
                    ModelSceneCard(scene: scene, size: .compact)
                }
            }
            // Đệm 3 pt để vòng "đang dùng" (nhô ra 2 pt) không bị cắt.
            .padding(.vertical, 3)
            .padding(.horizontal, NoizeSpacing.screen)
        }
        .padding(.horizontal, -NoizeSpacing.screen)
    }
}

struct ListenSceneRow_Previews: PreviewProvider {
    static var previews: some View {
        ListenSceneRow()
            .environmentObject(PreviewData.model(.empty))
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.vertical, 20)
            .background(AppBackground())
    }
}
