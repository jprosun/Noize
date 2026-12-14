// Owner: noize-dsp. Spec: docs/03-AM-THANH.md sections 8, 9; docs/04-DSP-NEN-TANG.md "EventQueue".
import Foundation
import Testing
@testable import NoizeDSP

private let fs = 48_000.0

// MARK: Test generators

/// Constant value on each channel.
private final class ConstantGenerator: SoundGenerator {
    let left: Float, right: Float
    init(_ left: Float, _ right: Float) { self.left = left; self.right = right }
    func setParameter(_ key: String, value: Float) {}
    func reset() {}
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: self.left, count: frameCount)
        right.update(repeating: self.right, count: frameCount)
    }
}

/// Independent sines on each channel (binaural-like), Double phase.
private final class ToneGenerator: SoundGenerator {
    private let fl: Double, fr: Double, amplitude: Float
    private var n = 0
    init(left: Double, right: Double, amplitude: Float) { fl = left; fr = right; self.amplitude = amplitude }
    func setParameter(_ key: String, value: Float) {}
    func reset() { n = 0 }
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        for i in 0..<frameCount {
            let t = Double(n) / fs
            left[i] = amplitude * Float(sin(2 * Double.pi * fl * t))
            right[i] = amplitude * Float(sin(2 * Double.pi * fr * t))
            n += 1
        }
    }
}

/// Records how it is called.
private final class RecordingGenerator: SoundGenerator {
    var calls = 0
    var largestBlock = 0
    var parameters: [String: Float] = [:]
    func setParameter(_ key: String, value: Float) { parameters[key] = value }
    func reset() {}
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        calls += 1
        largestBlock = max(largestBlock, frameCount)
        left.update(repeating: 1, count: frameCount)
        right.update(repeating: 1, count: frameCount)
    }
}

/// Drives a chain like a LayerNode: beginBlock on the shared state, then render.
private final class RenderLoop {
    let shared: SharedEngineState
    let chains: [LayerChain]
    private var raw: Double = 0
    init(shared: SharedEngineState, chains: [LayerChain]) { self.shared = shared; self.chains = chains }

    /// Renders `frames` of the first chain (all chains are rendered each block).
    func run(frames: Int, block: Int = 512, before: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: frames), right = left
        let l = UnsafeMutablePointer<Float>.allocate(capacity: block)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer { l.deallocate(); r.deallocate() }
        var offset = 0
        var index = 0
        while offset < frames {
            let n = min(block, frames - offset)
            before?(index)
            let clock = shared.beginBlock(rawSampleTime: raw, frameCount: n)
            for (k, chain) in chains.enumerated() {
                chain.render(left: l, right: r, frameCount: n, sampleTime: clock)
                if k == 0 {
                    for i in 0..<n {
                        left[offset + i] = l[i]
                        right[offset + i] = r[i]
                    }
                }
            }
            raw += Double(n)
            offset += n
            index += 1
        }
        return (left, right)
    }
}

private func makeChain(_ generator: SoundGenerator, shared: SharedEngineState, gainDb: Float = 0,
                       seed: UInt64 = 1, maxFrames: Int = 4096) -> LayerChain {
    LayerChain(generator: generator, sampleRate: fs, maxFrames: maxFrames, calibrationGainDb: gainDb,
               shared: shared, seed: seed)
}

private func db(_ x: Float) -> Float { 20 * log10f(max(abs(x), 1e-12)) }

/// Amplitude of the `hz` component (rectangular window; exact when the span holds whole cycles).
private func toneAmplitude(_ x: [Float], _ hz: Double) -> Double {
    var re = 0.0, im = 0.0
    for (n, v) in x.enumerated() {
        let phase = 2 * Double.pi * hz * Double(n) / fs
        re += Double(v) * cos(phase)
        im -= Double(v) * sin(phase)
    }
    return 2 * (re * re + im * im).squareRoot() / Double(x.count)
}

private func sineGain(_ x: ArraySlice<Float>, amplitude: Float) -> Float {
    SignalStats.rmsDb(Array(x)) + 3.0103 - db(amplitude)
}

// MARK: EventQueue

