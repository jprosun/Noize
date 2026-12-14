// Sheet thiết lập Pomodoro (docs/02 mục 6.5, F10). Giá trị ban đầu lấy từ `settings.lastPomodoro`, không có thì `PomodoroConfig()`.

import SwiftUI
import NoizeCore

struct PomodoroSetupSheet: View {
    @EnvironmentObject private var model: AppModel

    let onClose: () -> Void
    let onStarted: (SessionStartDestination) -> Void

    @State private var config: PomodoroConfig

    init(settings: AppSettings, onClose: @escaping () -> Void, onStarted: @escaping (SessionStartDestination) -> Void) {
        self.onClose = onClose
        self.onStarted = onStarted
        _config = State(initialValue: settings.lastPomodoro ?? PomodoroConfig())
    }

    /// Bộ âm cho pha nghỉ: mục đích thư giãn hoặc thiền, cộng bộ đang chọn nếu nằm ngoài (bộ đã bị đổi).
    private var breakScenes: [ScenePreset] {
        let base = model.scenes.filter { $0.purpose == .relax || $0.purpose == .meditate }
        guard let current = config.breakSceneID,
              !base.contains(where: { $0.id == current }),
              let extra = model.scenes.first(where: { $0.id == current }) else { return base }
        return [extra] + base
    }

    /// Ước lượng tổng thời gian theo trình tự T1, N1, T2, N2, … TN (R-F10-2).
    private var totalMinutes: Int {
        let cycles = max(1, config.totalCycles)
        var total = cycles * config.focusMinutes
        for index in 1..<max(cycles, 1) {
            total += index % max(config.cyclesBeforeLongBreak, 1) == 0 ? config.longBreakMinutes : config.shortBreakMinutes
        }
        return total
    }

    private var totalFooter: String {
        let base = "Tổng khoảng \(NoizeFormat.minutesText(totalMinutes))."
        return config.autoStartNext ? base : base + " Chưa tính thời gian chờ giữa các pha."
    }

    var body: some View {
        SessionSetupScaffold(title: "Tập trung",
                             onClose: onClose,
                             onStart: start) {
            SessionSetupSection(title: "Thời lượng",
                                footer: totalFooter) {
                SessionStepperRow(title: "Tập trung", valueText: "\(config.focusMinutes) phút",
                                  value: $config.focusMinutes, range: 10...90, step: 5)
                SessionSetupDivider()
                SessionStepperRow(title: "Nghỉ ngắn", valueText: "\(config.shortBreakMinutes) phút",
                                  value: $config.shortBreakMinutes, range: 1...30, step: 1)
                SessionSetupDivider()
                SessionStepperRow(title: "Nghỉ dài", valueText: "\(config.longBreakMinutes) phút",
                                  value: $config.longBreakMinutes, range: 5...60, step: 5)
                SessionSetupDivider()
                SessionStepperRow(title: "Nghỉ dài sau", valueText: "\(config.cyclesBeforeLongBreak) chu kỳ",
                                  value: $config.cyclesBeforeLongBreak, range: 2...8, step: 1)
                SessionSetupDivider()
                SessionStepperRow(title: "Số chu kỳ", valueText: "\(config.totalCycles)",
                                  value: $config.totalCycles, range: 1...12, step: 1)
            }
            SessionSetupSection(title: "Tùy chọn") {
                SessionToggleRow(title: "Tự chuyển pha",
                                 detail: "Tắt thì hết mỗi pha sẽ chờ bạn chạm Bắt đầu.",
                                 isOn: $config.autoStartNext)
                SessionSetupDivider()
                SessionMenuPickerRow(title: "Âm khi nghỉ", selection: $config.breakSceneID) {
                    Text("Giữ mix hiện tại").tag(String?.none)
                    ForEach(breakScenes) { scene in
                        Text(scene.name).tag(Optional(scene.id))
                    }
                }
                SessionSetupDivider()
                SessionMenuPickerRow(title: "Chuông chuyển pha", selection: $config.chime) {
                    ForEach(BellKind.allCases, id: \.self) { kind in
                        Text(SessionDisplay.bellName(kind)).tag(kind)
                    }
                }
            }
        }
        .onChange(of: config.chime) { model.previewBell($0) }
    }

    private func start() {
        model.startPomodoro(config)
        if !model.mix.layers.isEmpty, !model.isPlaying { model.play() }
        onStarted(.run)
    }
}

struct PomodoroSetupSheet_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            PomodoroSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.savedMixes))
            PomodoroSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.threeLayersSleep))
                .preferredColorScheme(.light)
        }
    }
}
