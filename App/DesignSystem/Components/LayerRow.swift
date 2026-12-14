// LayerRow (docs/02 mục 4.5): hàng điều chỉnh âm lượng một lớp trong khay trộn. `ModelLayerRow` nối AppModel.

import SwiftUI
import NoizeCore

struct LayerRow: View {
    var title: String
    var symbol: String
    var fallbackSymbol: String
    var categoryID: String
    var volume: Double
    var onVolumeChange: (Double) -> Void
    var onOpen: () -> Void
    var onRemove: () -> Void

    private var color: Color { NoizeColor.category(categoryID) }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                NoizeHaptics.tap()
                onOpen()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(color.opacity(0.16))
                        SymbolImage(name: symbol, fallback: fallbackSymbol)
                            .font(.system(size: NoizeSize.layerIcon)).foregroundStyle(color)
                    }
                    .frame(width: NoizeSize.layerIconCircle, height: NoizeSize.layerIconCircle)
                    Text(title)
                        .noizeFont(.callout).lineLimit(2).truncationMode(.tail)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(NoizeColor.textPrimary)
                        .frame(width: 96, alignment: .leading)
                }
                .frame(minHeight: NoizeSize.hitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chỉnh lớp \(title)")

            NoizeSlider(value: Binding(get: { volume }, set: { onVolumeChange($0) }),
                        range: 0...1, step: 0.01, tint: color, isCompact: true,
                        accessibilityLabel: "Âm lượng \(title)", valueText: { NoizeFormat.percent($0) })

            Text(NoizeFormat.percent(volume))
                .noizeFont(.caption).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
                .frame(width: 40, alignment: .trailing)

            Button {
                NoizeHaptics.tap()
                onRemove()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16)).foregroundStyle(NoizeColor.textSecondary)
                    .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bỏ lớp \(title)")
        }
        .frame(minHeight: 47)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

struct ModelLayerRow: View {
    @EnvironmentObject private var model: AppModel
    let layer: LayerState
    var onOpen: () -> Void

    var body: some View {
        let look = model.appearance(for: layer)
        LayerRow(
            title: model.displayName(for: layer), symbol: look.symbol, fallbackSymbol: look.fallbackSymbol,
            categoryID: look.categoryID, volume: layer.volume,
            onVolumeChange: { model.setLayerVolume(id: layer.id, volume: $0) },
            onOpen: onOpen,
            onRemove: { model.removeLayer(id: layer.id) })
    }
}

struct LayerRow_Previews: PreviewProvider {
    private struct Demo: View {
        @State private var volume = 0.8
        var body: some View {
            VStack {
                LayerRow(title: "Nâu", symbol: "waveform", fallbackSymbol: "waveform", categoryID: "noise",
                         volume: volume, onVolumeChange: { volume = $0 }, onOpen: {}, onRemove: {})
                LayerRow(title: "Mưa nhẹ", symbol: "cloud.rain", fallbackSymbol: "cloud", categoryID: "rain",
                         volume: 0.4, onVolumeChange: { _ in }, onOpen: {}, onRemove: {})
            }
            .padding(.horizontal, 12)
            .background(AppBackground())
        }
    }

    static var previews: some View {
        Group {
            Demo().preferredColorScheme(.dark)
            Demo().preferredColorScheme(.light)
        }
    }
}
