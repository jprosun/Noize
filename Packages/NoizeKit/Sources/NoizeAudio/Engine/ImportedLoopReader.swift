import AVFoundation
import Foundation

/// Reads an imported file as an endless stream with a 2 s equal-power crossfade at the loop point
/// (docs/03 mục 16): `[0, D − X)`, then forever `{ seam, [X, D − X) }`, where
/// `seam[i] = tail[D − X + i]·cos θ + head[i]·sin θ`, θ = (π/2)·i/X. The seam is built once in the file's own
/// sample domain; one `AVAudioConverter` then converts the continuous stream to the engine format, so the
/// converter never resets. Feeder queue only.
final class ImportedLoopReader {
    static let crossfadeSeconds = 2.0
    private static let sourceChunkFrames: AVAudioFrameCount = 8192

    private enum Segment {
        case body(AVAudioFramePosition)
        case seam(AVAudioFramePosition)
    }

    private let file: AVAudioFile
    private let converter: AVAudioConverter
    private let seam: AVAudioPCMBuffer
    private let sourceChunk: AVAudioPCMBuffer
    private let outputChunk: AVAudioPCMBuffer
    private let bodyEnd: AVAudioFramePosition
    private let loopStart: AVAudioFramePosition
    private var segment: Segment = .body(0)

    init(url: URL, engineFormat: AVAudioFormat, chunkFrames: AVAudioFrameCount) throws {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        let total = file.length
        let crossfade = AVAudioFramePosition((Self.crossfadeSeconds * sourceFormat.sampleRate).rounded())
        guard crossfade > 0, total >= 2 * crossfade else { throw EngineError.audioFileTooShort }
        guard let converter = AVAudioConverter(from: sourceFormat, to: engineFormat),
              let sourceChunk = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: Self.sourceChunkFrames),
              let outputChunk = AVAudioPCMBuffer(pcmFormat: engineFormat, frameCapacity: chunkFrames) else {
            throw EngineError.unsupportedAudioFile
        }
        converter.channelMap = sourceFormat.channelCount == 1 ? [0, 0] : [0, 1]

        let head = try Self.read(file, from: 0, frames: crossfade)
        let tail = try Self.read(file, from: total - crossfade, frames: crossfade)
        let seamFrames = min(head.frameLength, tail.frameLength)
        guard seamFrames > 0, let seam = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: seamFrames),
              let headData = head.floatChannelData, let tailData = tail.floatChannelData,
              let seamData = seam.floatChannelData else {
            throw EngineError.unsupportedAudioFile
        }
        seam.frameLength = seamFrames
        let length = Int(seamFrames)
        for channel in 0..<Int(sourceFormat.channelCount) {
            for index in 0..<length {
                let theta = Double.pi / 2 * Double(index) / Double(length)
                seamData[channel][index] = tailData[channel][index] * Float(cos(theta)) + headData[channel][index] * Float(sin(theta))
            }
        }

        self.file = file
        self.converter = converter
        self.seam = seam
        self.sourceChunk = sourceChunk
        self.outputChunk = outputChunk
        bodyEnd = total - crossfade
        loopStart = AVAudioFramePosition(seamFrames)
        file.framePosition = 0
    }

    var chunkFrames: Int { Int(outputChunk.frameCapacity) }

    /// Converts exactly one chunk and writes it to `ring`. Returns false if there is no room or reading failed.
    func produceChunk(into ring: FloatRingBuffer) -> Bool {
        guard ring.availableToWrite >= chunkFrames else { return false }
        outputChunk.frameLength = 0
        var conversionError: NSError?
        let status = converter.convert(to: outputChunk, error: &conversionError) { [unowned self] packets, inputStatus in
            if self.fillSource(maxFrames: packets) {
                inputStatus.pointee = .haveData
                return self.sourceChunk
            }
            inputStatus.pointee = .noDataNow
            return nil
        }
        guard status != .error, outputChunk.frameLength > 0, let data = outputChunk.floatChannelData else { return false }
        let rightChannel = outputChunk.format.channelCount > 1 ? data[1] : data[0]
        ring.write(left: data[0], right: rightChannel, count: Int(outputChunk.frameLength))
        return true
    }

    /// Fills `sourceChunk` with the next piece of the virtual looped stream.
    private func fillSource(maxFrames: AVAudioPacketCount) -> Bool {
        let wanted = min(AVAudioFrameCount(maxFrames), sourceChunk.frameCapacity)
        guard wanted > 0 else { return false }
        var attempts = 0
        while attempts < 4 {
            attempts += 1
            switch segment {
            case .body(let position):
                let remaining = bodyEnd - position
                if remaining <= 0 {
                    segment = .seam(0)
                    continue
                }
                let count = AVAudioFrameCount(min(AVAudioFramePosition(wanted), remaining))
                if file.framePosition != position { file.framePosition = position }
                do {
                    try file.read(into: sourceChunk, frameCount: count)
                } catch {
                    segment = .seam(0)
                    continue
                }
                let got = AVAudioFramePosition(sourceChunk.frameLength)
                if got == 0 {
                    segment = .seam(0)
                    continue
                }
                let next = position + got
                segment = next >= bodyEnd ? .seam(0) : .body(next)
                return true
            case .seam(let position):
                let total = AVAudioFramePosition(seam.frameLength)
                let count = AVAudioFrameCount(min(AVAudioFramePosition(wanted), total - position))
                guard count > 0, let source = seam.floatChannelData, let destination = sourceChunk.floatChannelData else {
                    segment = .body(loopStart)
                    continue
                }
                for channel in 0..<Int(seam.format.channelCount) {
                    (destination[channel]).update(from: source[channel] + Int(position), count: Int(count))
                }
                sourceChunk.frameLength = count
                let next = position + AVAudioFramePosition(count)
                segment = next >= total ? .body(loopStart) : .seam(next)
                return true
            }
        }
        return false
    }

    private static func read(_ file: AVAudioFile, from position: AVAudioFramePosition, frames: AVAudioFramePosition) throws -> AVAudioPCMBuffer {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames)) else {
            throw EngineError.unsupportedAudioFile
        }
        file.framePosition = position
        try file.read(into: buffer, frameCount: AVAudioFrameCount(frames))
        return buffer
    }
}
