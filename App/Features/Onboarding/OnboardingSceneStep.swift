// Bước 2 của Lần đầu mở: chọn bộ âm khởi đầu (docs/02 mục 6.9). Chạm thẻ để chọn và nghe ngay.

import SwiftUI
import NoizeCore

struct OnboardingSceneStep: View {
    @EnvironmentObject private var model: AppModel

    let scenes: [ScenePreset]
    let selectedSceneID: String?
    let onSelect: (ScenePreset) -> Void

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
                Text("Chọn bộ âm khởi đầu")
                    .noizeFont(.title1)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Chạm để nghe thử. Bạn có thể đổi bộ khác bất cứ lúc nào.")
                    .noizeFont(.body)
                    .foregroundStyle(NoizeColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if scenes.isEmpty {
                    Text("Chưa có bộ âm nào cho các mục đã chọn. Bạn vẫn có thể bắt đầu và chọn trong tab Nghe.")
                        .noizeFont(.body)
                        .foregroundStyle(NoizeColor.textSecondary)
                        .padding(.top, NoizeSpacing.md)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(scenes) { scene in
                            SceneCard(scene: scene, size: .regular,
                                      isActive: scene.id == selectedSceneID,
                                      summary: summary(of: scene)) {
                                onSelect(scene)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.top, NoizeSpacing.md)
                }
            }
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.top, NoizeSpacing.sm)
            .padding(.bottom, NoizeSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summary(of scene: ScenePreset) -> String {
        NoizeFormat.layerSummary(names: scene.layers.map { model.catalog.sound($0.sound)?.name ?? $0.sound })
    }
}

struct OnboardingSceneStep_Previews: PreviewProvider {
    static var previews: some View {
        let scenes = Array(PreviewData.scenes.prefix(4))
        OnboardingSceneStep(scenes: scenes, selectedSceneID: scenes.first?.id) { _ in }
            .environmentObject(PreviewData.model(.empty))
            .background(AppBackground())
    }
}
