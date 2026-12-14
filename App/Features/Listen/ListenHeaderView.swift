// Đầu tab Nghe (docs/02 mục 6.1 điểm 1): dòng ngày, lời chào theo giờ, nút bánh răng mở Cài đặt.

import SwiftUI

struct ListenHeaderView: View {
    var onSettings: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(alignment: .center, spacing: NoizeSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(NoizeFormat.dateLine(context.date))
                        .noizeFont(.eyebrow)
                        .foregroundStyle(NoizeColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(ListenText.greeting(at: context.date))
                        .noizeFont(.title1)
                        .foregroundStyle(NoizeColor.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: NoizeSpacing.xs)
                ListenRoundButton(symbol: "gearshape", diameter: NoizeSize.roundButton,
                                  accessibilityLabel: "Cài đặt", action: onSettings)
            }
        }
    }
}

struct ListenHeaderView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ListenHeaderView {}.padding(20).background(AppBackground())
            ListenHeaderView {}.padding(20).background(AppBackground()).preferredColorScheme(.light)
        }
    }
}
