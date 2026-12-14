import AVFoundation
import Foundation

/// Keeps the rings of live `FileLoopGenerator`s filled from disk on the `noize.engine.feeder` queue
/// (docs/03 mục 16): every 100 ms, read 0.5 s when at least 0.5 s is free (1 s after an underrun).
/// Also measures the K-weighted loudness of newly registered files.
final class ImportedFeeder: @unchecked Sendable {
    static let tickInterval = 0.1
    static let measureSeconds = 60.0
    static let targetLoudnessDb: Float = -20

    private struct LiveGenerator {
        weak var generator: FileLoopGenerator?
        var lastUnderruns: Int
        var boosted: Bool
    }

    private let scheduler: ControlScheduler
    private let library: ImportedLibrary
    // Feeder queue only.
    private var live: [LiveGenerator] = []
    private var timer: ScheduledWork?

    init(scheduler: ControlScheduler, library: ImportedLibrary) {
        self.scheduler = scheduler
        self.library = library
    }

    /// Any thread. Prefills 1 s on the feeder queue, starts feeding, then runs `completion` (on the feeder queue).
    func start(_ generator: FileLoopGenerator, completion: @escaping () -> Void) {
        scheduler.async { [self] in
            _ = generator.fillOneChunk()
            _ = generator.fillOneChunk()
            live.append(LiveGenerator(generator: generator, lastUnderruns: generator.underrunCount, boosted: false))
            if timer == nil {
                timer = scheduler.repeating(every: Self.tickInterval, leeway: 0.02) { [weak self] in
                    self?.tick()
                }
            }
            completion()
        }
    }

    /// Any thread. Measures the first 60 s, stores the gain and applies it to live generators of that sound.
    func measureLoudness(id: UUID, url: URL) {
        scheduler.async { [self] in
            let gainDb = Self.measureGain(url: url)
            guard library.setGain(gainDb, for: id, url: url) else { return }
            for item in live {
                if let generator = item.generator, generator.importedID == id {
                    generator.setGainDb(gainDb)
                }
            }
        }
    }

    /// `clamp(−20 − L, −12, +12)` dB; 0 dB for a silent file.
    static func measureGain(url: URL) -> Float {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        let format = file.processingFormat
        let chunk: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return 0 }
        var meter = KWeightedMeter(sampleRate: format.sampleRate)
        let limit = min(file.length, AVAudioFramePosition(measureSeconds * format.sampleRate))
        var position: AVAudioFramePosition = 0
        while position < limit {
            let count = AVAudioFrameCount(min(AVAudioFramePosition(chunk), limit - position))
            do {
                try file.read(into: buffer, frameCount: count)
            } catch {
                break
            }
            let got = Int(buffer.frameLength)
            guard got > 0, let data = buffer.floatChannelData else { break }
            let right = format.channelCount > 1 ? data[1] : data[0]
            meter.process(left: data[0], right: right, count: got)
            position += AVAudioFramePosition(got)
        }
        let loudness = meter.loudness()
        guard loudness.isFinite else { return 0 }
        return min(12, max(-12, targetLoudnessDb - loudness))
    }

    private func tick() {
        live.removeAll { $0.generator == nil }
        for index in live.indices {
            guard let generator = live[index].generator else { continue }
            let underruns = generator.underrunCount
            if underruns > live[index].lastUnderruns {
                live[index].boosted = true
                EngineLog.imported.notice("Imported sound ran short of data; reading 1 s per tick")
            }
            live[index].lastUnderruns = underruns
            var chunks = live[index].boosted ? 2 : 1
            while chunks > 0, generator.ring.availableToWrite >= generator.chunkFrames {
                if !generator.fillOneChunk() { break }
                chunks -= 1
            }
        }
        if live.isEmpty {
            timer?.cancel()
            timer = nil
        }
    }
}
