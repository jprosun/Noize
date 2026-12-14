// Generators, catalog, fixture and measurement helpers for the offline engine tests (docs/03 mục 20).
import Accelerate
import AVFoundation
import Foundation
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

/// Sine at a fixed frequency and amplitude, same on both channels.
final class TestToneGenerator: SoundGenerator {
    let frequency: Double
    let amplitude: Float
    let sampleRate: Double
    private var phase: Double = 0

    init(frequency: Double, amplitude: Float, sampleRate: Double, phase: Double = 0) {
        self.frequency = frequency
        self.amplitude = amplitude
        self.sampleRate = sampleRate
        self.phase = phase
    }

    func setParameter(_ key: String, value: Float) {}

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        let step = 2 * Double.pi * frequency / sampleRate
        for index in 0..<frameCount {
            let value = amplitude * Float(sin(phase))
            left[index] = value
            right[index] = value
            phase += step
            if phase > 2 * Double.pi { phase -= 2 * Double.pi }
        }
    }

    func reset() { phase = 0 }
}

/// Uniform white noise at −20 dBFS RMS, deterministic from the seed, independent channels.
final class TestNoiseGenerator: SoundGenerator {
    private var state: UInt64
    private let amplitude = Float(0.1 * 3.0.squareRoot())

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    func setParameter(_ key: String, value: Float) {}

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        for index in 0..<frameCount {
            left[index] = nextBipolar() * amplitude
            right[index] = nextBipolar() * amplitude
        }
    }

    func reset() {}

    private func nextBipolar() -> Float {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Float(z >> 40) / Float(1 << 23) - 1
    }
}

/// Writes nothing but zeros.
final class SilentGenerator: SoundGenerator {
    func setParameter(_ key: String, value: Float) {}
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: 0, count: frameCount)
        right.update(repeating: 0, count: frameCount)
    }
    func reset() {}
}

/// Constant value on both channels (used to probe LayerChain smoothing).
final class ConstantGenerator: SoundGenerator {
    let value: Float
    init(_ value: Float) { self.value = value }
    func setParameter(_ key: String, value: Float) {}
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        left.update(repeating: value, count: frameCount)
        right.update(repeating: value, count: frameCount)
    }
    func reset() {}
}

/// Bell voice that writes a single impulse of 1.0 at the start of the block in which it was struck.
final class PulseBellVoice: BellVoicing {
    private var pending = false
    private(set) var strikeCount = 0
    private(set) var cueCount = 0
    private(set) var lastKind: Int32 = -1
    private(set) var velocities: [Float] = []

    func strike(kind: Int32, velocity: Float) {
        pending = true
        strikeCount += 1
        lastKind = kind
        velocities.append(velocity)
    }

    func cue(_ cue: Int32) {
        pending = true
        cueCount += 1
    }

    func render(addingTo left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        guard pending, frameCount > 0 else { return }
        left[0] += 1
        right[0] += 1
        pending = false
    }

    var isSilent: Bool { !pending }
}

/// Sound ids of the test catalog. The generator override maps them to test generators.
enum TestSound {
    static let tone750 = "test_tone_750"
    static let tone100 = "test_tone_100"
    static let tone1k = "test_tone_1k"
    static let noise = "test_noise"
    static let silent = "test_silent"
    static let quietTone = "test_tone_quiet"
    static let cosine750 = "test_cosine_750"

    static let all = [tone750, tone100, tone1k, noise, silent, quietTone, cosine750]

    /// The limiter's fixed +6 dB pre-gain (docs/03 mục 7): every mix level is measured 6 dB above its input.
    static let limiterPreGainDb: Float = 6

