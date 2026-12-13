// Engine giả để giao diện và Preview chạy được trước khi có engine thật. Chủ sở hữu: lead.

import Foundation
import NoizeCore

@MainActor
public final class MockAudioEngine: AudioEngineControlling {
    public private(set) var isPlaying = false
    public var isHeadphoneRoute = false
    public let events: AsyncStream<EngineEvent>
    private let continuation: AsyncStream<EngineEvent>.Continuation

    public init() {
        var captured: AsyncStream<EngineEvent>.Continuation?
        events = AsyncStream { captured = $0 }
        continuation = captured!
    }

    public func prepare(catalog: Catalog) throws {}
    public func apply(_ mix: MixState) {}
    public func updateLayer(_ layer: LayerState) {}
    public func setLayerParameter(layerID: UUID, key: String, value: Double) {}
    public func setMasterVolume(_ value: Double) {}
    public func setMaxVolume(_ value: Double) {}
    public func setEQ(_ eq: EQSettings) {}

    public func play(fadeInSeconds: Double) throws {
        isPlaying = true
        continuation.yield(.started)
    }

    public func pause(fadeOutSeconds: Double) {
        isPlaying = false
        continuation.yield(.paused)
    }

    public func stop() {
        isPlaying = false
        continuation.yield(.stopped)
    }

    public func scheduleFadeOut(afterSeconds: Double, durationSeconds: Double) {}
    public func cancelScheduledFadeOut() {}
    public func scheduleBell(_ kind: BellKind, strikes: Int, afterSeconds: Double) {}
    public func cancelScheduledBells() {}
    public func playCue(_ cue: CueSound) {}
    public func setNowPlayingProgress(elapsedSeconds: Double?, totalSeconds: Double?) {}

    public func setSpectrumEnabled(_ enabled: Bool) {}

    /// Phổ giả dạng tiếng ồn hồng, đủ để vẽ đồ thị trong Preview.
    public func currentSpectrum() -> [Float] {
        (0..<64).map { index in -30 - Float(index) * 0.35 + Float.random(in: -3...3) }
    }

    public func preview(soundID: String, seconds: Double) {}
    public func stopPreview() {}

    @discardableResult
    public func registerImported(_ sound: ImportedSound, fileURL: URL) throws -> TimeInterval {
        sound.durationSeconds
    }

    public func unregisterImported(_ id: UUID) {}
    public func setMixWithOthers(_ enabled: Bool) {}
}
