// Hàng điều khiển của Màn hình ngủ (docs/02 mục 6.6): phát/dừng 64, "+15 phút", thoát. Mọi chữ và biểu tượng màu `sleepRed`.

import SwiftUI

struct SleepScreenControls: View {
    var isPlaying: Bool
    /// "+15 phút" chỉ có khi đang có hẹn giờ ngủ.
    var showsExtend: Bool
    var onToggle: () -> Void
    var onExtend: () -> Void
    var onExit: () -> Void

    private let tint = NoizeColor.sleepRed
    private let slotWidth: CGFloat = 96

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if showsExtend {
                    Button(action: onExtend) {
                        Text("+15 phút")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tint.opacity(0.75))
                            .padding(.horizontal, 14)
                            .frame(minHeight: NoizeSize.hitTarget)
                            .overlay(Capsule().strokeBorder(tint.opacity(0.3), lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Thêm 15 phút")
                } else {
                    Color.clear.frame(height: NoizeSize.hitTarget)
                }
            }
            .frame(width: slotWidth)

            Button(action: onToggle) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(tint.opacity(0.75))
                    .frame(width: 64, height: 64)
                    .overlay(Circle().strokeBorder(tint.opacity(0.5), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát")

            Button(action: onExit) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint.opacity(0.75))
                    .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                    .overlay(Circle().strokeBorder(tint.opacity(0.3), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thoát")
            .frame(width: slotWidth)
        }
    }
}

struct SleepScreenControls_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 24) {
            SleepScreenControls(isPlaying: true, showsExtend: true, onToggle: {}, onExtend: {}, onExit: {})
            SleepScreenControls(isPlaying: false, showsExtend: false, onToggle: {}, onExtend: {}, onExit: {})
        }
        .padding(20)
        .background(Color.black)
    }
}
