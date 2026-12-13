// Dữ liệu mẫu cho SwiftUI Preview và DesignSystemGallery (docs/02 mục 10).
// AppModel có `private(set)`, nên mô hình mẫu dựng bằng các hàm công khai (addLayer, startSleepTimer, saveCurrentMix...).

import SwiftUI
import NoizeCore
import NoizeAudio

@MainActor
enum PreviewData {

    enum Scenario {
        /// Mix 3 lớp có phiên ngủ, đang phát.
        case threeLayersSleep
        /// Mix trống.
        case empty
        /// Đủ 8 lớp, đang phát.
        case eightLayers
        /// Mix 3 lớp (đang dừng) kèm 3 mix đã lưu.
        case savedMixes
    }

    private static let bundled = try? CatalogLoader.loadBundled()

    static var catalog: Catalog { bundled?.catalog ?? Catalog.empty }
    static var scenes: [ScenePreset] { bundled?.scenes ?? [] }

    /// Hai âm nhập mẫu (AppModel chưa cho đặt từ ngoài, nên giữ riêng để dựng giao diện).
    static let importedSounds: [ImportedSound] = [
        ImportedSound(name: "Tiếng quạt phòng", fileName: "quat.m4a", durationSeconds: 125),
        ImportedSound(name: "Mưa trên mái tôn", fileName: "mua.m4a", durationSeconds: 340)
    ]

    /// Âm mẫu theo id, không có thì âm đầu tiên của catalog.
    static func sound(_ id: String) -> SoundDefinition? {
        catalog.sound(id) ?? catalog.sounds.first
    }

    static var firstScene: ScenePreset? { scenes.first }

    static func model(_ scenario: Scenario) -> AppModel {
        let model = AppModel(catalog: catalog, scenes: scenes, engine: MockAudioEngine())
        switch scenario {
        case .empty:
            break
        case .threeLayersSleep:
            addLayers(model, ids: ["brown", "rain_light", "fan"], count: 3)
            model.saveCurrentMix(name: "Ngủ sâu", symbol: "moon.zzz", colorHex: "#8C9BFF")
            model.startSleepTimer(minutes: 45, fadeOutSeconds: 60)
            model.play()
        case .eightLayers:
            addLayers(model, ids: [], count: 8)
            model.play()
        case .savedMixes:
            addLayers(model, ids: ["brown", "rain_light"], count: 3)
            model.saveCurrentMix(name: "Ngủ sâu", symbol: "moon.zzz", colorHex: "#8C9BFF")
            model.clearMix()
            addLayers(model, ids: ["pink"], count: 2)
            model.saveCurrentMix(name: "Tập trung", symbol: "brain", colorHex: "#6EE7D8")
            model.clearMix()
            addLayers(model, ids: ["violet", "white"], count: 2)
            model.saveCurrentMix(name: "Che ồn quán cà phê", symbol: "cup.and.saucer", colorHex: "#FB923C")
        }
        model.toast = nil
        return model
    }

    /// Thêm `count` lớp: ưu tiên các id cho trước, thiếu thì lấy âm thuộc nhóm khác nhau trong catalog.
    private static func addLayers(_ model: AppModel, ids: [String], count: Int) {
        var added = 0
        for id in ids where added < count && catalog.sound(id) != nil {
            if model.addLayer(soundID: id) != nil { added += 1 }
        }
        var seenCategories = Set<String>()
        for sound in catalog.sounds where added < count {
            if seenCategories.contains(sound.category) { continue }
            seenCategories.insert(sound.category)
            if model.addLayer(soundID: sound.id) != nil { added += 1 }
        }
    }
}
