import AVFoundation
import NoizeDSP

/// Generator of an imported sound (docs/03 mục 16). `render` only copies from a 4 s ring that the feeder queue
/// keeps filled from disk; the file is never loaded whole. Missing data is rendered as silence and counted.
/// The loudness gain (measured by the feeder) is smoothed over about 1 s.
final class FileLoopGenerator: SoundGenerator, FeederClient, @unchecked Sendable {
    static let ringSeconds = 4.0
    static let chunkSeconds = 0.5

    let importedID: UUID
    let url: URL
    let ring: FloatRingBuffer
    let chunkFrames: Int
    private let engineFormat: AVAudioFormat
    // [0] target gain (any non-render thread), [1] current gain (render)
    private let gain: UnsafeMutablePointer<Float>
    // [0] render calls that ran short of data
    private let underruns: UnsafeMutablePointer<Int>
    private let smoothing: Float
    // Feeder queue only.
    private var reader: ImportedLoopReader?
    private var readerFailed = false

    init(importedID: UUID, url: URL, engineFormat: AVAudioFormat, gainDb: Float) {
        self.importedID = importedID
        self.url = url
        self.engineFormat = engineFormat
        let rate = engineFormat.sampleRate
        ring = FloatRingBuffer(capacity: Int(Self.ringSeconds * rate))
        chunkFrames = Int(Self.chunkSeconds * rate)
        gain = UnsafeMutablePointer<Float>.allocate(capacity: 2)
        gain.initialize(repeating: powf(10, gainDb / 20), count: 2)
        underruns = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        underruns.initialize(to: 0)
        smoothing = Float(1 - exp(-1 / (0.2 * rate)))
    }

    deinit {
        gain.deallocate()
        underruns.deallocate()
    }

    func setParameter(_ key: String, value: Float) {}

    func reset() {}

    /// Render thread: copy from the ring, zero-fill what is missing, apply the smoothed gain.
    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frameCount: Int) {
        let got = ring.read(left: left, right: right, count: frameCount)
        if got < frameCount {
            (left + got).update(repeating: 0, count: frameCount - got)
            (right + got).update(repeating: 0, count: frameCount - got)
            underruns.pointee += 1
        }
        let target = gain[0]
        var current = gain[1]
        for index in 0..<frameCount {
            current += (target - current) * smoothing
            left[index] *= current
            right[index] *= current
        }
        gain[1] = current
    }

    /// Any non-render thread.
    func setGainDb(_ gainDb: Float) {
        gain[0] = powf(10, gainDb / 20)
    }

    /// Render calls that ran short of data so far.
    var underrunCount: Int { underruns.pointee }

    /// Feeder queue: 1 s before the node is attached.
    func prefill() {
        _ = fillOneChunk()
        _ = fillOneChunk()
    }

    /// Feeder queue: one 0.5 s chunk per tick when there is room, two after an underrun.
    func feed(boosted: Bool) {
        var chunks = boosted ? 2 : 1
        while chunks > 0, ring.availableToWrite >= chunkFrames {
            if !fillOneChunk() { break }
            chunks -= 1
        }
    }

    /// Feeder queue: converts one 0.5 s chunk into the ring. Opens the file on first use.
    func fillOneChunk() -> Bool {
        if reader == nil && !readerFailed {
            do {
                reader = try ImportedLoopReader(url: url, engineFormat: engineFormat, chunkFrames: AVAudioFrameCount(chunkFrames))
            } catch {
                readerFailed = true
                EngineLog.imported.error("Cannot open imported sound \(self.importedID.uuidString, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        guard let reader else { return false }
        return reader.produceChunk(into: ring)
    }
}
