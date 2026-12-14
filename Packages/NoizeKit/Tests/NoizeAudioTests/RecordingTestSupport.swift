// Fixture manifest, render harness and measurements for the recording engine tests (docs/10 §6).
import AVFoundation
import Foundation
import NoizeCore
import NoizeDSP
@testable import NoizeAudio

/// True in Release builds. Debug is 30–50× slower and allocates for temporaries, so the long statistical tests and
/// the allocation test only run optimised (or in Debug with NOIZE_FULL_TESTS=1).
let recordingTestsOptimized: Bool = {
    #if DEBUG
    return false
    #else
    return true
    #endif
}()
let recordingLongTests = recordingTestsOptimized || ProcessInfo.processInfo.environment["NOIZE_FULL_TESTS"] == "1"

/// A manifest written for the tests (the bundled `recordings.json` is filled by noize-sound-recorded). It points at
/// the real bundled mp3 files, with `gainDb` measured on those files (RMS over the file after 0.5 s → −20 dBFS for
/// beds, peak → −6 dBFS for events) and default params mapped to 0 dB, so the level checks are meaningful.
/// Together the sounds use every `ControlKind`, three-bed blends, cycles with cuts, events, overlays, `trim`,
/// `exclude`, `segmentSeconds` and `speedSpread`.
enum RecordingFixture {
    static let sounds = ["rain_light", "ocean_waves", "thunder_distant", "wind_soft", "stream", "campfire",
                         "birds_morning", "singing_bowl"]
    static let bedSounds = ["rain_light", "ocean_waves", "wind_soft", "stream", "campfire", "birds_morning"]
    static let eventSounds = ["thunder_distant", "singing_bowl"]

