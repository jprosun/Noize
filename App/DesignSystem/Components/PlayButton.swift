// PlayButton (docs/02 mục 4.2): nút Phát 170 pt (gọn 142) có vòng tiến độ của phiên và quầng thở.
// `ModelPlayButton` nối sẵn với AppModel.

import SwiftUI

struct PlayButton: View {
    var isPlaying: Bool
    /// = `!model.mix.layers.isEmpty`.
    var isEnabled: Bool = true
    /// = `model.session?.progress`; nil thì ẩn vòng tiến độ và chấm.
    var progress: Double?
    /// Phiên đang tạm dừng: vòng tiến độ mờ 0,5.
    var isSessionPaused: Bool = false
    /// `model.mix.title`, dùng cho gợi ý VoiceOver.
    var mixTitle: String = ""
    /// "Còn 42 phút" cho VoiceOver khi có phiên.
    var remainingText: String?
    var isCompact: Bool = NoizeSize.isCompactHeight
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    private var area: CGFloat { isCompact ? 196 : 236 }
    private var buttonSize: CGFloat { isCompact ? 142 : 170 }
    private var iconSize: CGFloat { isCompact ? 46 : 56 }
    private var ringWidth: CGFloat { 6 }

    var body: some View {
        ZStack {
            // Vòng quầng ngoài
            Circle()
                .stroke(NoizeColor.accent.opacity(0.09), lineWidth: 10)
                .frame(width: buttonSize + 20, height: buttonSize + 20)
                .opacity(haloOpacity)
                .scaleEffect(isPlaying && breathing ? 1.06 : 1)
                .accessibilityHidden(true)

            // Vòng nền và vòng tiến độ
            Circle()
                .stroke(NoizeColor.ringTrack, lineWidth: ringWidth)
                .frame(width: area - ringWidth, height: area - ringWidth)
                .accessibilityHidden(true)
            if let progress {
                let clamped = min(1, max(0, progress))
                ZStack {
                    Circle()
                        .trim(from: 0, to: clamped)
                        .stroke(NoizeColor.progressGradient, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 14, height: 14)
                            .shadow(color: NoizeColor.accent, radius: 6)
                            .offset(y: -(area - ringWidth) / 2)
                    }
                    .frame(width: area - ringWidth, height: area - ringWidth)
                    .rotationEffect(.degrees(360 * clamped))
                }
                .frame(width: area - ringWidth, height: area - ringWidth)
                .opacity(isSessionPaused ? 0.5 : 1)
                .accessibilityHidden(true)
            }

            // Nút chính
            Button {
                guard isEnabled else { return }
                NoizeHaptics.tap()
                action()
            } label: {
                ZStack {
                    Circle()
                        .fill(NoizeColor.playGradient(diameter: buttonSize))
                        .shadow(color: NoizeColor.accent.opacity(glowOpacity), radius: 40)
                    Circle()
                        .strokeBorder(
                            LinearGradient(colors: [Color(hex: "#FFFFFF59"), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 2)
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: iconSize, weight: .regular))
                        .foregroundStyle(Color.white)
                        .offset(x: isPlaying ? 0 : iconSize * 0.04)
                }
                .frame(width: buttonSize, height: buttonSize)
                .contentShape(Circle())
            }
            .buttonStyle(NoizePressStyle())
            .opacity(isEnabled ? 1 : 0.45)
        }
        .frame(width: area + 20, height: area + 20)
        .onAppear { updateBreathing() }
        .onChange(of: isPlaying) { _ in updateBreathing() }
        .onChange(of: isEnabled) { _ in updateBreathing() }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát")
        .accessibilityIdentifier("play.button")
        .accessibilityValue(remainingText ?? "")
        .accessibilityHint(accessibilityHintText)
        .accessibilityAction { if isEnabled { action() } }
    }

    private var accessibilityHintText: String {
        if !isEnabled { return "Chọn một bộ âm bên dưới trước" }
        if mixTitle.isEmpty { return "" }
        return isPlaying ? "Tạm dừng mix \(mixTitle)" : "Phát mix \(mixTitle)"
    }

    private var haloOpacity: Double {
        guard isEnabled else { return 0 }
        if isPlaying { return breathing && !reduceMotion ? 1.5 : 1 }   // vòng 0,09 nhân 1 → 1,5 theo nhịp thở
        return 0.4                                                     // khi dừng: quầng tĩnh, mờ
    }

    private var glowOpacity: Double {
        guard isEnabled else { return 0 }
        if isPlaying { return breathing && !reduceMotion ? 0.55 : 0.38 }
        return 0.2
    }

    private func updateBreathing() {
        if isPlaying && isEnabled && !reduceMotion {
            withAnimation(NoizeMotion.breathe) { breathing = true }
        } else {
            withAnimation(NoizeMotion.standard) { breathing = false }
        }
    }
}

/// PlayButton nối với AppModel: chạm gọi `togglePlay()`.
struct ModelPlayButton: View {
    @EnvironmentObject private var model: AppModel
    var isCompact: Bool = NoizeSize.isCompactHeight

    var body: some View {
        PlayButton(
            isPlaying: model.isPlaying,
            isEnabled: !model.mix.layers.isEmpty,
            progress: model.session?.progress,
            isSessionPaused: model.session?.isPaused ?? false,
            mixTitle: model.mix.title,
            remainingText: model.session?.remainingSeconds.map { "Còn \(NoizeFormat.spokenDuration($0))" },
            isCompact: isCompact
        ) {
            model.togglePlay()
        }
    }
}

struct PlayButton_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            HStack {
                PlayButton(isPlaying: false, progress: nil, mixTitle: "Ngủ sâu") {}
                PlayButton(isPlaying: true, progress: 0.35, mixTitle: "Ngủ sâu") {}
            }
            .scaleEffect(0.6)
            .padding()
            .background(AppBackground())
            .previewDisplayName("Dừng / phát có phiên")

            PlayButton(isPlaying: false, isEnabled: false, progress: nil) {}
                .padding()
                .background(AppBackground())
                .previewDisplayName("Không có lớp")

            PlayButton(isPlaying: true, progress: 0.6, isSessionPaused: true, isCompact: true) {}
                .padding()
                .background(AppBackground())
                .preferredColorScheme(.light)
                .previewDisplayName("Gọn, sáng, tạm dừng")
        }
    }
}
