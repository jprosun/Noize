// Tab Phiên (docs/02 mục 6.5): băng "Đang chạy", lưới 2 × 2 thẻ loại phiên, sheet thiết lập, màn chạy phiên toàn màn hình.

import SwiftUI
import NoizeCore

/// Màn nào mở sau khi sheet thiết lập đã đóng hẳn.
enum SessionStartDestination {
    case run
    case sleepScreen
}

/// Bọc `SessionKind` để dùng với `.sheet(item:)` mà không khai báo thêm conformance cho kiểu của NoizeCore.
private struct SetupSheetItem: Identifiable {
    let kind: SessionKind
    var id: String { kind.rawValue }
}

struct SessionsView: View {
    @EnvironmentObject private var model: AppModel

    @State private var sheet: SetupSheetItem?
    @State private var pendingDestination: SessionStartDestination?
    @State private var showRun = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if let session = model.session {
                        runningBanner(session)
                            .padding(.top, NoizeSpacing.md)
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(SessionKind.allCases, id: \.self) { kind in
                            SessionKindCard(kind: kind) { sheet = SetupSheetItem(kind: kind) }
                        }
                    }
                    .padding(.top, NoizeSpacing.lg)
                }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.top, NoizeSpacing.sm)
                .padding(.bottom, NoizeSpacing.md)
            }
        }
        .sheet(item: $sheet, onDismiss: openPendingDestination) { item in
            setupSheet(for: item.kind)
                .environmentObject(model)
        }
        .fullScreenCover(isPresented: $showRun) {
            SessionRunView()
                .environmentObject(model)
        }
        .noizeAnimation(NoizeMotion.standard, value: model.session != nil)
    }

    // MARK: - Phần đầu

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Hẹn giờ cho từng mục đích")
                .noizeFont(.eyebrow)
                .foregroundStyle(NoizeColor.textSecondary)
            Text("Phiên")
                .noizeFont(.title1)
                .foregroundStyle(NoizeColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Băng "Đang chạy"

    private func runningBanner(_ session: SessionSnapshot) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.card, style: .continuous)
        return HStack(spacing: NoizeSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Đang chạy")
                    .noizeFont(.sectionLabel)
                    .foregroundStyle(NoizeColor.accent)
                Text(session.title)
                    .noizeFont(.headline)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .lineLimit(1)
                Text(bannerDetail(session))
                    .noizeFont(.body)
                    .monospacedDigit()
                    .foregroundStyle(NoizeColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: NoizeSpacing.xs)
            Button {
                NoizeHaptics.tap()
                showRun = true
            } label: {
                Text("Mở")
                    .noizeFont(.bodyStrong)
                    .foregroundStyle(NoizeColor.onAccent)
                    .padding(.horizontal, NoizeSpacing.lg)
                    .frame(minHeight: NoizeSize.hitTarget)
                    .background(Capsule().fill(NoizeColor.accent))
                    .contentShape(Capsule())
            }
            .buttonStyle(NoizePressStyle())
        }
        .padding(NoizeSpacing.md)
        .background(shape.fill(NoizeColor.surface))
        .overlay(shape.strokeBorder(NoizeColor.accent, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .transition(.opacity)
    }

    private func bannerDetail(_ session: SessionSnapshot) -> String {
        var parts: [String] = []
        if !session.phaseLabel.hasPrefix("Còn") { parts.append(session.phaseLabel) }
        if let remaining = session.remainingSeconds {
            parts.append("còn \(NoizeFormat.duration(remaining))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Sheet thiết lập

    @ViewBuilder
    private func setupSheet(for kind: SessionKind) -> some View {
        let close = { sheet = nil }
        let started: (SessionStartDestination) -> Void = { destination in
            pendingDestination = destination
            sheet = nil
        }
        switch kind {
        case .sleep:
            SleepSetupSheet(settings: model.settings, onClose: close, onStarted: started)
        case .pomodoro:
            PomodoroSetupSheet(settings: model.settings, onClose: close, onStarted: started)
        case .meditation:
            MeditationSetupSheet(settings: model.settings, onClose: close, onStarted: started)
        case .breathing:
            BreathingSetupSheet(settings: model.settings, onClose: close, onStarted: started)
        }
    }

    /// Mỗi lúc chỉ một sheet hay màn phủ: mở màn chạy hoặc Màn hình ngủ sau khi sheet đã đóng (docs/02 mục 4.18).
    private func openPendingDestination() {
        guard let destination = pendingDestination else { return }
        pendingDestination = nil
        switch destination {
        case .run:
            if model.session != nil { showRun = true }
        case .sleepScreen:
            model.isSleepScreenPresented = true
        }
    }
}

struct SessionsView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SessionsView().environmentObject(PreviewData.model(.threeLayersSleep))
            SessionsView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
        }
    }
}
