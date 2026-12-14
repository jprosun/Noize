// Lần đầu mở (docs/02 mục 6.9, F17): 3 bước, chỉ chuyển bằng nút (không vuốt) để không bỏ qua bước bắt buộc.
// 1. Chọn mục đích. 2. Chọn bộ âm khởi đầu (nghe ngay). 3. Vài mẹo nhỏ.
// Bỏ qua ở bước 1: không chọn mục đích, nạp bộ `sleep_deep` nếu có (R-F17-2).

import SwiftUI
import NoizeCore

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step = 0
    @State private var movesForward = true
    /// Mục đích đã chọn theo thứ tự chạm.
    @State private var purposes: [Purpose] = []
    @State private var selectedSceneID: String?

    private static let stepCount = 3

    // MARK: - Dữ liệu cho bước 2

    /// 2 bộ đầu của mỗi mục đích đã chọn theo thứ tự trong `model.scenes`, tối đa 6 bộ.
    private var candidateScenes: [ScenePreset] {
        var result: [ScenePreset] = []
        for purpose in purposes {
            for scene in model.scenes.filter({ $0.purpose == purpose }).prefix(2)
            where !result.contains(where: { $0.id == scene.id }) {
                result.append(scene)
            }
        }
        return Array(result.prefix(6))
    }

    private var canContinue: Bool {
        switch step {
        case 0: return !purposes.isEmpty
        case 1: return candidateScenes.isEmpty || selectedSceneID != nil
        default: return true
        }
    }

    // MARK: - Giao diện

    var body: some View {
        ZStack {
            AppBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                stepContent
                    .id(step)
                    .transition(stepTransition)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                SessionPrimaryButton(title: step == Self.stepCount - 1 ? "Bắt đầu" : "Tiếp tục",
                                     isEnabled: canContinue) {
                    if step == Self.stepCount - 1 { finish() } else { go(to: step + 1) }
                }
                .padding(.horizontal, NoizeSpacing.screen)
                .padding(.top, NoizeSpacing.sm)
                .padding(.bottom, NoizeSpacing.md)
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let insertion: Edge = movesForward ? .trailing : .leading
        let removal: Edge = movesForward ? .leading : .trailing
        return .asymmetric(insertion: .move(edge: insertion).combined(with: .opacity),
                           removal: .move(edge: removal).combined(with: .opacity))
    }

    @ViewBuilder private var stepContent: some View {
        switch step {
        case 0:
            OnboardingPurposeStep(purposes: $purposes)
        case 1:
            OnboardingSceneStep(scenes: candidateScenes, selectedSceneID: selectedSceneID) { scene in
                selectedSceneID = scene.id
                model.applyScene(scene)                // nghe ngay
            }
        default:
            OnboardingTipsStep()
        }
    }

    private var topBar: some View {
        ZStack {
            HStack(spacing: 8) {
                ForEach(0..<Self.stepCount, id: \.self) { index in
                    Circle()
                        .fill(index == step ? NoizeColor.accent : NoizeColor.dotIdle)
                        .frame(width: 8, height: 8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bước \(step + 1) trên \(Self.stepCount)")
            HStack {
                if step > 0 {
                    Button {
                        NoizeHaptics.tap()
                        go(to: step - 1)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                            Text("Quay lại").noizeFont(.bodyStrong)
                        }
                        .foregroundStyle(NoizeColor.accent)
                        .frame(minHeight: NoizeSize.hitTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                if step == 0 {
                    Button {
                        NoizeHaptics.tap()
                        skip()
                    } label: {
                        Text("Bỏ qua")
                            .noizeFont(.bodyStrong)
                            .foregroundStyle(NoizeColor.accent)
                            .frame(minWidth: NoizeSize.hitTarget, minHeight: NoizeSize.hitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, NoizeSpacing.screen)
        .frame(minHeight: NoizeSize.hitTarget)
    }

    // MARK: - Hành động

    private func go(to newStep: Int) {
        movesForward = newStep > step
        withAnimation(reduceMotion ? NoizeMotion.reduced : NoizeMotion.screen) { step = newStep }
    }

    private func skip() {
        let fallback = model.scenes.first { $0.id == "sleep_deep" }
        model.completeOnboarding(purposes: [], startScene: fallback)
    }

    private func finish() {
        let scene = candidateScenes.first { $0.id == selectedSceneID }
        if model.isPlaying { model.pause() }       // vào tab Nghe ở trạng thái Dừng (AC-F17-1)
        model.completeOnboarding(purposes: PurposeInfoLocal.normalized(purposes), startScene: scene)
    }
}

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            OnboardingView().environmentObject(PreviewData.model(.empty))
            OnboardingView().environmentObject(PreviewData.model(.empty)).preferredColorScheme(.light)
        }
    }
}
