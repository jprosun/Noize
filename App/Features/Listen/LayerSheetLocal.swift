// Bảng chỉnh lớp tối giản của tab Nghe (âm lượng, tắt tiếng, bỏ lớp).
// TODO(contract): bảng đầy đủ `LayerSheet` thuộc noize-ui-library (docs/02 mục 6.3). Khi lead merge nhánh đó thì thay
// `LayerSheetLocal(layerID:)` trong ListenView bằng `LayerSheet`; xem docs/progress/noize-ui-listen.md.

import SwiftUI
import NoizeCore

struct LayerSheetLocal: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let layerID: UUID

    private var layer: LayerState? { model.mix.layers.first { $0.id == layerID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let layer {
                content(layer)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppBackground().ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onChange(of: layer == nil) { gone in
            if gone { dismiss() }
        }
    }

    private func content(_ layer: LayerState) -> some View {
        let look = model.appearance(for: layer)
        let name = model.displayName(for: layer)
        let groupName = layer.importedID != nil ? "Âm của bạn" : (model.catalog.category(look.categoryID)?.name ?? "")
        let volume = Binding<Double>(
            get: { model.mix.layers.first { $0.id == layerID }?.volume ?? layer.volume },
            set: { model.setLayerVolume(id: layerID, volume: $0) })
        return VStack(alignment: .leading, spacing: NoizeSpacing.md) {
            ListenSheetHeader(title: "Chỉnh lớp") { dismiss() }
            HStack(spacing: NoizeSpacing.sm) {
                ZStack {
                    Circle().fill(look.color.opacity(0.16))
                    SymbolImage(name: look.symbol, fallback: look.fallbackSymbol)
                        .font(.system(size: 22))
                        .foregroundStyle(look.color)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary).lineLimit(1)
                    Text(groupName).noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
                }
                Spacer(minLength: 0)
            }
            GlassCard {
                VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
                    HStack {
                        Text("Âm lượng").noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary)
                        Spacer()
                        Text(NoizeFormat.percent(volume.wrappedValue))
                            .noizeFont(.bodyStrong).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
                    }
                    NoizeSlider(value: volume, range: 0...1, step: 0.01,
                                detents: stride(from: 0.1, through: 0.9, by: 0.1).map { $0 },
                                tint: look.color, accessibilityLabel: "Âm lượng \(name)",
                                valueText: { NoizeFormat.percent($0) })
                }
            }
            HStack(spacing: NoizeSpacing.sm) {
                Button {
                    NoizeHaptics.tap()
                    model.updateLayer(id: layerID) { $0.muted.toggle() }
                } label: {
                    Label(layer.muted ? "Bật tiếng" : "Tắt tiếng",
                          systemImage: layer.muted ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .noizeFont(.bodyStrong)
                        .foregroundStyle(NoizeColor.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: NoizeSize.hitTarget)
                        .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.surface))
                        .overlay(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous)
                            .strokeBorder(NoizeColor.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoizePressStyle())
                ConfirmButton(dialogTitle: "Bỏ lớp \(name)?", confirmLabel: "Bỏ lớp") {
                    model.removeLayer(id: layerID)
                    dismiss()
                } label: {
                    Label("Bỏ lớp", systemImage: "trash")
                        .noizeFont(.bodyStrong)
                        .foregroundStyle(NoizeColor.error)
                        .frame(maxWidth: .infinity, minHeight: NoizeSize.hitTarget)
                        .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.surface))
                        .overlay(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous)
                            .strokeBorder(NoizeColor.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoizeSpacing.screen)
    }
}

struct LayerSheetLocal_Previews: PreviewProvider {
    static var previews: some View {
        let model = PreviewData.model(.threeLayersSleep)
        if let layer = model.mix.layers.first {
            LayerSheetLocal(layerID: layer.id).environmentObject(model)
        }
    }
}
