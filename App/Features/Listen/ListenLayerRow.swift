// Hàng "ĐANG PHÁT" ở tab Nghe (docs/02 mục 6.1 điểm 4): LayerChip cuộn ngang theo thứ tự `mix.layers`, cuối hàng là chip "+" sang tab Âm thanh.

import SwiftUI
import NoizeCore

struct ListenLayerRow: View {
    @EnvironmentObject private var model: AppModel
    var onOpenLayer: (UUID) -> Void
    var onAdd: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoizeSpacing.gutter) {
                ForEach(model.mix.layers) { layer in
                    ModelLayerChip(layer: layer) { onOpenLayer(layer.id) }
                }
                addChip
            }
            .padding(.horizontal, NoizeSpacing.screen)
        }
        .padding(.horizontal, -NoizeSpacing.screen)
    }

    private var addChip: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            NoizeHaptics.tap()
            onAdd()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(NoizeColor.textSecondary)
                .frame(width: 56, height: 56)
                .background(shape.fill(NoizeColor.surface))
                .overlay(shape.strokeBorder(NoizeColor.border, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(NoizePressStyle())
        .accessibilityLabel("Thêm âm")
        .accessibilityHint("Mở tab Âm thanh")
    }
}

struct ListenLayerRow_Previews: PreviewProvider {
    static var previews: some View {
        ListenLayerRow(onOpenLayer: { _ in }, onAdd: {})
            .environmentObject(PreviewData.model(.threeLayersSleep))
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.vertical, 20)
            .background(AppBackground())
    }
}
