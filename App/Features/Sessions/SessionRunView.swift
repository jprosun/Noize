// Màn đang chạy của phiên (docs/02 mục 6.5), phủ toàn màn hình: tối giản, chạm nhầm không mất phiên.
// - Chevron thu màn xuống, phiên vẫn chạy. "Kết thúc" luôn hỏi xác nhận (trừ bài thở, R-F12-10).
// - Thiền: sau 10 giây không chạm thì ẩn nút và chữ phụ, chạm hiện lại.
// - Phiên kết thúc tự nhiên khi màn đang mở: hiện "Xong phiên".

import SwiftUI
import UIKit
import NoizeCore

struct SessionRunView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var lastSnapshot: SessionSnapshot?
    @State private var lastSpec: TimerSpec?
    @State private var completionText: String?
    @State private var userEnded = false
    @State private var confirmEnd = false
    @State private var controlsVisible = true
    @State private var interactionToken = 0
    @State private var disabledIdleTimer = false

    private var snapshot: SessionSnapshot? { model.session ?? lastSnapshot }
    private var kind: SessionKind { snapshot?.kind ?? .sleep }
    private var autoHidesControls: Bool { kind == .meditation && completionText == nil }
    private var controlsOpacity: Double { controlsVisible || !autoHidesControls ? 1 : 0 }

    var body: some View {
        ZStack {
            background
            if let completionText {
                completionView(completionText)
            } else if let session = model.session {
                GeometryReader { proxy in
                    ScrollView(showsIndicators: false) {
                        content(session)
                            .frame(minHeight: proxy.size.height)
                    }
                }
            }
        }
        // QA-002: nền Thiền luôn tối, nên ép giao diện Tối cho cả màn (chữ, đồng hồ, thanh trạng thái).
        .environment(\.colorScheme, kind == .meditation ? .dark : colorScheme)
        .preferredColorScheme(kind == .meditation ? .dark : nil)
        .contentShape(Rectangle())
        .onTapGesture { if autoHidesControls { revealControls() } }
        .task(id: "\(interactionToken)-\(model.session?.isPaused ?? false)") { await autoHideControls() }
        .onAppear(perform: handleAppear)
        .onDisappear { setIdleTimerDisabled(false) }
        .onChange(of: model.session) { handleSessionChange($0) }
        .onChange(of: model.sessionSpec) { if let spec = $0 { lastSpec = spec } }
        .onChange(of: model.session?.breathPhase) { newPhase in
            guard newPhase != nil, model.sessionSpec?.breathing?.haptics == true else { return }
            NoizeHaptics.breath()
        }
        .confirmationDialog("Kết thúc phiên “\(snapshot?.title ?? "")”?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("Kết thúc", role: .destructive) { endSession() }
            Button("Hủy", role: .cancel) {}
        }
    }

    // MARK: - Nền

    @ViewBuilder private var background: some View {
        if kind == .meditation {
            Color(hex: "#05070F").ignoresSafeArea()
        } else {
            AppBackground().ignoresSafeArea()
        }
    }

    // MARK: - Nội dung đang chạy

    private func content(_ session: SessionSnapshot) -> some View {
        VStack(spacing: 0) {
            header(session)
                .opacity(controlsOpacity)
                .allowsHitTesting(controlsOpacity > 0)
            Spacer(minLength: NoizeSpacing.md)
            center(session)
            Spacer(minLength: NoizeSpacing.md)
            footer(session)
                .opacity(controlsOpacity)
                .allowsHitTesting(controlsOpacity > 0)
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.vertical, NoizeSpacing.sm)
        .frame(maxWidth: .infinity)
    }

    private func header(_ session: SessionSnapshot) -> some View {
        HStack {
            Button {
                NoizeHaptics.tap()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(NoizeColor.textSecondary)
                    .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thu nhỏ")
            .accessibilityHint("Phiên vẫn chạy")
            Spacer()
            Text(session.title)
                .noizeFont(.headline)
                .foregroundStyle(NoizeColor.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Color.clear.frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
        }
    }

    // MARK: - Giữa màn

    @ViewBuilder
    private func center(_ session: SessionSnapshot) -> some View {
        switch session.kind {
        case .breathing:
            VStack(spacing: NoizeSpacing.lg) {
                BreathingOrb(phase: session.breathPhase ?? .inhale,
                             progress: session.breathPhaseProgress ?? 0,
                             pattern: model.sessionSpec?.breathing?.pattern ?? lastSpec?.breathing?.pattern ?? .coherent,
                             isPaused: session.isPaused)
                Text(remainingLine(session))
                    .noizeFont(.bodyStrong)
                    .monospacedDigit()
                    .foregroundStyle(NoizeColor.textSecondary)
                pausedBadge(session)
            }
        case .sleep, .pomodoro, .meditation:
            VStack(spacing: NoizeSpacing.lg) {
                TimerRing(progress: session.progress,
                          style: TimerRingStyle(kind: session.kind, isBreak: isBreak(session)),
                          timeText: session.remainingSeconds.map { NoizeFormat.duration($0) } ?? "--:--",
                          phaseLabel: session.phaseLabel,
                          subtitle: controlsOpacity > 0 ? subtitle(session) : nil,
                          accessibilitySummary: accessibilitySummary(session))
                    .opacity(session.isPaused ? 0.5 : 1)
                if session.kind == .pomodoro {
                    pomodoroDots(session)
                }
                pausedBadge(session)
                    .opacity(controlsOpacity)
            }
        }
    }

    @ViewBuilder
    private func pausedBadge(_ session: SessionSnapshot) -> some View {
        if session.isPaused {
            HStack(spacing: 6) {
                Image(systemName: "pause.fill").font(.system(size: 11))
                Text("Đã tạm dừng").noizeFont(.callout)
            }
            .foregroundStyle(NoizeColor.textSecondary)
            .padding(.horizontal, NoizeSpacing.sm)
            .padding(.vertical, 6)
            .background(Capsule().fill(NoizeColor.surface))
            .overlay(Capsule().strokeBorder(NoizeColor.border, lineWidth: 1))
            .accessibilityElement(children: .combine)
        }
    }

    private func pomodoroDots(_ session: SessionSnapshot) -> some View {
        let total = max(1, session.totalCycles ?? 1)
        let current = (session.cycle ?? 1) - 1
        let focusDone = session.phaseLabel.contains("Nghỉ")       // đang nghỉ hoặc chờ nghỉ: chu kỳ hiện tại đã xong
        return HStack(spacing: 8) {
            ForEach(0..<total, id: \.self) { index in
                dot(isDone: index < current || (index == current && focusDone), isCurrent: index == current && !focusDone)
            }
        }
        .accessibilityHidden(true)
    }

    private func dot(isDone: Bool, isCurrent: Bool) -> some View {
        ZStack {
            Circle().fill(isDone ? NoizeColor.playing : NoizeColor.dotIdle)
            if isCurrent {
                Circle().strokeBorder(NoizeColor.playing, lineWidth: 2)
            }
        }
        .frame(width: 8, height: 8)
    }

    // MARK: - Chân màn

    private func footer(_ session: SessionSnapshot) -> some View {
        VStack(spacing: NoizeSpacing.xs) {
            SessionPrimaryButton(title: primaryTitle(session),
                                 systemImage: session.isPaused ? "play.fill" : "pause.fill") {
                if session.isPaused { model.resumeSession() } else { model.pauseSession() }
            }
            .frame(maxWidth: 360)
            HStack(spacing: NoizeSpacing.sm) {
                if session.kind == .pomodoro {
                    SessionTextButton(title: "Bỏ qua pha") { model.skipSessionPhase() }
                }
                SessionTextButton(title: "Kết thúc", color: NoizeColor.error) {
                    if session.kind == .breathing { endSession() } else { confirmEnd = true }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// "Bắt đầu" khi Pomodoro chờ pha kế (nhãn "Sẵn sàng: …"), "Tiếp tục" khi tạm dừng, ngược lại "Tạm dừng".
    private func primaryTitle(_ session: SessionSnapshot) -> String {
        guard session.isPaused else { return "Tạm dừng" }
        return session.phaseLabel.hasPrefix("Sẵn sàng") ? "Bắt đầu" : "Tiếp tục"
    }

    // MARK: - Trạng thái hoàn thành

    private func completionView(_ text: String) -> some View {
        VStack(spacing: NoizeSpacing.md) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(NoizeColor.playing)
                .accessibilityHidden(true)
            Text("Xong phiên")
                .noizeFont(.title2)
                .foregroundStyle(NoizeColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .noizeFont(.body)
                .foregroundStyle(NoizeColor.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            SessionPrimaryButton(title: "Đóng") { dismiss() }
                .frame(maxWidth: 360)
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .padding(.vertical, NoizeSpacing.lg)
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }

    // MARK: - Chữ

    private func remainingLine(_ session: SessionSnapshot) -> String {
        guard let remaining = session.remainingSeconds else { return "" }
        return "Còn \(NoizeFormat.duration(remaining))"
    }

    private func isBreak(_ session: SessionSnapshot) -> Bool {
        session.kind == .pomodoro && session.phaseLabel.contains("Nghỉ")
    }

    private func subtitle(_ session: SessionSnapshot) -> String? {
        switch session.kind {
        case .pomodoro:
            guard let cycle = session.cycle, let total = session.totalCycles else { return nil }
            return "Chu kỳ \(cycle)/\(total)"
        case .sleep:
            guard let fade = (model.sessionSpec ?? lastSpec)?.fadeOutSeconds else { return nil }
            return "Nhỏ dần \(SessionDisplay.fadeLabel(seconds: fade))"
        case .meditation, .breathing:
            return nil
        }
    }

    private func accessibilitySummary(_ session: SessionSnapshot) -> String {
        var parts = [session.phaseLabel]
        if let remaining = session.remainingSeconds {
            parts.append("còn \(NoizeFormat.spokenDuration(remaining))")
        }
        if let cycle = session.cycle, let total = session.totalCycles {
            parts.append("chu kỳ \(cycle) trên \(total)")
        }
        if session.isPaused { parts.append("đang tạm dừng") }
        return parts.joined(separator: ", ")
    }

    // MARK: - Hành động và vòng đời

    private func endSession() {
        userEnded = true
        model.cancelSession()
        dismiss()
    }

    private func revealControls() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        interactionToken += 1
    }

    private func autoHideControls() async {
        guard autoHidesControls, model.session?.isPaused != true else { return }
        try? await Task.sleep(nanoseconds: UInt64(NoizeMotion.controlsAutoHideDelay * 1_000_000_000))
        guard !Task.isCancelled else { return }
        withAnimation(NoizeMotion.controlsAutoHideFade) { controlsVisible = false }
    }

    private func handleAppear() {
        lastSnapshot = model.session
        lastSpec = model.sessionSpec
        guard let session = model.session else {
            dismiss()
            return
        }
        // R-F12-8: bài thở giữ màn hình sáng. Thiền thì để máy tự khóa (R-F11-7).
        if session.kind == .breathing { setIdleTimerDisabled(true) }
    }

    private func handleSessionChange(_ newSession: SessionSnapshot?) {
        if let newSession {
            lastSnapshot = newSession
            if let spec = model.sessionSpec { lastSpec = spec }
            return
        }
        guard !userEnded, completionText == nil, let last = lastSnapshot else { return }
        setIdleTimerDisabled(false)
        withAnimation(NoizeMotion.screen) {
            completionText = SessionDisplay.completionText(kind: last.kind, spec: model.sessionSpec ?? lastSpec, snapshot: last)
            controlsVisible = true
        }
        NoizeHaptics.success()
    }

    private func setIdleTimerDisabled(_ disabled: Bool) {
        if disabled {
            disabledIdleTimer = true
            UIApplication.shared.isIdleTimerDisabled = true
        } else if disabledIdleTimer {
            disabledIdleTimer = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}

struct SessionRunView_Previews: PreviewProvider {
    private static func model(_ start: (AppModel) -> Void) -> AppModel {
        let model = PreviewData.model(.empty)
        start(model)
        return model
    }

    static var previews: some View {
        Group {
            SessionRunView().environmentObject(PreviewData.model(.threeLayersSleep))
            SessionRunView().environmentObject(model { $0.startPomodoro(PomodoroConfig()) })
            SessionRunView().environmentObject(model { $0.startMeditation(MeditationConfig()) })
            SessionRunView().environmentObject(model { $0.startBreathing(BreathingConfig()) })
                .preferredColorScheme(.light)
        }
    }
}
