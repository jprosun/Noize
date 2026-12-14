import Foundation

/// Offline renderer for tests and scripts: runs a `SoundGenerator` block by block into two arrays. Allocates.
public enum RenderHarness {
    /// Renders `seconds` of audio in blocks of `blockSize` (the last block may be shorter).
    /// `onBlock(i)` runs before block `i`, so a test can change parameters mid-way.
    public static func render(_ generator: SoundGenerator, sampleRate: Double, seconds: Double, blockSize: Int = 512,
                              onBlock: ((Int) -> Void)? = nil) -> (left: [Float], right: [Float]) {
        let frames = max(0, Int((seconds * sampleRate).rounded()))
        let block = max(1, blockSize)
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                guard let lb = l.baseAddress, let rb = r.baseAddress else { return }
                var offset = 0
                var index = 0
                while offset < frames {
                    let n = min(block, frames - offset)
                    onBlock?(index)
                    generator.render(left: lb + offset, right: rb + offset, frameCount: n)
                    offset += n
                    index += 1
                }
            }
        }
        return (left, right)
    }

    /// Same as `render(_:sampleRate:seconds:blockSize:onBlock:)` at 48 000 Hz (signature used in docs/04c drafts).
    public static func render(_ generator: SoundGenerator, seconds: Double, blockSize: Int = 512) -> (left: [Float], right: [Float]) {
        render(generator, sampleRate: 48_000, seconds: seconds, blockSize: blockSize, onBlock: nil)
    }
}