@Suite struct EventQueueTests {
    @Test func testEventQueueDeliversMillionEventsInOrderAcrossThreads() async {
        let queue = EventQueue(capacity: 64)
        let total = 1_000_000
        let producer = Thread {
            var sent = 0
            while sent < total {
                if queue.push(AudioEvent(sampleTime: Double(sent), type: 1, a: Int32(sent & 3), b: Float(sent & 0xFF))) {
                    sent += 1
                }
            }
        }
        producer.start()
        var expected = 0
        var inOrder = true
        while expected < total {
            if let event = queue.pop() {
                if event.sampleTime != Double(expected) || event.a != Int32(expected & 3) || event.b != Float(expected & 0xFF) {
                    inOrder = false
                }
                expected += 1
            }
        }
        #expect(inOrder)
        #expect(expected == total)
        #expect(queue.pop() == nil)
    }

    @Test func testEventQueuePushFailsWhenFullAndPopReturnsNilWhenEmpty() {
        let queue = EventQueue(capacity: 50)   // rounded up to 64
        #expect(queue.pop() == nil)
        var accepted = 0
        for i in 0..<100 where queue.push(AudioEvent(sampleTime: Double(i), type: 2, a: 0, b: 1)) { accepted += 1 }
        #expect(accepted == 64)
        #expect(queue.count == 64)
        #expect(!queue.push(AudioEvent(sampleTime: 0, type: 3, a: 0, b: 0)))
        #expect(queue.pop()?.sampleTime == 0)
        #expect(queue.push(AudioEvent(sampleTime: 999, type: 3, a: 0, b: 0)))
        var last = -1.0
        var popped = 0
        while let e = queue.pop() {
            last = e.sampleTime
            popped += 1
        }
        #expect(popped == 64)
        #expect(last == 999)
    }
}

// MARK: SharedEngineState

@Suite struct SharedEngineStateTests {
    @Test func testClockIsContinuousAcrossNodesRestartsAndInvalidTimes() {
        let state = SharedEngineState(sampleRate: fs)
        #expect(state.beginBlock(rawSampleTime: 1000, frameCount: 512) == 0)
        #expect(state.beginBlock(rawSampleTime: 1000, frameCount: 512) == 0)    // second node, same cycle
        #expect(state.currentSampleTime == 512)
        #expect(state.beginBlock(rawSampleTime: 1512, frameCount: 512) == 512)
        #expect(state.discontinuityCount == 0)
        #expect(state.beginBlock(rawSampleTime: 0, frameCount: 256) == 1024)     // engine restarted
        #expect(state.discontinuityCount == 1)
        #expect(state.beginBlock(rawSampleTime: 256, frameCount: 256) == 1280)
        #expect(state.beginBlock(rawSampleTime: .nan, frameCount: 256) == 1536)  // invalid time stamp
        #expect(state.discontinuityCount == 2)
        #expect(state.currentSampleTime == 1792)
    }

    @Test func testFadeUsesRaisedCosineCurve() {
        let state = SharedEngineState(sampleRate: fs)
        state.scheduleFade(from: 1, to: 0, startSample: 1000, lengthSamples: 48_000)
        _ = state.beginBlock(rawSampleTime: 0, frameCount: 512)
        #expect(state.gain(atSample: 0) == 1)
        #expect(state.gain(atSample: 1000) == 1)
        #expect(abs(db(state.gain(atSample: 25_000)) + 6.02) < 0.05)                // half way: −6 dB
        #expect(abs(db(state.gain(atSample: 1000 + 0.8 * 48_000)) + 20.4) < 0.2)    // 80 %: about −20 dB
        #expect(state.hasPendingFade)
        #expect(state.gain(atSample: 49_000) == 0)     // evaluating past the end completes the fade
        #expect(!state.hasPendingFade)
    }

    @Test func testReachedZeroIsReportedOncePerFadeToZero() {
        let state = SharedEngineState(sampleRate: fs)
        state.scheduleFade(from: 1, to: 0.5, startSample: 0, lengthSamples: 100)
        var raw = 0.0
        for _ in 0..<4 {
            _ = state.beginBlock(rawSampleTime: raw, frameCount: 512)
            raw += 512
        }
        #expect(!state.consumeReachedZero())
        #expect(!state.hasPendingFade)
        #expect(abs(state.currentFadeLevel - 0.5) < 1e-6)
        state.scheduleFade(from: state.currentFadeLevel, to: 0, startSample: state.currentSampleTime, lengthSamples: 1000)
        #expect(state.hasPendingFade)
        for _ in 0..<10 {
            _ = state.beginBlock(rawSampleTime: raw, frameCount: 512)
            raw += 512
        }
        #expect(state.consumeReachedZero())
        #expect(!state.consumeReachedZero())
        #expect(state.currentFadeLevel == 0)
        #expect(!state.hasPendingFade)
    }

