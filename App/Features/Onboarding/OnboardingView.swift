// View chờ do noize-ui-system tạo ở Đợt 1. Từ Đợt 2 file này thuộc noize-ui-sessions: thay toàn bộ nội dung.

import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            VStack(spacing: 24) {
                Text("Chào mừng đến Noize")
                    .noizeFont(.title1)
                    .foregroundStyle(NoizeColor.textPrimary)
                Button {
                    model.completeOnboarding(purposes: [], startScene: nil)
                } label: {
                    Text("Bắt đầu")
                        .noizeFont(.headline)
                        .foregroundStyle(NoizeColor.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous).fill(NoizeColor.accent))
                }
                .buttonStyle(NoizePressStyle())
                .padding(.horizontal, NoizeSpacing.screen)
            }
        }
    }
}

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingView().environmentObject(PreviewData.model(.empty))
    }
}
