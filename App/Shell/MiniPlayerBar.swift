// MiniPlayerBar (docs/02 mục 4.10): thanh phát nhỏ nổi trên thanh tab. RootView quyết định khi nào hiện.

import SwiftUI

struct MiniPlayerBar: View {
    var title: String
    var subtitle: String
    var isPlaying: Bool
    var onToggle: () -> Void
    var onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button {
                NoizeHaptics.tap()
                onToggle()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(NoizeColor.onAccent)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(NoizeColor.accent))
                    .frame(width: NoizeSize.hitTarget, height: NoizeSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NoizePressStyle())
            .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát")
            .accessibilityIdentifier("miniplayer.toggle")

            Button {
                onOpen()
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).noizeFont(.callout).lineLimit(1).foregroundStyle(NoizeColor.textPrimary)
                        Text(subtitle).noizeFont(.caption).lineLimit(1).foregroundStyle(NoizeColor.textSecondary)
                    }
                    Spacer(minLength: 4)
                    WaveBars(color: NoizeColor.playing, count: 5, barWidth: 3, maxHeight: 22, spacing: 3, isAnimating: isPlaying)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title). \(subtitle)")
            .accessibilityHint("Mở tab Nghe")
            .accessibilityIdentifier("miniplayer.open")
        }
        .padding(.horizontal, 10)
        .frame(height: NoizeSize.miniPlayerHeight)
        .noizeFloatingSurface(cornerRadius: NoizeRadius.miniPlayer)
        .padding(.horizontal, 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .gesture(
            DragGesture(minimumDistance: 20).onEnded { drag in
                if drag.translation.height < -20 { onOpen() }
            }
        )
    }
}

/// MiniPlayerBar nối AppModel.
struct ModelMiniPlayerBar: View {
    @EnvironmentObject private var model: AppModel
    var onOpen: () -> Void

    private var subtitle: String {
        if let session = model.session {
            let remaining = session.remainingSeconds.map { " · còn \(NoizeFormat.duration($0))" } ?? ""
            return "\(session.phaseLabel)\(remaining)"
        }
        return model.mixSummary
    }

    var body: some View {
        MiniPlayerBar(title: model.listenDisplayTitle, subtitle: subtitle, isPlaying: model.isPlaying,
                      onToggle: { model.togglePlay() }, onOpen: onOpen)
    }
}

struct MiniPlayerBar_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            MiniPlayerBar(title: "Ngủ sâu", subtitle: "Còn lại · còn 42:18", isPlaying: true, onToggle: {}, onOpen: {})
            MiniPlayerBar(title: "Mix của bạn", subtitle: "Nâu + Mưa nhẹ", isPlaying: false, onToggle: {}, onOpen: {})
                .preferredColorScheme(.light)
        }
        .padding(.vertical, 20)
        .background(AppBackground())
    }
}
