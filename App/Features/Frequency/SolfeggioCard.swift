// Thẻ "Solfeggio" (docs/02 mục 6.4 bước 6): 9 hàng 174–963 Hz, mỗi hàng một công tắc thêm/bỏ `solfeggio_<hz>`.

import SwiftUI
import NoizeCore

struct SolfeggioCard: View {
    @EnvironmentObject private var model: AppModel
    var onHint: (SoundHint) -> Void

    private static let frequencies = [174, 285, 396, 417, 528, 639, 741, 852, 963]

    var body: some View {
        FrequencyCard(title: "Solfeggio") {
            VStack(spacing: 0) {
                ForEach(Array(Self.frequencies.enumerated()), id: \.element) { index, hz in
                    if index > 0 { Divider().overlay(NoizeColor.border) }
                    row(hz: hz)
                }
            }
        }
    }

    private func row(hz: Int) -> some View {
        let soundID = "solfeggio_\(hz)"
        return HStack {
            Text("\(hz) Hz")
                .noizeFont(.bodyStrong).monospacedDigit().foregroundStyle(NoizeColor.textPrimary)
            Spacer(minLength: 8)
            FrequencyLayerToggle(label: "Solfeggio \(hz) Hz", isOn: Binding(
                get: { model.isActive(soundID: soundID) },
                set: { _ in
                    if let hint = SoundHintCenter.toggleLayer(soundID: soundID, model: model) { onHint(hint) }
                }))
        }
        .frame(minHeight: NoizeSize.hitTarget)
    }
}
