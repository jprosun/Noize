// HỢP ĐỒNG DỮ LIỆU — chủ sở hữu: lead. Agent khác chỉ đọc; muốn đổi thì ghi docs/CONTRACT-CHANGES.md.
// Soạn khi chưa có Xcode để biên dịch thử: ở Đợt 0 lead biên dịch, sửa lỗi cú pháp, giữ nguyên tên và ý nghĩa.
// Thêm trường mới ở bản sau: khai báo Optional để file JSON cũ vẫn đọc được.

import Foundation

// MARK: - Danh mục âm (Resources/catalog.json)

public struct SoundCategory: Codable, Identifiable, Hashable, Sendable {
    public let id: String              // "noise", "rain", ...
    public let name: String            // "Tiếng ồn màu"
    public let symbol: String          // SF Symbol có từ iOS 16
    public let fallbackSymbol: String  // dùng khi `symbol` không có trên máy
    public let colorHex: String        // "#A78BFA"
}

public struct ParamSpec: Codable, Hashable, Sendable {
    public let min: Double
    public let max: Double
    public let defaultValue: Double
    public let label: String?          // có nhãn = người dùng được chỉnh
    public let unit: String?           // "", "Hz", "giây", "nhịp/phút", "người"
    public let step: Double?

    public var isExposed: Bool { label != nil }

    enum CodingKeys: String, CodingKey {
        case min, max, label, unit, step
        case defaultValue = "default"
    }
}

public struct EngineSpec: Codable, Hashable, Sendable {
    public let variants: [String]
    public let params: [String: ParamSpec]
    public let exposedOrder: [String]  // thứ tự hiện thanh trượt trong bảng chỉnh lớp
}

public struct SoundDefinition: Codable, Identifiable, Hashable, Sendable {
    public let id: String              // "rain_light"
    public let name: String            // "Mưa nhẹ"
    public let category: String        // id của SoundCategory
    public let symbol: String
    public let fallbackSymbol: String
    public let engine: String          // rawValue của NoizeDSP.EngineKind
    public let variant: String
    public let params: [String: Double]
    public let defaultVolume: Double   // 0…1, âm lượng khi vừa thêm vào mix
    public let gainDb: Double          // hiệu chỉnh độ to, điền bằng scripts/calibrate-loudness
    public let needsHeadphones: Bool   // binaural
    public let isTonal: Bool
    public let tags: [String]          // "sleep", "focus", "relax", "meditate", "mask", "baby"
    public let description: String
    public let hiddenParams: [String]? // tham số có nhãn nhưng không áp dụng cho âm này (vd. beatHz của âm đơn tần)
}

public struct Catalog: Codable, Sendable {
    public let schemaVersion: Int
    public let categories: [SoundCategory]
    public let engines: [String: EngineSpec]
    public let sounds: [SoundDefinition]

    public init(schemaVersion: Int, categories: [SoundCategory], engines: [String: EngineSpec], sounds: [SoundDefinition]) {
        self.schemaVersion = schemaVersion
        self.categories = categories
        self.engines = engines
        self.sounds = sounds
    }

    public static let empty = Catalog(schemaVersion: 1, categories: [], engines: [:], sounds: [])

    public func sound(_ id: String) -> SoundDefinition? { sounds.first { $0.id == id } }
    public func category(_ id: String) -> SoundCategory? { categories.first { $0.id == id } }

    /// Tham số cuối của một lớp: mặc định của engine ← giá trị của âm ← ghi đè của người dùng.
    public func resolvedParams(for sound: SoundDefinition, overrides: [String: Double] = [:]) -> [String: Double] {
        var result: [String: Double] = [:]
        if let spec = engines[sound.engine] {
            for (key, param) in spec.params { result[key] = param.defaultValue }
        }
        for (key, value) in sound.params { result[key] = value }
        for (key, value) in overrides { result[key] = value }
        return result
    }

    /// Các tham số người dùng chỉnh được của một âm, theo `exposedOrder`.
    public func exposedParams(for sound: SoundDefinition) -> [(key: String, spec: ParamSpec)] {
        guard let engine = engines[sound.engine] else { return [] }
        let hidden = Set(sound.hiddenParams ?? [])
        return engine.exposedOrder.compactMap { key in
            guard !hidden.contains(key), let spec = engine.params[key], spec.isExposed else { return nil }
            return (key: key, spec: spec)
        }
    }
}

// MARK: - Mix

