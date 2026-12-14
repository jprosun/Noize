// Unit tests of the engine's building blocks: seeds, queues, ring buffer, EQ mapping, bell schedule, loudness.
import AVFoundation
import Foundation
import NoizeCore
import NoizeDSP
import Testing
@testable import NoizeAudio

@Suite struct EngineComponentTests {
    @Test func testLayerSeedMatchesDataSpecExamples() {
        #expect(LayerSeed.make(soundID: "brown", slot: 0) == 0xEA78_181E_1CF4_8DCF)
        #expect(LayerSeed.make(soundID: "pink", slot: 0) == 0xBF30_EC0D_C533_1C0D)
        #expect(LayerSeed.make(soundID: "rain_light", slot: 1) == 0x7C39_AB95_7625_11BD)
        #expect(LayerSeed.make(soundID: "user:3F2A9C1E-5B7D-4E8A-9C21-7D4E5F6A8B90", slot: 2) == 0xDA9F_FCE7_F917_AC2A)
    }

    @Test func testRingBufferWrapsAndKeepsOrder() {
        let ring = FloatRingBuffer(capacity: 10)
        var source = (0..<7).map(Float.init)
        var sourceRight = source.map { -$0 }
        var left = [Float](repeating: 0, count: 10)
        var right = [Float](repeating: 0, count: 10)
        #expect(ring.write(left: &source, right: &sourceRight, count: 7) == 7)
        #expect(ring.read(left: &left, right: &right, count: 5) == 5)
        #expect(Array(left[0..<5]) == [0, 1, 2, 3, 4])
        source = (7..<14).map(Float.init)
        sourceRight = source.map { -$0 }
        #expect(ring.availableToWrite == ring.capacity - 2)
        #expect(ring.write(left: &source, right: &sourceRight, count: 7) == 7)
        #expect(ring.read(left: &left, right: &right, count: 10) == 9)
        #expect(Array(left[0..<9]) == (5..<14).map(Float.init))
        #expect(Array(right[0..<9]) == (5..<14).map { -Float($0) })
        #expect(ring.availableToRead == 0)
    }

    @Test func testFlatEQBypassesEveryBand() {
        let targets = EQMapper.targets(for: .flat, sampleRate: 48_000)
        #expect(targets.count == 16)
        #expect(targets.allSatisfy { $0.bypass })
        #expect(EQMapper.globalGain(for: .flat) == 0)
    }

    @Test func testEQMappingFollowsBandLayout() {
        var eq = EQSettings()
        eq.lowCutHz = 80
        eq.highCutHz = 6000
        eq.tilt = 0.5
        eq.bands[3] = -7
        eq.bands[9] = 4
        let targets = EQMapper.targets(for: eq, sampleRate: 48_000)
        for index in EQMapper.lowCutBands {
            #expect(!targets[index].bypass)
            #expect(targets[index].filterType == .highPass)
            #expect(targets[index].frequency == 80)
        }
        #expect(targets[EQMapper.lowShelfBand].filterType == .lowShelf)
        #expect(abs(targets[EQMapper.lowShelfBand].gain + 2) < 1e-4)
        #expect(targets[EQMapper.highShelfBand].filterType == .highShelf)
        #expect(abs(targets[EQMapper.highShelfBand].gain - 3) < 1e-4)
        #expect(targets[6].filterType == .parametric)
        #expect(targets[6].frequency == 250)
        #expect(targets[6].gain == -7)
        #expect(targets[12].gain == 4)
        #expect(targets[4].bypass)
        for index in EQMapper.highCutBands {
            #expect(targets[index].filterType == .lowPass)
            #expect(targets[index].frequency == 6000)
        }
        // Power mean of the band gains with tilt folded in: −2,−2,−2,−9,0,0,0,+3,+3,+7 dB.
        let gains: [Double] = [-2, -2, -2, -9, 0, 0, 0, 3, 3, 7]
        let delta = 10 * log10(gains.map { pow(10, $0 / 10) }.reduce(0, +) / 10)
        #expect(abs(Double(EQMapper.globalGain(for: eq)) + delta) < 1e-3)
    }

    @Test func testEQGlobalGainFloorAndHighCutLimit() {
        var eq = EQSettings()
        eq.bands = Array(repeating: 6, count: 10)
        eq.tilt = 1
        #expect(EQMapper.globalGain(for: eq) >= -12)
        #expect(EQMapper.maxHighCut(sampleRate: 44_100) <= 19_845)
        eq.highCutHz = 20_000
        let targets = EQMapper.targets(for: eq, sampleRate: 44_100)
        #expect(targets[14].bypass)
        eq.highCutHz = 19_000
        let lowered = EQMapper.targets(for: eq, sampleRate: 44_100)
        #expect(lowered[14].frequency <= 19_845)
    }