    /// Generator override for `NoizeAudioEngine(testMode:…)`.
    static func generator(_ soundID: String, _ config: GeneratorConfig) -> SoundGenerator? {
        switch soundID {
        case tone750: return TestToneGenerator(frequency: 750, amplitude: 0.25, sampleRate: config.sampleRate)
        case tone100: return TestToneGenerator(frequency: 100, amplitude: 0.5, sampleRate: config.sampleRate)
        case tone1k: return TestToneGenerator(frequency: 1000, amplitude: 0.25, sampleRate: config.sampleRate)
        case quietTone: return TestToneGenerator(frequency: 750, amplitude: 0.05, sampleRate: config.sampleRate)
        case cosine750: return TestToneGenerator(frequency: 750, amplitude: 0.25, sampleRate: config.sampleRate, phase: Double.pi / 2)
        case noise: return TestNoiseGenerator(seed: config.seed)
        case silent: return SilentGenerator()
        default: return nil
        }
    }

    /// Minimal catalog: every test sound uses engine "noise" (a real `EngineKind`), gain 0 dB, default volume 1.
    static func catalog() throws -> Catalog {
        let sounds = all.map { id in
            """
            {"id": "\(id)", "name": "\(id)", "category": "noise", "symbol": "waveform", "fallbackSymbol": "waveform",
             "engine": "noise", "variant": "white", "params": {}, "defaultVolume": 1.0, "gainDb": 0,
             "needsHeadphones": false, "isTonal": false, "tags": [], "description": ""}
            """
        }.joined(separator: ",")
        let json = """
        {"schemaVersion": 1,
         "categories": [{"id": "noise", "name": "Test", "symbol": "waveform", "fallbackSymbol": "waveform", "colorHex": "#FFFFFF"}],
         "engines": {"noise": {"variants": ["white"], "exposedOrder": ["level"],
                               "params": {"level": {"min": 0, "max": 1, "default": 0.5, "label": "Mức"}}}},
         "sounds": [\(sounds)]}
        """
        return try JSONDecoder().decode(Catalog.self, from: Data(json.utf8))
    }
}

/// An offline engine with the test catalog and generators.
@MainActor
struct EngineFixture {
    nonisolated static let sampleRate = 48_000.0
    nonisolated static let blockSize = 512

    let engine: NoizeAudioEngine
    let clock: TestClock
    let bell: PulseBellVoice

    init(sampleRate: Double = EngineFixture.sampleRate, blockSize: Int = EngineFixture.blockSize, traceClocks: Bool = false) throws {
        clock = TestClock()
        bell = PulseBellVoice()
        engine = NoizeAudioEngine(testMode: .offline(sampleRate: sampleRate, blockSize: blockSize), clock: clock,
                                  generatorOverride: TestSound.generator, bellVoice: bell, traceClocks: traceClocks)
        try engine.prepare(catalog: TestSound.catalog())
    }

    static func layer(_ soundID: String, volume: Double = 1, id: UUID = UUID()) -> LayerState {
        LayerState(id: id, soundID: soundID, volume: volume)
    }

    static func mix(_ layers: [LayerState], master: Double = 1) -> MixState {
        var mix = MixState()
        mix.title = "Test"
        mix.layers = layers
        mix.masterVolume = master
        return mix
    }

    /// Plays `mix` at full safety limit and lets layers settle.
    func start(_ mix: MixState, maxVolume: Double = 1, fadeIn: Double = 0.05, settle: Double = 1.5) throws -> (left: [Float], right: [Float]) {
        engine.setMaxVolume(maxVolume)
        engine.apply(mix)
        try engine.play(fadeInSeconds: fadeIn)
        return engine.renderOffline(seconds: settle)
    }

    func events() -> [EngineEvent] {
        engine.recordedEvents.map(\.event)
    }
}

/// Measurements on rendered output.
enum Signal {
    static func rms(_ samples: ArraySlice<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Double = 0
        for value in samples { sum += Double(value) * Double(value) }
        return Float((sum / Double(samples.count)).squareRoot())
    }

    static func rmsDb(_ samples: ArraySlice<Float>) -> Float {
        20 * log10f(max(rms(samples), 1e-12))
    }

    static func rmsDb(_ samples: [Float], from start: Int, count: Int) -> Float {
        let lower = max(0, min(samples.count, start))
        let upper = max(lower, min(samples.count, start + count))
        return rmsDb(samples[lower..<upper])
    }

