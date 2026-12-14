import Foundation

/// Writes stereo audio as a 16-bit PCM WAV file (RIFF, interleaved, little-endian). For auditions and debugging.
public enum WavWriter {
    /// Samples are clamped to [−1, 1], scaled by 32 767 and rounded. Uses the shorter channel's length.
    public static func write(left: [Float], right: [Float], sampleRate: Double, to url: URL) throws {
        let frames = min(left.count, right.count)
        let rate = UInt32(max(0, sampleRate.rounded()))
        let dataBytes = UInt32(frames * 4)
        var data = Data(capacity: 44 + frames * 4)
        func append(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        func append32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func append16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        append("RIFF")
        append32(36 + dataBytes)
        append("WAVE")
        append("fmt ")
        append32(16)
        append16(1)              // PCM
        append16(2)              // channels
        append32(rate)
        append32(rate * 4)       // byte rate
        append16(4)              // block align
        append16(16)             // bits per sample
        append("data")
        append32(dataBytes)
        var pcm = [Int16](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            pcm[2 * i] = quantize(left[i])
            pcm[2 * i + 1] = quantize(right[i])
        }
        pcm.withUnsafeBufferPointer { buffer in
            for value in buffer {
                withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        try data.write(to: url, options: .atomic)
    }

    @inline(__always)
    private static func quantize(_ x: Float) -> Int16 {
        let clamped = x.isNaN ? 0 : min(max(x, -1), 1)
        return Int16((clamped * 32_767).rounded())
    }
}
