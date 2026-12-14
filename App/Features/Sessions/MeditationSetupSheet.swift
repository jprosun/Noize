// Sheet thiết lập thiền có chuông (docs/02 mục 6.5, F11). Giá trị ban đầu lấy từ `settings.lastMeditation`.

import SwiftUI
import NoizeCore

struct MeditationSetupSheet: View {
    @EnvironmentObject private var model: AppModel

    let onClose: () -> Void
    let onStarted: (SessionStartDestination) -> Void

    private static let presets = [5, 10, 15, 20, 30, 45, 60]
    private static let customMarker = 0
    private static let baseWarmups = [0, 10, 30, 60]
    private static let baseIntervals = [1, 2, 3, 5, 10, 15, 20, 30]

    @State private var config: MeditationConfig
    @State private var isCustom: Bool

    init(settings: AppSettings, onClose: @escaping () -> Void, onStarted: @escaping (SessionStartDestination) -> Void) {
        self.onClose = onClose
        self.onStarted = onStarted
        let initial = settings.lastMeditation ?? MeditationConfig()
        _config = State(initialValue: initial)
        _isCustom = State(initialValue: !Self.presets.contains(initial.minutes))
    }

    private var chipSelection: Binding<Int> {
        Binding(
            get: { isCustom ? Self.customMarker : config.minutes },
            set: { newValue in
                if newValue == Self.customMarker {
                    isCustom = true
                } else {
                    isCustom = false
                    config.minutes = newValue
                }
            })
    }

    private func chipTitle(_ value: Int) -> String {
        value == Self.customMarker ? "Tùy chỉnh" : "\(value)"
    }

    private var warmupOptions: [Int] {
        SessionDisplay.options(Self.baseWarmups, including: config.warmupSeconds)
    }

    /// Chuông giữa phải nhỏ hơn thời lượng (R-F11-1); 0 = không có.
    private var intervalOptions: [Int] {
        [0] + Self.baseIntervals.filter { $0 < config.minutes }
    }

    var body: some View {
        SessionSetupScaffold(title: "Thiền", onClose: onClose, onStart: start) {
            SessionSetupSection(title: "Thời lượng (phút)") {
                SessionChipFlow(items: Self.presets + [Self.customMarker], selection: chipSelection, title: chipTitle)
                if isCustom {
                    SessionSetupDivider()
                    SessionStepperRow(title: "Số phút", valueText: "\(config.minutes) phút",
                                      value: $config.minutes, range: 1...120, step: 1)
                }
            }
            SessionSetupSection(title: "Chuẩn bị", footer: "Thời gian để ngồi yên trước chuông đầu.") {
                NoizeSegmentedControl(items: warmupOptions, selection: $config.warmupSeconds) {
                    $0 == 0 ? "Không" : "\($0) giây"
                }
            }
            SessionSetupSection(title: "Chuông") {
                SessionMenuPickerRow(title: "Chuông giữa", selection: $config.intervalMinutes) {
                    ForEach(intervalOptions, id: \.self) { value in
                        Text(value == 0 ? "Không" : "Mỗi \(value) phút").tag(value)
                    }
                }
                SessionSetupDivider()
                SessionMenuPickerRow(title: "Loại chuông", selection: $config.bell) {
                    ForEach(BellKind.allCases, id: \.self) { kind in
                        Text(SessionDisplay.bellName(kind)).tag(kind)
                    }
                }
                SessionSetupDivider()
                SessionStepperRow(title: "Số tiếng chuông đầu", valueText: "\(config.startStrikes)",
                                  value: $config.startStrikes, range: 1...3, step: 1)
                SessionSetupDivider()
                SessionStepperRow(title: "Số tiếng chuông cuối", valueText: "\(config.endStrikes)",
                                  value: $config.endStrikes, range: 1...5, step: 1)
            }
            SessionSetupSection(title: nil) {
                SessionToggleRow(title: "Giữ âm nền khi thiền",
                                 detail: "Tắt thì mix dừng, chỉ còn chuông.",
                                 isOn: $config.keepMixPlaying)
            }
        }
        .onChange(of: config.bell) { model.previewBell($0) }
        .onChange(of: config.minutes) { minutes in
            if config.intervalMinutes >= minutes { config.intervalMinutes = 0 }
        }
    }

    private func start() {
        model.startMeditation(config)
        if config.keepMixPlaying {
            if !model.mix.layers.isEmpty, !model.isPlaying { model.play() }
        } else if model.isPlaying {
            model.pause()
        }
        onStarted(.run)
    }
}

struct MeditationSetupSheet_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            MeditationSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.savedMixes))
            MeditationSetupSheet(settings: AppSettings(), onClose: {}, onStarted: { _ in })
                .environmentObject(PreviewData.model(.empty))
                .preferredColorScheme(.light)
        }
    }
}
