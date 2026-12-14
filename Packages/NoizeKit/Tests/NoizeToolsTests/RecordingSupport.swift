// Owner: noize-sound-recorded. Shared helpers for the recording analysis and the manifest tests (docs/10-BAN-THU.md).
import AVFoundation
import Foundation

/// Where the bundled recordings live. Derived from this file's path (via `ToolsPaths`) so `swift test` works from any cwd.
enum RecordingPaths {
    static var directory: URL {
        ToolsPaths.packageRoot.appendingPathComponent("Sources/NoizeAudio/Resources/Recordings", isDirectory: true)
    }

    static var manifestURL: URL { directory.appendingPathComponent("recordings.json") }
}

enum RecordingLoadError: Error {
    case noBuffer
    case noData
}

/// A decoded recording: planar float channels at the file's sample rate.
struct RecordingAudio {
    let sampleRate: Double
    let channels: [[Float]]

    var frameCount: Int { channels.first?.count ?? 0 }
    var duration: Double { sampleRate > 0 ? Double(frameCount) / sampleRate : 0 }

    /// Decodes the whole file with `AVAudioFile` (mp3 included) into float32 channels.
    static func load(_ url: URL) throws -> RecordingAudio {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw RecordingLoadError.noBuffer
        }
        try file.read(into: buffer)
        guard let data = buffer.floatChannelData else { throw RecordingLoadError.noData }
        let count = Int(buffer.frameLength)
        let channels = (0..<Int(format.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: count)) }
        return RecordingAudio(sampleRate: format.sampleRate, channels: channels)
    }

    /// Frame index of a time, clamped to the file.
    func frame(_ seconds: Double) -> Int { min(max(Int((seconds * sampleRate).rounded()), 0), frameCount) }

    /// Mean of all channels between two times (whole file by default).
    func mono(from start: Double = 0, to end: Double? = nil) -> [Float] {
        let a = frame(start)
        let b = max(a, frame(end ?? duration))
        guard b > a, !channels.isEmpty else { return [] }
        var out = [Float](repeating: 0, count: b - a)
        for channel in channels {
            for i in a..<b { out[i - a] += channel[i] }
        }
        let scale = 1 / Float(channels.count)
        for i in 0..<out.count { out[i] *= scale }
        return out
    }

    /// Largest absolute sample over all channels between two times.
    func peak(from start: Double, to end: Double) -> Float {
        let a = frame(start)
        let b = max(a, frame(end))
        var result: Float = 0
        for channel in channels {
            for i in a..<b { result = max(result, abs(channel[i])) }
        }
        return result
    }
}

/// One point of a level envelope: window start time and level in dB (mean power over channels).
struct EnvelopePoint {
    let t: Double
    let db: Double
}

/// Mean-over-channels power with prefix sums, so any window's level is O(1).
struct PowerSeries {
    let sampleRate: Double
    let frameCount: Int
    private let prefix: [Double]

    init(channels: [[Float]], sampleRate: Double) {
        self.sampleRate = sampleRate
        let n = channels.first?.count ?? 0
        frameCount = n
        var sums = [Double](repeating: 0, count: n + 1)
        var accumulator = 0.0
        let inverse = 1.0 / Double(max(1, channels.count))
        for i in 0..<n {
            var s = 0.0
            for channel in channels {
                let x = Double(channel[i])
                s += x * x
            }
            accumulator += s * inverse
            sums[i + 1] = accumulator
        }
        prefix = sums
    }

    private func index(_ seconds: Double) -> Int { min(max(Int((seconds * sampleRate).rounded()), 0), frameCount) }

    /// Sum of per-frame power between two times.
    func energy(from a: Double, to b: Double) -> Double {
        let i = index(a), j = max(i, index(b))
        return prefix[j] - prefix[i]
    }

    func meanPower(from a: Double, to b: Double) -> Double {
        let i = index(a), j = max(i, index(b))
        return j > i ? (prefix[j] - prefix[i]) / Double(j - i) : 0
    }

    func db(from a: Double, to b: Double) -> Double { Stats.db(meanPower(from: a, to: b)) }

    /// Level of consecutive windows (`window` seconds, every `hop` seconds) that fit between `from` and `to`.
    func envelope(window: Double, hop: Double, from: Double = 0, to: Double? = nil) -> [EnvelopePoint] {
        let end = to ?? Double(frameCount) / sampleRate
        var points: [EnvelopePoint] = []
        var t = from
        while t + window <= end + 1e-9 {
            points.append(EnvelopePoint(t: t, db: db(from: t, to: t + window)))
            t += hop
        }
        return points
    }
}

/// Peak (absolute sample value over all channels) per 0.1 s block, so a window's peak is a cheap max.
struct PeakSeries {
    static let blockSeconds = 0.1
    private let blocks: [Float]

    init(channels: [[Float]], sampleRate: Double) {
        let n = channels.first?.count ?? 0
        let size = max(1, Int(PeakSeries.blockSeconds * sampleRate))
        var result: [Float] = []
        var start = 0
        while start < n {
            let end = min(n, start + size)
            var peak: Float = 0
            for channel in channels {
                for i in start..<end { peak = max(peak, abs(channel[i])) }
            }
            result.append(peak)
            start = end
        }
        blocks = result
    }

    /// Largest block peak (linear) overlapping the window.
    func peak(from a: Double, to b: Double) -> Float {
        guard !blocks.isEmpty else { return 0 }
        let i = min(blocks.count - 1, max(0, Int((a / PeakSeries.blockSeconds).rounded(.down))))
        let j = min(blocks.count - 1, max(i, Int((b / PeakSeries.blockSeconds).rounded(.up)) - 1))
        var result: Float = 0
        for k in i...j { result = max(result, blocks[k]) }
        return result
    }
}

enum Stats {
    static func db(_ power: Double) -> Double { 10 * log10(max(power, 1e-30)) }

    static func median(_ values: [Double]) -> Double { percentile(values, 0.5) }

    /// Linear-interpolated percentile, `p` in 0…1. 0 for an empty array.
    static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let position = min(max(p, 0), 1) * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(sorted.count - 1, lower + 1)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
    }

    /// Rounds to `places` decimals (keeps manifest numbers short).
    static func round(_ value: Double, _ places: Int = 3) -> Double {
        let scale = pow(10, Double(places))
        return (value * scale).rounded() / scale
    }
}
