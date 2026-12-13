// LayerChip (docs/02 mục 4.4): chip một lớp trong hàng "ĐANG PHÁT" ở tab Nghe. `ModelLayerChip` nối AppModel.

import SwiftUI
import NoizeCore

struct LayerChip: View {
    var title: String
    var symbol: String
    var fallbackSymbol: String
    var categoryID: String
    var volume: Double
    var muted: Bool = false
    var onOpen: () -> Void
    var onToggleMute: () -> Void
    var onRemove: () -> Void

    private var color: Color { NoizeColor.category(categoryID) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button {
            NoizeHaptics.tap()
            onOpen()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(color.opacity(0.16))
                    if muted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: NoizeSize.layerIcon)).foregroundStyle(color)
                    } else {
                        SymbolImage(name: symbol, fallback: fallbackSymbol)
                            .font(.system(size: NoizeSize.layerIcon)).foregroundStyle(color)
                    }
                }
                .frame(width: NoizeSize.layerIconCircle, height: NoizeSize.layerIconCircle)
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).noizeFont(.callout).lineLimit(1).foregroundStyle(NoizeColor.textPrimary)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NoizeColor.track)
                            Capsule().fill(color).frame(width: proxy.size.width * CGFloat(min(1, max(0, volume))))
                        }
                    }
                    .frame(height: 3)
                }
                Text(NoizeFormat.percent(volume))
                    .noizeFont(.caption).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(minWidth: 150, minHeight: 56)
            .background(shape.fill(NoizeColor.surface))
            .overlay(shape.strokeBorder(NoizeColor.border, lineWidth: 1))
            .opacity(muted ? 0.5 : 1)
            .contentShape(shape)
        }
        .buttonStyle(NoizePressStyle())
        .contextMenu {
            Button(muted ? "Bật tiếng" : "Tắt tiếng") { onToggleMute() }
            Button("Bỏ lớp", role: .destructive) { onRemove() }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(NoizeFormat.percent(volume)), \(muted ? "đã tắt tiếng" : "đang phát")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: muted ? "Bật tiếng" : "Tắt tiếng") { onToggleMute() }
        .accessibilityAction(named: "Bỏ lớp") { onRemove() }
    }
}

struct ModelLayerChip: View {
    @EnvironmentObject private var model: AppModel
    let layer: LayerState
    var onOpen: () -> Void

    var body: some View {
        let look = model.appearance(for: layer)
        LayerChip(
            title: model.displayName(for: layer), symbol: look.symbol, fallbackSymbol: look.fallbackSymbol,
            categoryID: look.categoryID, volume: layer.volume, muted: layer.muted,
            onOpen: onOpen,
            onToggleMute: { model.updateLayer(id: layer.id) { $0.muted.toggle() } },
            onRemove: { model.removeLayer(id: layer.id) })
    }
}

struct LayerChip_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            HStack {
                LayerChip(title: "Nâu", symbol: "waveform", fallbackSymbol: "waveform", categoryID: "noise", volume: 0.8, onOpen: {}, onToggleMute: {}, onRemove: {})
                LayerChip(title: "Mưa nhẹ", symbol: "cloud.rain", fallbackSymbol: "cloud", categoryID: "rain", volume: 0.4, muted: true, onOpen: {}, onToggleMute: {}, onRemove: {})
            }
            .padding(20).background(AppBackground())
            LayerChip(title: "Nâu", symbol: "waveform", fallbackSymbol: "waveform", categoryID: "noise", volume: 0.8, onOpen: {}, onToggleMute: {}, onRemove: {})
                .padding(20).background(AppBackground()).preferredColorScheme(.light)
        }
    }
}