    static let manifestJSON = """
    {
      "schemaVersion": 1,
      "recordings": {
        "rain-forest": {"file": "rain-forest.mp3", "kind": "texture", "gainDb": 9.05, "exclude": [[40, 44]]},
        "rain-heavy": {"file": "rain-heavy.mp3", "kind": "texture", "gainDb": 3.26, "trim": [1, 99]},
        "ocean-gentle": {"file": "ocean-gentle.mp3", "kind": "cycles", "gainDb": 1.23,
          "cuts": [5.12, 21.62, 28.12, 36.38, 42.62, 52.12, 60.62, 66.38, 76.88, 83.62, 92.12, 105.88, 111.88]},
        "ocean-waves": {"file": "ocean-waves.mp3", "kind": "cycles", "gainDb": 2.83,
          "cuts": [4.12, 14.38, 21.38, 26.62, 36.12, 46.88, 54.62, 62.88, 70.12, 76.88, 83.38, 90.38, 99.62, 107.12,
                   115.12, 123.88, 132.38, 140.12, 148.62]},
        "thunder-1": {"file": "thunder-1.mp3", "kind": "oneshot", "gainDb": -1.98},
        "thunder-2": {"file": "thunder-2.mp3", "kind": "oneshot", "gainDb": -4.46},
        "thunder-3": {"file": "thunder-3.mp3", "kind": "oneshot", "gainDb": -0.45},
        "thunder-4": {"file": "thunder-4.mp3", "kind": "oneshot", "gainDb": -4.96},
        "thunder-5": {"file": "thunder-5.mp3", "kind": "oneshot", "gainDb": -4.91},
        "thunder-6": {"file": "thunder-6.mp3", "kind": "oneshot", "gainDb": -3.72},
        "wind-trees": {"file": "wind-trees.mp3", "kind": "texture", "gainDb": 2.88, "segmentSeconds": [4, 10]},
        "wind-howling": {"file": "wind-howling.mp3", "kind": "texture", "gainDb": 0.39},
        "river-babbling": {"file": "river-babbling.mp3", "kind": "texture", "gainDb": 2.02},
        "river-flowing": {"file": "river-flowing.mp3", "kind": "texture", "gainDb": 1.43},
        "waterfall": {"file": "waterfall.mp3", "kind": "texture", "gainDb": 1.90, "crossfadeSeconds": 0.4},
        "fire-crackling": {"file": "fire-crackling.mp3", "kind": "texture", "gainDb": 7.90},
        "night-birds-bed-spring": {"file": "night-birds-bed-spring.mp3", "kind": "texture", "gainDb": 2.0},
        "night-birds-bed-woods": {"file": "night-birds-bed-woods.mp3", "kind": "texture", "gainDb": 2.5},
        "bell-bowl-1": {"file": "bell-bowl-1.mp3", "kind": "oneshot", "gainDb": -5.6, "rootHz": 182.3, "speedSpread": 0.0015},
        "bell-bowl-2": {"file": "bell-bowl-2.mp3", "kind": "oneshot", "gainDb": -5.6, "rootHz": 182.3, "speedSpread": 0.0015}
      },
      "sounds": {
        "rain_light": {
          "beds": [{"rec": "rain-forest", "at": 0}, {"rec": "rain-heavy", "at": 1}],
          "overlay": {},
          "controls": [
            {"control": "bedPosition", "map": {"param": "intensity", "input": [0, 1], "output": [0, 1]}},
            {"control": "gainDb", "map": {"param": "intensity", "input": [0.3, 1], "output": [0, 4]}},
            {"control": "gainDb", "map": {"param": "intensity", "input": [0, 0.3], "output": [-5, 0]}},
            {"control": "overlayDb", "value": -12},
            {"control": "lowpassHz", "map": {"param": "distance", "input": [0, 1], "output": [20000, 2000], "curve": "log"}},
            {"control": "wet", "map": {"param": "distance", "input": [0, 1], "output": [0, 0.6]}}
          ]
        },
        "ocean_waves": {
          "beds": [{"rec": "ocean-gentle", "at": 0}, {"rec": "ocean-waves", "at": 1}],
          "controls": [
            {"control": "bedPosition", "map": {"param": "size", "input": [0, 1], "output": [0, 1]}},
            {"control": "gainDb", "map": {"param": "size", "input": [0.7, 1], "output": [0, 3]}},
            {"control": "gainDb", "map": {"param": "size", "input": [0, 0.7], "output": [-6, 0]}},
            {"control": "cycleSeconds", "map": {"param": "period", "input": [4, 20], "output": [4, 20]}}
          ]
        },
        "thunder_distant": {
          "beds": [],
          "events": {"recs": ["thunder-1", "thunder-2", "thunder-3", "thunder-4", "thunder-5", "thunder-6"],
                     "pan": [-0.8, 0.8], "regularity": 0.2},
          "controls": [
            {"control": "eventsPerMinute", "map": {"param": "interval", "input": [15, 240], "output": [4, 0.25], "curve": "recip"}},
            {"control": "eventGainDb", "map": {"param": "intensity", "input": [0.6, 1], "output": [0, 4]}},
            {"control": "eventGainDb", "map": {"param": "intensity", "input": [0, 0.6], "output": [-10, 0]}},
            {"control": "lowpassHz", "map": {"param": "intensity", "input": [0, 1], "output": [1500, 12000], "curve": "log"}}
          ]
        },
        "wind_soft": {
          "beds": [{"rec": "wind-trees", "at": 0}, {"rec": "wind-howling", "at": 1}],
          "controls": [
            {"control": "bedPosition", "map": {"param": "strength", "input": [0, 1], "output": [0, 1]}},
            {"control": "gainDb", "map": {"param": "strength", "input": [0.3, 1], "output": [0, 5]}},
            {"control": "gainDb", "map": {"param": "strength", "input": [0, 0.3], "output": [-6, 0]}},
            {"control": "motionDb", "map": {"param": "gustiness", "input": [0, 1], "output": [0, 12]}}
          ]
        },
        "stream": {
          "beds": [{"rec": "river-babbling", "at": 0}, {"rec": "river-flowing", "at": 0.5}, {"rec": "waterfall", "at": 1}],
          "controls": [
            {"control": "bedPosition", "map": {"param": "flow", "input": [0, 1], "output": [0, 1]}},
            {"control": "gainDb", "map": {"param": "flow", "input": [0, 1], "output": [-3, 3]}}
          ]
        },
        "campfire": {
          "beds": [{"rec": "fire-crackling", "at": 0}],
          "overlay": {"roar": 0.3},
          "controls": [
            {"control": "overlayDb", "map": {"param": "crackle", "input": [0, 1], "output": [-70, -8]}},
            {"control": "tilt", "map": {"param": "crackle", "input": [0, 1], "output": [-0.7, 0.3]}},
            {"control": "width", "value": 1.3}
          ]
        },
        "birds_morning": {
          "beds": [{"rec": "night-birds-bed-spring", "at": 0}, {"rec": "night-birds-bed-woods", "at": 1}],
          "controls": [
            {"control": "bedPosition", "map": {"param": "density", "input": [0, 1], "output": [1, 0]}},
            {"control": "gainDb", "map": {"param": "density", "input": [0.6, 1], "output": [0, 4]}},
            {"control": "gainDb", "map": {"param": "density", "input": [0, 0.6], "output": [-6, 0]}},
            {"control": "highpassHz", "map": {"param": "density", "input": [0, 1], "output": [900, 20], "curve": "log"}},
            {"control": "width", "map": {"param": "density", "input": [0, 1], "output": [0.4, 1.6]}}
          ]
        },
        "singing_bowl": {
          "beds": [],
          "events": {"recs": ["bell-bowl-1", "bell-bowl-2"], "pan": [-0.3, 0.3], "regularity": 0.9},
          "controls": [
            {"control": "eventsPerMinute", "map": {"param": "interval", "input": [4, 120], "output": [15, 0.5], "curve": "recip"}},
            {"control": "rate", "map": {"param": "rootHz", "input": [110, 330], "output": [0.5, 1.5]}},
            {"control": "space", "value": 0.4}
          ]
        }
      }
    }
    """

