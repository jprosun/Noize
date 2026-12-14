// Offline tests of imported sounds and graph rebuilds (docs/03 mục 13, 16, 20).
import AVFoundation
import Foundation
import NoizeCore
import NoizeDSP
import Testing
@testable import NoizeAudio

@Suite struct EngineImportAndRebuildTests {
    private let rate = EngineFixture.sampleRate

    @MainActor
    @Test func testImportedFileTooShortIsRejected() throws {
        let fixture = try EngineFixture()
        let url = TestAudioFile.temporaryURL("short.wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try TestAudioFile.writeSine(to: url, frequency: 440, amplitude: 0.5, seconds: 2, sampleRate: 44_100, channels: 1)
        let sound = ImportedSound(id: UUID(), name: "Ngắn", fileName: url.lastPathComponent, durationSeconds: 2)
        #expect(throws: EngineError.audioFileTooShort) {
            try fixture.engine.registerImported(sound, fileURL: url)
        }
    }

    @MainActor
    @Test func testNonAudioFileIsRejected() throws {
        let fixture = try EngineFixture()
        let url = TestAudioFile.temporaryURL("notes.m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("không phải âm thanh".utf8).write(to: url)
        let sound = ImportedSound(id: UUID(), name: "Lỗi", fileName: url.lastPathComponent, durationSeconds: 0)
        #expect(throws: EngineError.unsupportedAudioFile) {
            try fixture.engine.registerImported(sound, fileURL: url)
        }
    }

    @MainActor
    @Test func testImportedLoopIsSeamlessWithoutUnderruns() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let url = TestAudioFile.temporaryURL("loop.wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try TestAudioFile.writeSine(to: url, frequency: 440, amplitude: 0.5, seconds: 5, sampleRate: 44_100, channels: 1)
        let id = UUID()
        let sound = ImportedSound(id: id, name: "Thử", fileName: url.lastPathComponent, durationSeconds: 5)
        let duration = try engine.registerImported(sound, fileURL: url)
        #expect(abs(duration - 5) < 0.01)

        let layer = EngineFixture.layer("user:\(id.uuidString)")
        _ = try fixture.start(EngineFixture.mix([layer], master: 1), maxVolume: 1, settle: 1.5)
        let runtime = try #require(engine.layerRuntime(for: layer.id))
        let generator = try #require(runtime.importedGenerator)
        // Covers two loop seams (5 s file, 2 s crossfade → 3 s period).
        let out = engine.renderOffline(seconds: 8)
        #expect(Signal.maxJump(out.left[...]) < 0.1)
        #expect(out.left == out.right)
        #expect(generator.underrunCount == 0)
        #expect(abs(Signal.zeroCrossingRate(out.left[...], sampleRate: rate) - 440) < 2)
        // Loudness normalisation to −20 LUFS: the 0.5 sine (−9 dB RMS) gets the measured gain, plus the limiter pre-gain.
        let gain = ImportedFeeder.measureGain(url: url)
        #expect(gain < -10 && gain > -15)
        // Averaged over 8 s: the equal-power seam crossfade of a pure tone with itself moves the level by a few dB
        // around each seam; the −6 dB default (before measuring) would be about 7 dB off.
        let level = Signal.rmsDb(out.left[...])
        let expected = 20 * log10f(0.5 / 2.0.squareRoot().floatValue) + gain + TestSound.limiterPreGainDb
        #expect(abs(level - expected) <= 1.5)
    }

    @MainActor
    @Test func testUnregisterImportedRemovesItsLayers() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let url = TestAudioFile.temporaryURL("stereo.caf")
        defer { try? FileManager.default.removeItem(at: url) }
        try TestAudioFile.writeSine(to: url, frequency: 300, amplitude: 0.3, seconds: 6, sampleRate: 48_000, channels: 2)
        let id = UUID()
        try engine.registerImported(ImportedSound(id: id, name: "Hai kênh", fileName: url.lastPathComponent, durationSeconds: 6),
                                    fileURL: url)
        let layer = EngineFixture.layer("user:\(id.uuidString)")
        _ = try fixture.start(EngineFixture.mix([layer]), settle: 1)
        #expect(engine.attachedLayerCount == 1)
        engine.unregisterImported(id)
        _ = engine.renderOffline(seconds: 3.5)
        #expect(engine.attachedLayerCount == 0)
        #expect(engine.layerRuntime(for: layer.id) == nil)
    }

    @MainActor
    @Test func testSampleRateChangeRebuildsGraphAndResumes() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let layer = EngineFixture.layer(TestSound.tone1k)
        let noise = EngineFixture.layer(TestSound.noise, volume: 0.2)
        _ = try fixture.start(EngineFixture.mix([layer, noise]), settle: 1)
        let generation = try #require(engine.graphContext?.generation)
        let oldSeed = engine.layerRuntime(for: noise.id)?.seed

        engine.simulateConfigurationChange(sampleRate: 44_100)
        #expect(engine.graphContext?.sampleRate == 44_100)
        #expect(engine.graphContext?.generation == generation + 1)
        #expect(engine.isPlaying)
        _ = engine.renderOffline(seconds: 2)
        #expect(engine.engineState == .playing)
        #expect(engine.attachedLayerCount == 2)
        #expect(engine.layerRuntime(for: noise.id)?.seed == oldSeed)
        #expect(engine.layerRuntime(for: layer.id)?.graphGeneration == generation + 1)

        engine.apply(EngineFixture.mix([layer]))
        _ = engine.renderOffline(seconds: 3.5)
        let out = engine.renderOffline(seconds: 1).left
        #expect(abs(Signal.zeroCrossingRate(out[...], sampleRate: 44_100) - 1000) < 5)
        #expect(Signal.rmsDb(out[...]) > -30)
    }

    @MainActor
    @Test func testRebuildWhileStoppedKeepsEngineStopped() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.apply(EngineFixture.mix([EngineFixture.layer(TestSound.tone1k)]))
        engine.simulateConfigurationChange(sampleRate: 44_100)
        #expect(!engine.isPlaying)
        #expect(!engine.isEngineRunning)
        #expect(engine.engineState == .ready)
        #expect(engine.attachedLayerCount == 1)
    }

    @MainActor
    @Test func testBellScheduledBeforeRebuildStillSounds() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.scheduleBell(.singingBowl, strikes: 1, afterSeconds: 1)
        _ = engine.renderOffline(seconds: 0.2)
        engine.simulateConfigurationChange(sampleRate: 44_100)
        let out = engine.renderOffline(seconds: 1.5).left
        let index = try #require(Signal.firstIndex(above: 0.5, in: out))
        #expect(abs(index - Int(0.8 * 44_100)) <= 2 * EngineFixture.blockSize)
        #expect(fixture.bell.strikeCount == 1)
    }
}

private extension Double {
    var floatValue: Float { Float(self) }
}
