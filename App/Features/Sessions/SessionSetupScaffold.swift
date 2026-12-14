// Khung chung của bốn sheet thiết lập phiên (docs/02 mục 4.18, 6.5): tiêu đề + "Xong", nội dung cuộn, nút "Bắt đầu" ở chân.
// Bắt đầu khi đang có phiên khác: hỏi "Kết thúc phiên … đang chạy?" rồi `cancelSession()` (R-SES-1).

import SwiftUI

struct SessionSetupScaffold<Content: View>: View {
    @EnvironmentObject private var model: AppModel

    let title: String
    var isStartEnabled: Bool = true
    /// Dòng giải thích dưới nút khi nút tắt (vd mix trống).
    var disabledNote: String?
    let onClose: () -> Void
    let onStart: () -> Void
    @ViewBuilder var content: () -> Content

    @State private var confirmReplace = false

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        content()
                    }
                    .padding(.horizontal, NoizeSpacing.screen)
                    .padding(.bottom, NoizeSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                footer
            }
        }
        .confirmationDialog("Kết thúc phiên “\(model.session?.title ?? "")” đang chạy?",
                            isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Kết thúc và bắt đầu", role: .destructive) {
                model.cancelSession()
                onStart()
            }
            Button("Hủy", role: .cancel) {}
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .noizeFont(.title2)
                .foregroundStyle(NoizeColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                NoizeHaptics.tap()
                onClose()
            } label: {
                Text("Xong")
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(NoizeColor.accent)
                    .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.top, NoizeSpacing.md)
    }

    private var footer: some View {
        VStack(spacing: NoizeSpacing.xs) {
            if !isStartEnabled, let disabledNote {
                Text(disabledNote)
                    .noizeFont(.caption)
                    .foregroundStyle(NoizeColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            SessionPrimaryButton(title: "Bắt đầu", isEnabled: isStartEnabled) {
                if model.session != nil {
                    confirmReplace = true
                } else {
                    onStart()
                }
            }
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.top, NoizeSpacing.sm)
        .padding(.bottom, NoizeSpacing.md)
    }
}