    @Test func testEQLargeChangeDetection() {
        let rate = 48_000.0
        let flat = EQMapper.targets(for: .flat, sampleRate: rate)
        func isLarge(_ change: (inout EQSettings) -> Void) -> Bool {
            var eq = EQSettings()
            change(&eq)
            return EQMapper.isLargeChange(from: flat, to: EQMapper.targets(for: eq, sampleRate: rate), sampleRate: rate)
        }
        #expect(!isLarge { $0.bands[5] = 1 })
        #expect(!isLarge { $0.lowCutHz = 25 })
        #expect(!isLarge { $0.highCutHz = 19_000 })
        #expect(isLarge { $0.bands[5] = -12 })
        #expect(isLarge { $0.lowCutHz = 200 })
        #expect(isLarge { $0.highCutHz = 6000 })
        #expect(isLarge { $0.tilt = 1 })
    }

    @Test func testBellScheduleVelocityAndIntervals() {
        #expect(BellScheduler.velocity(strike: 0) == 1)
        #expect(abs(BellScheduler.velocity(strike: 2) - 0.8) < 1e-6)
        #expect(BellScheduler.velocity(strike: 9) == 0.5)
        #expect(BellScheduler.interval(for: .singingBowl) == 6)
        #expect(BellScheduler.interval(for: .chime) == 2.5)
        var schedule = BellScheduler()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        schedule.add(code: 1, strikes: 2, firstDue: start.addingTimeInterval(5), interval: 6)
        schedule.add(code: 2, strikes: 1, firstDue: start.addingTimeInterval(1), interval: 6)
        #expect(schedule.next?.code == 2)
        schedule.removeFirst()
        #expect(schedule.next?.due == start.addingTimeInterval(5))
        schedule.removeFirst()
        #expect(schedule.next?.due == start.addingTimeInterval(11))
        schedule.removeAll()
        #expect(!schedule.hasPending)
    }

    @Test func testKWeightedLoudnessOfStereoSine() {
        let rate = 48_000.0
        var meter = KWeightedMeter(sampleRate: rate)
        let count = Int(rate * 5)
        let sine = (0..<count).map { Float(0.1 * sin(2 * Double.pi * 1000 * Double($0) / rate)) }
        sine.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            meter.process(left: base, right: base, count: count)
        }
        // A 1 kHz sine at peak 0.1 on both channels is −20 LUFS (BS.1770 reference).
        #expect(abs(meter.loudness() + 20) < 0.3)
    }

    @Test func testStreamingLoudnessMatchesNoizeDSPLoudness() {
        let rate = 48_000.0
        let noise = TestNoiseGenerator(seed: 42)
        let count = Int(rate * 6)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                noise.render(left: lb, right: rb, frameCount: count)
            }
        }
        var meter = KWeightedMeter(sampleRate: rate)
        // Fed in uneven pieces, as the feeder does.
        var offset = 0
        var piece = 1000
        left.withUnsafeBufferPointer { l in
            right.withUnsafeBufferPointer { r in
                guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                while offset < count {
                    let n = min(piece, count - offset)
                    meter.process(left: lb + offset, right: rb + offset, count: n)
                    offset += n
                    piece = piece == 1000 ? 16_384 : 1000
                }
            }
        }
        let reference = Loudness.kWeightedDb(left: left, right: right, sampleRate: rate)
        #expect(abs(meter.loudness() - reference) < 0.2)
    }

    @Test func testSilenceHasNoLoudness() {
        var meter = KWeightedMeter(sampleRate: 48_000)
        let zeros = [Float](repeating: 0, count: 48_000)
        zeros.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            meter.process(left: base, right: base, count: buffer.count)
        }
        #expect(meter.loudness() == -.infinity)
    }

    @Test func testManualSchedulerFiresTimersInOrder() {
        let clock = TestClock()
        let scheduler = ManualScheduler(clock: clock)
        var fired: [String] = []
        let start = clock.now
        scheduler.after(0.3) { fired.append("after") }
        let repeating = scheduler.repeating(every: 0.25, leeway: 0) { fired.append("tick") }
        scheduler.advance(by: 0.6)
        #expect(fired == ["tick", "after", "tick"])
        repeating.cancel()
        scheduler.advance(by: 1)
        #expect(fired.count == 3)
        #expect(abs(clock.now.timeIntervalSince(start) - 1.6) < 1e-6)
    }
}

@Suite(.serialized) struct EngineBenchmarkTests {
    @MainActor
    @Test func testEightLayerOfflineRenderBenchmark() throws {
        let fixture = try EngineFixture()
        let layers = (0..<8).map { _ in EngineFixture.layer(TestSound.noise, volume: 0.4) }
        _ = try fixture.start(EngineFixture.mix(layers), settle: 0.5)
        let clock = ContinuousClock()
        let seconds = 10.0
        let elapsed = clock.measure {
            _ = fixture.engine.renderOffline(seconds: seconds)
        }
        let ratio = (Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18) / seconds
        print("Benchmark: 8 layers, \(seconds) s audio rendered at \(String(format: "%.3f", ratio)) × real time (debug, offline)")
        #expect(ratio < 1)
    }
}