    static func peak(_ samples: [Float]) -> Float {
        samples.reduce(0) { max($0, abs($1)) }
    }

    static func maxJump(_ samples: ArraySlice<Float>) -> Float {
        var result: Float = 0
        var previous: Float?
        for value in samples {
            if let previous { result = max(result, abs(value - previous)) }
            previous = value
        }
        return result
    }

    static func hasNonFinite(_ samples: [Float]) -> Bool {
        samples.contains { !$0.isFinite }
    }

    /// Index of the first sample whose magnitude exceeds `threshold`.
    static func firstIndex(above threshold: Float, in samples: [Float], from start: Int = 0) -> Int? {
        guard start < samples.count else { return nil }
        for index in start..<samples.count where abs(samples[index]) > threshold {
            return index
        }
        return nil
    }

    /// Average power (dB) between `lowHz` and `highHz`: Welch, 8192-point Hann segments, 50% overlap.
    static func bandPowerDb(_ samples: [Float], sampleRate: Double, lowHz: Double, highHz: Double) -> Float {
        let n = 8192
        let half = n / 2
        guard samples.count >= n, let setup = vDSP_create_fftsetup(13, FFTRadix(kFFTRadix2)) else { return -200 }
        defer { vDSP_destroy_fftsetup(setup) }
        let window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
        var windowed = [Float](repeating: 0, count: n)
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        var total: Double = 0
        var segments = 0
        var start = 0
        let lowBin = max(1, Int(lowHz / sampleRate * Double(n)))
        let highBin = min(half - 1, Int(highHz / sampleRate * Double(n)))
        while start + n <= samples.count {
            for index in 0..<n { windowed[index] = samples[start + index] * window[index] }
            real.withUnsafeMutableBufferPointer { realBuffer in
                imag.withUnsafeMutableBufferPointer { imagBuffer in
                    guard let realBase = realBuffer.baseAddress, let imagBase = imagBuffer.baseAddress else { return }
                    var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                    windowed.withUnsafeBufferPointer { input in
                        input.baseAddress?.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, 13, FFTDirection(FFT_FORWARD))
                    magnitudes.withUnsafeMutableBufferPointer { output in
                        guard let outputBase = output.baseAddress else { return }
                        vDSP_zvmags(&split, 1, outputBase, 1, vDSP_Length(half))
                    }
                }
            }
            if lowBin <= highBin {
                for bin in lowBin...highBin { total += Double(magnitudes[bin]) }
            }
            segments += 1
            start += n / 2
        }
        guard segments > 0 else { return -200 }
        return Float(10 * log10(max(total / Double(segments), 1e-30)))
    }

    /// Positive-going zero crossings per second (≈ frequency of a clean tone).
    static func zeroCrossingRate(_ samples: ArraySlice<Float>, sampleRate: Double) -> Double {
        var count = 0
        var previous: Float?
        for value in samples {
            if let previous, previous < 0, value >= 0 { count += 1 }
            previous = value
        }
        return Double(count) / (Double(samples.count) / sampleRate)
    }
}

/// Writes a mono or stereo 32-bit float WAV file.
enum TestAudioFile {
    static func writeSine(to url: URL, frequency: Double, amplitude: Float, seconds: Double, sampleRate: Double,
                          channels: AVAudioChannelCount) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let total = Int(seconds * sampleRate)
        let chunk = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk)),
              let data = buffer.floatChannelData else { return }
        var written = 0
        while written < total {
            let count = min(chunk, total - written)
            for index in 0..<count {
                let value = amplitude * Float(sin(2 * Double.pi * frequency * Double(written + index) / sampleRate))
                for channel in 0..<Int(channels) { data[channel][index] = value }
            }
            buffer.frameLength = AVAudioFrameCount(count)
            try file.write(from: buffer)
            written += count
        }
    }

    static func temporaryURL(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("noize-engine-tests-\(UUID().uuidString)-\(name)")
    }
}
