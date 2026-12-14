// Offline tests of NoizeAudioEngine: clock, fades, sleep timer, volume, limiter, determinism (docs/03 mục 20).
import Foundation
import NoizeCore
import NoizeDSP
import Testing
@testable import NoizeAudio

@Suite struct EngineTransportTests {
    private let rate = EngineFixture.sampleRate
    private let block = EngineFixture.blockSize

    @MainActor
    @Test func testPlayBeforePrepareThrowsNotPrepared() {
        let engine = NoizeAudioEngine(testMode: .offline(sampleRate: 48_000, blockSize: 512), clock: TestClock())
        #expect(throws: EngineError.notPrepared) {
            try engine.play(fadeInSeconds: 1)
        }
        #expect(!engine.isPlaying)
    }

    @MainActor
    @Test func testPrepareBuildsGraphAtRequestedSampleRate() throws {
        let fixture = try EngineFixture()
        #expect(fixture.engine.engineState == .ready)
        #expect(fixture.engine.graphContext?.sampleRate == 48_000)
        #expect(!fixture.engine.isEngineRunning)
    }

    @MainActor
    @Test func testLayersShareOneClock() throws {
        let fixture = try EngineFixture(traceClocks: true)
        let first = EngineFixture.layer(TestSound.tone750)
        let second = EngineFixture.layer(TestSound.noise)
        _ = try fixture.start(EngineFixture.mix([first, second]), settle: 1)
        let a = try #require(fixture.engine.layerRuntime(for: first.id)?.trace).snapshot()
        let b = try #require(fixture.engine.layerRuntime(for: second.id)?.trace).snapshot()
        #expect(a.count >= 90)
        #expect(a == b)
        for index in a.indices.dropFirst() {
            #expect(a[index] - a[index - 1] == Double(block))
        }
        #expect(fixture.engine.graphContext?.shared.discontinuityCount == 0)
    }

    @MainActor
    @Test func testFadeInReachesFullLevelAfterOneSecond() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1.5)
        engine.pause(fadeOutSeconds: 0.1)
        _ = engine.renderOffline(seconds: 0.6)
        #expect(engine.engineState == .paused)
        #expect(!engine.isEngineRunning)

        try engine.play(fadeInSeconds: 1)
        let out = engine.renderOffline(seconds: 2.5).left
        let latency = engine.mixLatencyFrames
        let steady = Signal.rmsDb(out, from: Int(2 * rate), count: Int(0.4 * rate))
        let first = Signal.rmsDb(out, from: latency, count: block)
        let middle = Signal.rmsDb(out, from: Int(0.5 * rate) + latency, count: block)
        let atOneSecond = Signal.rmsDb(out, from: Int(rate) + block + latency, count: block)
        #expect(first <= steady - 40)
        #expect(middle < steady - 3)
        #expect(atOneSecond >= steady - 0.5)
        #expect(engine.engineState == .playing)
    }

    @MainActor
    @Test func testSleepTimerFadesOnScheduleAndStops() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 2)
        let reference = Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...])
        let scheduledAt = fixture.clock.now
        engine.scheduleFadeOut(afterSeconds: 1, durationSeconds: 2)
        let out = engine.renderOffline(seconds: 4).left
        let latency = engine.mixLatencyFrames

        var start = latency
        while start + block <= Int(rate) - block + latency {
            let level = Signal.rmsDb(out, from: start, count: block)
            #expect(abs(level - reference) <= 0.1, "level changed before the fade at frame \(start)")
            start += block
        }
        #expect(Signal.rmsDb(out, from: Int(1.5 * rate) + latency, count: block) < reference - 1)
        let midpoint = Signal.rmsDb(out, from: Int(2 * rate) + latency - block / 2, count: block)
        #expect(abs(midpoint - (reference - 6)) <= 1.5)
        let tail = Int(3 * rate) + block + latency
        #expect(Signal.rmsDb(out, from: tail, count: out.count - tail) <= reference - 60)

        let completed = try #require(engine.recordedEvents.first { $0.event == .fadeOutCompleted })
        let delay = completed.time.timeIntervalSince(scheduledAt) - 3
        #expect(delay >= 0 && delay <= 0.5)
        #expect(!engine.isPlaying)
        #expect(engine.engineState == .stopped)
        #expect(!engine.isEngineRunning)
    }

    @MainActor
    @Test func testCancelSleepTimerKeepsPlaying() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1.5)
        let reference = Signal.rmsDb(engine.renderOffline(seconds: 0.5).left[...])
        engine.scheduleFadeOut(afterSeconds: 0.5, durationSeconds: 2)
        _ = engine.renderOffline(seconds: 1.5)
        engine.cancelScheduledFadeOut()
        let out = engine.renderOffline(seconds: 3).left
        #expect(abs(Signal.rmsDb(out, from: Int(2 * rate), count: Int(0.5 * rate)) - reference) <= 0.2)
        #expect(engine.isPlaying)
        #expect(!fixture.events().contains(.fadeOutCompleted))
    }

    @MainActor
    @Test func testPauseFadesOutThenPausesEngine() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1.5)
        #expect(fixture.events() == [.started])
        engine.pause(fadeOutSeconds: 0.5)
        #expect(!engine.isPlaying)
        #expect(fixture.events().last == .paused)
        #expect(engine.engineState == .pausing)
        let out = engine.renderOffline(seconds: 1).left
        let latency = engine.mixLatencyFrames
        #expect(Signal.rmsDb(out, from: Int(0.5 * rate) + block + latency, count: Int(0.3 * rate)) < -80)
        #expect(engine.engineState == .paused)
        #expect(!engine.isEngineRunning)

        try engine.play(fadeInSeconds: 0.2)
        #expect(engine.isPlaying)
        _ = engine.renderOffline(seconds: 0.5)
        #expect(engine.engineState == .playing)
        #expect(fixture.events().last == .started)
    }

    @MainActor
    @Test func testPlayDuringPauseFadeResumesWithoutGap() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1.5)
        engine.pause(fadeOutSeconds: 1)
        _ = engine.renderOffline(seconds: 0.3)
        try engine.play(fadeInSeconds: 0.5)
        let out = engine.renderOffline(seconds: 1.5).left
        #expect(engine.engineState == .playing)
        #expect(engine.isEngineRunning)
        var start = 0
        while start + block <= out.count {
            #expect(Signal.rmsDb(out, from: start, count: block) > -40)
            start += block
        }
    }

    @MainActor
    @Test func testStopEmitsStoppedAndStopsEngine() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1)
        engine.scheduleFadeOut(afterSeconds: 10, durationSeconds: 5)
        engine.stop()
        #expect(!engine.isPlaying)
        #expect(fixture.events().last == .stopped)
        _ = engine.renderOffline(seconds: 0.5)
        #expect(engine.engineState == .stopped)
        #expect(!engine.isEngineRunning)
        try engine.play(fadeInSeconds: 0.1)
        let out = engine.renderOffline(seconds: 1).left
        #expect(Signal.rmsDb(out, from: Int(0.5 * rate), count: Int(0.4 * rate)) > -20)
    }

    @MainActor
    @Test func testMasterVolumeFollowsSquareCurve() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)], master: 1), maxVolume: 1)
        let full = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        engine.setMasterVolume(0.5)
        _ = engine.renderOffline(seconds: 0.2)
        let half = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        #expect(abs((half - full) + 12) <= 0.5)
    }

    @MainActor
    @Test func testMaxVolumeScalesOutputLinearly() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)], master: 1), maxVolume: 1)
        let full = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        engine.setMaxVolume(0.5)
        _ = engine.renderOffline(seconds: 0.2)
        let limited = Signal.rmsDb(engine.renderOffline(seconds: 1).left[...])
        #expect(abs((limited - full) + 6) <= 0.5)
    }

    @MainActor
    @Test func testLimiterKeepsEightLoudLayersAtOrBelowFullScale() throws {
        let fixture = try EngineFixture()
        let layers = (0..<8).map { _ in EngineFixture.layer(TestSound.noise) }
        _ = try fixture.start(EngineFixture.mix(layers, master: 1), maxVolume: 1, settle: 1)
        let out = fixture.engine.renderOffline(seconds: 3)
        #expect(Signal.peak(out.left) <= 1.0)
        #expect(Signal.peak(out.right) <= 1.0)
        #expect(Signal.rmsDb(out.left[...]) > -18)
    }

    @MainActor
    @Test func testSameMixRendersIdenticallyOnTwoEngines() throws {
        func render() throws -> [Float] {
            let fixture = try EngineFixture()
            let layers = [EngineFixture.layer(TestSound.noise, volume: 0.8), EngineFixture.layer(TestSound.tone100, volume: 0.5)]
            var mix = EngineFixture.mix(layers, master: 0.8)
            mix.eq.tilt = 0.4
            let start = try fixture.start(mix, maxVolume: 0.85, fadeIn: 0.5, settle: 1)
            let rest = fixture.engine.renderOffline(seconds: 1)
            return start.left + rest.left + start.right + rest.right
        }
        let first = try render()
        let second = try render()
        #expect(first.count == second.count)
        #expect(first == second)
        #expect(!Signal.hasNonFinite(first))
    }

    @MainActor
    @Test func testInterruptionStopsAndResumesPlayback() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1)
        engine.simulateInterruptionBegan(otherAudioPlaying: false)
        #expect(!engine.isPlaying)
        #expect(engine.engineState == .interrupted)
        #expect(fixture.events().last == .interruptionBegan)
        engine.simulateInterruptionEnded(shouldResume: true)
        #expect(engine.isPlaying)
        #expect(engine.engineState == .playing)
        #expect(Array(fixture.events().suffix(2)) == [.interruptionEnded(shouldResume: true), .started])
    }

    @MainActor
    @Test func testOtherAppAudioInterruptionDoesNotResume() throws {
        let fixture = try EngineFixture()
        let engine = fixture.engine
        _ = try fixture.start(EngineFixture.mix([EngineFixture.layer(TestSound.tone750)]), settle: 1)
        engine.simulateInterruptionBegan(otherAudioPlaying: true)
        #expect(fixture.events().last == .otherAudioTookOver)
        engine.simulateInterruptionEnded(shouldResume: false)
        #expect(!engine.isPlaying)
        #expect(engine.engineState == .paused)
        #expect(fixture.events().last == .interruptionEnded(shouldResume: false))
    }
}
