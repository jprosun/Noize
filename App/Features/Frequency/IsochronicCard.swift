// Thẻ "Isochronic" (docs/02 mục 6.4 bước 6): công tắc thêm/bỏ `isochronic_alpha`, "Nhịp" 0,5–40 Hz, "Tần số nền" 100–1 000 Hz.

import SwiftUI
import NoizeCore

struct IsochronicCard: View {
    @EnvironmentObject private var model: AppModel
    var onHint: (SoundHint) -> Void

    private static let soundID = "isochronic_alpha"
    private var layer: LayerState? { FrequencyTone.layer(soundID: Self.soundID, in: model) }
    private var beat: Double { layer.map { FrequencyTone.value("beatHz", of: $0, in: model) } ?? 10 }
    private var carrier: Double { layer.map { FrequencyTone.value("carrierHz", of: $0, in: model) } ?? 220 }

    var body: some View {
        FrequencyCard(title: "Isochronic") {
            FrequencyLayerToggle(label: "Isochronic", isOn: toggleBinding)
        } content: {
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
                          range: 100...1_000, fineStep: 1, onClamp: { model.toast = $0 })
            }
            .opacity(layer == nil ? 0.45 : 1)
            .allowsHitTesting(layer != nil)
            Text("Không cần tai nghe.")
                .noizeFont(.caption).foregroundStyle(NoizeColor.textSecondary)
        }
    }

    private var toggleBinding: Binding<Bool> {
        Binding(get: { layer != nil }, set: { _ in
            if let hint = SoundHintCenter.toggleLayer(soundID: Self.soundID, model: model) { onHint(hint) }
        })
    }
}