    /// The folder of the bundled recordings.
    static func directory() throws -> URL {
        guard let url = RecordingLibrary.bundled?.directory else { throw CocoaError(.fileNoSuchFile) }
        return url
    }

    static func manifest() throws -> RecordingManifest {
        try JSONDecoder().decode(RecordingManifest.self, from: Data(manifestJSON.utf8))
    }

    static func library() throws -> RecordingLibrary {
        RecordingLibrary(manifest: try manifest(), directory: try directory())
    }

    static func catalog() throws -> Catalog {
        try CatalogLoader.loadBundled().catalog
    }

    /// A recorded generator for a catalog sound, built like the engine builds it.
    static func generator(_ soundID: String, overrides: [String: Double] = [:], library: RecordingLibrary,
                          catalog: Catalog, sampleRate: Double = 48_000, slot: Int = 0,
                          logStreams: Bool = false) throws -> RecordingGenerator {
        let plan = try requirePlan(soundID, library: library)
        guard let sound = catalog.sound(soundID), let kind = EngineKind(rawValue: sound.engine) else {
            throw CocoaError(.featureUnsupported)
        }
        let resolved = catalog.resolvedParams(for: sound, overrides: overrides)
        return NoizeAudioEngine.makeRecordedGenerator(plan: plan, kind: kind, variant: sound.variant, resolved: resolved,
                                                      seed: LayerSeed.make(soundID: soundID, slot: slot),
                                                      sampleRate: sampleRate, logStreams: logStreams)
    }

    static func requirePlan(_ soundID: String, library: RecordingLibrary) throws -> RecordedSoundPlan {
        guard let plan = library.plan(for: soundID) else { throw CocoaError(.fileReadCorruptFile) }
        return plan
    }
}

/// Renders a feeder client offline the way the engine does: prefill, then a feeder tick every 100 ms of audio.
enum RecordingHarness {
    static let blockSize = 512

    static func render(_ generator: SoundGenerator & FeederClient, seconds: Double, sampleRate: Double = 48_000,
                       blockSize: Int = RecordingHarness.blockSize, prefill: Bool = true,
                       between: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float]) {
        if prefill { generator.prefill() }
        let total = Int(seconds * sampleRate)
        var left = [Float](repeating: 0, count: total)
        var right = [Float](repeating: 0, count: total)
        let tickFrames = Int(0.1 * sampleRate)
        var sinceTick = 0
        var done = 0
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                while done < total {
                    between?(done)
                    let n = min(blockSize, total - done)
                    generator.render(left: lb + done, right: rb + done, frameCount: n)
                    done += n
                    sinceTick += n
                    if sinceTick >= tickFrames {
                        generator.feed(boosted: false)
                        sinceTick = 0
                    }
                }
            }
        }
        return (left, right)
    }
}

extension RecordingHarness {
    /// Renders `seconds` and keeps only the mono mix decimated by `factor` (boxcar), for long renders.
    static func renderDecimated(_ generator: SoundGenerator & FeederClient, seconds: Double, factor: Int,
                                sampleRate: Double = 48_000) -> [Float] {
        generator.prefill()
        let total = Int(seconds * sampleRate) / factor * factor
        let block = factor * max(1, 512 / factor)
        var result: [Float] = []
        result.reserveCapacity(total / factor)
        let left = UnsafeMutablePointer<Float>.allocate(capacity: block)
        let right = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer {
            left.deallocate()
            right.deallocate()
        }
        let tickFrames = Int(0.1 * sampleRate)
        var sinceTick = 0
        var done = 0
        while done < total {
            let n = min(block, total - done)
            generator.render(left: left, right: right, frameCount: n)
            var index = 0
            while index + factor <= n {
                var sum: Float = 0
                for k in index..<(index + factor) { sum += left[k] + right[k] }
                result.append(sum / Float(2 * factor))
                index += factor
            }
            done += n
            sinceTick += n
            if sinceTick >= tickFrames {
                generator.feed(boosted: false)
                sinceTick = 0
            }
        }
        return result
    }
}

