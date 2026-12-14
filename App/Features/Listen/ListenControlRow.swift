// Hàng điều khiển cuối tab Nghe (docs/02 mục 6.1 điểm 6): hẹn giờ · âm lượng tổng · Màn hình ngủ.
// Từ Dynamic Type accessibility1 trở lên xếp thành hai dòng (âm lượng một dòng, hai nút tròn một dòng).

import SwiftUI

struct ListenControlRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var onTimer: () -> Void

    private var usesTwoLines: Bool { dynamicTypeSize >= .accessibility1 }

    /// Giây còn lại của phiên ngủ đang chạy; nil khi không có phiên ngủ.
    private var sleepRemaining: Double? {
        guard let session = model.session, session.kind == .sleep else { return nil }
        return session.remainingSeconds
    }

    private var timerCaption: String? {
        guard let remaining = sleepRemaining else { return nil }
        return "\(ListenText.remainingMinutes(remaining))'"
    }

    private var timerValue: String {
        guard let remaining = sleepRemaining else { return "Chưa hẹn" }
        return "Còn \(NoizeFormat.spokenDuration(remaining))"
    }

    var body: some View {
        if usesTwoLines {
            VStack(spacing: NoizeSpacing.sm) {
                volumeCapsule
                HStack {
                    timerButton
                    Spacer(minLength: NoizeSpacing.md)
                    moonButton
                }
            }
        } else {
            HStack(spacing: NoizeSpacing.sm) {
                timerButton
                volumeCapsule
                moonButton
            }
        }
    }

    private var timerButton: some View {
        ListenRoundButton(symbol: "timer", caption: timerCaption,
                          accessibilityLabel: "Hẹn giờ ngủ", accessibilityValue: timerValue,
                          accessibilityHint: "Mở bảng hẹn giờ", action: onTimer)
            .accessibilityIdentifier("listen.timer")
    }

    private var moonButton: some View {
        ListenRoundButton(symbol: "moon.zzz", accessibilityLabel: "Màn hình ngủ",
                          accessibilityHint: "Mở màn hình tối để ngủ") {
            model.isSleepScreenPresented = true
        }
        .accessibilityIdentifier("listen.sleepScreen")
    }

    private var volumeCapsule: some View {
        let volume = Binding<Double>(
            get: { model.mix.masterVolume },
            set: { model.setMasterVolume($0) })
        return HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 18))
                .foregroundStyle(NoizeColor.textSecondary)
                .accessibilityHidden(true)
            NoizeSlider(value: volume, range: 0...1, step: 0.01,
                        detents: stride(from: 0.1, through: 0.9, by: 0.1).map { $0 },
                        accessibilityLabel: "Âm lượng tổng",
                        valueText: { NoizeFormat.percent($0) })
                .accessibilityIdentifier("listen.volume")
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 18))
                .foregroundStyle(NoizeColor.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(height: NoizeSize.roundButtonLarge)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(NoizeColor.surface))
        .overlay(Capsule().strokeBorder(NoizeColor.border, lineWidth: 1))
    }
}

struct ListenControlRow_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ListenControlRow(onTimer: {})
                .environmentObject(PreviewData.model(.threeLayersSleep))
                .padding(20)
                .background(AppBackground())
            ListenControlRow(onTimer: {})
                .environmentObject(PreviewData.model(.empty))
                .padding(20)
                .background(AppBackground())
                .environment(\.dynamicTypeSize, .accessibility1)
                .preferredColorScheme(.light)
        }
    }
}
