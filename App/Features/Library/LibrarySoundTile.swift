// Ô âm của tab Âm thanh, nối AppModel. Giống `ModelSoundTile` nhưng thêm lời nhắc một lần khi vừa thêm âm
// (binaural cần tai nghe, âm tần số, ru bé) và báo kết quả lên `onHint`.

import SwiftUI
import NoizeCore

struct LibrarySoundTile: View {
    @EnvironmentObject private var model: AppModel
    let sound: SoundDefinition
    var onDetail: () -> Void
    var onHint: (SoundHint) -> Void

    var body: some View {
        let layer = model.mix.layers.first { $0.soundID == sound.id }
        SoundTile(
            title: sound.name, symbol: sound.symbol, fallbackSymbol: sound.fallbackSymbol,
            categoryID: sound.category, soundID: sound.id,
            isActive: layer != nil, volume: layer?.volume ?? 0,
            needsHeadphones: sound.needsHeadphones,
            isDimmed: !model.canAddLayer,
            onTap: { toggle(wasActive: layer != nil) },
            onPreview: { model.preview(soundID: sound.id) },
            onDetail: onDetail)
    }

    private func toggle(wasActive: Bool) {
        if !wasActive && !model.canAddLayer {
            NoizeHaptics.warning()
        } else {
            NoizeHaptics.tap()
        }
        model.toggleLayer(soundID: sound.id)
        if !wasActive, model.isActive(soundID: sound.id),
           let hint = SoundHintCenter.hint(afterAdding: sound, model: model) {
            onHint(hint)
        }
    }
}

/// Ô âm nhập (nhóm "Của bạn"): giữ lâu hiện menu hành động (xử lý ở LibraryView).
struct LibraryImportedTile: View {
    @EnvironmentObject private var model: AppModel
    let sound: ImportedSound
    var onActions: () -> Void

    var body: some View {
        let soundID = LayerState.importedSoundID(sound.id)
        let layer = model.mix.layers.first { $0.soundID == soundID }
        SoundTile(
            title: sound.name, symbol: "waveform", fallbackSymbol: "waveform",
            categoryID: "imported", soundID: soundID,
            isActive: layer != nil, volume: layer?.volume ?? 0,
            isDimmed: !model.canAddLayer,
            onTap: {
                if layer == nil && !model.canAddLayer { NoizeHaptics.warning() } else { NoizeHaptics.tap() }
                model.toggleLayer(soundID: soundID)
            },
            onPreview: nil,
            onDetail: onActions)
    }
}
