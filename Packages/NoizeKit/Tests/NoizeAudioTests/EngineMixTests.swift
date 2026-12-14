// Offline tests of layers, EQ, preview, bells and spectrum (docs/03 mục 20).
import Foundation
import NoizeCore
import NoizeDSP
import Testing
@testable import NoizeAudio

@Suite struct EngineMixTests {
    private let rate = EngineFixture.sampleRate
    private let block = EngineFixture.blockSize

    // MARK: Layers

    @MainActor
    @Test func testAddingAndRemovingLayersDoesNotClick() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let first = EngineFixture.layer(TestSound.tone750)
        _ = try fixture.start(EngineFixture.mix([first]), maxVolume: 0.5, settle: 1.5)
        let steady = Signal.maxJump(engine.renderOffline(seconds: 0.2).left[...])
        // The added layer is a cosine: switched in at once it would jump by its full amplitude (≈ 10 × steady).
        let second = EngineFixture.layer(TestSound.cosine750)
        engine.apply(EngineFixture.mix([first, second]))
        let added = engine.renderOffline(seconds: 2).left
        engine.apply(EngineFixture.mix([first]))
        let removed = engine.renderOffline(seconds: 2).left
        #expect(steady > 0.01)
        #expect(Signal.maxJump(added[...]) < 2.2 * steady)
        #expect(Signal.maxJump(removed[...]) < 2.2 * steady)
    }

    @MainActor
    @Test func testRemovedLayerIsDetachedFromGraph() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let baseline = engine.attachedNodeCount
        let layer = EngineFixture.layer(TestSound.tone750)
        _ = try fixture.start(EngineFixture.mix([layer]), settle: 0.5)
        #expect(engine.attachedNodeCount == baseline + 1)
        #expect(engine.attachedLayerCount == 1)
        engine.apply(EngineFixture.mix([]))
        let out = engine.renderOffline(seconds: 3.5).left
        #expect(engine.attachedNodeCount == baseline)
        #expect(engine.attachedLayerCount == 0)
        #expect(engine.retiringLayerCount == 0)
        #expect(engine.layerRuntime(for: layer.id) == nil)
        #expect(Signal.rmsDb(out, from: Int(3 * rate), count: Int(0.4 * rate)) < -100)
    }

    @MainActor
    @Test func testChangingSoundOfLayerReplacesGenerator() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        var layer = EngineFixture.layer(TestSound.tone750)
        _ = try fixture.start(EngineFixture.mix([layer]), settle: 1)
        let before = engine.renderOffline(seconds: 0.5).left
        #expect(abs(Signal.zeroCrossingRate(before[...], sampleRate: rate) - 750) < 10)
        layer.soundID = TestSound.tone100
        engine.updateLayer(layer)
        _ = engine.renderOffline(seconds: 3.5)
        let after = engine.renderOffline(seconds: 0.5).left
        #expect(abs(Signal.zeroCrossingRate(after[...], sampleRate: rate) - 100) < 5)
        #expect(engine.attachedLayerCount == 1)
        #expect(engine.layerRuntime(for: layer.id)?.soundID == TestSound.tone100)
    }

    @MainActor
    @Test func testMixKeepsAtMostEightLayersWithSlotSeeds() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let layers = (0..<10).map { _ in EngineFixture.layer(TestSound.noise, volume: 0.3) }
        _ = try fixture.start(EngineFixture.mix(layers), settle: 0.5)
        #expect(engine.attachedLayerCount == 8)
        for (slot, layer) in layers.prefix(8).enumerated() {
            #expect(engine.layerRuntime(for: layer.id)?.seed == LayerSeed.make(soundID: TestSound.noise, slot: slot))
        }
        #expect(engine.layerRuntime(for: layers[8].id) == nil)
    }

    @MainActor
    @Test func testUnknownSoundIsSkippedWithoutStoppingOthers() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        let good = EngineFixture.layer(TestSound.tone750)
        let bad = EngineFixture.layer("does_not_exist")
        let out = try fixture.start(EngineFixture.mix([bad, good]), settle: 1)
        #expect(engine.attachedLayerCount == 1)
        #expect(Signal.rmsDb(out.left, from: Int(0.5 * rate), count: Int(0.4 * rate)) > -20)
    }

    @MainActor
    @Test func testLayerVolumeFollowsSquareCurve() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        var layer = EngineFixture.layer(TestSound.tone750)
        _ = try fixture.start(EngineFixture.mix([layer]), maxVolume: 0.5, settle: 1.5)
        let full = Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...])
        layer.volume = 0.5
        engine.updateLayer(layer)
        _ = engine.renderOffline(seconds: 0.5)
        let half = Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...])
        #expect(abs((full - half) - 12) <= 0.5)
    }

    @MainActor
    @Test func testMutedLayerIsSilent() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        var layer = EngineFixture.layer(TestSound.tone750)
        _ = try fixture.start(EngineFixture.mix([layer]), settle: 1)
        layer.muted = true
        engine.updateLayer(layer)
        _ = engine.renderOffline(seconds: 0.5)
        #expect(Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...]) < -80)
    }

    // MARK: EQ

    @MainActor
    @Test func testHighCutRemovesAtLeast30dBAbove4kHz() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.noise)]), maxVolume: 0.5, settle: 1)
        let flat = engine.renderOffline(seconds: 2).left
        var eq = EQSettings()
        eq.highCutHz = 1000
        engine.setEQ(eq)
        _ = engine.renderOffline(seconds: 0.5)
        let cut = engine.renderOffline(seconds: 2).left
        let flatHigh = Signal.bandPowerDb(flat, sampleRate: rate, lowHz: 4000, highHz: 20_000)
        let cutHigh = Signal.bandPowerDb(cut, sampleRate: rate, lowHz: 4000, highHz: 20_000)
        #expect(flatHigh - cutHigh >= 30)
        let flatLow = Signal.bandPowerDb(flat, sampleRate: rate, lowHz: 100, highHz: 500)
        let cutLow = Signal.bandPowerDb(cut, sampleRate: rate, lowHz: 100, highHz: 500)
        #expect(abs(flatLow - cutLow) <= 1)
    }

    @MainActor
    @Test func testLowCutRemovesLowTone() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone100)]), maxVolume: 0.5, settle: 1)
        let flat = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        var eq = EQSettings()
        eq.lowCutHz = 500
        engine.setEQ(eq)
        _ = engine.renderOffline(seconds: 0.5)
        let cut = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        #expect(flat - cut >= 30)
    }

    @MainActor
    @Test func testBandCutAndBoostCompensation() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone1k)]), maxVolume: 0.5, settle: 1)
        let flat = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        var eq = EQSettings()
        eq.bands[5] = -12   // 1 kHz
        engine.setEQ(eq)
        _ = engine.renderOffline(seconds: 0.5)
        let cut = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        #expect(abs((flat - cut) - 12) <= 1)

        // A +6 dB boost elsewhere lowers the whole EQ by the power mean of the bands to keep headroom.
        eq = EQSettings()
        eq.bands[1] = 6     // 63 Hz, far from the 1 kHz tone
        engine.setEQ(eq)
        _ = engine.renderOffline(seconds: 0.5)
        let compensated = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        let delta = Float(10 * log10((9 + pow(10, 0.6)) / 10))   // power mean of nine 0 dB bands and one +6 dB band
        #expect(abs((flat - compensated) - delta) <= 0.3)
    }

    @MainActor
    @Test func testLargeEQChangeIsRampedWithoutClicks() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone1k)]), maxVolume: 0.5, settle: 1)
        var eq = EQSettings()
        eq.bands = Array(repeating: -18, count: 10)
        engine.setEQ(eq)
        let out = engine.renderOffline(seconds: 0.5).left
        // A 1 kHz sine at 0.25 (0.125 + 6 dB pre-gain) moves at most 0.0327 per sample; an unramped −18 dB
        // step could jump by up to 0.22.
        #expect(Signal.maxJump(out[...]) < 0.04)
    }

    // MARK: Preview

    @MainActor
    @Test func testPreviewDucksMixBy10dBAndRestores() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), maxVolume: 0.5, settle: 1.5)
        let reference = Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...])
        engine.preview(soundID: TestSound.silent, seconds: 3)
        _ = engine.renderOffline(seconds: 0.5)
        let ducked = Signal.rmsDb(engine.renderOffline(seconds: 1.5).left[...])
        #expect(abs((reference - ducked) - 10) <= 0.5)
        _ = engine.renderOffline(seconds: 2.5)
        let restored = Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...])
        #expect(abs(restored - reference) <= 0.2)
        #expect(engine.isPlaying)
    }

    @MainActor
    @Test func testPreviewPlaysWhileStoppedAndEngineSleepsAfter() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.preview(soundID: TestSound.tone1k, seconds: 2)
        #expect(!engine.isPlaying)
        #expect(engine.isEngineRunning)
        let out = engine.renderOffline(seconds: 2.5).left
        // Static gain 1 × master 1 × 0.25 amplitude sine = −15 dBFS RMS, +6 dB limiter pre-gain at the plateau.
        let plateau = Signal.rmsDb(out, from: Int(0.7 * rate), count: Int(0.6 * rate))
        #expect(abs(plateau - (-15 + TestSound.limiterPreGainDb)) <= 0.5)
        #expect(Signal.rmsDb(out, from: Int(2.1 * rate), count: Int(0.3 * rate)) < -80)
        _ = engine.renderOffline(seconds: 1.5)
        #expect(engine.engineState == .paused)
        #expect(!engine.isEngineRunning)
        #expect(!fixture.events().contains(.started))
    }

    @MainActor
    @Test func testStopPreviewFadesQuickly() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.preview(soundID: TestSound.tone1k, seconds: 10)
        _ = engine.renderOffline(seconds: 1)
        engine.stopPreview()
        let out = engine.renderOffline(seconds: 1).left
        #expect(Signal.rmsDb(out, from: Int(0.5 * rate), count: Int(0.4 * rate)) < -80)
        // The 1 kHz sine at 0.5 (0.25 + 6 dB) moves at most 0.0654 per sample.
        #expect(Signal.maxJump(out[...]) < 0.07)
    }

    // MARK: Bells and cues

    @MainActor
    @Test func testBellStrikesOnTimeWithinOneBlock() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.scheduleBell(.singingBowl, strikes: 1, afterSeconds: 0.5)
        let out = engine.renderOffline(seconds: 1).left
        let index = try #require(Signal.firstIndex(above: 0.5, in: out))
        #expect(abs(index - Int(0.5 * rate)) <= block)
        #expect(fixture.bell.strikeCount == 1)
        #expect(fixture.bell.lastKind == BellScheduler.code(for: .singingBowl))
        #expect(!engine.isPlaying)
    }

    @MainActor
    @Test func testRepeatedStrikesFollowIntervalAndVelocity() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.scheduleBell(.chime, strikes: 3, afterSeconds: 0.2)
        let out = engine.renderOffline(seconds: 6).left
        var onsets: [Int] = []
        var search = 0
        while let index = Signal.firstIndex(above: 0.4, in: out, from: search) {
            onsets.append(index)
            search = index + block
        }
        #expect(onsets.count == 3)
        for (strike, onset) in onsets.enumerated() {
            let expected = Int((0.2 + 2.5 * Double(strike)) * rate)
            #expect(abs(onset - expected) <= block)
        }
        #expect(fixture.bell.velocities == [1, 0.9, 0.8])
    }

    @MainActor
    @Test func testCancelledBellNeverSounds() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.scheduleBell(.gong, strikes: 1, afterSeconds: 1)
        _ = engine.renderOffline(seconds: 0.85)
        engine.cancelScheduledBells()
        let out = engine.renderOffline(seconds: 1.5).left
        #expect(Signal.peak(out) < 0.01)
        #expect(fixture.bell.strikeCount == 0)
    }

    @MainActor
    @Test func testBellDuringPlaybackIsNotAffectedByLimiterOrMix() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.quietTone)], master: 1), maxVolume: 1, settle: 1)
        engine.scheduleBell(.templeBell, strikes: 1, afterSeconds: 0.3)
        let out = engine.renderOffline(seconds: 0.6).left
        let index = try #require(Signal.firstIndex(above: 0.6, in: out))
        #expect(abs(index - Int(0.3 * rate)) <= block)
        #expect(engine.isPlaying)
    }

    @MainActor
    @Test func testCuePlaysImmediately() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(1)
        engine.playCue(.breatheIn)
        let out = engine.renderOffline(seconds: 0.2).left
        let index = try #require(Signal.firstIndex(above: 0.5, in: out))
        #expect(index < block * 2)
        #expect(fixture.bell.cueCount == 1)
    }

    @MainActor
    @Test func testBellGainHasAudibleFloorAtLowVolume() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setMaxVolume(1)
        engine.setMasterVolume(0.1)
        engine.scheduleBell(.singingBowl, strikes: 1, afterSeconds: 0.2)
        let out = engine.renderOffline(seconds: 0.5).left
        #expect(abs(Signal.peak(out) - 0.15) < 0.01)
    }

    // MARK: Spectrum

    @MainActor
    @Test func testSpectrumPeaksAtToneBand() async throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        engine.setSpectrumEnabled(true)
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone1k)]), maxVolume: 0.5, settle: 0.5)
        var bands = engine.currentSpectrum()
        for _ in 0..<100 {
            _ = engine.renderOffline(seconds: 0.1)
            try await Task.sleep(nanoseconds: 10_000_000)
            bands = engine.currentSpectrum()
            if (bands.max() ?? -90) > -40 { break }
        }
        #expect(bands.count == 64)
        let peak = try #require(bands.indices.max { bands[$0] < bands[$1] })
        // Log bands 20 Hz…20 kHz: 1 kHz falls in band ≈ 64 × log(50)/log(1000) ≈ 36.
        #expect(abs(peak - 36) <= 1)
        #expect(bands[peak] > -40)
        #expect(bands[10] < bands[peak] - 30)
    }

    @MainActor
    @Test func testSpectrumOffReturnsFloor() throws {
        let fixture = try EngineFixture()
        let bands = fixture.engine.currentSpectrum()
        #expect(bands.count == 64)
        #expect(bands.allSatisfy { $0 <= -90 })
    }
}
