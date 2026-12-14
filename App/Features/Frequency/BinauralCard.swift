// Thẻ "Binaural" (docs/02 mục 6.4 bước 6, docs/01 F06): 5 mẫu Delta–Gamma, thanh "Nhịp" 0,5–40 Hz, "Tần số nền" 100–500 Hz.
// Mô tả trung lập: cần tai nghe; không hứa tác dụng chữa bệnh.

import SwiftUI
import NoizeCore

struct BinauralCard: View {
    @EnvironmentObject private var model: AppModel
    var onHint: (SoundHint) -> Void

    private struct Preset: Hashable {
        let soundID: String
        let title: String
    }

    private static let presets = [
        Preset(soundID: "binaural_delta", title: "Delta 2"),
        Preset(soundID: "binaural_theta", title: "Theta 6"),
        Preset(soundID: "binaural_alpha", title: "Alpha 10"),
        Preset(soundID: "binaural_beta", title: "Beta 18"),
        Preset(soundID: "binaural_gamma", title: "Gamma 40")
    ]

    private var layer: LayerState? { FrequencyTone.binauralLayer(in: model) }
    private var beat: Double { layer.map { FrequencyTone.value("beatHz", of: $0, in: model) } ?? 10 }
    private var carrier: Double { layer.map { FrequencyTone.value("carrierHz", of: $0, in: model) } ?? 200 }

    var body: some View {
        FrequencyCard(title: "Binaural") {
            MixerWarningBanner(text: "Cần tai nghe", symbol: "headphones")
            ChipFlowLayout(spacing: 8) {
                ForEach(Self.presets, id: \.self) { preset in
                    FilterChip(title: preset.title, isSelected: isSelected(preset)) { tap(preset) }
                }
            }
            if layer != nil && !model.isHeadphoneRoute {
                Text("Đang ra loa ngoài: hiệu ứng binaural sẽ không có.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.warning)
            }
            controls
                .opacity(layer == nil ? 0.45 : 1)
                .allowsHitTesting(layer != nil)
            if layer == nil {
                Text("Chọn một mẫu để bắt đầu.")
                    .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: NoizeSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Nhịp").noizeFont(.bodyStrong).foregroundStyle(NoizeColor.textPrimary)
                Spacer(minLength: 8)
                Text(NoizeFormat.hz(beat)).noizeFont(.caption).monospacedDigit().foregroundStyle(NoizeColor.textSecondary)
            }
            NoizeSlider(value: Binding(get: { beat }, set: { newValue in
                            if let layer { FrequencyTone.setBeat(newValue, on: layer, model: model) }
                        }),
                        range: 0.5...40, step: 0.1, tint: NoizeColor.category("frequency"), isCompact: true,
                        accessibilityLabel: "Nhịp", valueText: { NoizeFormat.hz($0) })
            Text("Tần số nền").noizeFont(.bodyStrong).foregroundStyle(NoizeColor.textPrimary)
                .padding(.top, NoizeSpacing.xxs)
            HzStepper(value: Binding(get: { carrier }, set: { newValue in
                          if let layer, let hint = FrequencyTone.setCarrier(newValue, on: layer, model: model) { onHint(hint) }
                      }),
                      range: 100...500, fineStep: 1, onClamp: { model.toast = $0 })
        }
    }

    /// Chip sáng khi lớp có đúng âm đó và nhịp chưa bị chỉnh khác giá trị gốc.
    private func isSelected(_ preset: Preset) -> Bool {
        guard let sound = model.catalog.sound(preset.soundID),
              let active = FrequencyTone.layer(soundID: preset.soundID, in: model) else { return false }
        guard let edited = active.params["beatHz"] else { return true }
        return abs(edited - (sound.params["beatHz"] ?? edited)) < 0.001
    }

    private func tap(_ preset: Preset) {
        if model.isActive(soundID: preset.soundID) {
            // Chạm lại mẫu đang chọn: nếu nhịp đã chỉnh thì trả về mẫu gốc, không thì bỏ lớp.
            guard let active = FrequencyTone.layer(soundID: preset.soundID, in: model) else { return }
            if isSelected(preset) {
                model.removeLayer(id: active.id)
            } else {
                model.replaceLayer(id: active.id, with: preset.soundID)
            }
            return
        }
        if let current = layer {
            model.replaceLayer(id: current.id, with: preset.soundID)
        } else {
            model.addLayer(soundID: preset.soundID)
        }
        if model.isActive(soundID: preset.soundID),
           let sound = model.catalog.sound(preset.soundID),
           let hint = SoundHintCenter.hint(afterAdding: sound, model: model) {
            onHint(hint)
        }
    }
}
