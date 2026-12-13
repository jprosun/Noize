// Tiện ích hiển thị cho view, mở rộng AppModel từ phía DesignSystem (không sửa AppModel.swift).

import SwiftUI
import NoizeCore

/// Biểu tượng và nhóm màu của một lớp âm.
struct SoundAppearance {
    let symbol: String
    let fallbackSymbol: String
    /// `SoundCategory.id` hoặc "imported".
    let categoryID: String

    var color: Color { NoizeColor.category(categoryID) }
}

extension AppModel {
    /// Biểu tượng + nhóm của một lớp (âm nhập: waveform, nhóm "imported").
    func appearance(for layer: LayerState) -> SoundAppearance {
        if let sound = catalog.sound(layer.soundID) {
            return SoundAppearance(symbol: sound.symbol, fallbackSymbol: sound.fallbackSymbol, categoryID: sound.category)
        }
        return SoundAppearance(symbol: "waveform", fallbackSymbol: "waveform", categoryID: "imported")
    }

    /// Tóm tắt lớp của mix hiện tại: "Nâu + Mưa nhẹ +2" (3.9).
    var mixSummary: String {
        NoizeFormat.layerSummary(names: mix.layers.map { displayName(for: $0) })
    }
}
