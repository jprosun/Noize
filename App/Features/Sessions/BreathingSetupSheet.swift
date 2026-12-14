// Sheet thiết lập bài thở (docs/02 mục 6.5, F12): 4 mẫu có sẵn kèm mẫu tùy chỉnh, thời lượng, âm báo, rung.

import SwiftUI
import NoizeCore

struct BreathingSetupSheet: View {
    @EnvironmentObject private var model: AppModel

    let onClose: () -> Void
    let onStarted: (SessionStartDestination) -> Void

    private static let customID = "custom"
    private static let baseMinutes = [1, 3, 5, 10, 15, 20]

    @State private var patternID: String
    @State private var customInhale: Double
    @State private var customHoldIn: Double
    @State private var customExhale: Double
    @State private var customHoldOut: Double
    @State private var minutes: Int
    @State private var toneCues: Bool
    @State private var haptics: Bool

    init(settings: AppSettings, onClose: @escaping () -> Void, onStarted: @escaping (SessionStartDestination) -> Void) {
        self.onClose = onClose
        self.onStarted = onStarted
        let initial = settings.lastBreathing ?? BreathingConfig()
        let custom = initial.pattern
        let isCustom = !BreathingPattern.presets.contains { $0.id == custom.id }
        _patternID = State(initialValue: isCustom ? Self.customID : custom.id)
        _customInhale = State(initialValue: isCustom ? custom.inhale : 4)
        _customHoldIn = State(initialValue: isCustom ? custom.holdIn : 0)
        _customExhale = State(initialValue: isCustom ? custom.exhale : 6)
        _customHoldOut = State(initialValue: isCustom ? custom.holdOut : 0)
        _minutes = State(initialValue: initial.minutes)
        _toneCues = State(initialValue: initial.toneCues)
        _haptics = State(initialValue: initial.haptics)
    }

    private var customPattern: BreathingPattern {
        BreathingPattern(id: Self.customID, name: "Thở tùy chỉnh",
                         inhale: customInhale, holdIn: customHoldIn, exhale: customExhale, holdOut: customHoldOut)
    }

    private var selectedPattern: BreathingPattern {
        if patternID == Self.customID { return customPattern }
        return BreathingPattern.presets.first { $0.id == patternID } ?? .coherent
    }

    private var minuteOptions: [Int] {
        SessionDisplay.options(Self.baseMinutes, including: minutes)
    }

    var body: some View {
        SessionSetupScaffold(title: "Thở", onClose: onClose, onStart: start) {
            SessionSetupSection(title: "Kiểu thở",
                                footer: "Hít vào · giữ · thở ra · giữ. Pha có số giây 0 sẽ được bỏ qua.") {
                ForEach(Array(BreathingPattern.presets.enumerated()), id: \.element.id) { index, pattern in
                    if index > 0 { SessionSetupDivider() }
                    patternRow(pattern)
                }
                SessionSetupDivider()
                patternRow(customPattern)
            }
            if patternID == Self.customID {
                SessionSetupSection(title: "Tùy chỉnh nhịp") {
                    SessionStepperRow(title: "Hít vào", valueText: Self.seconds(customInhale),
                                      value: $customInhale, range: 2...10, step: 0.5)
                    SessionSetupDivider()
                    SessionStepperRow(title: "Giữ sau hít", valueText: Self.seconds(customHoldIn),
                                      value: $customHoldIn, range: 0...10, step: 0.5)
                    SessionSetupDivider()
                    SessionStepperRow(title: "Thở ra", valueText: Self.seconds(customExhale),
                                      value: $customExhale, range: 2...12, step: 0.5)
                    SessionSetupDivider()
                    SessionStepperRow(title: "Giữ sau thở", valueText: Self.seconds(customHoldOut),
                                      value: $customHoldOut, range: 0...10, step: 0.5)
                }
            }
            SessionSetupSection(title: "Thời lượng (phút)",
                                footer: "Bài thở kết thúc khi đủ thời lượng và vừa hết một nhịp, không cắt giữa chừng.") {
                SessionChipFlow(items: minuteOptions, selection: $minutes) { "\($0)" }
            }
            SessionSetupSection(title: nil) {
                SessionToggleRow(title: "Âm báo đầu mỗi pha", isOn: $toneCues)
                SessionSetupDivider()
                SessionToggleRow(title: "Rung nhẹ", isOn: $haptics)
            }
        }
    }

    // MARK: - Hàng mẫu thở

    private func patternRow(_ pattern: BreathingPattern) -> some View {
        let isSelected = patternID == pattern.id
        let isCustom = pattern.id == Self.customID
        return Button {
            NoizeHaptics.select()
            patternID = pattern.id
        } label: {
            HStack(spacing: NoizeSpacing.sm) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? NoizeColor.accent : NoizeColor.textSecondary)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(isCustom ? "Tùy chỉnh" : pattern.name)
                            .noizeFont(.bodyStrong)
                            .foregroundStyle(NoizeColor.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: NoizeSpacing.xs)
                        Text(Self.ratioText(pattern))
                            .noizeFont(.caption)
                            .monospacedDigit()
                            .foregroundStyle(NoizeColor.textSecondary)
                    }
                    BreathingPatternDiagram(pattern: pattern)
                }
            }
            .frame(minHeight: NoizeSize.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isCustom ? "Tùy chỉnh" : pattern.name), \(Self.ratioText(pattern).replacingOccurrences(of: " · ", with: ", ")) giây")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func start() {
        var config = BreathingConfig()
        config.pattern = selectedPattern
        config.minutes = minutes
        config.toneCues = toneCues
        config.haptics = haptics
        model.startBreathing(config)
        onStarted(.run)
    }

    // MARK: - Định dạng

    /// "4", "5,5": số giây kiểu Việt, bỏ ",0".
    private static func number(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    private static func seconds(_ value: Double) -> String { "\(number(value)) giây" }

    /// "4 · 7 · 8": các pha có thời gian lớn hơn 0.
    private static func ratioText(_ pattern: BreathingPattern) -> String {
        [pattern.inhale, pattern.holdIn, pattern.exhale, pattern.holdOut]
            .filter { $0 > 0 }
            .map(number)
            .joined(separator: " · ")
    }
}

/// Sơ đồ 4 vạch tỉ lệ theo số giây: hít vào `playing`, giữ `textSecondary`, thở ra `accent`.
struct BreathingPatternDiagram: View {
    let pattern: BreathingPattern

    private var segments: [(seconds: Double, color: Color)] {
        [(pattern.inhale, NoizeColor.playing),
         (pattern.holdIn, NoizeColor.textSecondary),
         (pattern.exhale, NoizeColor.accent),
         (pattern.holdOut, NoizeColor.textSecondary)]
            .filter { $0.seconds > 0 }
    }

    var body: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 3
            let list = segments
            let total = max(0.001, list.reduce(0) { $0 + $1.seconds })
            let usable = max(0, proxy.size.width - spacing * CGFloat(max(0, list.count - 1)))
            HStack(spacing: spacing) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, segment in
                    Capsule()
                        .fill(segment.color)
                        .frame(width: max(4, usable * CGFloat(segment.seconds / total)))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct BreathingSetupSheet_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            BreathingSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.savedMixes))
            BreathingSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.empty))
                .preferredColorScheme(.light)
        }
    }
}
