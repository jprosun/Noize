// SceneCard (docs/02 mục 4.13): thẻ bộ âm gradient. Gọn 106×84 (tab Nghe) hoặc thường 150×110 (Đã lưu, Lần đầu mở).
// `ModelSceneCard` nối AppModel (activeSceneID, applyScene).

import SwiftUI
import NoizeCore

enum SceneCardSize {
    case compact, regular

    var dimensions: CGSize { self == .compact ? CGSize(width: 106, height: 84) : CGSize(width: 150, height: 110) }
    var padding: CGFloat { self == .compact ? 12 : 14 }
}

struct SceneCard: View {
    let scene: ScenePreset
    var size: SceneCardSize = .compact
    var isActive: Bool = false
    /// Tóm tắt lớp cho cỡ thường ("Nâu + Mưa nhẹ").
    var summary: String?
    var action: () -> Void

    var body: some View {
        // Giới hạn cỡ chữ ở ngoài `SceneCardFace` để `@ScaledMetric` bên trong đo theo cỡ chữ đã giới hạn.
        SceneCardFace(scene: scene, size: size, isActive: isActive, summary: summary, action: action)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Mặt thẻ: kích thước nhân theo Dynamic Type (cùng hệ số cho cả rộng và cao) nên chữ không đè lên biểu tượng.
private struct SceneCardFace: View {
    let scene: ScenePreset
    let size: SceneCardSize
    let isActive: Bool
    let summary: String?
    let action: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    private var startColor: Color { Color(hex: scene.gradient.first ?? "#4F55DE") }
    private var endColor: Color { Color(hex: scene.gradient.last ?? "#8C5CF2") }

    /// Huy hiệu hẹn giờ (docs/02 mục 4.13): "60 phút" với ngủ, "Pomodoro" với tập trung, "Thiền 15 phút" với thiền.
    private var timerBadge: String? {
        guard let timer = scene.timer else { return nil }
        switch timer.kind {
        case .sleep: return timer.minutes.map { "\($0) phút" } ?? "Ngủ"
        case .pomodoro: return "Pomodoro"
        case .meditation: return timer.minutes.map { "Thiền \($0) phút" } ?? "Thiền"
        case .breathing: return "Thở"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoizeRadius.tile, style: .continuous)
        Button {
            NoizeHaptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                SymbolImage(name: scene.symbol, fallback: scene.fallbackSymbol)
                    .font(.system(size: 22)).foregroundStyle(Color.white)
                Spacer(minLength: 6)
                if size == .regular, let summary {
                    Text(summary)
                        .noizeFont(.caption).foregroundStyle(Color.white.opacity(0.8)).lineLimit(2)
                }
                Text(scene.name)
                    .noizeFont(size == .compact ? .callout : .headline)
                    .foregroundStyle(Color.white).lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(size.padding)
            .frame(width: size.dimensions.width * scale)
            .frame(minHeight: size.dimensions.height * scale)
            .background(
                shape.fill(LinearGradient(colors: [startColor, endColor],
                                          startPoint: UnitPoint(x: 0.1, y: 0), endPoint: UnitPoint(x: 0.9, y: 1))))
            .overlay(alignment: .topTrailing) {
                if size == .regular, let badge = timerBadge {
                    Text(badge)
                        .noizeFont(.caption).foregroundStyle(Color.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: "#00000033")))
                        .padding(size.padding - 4)
                }
            }
            .overlay {
                if isActive {
                    ZStack {
                        shape.strokeBorder(NoizeColor.bgMid, lineWidth: 2)
                        shape.stroke(Color(hex: "#FFFFFFD9"), lineWidth: 2).padding(-2)
                    }
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(NoizePressStyle())
        .noizeAnimation(NoizeMotion.standard, value: isActive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var text = "Bộ âm \(scene.name)"
        if let summary { text += ": \(summary)" }
        if let minutes = scene.timer?.minutes, scene.timer?.kind == .sleep {
            text += ". Gợi ý hẹn giờ \(minutes) phút."
        }
        return text
    }
}

struct ModelSceneCard: View {
    @EnvironmentObject private var model: AppModel
    let scene: ScenePreset
    var size: SceneCardSize = .compact

    var body: some View {
        SceneCard(scene: scene, size: size,
                  isActive: model.activeSceneID == scene.id,
                  summary: summary) {
            model.applyScene(scene)
        }
    }

    private var summary: String {
        let names = scene.layers.map { model.catalog.sound($0.sound)?.name ?? $0.sound }
        return NoizeFormat.layerSummary(names: names)
    }
}

struct SceneCard_Previews: PreviewProvider {
    static var previews: some View {
        let scenes = PreviewData.scenes
        Group {
            if let first = scenes.first {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        SceneCard(scene: first, size: .compact, isActive: true) {}
                        SceneCard(scene: first, size: .compact) {}
                    }
                    SceneCard(scene: first, size: .regular, summary: "Nâu + Mưa nhẹ") {}
                }
                .padding(20).background(AppBackground())
            }
        }
    }
}
