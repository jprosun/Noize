// Trạng thái rỗng của tab Đã lưu (docs/02 mục 6.7 điểm 2).

import SwiftUI

struct SavedEmptyView: View {
    var onOpenLibrary: () -> Void

    var body: some View {
        VStack(spacing: NoizeSpacing.xs) {
            Image(systemName: "bookmark")
                .font(.system(size: 44))
                .foregroundStyle(NoizeColor.textSecondary)
                .accessibilityHidden(true)
            Text("Chưa có mix nào")
                .noizeFont(.headline)
                .foregroundStyle(NoizeColor.textPrimary)
            Text("Trộn âm bạn thích rồi bấm Lưu mix để dùng lại.")
                .noizeFont(.body)
                .foregroundStyle(NoizeColor.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                NoizeHaptics.tap()
                onOpenLibrary()
            } label: {
                Text("Mở Âm thanh")
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(NoizeColor.accent)
                    .padding(.horizontal, NoizeSpacing.lg)
                    .frame(minHeight: NoizeSize.hitTarget)
                    .overlay(Capsule().strokeBorder(NoizeColor.accent, lineWidth: 1.5))
                    .contentShape(Capsule())
            }
            .buttonStyle(NoizePressStyle())
            .padding(.top, NoizeSpacing.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, NoizeSpacing.lg)
        .accessibilityElement(children: .contain)
    }
}

struct SavedEmptyView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SavedEmptyView {}.padding(20).background(AppBackground())
            SavedEmptyView {}.padding(20).background(AppBackground()).preferredColorScheme(.light)
        }
    }
}
