// Chủ sở hữu: lead. Agent âm KHÔNG sửa file này; chỉ thay ruột file engine của mình.
import Foundation

public enum GeneratorFactory {
    public static func make(_ kind: EngineKind, config: GeneratorConfig) -> SoundGenerator {
        switch kind {
        case .noise: return NoiseEngine(config: config)
        case .rain: return RainEngine(config: config)
        case .thunder: return ThunderEngine(config: config)
        case .water: return WaterEngine(config: config)
        case .waves: return WavesEngine(config: config)
        case .drips: return DripsEngine(config: config)
        case .underwater: return UnderwaterEngine(config: config)
        case .wind: return WindEngine(config: config)
        case .fire: return FireEngine(config: config)
        case .insects: return InsectsEngine(config: config)
        case .frogs: return FrogsEngine(config: config)
        case .birds: return BirdsEngine(config: config)
        case .purr: return PurrEngine(config: config)
        case .heartbeat: return HeartbeatEngine(config: config)
        case .motor: return MotorEngine(config: config)
        case .train: return TrainEngine(config: config)
        case .ticks: return TicksEngine(config: config)
        case .typing: return TypingEngine(config: config)
        case .babble: return BabbleEngine(config: config)
        case .city: return CityEngine(config: config)
        case .shush: return ShushEngine(config: config)
        case .bell: return BellEngine(config: config)
        case .chimes: return ChimesEngine(config: config)
        case .drone: return DroneEngine(config: config)
        case .pluck: return PluckEngine(config: config)
        case .tone: return ToneEngine(config: config)
        }
    }
}
