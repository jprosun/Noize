// SectionHeader (docs/02 mục 4.12): nhãn mục VIẾT HOA, tùy chọn nút chữ bên phải ("Xem tất cả").

import SwiftUI

struct SectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .noizeFont(.sectionLabel)
                .foregroundStyle(NoizeColor.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button {
                    NoizeHaptics.tap()
                    action()
                } label: {
                    Text(actionTitle)
                        .noizeFont(.callout)
                        .foregroundStyle(NoizeColor.accent)
                        .frame(minHeight: NoizeSize.hitTarget - 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, NoizeSpacing.lg)
        .padding(.bottom, NoizeSpacing.gutter)
    }
}

struct SectionHeader_Previews: PreviewProvider {
    static var previews: some View {
        VStack(spacing: 0) {
            SectionHeader("Đang phát")
            SectionHeader("Bộ nhanh", actionTitle: "Xem tất cả") {}
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .background(AppBackground())
    }
}