public struct LayerState: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var soundID: String          // id trong catalog, hoặc "user:<UUID>" cho âm nhập
    public var volume: Double           // 0…1
    public var pan: Double              // −1…1
    public var muted: Bool
    public var lowCutHz: Double         // 20…2000; 20 = tắt
    public var highCutHz: Double        // 200…20 000; 20 000 = tắt
    public var animate: Double          // 0…1; 0 = tắt
    public var params: [String: Double] // ghi đè tham số có nhãn

    public init(id: UUID = UUID(), soundID: String, volume: Double, pan: Double = 0, muted: Bool = false,
                lowCutHz: Double = 20, highCutHz: Double = 20_000, animate: Double = 0, params: [String: Double] = [:]) {
        self.id = id
        self.soundID = soundID
        self.volume = volume
        self.pan = pan
        self.muted = muted
        self.lowCutHz = lowCutHz
        self.highCutHz = highCutHz
        self.animate = animate
        self.params = params
    }

    public static func importedSoundID(_ id: UUID) -> String { "user:\(id.uuidString)" }
    public var importedID: UUID? {
        guard soundID.hasPrefix("user:") else { return nil }
        return UUID(uuidString: String(soundID.dropFirst(5)))
    }
}

public struct NotchSettings: Codable, Hashable, Sendable {
    public var enabled: Bool = false
    public var frequencyHz: Double = 4000
    public var widthOctaves: Double = 1
    public init() {}
}

public struct EQSettings: Codable, Hashable, Sendable {
    public static let bandFrequencies: [Double] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let gainRange: ClosedRange<Double> = -18...6
    public static let lowCutRange: ClosedRange<Double> = 20...1000
    public static let highCutRange: ClosedRange<Double> = 1000...20_000

    public var lowCutHz: Double = 20
    public var highCutHz: Double = 20_000
    public var tilt: Double = 0                                       // −1 trầm … +1 sáng
    public var bands: [Double] = Array(repeating: 0, count: 10)      // dB
    public var notch: NotchSettings = NotchSettings()                 // Bản 2

    public init() {}
    public static let flat = EQSettings()
}

public struct MixState: Codable, Hashable, Sendable {
    public static let maxLayers = 8

    public var title: String = "Mix của bạn"
    public var layers: [LayerState] = []
    public var masterVolume: Double = 0.7
    public var eq: EQSettings = .flat
    /// Nguồn của mix: "scene:<id bộ âm>" hoặc "saved:<UUID>"; nil = người dùng tự trộn.
    public var sourceID: String? = nil
    /// true khi người dùng đã chỉnh mix sau khi áp bộ âm hoặc mix đã lưu (hiện hậu tố "(đã chỉnh)").
    public var isEdited: Bool? = nil

    public init() {}
}

// MARK: - Bộ âm có sẵn (Resources/scenes.json)

public enum Purpose: String, Codable, CaseIterable, Sendable {
    case sleep, focus, relax, meditate, mask, baby, frequency
}

public struct SceneLayer: Codable, Hashable, Sendable {
    public let sound: String
    public let volume: Double
    public let pan: Double?
    public let lowCutHz: Double?
    public let highCutHz: Double?
    public let animate: Double?
    public let params: [String: Double]?
}

public struct ScenePreset: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let purpose: Purpose
    public let symbol: String
    public let fallbackSymbol: String
    public let gradient: [String]      // hai mã màu hex cho thẻ
    public let layers: [SceneLayer]
    public let eq: EQSettings?
    public let timer: TimerSpec?
    public let note: String?
}

public struct ScenesFile: Codable, Sendable {
    public let schemaVersion: Int
    public let scenes: [ScenePreset]
}

// MARK: - Dữ liệu người dùng

public struct SavedMix: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var colorHex: String
    public var mix: MixState
    public var createdAt: Date
    public var updatedAt: Date
    public var sortIndex: Int

    public init(id: UUID = UUID(), name: String, symbol: String, colorHex: String, mix: MixState,
                createdAt: Date = Date(), updatedAt: Date = Date(), sortIndex: Int) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.mix = mix
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sortIndex = sortIndex
    }
}

public struct ImportedSound: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var fileName: String        // tên file trong Application Support/Noize/Imported/
    public var durationSeconds: Double
    public var addedAt: Date

    public init(id: UUID = UUID(), name: String, fileName: String, durationSeconds: Double, addedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.durationSeconds = durationSeconds
        self.addedAt = addedAt
    }
}