    @Test func testCurrentFadeLevelTracksBlockEndAndCancelHolds() {
        let state = SharedEngineState(sampleRate: fs)
        state.setMasterGain(0.5)
        state.scheduleFade(from: 0, to: 1, startSample: 0, lengthSamples: 1024)
        _ = state.beginBlock(rawSampleTime: 0, frameCount: 512)
        #expect(abs(state.currentFadeLevel - 0.5) < 1e-6)     // raised cosine at t = 0.5
        #expect(abs(state.gain(atSample: 512) - 0.25) < 1e-6)  // × master gain
        state.cancelFade(holdAt: 0.3)
        // The snapshot changes at the next cycle only.
        #expect(abs(state.gain(atSample: 512) - 0.25) < 1e-6)
        _ = state.beginBlock(rawSampleTime: 512, frameCount: 512)
        #expect(abs(state.gain(atSample: 2000) - 0.15) < 1e-6)
        #expect(abs(state.currentFadeLevel - 0.3) < 1e-6)
        #expect(!state.hasPendingFade)
    }

    @Test func testSeqlockNeverDeliversTornFade() async {
        let state = SharedEngineState(sampleRate: fs)
        // The writer runs until the reader is done, so the reader always overlaps it
        // (in Release a fixed number of writes can finish before the reader starts). It writes in
        // short bursts with a pause between them: bursts race the reader (torn reads must be rejected),
        // pauses leave stable windows so the reader sees many fades even on a loaded machine.
        let stop = SeqlockTestStopFlag()
        let writer = Thread {
            stop.markStarted()
            var k = 0
            while !stop.isStopped {
                for _ in 0..<100 {
                    k += 1
                    let v = Float(k % 1000) / 1000
                    state.scheduleFade(from: v, to: v, startSample: Double(k), lengthSamples: Double(k) + 1)
                }
                usleep(20)
            }
        }
        writer.start()
        while !stop.hasStarted { await Task.yield() }
        var raw = 0.0
        var torn = 0
        var distinct = Set<Int64>()
        for _ in 0..<400_000 {
            _ = state.beginBlock(rawSampleTime: raw, frameCount: 64)
            raw += 64
            let s = state.debugFadeSnapshot
            if s.id > 0 {
                let k = Double(s.id)
                let v = Double(Float(s.id % 1000) / 1000)
                if s.start != k || s.length != k + 1 || s.from != v || s.to != v { torn += 1 }
                distinct.insert(s.id)
            }
        }
        stop.stop()
        while !writer.isFinished { await Task.yield() }
        #expect(torn == 0)
        #expect(distinct.count > 10)
    }
}

/// Test-only stop signal for the seqlock stress test (locks are fine outside the render path).
private final class SeqlockTestStopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var started = false
    var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    var hasStarted: Bool { lock.lock(); defer { lock.unlock() }; return started }
    func stop() { lock.lock(); stopped = true; lock.unlock() }
    func markStarted() { lock.lock(); started = true; lock.unlock() }
}

// MARK: LayerChain