/// Measurements for the recording tests.
enum RecordingSignal {
    static func rmsDb(_ left: ArraySlice<Float>, _ right: ArraySlice<Float>) -> Float {
        var sum = 0.0
        for v in left { sum += Double(v) * Double(v) }
        for v in right { sum += Double(v) * Double(v) }
        let count = Double(left.count + right.count)
        return count > 0 ? Float(10 * log10(max(sum / count, 1e-30))) : -300
    }

    static func rmsDb(_ out: (left: [Float], right: [Float])) -> Float {
        rmsDb(out.left[...], out.right[...])
    }

    /// Standard deviation of the level in 500 ms windows (dB): how much the loudness moves over time.
    static func levelSwingDb(_ out: (left: [Float], right: [Float]), sampleRate: Double = 48_000) -> Float {
        let window = Int(0.5 * sampleRate)
        let levels = stride(from: 0, to: out.left.count - window + 1, by: window).map {
            rmsDb(out.left[$0..<($0 + window)], out.right[$0..<($0 + window)])
        }
        guard levels.count > 1 else { return 0 }
        let mean = levels.reduce(0, +) / Float(levels.count)
        return (levels.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(levels.count - 1)).squareRoot()
    }

    static func peakDb(_ out: (left: [Float], right: [Float])) -> Float {
        let peak = max(out.left.reduce(0) { max($0, abs($1)) }, out.right.reduce(0) { max($0, abs($1)) })
        return 20 * log10f(max(peak, 1e-12))
    }

    static func mid(_ out: (left: [Float], right: [Float])) -> [Float] {
        zip(out.left, out.right).map { 0.5 * ($0 + $1) }
    }

    static func centroidHz(_ out: (left: [Float], right: [Float]), sampleRate: Double = 48_000) -> Float {
        SpectrumAnalyzer.centroidHz(mid(out), sampleRate: sampleRate)
    }

    /// Mono, decimated by `factor` with a boxcar average (a crude anti-alias filter, enough for repeat detection).
    static func decimatedMid(_ out: (left: [Float], right: [Float]), factor: Int) -> [Float] {
        let count = min(out.left.count, out.right.count) / factor
        var result = [Float](repeating: 0, count: count)
        for index in 0..<count {
            var sum: Float = 0
            let base = index * factor
            for k in 0..<factor { sum += out.left[base + k] + out.right[base + k] }
            result[index] = sum / Float(2 * factor)
        }
        return result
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
}

/// Writes a stereo 32-bit float WAV of independent uniform white noise at `rmsDb` (deterministic).
enum RecordingTestFile {
    static func writeNoise(to url: URL, seconds: Double, sampleRate: Double, rmsDb: Float, seed: UInt64) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let amplitude = powf(10, rmsDb / 20) * Float(3.0.squareRoot())
        var rng = Rng(seed: seed)
        let total = Int(seconds * sampleRate)
        let chunk = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(chunk)),
              let data = buffer.floatChannelData else { return }
        var written = 0
        while written < total {
            let count = min(chunk, total - written)
            for index in 0..<count {
                data[0][index] = rng.bipolar() * amplitude
                data[1][index] = rng.bipolar() * amplitude
            }
            buffer.frameLength = AVAudioFrameCount(count)
            try file.write(from: buffer)
            written += count
        }
    }

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("noize-recording-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

// MARK: - Allocation counting (malloc_logger hook; counts only the thread that asked)

private typealias MallocLogger = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
private var watchedThread: pthread_t?
private var watchedAllocations = 0

/// Runs `body` and returns how many malloc calls the current thread made inside it, or nil when the hook is unavailable.
func countRecordingAllocations(_ body: () -> Void) -> Int? {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
    let slot = symbol.assumingMemoryBound(to: Optional<MallocLogger>.self)
    watchedAllocations = 0
    watchedThread = pthread_self()
    slot.pointee = { type, _, _, _, _, _ in
        if type & 2 != 0, let thread = watchedThread, pthread_equal(thread, pthread_self()) != 0 {
            watchedAllocations += 1
        }
    }
    body()
    slot.pointee = nil
    watchedThread = nil
    return watchedAllocations
}

/// Physical footprint of this process in bytes (what iOS counts against the app).
func processFootprintBytes() -> Int {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
}

/// CPU seconds used by the calling thread so far.
func threadCPUSeconds() -> Double {
    Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) * 1e-9
}
