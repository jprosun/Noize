// Quả cầu thở (docs/02 mục 4.17). Tỉ lệ 0,55 = thở ra hết, 1,0 = hít vào đầy.
// Khi pha đổi: hít vào co giãn tới 1,0 trong `pattern.inhale` giây, giữ đứng yên, thở ra về 0,55 trong `pattern.exhale` giây (easeInOut).
// Giảm chuyển động: quả cầu đứng yên ở 0,8, thay bằng vòng tiến độ mảnh 4 pt chạy theo `progress`.

import SwiftUI
import UIKit
import NoizeCore

struct BreathingOrb: View {
    /// Pha hiện tại (`session.breathPhase`).
    let phase: BreathPhase
    /// Tiến độ trong pha, 0…1 (`session.breathPhaseProgress`).
    let progress: Double
    /// Mẫu thở (`model.sessionSpec?.breathing?.pattern`).
    let pattern: BreathingPattern
    /// Phiên đang tạm dừng: quả cầu đứng lại.
    var isPaused: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat

    private static let minScale: CGFloat = 0.55
    private static let reducedScale: CGFloat = 0.8

    init(phase: BreathPhase, progress: Double, pattern: BreathingPattern, isPaused: Bool = false) {
        self.phase = phase
        self.progress = progress
        self.pattern = pattern
        self.isPaused = isPaused
        _scale = State(initialValue: Self.scale(phase: phase, progress: progress))
    }

    // MARK: - Tính toán

    private static func scale(phase: BreathPhase, progress: Double) -> CGFloat {
        let p = min(1, max(0, progress))
        let eased = p * p * (3 - 2 * p)                        // xấp xỉ easeInOut
        let span = 1 - minScale
        switch phase {
        case .inhale: return minScale + span * CGFloat(eased)
        case .holdIn: return 1
        case .exhale: return 1 - span * CGFloat(eased)
        case .holdOut: return minScale
        }
    }

    private static func targetScale(_ phase: BreathPhase) -> CGFloat {
        switch phase {
        case .inhale, .holdIn: return 1
        case .exhale, .holdOut: return minScale
        }
    }

    private func phaseSeconds(_ phase: BreathPhase) -> Double {
        switch phase {
        case .inhale: return pattern.inhale
        case .holdIn: return pattern.holdIn
        case .exhale: return pattern.exhale
        case .holdOut: return pattern.holdOut
        }
    }

    private var phaseName: String { Self.name(of: phase) }

    /// Số giây còn lại của pha, làm tròn lên.
    private var secondsLeft: Int {
        let remaining = phaseSeconds(phase) * (1 - min(1, max(0, progress)))
        return max(0, Int(remaining.rounded(.up)))
    }

    private var displayScale: CGFloat { reduceMotion ? Self.reducedScale : scale }

    // MARK: - Hoạt ảnh

    private func retarget() {
        guard !reduceMotion else { return }
        if isPaused {
            withAnimation(.easeOut(duration: 0.2)) { scale = Self.scale(phase: phase, progress: progress) }
        } else {
            let duration = max(0.05, phaseSeconds(phase) * (1 - min(1, max(0, progress))))
            withAnimation(.easeInOut(duration: duration)) { scale = Self.targetScale(phase) }
        }
    }

    // MARK: - Giao diện

    var body: some View {
        GeometryReader { proxy in
            let diameter = min(280, proxy.size.width * 0.7, proxy.size.height)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [NoizeColor.playing.opacity(0.25), NoizeColor.playing.opacity(0)],
                                         center: .center, startRadius: diameter * 0.25, endRadius: diameter * 0.75))
                    .frame(width: diameter * 1.5, height: diameter * 1.5)
                    .scaleEffect(displayScale)
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: "#6EE7D8"), Color(hex: "#8C9BFF")],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(0.85)
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(displayScale)
                if reduceMotion {
                    Circle()
                        .trim(from: 0, to: min(1, max(0, progress)))
                        .stroke(NoizeColor.playing, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter * Self.reducedScale + 16, height: diameter * Self.reducedScale + 16)
                }
                VStack(spacing: 2) {
                    Text(phaseName)
                        .noizeFont(.title2)
                    Text("\(secondsLeft)")
                        .noizeFont(.headline)
                        .monospacedDigit()
                }
                // Chữ tối trên nền xanh ngọc sáng để đủ tương phản ở cả hai giao diện.
                .foregroundStyle(Color(hex: "#0E1330"))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(height: 280)
        .onAppear { retarget() }
        .onChange(of: phase) { newPhase in
            retarget()
            UIAccessibility.post(notification: .announcement,
                                 argument: "\(Self.name(of: newPhase)), \(Int(phaseSeconds(newPhase).rounded(.up))) giây")
        }
        .onChange(of: isPaused) { _ in retarget() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bài thở")
        .accessibilityValue("\(phaseName), còn \(secondsLeft) giây")
    }

    private static func name(of phase: BreathPhase) -> String {
        switch phase {
        case .inhale: return "Hít vào"
        case .holdIn, .holdOut: return "Giữ"
        case .exhale: return "Thở ra"
        }
    }
}

struct BreathingOrb_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            BreathingOrb(phase: .inhale, progress: 0.5, pattern: .relax478)
            BreathingOrb(phase: .holdIn, progress: 0.2, pattern: .relax478)
            BreathingOrb(phase: .exhale, progress: 0.9, pattern: .relax478).preferredColorScheme(.light)
        }
        .padding()
        .background(AppBackground())
    }
}