@Suite struct LayerChainTests {
    @Test func testVolumeCurveIsSquaredAndCalibrationApplies() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(1, 1), shared: shared)
        chain.setVolume(0.5)
        let loop = RenderLoop(shared: shared, chains: [chain])
        let out = loop.run(frames: 72_000)
        #expect(abs(out.left.last! - 0.25) < 1e-3)        // −12 dB
        chain.setVolume(1)
        let full = loop.run(frames: 9600)
        #expect(abs(full.right.last! - 1) < 1e-3)
        let calibrated = makeChain(ConstantGenerator(1, 1), shared: shared, gainDb: -6)
        calibrated.setVolume(1)
        let other = RenderLoop(shared: shared, chains: [calibrated])
        let c = other.run(frames: 72_000)
        #expect(abs(c.left.last! - 0.501_19) < 1e-3)
    }

    @Test func testChainFadesInOverOneSecondFromFirstFrame() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(1, 1), shared: shared)
        chain.setVolume(1)
        let out = RenderLoop(shared: shared, chains: [chain]).run(frames: 60_000)
        #expect(out.left[0] < 1e-3)
        #expect(abs(out.left[24_000] - 0.5) < 0.01)
        #expect(abs(out.left[59_999] - 1) < 1e-3)
        #expect(SignalStats.maxSampleJump(out.left) < 1e-3)
    }

    @Test func testBalancePanKeepsBinauralChannelsSeparate() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ToneGenerator(left: 200, right: 210, amplitude: 0.5), shared: shared)
        chain.setVolume(1)
        chain.setPan(0)
        let out = RenderLoop(shared: shared, chains: [chain]).run(frames: 192_000)
        let l = Array(out.left[96_000...]), r = Array(out.right[96_000...])
        #expect(abs(sineGain(l[...], amplitude: 0.5)) < 0.05)     // 0 dB at centre
        #expect(abs(sineGain(r[...], amplitude: 0.5)) < 0.05)
        let fl = SpectrumAnalyzer.peakFrequencyHz(l, sampleRate: fs, nearHz: 205, searchHz: 20)
        let fr = SpectrumAnalyzer.peakFrequencyHz(r, sampleRate: fs, nearHz: 205, searchHz: 20)
        #expect(abs(fl - 200) < 0.05)
        #expect(abs(fr - 210) < 0.05)
        // Over one second (whole cycles of both tones) the left channel holds 200 Hz only, the right 210 Hz only.
        let lSecond = Array(l[0..<48_000]), rSecond = Array(r[0..<48_000])
        #expect(abs(toneAmplitude(lSecond, 200) - 0.5) < 1e-3)
        #expect(toneAmplitude(lSecond, 210) < 1e-5)
        #expect(abs(toneAmplitude(rSecond, 210) - 0.5) < 1e-3)
        #expect(toneAmplitude(rSecond, 200) < 1e-5)
    }

    @Test func testPanUsesBalanceLaw() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(1, 1), shared: shared)
        chain.setVolume(1)
        chain.setPan(0.5)
        let loop = RenderLoop(shared: shared, chains: [chain])
        let half = loop.run(frames: 72_000)
        #expect(abs(db(half.left.last!) + 5.33) < 0.1)
        #expect(abs(db(half.right.last!)) < 0.01)
        chain.setPan(1)
        let hard = loop.run(frames: 24_000)
        #expect(abs(hard.left.last!) < 1e-4)
        #expect(abs(hard.right.last! - 1) < 1e-3)
    }

    @Test func testMuteVolumeAndMasterChangesDoNotClick() {
        let shared = SharedEngineState(sampleRate: fs)
        shared.setMasterGain(1)
        let chain = makeChain(ToneGenerator(left: 100, right: 100, amplitude: 0.5), shared: shared)
        chain.setVolume(0.2)
        let loop = RenderLoop(shared: shared, chains: [chain])
        let out = loop.run(frames: 192_000) { block in
            switch block {
            case 100: chain.setVolume(1)
            case 150: chain.setMuted(true)
            case 200: chain.setMuted(false)
            case 250: shared.setMasterGain(0.1)
            case 300: shared.setMasterGain(1)
            default: break
            }
        }
        #expect(SignalStats.maxSampleJump(out.left) < 0.1)
        // Muted for 50 blocks (533 ms): silent at the end of that stretch.
        #expect(SignalStats.peak(Array(out.left[(199 * 512)..<(200 * 512)])) < 1e-3)
    }

    @Test func testMasterGainJumpBecomesOneBlockRamp() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(1, 1), shared: shared)
        chain.setVolume(1)
        let loop = RenderLoop(shared: shared, chains: [chain])
        _ = loop.run(frames: 72_192)
        shared.setMasterGain(0.2)
        let out = loop.run(frames: 1024)
        #expect(abs(out.left[0] - 1) < 2e-3)
        #expect(abs(out.left[511] - 0.2) < 3e-3)
        #expect(abs(out.left[1023] - 0.2) < 1e-3)
        #expect(SignalStats.maxSampleJump(out.left) < 0.8 / 512 * 1.05)
    }

    @Test func testRemovalFadesOutAndReportsFinished() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ToneGenerator(left: 300, right: 300, amplitude: 0.5), shared: shared)
        chain.setVolume(1)
        let loop = RenderLoop(shared: shared, chains: [chain])
        _ = loop.run(frames: 60_000)
        #expect(!chain.isFinishedRemoving)
        chain.beginRemoval(fadeSeconds: 0.5)
        let out = loop.run(frames: 12_000)
        #expect(!chain.isFinishedRemoving)
        let rest = loop.run(frames: 14_000)
        #expect(chain.isFinishedRemoving)
        #expect(SignalStats.peak(Array(rest.left[12_100...])) == 0)
        #expect(SignalStats.maxSampleJump(out.left + rest.left) < 0.05)
    }

    @Test func testLowAndHighCutAreFourthOrderButterworth() {
        func gain(lowCut: Float = 20, highCut: Float = 20_000, at hz: Double) -> Float {
            let shared = SharedEngineState(sampleRate: fs)
            let chain = makeChain(ToneGenerator(left: hz, right: hz, amplitude: 0.5), shared: shared)
            chain.setVolume(1)
            chain.setLowCut(lowCut)
            chain.setHighCut(highCut)
            let out = RenderLoop(shared: shared, chains: [chain]).run(frames: 120_000)
            return sineGain(out.left[96_000...], amplitude: 0.5)
        }
        #expect(abs(gain(lowCut: 500, at: 500) + 3.01) < 0.3)
        #expect(abs(gain(lowCut: 500, at: 250) + 24.1) < 1)
        #expect(abs(gain(lowCut: 500, at: 4000)) < 0.1)
        #expect(abs(gain(highCut: 2000, at: 2000) + 3.01) < 0.3)
        #expect(abs(gain(highCut: 2000, at: 4000) + 24.1) < 1)
        #expect(abs(gain(highCut: 2000, at: 200)) < 0.1)
        #expect(abs(gain(at: 30)) < 0.05)        // both off: untouched
        #expect(abs(gain(at: 15_000)) < 0.05)
    }

    @Test func testCutFiltersBypassAndReenableWithoutClicks() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ToneGenerator(left: 1000, right: 1000, amplitude: 0.5), shared: shared)
        chain.setVolume(1)
        let loop = RenderLoop(shared: shared, chains: [chain])
        var trace: [Float] = []
        var states: [(Bool, Bool)] = []
        let out = loop.run(frames: 480_000) { block in
            switch block {
            case 120: chain.setLowCut(800); chain.setHighCut(1200)
            case 300: chain.setLowCut(20); chain.setHighCut(20_000)
            case 500: chain.setLowCut(1500)
            case 700: chain.setLowCut(20)
            default: break
            }
            if block == 299 || block == 499 || block == 699 || block == 899 {
                states.append((chain.debugLowCutEnabled, chain.debugHighCutEnabled))
            }
        }
        trace = out.left
        #expect(states.count == 4)
        #expect(states[0] == (true, true))
        #expect(states[1] == (false, false))
        #expect(states[2] == (true, false))
        #expect(states[3] == (false, false))
        #expect(SignalStats.maxSampleJump(trace) < 0.075)
    }

    @Test func testAnimateDriftsWithinSixDecibels() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(1, 1), shared: shared, seed: 5)
        chain.setVolume(1)
        chain.setAnimate(1)
        let out = RenderLoop(shared: shared, chains: [chain]).run(frames: 5_760_000, block: 4096)
        let levels = stride(from: 48_000, to: out.left.count, by: 4800).map { db(out.left[$0]) }
        let lo = levels.min() ?? 0, hi = levels.max() ?? 0
        #expect(lo >= -6.01 && hi <= 6.01, "range \(lo) … \(hi)")
        #expect(hi - lo > 2, "animate barely moves: \(lo) … \(hi)")
        #expect(SignalStats.maxSampleJump(Array(out.left[48_000...])) < 1e-3)

        let still = makeChain(ConstantGenerator(1, 1), shared: shared, seed: 5)
        still.setVolume(1)
        let flat = RenderLoop(shared: shared, chains: [still]).run(frames: 96_000)
        #expect(flat.left[50_000...].allSatisfy { abs($0 - 1) < 1e-5 })
    }

    @Test func testSilentLayerSkipsGenerator() {
        let shared = SharedEngineState(sampleRate: fs)
        let recorder = RecordingGenerator()
        let chain = makeChain(recorder, shared: shared)
        chain.setVolume(0)
        let loop = RenderLoop(shared: shared, chains: [chain])
        _ = loop.run(frames: 48_000)
        let afterOneSecond = recorder.calls
        let silent = loop.run(frames: 48_000)
        #expect(recorder.calls <= afterOneSecond + 1)
        #expect(silent.left.allSatisfy { $0 == 0 })
        chain.setVolume(1)
        _ = loop.run(frames: 4096)
        #expect(recorder.calls >= afterOneSecond + 8)

        // Master gain at 0 for two blocks in a row: generator skipped too.
        shared.setMasterGain(0)
        let before = recorder.calls
        _ = loop.run(frames: 5120)
        #expect(recorder.calls <= before + 2)
        chain.setParameter("level", value: 0.3)
        #expect(recorder.parameters["level"] == 0.3)
    }

    @Test func testBlocksLargerThanMaxFramesAreSplit() {
        let shared = SharedEngineState(sampleRate: fs)
        let recorder = RecordingGenerator()
        let chain = makeChain(recorder, shared: shared, maxFrames: 256)
        chain.setVolume(1)
        let out = RenderLoop(shared: shared, chains: [chain]).run(frames: 96_000, block: 1000)
        #expect(recorder.largestBlock == 256)
        #expect(abs(out.left.last! - 1) < 1e-3)
    }

    @Test func testChainFollowsSharedFadeToZero() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(1, 1), shared: shared)
        chain.setVolume(1)
        let loop = RenderLoop(shared: shared, chains: [chain])
        _ = loop.run(frames: 60_416)
        shared.scheduleFade(from: shared.currentFadeLevel, to: 0, startSample: shared.currentSampleTime,
                            lengthSamples: 24_000)
        let out = loop.run(frames: 30_000)
        #expect(abs(out.left[0] - 1) < 1e-3)
        #expect(abs(out.left[12_000] - 0.5) < 0.01)
        #expect(out.left[25_000] == 0)
        #expect(shared.consumeReachedZero())
        #expect(SignalStats.maxSampleJump(out.left) < 1e-3)
    }

    @Test func testChainIsDeterministicForSameSeed() {
        func render(_ seed: UInt64) -> [Float] {
            let shared = SharedEngineState(sampleRate: fs)
            let chain = makeChain(ToneGenerator(left: 440, right: 550, amplitude: 0.3), shared: shared, seed: seed)
            chain.setVolume(0.8)
            chain.setAnimate(1)
            chain.setLowCut(200)
            chain.setHighCut(5000)
            chain.setPan(-0.3)
            return RenderLoop(shared: shared, chains: [chain]).run(frames: 240_000).left
        }
        let a = render(1)
        #expect(a == render(1))
        #expect(a != render(2))
    }
}

