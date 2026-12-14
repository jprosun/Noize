// Bước 3 của Lần đầu mở: ba mẹo nhỏ (docs/02 mục 6.9).

import SwiftUI

struct OnboardingTipsStep: View {
    private struct Tip: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    private let tips = [
        Tip(symbol: "lock.fill", title: "Phát cả khi khóa máy",
            detail: "Khóa màn hình, Noize vẫn phát. Điều khiển ngay trên màn hình khóa."),
        Tip(symbol: "timer", title: "Hẹn giờ ngủ",
            detail: "Âm nhỏ dần rồi tắt, không làm bạn giật mình."),
        Tip(symbol: "square.grid.2x2", title: "Tự trộn âm",
            detail: "Thêm tới 8 lớp và chỉnh Hz cho từng lớp.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoizeSpacing.lg) {
                Text("Vài mẹo nhỏ")
                    .noizeFont(.title1)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(tips) { tip in
                    HStack(alignment: .top, spacing: NoizeSpacing.md) {
                        Image(systemName: tip.symbol)
                            .font(.system(size: 28))
                            .foregroundStyle(NoizeColor.accent)
                            .frame(width: 40)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tip.title)
                                .noizeFont(.headline)
                                .foregroundStyle(NoizeColor.textPrimary)
                            Text(tip.detail)
                                .noizeFont(.body)
                                .foregroundStyle(NoizeColor.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.top, NoizeSpacing.sm)
            .padding(.bottom, NoizeSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct OnboardingTipsStep_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            OnboardingTipsStep().background(AppBackground())
            OnboardingTipsStep().background(AppBackground()).preferredColorScheme(.light)
        }
    }
}
