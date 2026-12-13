// TimerRing (docs/02 mục 4.16): vòng tiến độ của phiên, giờ còn lại ở giữa.

import SwiftUI
import NoizeCore

enum TimerRingStyle {
    case sleep, focus, pomodoroBreak, meditation, breathing

    init(kind: SessionKind, isBreak: Bool = false) {
        switch kind {
        case .sleep: self = .sleep
        case .pomodoro: self = isBreak ? .pomodoroBreak : .focus
        case .meditation: self = .meditation
        case .breathing: self = .breathing
        }
    }

    var gradient: LinearGradient {
        let hexes: [String]
        switch self {
        case .sleep: hexes = ["#8C9BFF", "#A78BFA"]
        case .focus: hexes = ["#2BB09C", "#6EE7D8"]
        case .pomodoroBreak: hexes = ["#F59E0B", "#FFB86B"]
        case .meditation: hexes = ["#CA8A04", "#E9C46A"]
        case .breathing: hexes = ["#6EE7D8", "#8C9BFF"]
        }
        return LinearGradient(colors: hexes.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct TimerRing: View {
    var progress: Double
    var style: TimerRingStyle
    /// Đã định dạng, vd "42:18" (`NoizeFormat.duration`).
    var timeText: String
    var phaseLabel: String
    /// Dòng phụ, vd "Chu kỳ 2/4".
    var subtitle: String?
    /// Nhãn VoiceOver đầy đủ, vd "Tập trung, còn 18 phút 20 giây, chu kỳ 2 trên 4".
    var accessibilitySummary: String
    var diameter: CGFloat = NoizeSize.isCompactHeight ? 220 : 260

    var body: some View {
        ZStack {
            Circle().stroke(NoizeColor.ringTrack, lineWidth: 8)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(style.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 4) {
                Text(timeText)
                    .noizeFont(.timer)
                    .foregroundStyle(NoizeColor.textPrimary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(phaseLabel)
                    .noizeFont(.headline)
                    .foregroundStyle(NoizeColor.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .noizeFont(.caption)
                        .foregroundStyle(NoizeColor.textSecondary)
                }
            }
            .padding(24)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }
}

struct TimerRing_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            TimerRing(progress: 0.4, style: .focus, timeText: "18:20", phaseLabel: "Tập trung",
                      subtitle: "Chu kỳ 2/4", accessibilitySummary: "Tập trung, còn 18 phút 20 giây, chu kỳ 2 trên 4")
            TimerRing(progress: 0.8, style: .sleep, timeText: "1:05:00", phaseLabel: "Còn lại",
                      subtitle: nil, accessibilitySummary: "Còn 1 giờ 5 phút")
                .preferredColorScheme(.light)
        }
        .padding()
        .background(AppBackground())
    }
}
