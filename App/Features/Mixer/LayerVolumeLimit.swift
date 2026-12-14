// Giới hạn âm lượng lớp: lớp tần số (nhóm "frequency") tối đa 60% (R-F06-2).

import NoizeCore

enum LayerVolumeLimit {
    static let frequencyMaximum = 0.6

    static func maximum(for sound: SoundDefinition?) -> Double {
        sound?.category == "frequency" ? frequencyMaximum : 1
    }
}
