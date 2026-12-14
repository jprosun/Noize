// Sheet thiết lập hẹn giờ ngủ (docs/02 mục 6.5, F09): chip phút, bánh xe tùy chỉnh, nhỏ dần, mở Màn hình ngủ.

import SwiftUI
import NoizeCore

struct SleepSetupSheet: View {
    @EnvironmentObject private var model: AppModel

    let onClose: () -> Void
    let onStarted: (SessionStartDestination) -> Void

    private static let presets = [15, 30, 45, 60, 90, 120, 480]
    private static let customMarker = 0
    private static let baseFadeSeconds = [10, 60, 180, 300, 600]

    @AppStorage("ui.sleepOpenSleepScreen") private var openSleepScreen = true
    @State private var presetMinutes: Int
    @State private var isCustom: Bool
    @State private var customHours: Int
    @State private var customMinutes: Int
    @State private var fadeSeconds: Int

    init(settings: AppSettings, onClose: @escaping () -> Void, onStarted: @escaping (SessionStartDestination) -> Void) {
        self.onClose = onClose
        self.onStarted = onStarted
        let minutes = settings.lastSleepMinutes ?? 60
        let clamped = min(720, max(5, minutes))
        _presetMinutes = State(initialValue: Self.presets.contains(clamped) ? clamped : 60)
        _isCustom = State(initialValue: !Self.presets.contains(clamped))
        _customHours = State(initialValue: clamped / 60)
        _customMinutes = State(initialValue: (clamped % 60) / 5 * 5)
        _fadeSeconds = State(initialValue: settings.lastSleepFadeSeconds ?? Int(settings.defaultFadeOutSeconds))
    }

    private var effectiveMinutes: Int {
        guard isCustom else { return presetMinutes }
        return min(720, max(5, customHours * 60 + customMinutes))
    }

    private var chipSelection: Binding<Int> {
        Binding(
            get: { isCustom ? Self.customMarker : presetMinutes },
            set: { newValue in
                if newValue == Self.customMarker {
                    isCustom = true
                } else {
                    isCustom = false
                    presetMinutes = newValue
                }
            })
    }

    private func chipTitle(_ value: Int) -> String {
        if value == Self.customMarker { return "Tùy chỉnh" }
        return value == 480 ? "8 giờ" : "\(value)"
    }

    private var fadeOptions: [Int] {
        SessionDisplay.options(Self.baseFadeSeconds, including: fadeSeconds)
    }

    var body: some View {
        SessionSetupScaffold(title: "Hẹn giờ ngủ",
                             isStartEnabled: !model.mix.layers.isEmpty,
                             disabledNote: "Chọn âm trước ở tab Nghe hoặc Âm thanh",
                             onClose: onClose,
                             onStart: start) {
            SessionSetupSection(title: "Thời lượng (phút)") {
                SessionChipFlow(items: Self.presets + [Self.customMarker], selection: chipSelection, title: chipTitle)
                if isCustom {
                    SessionSetupDivider()
                    customWheels
                    Text("Tổng: \(NoizeFormat.minutesText(effectiveMinutes))")
                        .noizeFont(.caption)
                        .foregroundStyle(NoizeColor.textSecondary)
                    if customHours * 60 + customMinutes < 5 {
                        Text("Tối thiểu 5 phút.")
                            .noizeFont(.caption)
                            .foregroundStyle(NoizeColor.warning)
                    }
                }
            }
            SessionSetupSection(title: "Nhỏ dần trong",
                                footer: "Âm nhỏ dần đều trong khoảng này trước khi tắt hẳn.") {
                NoizeSegmentedControl(items: fadeOptions, selection: $fadeSeconds) {
                    SessionDisplay.fadeLabel(seconds: $0)
                }
            }
            SessionSetupSection(title: nil) {
                SessionToggleRow(title: "Mở Màn hình ngủ khi bắt đầu", isOn: $openSleepScreen)
            }
        }
    }

    private var customWheels: some View {
        HStack(spacing: 0) {
            Picker("Giờ", selection: $customHours) {
                ForEach(0...12, id: \.self) { Text("\($0) giờ").tag($0) }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity, minHeight: 110, maxHeight: 110)
            .compositingGroup()
            .clipped()
            .accessibilityLabel("Số giờ")
            Picker("Phút", selection: $customMinutes) {
                ForEach(Array(stride(from: 0, through: 55, by: 5)), id: \.self) { Text("\($0) phút").tag($0) }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: .infinity, minHeight: 110, maxHeight: 110)
            .compositingGroup()
            .clipped()
            .accessibilityLabel("Số phút")
        }
        .onChange(of: customHours) { _ in NoizeHaptics.select() }
        .onChange(of: customMinutes) { _ in NoizeHaptics.select() }
    }

    private func start() {
        guard !model.mix.layers.isEmpty else { return }
        model.startSleepTimer(minutes: effectiveMinutes, fadeOutSeconds: fadeSeconds)
        if !model.isPlaying { model.play() }
        onStarted(openSleepScreen ? .sleepScreen : .run)
    }
}

struct SleepSetupSheet_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            SleepSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.savedMixes))
            SleepSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.empty))
                .preferredColorScheme(.light)
        }
    }
}
