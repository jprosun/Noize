// Sheet "Hẹn giờ ngủ" mở từ nút đồng hồ ở tab Nghe (docs/02 mục 6.1, F09).
// Chưa có phiên: chọn phút + thời gian nhỏ dần rồi "Bắt đầu hẹn giờ". Đang có phiên ngủ: hiện giờ còn lại, "Thêm 15 phút", "Hủy hẹn giờ".

import SwiftUI
import NoizeCore

struct QuickSleepTimerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var minutes: Int
    @State private var fadeSeconds: Int
    @State private var confirmReplace = false

    static let minuteChoices = [15, 30, 45, 60, 90, 120, 480]
    static let fadeChoices = [10, 60, 180, 300, 600]

    /// `initialMinutes` mặc định 45; `initialFadeSeconds` lấy từ `settings.defaultFadeOutSeconds`. Giá trị lạ được kéo về lựa chọn gần nhất.
    init(initialMinutes: Int = 45, initialFadeSeconds: Int = 60) {
        _minutes = State(initialValue: Self.minuteChoices.contains(initialMinutes) ? initialMinutes : 45)
        let nearest = Self.fadeChoices.min { abs($0 - initialFadeSeconds) < abs($1 - initialFadeSeconds) } ?? 60
        _fadeSeconds = State(initialValue: nearest)
    }

    private var sleepSession: SessionSnapshot? {
        guard let session = model.session, session.kind == .sleep else { return nil }
        return session
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ListenSheetHeader(title: "Hẹn giờ ngủ") { dismiss() }
                .padding(.horizontal, NoizeSpacing.screen)
            if let session = sleepSession {
                runningContent(session)
            } else {
                setupContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppBackground().ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .confirmationDialog("Kết thúc phiên “\(model.session?.title ?? "")” đang chạy?",
                            isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Kết thúc và bắt đầu", role: .destructive) { begin() }
            Button("Hủy", role: .cancel) {}
        }
    }

    // MARK: Chưa có phiên ngủ

    private var setupContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader("Thời gian (phút)")
                    ListenFlowLayout {
                        ForEach(Self.minuteChoices, id: \.self) { choice in
                            FilterChip(title: choice == 480 ? "8 giờ" : "\(choice)", isSelected: choice == minutes) {
                                minutes = choice
                            }
                            .accessibilityLabel(choice == 480 ? "8 giờ" : "\(choice) phút")
                            .accessibilityIdentifier("sleepTimer.minutes.\(choice)")
                        }
                    }
                    SectionHeader("Nhỏ dần trong")
                    NoizeSegmentedControl(items: Self.fadeChoices, selection: $fadeSeconds) { seconds in
                        seconds < 60 ? "\(seconds) giây" : "\(seconds / 60) phút"
                    }
                    Text("Âm nhỏ dần êm trước khi tắt hẳn, không làm bạn giật mình.")
                        .noizeFont(.caption)
                        .foregroundStyle(NoizeColor.textSecondary)
                        .padding(.top, NoizeSpacing.sm)
                }
                .padding(.horizontal, NoizeSpacing.screen)
            }
            VStack(spacing: NoizeSpacing.xs) {
                if model.mix.layers.isEmpty {
                    Text("Chọn âm trước ở tab Nghe hoặc Âm thanh")
                        .noizeFont(.body)
                        .foregroundStyle(NoizeColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                ListenPrimaryButton(title: "Bắt đầu hẹn giờ", isEnabled: !model.mix.layers.isEmpty, action: start)
                    .accessibilityIdentifier("sleepTimer.start")
            }
            .padding(.horizontal, NoizeSpacing.screen)
            .padding(.vertical, NoizeSpacing.md)
        }
    }

    private func start() {
        if let other = model.session, other.kind != .sleep {
            confirmReplace = true
        } else {
            begin()
        }
    }

    private func begin() {
        if model.session != nil { model.cancelSession() }
        model.startSleepTimer(minutes: minutes, fadeOutSeconds: fadeSeconds)
        if !model.isPlaying { model.play() }
        dismiss()
    }

    // MARK: Đang có phiên ngủ

    private func runningContent(_ session: SessionSnapshot) -> some View {
        VStack(spacing: NoizeSpacing.lg) {
            VStack(spacing: NoizeSpacing.xxs) {
                Text(session.remainingSeconds.map { "Còn \(NoizeFormat.duration($0))" } ?? session.phaseLabel)
                    .noizeFont(.timer)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let fade = model.sessionSpec?.fadeOutSeconds {
                    Text("Nhỏ dần \(ListenText.fadeOut(seconds: fade)) trước khi tắt")
                        .noizeFont(.body)
                        .foregroundStyle(NoizeColor.textSecondary)
                }
            }
            .padding(.top, NoizeSpacing.xl)
            .accessibilityElement(children: .combine)

            Button {
                NoizeHaptics.tap()
                model.extendSession(byMinutes: 15)
            } label: {
                Text("Thêm 15 phút")
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(NoizeColor.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .overlay(RoundedRectangle(cornerRadius: NoizeRadius.button, style: .continuous)
                        .strokeBorder(NoizeColor.accent, lineWidth: 1.5))
                    .contentShape(Rectangle())
            }
            .buttonStyle(NoizePressStyle())

            ConfirmButton(dialogTitle: "Kết thúc phiên “\(session.title)”?", confirmLabel: "Kết thúc") {
                model.cancelSession()
                dismiss()
            } label: {
                Text("Hủy hẹn giờ")
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(NoizeColor.error)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoizeSpacing.screen)
    }
}

struct QuickSleepTimerSheet_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            QuickSleepTimerSheet().environmentObject(PreviewData.model(.savedMixes))
            QuickSleepTimerSheet().environmentObject(PreviewData.model(.threeLayersSleep)).preferredColorScheme(.light)
            QuickSleepTimerSheet().environmentObject(PreviewData.model(.empty))
        }
    }
}
