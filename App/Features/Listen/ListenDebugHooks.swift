// Móc chỉ có ở bản Debug: dựng trạng thái chụp ảnh qua tham số khởi động, chỉ dùng các hàm công khai của AppModel.
//   -noizeSkipOnboarding        bỏ qua màn Lần đầu mở
//   -noizeTheme dark|light|system
//   -noizePurposes meditate,focus   (đặt `settings.purposes` theo thứ tự đã chọn)
//   -noizeScenario saved|empty|eight   (saved = 3 mix đã lưu, empty = mix trống, eight = đủ 8 lớp)
// Ví dụ: xcrun simctl launch <udid> <bundle id> -noizeSkipOnboarding -noizeTheme light -noizeScenario saved

#if DEBUG
import SwiftUI
import NoizeCore

@MainActor
enum ListenDebugHooks {
    private static var didRun = false

    static func runOnce(on model: AppModel) {
        guard !didRun else { return }
        didRun = true
        let arguments = ProcessInfo.processInfo.arguments

        func value(after key: String) -> String? {
            guard let index = arguments.firstIndex(of: key), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }

        if arguments.contains("-noizeSkipOnboarding") {
            model.completeOnboarding(purposes: [], startScene: nil)
        }
        if let theme = value(after: "-noizeTheme"), let choice = ThemeChoice(rawValue: theme) {
            model.updateSettings { $0.theme = choice }
        }
        if let list = value(after: "-noizePurposes") {
            let purposes = list.split(separator: ",").compactMap { Purpose(rawValue: String($0)) }
            model.updateSettings { $0.purposes = purposes }
        }
        switch value(after: "-noizeScenario") {
        case "saved": buildSavedScenario(model)
        case "empty": model.clearMix()
        case "eight": buildEightLayers(model)
        default: break
        }
        model.toast = nil
    }

    private static func buildSavedScenario(_ model: AppModel) {
        model.clearMix()
        ["brown", "rain_light", "fan"].forEach { model.addLayer(soundID: $0) }
        model.saveCurrentMix(name: "Ngủ sâu", symbol: "moon.zzz", colorHex: "#8C9BFF")
        model.clearMix()
        model.addLayer(soundID: "pink")
        model.saveCurrentMix(name: "Tập trung", symbol: "brain.head.profile", colorHex: "#6EE7D8")
        model.clearMix()
        ["violet", "white"].forEach { model.addLayer(soundID: $0) }
        model.saveCurrentMix(name: "Che ồn quán cà phê", symbol: "cup.and.saucer", colorHex: "#FB923C")
    }

    private static func buildEightLayers(_ model: AppModel) {
        model.clearMix()
        var seen = Set<String>()
        for sound in model.catalog.sounds where model.mix.layers.count < MixState.maxLayers {
            if seen.insert(sound.category).inserted { model.addLayer(soundID: sound.id) }
        }
        model.play()
    }
}
#endif
