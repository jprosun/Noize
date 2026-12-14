// Thẻ "Âm đơn tần" (docs/02 mục 6.4 bước 6): công tắc thêm/bỏ lớp `pure_tone`, HzStepper 20–20 000 Hz, âm lượng, "Chỉnh lớp".

import SwiftUI
import NoizeCore

struct PureToneCard: View {
    @EnvironmentObject private var model: AppModel
    var onHint: (SoundHint) -> Void
    var onOpenLayer: (UUID) -> Void

    /// Tần số giữ lại khi chưa có lớp (chỉnh được trước khi bật).
    @State private var idleHz = 432.0

    private static let soundID = "pure_tone"
    private var layer: LayerState? { FrequencyTone.layer(soundID: Self.soundID, in: model) }
    private var hz: Double { layer.map { FrequencyTone.value("carrierHz", of: $0, in: model) } ?? idleHz }

    var body: some View {
        FrequencyCard(title: "Âm đơn tần") {
            FrequencyLayerToggle(label: "Âm đơn tần", isOn: toggleBinding)
        } content: {
            HzStepper(value: Binding(get: { hz }, set: setHz), range: 20...20_000, fineStep: 1,
                      onClamp: { model.toast = $0 })
            volumeRow
            if hz > 8_000 {
                Text("Âm rất cao, hãy để âm lượng nhỏ.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.warning)
            } else if hz < 40 {
                Text("Loa điện thoại khó phát âm rất trầm; nên dùng tai nghe.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            }
        }
    }

    private var volumeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 14)).foregroundStyle(NoizeColor.textSecondary)
                .accessibilityHidden(true)
            NoizeSlider(value: Binding(get: { layer?.volume ?? defaultVolume },
                                       set: { if let layer { model.setLayerVolume(id: layer.id, volume: $0) } }),
                        range: 0...LayerVolumeLimit.frequencyMaximum, step: 0.01,
                        tint: NoizeColor.category("frequency"), isCompact: true,
                        accessibilityLabel: "Âm lượng âm đơn tần", valueText: { NoizeFormat.percent($0) })
                .allowsHitTesting(layer != nil)
            Button {
                if let layer { onOpenLayer(layer.id) }
            } label: {
                Text("Chỉnh lớp")
                    .noizeFont(.callout).foregroundStyle(NoizeColor.accent)
                    .frame(minHeight: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(layer == nil)
        }
        .opacity(layer == nil ? 0.45 : 1)
    }

    private var defaultVolume: Double { model.catalog.sound(Self.soundID)?.defaultVolume ?? 0.15 }

    private var toggleBinding: Binding<Bool> {
        Binding(get: { layer != nil }, set: { isOn in
            if isOn {
                guard model.addLayer(soundID: Self.soundID, params: ["carrierHz": idleHz]) != nil else { return }
                if let sound = model.catalog.sound(Self.soundID),
                   let hint = SoundHintCenter.hint(afterAdding: sound, model: model) {
                    onHint(hint)
                }
            } else if let layer {
                idleHz = FrequencyTone.value("carrierHz", of: layer, in: model)
                model.removeLayer(id: layer.id)
            }
        })
    }

    private func setHz(_ value: Double) {
        if let layer {
            if let hint = FrequencyTone.setCarrier(value, on: layer, model: model) { onHint(hint) }
        } else {
            idleHz = value
        }
    }
}
