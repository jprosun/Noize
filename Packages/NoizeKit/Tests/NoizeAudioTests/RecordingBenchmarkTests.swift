// Performance of the recording engine (docs/10 §6 "CPU", "Bộ nhớ"; former card W2-ENGINE). Release only.
// Run alone for stable numbers: tools/swift-test.sh <agent>-release -c release --filter Benchmark
import Foundation
import NoizeCore
import NoizeDSP
import Testing
@testable import NoizeAudio

@Suite(.serialized) struct RecordingBenchmarkTests {
    static let recorded = ["rain_light", "ocean_waves", "thunder_distant", "wind_soft"]
    static let algorithmic = ["cafe", "train", "space_pad", "rain_tin_roof"]

    @MainActor
    private func engine(layers soundIDs: [String], catalog: Catalog, library: RecordingLibrary) throws
        -> (engine: NoizeAudioEngine, layers: [LayerState]) {
        let engine = NoizeAudioEngine(testMode: .offline(sampleRate: 48_000, blockSize: 512), clock: TestClock(),
                                      recordings: library)
        try engine.prepare(catalog: catalog)
        engine.setMaxVolume(1)
        let layers = try soundIDs.map { id in
            LayerState(id: UUID(), soundID: id, volume: try #require(catalog.sound(id)).defaultVolume)
        }
        engine.apply(EngineFixture.mix(layers, master: 0.7))
        try engine.play(fadeInSeconds: 0.05)
        return (engine, layers)
    }

    /// 60 s offline through the whole graph (AVAudioEngine manual rendering, EQ, limiter) with 4 recorded and
    /// 4 heavy algorithmic layers. The budget (< 0.8 s) is for the render path, i.e. the audio thread; decoding
    /// and segment joining run on the feeder queue in the app and are reported separately.
    @MainActor
    @Test(.enabled(if: recordingTestsOptimized)) func testEightHeavyLayersRecordedAndAlgorithmicBenchmark() throws {
        let catalog = try RecordingFixture.catalog()
        let library = try RecordingFixture.library()
        let (engine, layers) = try engine(layers: Self.recorded + Self.algorithmic, catalog: catalog, library: library)
        _ = engine.renderOffline(seconds: 1)
        for (index, layer) in layers.enumerated() {
            let generator = try #require(engine.layerRuntime(for: layer.id)?.generator)
            #expect((generator is RecordingGenerator) == (index < Self.recorded.count), "\(layer.soundID)")
        }
        var bestRender = Double.infinity, bestControl = Double.infinity, bestWall = Double.infinity
        for _ in 0..<3 {
            let render0 = engine.offlineRenderCPUSeconds, control0 = engine.offlineControlCPUSeconds
            let wall = ContinuousClock().measure { _ = engine.renderOffline(seconds: 60) }
            let render = engine.offlineRenderCPUSeconds - render0
            if render < bestRender {
                bestRender = render
                bestControl = engine.offlineControlCPUSeconds - control0
                bestWall = Double(wall.components.seconds) + Double(wall.components.attoseconds) * 1e-18
            }
        }
        print("Benchmark: 8 layers (4 recorded + cafe, train, space_pad, rain_tin_roof), 60 s offline: render thread "
              + "\(String(format: "%.3f", bestRender)) s CPU, feeder + control \(String(format: "%.3f", bestControl)) s CPU, "
              + "wall \(String(format: "%.3f", bestWall)) s")
        #expect(bestRender < 0.8)
        for layer in layers.prefix(Self.recorded.count) {
            let generator = try #require(engine.layerRuntime(for: layer.id)?.generator as? RecordingGenerator)
            #expect(generator.underrunCount == 0, "\(layer.soundID) ran short of data")
        }
    }

    /// Per-sound cost of the generators alone, 60 s at 48 kHz, best of 3: render CPU (audio thread) and, for
    /// recorded sounds, feeder CPU (decode + join).
    @Test(.enabled(if: recordingTestsOptimized)) func testPerSoundGeneratorCostBenchmark() throws {
        let catalog = try RecordingFixture.catalog()
        let library = try RecordingFixture.library()
        let block = 512
        let left = UnsafeMutablePointer<Float>.allocate(capacity: block)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer {
            left.deallocate()
            right.deallocate()
        }
        var total = 0.0
        for soundID in RecordingFixture.sounds + Self.algorithmic {
            var bestRender = Double.infinity, bestFeed = 0.0
            for _ in 0..<3 {
                let sound = try #require(catalog.sound(soundID))
                let kind = try #require(EngineKind(rawValue: sound.engine))
                let resolved = catalog.resolvedParams(for: sound)
                let seed = LayerSeed.make(soundID: soundID, slot: 0)
                let generator: SoundGenerator
                let client: FeederClient?
                if let plan = library.plan(for: soundID) {
                    let recorded = NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant,
                                                                          resolved: resolved, seed: seed, sampleRate: 48_000)
                    generator = recorded
                    client = recorded
                } else {
                    generator = GeneratorFactory.make(kind, config: GeneratorConfig(sampleRate: 48_000, seed: seed,
                                                                                     variant: sound.variant,
                                                                                     params: resolved.mapValues { Float($0) }))
                    client = nil
                }
                client?.prefill()
                var render = 0.0, feed = 0.0
                for index in 0..<(60 * 48_000 / block) {
                    if index % 9 == 0, let client {
                        let t0 = threadCPUSeconds()
                        client.feed(boosted: false)
                        feed += threadCPUSeconds() - t0
                    }
                    let t0 = threadCPUSeconds()
                    generator.render(left: left, right: right, frameCount: block)
                    render += threadCPUSeconds() - t0
                }
                if render < bestRender {
                    bestRender = render
                    bestFeed = feed
                }
            }
            if Self.recorded.contains(soundID) || Self.algorithmic.contains(soundID) { total += bestRender }
            print("Benchmark: \(soundID) 60 s render \(String(format: "%.3f", bestRender)) s"
                  + (bestFeed > 0 ? ", feeder \(String(format: "%.3f", bestFeed)) s" : ""))
        }
        print("Benchmark: generators of the 8-layer mix together \(String(format: "%.3f", total)) s render CPU")
        #expect(total < 0.8)
    }

    /// §6 "Bộ nhớ": eight recorded layers at once add ≤ 80 MB to the process footprint.
    @MainActor
    @Test(.enabled(if: recordingTestsOptimized)) func testEightRecordedLayersMemoryBenchmark() throws {
        let catalog = try RecordingFixture.catalog()
        let library = try RecordingFixture.library()
        // Warm the shared costs (frameworks, catalog, file checks) so they are not counted.
        do {
            let (engine, _) = try engine(layers: ["rain_light"], catalog: catalog, library: library)
            _ = engine.renderOffline(seconds: 1)
            engine.stop()
            _ = engine.renderOffline(seconds: 0.5)
        }
        let before = processFootprintBytes()
        let (engine, layers) = try engine(layers: RecordingFixture.sounds, catalog: catalog, library: library)
        _ = engine.renderOffline(seconds: 5)
        let during = processFootprintBytes()
        #expect(layers.allSatisfy { engine.layerRuntime(for: $0.id)?.generator is RecordingGenerator })
        let megabytes = Double(during - before) / 1_048_576
        print("Benchmark: 8 recorded layers add \(String(format: "%.1f", megabytes)) MB to the footprint")
        #expect(megabytes <= 80)
        engine.stop()
    }
}