public enum ThemeChoice: String, Codable, CaseIterable, Sendable {
    case dark, light, system
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var schemaVersion: Int = 1
    public var theme: ThemeChoice = .dark
    public var maxVolume: Double = 0.85               // giới hạn an toàn, 0,3…1
    public var fadeInSeconds: Double = 3
    public var defaultFadeOutSeconds: Double = 60
    public var mixWithOthers: Bool = false
    public var keepScreenOnInSleepScreen: Bool = true
    public var haptics: Bool = true
    public var purposes: [Purpose] = []
    public var onboardingDone: Bool = false
    public var tinnitusHz: Double? = nil              // Bản 2
    public var lastSceneID: String? = nil
    /// Khóa lời nhắc đã chọn "Không nhắc lại": highVolume, highFrequency, binauralHeadphones, frequencyInfo, babyDistance.
    public var dismissedHints: [String]? = nil
    /// Cấu hình phiên lần trước, để sheet thiết lập mở ra đúng lựa chọn cũ.
    public var lastSleepMinutes: Int? = nil
    public var lastSleepFadeSeconds: Int? = nil
    public var lastPomodoro: PomodoroConfig? = nil
    public var lastMeditation: MeditationConfig? = nil
    public var lastBreathing: BreathingConfig? = nil

    public init() {}
}

// MARK: - Phiên (hẹn giờ ngủ, Pomodoro, thiền, thở)

public enum SessionKind: String, Codable, CaseIterable, Sendable {
    case sleep, pomodoro, meditation, breathing
}

public enum BellKind: String, Codable, CaseIterable, Sendable {
    case singingBowl = "singing_bowl"
    case templeBell = "temple_bell"
    case gong
    case chime
}

public struct PomodoroConfig: Codable, Hashable, Sendable {
    public var focusMinutes: Int = 25
    public var shortBreakMinutes: Int = 5
    public var longBreakMinutes: Int = 15
    public var cyclesBeforeLongBreak: Int = 4
    public var totalCycles: Int = 4                   // số chu kỳ tập trung rồi dừng
    public var autoStartNext: Bool = true
    public var breakSceneID: String? = "relax_waterfall"
    public var chime: BellKind = .chime
    public init() {}
}

public struct MeditationConfig: Codable, Hashable, Sendable {
    public var minutes: Int = 15
    public var warmupSeconds: Int = 10
    public var intervalMinutes: Int = 0               // 0 = không có chuông giữa
    public var bell: BellKind = .singingBowl
    public var startStrikes: Int = 1
    public var endStrikes: Int = 3
    public var keepMixPlaying: Bool = true
    public init() {}
}

public struct BreathingPattern: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let inhale: Double
    public let holdIn: Double
    public let exhale: Double
    public let holdOut: Double

    public init(id: String, name: String, inhale: Double, holdIn: Double, exhale: Double, holdOut: Double) {
        self.id = id
        self.name = name
        self.inhale = inhale
        self.holdIn = holdIn
        self.exhale = exhale
        self.holdOut = holdOut
    }

    public var cycleSeconds: Double { inhale + holdIn + exhale + holdOut }

    public static let box = BreathingPattern(id: "box", name: "Thở hộp 4-4-4-4", inhale: 4, holdIn: 4, exhale: 4, holdOut: 4)
    public static let relax478 = BreathingPattern(id: "relax478", name: "Thư giãn 4-7-8", inhale: 4, holdIn: 7, exhale: 8, holdOut: 0)
    public static let coherent = BreathingPattern(id: "coherent", name: "Cân bằng 5,5-5,5", inhale: 5.5, holdIn: 0, exhale: 5.5, holdOut: 0)
    public static let calm = BreathingPattern(id: "calm", name: "Dịu nhẹ 4-6", inhale: 4, holdIn: 0, exhale: 6, holdOut: 0)
    public static let presets: [BreathingPattern] = [.box, .relax478, .coherent, .calm]
}

public struct BreathingConfig: Codable, Hashable, Sendable {
    public var pattern: BreathingPattern = .coherent
    public var minutes: Int = 5
    public var toneCues: Bool = true
    public var haptics: Bool = true
    public init() {}
}

/// Gợi ý hẹn giờ đi kèm một bộ âm, hoặc cấu hình phiên đang chạy.
public struct TimerSpec: Codable, Hashable, Sendable {
    public var kind: SessionKind
    public var minutes: Int?
    public var fadeOutSeconds: Int?
    public var pomodoro: PomodoroConfig?
    public var meditation: MeditationConfig?
    public var breathing: BreathingConfig?

    public init(kind: SessionKind, minutes: Int? = nil, fadeOutSeconds: Int? = nil,
                pomodoro: PomodoroConfig? = nil, meditation: MeditationConfig? = nil, breathing: BreathingConfig? = nil) {
        self.kind = kind
        self.minutes = minutes
        self.fadeOutSeconds = fadeOutSeconds
        self.pomodoro = pomodoro
        self.meditation = meditation
        self.breathing = breathing
    }
}
