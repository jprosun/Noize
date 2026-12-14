// MixerTray (docs/02 mục 6.2 bước 6): khay trộn nổi ở tab Âm thanh.
// Thu gọn cao 64: "Đang trộn", "n/8 lớp", tối đa 4 vòng biểu tượng chồng nhau, nút phát/dừng, mũi tên.
// Mở rộng (cao tối đa 60% màn hình): danh sách LayerRow cuộn được, chân khay có "Lưu mix" và "Xóa hết".

import SwiftUI
import NoizeCore

struct MixerTray: View {
    @EnvironmentObject private var model: AppModel
    @Binding var isExpanded: Bool
    /// Chiều cao tối đa khi mở rộng (nơi đặt khay tính = 60% màn hình).
    var maxExpandedHeight: CGFloat
    var onOpenLayer: (UUID) -> Void
    var onSave: () -> Void

    private static let headerHeight: CGFloat = 64
    private static let footerHeight: CGFloat = 56
    private static let rowHeight: CGFloat = 51

    private var layers: [LayerState] { model.mix.layers }

    /// Chiều cao khay: thu gọn 64; mở rộng vừa đủ danh sách, tối đa `maxExpandedHeight`.
    static func height(layerCount: Int, isExpanded: Bool, maxExpandedHeight: CGFloat) -> CGFloat {
        guard isExpanded else { return headerHeight }
        let wanted = headerHeight + CGFloat(layerCount) * rowHeight + footerHeight + 8
        return min(maxExpandedHeight, wanted)
    }

    private var currentHeight: CGFloat {
        Self.height(layerCount: layers.count, isExpanded: isExpanded, maxExpandedHeight: maxExpandedHeight)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isExpanded {
                list
                footer
            }
        }
        .frame(height: currentHeight, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: NoizeRadius.tray, style: .continuous))
        .noizeFloatingSurface(cornerRadius: NoizeRadius.tray)
        .padding(.horizontal, 14)
        .noizeAnimation(NoizeMotion.panel, value: isExpanded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
    }

    // MARK: Đầu khay

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                toggleExpanded()
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Đang trộn").noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary).lineLimit(1)
                        Text("\(layers.count)/\(MixState.maxLayers) lớp")
                            .noizeFont(.body).foregroundStyle(NoizeColor.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !isExpanded { iconStack }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Đang trộn, \(layers.count) trên \(MixState.maxLayers) lớp")
            .accessibilityIdentifier("tray.header")
            .accessibilityHint(isExpanded ? "Chạm hai lần để thu gọn khay" : "Chạm hai lần để mở rộng khay")

            Button {
                NoizeHaptics.tap()
                model.togglePlay()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(NoizeColor.onAccent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(NoizeColor.accent))
                    .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NoizePressStyle())
            .accessibilityLabel(model.isPlaying ? "Tạm dừng" : "Phát")

            Button {
                toggleExpanded()
            } label: {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NoizeColor.textSecondary)
                    .frame(width: 32, height: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Thu gọn khay" : "Mở rộng khay")
            .accessibilityIdentifier("tray.toggle")
        }
        .padding(.horizontal, 16)
        .frame(height: Self.headerHeight)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { drag in
                    let predicted = drag.predictedEndTranslation.height
                    if drag.translation.height < -40 || predicted < -80 {
                        setExpanded(true)
                    } else if drag.translation.height > 40 || predicted > 80 {
                        setExpanded(false)
                    }
                }
        )
    }

    private var iconStack: some View {
        HStack(spacing: -8) {
            ForEach(Array(layers.prefix(4).enumerated()), id: \.element.id) { index, layer in
                let look = model.appearance(for: layer)
                ZStack {
                    Circle().fill(NoizeColor.surfaceDot)
                    Circle().fill(look.color.opacity(0.2))
                    SymbolImage(name: look.symbol, fallback: look.fallbackSymbol)
                        .font(.system(size: 11)).foregroundStyle(look.color)
                }
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(NoizeColor.border, lineWidth: 1))
                .zIndex(Double(4 - index))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Danh sách và chân khay

    private var list: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(layers) { layer in
                    let look = model.appearance(for: layer)
                    let limit = LayerVolumeLimit.maximum(for: model.sound(for: layer))
                    LayerRow(
                        title: model.displayName(for: layer), symbol: look.symbol, fallbackSymbol: look.fallbackSymbol,
                        categoryID: look.categoryID, volume: layer.volume,
                        onVolumeChange: { model.setLayerVolume(id: layer.id, volume: min($0, limit)) },
                        onOpen: { onOpenLayer(layer.id) },
                        onRemove: { model.removeLayer(id: layer.id) })
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                NoizeHaptics.tap()
                onSave()
            } label: {
                Text("Lưu mix")
                    .noizeFont(.bodyStrong).foregroundStyle(NoizeColor.accent)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .overlay(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous)
                        .strokeBorder(NoizeColor.accent, lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(NoizePressStyle())
            .accessibilityIdentifier("tray.save")

            ConfirmButton(dialogTitle: "Bỏ hết các lớp?", confirmLabel: "Bỏ hết") {
                model.clearMix()
            } label: {
                Text("Xóa hết")
                    .noizeFont(.bodyStrong).foregroundStyle(NoizeColor.error)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 16)
        .frame(height: Self.footerHeight)
    }

    // MARK: Mở rộng, thu gọn

    private func toggleExpanded() {
        NoizeHaptics.tap()
        setExpanded(!isExpanded)
    }

    private func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded else { return }
        withAnimation(NoizeMotion.panel) { isExpanded = expanded }
    }
}

struct MixerTray_Previews: PreviewProvider {
    private struct Demo: View {
        @State var expanded: Bool
        var body: some View {
            VStack {
                Spacer()
                MixerTray(isExpanded: $expanded, maxExpandedHeight: 360, onOpenLayer: { _ in }, onSave: {})
                    .padding(.bottom, 12)
            }
            .background(AppBackground().ignoresSafeArea())
        }
    }

    static var previews: some View {
        Group {
            Demo(expanded: false).environmentObject(PreviewData.model(.threeLayersSleep))
            Demo(expanded: true).environmentObject(PreviewData.model(.eightLayers))
            Demo(expanded: true).environmentObject(PreviewData.model(.threeLayersSleep)).preferredColorScheme(.light)
        }
    }
}
