// Thành phần chung của các thẻ "Âm tần số" (docs/02 mục 6.4 bước 6): khung thẻ, tìm lớp theo âm, ghi tham số.

import SwiftUI
import NoizeCore

/// Khung thẻ: tiêu đề `headline`, phần phải tùy chọn (công tắc...), nội dung bên dưới.
struct FrequencyCard<Trailing: View, Content: View>: View {
    let title: String
    let trailing: () -> Trailing
    let content: () -> Content

    init(title: String, @ViewBuilder trailing: @escaping () -> Trailing, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: NoizeSpacing.sm) {
                HStack(alignment: .center) {
                    Text(title).noizeFont(.headline).foregroundStyle(NoizeColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    trailing()
                }
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension FrequencyCard where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

/// Công tắc bật tắt một lớp tần số, màu `playing`.
struct FrequencyLayerToggle: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(label, isOn: $isOn)
            .labelsHidden()
            .tint(NoizeColor.playing)
            .frame(minHeight: NoizeSize.hitTarget)
            .accessibilityLabel(label)
    }
}

/// Giá trị đang hiện của một lớp tần số và các thao tác ghi tham số có kẹp, có lời nhắc.
@MainActor
enum FrequencyTone {
    static func layer(soundID: String, in model: AppModel) -> LayerState? {
        model.mix.layers.first { $0.soundID == soundID }
    }

    /// Lớp binaural đầu tiên trong mix (âm engine `tone`, biến thể `binaural`).
    static func binauralLayer(in model: AppModel) -> LayerState? {
        model.mix.layers.first { layer in
            guard let sound = model.catalog.sound(layer.soundID) else { return false }
            return sound.engine == "tone" && sound.variant == "binaural"
        }
    }

    /// Tham số đang hiệu lực của lớp (ghi đè → âm → mặc định engine).
    static func value(_ key: String, of layer: LayerState, in model: AppModel) -> Double {
        guard let sound = model.catalog.sound(layer.soundID) else { return layer.params[key] ?? 0 }
        return model.catalog.resolvedParams(for: sound, overrides: layer.params)[key] ?? 0
    }

    /// Đặt tần số nền; trả lời nhắc "âm cao" nếu vừa vượt 8 000 Hz.
    static func setCarrier(_ hz: Double, on layer: LayerState, model: AppModel) -> SoundHint? {
        let old = value("carrierHz", of: layer, in: model)
        model.setLayerParameter(id: layer.id, key: "carrierHz", value: hz)
        // Nhịp không được lớn hơn nửa tần số nền.
        let beat = value("beatHz", of: layer, in: model)
        if let sound = model.catalog.sound(layer.soundID), sound.variant != "pure", beat > hz / 2 {
            model.setLayerParameter(id: layer.id, key: "beatHz", value: hz / 2)
        }
        return SoundHintCenter.hint(carrierFrom: old, to: hz, model: model)
    }

    /// Đặt nhịp, kẹp tối đa nửa tần số nền (báo bằng toast).
    static func setBeat(_ hz: Double, on layer: LayerState, model: AppModel) {
        let limit = value("carrierHz", of: layer, in: model) / 2
        var beat = hz
        if beat > limit {
            beat = limit
            model.toast = "Đã đưa về giới hạn cho phép: \(NoizeFormat.hz(limit))"
        }
        model.setLayerParameter(id: layer.id, key: "beatHz", value: beat)
    }
}
