// Đầu sheet chuẩn (docs/02 mục 4.18): tiêu đề `title2` căn trái, nút chữ `accent` bên phải ("Xong" hoặc "Hủy").
// Dùng chung cho các sheet của noize-ui-listen (Hẹn giờ ngủ, chỉnh lớp, Lưu mix).

import SwiftUI

struct ListenSheetHeader: View {
    var title: String
    var trailingTitle: String = "Xong"
    var onTrailing: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .noizeFont(.title2)
                .foregroundStyle(NoizeColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: NoizeSpacing.sm)
            Button {
                NoizeHaptics.tap()
                onTrailing()
            } label: {
                Text(trailingTitle)
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(NoizeColor.accent)
                    .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, NoizeSpacing.lg)
    }
}

struct ListenSheetHeader_Previews: PreviewProvider {
    static var previews: some View {
        ListenSheetHeader(title: "Hẹn giờ ngủ") {}
            .padding(.horizontal, NoizeSpacing.screen)
            .background(AppBackground())
    }
}