// MARK: Benchmark (Release: tools/swift-test.sh noize-dsp-release -c release --filter Benchmark)

@Suite(.serialized) struct ChainBenchmarkTests {
    /// docs/03 section 9: LayerChain under 0.08 ms per 512-frame block on iPhone 11, generator excluded.
    /// On an Apple Silicon Mac the Release threshold is 0.04 ms to leave room for the slower phone.
    @Test func testLayerChainBenchmark() {
        let shared = SharedEngineState(sampleRate: fs)
        let chain = makeChain(ConstantGenerator(0.5, 0.5), shared: shared, seed: 3)
        chain.setVolume(0.8)
        chain.setPan(0.3)
        chain.setAnimate(1)
        chain.setLowCut(120)
        chain.setHighCut(6000)
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 512)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: 512)
        defer { l.deallocate(); r.deallocate() }
        let blocks = 2_880_000 / 512
        var raw = 0.0
        var sink: Float = 0
        let time = ContinuousClock().measure {
            for _ in 0..<blocks {
                let clock = shared.beginBlock(rawSampleTime: raw, frameCount: 512)
                chain.render(left: l, right: r, frameCount: 512, sampleTime: clock)
                sink += l[0] + r[511]
                raw += 512
            }
        }
        let seconds = Double(time.components.seconds) + Double(time.components.attoseconds) * 1e-18
        let perBlockMs = seconds / Double(blocks) * 1000
        print("[Benchmark] LayerChain (low + high cut, animate, pan): \(String(format: "%.4f", perBlockMs)) ms per 512-frame block")
        #expect(sink.isFinite)
        #expect(chain.debugLowCutEnabled && chain.debugHighCutEnabled)
        #if !DEBUG
        #expect(perBlockMs < 0.04, "LayerChain \(perBlockMs) ms per block")
        #endif
    }
}
