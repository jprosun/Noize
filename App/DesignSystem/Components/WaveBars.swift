// Cột sóng nhỏ (docs/02 mục 3.7): 3 hoặc 5 cột chạy theo hình sin lệch pha, biên độ 40–100%.
// Giảm chuyển động hoặc `isAnimating == false`: đứng yên ở 60%.

import SwiftUI

struct WaveBars: View {
    var color: Color
    var count: Int = 3
    var barWidth: CGFloat = 2.5
    var maxHeight: CGFloat = 11
    var spacing: CGFloat = 2
    var isAnimating: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let animated = isAnimating && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !animated)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: barWidth, height: maxHeight * fraction(index: index, time: time, animated: animated))
                }
            }
            .frame(height: maxHeight)
        }
        .accessibilityHidden(true)
    }

    private func fraction(index: Int, time: TimeInterval, animated: Bool) -> CGFloat {
        guard animated else { return 0.6 }
        let phase = Double(index) * 1.7
        let wave = sin(time * (3.0 + Double(index) * 0.7) + phase)   // −1…1
        return CGFloat(0.7 + 0.3 * wave)                              // 0,4…1,0
    }
}

struct WaveBars_Previews: PreviewProvider {
    static var previews: some View {
        HStack(spacing: 24) {
            WaveBars(color: NoizeColor.playing, count: 3)
            WaveBars(color: NoizeColor.playing, count: 5, barWidth: 3, maxHeight: 18)
            WaveBars(color: NoizeColor.playing, count: 5, barWidth: 3, maxHeight: 18, isAnimating: false)
        }
        .padding()
        .background(AppBackground())
    }
}
